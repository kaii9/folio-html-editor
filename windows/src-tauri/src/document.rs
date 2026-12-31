use crate::bridge::{
    FolderFileDto, InspectorElementDto, ReadingAppearance, WorkspaceSnapshotDto,
};
use crate::scheme::SchemeDocumentSnapshot;
use folio_core::{
    AppPreferencesData, AppPreferencesStore, CSSVariable, DocumentSecurityPolicy,
    DocumentTrustStore, FileContentFingerprint, FileRenameError, FileRenameHelper, FolioL10n,
    HTMLHighlightPatcher, HTMLSecurityReport, HTMLSecurityScanner, HtmlDocumentModel,
    HtmlRoundTripper, OutlineExtractor, OutlineItem, ReadingAnnotation, ReadingProgressStore,
    RecentDocumentsStore, StyleBlock, StyleBlockManager, SummaryTemplates, VersionSnapshotKind,
    VersionSnapshotStore, ViewMode, WorkspaceLayoutMode,
};
use notify::{Config, Event, EventKind, RecommendedWatcher, RecursiveMode, Watcher};
use std::cmp::Ordering;
use std::collections::HashMap;
use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

const INTERNAL_SAVE_SUPPRESSION: Duration = Duration::from_secs(2);

pub struct AppStores {
    pub preferences: AppPreferencesStore,
    pub recent: RecentDocumentsStore,
    pub snapshots: VersionSnapshotStore,
    pub trust: DocumentTrustStore,
    pub progress: ReadingProgressStore,
}

impl AppStores {
    pub fn default_stores() -> Self {
        Self {
            preferences: AppPreferencesStore::default_store(),
            recent: RecentDocumentsStore::default_store(),
            snapshots: VersionSnapshotStore::default_store(),
            trust: DocumentTrustStore::default_store(),
            progress: ReadingProgressStore::default_store(),
        }
    }

