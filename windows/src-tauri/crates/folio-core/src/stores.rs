use crate::file_helpers::FileContentFingerprint;
use crate::localization::FolioL10n;
use crate::security_scanner::DocumentSecurityPolicy;
use crate::source_line_index::SourceLineIndex;
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use std::collections::{HashMap, HashSet};
use std::path::{Path, PathBuf};
use std::sync::{mpsc, Mutex};
use std::thread::JoinHandle;
use std::time::{SystemTime, UNIX_EPOCH};
use uuid::Uuid;

// ============================================================================
// Common Internal Helpers
// ============================================================================

fn strip_windows_verbatim(raw: &str) -> String {
    if let Some(rest) = raw.strip_prefix(r"\\?\UNC\") {
        format!(r"\\{rest}")
    } else if let Some(rest) = raw.strip_prefix(r"\\?\") {
        rest.to_string()
    } else {
        raw.to_string()
    }
}

fn is_windows_drive_prefix(s: &str) -> bool {
    let bytes = s.as_bytes();
    bytes.len() >= 2
        && bytes[0].is_ascii_alphabetic()
        && bytes[1] == b':'
        && (bytes.len() == 2 || bytes[2] == b'/' || bytes[2] == b'\\')
}

fn normalize_store_path(raw: &str) -> Option<String> {
    let trimmed = raw.trim();
    if trimmed.is_empty() {
        return None;
    }

    let cleaned = strip_windows_verbatim(trimmed);

    // 1. UNC path: \\server\share\... or //server/share/...
    if cleaned.starts_with(r"\\") || (cleaned.starts_with("//") && !cleaned.starts_with("///")) {
        let rest = &cleaned[2..];
        let mut raw_parts = rest.split(['/', '\\']).filter(|p| !p.is_empty());
        let server = raw_parts.next()?;
        let Some(share) = raw_parts.next() else {
            return Some(format!("//{server}"));
        };
        let mut stack: Vec<&str> = Vec::new();
        for part in raw_parts {
            match part {
                "" | "." => {}
                ".." => {
                    stack.pop();
                }
                other => stack.push(other),
            }
        }
        if stack.is_empty() {
            return Some(format!("//{server}/{share}"));
        }
        return Some(format!("//{server}/{share}/{}", stack.join("/")));
    }

    // 2. Windows drive path: C:\docs\sub\..\a.html -> C:/docs/a.html
    if is_windows_drive_prefix(&cleaned) {
        let drive = (cleaned.as_bytes()[0] as char).to_ascii_uppercase();
        let rest = &cleaned[2..];
        let mut stack: Vec<&str> = Vec::new();
        for part in rest.split(['/', '\\']) {
            match part {
                "" | "." => {}
                ".." => {
                    stack.pop();
                }
                other => stack.push(other),
            }
        }
        if stack.is_empty() {
            return Some(format!("{drive}:/"));
        }
        return Some(format!("{drive}:/{}", stack.join("/")));
    }

    // 3. POSIX absolute path: /tmp/docs/../docs/./a.html -> /tmp/docs/a.html
    if let Some(rest) = cleaned.strip_prefix('/') {
        let mut stack: Vec<&str> = Vec::new();
        for part in rest.split('/') {
            match part {
                "" | "." => {}
                ".." => {
                    stack.pop();
                }
                other => stack.push(other),
            }
        }
        if stack.is_empty() {
            return Some("/".to_string());
        }
        return Some(format!("/{}", stack.join("/")));
    }

    // 4. Relative path
    let mut stack: Vec<&str> = Vec::new();
    for part in cleaned.split(['/', '\\']) {
        match part {
            "" | "." => {}
            ".." => {
                if let Some(&top) = stack.last() {
                    if top != ".." {
                        stack.pop();
                        continue;
                    }
                }
                stack.push("..");
            }
            other => stack.push(other),
        }
    }
    if stack.is_empty() {
        Some(".".to_string())
    } else {
        Some(stack.join("/"))
    }
}

fn normalize_store_path_from_path(path: &Path) -> Option<String> {
    normalize_store_path(&path.to_string_lossy())
}

fn write_bytes_atomic(target: &Path, bytes: &[u8]) -> std::io::Result<()> {
    if let Some(parent) = target.parent() {
        if !parent.as_os_str().is_empty() {
            std::fs::create_dir_all(parent)?;
        }
    }
    let file_name = target
        .file_name()
        .and_then(|n| n.to_str())
        .unwrap_or("store");
    let tmp_name = format!(".{file_name}.tmp.{}", Uuid::new_v4());
    let tmp_path = match target.parent() {
        Some(parent) if !parent.as_os_str().is_empty() => parent.join(tmp_name),
        _ => PathBuf::from(tmp_name),
    };
    if let Err(err) = std::fs::write(&tmp_path, bytes) {
        let _ = std::fs::remove_file(&tmp_path);
        return Err(err);
    }
    if let Err(err) = std::fs::rename(&tmp_path, target) {
        let _ = std::fs::remove_file(&tmp_path);
        return Err(err);
    }
    Ok(())
}

fn now_unix_seconds() -> f64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs_f64())
        .unwrap_or(0.0)
}

// ============================================================================
// DocumentTrustStore
// ============================================================================

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct DocumentTrustRecord {
    pub policy: DocumentSecurityPolicy,
    #[serde(alias = "contentSHA256")]
    pub content_sha256: String,
    pub updated_at: f64,
}

pub struct DocumentTrustStore {
    storage_path: PathBuf,
    max_entries: usize,
    cache: Mutex<Option<HashMap<String, DocumentTrustRecord>>>,
}

impl DocumentTrustStore {
    pub fn default_path() -> PathBuf {
        dirs::config_dir()
            .unwrap_or_else(std::env::temp_dir)
            .join("Folio")
            .join("document_trust.json")
    }

    pub fn default_store() -> Self {
        Self::new(Self::default_path(), 300)
    }

    pub fn new(storage_path: PathBuf, max_entries: usize) -> Self {
        Self {
            storage_path,
            max_entries: max_entries.max(1),
            cache: Mutex::new(None),
        }
    }

    fn load_entries_locked(
        &self,
        guard: &mut Option<HashMap<String, DocumentTrustRecord>>,
    ) -> HashMap<String, DocumentTrustRecord> {
        if let Some(cached) = guard.as_ref() {
            return cached.clone();
        }
        let loaded = match std::fs::read(&self.storage_path) {
            Ok(bytes) => {
                serde_json::from_slice::<HashMap<String, DocumentTrustRecord>>(&bytes).unwrap_or_default()
            }
            Err(_) => HashMap::new(),
        };
        *guard = Some(loaded.clone());
        loaded
    }

    fn persist_locked(
        &self,
        guard: &mut Option<HashMap<String, DocumentTrustRecord>>,
        entries: HashMap<String, DocumentTrustRecord>,
    ) {
        if let Ok(bytes) = serde_json::to_vec(&entries) {
            let _ = write_bytes_atomic(&self.storage_path, &bytes);
        }
        *guard = Some(entries);
    }

    /// 仅当路径匹配且 content_sha256 完全一致时才返回已记住策略；内容变动返回 None
    pub fn decision(&self, file_path: &Path, content_sha256: &str) -> Option<DocumentSecurityPolicy> {
        let key = normalize_store_path_from_path(file_path)?;
        let mut guard = self.cache.lock().unwrap_or_else(|e| e.into_inner());
        let entries = self.load_entries_locked(&mut guard);
        let record = entries.get(&key)?;
        if record.content_sha256 == content_sha256 {
            Some(record.policy)
        } else {
            None
        }
    }

    pub fn save(
        &self,
        policy: DocumentSecurityPolicy,
        file_path: &Path,
        content_sha256: &str,
        timestamp: Option<f64>,
    ) {
        let Some(key) = normalize_store_path_from_path(file_path) else {
            return;
        };
        let ts = timestamp.unwrap_or_else(now_unix_seconds);

        let mut guard = self.cache.lock().unwrap_or_else(|e| e.into_inner());
        let mut entries = self.load_entries_locked(&mut guard);
        entries.insert(
            key,
            DocumentTrustRecord {
                policy,
                content_sha256: content_sha256.to_string(),
                updated_at: ts,
            },
        );

        if entries.len() > self.max_entries {
            let mut sorted_by_age: Vec<(String, f64)> = entries
                .iter()
                .map(|(k, v)| (k.clone(), v.updated_at))
                .collect();
            sorted_by_age.sort_by(|a, b| a.1.total_cmp(&b.1).then_with(|| a.0.cmp(&b.0)));
            let excess = entries.len() - self.max_entries;
            for (evict_key, _) in sorted_by_age.into_iter().take(excess) {
                entries.remove(&evict_key);
            }
        }

        self.persist_locked(&mut guard, entries);
    }

    pub fn migrate(&self, old_path: &Path, new_path: &Path) {
        let Some(old_key) = normalize_store_path_from_path(old_path) else {
            return;
        };
        let Some(new_key) = normalize_store_path_from_path(new_path) else {
            return;
        };
        if old_key == new_key {
            return;
        }

        let mut guard = self.cache.lock().unwrap_or_else(|e| e.into_inner());
        let mut entries = self.load_entries_locked(&mut guard);
        if let Some(record) = entries.remove(&old_key) {
            entries.insert(new_key, record);
            self.persist_locked(&mut guard, entries);
        }
    }

    pub fn remove(&self, file_path: &Path) {
        let Some(key) = normalize_store_path_from_path(file_path) else {
            return;
        };
        let mut guard = self.cache.lock().unwrap_or_else(|e| e.into_inner());
        let mut entries = self.load_entries_locked(&mut guard);
        if entries.remove(&key).is_some() {
            self.persist_locked(&mut guard, entries);
        }
    }

    pub fn clear_all(&self) {
        let mut guard = self.cache.lock().unwrap_or_else(|e| e.into_inner());
        *guard = Some(HashMap::new());
        let _ = std::fs::remove_file(&self.storage_path);
    }

    pub fn count(&self) -> usize {
        let mut guard = self.cache.lock().unwrap_or_else(|e| e.into_inner());
        self.load_entries_locked(&mut guard).len()
    }
}

// ============================================================================
// ReadingProgressStore
// ============================================================================

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ReadingProgressEntry {
    pub scroll_y: f64,
    pub progress: f64,
    pub updated_at: f64,
}

impl ReadingProgressEntry {
    pub fn new(scroll_y: f64, progress: f64, updated_at: f64) -> Self {
        let safe_scroll = if scroll_y.is_finite() && scroll_y >= 0.0 {
            scroll_y
        } else {
            0.0
        };
        let safe_progress = if progress.is_finite() {
            progress.clamp(0.0, 1.0)
        } else {
            0.0
        };
        Self {
            scroll_y: safe_scroll,
            progress: safe_progress,
            updated_at,
        }
    }
}

enum ProgressIoCommand {
    Write {
        snapshot: HashMap<String, ReadingProgressEntry>,
        ack: Option<mpsc::Sender<()>>,
    },
    Flush(mpsc::Sender<()>),
}

pub struct ReadingProgressStore {
    storage_path: PathBuf,
    max_entries: usize,
    cache: Mutex<Option<HashMap<String, ReadingProgressEntry>>>,
    io_tx: Option<mpsc::Sender<ProgressIoCommand>>,
    io_thread: Option<JoinHandle<()>>,
}

impl Drop for ReadingProgressStore {
    fn drop(&mut self) {
        drop(self.io_tx.take());
        if let Some(handle) = self.io_thread.take() {
            let _ = handle.join();
        }
    }
}

impl ReadingProgressStore {
    pub fn default_path() -> PathBuf {
        dirs::config_dir()
            .unwrap_or_else(std::env::temp_dir)
            .join("Folio")
            .join("reading_progress.json")
    }

    pub fn default_store() -> Self {
        Self::new(Self::default_path(), 200)
    }

    pub fn new(storage_path: PathBuf, max_entries: usize) -> Self {
        let (tx, rx) = mpsc::channel::<ProgressIoCommand>();
        let path_for_thread = storage_path.clone();
        let handle = std::thread::Builder::new()
            .name("folio-reading-progress-io".to_string())
            .spawn(move || {
                while let Ok(cmd) = rx.recv() {
                    match cmd {
                        ProgressIoCommand::Write { snapshot, ack } => {
                            if let Ok(bytes) = serde_json::to_vec(&snapshot) {
                                let _ = write_bytes_atomic(&path_for_thread, &bytes);
                            }
                            if let Some(ack_tx) = ack {
                                let _ = ack_tx.send(());
                            }
                        }
                        ProgressIoCommand::Flush(ack_tx) => {
                            let _ = ack_tx.send(());
                        }
                    }
                }
            })
            .expect("spawn reading progress io thread");

        Self {
            storage_path,
            max_entries: max_entries.max(1),
            cache: Mutex::new(None),
            io_tx: Some(tx),
            io_thread: Some(handle),
        }
    }

    fn load_entries_locked(
        &self,
        guard: &mut Option<HashMap<String, ReadingProgressEntry>>,
    ) -> HashMap<String, ReadingProgressEntry> {
        if let Some(cached) = guard.as_ref() {
            return cached.clone();
        }
        let loaded = match std::fs::read(&self.storage_path) {
            Ok(bytes) => {
                serde_json::from_slice::<HashMap<String, ReadingProgressEntry>>(&bytes)
                    .unwrap_or_default()
            }
            Err(_) => HashMap::new(),
        };
        *guard = Some(loaded.clone());
        loaded
    }

    fn update_entries_and_enqueue(
        &self,
        normalized_path: &str,
        scroll_y: f64,
        progress: f64,
        timestamp: f64,
        sync_ack: bool,
    ) -> Option<mpsc::Receiver<()>> {
        let mut guard = self.cache.lock().unwrap_or_else(|e| e.into_inner());
        let mut entries = self.load_entries_locked(&mut guard);

        let entry = ReadingProgressEntry::new(scroll_y, progress, timestamp);
        if entry.scroll_y < 20.0 && entry.progress < 0.01 {
            if entries.remove(normalized_path).is_some() {
                *guard = Some(entries.clone());
                return self.enqueue_snapshot(entries, sync_ack);
            }
            return None;
        }

        entries.insert(normalized_path.to_string(), entry);

        if entries.len() > self.max_entries {
            let mut sorted_by_age: Vec<(String, f64)> = entries
                .iter()
                .map(|(k, v)| (k.clone(), v.updated_at))
                .collect();
            sorted_by_age.sort_by(|a, b| a.1.total_cmp(&b.1).then_with(|| a.0.cmp(&b.0)));
            let excess = entries.len() - self.max_entries;
            for (evict_key, _) in sorted_by_age.into_iter().take(excess) {
                entries.remove(&evict_key);
            }
        }

        *guard = Some(entries.clone());
        self.enqueue_snapshot(entries, sync_ack)
    }