    pub fn for_test(base_dir: &Path) -> Self {
        Self {
            preferences: AppPreferencesStore::new(base_dir.join("preferences.json")),
            recent: RecentDocumentsStore::new(base_dir.join("recent_documents.json"), 15),
            snapshots: VersionSnapshotStore::new(base_dir.join("snapshots"), 30),
            trust: DocumentTrustStore::new(base_dir.join("document_trust.json"), 300),
            progress: ReadingProgressStore::new(base_dir.join("reading_progress.json"), 200),
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ContentUpdateOrigin {
    Visual,
    Source,
    Undo,
    External,
}

#[derive(Debug, Clone)]
pub enum UndoEntry {
    VisualBody { before: String, after: String },
    FullSource { before: String, after: String },
}

#[derive(Debug, Clone)]
pub struct UndoRedoOutcome {
    pub origin: ContentUpdateOrigin,
    pub head_changed: bool,
    pub needs_doc_reload: bool,
    pub full_html: String,
    pub body_html: String,
}

#[derive(Debug, Clone)]
pub struct SourceUpdateOutcome {
    pub changed: bool,
    pub head_changed: bool,
    pub needs_doc_reload: bool,
    pub style_blocks_css: Vec<String>,
}

pub struct DocumentWatcher {
    file_path: PathBuf,
    last_internal_save: Arc<Mutex<Option<Instant>>>,
    last_fingerprint: Arc<Mutex<Option<FileContentFingerprint>>>,
    callback_slot: Arc<Mutex<Option<Arc<dyn Fn(&str) + Send + Sync>>>>,
    watcher: Option<RecommendedWatcher>,
}

impl Drop for DocumentWatcher {
    fn drop(&mut self) {
        self.stop();
    }
}

impl DocumentWatcher {
    pub fn new(
        file_path: PathBuf,
        win_label: String,
        callback: Option<Arc<dyn Fn(&str) + Send + Sync>>,
    ) -> Self {
        let last_internal_save = Arc::new(Mutex::new(None));
        let initial_fp = FileContentFingerprint::from_file(&file_path);
        let last_fingerprint = Arc::new(Mutex::new(initial_fp));
        let callback_slot = Arc::new(Mutex::new(callback));

        let mut instance = Self {
            file_path,
            last_internal_save,
            last_fingerprint,
            callback_slot,
            watcher: None,
        };
        instance.start(&win_label);
        instance
    }

    pub fn set_callback(&self, callback: Option<Arc<dyn Fn(&str) + Send + Sync>>) {
        let mut guard = self.callback_slot.lock().unwrap_or_else(|e| e.into_inner());
        *guard = callback;
    }

    pub fn mark_internal_save(&self) {
        let mut guard = self
            .last_internal_save
            .lock()
            .unwrap_or_else(|e| e.into_inner());
        *guard = Some(Instant::now());
    }

    pub fn sync_baseline_from_disk(&self) {
        {
            let mut save_guard = self
                .last_internal_save
                .lock()
                .unwrap_or_else(|e| e.into_inner());
            *save_guard = Some(Instant::now());
        }
        let fp = FileContentFingerprint::from_file(&self.file_path);
        let mut fp_guard = self
            .last_fingerprint
            .lock()
            .unwrap_or_else(|e| e.into_inner());
        *fp_guard = fp;
    }

    pub fn stop(&mut self) {
        self.watcher = None;
    }

    fn start(&mut self, win_label: &str) {
        let Some(parent_dir) = self
            .file_path
            .parent()
            .filter(|p| !p.as_os_str().is_empty())
            .map(Path::to_path_buf)
        else {
            return;
        };

        let target_path = self.file_path.clone();
        let target_canon = std::fs::canonicalize(&target_path).ok();
        let target_file_name = target_path.file_name().map(|n| n.to_os_string());
        let last_save = Arc::clone(&self.last_internal_save);
        let last_fp = Arc::clone(&self.last_fingerprint);
        let cb_slot = Arc::clone(&self.callback_slot);
        let win_label_owned = win_label.to_string();

        let Ok(mut watcher) = RecommendedWatcher::new(
            move |res: notify::Result<Event>| {
                let Ok(event) = res else {
                    return;
                };
                if matches!(event.kind, EventKind::Access(_)) {
                    return;
                }

                let matches_target = event.paths.iter().any(|p| {
                    if p == &target_path {
                        return true;
                    }
                    if let Some(ref tc) = target_canon {
                        if let Ok(pc) = std::fs::canonicalize(p) {
                            if &pc == tc {
                                return true;
                            }
                        }
                    }
                    if let Some(ref expected_name) = target_file_name {
                        if p.file_name() == Some(expected_name.as_os_str()) {
                            return true;
                        }
                    }
                    false
                });

                if !matches_target {
                    return;
                }

                let in_cooldown = {
                    let guard = last_save.lock().unwrap_or_else(|e| e.into_inner());
                    guard
                        .map(|t| t.elapsed() < INTERNAL_SAVE_SUPPRESSION)
                        .unwrap_or(false)
                };

                let current_fp = FileContentFingerprint::from_file(&target_path);
                if in_cooldown {
                    if let Some(fp) = current_fp {
                        let mut fp_guard = last_fp.lock().unwrap_or_else(|e| e.into_inner());
                        *fp_guard = Some(fp);
                    }
                    return;
                }

                let Some(current) = current_fp else {
                    return;
                };

                let changed = {
                    let mut fp_guard = last_fp.lock().unwrap_or_else(|e| e.into_inner());
                    if fp_guard.as_ref() != Some(&current) {
                        *fp_guard = Some(current);
                        true
                    } else {
                        false
                    }
                };

                if changed {
                    let cb = {
                        let guard = cb_slot.lock().unwrap_or_else(|e| e.into_inner());
                        guard.clone()
                    };
                    if let Some(callback) = cb {
                        callback(&win_label_owned);
                    }
                }
            },
            Config::default(),
        ) else {
            return;
        };

        if watcher
            .watch(&parent_dir, RecursiveMode::NonRecursive)
            .is_ok()
        {
            self.watcher = Some(watcher);
        }
    }
}

pub struct DocumentSession {
    pub win_id: u64,
    pub win_label: String,
    pub ui_label: String,
    pub doc_label: String,
    pub title: String,
    pub file_path: Option<PathBuf>,
    pub dirty: bool,
    pub layout_mode: WorkspaceLayoutMode,
    pub is_visual_editing: bool,
    pub is_design_overlay_enabled: bool,
    pub reading_appearance: ReadingAppearance,
    pub is_sidebar_open: bool,
    pub is_inspector_open: bool,
    pub sidebar_tab: u8,
    pub zoom_level: f64,
    pub word_count: usize,
    pub char_count: usize,
    pub reading_progress: f64,
    pub status_text: String,
    pub breadcrumb: Vec<String>,
    pub selected_breadcrumb_index: Option<usize>,
    pub active_heading_id: String,
    pub security_policy: DocumentSecurityPolicy,
    pub security_report: HTMLSecurityReport,
    pub should_prompt_security_review: bool,
    pub external_change_pending: bool,
    pub language: String,
    pub folder_path: Option<PathBuf>,
    pub folder_files: Vec<FolderFileDto>,
    pub outline: Vec<OutlineItem>,
    pub annotations: Vec<ReadingAnnotation>,
    pub style_blocks: Vec<StyleBlock>,
    pub root_variables: Vec<CSSVariable>,
    pub inspector_element: InspectorElementDto,
    pub reload_seq: u64,
    pub model: HtmlDocumentModel,
    pub current_body_html: String,
    pub initial_session_html: String,
    pub content_sha256: String,
    pub recorded_initial_snapshot_path: Option<String>,
    pub content_version: u64,
    pub last_synced_source_version: u64,
    pub undo_stack: Vec<UndoEntry>,
    pub redo_stack: Vec<UndoEntry>,
    pub watcher: Option<DocumentWatcher>,
    pub external_change_callback: Option<Arc<dyn Fn(&str) + Send + Sync>>,
}

fn decode_html_bytes(bytes: &[u8]) -> String {
    match std::str::from_utf8(bytes) {
        Ok(s) => s.to_string(),
        Err(_) => bytes.iter().map(|&b| b as char).collect(),
    }
}

fn normalize_path_key(path: &Path) -> String {
    std::fs::canonicalize(path)
        .unwrap_or_else(|_| path.to_path_buf())
        .to_string_lossy()
        .into_owned()
}

fn default_untitled_title() -> String {
    FolioL10n::text("未命名总结", "Untitled")
}

fn display_title_for_path(path: Option<&Path>) -> String {
    path.and_then(|p| p.file_name())
        .map(|n| n.to_string_lossy().into_owned())
        .filter(|s| !s.is_empty())
        .unwrap_or_else(default_untitled_title)
}

fn layout_and_editing_for_view_mode(mode: ViewMode) -> (WorkspaceLayoutMode, bool) {
    match mode {
        ViewMode::Read => (WorkspaceLayoutMode::Read, false),
        ViewMode::Split => (WorkspaceLayoutMode::Split, false),
        ViewMode::Edit | ViewMode::Design => (WorkspaceLayoutMode::Read, true),
        ViewMode::Source => (WorkspaceLayoutMode::Source, false),
    }
}

fn compute_status_text(layout_mode: WorkspaceLayoutMode, is_visual_editing: bool) -> String {
    match layout_mode {
        WorkspaceLayoutMode::Source => FolioL10n::text("源码模式", "Source Mode"),
        WorkspaceLayoutMode::Split => {
            if is_visual_editing {
                FolioL10n::text("分屏 (可视化编辑)", "Split (Visual Edit)")
            } else {
                FolioL10n::text("分屏 (实时预览)", "Split (Live Preview)")
            }
        }
        WorkspaceLayoutMode::Read => {
            if is_visual_editing {
                FolioL10n::text("可视化编辑", "Visual Edit")
            } else {
                FolioL10n::text("阅读模式", "Read Mode")
            }
        }
    }
}

fn split_natural_chunks(s: &str) -> Vec<(bool, String)> {
    let mut chunks = Vec::new();
    let mut current = String::new();
    let mut current_is_digit: Option<bool> = None;

    for ch in s.chars() {
        let is_digit = ch.is_ascii_digit();
        match current_is_digit {
            Some(d) if d == is_digit => current.push(ch),
            Some(d) => {
                chunks.push((d, std::mem::take(&mut current)));
                current.push(ch);
                current_is_digit = Some(is_digit);
            }
            None => {
                current.push(ch);
                current_is_digit = Some(is_digit);
            }
        }
    }

    if let Some(d) = current_is_digit {
        chunks.push((d, current));
    }
    chunks
}

fn natural_cmp_case_insensitive(a: &str, b: &str) -> Ordering {
    let chunks_a = split_natural_chunks(a);
    let chunks_b = split_natural_chunks(b);

    for ((da, sa), (db, sb)) in chunks_a.iter().zip(chunks_b.iter()) {
        let ord = if *da && *db {
            let trimmed_a = sa.trim_start_matches('0');
            let trimmed_b = sb.trim_start_matches('0');
            trimmed_a
                .len()
                .cmp(&trimmed_b.len())
                .then_with(|| trimmed_a.cmp(trimmed_b))
                .then_with(|| sa.len().cmp(&sb.len()))
        } else {
            sa.to_lowercase()
                .cmp(&sb.to_lowercase())
                .then_with(|| sa.cmp(sb))
        };

        if ord != Ordering::Equal {
            return ord;
        }
    }

    chunks_a.len().cmp(&chunks_b.len())
}

impl DocumentSession {
    pub fn new_blank(win_id: u64, prefs: &AppPreferencesData) -> Self {
        let blank = SummaryTemplates::blank();
        Self::new_from_template(win_id, &blank.html, prefs)
    }

    pub fn new_from_template(
        win_id: u64,
        template_html: &str,
        prefs: &AppPreferencesData,
    ) -> Self {
        let model = HtmlRoundTripper::decompose(template_html);
        let current_body_html = model.body_inner_html.clone();
        let (layout_mode, is_visual_editing) =
            layout_and_editing_for_view_mode(prefs.default_view_mode);
        let is_design_overlay_enabled = prefs.show_design_overlay;
        let status_text = compute_status_text(layout_mode, is_visual_editing);

        let content_sha256 = FileContentFingerprint::from_bytes(template_html.as_bytes()).sha256_hex;
        let security_report = HTMLSecurityScanner::scan(template_html);
        let (security_policy, should_prompt_security_review) =
            if !prefs.auto_scan_unknown_html || security_report.is_clean() {
                (DocumentSecurityPolicy::Trusted, false)
            } else {
                (DocumentSecurityPolicy::Isolated, true)
            };

        let outline = OutlineExtractor::extract(&current_body_html);
        let annotations = HTMLHighlightPatcher::extract_annotations(&current_body_html);
        let style_blocks = StyleBlockManager::extract_style_blocks(&model.head_section);
        let root_variables = StyleBlockManager::extract_root_variables(&model.head_section);
        let char_count = template_html.chars().count();

        Self {
            win_id,
            win_label: format!("win-{win_id}"),
            ui_label: format!("ui-{win_id}"),
            doc_label: format!("doc-{win_id}"),
            title: default_untitled_title(),
            file_path: None,
            dirty: false,
            layout_mode,
            is_visual_editing,
            is_design_overlay_enabled,
            reading_appearance: ReadingAppearance::Original,
            is_sidebar_open: false,
            is_inspector_open: false,
            sidebar_tab: 0,
            zoom_level: 1.0,
            word_count: 0,
            char_count,
            reading_progress: 0.0,
            status_text,
            breadcrumb: Vec::new(),
            selected_breadcrumb_index: None,
            active_heading_id: String::new(),
            security_policy,
            security_report,
            should_prompt_security_review,
            external_change_pending: false,
            language: FolioL10n::language_code().to_string(),
            folder_path: None,
            folder_files: Vec::new(),
            outline,
            annotations,
            style_blocks,
            root_variables,
            inspector_element: InspectorElementDto {
                tag: "p".to_string(),
                ..Default::default()
            },
            reload_seq: 0,
            model,
            current_body_html,
            initial_session_html: template_html.to_string(),
            content_sha256,
            recorded_initial_snapshot_path: None,
            content_version: 0,
            last_synced_source_version: 0,
            undo_stack: Vec::new(),
            redo_stack: Vec::new(),
            watcher: None,
            external_change_callback: None,
        }
    }

    pub fn open_file(
        win_id: u64,
        path: &Path,
        prefs: &AppPreferencesData,
        stores: &AppStores,
    ) -> Result<Self, String> {
        let bytes = std::fs::read(path)
            .map_err(|e| format!("Failed to read file {}: {e}", path.display()))?;
        let html_string = decode_html_bytes(&bytes);
        let mut session = Self::new_from_template(win_id, &html_string, prefs);
        session.file_path = Some(path.to_path_buf());
        session.title = display_title_for_path(Some(path));
        session.dirty = false;
        session.evaluate_security(&html_string, prefs, stores);

        let existing_snapshots = stores.snapshots.list_snapshots(path);
        let has_initial = existing_snapshots
            .iter()
            .any(|s| s.kind == VersionSnapshotKind::Initial);
        if !has_initial {
            stores.snapshots.save_snapshot_async(
                html_string.clone(),
                path.to_path_buf(),
                VersionSnapshotKind::Initial,
                None,
                None,
                None,
            );
        }
        session.recorded_initial_snapshot_path = Some(normalize_path_key(path));

        stores.recent.record(path);
        if let Some(entry) = stores.progress.load(&path.to_string_lossy()) {
            session.reading_progress = entry.progress;
        }

        session.start_watcher();
        Ok(session)
    }

    pub fn set_external_change_callback(
        &mut self,
        callback: Option<Arc<dyn Fn(&str) + Send + Sync>>,
    ) {
        self.external_change_callback = callback.clone();
        if let Some(ref watcher) = self.watcher {
            watcher.set_callback(callback);
        }
    }

    fn start_watcher(&mut self) {
        self.watcher = self.file_path.as_ref().map(|path| {
            DocumentWatcher::new(
                path.clone(),
                self.win_label.clone(),
                self.external_change_callback.clone(),
            )
        });
    }

    pub fn load_template(&mut self, template_html: &str) {
        let model = HtmlRoundTripper::decompose(template_html);
        self.model = model;
        self.current_body_html = self.model.body_inner_html.clone();
        self.initial_session_html = template_html.to_string();
        self.undo_stack.clear();
        self.redo_stack.clear();
        self.dirty = true;
        self.reload_seq = self.reload_seq.wrapping_add(1);
        self.content_version = self.content_version.wrapping_add(1);
        self.refresh_derived_metadata(template_html);

        self.content_sha256 =
            FileContentFingerprint::from_bytes(template_html.as_bytes()).sha256_hex;
        self.security_report = HTMLSecurityScanner::scan(template_html);
        if self.security_report.is_clean() {
            self.security_policy = DocumentSecurityPolicy::Trusted;
            self.should_prompt_security_review = false;
        } else {
            self.security_policy = DocumentSecurityPolicy::Isolated;
            self.should_prompt_security_review = true;
        }
    }

    pub fn evaluate_security(
        &mut self,
        full_html: &str,
        prefs: &AppPreferencesData,
        stores: &AppStores,
    ) {
        let sha = FileContentFingerprint::from_bytes(full_html.as_bytes()).sha256_hex;
        self.content_sha256 = sha.clone();
        let report = HTMLSecurityScanner::scan(full_html);
        self.security_report = report;

        if !prefs.auto_scan_unknown_html {
            self.security_policy = DocumentSecurityPolicy::Trusted;
            self.should_prompt_security_review = false;
        } else if self.security_report.is_clean() {
            self.security_policy = DocumentSecurityPolicy::Trusted;
            self.should_prompt_security_review = false;
        } else if let Some(ref path) = self.file_path {
            if let Some(remembered) = stores.trust.decision(path, &sha) {
                self.security_policy = remembered;
                self.should_prompt_security_review = false;
            } else {
                self.security_policy = DocumentSecurityPolicy::Isolated;
                self.should_prompt_security_review = true;
            }
        } else {
            self.security_policy = DocumentSecurityPolicy::Isolated;
            self.should_prompt_security_review = true;
        }
    }

    pub fn apply_security_policy(
        &mut self,
        policy: DocumentSecurityPolicy,
        remember_for_file: bool,
        stores: &AppStores,
    ) -> bool {
        let policy_changed = self.security_policy != policy;
        self.security_policy = policy;
        self.should_prompt_security_review = false;

        if remember_for_file {
            if let Some(ref path) = self.file_path {
                let sha = if !self.content_sha256.is_empty() {
                    self.content_sha256.clone()
                } else {
                    let full_html = self.current_full_html();
                    let computed =
                        FileContentFingerprint::from_bytes(full_html.as_bytes()).sha256_hex;
                    self.content_sha256 = computed.clone();
                    computed
                };
                stores.trust.save(policy, path, &sha, None);
            }
        }

        policy_changed
    }

    pub fn update_body_content(
        &mut self,
        new_body: String,
        origin: ContentUpdateOrigin,
        register_undo: bool,
    ) -> bool {
        let _ = origin;
        if new_body == self.current_body_html {
            return false;
        }

        if register_undo {
            self.undo_stack.push(UndoEntry::VisualBody {
                before: self.current_body_html.clone(),
                after: new_body.clone(),
            });
            self.redo_stack.clear();
        }

        self.current_body_html = new_body;
        self.content_version = self.content_version.wrapping_add(1);
        self.dirty = true;
        let full_html = self.current_full_html();
        self.refresh_derived_metadata(&full_html);
        true
    }

    pub fn update_full_source(
        &mut self,
        new_source: String,
        origin: ContentUpdateOrigin,
        register_undo: bool,
    ) -> SourceUpdateOutcome {
        let _ = origin;
        let new_decomposed = HtmlRoundTripper::decompose(&new_source);
        let old_full = HtmlRoundTripper::recompose(&self.model, &self.current_body_html);
        let new_full =
            HtmlRoundTripper::recompose(&new_decomposed, &new_decomposed.body_inner_html);

        if old_full == new_full {
            return SourceUpdateOutcome {
                changed: false,
                head_changed: false,
                needs_doc_reload: false,
                style_blocks_css: Vec::new(),
            };
        }

        if register_undo {
            self.undo_stack.push(UndoEntry::FullSource {
                before: old_full,
                after: new_full.clone(),
            });
            self.redo_stack.clear();
        }

        let outcome = self.apply_decomposed_source(new_decomposed, &new_full);
        outcome
    }

    fn apply_decomposed_source(
        &mut self,
        new_decomposed: HtmlDocumentModel,
        new_full: &str,
    ) -> SourceUpdateOutcome {
        let head_changed = self.model.head_section != new_decomposed.head_section
            || self.model.html_open_tag != new_decomposed.html_open_tag
            || self.model.body_open_tag != new_decomposed.body_open_tag
            || self.model.trailing != new_decomposed.trailing
            || self.model.preamble != new_decomposed.preamble
            || self.model.between_html_and_head != new_decomposed.between_html_and_head
            || self.model.between_head_and_body != new_decomposed.between_head_and_body
            || self.model.is_fragment != new_decomposed.is_fragment;

        let old_style_count = StyleBlockManager::extract_style_blocks(&self.model.head_section).len();
        let new_blocks = StyleBlockManager::extract_style_blocks(&new_decomposed.head_section);

        let (needs_doc_reload, style_blocks_css) = if head_changed {
            let new_css_list: Vec<String> = new_blocks.iter().map(|b| b.css.clone()).collect();
            let only_style_css_changed = self.model.is_fragment == new_decomposed.is_fragment
                && self.model.preamble == new_decomposed.preamble
                && self.model.html_open_tag == new_decomposed.html_open_tag
                && self.model.between_html_and_head == new_decomposed.between_html_and_head
                && self.model.between_head_and_body == new_decomposed.between_head_and_body
                && self.model.body_open_tag == new_decomposed.body_open_tag
                && self.model.trailing == new_decomposed.trailing
                && new_blocks.len() == old_style_count
                && !new_blocks.is_empty()
                && new_decomposed.body_inner_html == self.current_body_html
                && StyleBlockManager::replace_style_blocks(&self.model.head_section, &new_css_list)
                    == new_decomposed.head_section;

            if only_style_css_changed {
                (false, new_css_list)
            } else {
                (true, Vec::new())
            }
        } else {
            (false, Vec::new())
        };

        self.model = new_decomposed;
        self.current_body_html = self.model.body_inner_html.clone();
        self.content_version = self.content_version.wrapping_add(1);
        self.dirty = true;
        self.refresh_derived_metadata(new_full);

        SourceUpdateOutcome {
            changed: true,
            head_changed,
            needs_doc_reload,
            style_blocks_css,
        }
    }

    pub fn can_undo(&self) -> bool {
        !self.undo_stack.is_empty()
    }

    pub fn can_redo(&self) -> bool {
        !self.redo_stack.is_empty()
    }

    pub fn undo(&mut self) -> Option<UndoRedoOutcome> {
        let entry = self.undo_stack.pop()?;
        match entry {
            UndoEntry::VisualBody { before, after } => {
                self.redo_stack.push(UndoEntry::VisualBody {
                    before: before.clone(),
                    after,
                });
                self.current_body_html = before.clone();
                self.content_version = self.content_version.wrapping_add(1);
                self.dirty = true;
                let full_html = self.current_full_html();
                self.refresh_derived_metadata(&full_html);
                Some(UndoRedoOutcome {
                    origin: ContentUpdateOrigin::Undo,
                    head_changed: false,
                    needs_doc_reload: false,
                    full_html,
                    body_html: before,
                })
            }
            UndoEntry::FullSource { before, after } => {
                self.redo_stack.push(UndoEntry::FullSource {
                    before: before.clone(),
                    after,
                });
                let new_decomposed = HtmlRoundTripper::decompose(&before);
                let new_full =
                    HtmlRoundTripper::recompose(&new_decomposed, &new_decomposed.body_inner_html);
                let outcome = self.apply_decomposed_source(new_decomposed, &new_full);
                Some(UndoRedoOutcome {
                    origin: ContentUpdateOrigin::Undo,
                    head_changed: outcome.head_changed,
                    needs_doc_reload: outcome.needs_doc_reload,
                    full_html: new_full,
                    body_html: self.current_body_html.clone(),
                })
            }
        }
    }

    pub fn redo(&mut self) -> Option<UndoRedoOutcome> {
        let entry = self.redo_stack.pop()?;
        match entry {
            UndoEntry::VisualBody { before, after } => {
                self.undo_stack.push(UndoEntry::VisualBody {
                    before,
                    after: after.clone(),
                });
                self.current_body_html = after.clone();
                self.content_version = self.content_version.wrapping_add(1);
                self.dirty = true;
                let full_html = self.current_full_html();
                self.refresh_derived_metadata(&full_html);
                Some(UndoRedoOutcome {
                    origin: ContentUpdateOrigin::Undo,
                    head_changed: false,
                    needs_doc_reload: false,
                    full_html,
                    body_html: after,
                })
            }
            UndoEntry::FullSource { before, after } => {
                self.undo_stack.push(UndoEntry::FullSource {
                    before,
                    after: after.clone(),
                });
                let new_decomposed = HtmlRoundTripper::decompose(&after);
                let new_full =
                    HtmlRoundTripper::recompose(&new_decomposed, &new_decomposed.body_inner_html);
                let outcome = self.apply_decomposed_source(new_decomposed, &new_full);
                Some(UndoRedoOutcome {
                    origin: ContentUpdateOrigin::Undo,
                    head_changed: outcome.head_changed,
                    needs_doc_reload: outcome.needs_doc_reload,
                    full_html: new_full,
                    body_html: self.current_body_html.clone(),
                })
            }
        }
    }

    pub fn save_to_path(
        &mut self,
        path: &Path,
        prefs: &AppPreferencesData,
        stores: &AppStores,
    ) -> Result<(), String> {
        if let Some(ref watcher) = self.watcher {
            watcher.mark_internal_save();
        }

        if prefs.auto_backup && path.exists() {
            let bak_path = path.with_extension("bak");
            if bak_path.exists() {
                let _ = std::fs::remove_file(&bak_path);
            }
            std::fs::copy(path, &bak_path)
                .map_err(|e| format!("Failed to create backup {}: {e}", bak_path.display()))?;
        }

        if let Some(parent) = path.parent().filter(|p| !p.as_os_str().is_empty()) {
            std::fs::create_dir_all(parent)
                .map_err(|e| format!("Failed to create directory {}: {e}", parent.display()))?;
        }

        let saved_html = self.current_full_html();
        std::fs::write(path, saved_html.as_bytes())
            .map_err(|e| format!("Failed to write file {}: {e}", path.display()))?;

        let path_changed = self
            .file_path
            .as_ref()
            .map(|old| normalize_path_key(old) != normalize_path_key(path))
            .unwrap_or(true);

        self.file_path = Some(path.to_path_buf());
        self.title = display_title_for_path(Some(path));

        let new_sha = FileContentFingerprint::from_bytes(saved_html.as_bytes()).sha256_hex;
        let new_report = HTMLSecurityScanner::scan(&saved_html);
        self.content_sha256 = new_sha.clone();
        self.security_report = new_report;

        if prefs.auto_scan_unknown_html && !self.security_report.is_clean() {
            stores
                .trust
                .save(self.security_policy, path, &new_sha, None);
        }

        let snapshot_kind = if self.recorded_initial_snapshot_path.is_none() {
            VersionSnapshotKind::Initial
        } else {
            VersionSnapshotKind::AutoSave
        };
        self.recorded_initial_snapshot_path = Some(normalize_path_key(path));
        stores.snapshots.save_snapshot_async(
            saved_html.clone(),
            path.to_path_buf(),
            snapshot_kind,
            None,
            None,
            None,
        );

        if path_changed || self.watcher.is_none() {
            self.start_watcher();
        }
        if let Some(ref watcher) = self.watcher {
            watcher.sync_baseline_from_disk();
        }

        self.dirty = false;
        self.external_change_pending = false;
        self.char_count = saved_html.chars().count();
        stores.recent.record(path);

        Ok(())
    }

    pub fn reload_from_disk(
        &mut self,
        prefs: &AppPreferencesData,
        stores: &AppStores,
    ) -> Result<(), String> {
        let Some(path) = self.file_path.clone() else {
            return Err("No file path associated with document session".to_string());
        };
        let bytes = std::fs::read(&path)
            .map_err(|e| format!("Failed to reload file {}: {e}", path.display()))?;
        let html_string = decode_html_bytes(&bytes);
        let decomposed = HtmlRoundTripper::decompose(&html_string);

        self.model = decomposed;
        self.current_body_html = self.model.body_inner_html.clone();
        self.initial_session_html = html_string.clone();
        self.undo_stack.clear();
        self.redo_stack.clear();
        self.dirty = false;
        self.external_change_pending = false;
        self.reload_seq = self.reload_seq.wrapping_add(1);
        self.content_version = self.content_version.wrapping_add(1);

        self.evaluate_security(&html_string, prefs, stores);
        self.refresh_derived_metadata(&html_string);

        if let Some(ref watcher) = self.watcher {
            watcher.sync_baseline_from_disk();
        }

        Ok(())
    }

    pub fn rename_file(
        &mut self,
        proposed_name: &str,
        _prefs: &AppPreferencesData,
        stores: &AppStores,
    ) -> Result<PathBuf, String> {
        let Some(old_path) = self.file_path.clone() else {
            return Err(FolioL10n::text(
                "尚未保存的文档无法直接重命名",
                "Unsaved documents cannot be renamed directly",
            ));
        };

        if let Some(ref mut watcher) = self.watcher {
            watcher.stop();
        }
        self.watcher = None;

        let target_path = match FileRenameHelper::resolve_target_path_fs(&old_path, proposed_name) {
            Ok(p) => p,
            Err(FileRenameError::SameName) => {
                self.start_watcher();
                return Ok(old_path);
            }
            Err(err) => {
                self.start_watcher();
                return Err(err.display_message());
            }
        };

        if let Err(err) = std::fs::rename(&old_path, &target_path) {
            self.start_watcher();
            return Err(format!("Failed to rename file: {err}"));
        }

        stores.snapshots.migrate_snapshots(&old_path, &target_path);
        stores.trust.migrate(&old_path, &target_path);

        if let Some(progress) = stores.progress.load(&old_path.to_string_lossy()) {
            stores.progress.save(
                &target_path.to_string_lossy(),
                progress.scroll_y,
                progress.progress,
                Some(progress.updated_at),
            );
            stores.progress.remove(&old_path.to_string_lossy());
        }

        stores.recent.replace(&old_path, &target_path);

        self.file_path = Some(target_path.clone());
        self.title = display_title_for_path(Some(&target_path));
        self.recorded_initial_snapshot_path = Some(normalize_path_key(&target_path));
        self.start_watcher();

        Ok(target_path)
    }

    pub fn scan_folder(folder: &Path) -> Vec<PathBuf> {
        let mut results = Vec::new();
        Self::scan_folder_recursive(folder, &mut results);
        results.sort_by(|a, b| {
            let name_a = a
                .file_name()
                .map(|n| n.to_string_lossy().into_owned())
                .unwrap_or_default();
            let name_b = b
                .file_name()
                .map(|n| n.to_string_lossy().into_owned())
                .unwrap_or_default();
            natural_cmp_case_insensitive(&name_a, &name_b).then_with(|| a.cmp(b))
        });
        results
    }

    fn scan_folder_recursive(dir: &Path, out: &mut Vec<PathBuf>) {
        let Ok(entries) = std::fs::read_dir(dir) else {
            return;
        };
        for entry in entries.flatten() {
            let path = entry.path();
            let Some(name) = path.file_name().and_then(|n| n.to_str()) else {
                continue;
            };

            if name.starts_with('.') {
                continue;
            }

            let Ok(file_type) = entry.file_type() else {
                continue;
            };
            if file_type.is_symlink() {
                continue;
            }

            if file_type.is_dir() {
                if matches!(name, ".git" | ".build" | "node_modules" | "target") {
                    continue;
                }
                Self::scan_folder_recursive(&path, out);
            } else if file_type.is_file() {
                let ext = path
                    .extension()
                    .and_then(|e| e.to_str())
                    .unwrap_or("");
                if ext.eq_ignore_ascii_case("html") || ext.eq_ignore_ascii_case("htm") {
                    out.push(path);
                }
            }
        }
    }

    pub fn render_doc_html(&self) -> SchemeDocumentSnapshot {
        SchemeDocumentSnapshot {
            model: self.model.clone(),
            current_body_html: self.current_body_html.clone(),
            file_path: self.file_path.clone(),
            is_visual_editing: self.is_visual_editing,
            security_policy: self.security_policy,
        }
    }

    pub fn current_full_html(&self) -> String {
        HtmlRoundTripper::recompose(&self.model, &self.current_body_html)
    }

    pub fn to_snapshot_dto(&self) -> WorkspaceSnapshotDto {
        WorkspaceSnapshotDto {
            win_label: self.win_label.clone(),
            ui_label: self.ui_label.clone(),
            doc_label: self.doc_label.clone(),
            title: self.title.clone(),
            file_path: self
                .file_path
                .as_ref()
                .map(|p| p.to_string_lossy().into_owned()),
            dirty: self.dirty,
            layout_mode: self.layout_mode,
            is_visual_editing: self.is_visual_editing,
            is_design_overlay_enabled: self.is_design_overlay_enabled,
            reading_appearance: self.reading_appearance,
            is_sidebar_open: self.is_sidebar_open,
            is_inspector_open: self.is_inspector_open,
            sidebar_tab: self.sidebar_tab,
            zoom_level: self.zoom_level,
            word_count: self.word_count,
            char_count: self.char_count,
            reading_progress: self.reading_progress,
            status_text: self.status_text.clone(),
            breadcrumb: self.breadcrumb.clone(),
            selected_breadcrumb_index: self.selected_breadcrumb_index,
            active_heading_id: self.active_heading_id.clone(),
            security_policy: self.security_policy,
            security_report: self.security_report.clone(),
            should_prompt_security_review: self.should_prompt_security_review,
            external_change_pending: self.external_change_pending,
            can_undo: self.can_undo(),
            can_redo: self.can_redo(),
            language: self.language.clone(),
            folder_path: self
                .folder_path
                .as_ref()
                .map(|p| p.to_string_lossy().into_owned()),
            folder_files: self.folder_files.clone(),
            outline: self.outline.clone(),
            annotations: self.annotations.clone(),
            style_blocks: self.style_blocks.clone(),
            root_variables: self.root_variables.clone(),
            inspector_element: self.inspector_element.clone(),
            reload_seq: self.reload_seq,
        }
    }

    fn refresh_derived_metadata(&mut self, full_html: &str) {
        self.annotations = HTMLHighlightPatcher::extract_annotations(&self.current_body_html);
        self.outline = OutlineExtractor::extract(&self.current_body_html);
        self.style_blocks = StyleBlockManager::extract_style_blocks(&self.model.head_section);
        self.root_variables = StyleBlockManager::extract_root_variables(&self.model.head_section);
        self.char_count = full_html.chars().count();
    }
}

struct SessionRegistryInner {
    next_id: u64,
    sessions: HashMap<String, DocumentSession>,
    order: Vec<String>,
    focused_win_label: Option<String>,
}

pub struct SessionRegistry {
    inner: Arc<Mutex<SessionRegistryInner>>,
    stores: AppStores,
}

impl SessionRegistry {
    pub fn new(stores: AppStores) -> Self {
        Self {
            inner: Arc::new(Mutex::new(SessionRegistryInner {
                next_id: 1,
                sessions: HashMap::new(),
                order: Vec::new(),
                focused_win_label: None,
            })),
            stores,
        }
    }

    pub fn allocate_labels(&self) -> (u64, String, String, String) {
        let mut guard = self.inner.lock().unwrap_or_else(|e| e.into_inner());
        let win_id = guard.next_id;
        guard.next_id += 1;
        (
            win_id,
            format!("win-{win_id}"),
            format!("ui-{win_id}"),
            format!("doc-{win_id}"),
        )
    }

    pub fn insert(&self, session: DocumentSession) {
        let mut guard = self.inner.lock().unwrap_or_else(|e| e.into_inner());
        let label = session.win_label.clone();
        if !guard.order.contains(&label) {
            guard.order.push(label.clone());
        }
        if guard.focused_win_label.is_none() {
            guard.focused_win_label = Some(label.clone());
        }
        guard.sessions.insert(label, session);
    }

    pub fn remove(&self, win_label: &str) -> Option<DocumentSession> {
        let mut guard = self.inner.lock().unwrap_or_else(|e| e.into_inner());
        guard.order.retain(|l| l != win_label);
        let removed = guard.sessions.remove(win_label);
        if guard.focused_win_label.as_deref() == Some(win_label) {
            guard.focused_win_label = guard.order.last().cloned();
        }
        removed
    }

    pub fn win_label_for_webview(&self, webview_label: &str) -> Option<String> {
        let guard = self.inner.lock().unwrap_or_else(|e| e.into_inner());
        if guard.sessions.contains_key(webview_label) {
            return Some(webview_label.to_string());
        }
        guard
            .sessions
            .values()
            .find(|s| {
                s.win_label == webview_label
                    || s.ui_label == webview_label
                    || s.doc_label == webview_label
            })
            .map(|s| s.win_label.clone())
    }

    pub fn ordered_win_labels(&self) -> Vec<String> {
        let guard = self.inner.lock().unwrap_or_else(|e| e.into_inner());
        guard.order.clone()
    }

    pub fn focused_or_first_win_label(&self) -> Option<String> {
        let guard = self.inner.lock().unwrap_or_else(|e| e.into_inner());
        if let Some(ref focused) = guard.focused_win_label {
            if guard.sessions.contains_key(focused) {
                return Some(focused.clone());
            }
        }
        guard.order.first().cloned()
    }

    pub fn set_focused(&self, win_label: Option<String>) {
        let mut guard = self.inner.lock().unwrap_or_else(|e| e.into_inner());
        guard.focused_win_label = match win_label {
            Some(label) if guard.sessions.contains_key(&label) => Some(label),
            Some(_) => guard.focused_win_label.clone(),
            None => None,
        };
    }

    pub fn with_session<R>(
        &self,
        win_label: &str,
        f: impl FnOnce(&DocumentSession) -> R,
    ) -> Option<R> {
        let guard = self.inner.lock().unwrap_or_else(|e| e.into_inner());
        guard.sessions.get(win_label).map(f)
    }

    pub fn with_session_mut<R>(
        &self,
        win_label: &str,
        f: impl FnOnce(&mut DocumentSession) -> R,
    ) -> Option<R> {
        let mut guard = self.inner.lock().unwrap_or_else(|e| e.into_inner());
        guard.sessions.get_mut(win_label).map(f)
    }

    pub fn scheme_snapshot_for_webview(
        &self,
        webview_label: &str,
    ) -> Option<SchemeDocumentSnapshot> {
        let guard = self.inner.lock().unwrap_or_else(|e| e.into_inner());
        let session = guard
            .sessions
            .get(webview_label)
            .or_else(|| {
                guard.sessions.values().find(|s| {
                    s.win_label == webview_label
                        || s.ui_label == webview_label
                        || s.doc_label == webview_label
                })
            })?;
        Some(session.render_doc_html())
    }

    pub fn stores(&self) -> &AppStores {
        &self.stores
    }
}

#[cfg(test)]
mod tests {
    use super::{AppStores, ContentUpdateOrigin, DocumentSession, SessionRegistry};
    use folio_core::{AppPreferencesData, DocumentSecurityPolicy, VersionSnapshotKind, ViewMode};
    use std::path::PathBuf;
    use uuid::Uuid;

    fn make_temp_dir(prefix: &str) -> PathBuf {
        let dir = std::env::temp_dir().join(format!("{prefix}_{}", Uuid::new_v4()));
        std::fs::create_dir_all(&dir).expect("create temp dir");
        dir
    }

    #[test]
    fn test_session_undo_redo_visual_and_full_source() {
        let prefs = AppPreferencesData::default();
        let initial_html = "<!DOCTYPE html>\n<html>\n<head>\n  <meta charset=\"utf-8\">\n  <style id=\"theme\">\n    body { color: #111; }\n  </style>\n</head>\n<body>\n  <p>Original Body</p>\n</body>\n</html>";
        let mut session = DocumentSession::new_from_template(1, initial_html, &prefs);

        // 1. Visual body update
        assert!(session.update_body_content(
            "\n  <p>Visual Edit 1</p>\n".to_string(),
            ContentUpdateOrigin::Visual,
            true
        ));
        assert!(!session.update_body_content(
            "\n  <p>Visual Edit 1</p>\n".to_string(),
            ContentUpdateOrigin::Visual,
            true
        ));
        assert!(session.dirty);
        assert!(session.can_undo());

        // 2. Pure CSS block update via full source -> hot reload (needs_doc_reload == false)
        let current_full = session.current_full_html();
        let css_updated_full = current_full.replace("color: #111;", "color: #2563eb;");
        let css_outcome =
            session.update_full_source(css_updated_full, ContentUpdateOrigin::Source, true);
        assert!(css_outcome.changed);
        assert!(css_outcome.head_changed);
        assert!(!css_outcome.needs_doc_reload);
        assert_eq!(css_outcome.style_blocks_css.len(), 1);
        assert!(css_outcome.style_blocks_css[0].contains("color: #2563eb;"));

        // 3. Head structural change -> full reload required (needs_doc_reload == true)
        let head_changed_full = session
            .current_full_html()
            .replace("</head>", "  <title>New Title</title>\n</head>");
        let head_outcome =
            session.update_full_source(head_changed_full, ContentUpdateOrigin::Source, true);
        assert!(head_outcome.changed);
        assert!(head_outcome.head_changed);
        assert!(head_outcome.needs_doc_reload);
        assert!(head_outcome.style_blocks_css.is_empty());

        // 4. Multi-step undo restores previous states accurately
        let u1 = session.undo().expect("undo head change");
        assert!(u1.head_changed);
        assert!(u1.needs_doc_reload);
        assert!(!u1.full_html.contains("<title>New Title</title>"));
        assert!(u1.full_html.contains("color: #2563eb;"));

        let u2 = session.undo().expect("undo css change");
        assert!(u2.head_changed);
        assert!(!u2.needs_doc_reload);
        assert!(u2.full_html.contains("color: #111;"));

        let u3 = session.undo().expect("undo visual body edit");
        assert!(!u3.head_changed);
        assert!(!u3.needs_doc_reload);
        assert!(u3.body_html.contains("Original Body"));
        assert!(!session.can_undo());
        assert!(session.can_redo());

        // 5. Redo steps forward
        let r1 = session.redo().expect("redo visual body edit");
        assert!(r1.body_html.contains("Visual Edit 1"));
        assert!(session.can_redo());

        // 6. New edit clears redo_stack
        assert!(session.update_body_content(
            "\n  <p>Branched Edit</p>\n".to_string(),
            ContentUpdateOrigin::Visual,
            true
        ));
        assert!(!session.can_redo());
        assert!(session.current_full_html().contains("Branched Edit"));
    }

    #[test]
    fn test_session_save_backup_trust_snapshot_and_rename() {
        let temp_dir = make_temp_dir("folio_session_lifecycle");
        let stores = AppStores::for_test(&temp_dir.join("stores"));
        let mut prefs = AppPreferencesData::default();
        prefs.auto_backup = true;
        prefs.auto_scan_unknown_html = true;

        let docs_dir = temp_dir.join("docs");
        std::fs::create_dir_all(&docs_dir).expect("create docs dir");
        let file_path = docs_dir.join("report.html");
        let untrusted_html = r#"<!DOCTYPE html>
<html>
<head><title>Report</title></head>
<body>
  <p>Initial content</p>
  <script src="https://evil.example.com/probe.js"></script>
</body>
</html>"#;
        std::fs::write(&file_path, untrusted_html).expect("write initial html");

        let mut session = DocumentSession::open_file(1, &file_path, &prefs, &stores)
            .expect("open_file should succeed");
        assert_eq!(session.security_policy, DocumentSecurityPolicy::Isolated);
        assert!(session.should_prompt_security_review);
        assert!(!session.dirty);

        // Remember Trusted decision for this file
        let changed = session.apply_security_policy(DocumentSecurityPolicy::Trusted, true, &stores);
        assert!(changed);
        assert_eq!(session.security_policy, DocumentSecurityPolicy::Trusted);
        assert!(!session.should_prompt_security_review);
        assert_eq!(
            stores.trust.decision(&file_path, &session.content_sha256),
            Some(DocumentSecurityPolicy::Trusted)
        );

        // Save reading progress before rename
        stores
            .progress
            .save(&file_path.to_string_lossy(), 420.0, 0.65, Some(1234.0));

        // Edit body & save_to_path -> creates .bak, clears dirty, writes .autoSave snapshot
        assert!(session.update_body_content(
            "\n  <p>Edited content</p>\n  <script src=\"https://evil.example.com/probe.js\"></script>\n"
                .to_string(),
            ContentUpdateOrigin::Visual,
            true
        ));
        assert!(session.dirty);

        session
            .save_to_path(&file_path, &prefs, &stores)
            .expect("save_to_path should succeed");
        assert!(!session.dirty);

        let bak_path = file_path.with_extension("bak");
        assert!(bak_path.exists(), ".bak backup must exist");
        let bak_content = std::fs::read_to_string(&bak_path).expect("read .bak");
        assert!(bak_content.contains("Initial content"));

        let snaps_before_rename = stores.snapshots.list_snapshots(&file_path);
        assert!(snaps_before_rename
            .iter()
            .any(|s| s.kind == VersionSnapshotKind::Initial));
        assert!(snaps_before_rename
            .iter()
            .any(|s| s.kind == VersionSnapshotKind::AutoSave));

        // Rename file -> migrates disk file, snapshots, trust, reading_progress, recent_docs
        let renamed_path = session
            .rename_file("report-v2", &prefs, &stores)
            .expect("rename_file should succeed");
        assert_eq!(renamed_path, docs_dir.join("report-v2.html"));
        assert!(!file_path.exists());
        assert!(renamed_path.exists());

        let snaps_after_rename = stores.snapshots.list_snapshots(&renamed_path);
        assert_eq!(snaps_after_rename.len(), snaps_before_rename.len());
        assert!(stores.snapshots.list_snapshots(&file_path).is_empty());

        assert_eq!(
            stores.trust.decision(&renamed_path, &session.content_sha256),
            Some(DocumentSecurityPolicy::Trusted)
        );
        assert_eq!(
            stores.trust.decision(&file_path, &session.content_sha256),
            None
        );

        let migrated_progress = stores
            .progress
            .load(&renamed_path.to_string_lossy())
            .expect("progress migrated");
        assert_eq!(migrated_progress.scroll_y, 420.0);
        assert_eq!(stores.progress.load(&file_path.to_string_lossy()), None);

        let recent = stores.recent.recent_paths(false);
        assert!(recent.iter().any(|p| p == &renamed_path));
        assert!(!recent.iter().any(|p| p == &file_path));

        // Verify SessionRegistry label lookup & DTO
        let registry = SessionRegistry::new(stores);
        let (win_id, win_label, ui_label, doc_label) = registry.allocate_labels();
        assert_eq!(win_id, 1);
        assert_eq!(win_label, "win-1");
        assert_eq!(ui_label, "ui-1");
        assert_eq!(doc_label, "doc-1");

        let dto = session.to_snapshot_dto();
        assert_eq!(dto.win_label, "win-1");
        assert_eq!(dto.title, "report-v2.html");

        registry.insert(session);
        assert_eq!(
            registry.win_label_for_webview("ui-1").as_deref(),
            Some("win-1")
        );
        assert_eq!(
            registry.win_label_for_webview("doc-1").as_deref(),
            Some("win-1")
        );
        assert!(registry.scheme_snapshot_for_webview("doc-1").is_some());

        let _ = std::fs::remove_dir_all(&temp_dir);
    }

    #[test]
    fn test_scan_folder_skips_hidden_and_build_dirs() {
        let root = make_temp_dir("folio_scan_folder");
        std::fs::create_dir_all(root.join(".git")).unwrap();
        std::fs::create_dir_all(root.join(".hidden")).unwrap();
        std::fs::create_dir_all(root.join(".build")).unwrap();
        std::fs::create_dir_all(root.join("node_modules/pkg")).unwrap();
        std::fs::create_dir_all(root.join("target/debug")).unwrap();
        std::fs::create_dir_all(root.join("sub")).unwrap();

        std::fs::write(root.join(".git/ignored.html"), "<html/>").unwrap();
        std::fs::write(root.join(".hidden/secret.html"), "<html/>").unwrap();
        std::fs::write(root.join(".hidden.html"), "<html/>").unwrap();
        std::fs::write(root.join(".build/out.html"), "<html/>").unwrap();
        std::fs::write(root.join("node_modules/pkg/index.html"), "<html/>").unwrap();
        std::fs::write(root.join("target/debug/doc.html"), "<html/>").unwrap();
        std::fs::write(root.join("notes.txt"), "not html").unwrap();
        std::fs::write(root.join("README.md"), "# md").unwrap();

        std::fs::write(root.join("chapter10.html"), "<html/>").unwrap();
        std::fs::write(root.join("chapter2.htm"), "<html/>").unwrap();
        std::fs::write(root.join("sub/Alpha.HTML"), "<html/>").unwrap();

        let found = DocumentSession::scan_folder(&root);
        let names: Vec<String> = found
            .iter()
            .map(|p| p.file_name().unwrap().to_string_lossy().into_owned())
            .collect();

        assert_eq!(names, vec!["Alpha.HTML", "chapter2.htm", "chapter10.html"]);

        let _ = std::fs::remove_dir_all(&root);
    }

    #[test]
    fn test_session_initializes_design_overlay_from_preferences() {
        let mut prefs = AppPreferencesData::default();
        prefs.show_design_overlay = false;
        prefs.default_view_mode = ViewMode::Design;

        // When show_design_overlay is false, even ViewMode::Design produces false
        let session_false = DocumentSession::new_blank(1, &prefs);
        assert!(!session_false.is_design_overlay_enabled);
        assert!(!session_false.to_snapshot_dto().is_design_overlay_enabled);

        // When show_design_overlay is true, all modes initialize with is_design_overlay_enabled == true
        prefs.show_design_overlay = true;
        for mode in [ViewMode::Read, ViewMode::Split, ViewMode::Edit, ViewMode::Design] {
            prefs.default_view_mode = mode;
            let session = DocumentSession::new_blank(2, &prefs);
            assert!(
                session.is_design_overlay_enabled,
                "mode {mode:?} should initialize design overlay as true"
            );
            assert!(
                session.to_snapshot_dto().is_design_overlay_enabled,
                "mode {mode:?} snapshot should have design overlay true"
            );
        }
    }
}