    fn enqueue_snapshot(
        &self,
        snapshot: HashMap<String, ReadingProgressEntry>,
        sync_ack: bool,
    ) -> Option<mpsc::Receiver<()>> {
        let tx = self.io_tx.as_ref()?;
        if sync_ack {
            let (ack_tx, ack_rx) = mpsc::channel();
            if tx
                .send(ProgressIoCommand::Write {
                    snapshot,
                    ack: Some(ack_tx),
                })
                .is_ok()
            {
                return Some(ack_rx);
            }
            None
        } else {
            let _ = tx.send(ProgressIoCommand::Write {
                snapshot,
                ack: None,
            });
            None
        }
    }

    pub fn save(&self, file_path: &str, scroll_y: f64, progress: f64, timestamp: Option<f64>) {
        let Some(normalized) = normalize_store_path(file_path) else {
            return;
        };
        let ts = timestamp.unwrap_or_else(now_unix_seconds);
        if let Some(ack_rx) =
            self.update_entries_and_enqueue(&normalized, scroll_y, progress, ts, true)
        {
            let _ = ack_rx.recv();
        }
    }

    pub fn save_async(
        &self,
        file_path: &str,
        scroll_y: f64,
        progress: f64,
        timestamp: Option<f64>,
    ) {
        let Some(normalized) = normalize_store_path(file_path) else {
            return;
        };
        let ts = timestamp.unwrap_or_else(now_unix_seconds);
        let _ = self.update_entries_and_enqueue(&normalized, scroll_y, progress, ts, false);
    }

    pub fn load(&self, file_path: &str) -> Option<ReadingProgressEntry> {
        let normalized = normalize_store_path(file_path)?;
        let mut guard = self.cache.lock().unwrap_or_else(|e| e.into_inner());
        let entries = self.load_entries_locked(&mut guard);
        entries.get(&normalized).cloned()
    }

    pub fn remove(&self, file_path: &str) {
        let Some(normalized) = normalize_store_path(file_path) else {
            return;
        };

        let ack_rx = {
            let mut guard = self.cache.lock().unwrap_or_else(|e| e.into_inner());
            let mut entries = self.load_entries_locked(&mut guard);
            if entries.remove(&normalized).is_some() {
                *guard = Some(entries.clone());
                self.enqueue_snapshot(entries, true)
            } else {
                None
            }
        };

        if let Some(rx) = ack_rx {
            let _ = rx.recv();
        }
    }

    pub fn flush_pending_writes_for_testing(&self) {
        if let Some(tx) = &self.io_tx {
            let (ack_tx, ack_rx) = mpsc::channel();
            if tx.send(ProgressIoCommand::Flush(ack_tx)).is_ok() {
                let _ = ack_rx.recv();
            }
        }
    }
}

// ============================================================================
// RecentDocumentsStore
// ============================================================================

pub struct RecentDocumentsStore {
    storage_path: PathBuf,
    max_entries: usize,
    cache: Mutex<Option<Vec<String>>>,
}

impl RecentDocumentsStore {
    pub fn default_path() -> PathBuf {
        dirs::config_dir()
            .unwrap_or_else(std::env::temp_dir)
            .join("Folio")
            .join("recent_documents.json")
    }

    pub fn default_store() -> Self {
        Self::new(Self::default_path(), 15)
    }

    pub fn new(storage_path: PathBuf, max_entries: usize) -> Self {
        Self {
            storage_path,
            max_entries: max_entries.max(1),
            cache: Mutex::new(None),
        }
    }

    fn load_paths_locked(&self, guard: &mut Option<Vec<String>>) -> Vec<String> {
        if let Some(cached) = guard.as_ref() {
            return cached.clone();
        }
        let loaded = match std::fs::read(&self.storage_path) {
            Ok(bytes) => serde_json::from_slice::<Vec<String>>(&bytes).unwrap_or_default(),
            Err(_) => Vec::new(),
        };
        *guard = Some(loaded.clone());
        loaded
    }

    fn persist_locked(&self, guard: &mut Option<Vec<String>>, paths: Vec<String>) {
        if let Ok(bytes) = serde_json::to_vec(&paths) {
            let _ = write_bytes_atomic(&self.storage_path, &bytes);
        }
        *guard = Some(paths);
    }

    pub fn record(&self, file_path: &Path) {
        let Some(key) = normalize_store_path_from_path(file_path) else {
            return;
        };

        let mut guard = self.cache.lock().unwrap_or_else(|e| e.into_inner());
        let mut paths = self.load_paths_locked(&mut guard);
        paths.retain(|p| p != &key);
        paths.insert(0, key);
        if paths.len() > self.max_entries {
            paths.truncate(self.max_entries);
        }
        self.persist_locked(&mut guard, paths);
    }

    pub fn remove(&self, file_path: &Path) {
        let Some(key) = normalize_store_path_from_path(file_path) else {
            return;
        };

        let mut guard = self.cache.lock().unwrap_or_else(|e| e.into_inner());
        let mut paths = self.load_paths_locked(&mut guard);
        let original_len = paths.len();
        paths.retain(|p| p != &key);
        if paths.len() != original_len {
            self.persist_locked(&mut guard, paths);
        }
    }

    pub fn replace(&self, old_path: &Path, new_path: &Path) {
        let old_key = normalize_store_path_from_path(old_path);
        let Some(new_key) = normalize_store_path_from_path(new_path) else {
            return;
        };

        let mut guard = self.cache.lock().unwrap_or_else(|e| e.into_inner());
        let mut paths = self.load_paths_locked(&mut guard);

        if old_key.as_deref() == Some(new_key.as_str()) {
            if !paths.iter().any(|p| p == &new_key) {
                paths.insert(0, new_key);
                if paths.len() > self.max_entries {
                    paths.truncate(self.max_entries);
                }
                self.persist_locked(&mut guard, paths);
            }
            return;
        }

        if let Some(old_k) = old_key {
            if let Some(idx) = paths.iter().position(|p| p == &old_k) {
                paths[idx] = new_key.clone();
                let mut seen_new = false;
                paths.retain(|p| {
                    if p == &new_key {
                        if !seen_new {
                            seen_new = true;
                            true
                        } else {
                            false
                        }
                    } else {
                        true
                    }
                });
            } else {
                paths.retain(|p| p != &new_key);
                paths.insert(0, new_key);
            }
        } else {
            paths.retain(|p| p != &new_key);
            paths.insert(0, new_key);
        }

        if paths.len() > self.max_entries {
            paths.truncate(self.max_entries);
        }
        self.persist_locked(&mut guard, paths);
    }

    pub fn recent_paths(&self, existing_only: bool) -> Vec<PathBuf> {
        let mut guard = self.cache.lock().unwrap_or_else(|e| e.into_inner());
        let paths = self.load_paths_locked(&mut guard);
        if existing_only {
            paths
                .into_iter()
                .map(PathBuf::from)
                .filter(|p| p.exists())
                .collect()
        } else {
            paths.into_iter().map(PathBuf::from).collect()
        }
    }

    pub fn clear(&self) {
        let mut guard = self.cache.lock().unwrap_or_else(|e| e.into_inner());
        *guard = Some(Vec::new());
        let _ = std::fs::remove_file(&self.storage_path);
    }
}

// ============================================================================
// VersionSnapshotStore
// ============================================================================

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum VersionSnapshotKind {
    Initial,
    AutoSave,
    Manual,
    PreRestore,
}

impl VersionSnapshotKind {
    pub fn display_title(&self) -> String {
        match self {
            Self::Initial => FolioL10n::text("初始基准", "Baseline"),
            Self::AutoSave => FolioL10n::text("自动保存", "Auto-Save"),
            Self::Manual => FolioL10n::text("手动快照", "Manual Snapshot"),
            Self::PreRestore => FolioL10n::text("回滚前备份", "Pre-Restore Backup"),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct VersionSnapshot {
    pub id: String,
    pub timestamp: f64,
    pub label: String,
    pub kind: VersionSnapshotKind,
    #[serde(rename = "contentSHA256")]
    pub content_sha256: String,
    pub byte_count: usize,
    pub char_count: usize,
    pub line_count: usize,
    pub file_name: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase", tag = "outcome", content = "snapshot")]
pub enum VersionSnapshotSaveOutcome {
    Created(VersionSnapshot),
    Deduplicated(VersionSnapshot),
}

enum SnapshotIoCommand {
    Save {
        html: String,
        file_path: PathBuf,
        kind: VersionSnapshotKind,
        label: String,
        has_custom_label: bool,
        timestamp: f64,
        sync_reply: Option<mpsc::Sender<Option<VersionSnapshotSaveOutcome>>>,
        async_completion: Option<Box<dyn FnOnce(Option<VersionSnapshotSaveOutcome>) + Send>>,
    },
    List {
        file_path: PathBuf,
        reply: mpsc::Sender<Vec<VersionSnapshot>>,
    },
    LoadContent {
        id: String,
        file_path: PathBuf,
        reply: mpsc::Sender<Option<String>>,
    },
    Delete {
        id: String,
        file_path: PathBuf,
        reply: mpsc::Sender<()>,
    },
    Clear {
        file_path: PathBuf,
        reply: mpsc::Sender<()>,
    },
    Migrate {
        old_path: PathBuf,
        new_path: PathBuf,
        reply: mpsc::Sender<()>,
    },
    Flush(mpsc::Sender<()>),
}

pub struct VersionSnapshotStore {
    io_tx: Option<mpsc::Sender<SnapshotIoCommand>>,
    io_thread: Option<JoinHandle<()>>,
}

impl Drop for VersionSnapshotStore {
    fn drop(&mut self) {
        drop(self.io_tx.take());
        if let Some(handle) = self.io_thread.take() {
            let _ = handle.join();
        }
    }
}

impl VersionSnapshotStore {
    pub fn default_base_dir() -> PathBuf {
        dirs::data_local_dir()
            .or_else(dirs::config_dir)
            .unwrap_or_else(std::env::temp_dir)
            .join("Folio")
            .join("Snapshots")
    }

    pub fn default_store() -> Self {
        Self::new(Self::default_base_dir(), 30)
    }

    pub fn new(base_directory: PathBuf, max_snapshots_per_document: usize) -> Self {
        let max_snapshots = max_snapshots_per_document.max(1);
        let (tx, rx) = mpsc::channel::<SnapshotIoCommand>();

        let handle = std::thread::Builder::new()
            .name("folio-version-snapshots-io".to_string())
            .spawn(move || {
                while let Ok(cmd) = rx.recv() {
                    match cmd {
                        SnapshotIoCommand::Save {
                            html,
                            file_path,
                            kind,
                            label,
                            has_custom_label,
                            timestamp,
                            sync_reply,
                            async_completion,
                        } => {
                            let outcome = Self::save_snapshot_on_io(
                                &base_directory,
                                max_snapshots,
                                &html,
                                &file_path,
                                kind,
                                &label,
                                has_custom_label,
                                timestamp,
                            );
                            if let Some(reply) = sync_reply {
                                let _ = reply.send(outcome);
                            } else if let Some(cb) = async_completion {
                                cb(outcome);
                            }
                        }
                        SnapshotIoCommand::List { file_path, reply } => {
                            let doc_dir = base_directory.join(Self::document_key(&file_path));
                            let list = Self::read_index(&doc_dir);
                            let _ = reply.send(list);
                        }
                        SnapshotIoCommand::LoadContent {
                            id,
                            file_path,
                            reply,
                        } => {
                            let doc_dir = base_directory.join(Self::document_key(&file_path));
                            let snapshots = Self::read_index(&doc_dir);
                            let content = snapshots.into_iter().find(|s| s.id == id).and_then(|rec| {
                                let safe_name = Path::new(&rec.file_name).file_name()?;
                                let html_path = doc_dir.join(safe_name);
                                std::fs::read_to_string(html_path).ok()
                            });
                            let _ = reply.send(content);
                        }
                        SnapshotIoCommand::Delete {
                            id,
                            file_path,
                            reply,
                        } => {
                            let doc_dir = base_directory.join(Self::document_key(&file_path));
                            let mut snapshots = Self::read_index(&doc_dir);
                            if let Some(idx) = snapshots.iter().position(|s| s.id == id) {
                                let removed = snapshots.remove(idx);
                                if let Some(safe_name) = Path::new(&removed.file_name).file_name() {
                                    let _ = std::fs::remove_file(doc_dir.join(safe_name));
                                }
                                Self::write_index(&snapshots, &doc_dir);
                            }
                            let _ = reply.send(());
                        }
                        SnapshotIoCommand::Clear { file_path, reply } => {
                            let doc_dir = base_directory.join(Self::document_key(&file_path));
                            let _ = std::fs::remove_dir_all(&doc_dir);
                            let _ = reply.send(());
                        }
                        SnapshotIoCommand::Migrate {
                            old_path,
                            new_path,
                            reply,
                        } => {
                            Self::migrate_snapshots_on_io(
                                &base_directory,
                                max_snapshots,
                                &old_path,
                                &new_path,
                            );
                            let _ = reply.send(());
                        }
                        SnapshotIoCommand::Flush(reply) => {
                            let _ = reply.send(());
                        }
                    }
                }
            })
            .expect("spawn version snapshots io thread");

        Self {
            io_tx: Some(tx),
            io_thread: Some(handle),
        }
    }

    pub fn document_key(file_path: &Path) -> String {
        let normalized = normalize_store_path_from_path(file_path)
            .unwrap_or_else(|| file_path.to_string_lossy().into_owned());
        let mut hasher = Sha256::new();
        hasher.update(normalized.as_bytes());
        let digest = hasher.finalize();
        let mut hex = String::with_capacity(64);
        for byte in digest {
            use std::fmt::Write;
            let _ = write!(&mut hex, "{byte:02x}");
        }
        hex
    }

    pub fn save_snapshot(
        &self,
        html: &str,
        file_path: &Path,
        kind: VersionSnapshotKind,
        custom_label: Option<&str>,
        timestamp: Option<f64>,
    ) -> Option<VersionSnapshotSaveOutcome> {
        let trimmed_custom = custom_label.map(str::trim).filter(|s| !s.is_empty());
        let has_custom_label = trimmed_custom.is_some();
        let label = match trimmed_custom {
            Some(custom) => custom.to_string(),
            None => kind.display_title(),
        };
        let ts = timestamp.unwrap_or_else(now_unix_seconds);

        let tx = self.io_tx.as_ref()?;
        let (reply_tx, reply_rx) = mpsc::channel();
        tx.send(SnapshotIoCommand::Save {
            html: html.to_string(),
            file_path: file_path.to_path_buf(),
            kind,
            label,
            has_custom_label,
            timestamp: ts,
            sync_reply: Some(reply_tx),
            async_completion: None,
        })
        .ok()?;
        reply_rx.recv().ok().flatten()
    }

    pub fn save_snapshot_async(
        &self,
        html: String,
        file_path: PathBuf,
        kind: VersionSnapshotKind,
        custom_label: Option<String>,
        timestamp: Option<f64>,
        completion: Option<Box<dyn FnOnce(Option<VersionSnapshotSaveOutcome>) + Send>>,
    ) {
        let trimmed_custom = custom_label
            .as_deref()
            .map(str::trim)
            .filter(|s| !s.is_empty());
        let has_custom_label = trimmed_custom.is_some();
        let label = match trimmed_custom {
            Some(custom) => custom.to_string(),
            None => kind.display_title(),
        };
        let ts = timestamp.unwrap_or_else(now_unix_seconds);

        if let Some(tx) = &self.io_tx {
            let _ = tx.send(SnapshotIoCommand::Save {
                html,
                file_path,
                kind,
                label,
                has_custom_label,
                timestamp: ts,
                sync_reply: None,
                async_completion: completion,
            });
        }
    }

    pub fn list_snapshots(&self, file_path: &Path) -> Vec<VersionSnapshot> {
        let Some(tx) = &self.io_tx else {
            return Vec::new();
        };
        let (reply_tx, reply_rx) = mpsc::channel();
        if tx
            .send(SnapshotIoCommand::List {
                file_path: file_path.to_path_buf(),
                reply: reply_tx,
            })
            .is_err()
        {
            return Vec::new();
        }
        reply_rx.recv().unwrap_or_default()
    }

    pub fn load_snapshot_content(&self, id: &str, file_path: &Path) -> Option<String> {
        let tx = self.io_tx.as_ref()?;
        let (reply_tx, reply_rx) = mpsc::channel();
        tx.send(SnapshotIoCommand::LoadContent {
            id: id.to_string(),
            file_path: file_path.to_path_buf(),
            reply: reply_tx,
        })
        .ok()?;
        reply_rx.recv().ok().flatten()
    }

    pub fn delete_snapshot(&self, id: &str, file_path: &Path) {
        if let Some(tx) = &self.io_tx {
            let (reply_tx, reply_rx) = mpsc::channel();
            if tx
                .send(SnapshotIoCommand::Delete {
                    id: id.to_string(),
                    file_path: file_path.to_path_buf(),
                    reply: reply_tx,
                })
                .is_ok()
            {
                let _ = reply_rx.recv();
            }
        }
    }

    pub fn clear_snapshots(&self, file_path: &Path) {
        if let Some(tx) = &self.io_tx {
            let (reply_tx, reply_rx) = mpsc::channel();
            if tx
                .send(SnapshotIoCommand::Clear {
                    file_path: file_path.to_path_buf(),
                    reply: reply_tx,
                })
                .is_ok()
            {
                let _ = reply_rx.recv();
            }
        }
    }

    pub fn migrate_snapshots(&self, old_path: &Path, new_path: &Path) {
        if let Some(tx) = &self.io_tx {
            let (reply_tx, reply_rx) = mpsc::channel();
            if tx
                .send(SnapshotIoCommand::Migrate {
                    old_path: old_path.to_path_buf(),
                    new_path: new_path.to_path_buf(),
                    reply: reply_tx,
                })
                .is_ok()
            {
                let _ = reply_rx.recv();
            }
        }
    }

    pub fn flush_pending_writes_for_testing(&self) {
        if let Some(tx) = &self.io_tx {
            let (reply_tx, reply_rx) = mpsc::channel();
            if tx.send(SnapshotIoCommand::Flush(reply_tx)).is_ok() {
                let _ = reply_rx.recv();
            }
        }
    }

    // ---- IO Thread Helpers ----

    fn read_index(doc_dir: &Path) -> Vec<VersionSnapshot> {
        let index_path = doc_dir.join("index.json");
        let Ok(bytes) = std::fs::read(index_path) else {
            return Vec::new();
        };
        let Ok(mut snapshots) = serde_json::from_slice::<Vec<VersionSnapshot>>(&bytes) else {
            return Vec::new();
        };
        snapshots.sort_by(|a, b| b.timestamp.total_cmp(&a.timestamp));
        snapshots
    }

    fn write_index(snapshots: &[VersionSnapshot], doc_dir: &Path) {
        if let Ok(bytes) = serde_json::to_vec_pretty(snapshots) {
            let _ = write_bytes_atomic(&doc_dir.join("index.json"), &bytes);
        }
    }

    fn prune_snapshots(snapshots: &mut Vec<VersionSnapshot>, doc_dir: &Path, max_snapshots: usize) {
        while snapshots.len() > max_snapshots {
            let candidate_index = snapshots
                .iter()
                .rposition(|s| s.kind != VersionSnapshotKind::Initial)
                .unwrap_or(snapshots.len() - 1);
            let removed = snapshots.remove(candidate_index);
            if let Some(safe_name) = Path::new(&removed.file_name).file_name() {
                let _ = std::fs::remove_file(doc_dir.join(safe_name));
            }
        }
    }

    #[allow(clippy::too_many_arguments)]
    fn save_snapshot_on_io(
        base_directory: &Path,
        max_snapshots: usize,
        html: &str,
        file_path: &Path,
        kind: VersionSnapshotKind,
        label: &str,
        has_custom_label: bool,
        timestamp: f64,
    ) -> Option<VersionSnapshotSaveOutcome> {
        let data = html.as_bytes();
        let fingerprint = FileContentFingerprint::from_bytes(data);
        let char_count = html.chars().count();
        let line_count = if html.is_empty() {
            0
        } else {
            SourceLineIndex::new(html).line_starts.len()
        };

        let doc_dir = base_directory.join(Self::document_key(file_path));
        let mut snapshots = Self::read_index(&doc_dir);

        if let Some(latest) = snapshots.first() {
            if latest.content_sha256 == fingerprint.sha256_hex
                && (kind != VersionSnapshotKind::Manual || !has_custom_label)
            {
                return Some(VersionSnapshotSaveOutcome::Deduplicated(latest.clone()));
            }
        }

        let id = Uuid::new_v4().to_string();
        let file_name = format!("{id}.html");
        let new_snapshot = VersionSnapshot {
            id,
            timestamp,
            label: label.to_string(),
            kind,
            content_sha256: fingerprint.sha256_hex,
            byte_count: fingerprint.size,
            char_count,
            line_count,
            file_name: file_name.clone(),
        };

        if write_bytes_atomic(&doc_dir.join(&file_name), data).is_err() {
            return None;
        }

        snapshots.insert(0, new_snapshot.clone());
        snapshots.sort_by(|a, b| b.timestamp.total_cmp(&a.timestamp));
        Self::prune_snapshots(&mut snapshots, &doc_dir, max_snapshots);
        Self::write_index(&snapshots, &doc_dir);

        Some(VersionSnapshotSaveOutcome::Created(new_snapshot))
    }

    fn migrate_snapshots_on_io(
        base_directory: &Path,
        max_snapshots: usize,
        old_path: &Path,
        new_path: &Path,
    ) {
        let old_key = Self::document_key(old_path);
        let new_key = Self::document_key(new_path);
        if old_key == new_key {
            return;
        }

        let old_dir = base_directory.join(&old_key);
        let new_dir = base_directory.join(&new_key);

        if !old_dir.is_dir() {
            return;
        }

        if !new_dir.exists() {
            if let Some(parent) = new_dir.parent() {
                let _ = std::fs::create_dir_all(parent);
            }
            if std::fs::rename(&old_dir, &new_dir).is_ok() {
                return;
            }
        }

        // Both directories exist (or rename fallback): merge
        let old_snapshots = Self::read_index(&old_dir);
        let mut new_snapshots = Self::read_index(&new_dir);
        let mut existing_ids: HashSet<String> = new_snapshots.iter().map(|s| s.id.clone()).collect();

        if let Err(_) = std::fs::create_dir_all(&new_dir) {
            return;
        }

        for snap in old_snapshots {
            if let Some(safe_name) = Path::new(&snap.file_name).file_name() {
                let old_html = old_dir.join(safe_name);
                let new_html = new_dir.join(safe_name);
                if old_html.exists() && !new_html.exists() {
                    let _ = std::fs::copy(&old_html, &new_html);
                }
            }
            if existing_ids.insert(snap.id.clone()) {
                new_snapshots.push(snap);
            }
        }

        new_snapshots.sort_by(|a, b| b.timestamp.total_cmp(&a.timestamp));
        Self::prune_snapshots(&mut new_snapshots, &new_dir, max_snapshots);
        Self::write_index(&new_snapshots, &new_dir);
        let _ = std::fs::remove_dir_all(&old_dir);
    }
}

// ============================================================================
// Unit Tests
// ============================================================================

#[cfg(test)]
mod tests {
    use super::{
        normalize_store_path, DocumentTrustStore, ReadingProgressEntry, ReadingProgressStore,
        RecentDocumentsStore, VersionSnapshotKind, VersionSnapshotSaveOutcome,
        VersionSnapshotStore,
    };
    use crate::localization::{AppLanguage, FolioL10n};
    use crate::security_scanner::DocumentSecurityPolicy;
    use std::path::{Path, PathBuf};
    use std::sync::{Arc, Mutex};
    use uuid::Uuid;

    fn make_temp_dir(prefix: &str) -> PathBuf {
        let dir = std::env::temp_dir().join(format!("{prefix}_{}", Uuid::new_v4()));
        std::fs::create_dir_all(&dir).expect("create temp dir");
        dir
    }

    #[test]
    fn test_normalize_store_path_posix_windows_and_unc() {
        assert_eq!(normalize_store_path(""), None);
        assert_eq!(normalize_store_path("   \t\n "), None);
        assert_eq!(
            normalize_store_path("/tmp/docs/../docs/./a.html"),
            Some("/tmp/docs/a.html".to_string())
        );
        assert_eq!(
            normalize_store_path("/tmp/docs/"),
            Some("/tmp/docs".to_string())
        );
        assert_eq!(normalize_store_path("/"), Some("/".to_string()));
        assert_eq!(
            normalize_store_path(r"c:\docs\sub\..\a.html"),
            Some("C:/docs/a.html".to_string())
        );
        assert_eq!(
            normalize_store_path(r"d:\"),
            Some("D:/".to_string())
        );
        assert_eq!(
            normalize_store_path(r"\\server\share\a\..\b.html"),
            Some("//server/share/b.html".to_string())
        );
    }

    // ---- DocumentTrustStore Tests ----

    #[test]
    fn test_document_trust_store_matches_sha_equivalent_paths_and_invalidates() {
        let temp_dir = make_temp_dir("FolioTrustTest");
        let store = DocumentTrustStore::new(temp_dir.join("trust.json"), 300);

        let file_path = Path::new("/tmp/folio/tests/document.html");
        let equivalent_path = Path::new("/tmp/folio/tests/../tests/./document.html");
        let win_path1 = Path::new(r"c:\docs\sub\..\a.html");
        let win_path2 = Path::new(r"C:/docs/a.html");
        let original_sha = "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855";
        let modified_sha = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad";

        assert_eq!(store.decision(file_path, original_sha), None);

        store.save(
            DocumentSecurityPolicy::Isolated,
            file_path,
            original_sha,
            Some(1000.0),
        );
        assert_eq!(
            store.decision(equivalent_path, original_sha),
            Some(DocumentSecurityPolicy::Isolated)
        );
        assert_eq!(store.decision(file_path, modified_sha), None);
        assert_eq!(
            store.decision(Path::new("/tmp/folio/tests/other.html"), original_sha),
            None
        );

        // Windows equivalent paths match
        store.save(
            DocumentSecurityPolicy::Trusted,
            win_path1,
            original_sha,
            Some(1100.0),
        );
        assert_eq!(
            store.decision(win_path2, original_sha),
            Some(DocumentSecurityPolicy::Trusted)
        );

        // Verify persistence across new instance
        let reloaded = DocumentTrustStore::new(temp_dir.join("trust.json"), 300);
        assert_eq!(
            reloaded.decision(equivalent_path, original_sha),
            Some(DocumentSecurityPolicy::Isolated)
        );
        assert_eq!(
            reloaded.decision(win_path2, original_sha),
            Some(DocumentSecurityPolicy::Trusted)
        );

        let _ = std::fs::remove_dir_all(&temp_dir);
    }

    #[test]
    fn test_document_trust_store_migrate_remove_clear_and_lru() {
        let temp_dir = make_temp_dir("FolioTrustLRU");
        let storage = temp_dir.join("trust.json");
        let store = DocumentTrustStore::new(storage.clone(), 2);

        let old_path = Path::new("/tmp/docs/chapter1.html");
        let new_path = Path::new("/tmp/docs/chapter1_renamed.html");
        let sha = "8f434346648f6b96df89dda901c5176b10a6d83961dd3c1ac88b59b2dc327aa4";

        store.save(DocumentSecurityPolicy::ScriptsOnly, old_path, sha, Some(100.0));
        assert_eq!(store.count(), 1);
        assert_eq!(
            store.decision(old_path, sha),
            Some(DocumentSecurityPolicy::ScriptsOnly)
        );

        store.migrate(old_path, new_path);
        assert_eq!(store.count(), 1);
        assert_eq!(store.decision(old_path, sha), None);
        assert_eq!(
            store.decision(new_path, sha),
            Some(DocumentSecurityPolicy::ScriptsOnly)
        );

        store.remove(new_path);
        assert_eq!(store.count(), 0);
        assert_eq!(store.decision(new_path, sha), None);

        // LRU eviction
        let doc1 = Path::new("/tmp/doc1.html");
        let doc2 = Path::new("/tmp/doc2.html");
        let doc3 = Path::new("/tmp/doc3.html");

        store.save(DocumentSecurityPolicy::Isolated, doc1, "sha1", Some(100.0));
        store.save(DocumentSecurityPolicy::ScriptsOnly, doc2, "sha2", Some(200.0));
        assert_eq!(store.count(), 2);

        store.save(DocumentSecurityPolicy::Trusted, doc3, "sha3", Some(300.0));
        assert_eq!(store.count(), 2);
        assert_eq!(store.decision(doc1, "sha1"), None);
        assert_eq!(
            store.decision(doc2, "sha2"),
            Some(DocumentSecurityPolicy::ScriptsOnly)
        );
        assert_eq!(
            store.decision(doc3, "sha3"),
            Some(DocumentSecurityPolicy::Trusted)
        );

        store.clear_all();
        assert_eq!(store.count(), 0);
        assert!(!storage.exists());

        let _ = std::fs::remove_dir_all(&temp_dir);
    }

    // ---- ReadingProgressStore Tests ----

    #[test]
    fn test_reading_progress_store_normalized_clamping_cleanup_lru_and_async() {
        let entry_clamped = ReadingProgressEntry::new(-50.0, 2.5, 100.0);
        assert_eq!(entry_clamped.scroll_y, 0.0);
        assert_eq!(entry_clamped.progress, 1.0);
        let entry_nan = ReadingProgressEntry::new(f64::NAN, f64::INFINITY, 100.0);
        assert_eq!(entry_nan.scroll_y, 0.0);
        assert_eq!(entry_nan.progress, 0.0);

        let temp_dir = make_temp_dir("FolioProgressTest");
        let storage = temp_dir.join("progress.json");

        {
            let store = ReadingProgressStore::new(storage.clone(), 3);
            let base_path = "/tmp/folio/documents/sample.html";
            let eq_path = "/tmp/folio/documents/../documents/./sample.html";

            // Near-top save on non-existent path does NOT create entry or write file
            store.save(base_path, 5.0, 0.002, Some(500.0));
            assert_eq!(store.load(base_path), None);
            assert!(!storage.exists());

            // Save actual progress
            store.save(base_path, 320.0, 0.45, Some(1000.0));
            let loaded = store.load(eq_path).expect("loaded entry");
            assert_eq!(loaded.scroll_y, 320.0);
            assert_eq!(loaded.progress, 0.45);
            assert_eq!(loaded.updated_at, 1000.0);

            // Scroll near top clears existing record
            store.save(base_path, 10.0, 0.005, Some(1010.0));
            assert_eq!(store.load(base_path), None);

            // LRU eviction
            store.save("/tmp/doc1.html", 100.0, 0.2, Some(100.0));
            store.save("/tmp/doc2.html", 200.0, 0.3, Some(200.0));
            store.save("/tmp/doc3.html", 300.0, 0.4, Some(300.0));
            store.save("/tmp/doc4.html", 400.0, 0.5, Some(400.0));
            assert_eq!(store.load("/tmp/doc1.html"), None);
            assert!(store.load("/tmp/doc2.html").is_some());
            assert!(store.load("/tmp/doc3.html").is_some());
            assert!(store.load("/tmp/doc4.html").is_some());

            store.remove("/tmp/doc2.html");
            assert_eq!(store.load("/tmp/doc2.html"), None);

            // Async save: immediately visible in memory, persisted after flush
            let async_path = r"C:\folio\documents\async_guide.html";
            store.save_async(async_path, 680.0, 0.42, Some(2000.0));
            let immediate = store
                .load(r"c:\folio\documents\sub\..\async_guide.html")
                .expect("immediately visible in cache");
            assert_eq!(immediate.scroll_y, 680.0);
            assert_eq!(immediate.progress, 0.42);
            assert_eq!(immediate.updated_at, 2000.0);

            store.flush_pending_writes_for_testing();
        }

        let new_store = ReadingProgressStore::new(storage.clone(), 200);
        let persisted = new_store
            .load("C:/folio/documents/async_guide.html")
            .expect("persisted across instances");
        assert_eq!(persisted.scroll_y, 680.0);
        assert_eq!(persisted.progress, 0.42);
        assert_eq!(persisted.updated_at, 2000.0);

        let _ = std::fs::remove_dir_all(&temp_dir);
    }

    // ---- RecentDocumentsStore Tests ----

    #[test]
    fn test_recent_documents_store_record_replace_filter_and_clear() {
        let temp_dir = make_temp_dir("FolioRecentTest");
        let storage = temp_dir.join("recent.json");

        let store = RecentDocumentsStore::new(storage.clone(), 3);
        let doc_a = Path::new("/tmp/docA.html");
        let doc_b = Path::new("/tmp/docB.html");
        let doc_c = Path::new("/tmp/docC.html");
        let doc_d = Path::new("/tmp/docD.html");

        store.record(doc_a);
        store.record(doc_b);
        store.record(Path::new("/tmp/sub/../docA.html"));
        assert_eq!(
            store.recent_paths(false),
            vec![PathBuf::from("/tmp/docA.html"), PathBuf::from("/tmp/docB.html")]
        );

        store.record(doc_c);
        store.record(doc_d);
        // Order: D, C, A (B evicted at max_entries=3)
        assert_eq!(
            store.recent_paths(false),
            vec![
                PathBuf::from("/tmp/docD.html"),
                PathBuf::from("/tmp/docC.html"),
                PathBuf::from("/tmp/docA.html"),
            ]
        );

        // Replace existing in-place
        let doc_c_renamed = Path::new("/tmp/docC_renamed.html");
        store.replace(doc_c, doc_c_renamed);
        assert_eq!(
            store.recent_paths(false),
            vec![
                PathBuf::from("/tmp/docD.html"),
                PathBuf::from("/tmp/docC_renamed.html"),
                PathBuf::from("/tmp/docA.html"),
            ]
        );

        // Replace non-existing inserts at front and truncates
        let doc_x = Path::new("/tmp/docX.html");
        let doc_x_renamed = Path::new("/tmp/docX_renamed.html");
        store.replace(doc_x, doc_x_renamed);
        assert_eq!(
            store.recent_paths(false),
            vec![
                PathBuf::from("/tmp/docX_renamed.html"),
                PathBuf::from("/tmp/docD.html"),
                PathBuf::from("/tmp/docC_renamed.html"),
            ]
        );

        // Persisted across new instance
        let reloaded = RecentDocumentsStore::new(storage.clone(), 15);
        assert_eq!(reloaded.recent_paths(false).len(), 3);

        // existing_only filters missing files without mutating underlying stored list
        let real_file = temp_dir.join("real.html");
        std::fs::write(&real_file, "<html></html>").expect("write real file");
        reloaded.record(&real_file);

        let existing_only = reloaded.recent_paths(true);
        assert_eq!(existing_only, vec![real_file.clone()]);
        assert_eq!(reloaded.recent_paths(false).len(), 4);

        reloaded.remove(&real_file);
        assert_eq!(reloaded.recent_paths(false).len(), 3);

        reloaded.clear();
        assert!(reloaded.recent_paths(false).is_empty());
        assert!(!storage.exists());

        let _ = std::fs::remove_dir_all(&temp_dir);
    }

    // ---- VersionSnapshotStore Tests ----

    #[test]
    fn test_version_snapshot_store_save_dedup_l10n_and_load() {
        let temp_dir = make_temp_dir("FolioSnapDedup");
        let store = VersionSnapshotStore::new(temp_dir.clone(), 30);
        let file_path = Path::new("/tmp/folio_tests/document.html");
        let html1 = "<html><body><h1>Version 1</h1></body></html>";

        let snap1 = FolioL10n::with_language(AppLanguage::SimplifiedChinese, || {
            let outcome1 = store
                .save_snapshot(html1, file_path, VersionSnapshotKind::Initial, None, Some(100.0))
                .expect("outcome1");
            let VersionSnapshotSaveOutcome::Created(s1) = outcome1 else {
                panic!("expected Created");
            };
            assert_eq!(s1.kind, VersionSnapshotKind::Initial);
            assert_eq!(s1.label, "初始基准");
            assert_eq!(s1.char_count, html1.chars().count());
            assert_eq!(s1.byte_count, html1.len());
            assert_eq!(s1.line_count, 1);

            let outcome2 = store
                .save_snapshot(
                    html1,
                    file_path,
                    VersionSnapshotKind::AutoSave,
                    None,
                    Some(200.0),
                )
                .expect("outcome2");
            assert_eq!(outcome2, VersionSnapshotSaveOutcome::Deduplicated(s1.clone()));
            assert_eq!(store.list_snapshots(file_path).len(), 1);
            s1
        });

        assert_eq!(
            store.load_snapshot_content(&snap1.id, file_path).as_deref(),
            Some(html1)
        );

        let html2 = "<html><body><h1>Version 2</h1>\n<p>Added line</p></body></html>";
        let snap2 = FolioL10n::with_language(AppLanguage::English, || {
            let outcome3 = store
                .save_snapshot(
                    html2,
                    file_path,
                    VersionSnapshotKind::AutoSave,
                    None,
                    Some(300.0),
                )
                .expect("outcome3");
            let VersionSnapshotSaveOutcome::Created(s2) = outcome3 else {
                panic!("expected Created");
            };
            assert_eq!(s2.kind, VersionSnapshotKind::AutoSave);
            assert_eq!(s2.label, "Auto-Save");
            assert_eq!(s2.line_count, 2);

            // Manual without custom label or whitespace-only label deduplicates
            let out4a = store
                .save_snapshot(html2, file_path, VersionSnapshotKind::Manual, None, Some(400.0))
                .expect("out4a");
            assert_eq!(out4a, VersionSnapshotSaveOutcome::Deduplicated(s2.clone()));

            let out4b = store
                .save_snapshot(
                    html2,
                    file_path,
                    VersionSnapshotKind::Manual,
                    Some("   "),
                    Some(500.0),
                )
                .expect("out4b");
            assert_eq!(out4b, VersionSnapshotSaveOutcome::Deduplicated(s2.clone()));

            // Manual with non-empty custom label creates new snapshot even on identical content
            let out5 = store
                .save_snapshot(
                    html2,
                    file_path,
                    VersionSnapshotKind::Manual,
                    Some("里程碑 v1.0"),
                    Some(600.0),
                )
                .expect("out5");
            let VersionSnapshotSaveOutcome::Created(s3) = out5 else {
                panic!("expected Created");
            };
            assert_eq!(s3.label, "里程碑 v1.0");
            assert_eq!(s3.content_sha256, s2.content_sha256);
            assert_eq!(store.list_snapshots(file_path).len(), 3);
            s2
        });

        assert_eq!(
            store.load_snapshot_content(&snap2.id, file_path).as_deref(),
            Some(html2)
        );

        let _ = std::fs::remove_dir_all(&temp_dir);
    }

    #[test]
    fn test_version_snapshot_store_pruning_preserves_initial_and_deletes_files() {
        let temp_dir = make_temp_dir("FolioSnapPrune");
        let store = VersionSnapshotStore::new(temp_dir.clone(), 3);
        let file_path = Path::new("/tmp/folio_tests/pruning_doc.html");
        let doc_dir = temp_dir.join(VersionSnapshotStore::document_key(file_path));

        let VersionSnapshotSaveOutcome::Created(initial) = store
            .save_snapshot(
                "<html>Initial</html>",
                file_path,
                VersionSnapshotKind::Initial,
                None,
                Some(100.0),
            )
            .unwrap()
        else {
            panic!("expected Created");
        };

        let VersionSnapshotSaveOutcome::Created(s1) = store
            .save_snapshot(
                "<html>Auto 1</html>",
                file_path,
                VersionSnapshotKind::AutoSave,
                None,
                Some(200.0),
            )
            .unwrap()
        else {
            panic!("expected Created");
        };
        let VersionSnapshotSaveOutcome::Created(s2) = store
            .save_snapshot(
                "<html>Auto 2</html>",
                file_path,
                VersionSnapshotKind::AutoSave,
                None,
                Some(300.0),
            )
            .unwrap()
        else {
            panic!("expected Created");
        };
        let VersionSnapshotSaveOutcome::Created(s3) = store
            .save_snapshot(
                "<html>Auto 3</html>",
                file_path,
                VersionSnapshotKind::AutoSave,
                None,
                Some(400.0),
            )
            .unwrap()
        else {
            panic!("expected Created");
        };
        let VersionSnapshotSaveOutcome::Created(s4) = store
            .save_snapshot(
                "<html>Auto 4</html>",
                file_path,
                VersionSnapshotKind::AutoSave,
                None,
                Some(500.0),
            )
            .unwrap()
        else {
            panic!("expected Created");
        };

        let list = store.list_snapshots(file_path);
        assert_eq!(list.len(), 3);
        assert!(list.iter().any(|s| s.id == initial.id));
        assert!(list.iter().any(|s| s.id == s3.id));
        assert!(list.iter().any(|s| s.id == s4.id));
        assert!(!list.iter().any(|s| s.id == s1.id));
        assert!(!list.iter().any(|s| s.id == s2.id));

        assert!(doc_dir.join(&initial.file_name).exists());
        assert!(doc_dir.join(&s3.file_name).exists());
        assert!(doc_dir.join(&s4.file_name).exists());
        assert!(!doc_dir.join(&s1.file_name).exists());
        assert!(!doc_dir.join(&s2.file_name).exists());

        let _ = std::fs::remove_dir_all(&temp_dir);
    }

    #[test]
    fn test_version_snapshot_store_migrate_delete_clear_and_async() {
        let temp_dir = make_temp_dir("FolioSnapMigrate");
        let store = VersionSnapshotStore::new(temp_dir.clone(), 2);

        // 1. Simple directory move migration
        let old_path = Path::new("/tmp/folio_tests/original_document.html");
        let new_path = Path::new("/tmp/folio_tests/renamed_document.html");
        let html = "<html><body><h1>Migrated</h1></body></html>";
        let VersionSnapshotSaveOutcome::Created(snap) = store
            .save_snapshot(html, old_path, VersionSnapshotKind::Initial, None, Some(100.0))
            .unwrap()
        else {
            panic!("expected Created");
        };

        store.migrate_snapshots(old_path, new_path);
        assert!(store.list_snapshots(old_path).is_empty());
        let migrated_list = store.list_snapshots(new_path);
        assert_eq!(migrated_list.len(), 1);
        assert_eq!(migrated_list[0].id, snap.id);
        assert_eq!(
            store.load_snapshot_content(&snap.id, new_path).as_deref(),
            Some(html)
        );

        // 2. Dual-directory merge migration with Initial-preserving pruning
        let merge_old = Path::new("/tmp/folio_tests/merge_old.html");
        let merge_new = Path::new("/tmp/folio_tests/merge_new.html");
        store.save_snapshot(
            "<html>old-init</html>",
            merge_old,
            VersionSnapshotKind::Initial,
            None,
            Some(10.0),
        );
        store.save_snapshot(
            "<html>old-auto</html>",
            merge_old,
            VersionSnapshotKind::AutoSave,
            None,
            Some(20.0),
        );
        store.save_snapshot(
            "<html>new-auto</html>",
            merge_new,
            VersionSnapshotKind::AutoSave,
            None,
            Some(30.0),
        );
        store.migrate_snapshots(merge_old, merge_new);
        assert!(store.list_snapshots(merge_old).is_empty());
        let merged = store.list_snapshots(merge_new);
        assert_eq!(merged.len(), 2);
        assert!(merged.iter().any(|s| s.kind == VersionSnapshotKind::Initial));
        assert!(merged
            .iter()
            .any(|s| store.load_snapshot_content(&s.id, merge_new).as_deref() == Some("<html>new-auto</html>")));

        // 3. Delete and clear
        let first_id = merged[0].id.clone();
        store.delete_snapshot(&first_id, merge_new);
        assert_eq!(store.list_snapshots(merge_new).len(), 1);
        assert_eq!(store.load_snapshot_content(&first_id, merge_new), None);

        store.clear_snapshots(merge_new);
        assert!(store.list_snapshots(merge_new).is_empty());

        // 4. Async save + completion + flush
        let async_path = PathBuf::from("/tmp/folio_tests/async_doc.html");
        let async_html = "<html><body>Async Snapshot Content</body></html>".to_string();
        let captured = Arc::new(Mutex::new(None));
        let captured_clone = Arc::clone(&captured);

        store.save_snapshot_async(
            async_html.clone(),
            async_path.clone(),
            VersionSnapshotKind::Manual,
            Some("Async Label".to_string()),
            Some(999.0),
            Some(Box::new(move |outcome| {
                *captured_clone.lock().unwrap() = outcome;
            })),
        );
        store.flush_pending_writes_for_testing();

        let callback_outcome = captured.lock().unwrap().clone();
        assert!(matches!(
            callback_outcome,
            Some(VersionSnapshotSaveOutcome::Created(_))
        ));
        let async_list = store.list_snapshots(&async_path);
        assert_eq!(async_list.len(), 1);
        assert_eq!(async_list[0].label, "Async Label");
        assert_eq!(
            store
                .load_snapshot_content(&async_list[0].id, &async_path)
                .as_deref(),
            Some(async_html.as_str())
        );

        let _ = std::fs::remove_dir_all(&temp_dir);
    }
}
