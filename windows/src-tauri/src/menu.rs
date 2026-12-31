use crate::bridge::{FolderFileDto, SourceSyncPayload};
use crate::bridge_assets;
use crate::doc_webview::{
    self, DocHostHooks, EVENT_SOURCE_SYNC, EVENT_TOAST,
};
use crate::document::{ContentUpdateOrigin, DocumentSession, SessionRegistry};
use crate::export;
use folio_core::{
    DroppedFileFilter, FileRenameHelper, FolioL10n, HtmlRoundTripper, ImageAssetHelper,
    ImageInsertMode, SingleFileBundler, SummaryTemplates, VersionSnapshotKind,
    VersionSnapshotSaveOutcome, WindowTabCycleMath, WorkspaceLayoutMode, ZoomMath,
};
use serde::{Deserialize, Serialize};
use std::collections::{HashMap, HashSet};
use std::path::{Path, PathBuf};
use std::sync::{Mutex, OnceLock};
use std::time::{SystemTime, UNIX_EPOCH};
use tauri::menu::{CheckMenuItem, MenuBuilder, MenuItem, SubmenuBuilder};
use tauri::{AppHandle, Manager};
use tauri_plugin_dialog::{DialogExt, MessageDialogButtons, MessageDialogKind, MessageDialogResult};

pub const EVENT_MENU_ACTION: &str = "workspace://menu-action";

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct MenuActionPayload {
    pub win_label: String,
    pub action: String,
}

pub mod ids {
    pub const APP_ABOUT: &str = "app_about";
    pub const APP_SETTINGS: &str = "app_settings";
    pub const APP_QUIT: &str = "app_quit";

    pub const FILE_NEW: &str = "file_new";
    pub const FILE_NEW_TEMPLATE: &str = "file_new_template";
    pub const FILE_OPEN: &str = "file_open";
    pub const FILE_OPEN_FOLDER: &str = "file_open_folder";
    pub const FILE_CLEAR_RECENT: &str = "file_clear_recent";
    pub const RECENT_PREFIX: &str = "recent:";
    pub const FILE_CLOSE: &str = "file_close";
    pub const FILE_SAVE: &str = "file_save";
    pub const FILE_SAVE_AS: &str = "file_save_as";
    pub const FILE_CREATE_SNAPSHOT: &str = "file_create_snapshot";
    pub const FILE_VERSION_HISTORY: &str = "file_version_history";
    pub const FILE_EXPORT_PDF: &str = "file_export_pdf";
    pub const FILE_EXPORT_PNG: &str = "file_export_png";
    pub const FILE_BUNDLE_HTML: &str = "file_bundle_html";
    pub const FILE_PRINT: &str = "file_print";

    pub const EDIT_UNDO: &str = "edit_undo";
    pub const EDIT_REDO: &str = "edit_redo";
    pub const EDIT_PASTE_PLAIN: &str = "edit_paste_plain";
    pub const EDIT_FIND: &str = "edit_find";
    pub const EDIT_FIND_REPLACE: &str = "edit_find_replace";
    pub const EDIT_FIND_NEXT: &str = "edit_find_next";
    pub const EDIT_FIND_PREV: &str = "edit_find_prev";
    pub const EDIT_TOGGLE_COMMENT: &str = "edit_toggle_comment";

    pub const FORMAT_BOLD: &str = "format_bold";
    pub const FORMAT_ITALIC: &str = "format_italic";
    pub const FORMAT_UNDERLINE: &str = "format_underline";
    pub const FORMAT_STRIKETHROUGH: &str = "format_strikethrough";
    pub const FORMAT_CODE: &str = "format_code";
    pub const FORMAT_HIGHLIGHT: &str = "format_highlight";
    pub const FORMAT_LINK: &str = "format_link";
    pub const FORMAT_CLEAR: &str = "format_clear";

    pub const INSERT_H1: &str = "insert_h1";
    pub const INSERT_H2: &str = "insert_h2";
    pub const INSERT_H3: &str = "insert_h3";
    pub const INSERT_PARAGRAPH: &str = "insert_p";
    pub const INSERT_UL: &str = "insert_ul";
    pub const INSERT_OL: &str = "insert_ol";
    pub const INSERT_TODO: &str = "insert_todo";
    pub const INSERT_CALLOUT: &str = "insert_callout";
    pub const INSERT_CODE: &str = "insert_code";
    pub const INSERT_TABLE: &str = "insert_table";
    pub const INSERT_DETAILS: &str = "insert_details";
    pub const INSERT_HR: &str = "insert_hr";
    pub const INSERT_IMAGE: &str = "insert_image";

    pub const VIEW_SOURCE: &str = "view_source";
    pub const VIEW_SPLIT: &str = "view_split";
    pub const VIEW_READ: &str = "view_read";
    pub const VIEW_TOGGLE_EDIT: &str = "view_toggle_edit";
    pub const VIEW_NAV_BACK: &str = "view_nav_back";
    pub const VIEW_NAV_FORWARD: &str = "view_nav_forward";
    pub const VIEW_TOGGLE_SIDEBAR: &str = "view_toggle_sidebar";
    pub const VIEW_TOGGLE_INSPECTOR: &str = "view_toggle_inspector";
    pub const VIEW_TOGGLE_DESIGN_OVERLAY: &str = "view_toggle_design_overlay";
    pub const VIEW_ZOOM_IN: &str = "view_zoom_in";
    pub const VIEW_ZOOM_OUT: &str = "view_zoom_out";
    pub const VIEW_ZOOM_RESET: &str = "view_zoom_reset";

    pub const WIN_CYCLE_NEXT: &str = "win_cycle_next";
    pub const WIN_CYCLE_PREV: &str = "win_cycle_prev";
    pub const WIN_SELECT_PREFIX: &str = "win_select:";

    pub const HELP_QUICK_GUIDE: &str = "help_quick_guide";
}

const DEFAULT_HIGHLIGHT_COLOR: &str = "rgba(250, 204, 21, 0.35)";

static RECENT_MENU_PATHS: OnceLock<Mutex<Vec<PathBuf>>> = OnceLock::new();
static CLOSING_PROMPTS: OnceLock<Mutex<HashSet<String>>> = OnceLock::new();

fn recent_menu_cache() -> &'static Mutex<Vec<PathBuf>> {
    RECENT_MENU_PATHS.get_or_init(|| Mutex::new(Vec::new()))
}

fn closing_prompts_set() -> &'static Mutex<HashSet<String>> {
    CLOSING_PROMPTS.get_or_init(|| Mutex::new(HashSet::new()))
}

struct ClosingPromptGuard {
    win_label: String,
}

impl ClosingPromptGuard {
    fn acquire(win_label: &str) -> Option<Self> {
        let mut guard = closing_prompts_set()
            .lock()
            .unwrap_or_else(|e| e.into_inner());
        if !guard.insert(win_label.to_string()) {
            return None;
        }
        Some(Self {
            win_label: win_label.to_string(),
        })
    }
}

impl Drop for ClosingPromptGuard {
    fn drop(&mut self) {
        let mut guard = closing_prompts_set()
            .lock()
            .unwrap_or_else(|e| e.into_inner());
        guard.remove(&self.win_label);
    }
}

pub fn format_recent_menu_labels(paths: &[PathBuf]) -> Vec<String> {
    let mut name_counts: HashMap<String, usize> = HashMap::new();
    for path in paths {
        let name = path
            .file_name()
            .map(|n| n.to_string_lossy().into_owned())
            .unwrap_or_else(|| path.to_string_lossy().into_owned());
        *name_counts.entry(name).or_insert(0) += 1;
    }

    paths
        .iter()
        .map(|path| {
            let file_name = path
                .file_name()
                .map(|n| n.to_string_lossy().into_owned())
                .unwrap_or_else(|| path.to_string_lossy().into_owned());
            if name_counts.get(&file_name).copied().unwrap_or(0) > 1 {
                let parent_dir = path
                    .parent()
                    .and_then(|p| p.file_name())
                    .map(|n| n.to_string_lossy().into_owned())
                    .filter(|s| !s.is_empty())
                    .unwrap_or_else(|| {
                        path.parent()
                            .map(|p| p.to_string_lossy().into_owned())
                            .unwrap_or_default()
                    });
                if parent_dir.is_empty() {
                    file_name
                } else {
                    format!("{file_name} — {parent_dir}")
                }
            } else {
                file_name
            }
        })
        .collect()
}

pub fn menu_action_for_shortcut(shortcut: &str) -> Option<&'static str> {
    match shortcut {
        "save" => Some(ids::FILE_SAVE),
        "save_as" => Some(ids::FILE_SAVE_AS),
        "new_window" => Some(ids::FILE_NEW),
        "open_file" => Some(ids::FILE_OPEN),
        "close_window" => Some(ids::FILE_CLOSE),
        "print" => Some(ids::FILE_PRINT),
        "mode_read" => Some(ids::VIEW_READ),
        "mode_split" => Some(ids::VIEW_SPLIT),
        "mode_source" => Some(ids::VIEW_SOURCE),
        "toggle_edit" => Some(ids::VIEW_TOGGLE_EDIT),
        "find" => Some(ids::EDIT_FIND),
        "find_replace" => Some(ids::EDIT_FIND_REPLACE),
        "toggle_inspector" => Some(ids::VIEW_TOGGLE_INSPECTOR),
        "toggle_sidebar" => Some(ids::VIEW_TOGGLE_SIDEBAR),
        "zoom_in" => Some(ids::VIEW_ZOOM_IN),
        "zoom_out" => Some(ids::VIEW_ZOOM_OUT),
        "zoom_reset" => Some(ids::VIEW_ZOOM_RESET),
        "next_window" => Some(ids::WIN_CYCLE_NEXT),
        "prev_window" => Some(ids::WIN_CYCLE_PREV),
        "nav_back" => Some(ids::VIEW_NAV_BACK),
        "nav_forward" => Some(ids::VIEW_NAV_FORWARD),
        "undo" => Some(ids::EDIT_UNDO),
        "redo" => Some(ids::EDIT_REDO),
        "toggle_design_overlay" => Some(ids::VIEW_TOGGLE_DESIGN_OVERLAY),
        "version_history" => Some(ids::FILE_VERSION_HISTORY),
        "create_snapshot" => Some(ids::FILE_CREATE_SNAPSHOT),
        "new_from_template" => Some(ids::FILE_NEW_TEMPLATE),
        "open_folder" => Some(ids::FILE_OPEN_FOLDER),
        "find_next" => Some(ids::EDIT_FIND_NEXT),
        "find_prev" => Some(ids::EDIT_FIND_PREV),
        "open_settings" => Some(ids::APP_SETTINGS),
        "quick_guide" => Some(ids::HELP_QUICK_GUIDE),
        "quit" => Some(ids::APP_QUIT),
        _ => None,
    }
}

pub fn filter_cli_html_paths<I, S>(args: I) -> Vec<PathBuf>
where
    I: IntoIterator<Item = S>,
    S: AsRef<str>,
{
    let raw_candidates: Vec<String> = args
        .into_iter()
        .filter_map(|arg| {
            let trimmed = arg.as_ref().trim();
            if trimmed.is_empty() || trimmed.starts_with('-') {
                None
            } else {
                Some(trimmed.to_string())
            }
        })
        .collect();

    let extracted = DroppedFileFilter::extract_html_file_paths(&raw_candidates);
    let mut seen_canon: HashSet<String> = HashSet::new();
    let mut result = Vec::new();

    for path in extracted {
        if !path.is_file() {
            continue;
        }
        let key = std::fs::canonicalize(&path)
            .unwrap_or_else(|_| path.clone())
            .to_string_lossy()
            .into_owned();
        if seen_canon.insert(key) {
            result.push(path);
        }
    }
    result
}

pub fn compute_status_text(layout_mode: WorkspaceLayoutMode, is_visual_editing: bool) -> String {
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

pub fn quick_guide_text() -> (String, String) {
    let title = FolioL10n::text("Folio HTML 总结编辑器", "Folio HTML Summary Editor");
    let body = FolioL10n::text(
        "快捷键与交互速查：\n\
        • Ctrl+1 / Ctrl+2 / Ctrl+3：源码模式 / 分屏模式 / 阅读模式\n\
        • Ctrl+E：切换可视化编辑模式\n\
        • Ctrl+Alt+H / Ctrl+Alt+S：历史版本与 Diff 对比 / 创建版本快照\n\
        • 双击正文（阅读模式）：直接进入编辑并定位光标\n\
        • 点击图片（编辑模式）：弹出图片编辑工具栏与透明 PNG 导出\n\
        • Ctrl + 点击：支持预览 ↔ 源码双向定位（且源码区右键支持「在预览中定位」）\n\
        • Ctrl+F / Ctrl+H：查找 / 查找和替换\n\
        • Ctrl+G / Ctrl+Shift+G：查找下一处 / 查找上一处\n\
        • Ctrl+/：源码切换注释\n\
        • Ctrl+B / Ctrl+I / Ctrl+U / Ctrl+K：粗体 / 斜体 / 下划线 / 插入链接\n\
        • Ctrl+Tab / Ctrl+Shift+Tab（或 Ctrl+` / Ctrl+Shift+`）：切换下一个 / 上一个文档窗口\n\
        • Ctrl+Shift+V：粘贴并匹配样式（纯文本粘贴）\n\
        • Alt+[ / Alt+]：阅读后退 / 前进\n\
        • Ctrl+Shift+B / Ctrl+Shift+I：切换左侧栏 / 切换右侧检查器\n\
        • Ctrl+Alt+B：显示/隐藏画布元素线框与盒模型\n\
        • Ctrl+= / Ctrl+- / Ctrl+0：放大 / 缩小 / 实际大小\n\
        • F1：打开快速指南\n\
        • 文件菜单支持「打包为单文件 HTML」与「导出为高清长图 PNG」",
        "Shortcuts & Interactions Quick Reference:\n\
        • Ctrl+1 / Ctrl+2 / Ctrl+3: Source Mode / Split Mode / Read Mode\n\
        • Ctrl+E: Toggle Visual Editing Mode\n\
        • Ctrl+Alt+H / Ctrl+Alt+S: Version History & Diff / Create Version Snapshot\n\
        • Double-click body (Read Mode): Enter editing and position cursor\n\
        • Click image (Edit Mode): Show image toolbar and transparent PNG export\n\
        • Ctrl + Click: Bidirectional preview ↔ source navigation (and right-click \"Locate in Preview\")\n\
        • Ctrl+F / Ctrl+H: Find / Find and Replace\n\
        • Ctrl+G / Ctrl+Shift+G: Find Next / Find Previous\n\
        • Ctrl+/: Toggle comment in source\n\
        • Ctrl+B / Ctrl+I / Ctrl+U / Ctrl+K: Bold / Italic / Underline / Insert Link\n\
        • Ctrl+Tab / Ctrl+Shift+Tab (or Ctrl+` / Ctrl+Shift+`): Cycle document windows\n\
        • Ctrl+Shift+V: Paste and Match Style (plain text)\n\
        • Alt+[ / Alt+]: Navigate Back / Forward\n\
        • Ctrl+Shift+B / Ctrl+Shift+I: Toggle Sidebar / Toggle Inspector\n\
        • Ctrl+Alt+B: Show / Hide Canvas Element Wireframe & Box Model\n\
        • Ctrl+= / Ctrl+- / Ctrl+0: Zoom In / Zoom Out / Actual Size\n\
        • F1: Open Quick Guide\n\
        • File menu supports \"Bundle as Single-File HTML\" and \"Export as Full-Page PNG\"",
    );
    (title, body)
}

#[derive(Default)]
struct MenuSnapshot {
    focused_win: Option<String>,
    design_checked: bool,
    open_windows: Vec<(String, String, bool)>,
    recent_paths: Vec<PathBuf>,
}

fn collect_menu_snapshot(app: &AppHandle) -> MenuSnapshot {
    let Some(reg) = app.try_state::<SessionRegistry>() else {
        return MenuSnapshot::default();
    };
    let focused = reg.focused_or_first_win_label();
    let design_checked = focused
        .as_deref()
        .and_then(|wl| reg.with_session(wl, |s| s.is_design_overlay_enabled))
        .unwrap_or_else(|| reg.stores().preferences.show_design_overlay());

    let ordered = reg.ordered_win_labels();
    let mut open_windows = Vec::with_capacity(ordered.len());
    for wl in ordered {
        let title = reg
            .with_session(&wl, |s| {
                if s.dirty {
                    format!("{} *", s.title)
                } else {
                    s.title.clone()
                }
            })
            .unwrap_or_else(|| wl.clone());
        let is_focused = focused.as_deref() == Some(wl.as_str());
        open_windows.push((wl, title, is_focused));
    }

    let recent_paths = reg.stores().recent.recent_paths(true);
    MenuSnapshot {
        focused_win: focused,
        design_checked,
        open_windows,
        recent_paths,
    }
}

pub fn rebuild_app_menu(app: &AppHandle) -> Result<(), String> {
    let snap = collect_menu_snapshot(app);
    {
        let mut cache = recent_menu_cache()
            .lock()
            .unwrap_or_else(|e| e.into_inner());
        *cache = snap.recent_paths.clone();
    }

    let map_err = |e: tauri::Error| format!("Menu construction error: {e}");

    // 1. App Submenu (Folio)
    let app_about = MenuItem::with_id(
        app,
        ids::APP_ABOUT,
        FolioL10n::text("关于 Folio", "About Folio"),
        true,
        None::<&str>,
    )
    .map_err(map_err)?;
    let app_settings = MenuItem::with_id(
        app,
        ids::APP_SETTINGS,
        FolioL10n::text("偏好设置...", "Settings..."),
        true,
        Some("CmdOrCtrl+Comma"),
    )
    .map_err(map_err)?;
    let app_quit = MenuItem::with_id(
        app,
        ids::APP_QUIT,
        FolioL10n::text("退出 Folio", "Quit Folio"),
        true,
        Some("CmdOrCtrl+Q"),
    )
    .map_err(map_err)?;

    let app_sub = SubmenuBuilder::new(app, "Folio")
        .item(&app_about)
        .separator()
        .item(&app_settings)
        .separator()
        .item(&app_quit)
        .build()
        .map_err(map_err)?;

    // 2. File Submenu
    let file_new = MenuItem::with_id(
        app,
        ids::FILE_NEW,
        FolioL10n::text("新建空白文档", "New Blank Document"),
        true,
        Some("CmdOrCtrl+N"),
    )
    .map_err(map_err)?;
    let file_new_template = MenuItem::with_id(
        app,
        ids::FILE_NEW_TEMPLATE,
        FolioL10n::text("从模板新建...", "New from Template..."),
        true,
        Some("CmdOrCtrl+Shift+N"),
    )
    .map_err(map_err)?;
    let file_open = MenuItem::with_id(
        app,
        ids::FILE_OPEN,
        FolioL10n::text("打开...", "Open..."),
        true,
        Some("CmdOrCtrl+O"),
    )
    .map_err(map_err)?;
    let file_open_folder = MenuItem::with_id(
        app,
        ids::FILE_OPEN_FOLDER,
        FolioL10n::text("打开文件夹...", "Open Folder..."),
        true,
        Some("CmdOrCtrl+Shift+O"),
    )
    .map_err(map_err)?;

    let mut recent_sub_builder =
        SubmenuBuilder::new(app, FolioL10n::text("打开最近", "Open Recent"));
    if snap.recent_paths.is_empty() {
        let empty = MenuItem::with_id(
            app,
            "recent_empty",
            FolioL10n::text("无最近打开的文档", "No Recent Documents"),
            false,
            None::<&str>,
        )
        .map_err(map_err)?;
        recent_sub_builder = recent_sub_builder.item(&empty);
    } else {
        let labels = format_recent_menu_labels(&snap.recent_paths);
        for (idx, label) in labels.into_iter().enumerate() {
            let item = MenuItem::with_id(
                app,
                format!("{}{idx}", ids::RECENT_PREFIX),
                label,
                true,
                None::<&str>,
            )
            .map_err(map_err)?;
            recent_sub_builder = recent_sub_builder.item(&item);
        }
    }
    let clear_recent = MenuItem::with_id(
        app,
        ids::FILE_CLEAR_RECENT,
        FolioL10n::text("清除菜单", "Clear Menu"),
        !snap.recent_paths.is_empty(),
        None::<&str>,
    )
    .map_err(map_err)?;
    let recent_sub = recent_sub_builder
        .separator()
        .item(&clear_recent)
        .build()
        .map_err(map_err)?;

    let file_close = MenuItem::with_id(
        app,
        ids::FILE_CLOSE,
        FolioL10n::text("关闭", "Close"),
        true,
        Some("CmdOrCtrl+W"),
    )
    .map_err(map_err)?;
    let file_save = MenuItem::with_id(
        app,
        ids::FILE_SAVE,
        FolioL10n::text("保存", "Save"),
        true,
        Some("CmdOrCtrl+S"),
    )
    .map_err(map_err)?;
    let file_save_as = MenuItem::with_id(
        app,
        ids::FILE_SAVE_AS,
        FolioL10n::text("另存为...", "Save As..."),
        true,
        Some("CmdOrCtrl+Shift+S"),
    )
    .map_err(map_err)?;
    let file_create_snapshot = MenuItem::with_id(
        app,
        ids::FILE_CREATE_SNAPSHOT,
        FolioL10n::text("创建版本快照", "Create Version Snapshot"),
        true,
        Some("Ctrl+Alt+S"),
    )
    .map_err(map_err)?;
    let file_version_history = MenuItem::with_id(
        app,
        ids::FILE_VERSION_HISTORY,
        FolioL10n::text("历史版本与对比...", "Version History & Diff..."),
        true,
        Some("Ctrl+Alt+H"),
    )
    .map_err(map_err)?;
    let file_export_pdf = MenuItem::with_id(
        app,
        ids::FILE_EXPORT_PDF,
        FolioL10n::text("导出为 PDF...", "Export as PDF..."),
        true,
        None::<&str>,
    )
    .map_err(map_err)?;
    let file_export_png = MenuItem::with_id(
        app,
        ids::FILE_EXPORT_PNG,
        FolioL10n::text("导出为高清长图 PNG...", "Export as Full-Page PNG..."),
        true,
        None::<&str>,
    )
    .map_err(map_err)?;
    let file_bundle_html = MenuItem::with_id(
        app,
        ids::FILE_BUNDLE_HTML,
        FolioL10n::text("打包为单文件 HTML...", "Bundle as Single-File HTML..."),
        true,
        None::<&str>,
    )
    .map_err(map_err)?;
    let file_print = MenuItem::with_id(
        app,
        ids::FILE_PRINT,
        FolioL10n::text("打印...", "Print..."),
        true,
        Some("CmdOrCtrl+P"),
    )
    .map_err(map_err)?;

    let file_sub = SubmenuBuilder::new(app, FolioL10n::text("文件", "File"))
        .item(&file_new)
        .item(&file_new_template)
        .item(&file_open)
        .item(&file_open_folder)
        .item(&recent_sub)
        .separator()
        .item(&file_close)
        .item(&file_save)
        .item(&file_save_as)
        .separator()
        .item(&file_create_snapshot)
        .item(&file_version_history)
        .separator()
        .item(&file_export_pdf)
        .item(&file_export_png)
        .item(&file_bundle_html)
        .item(&file_print)
        .build()
        .map_err(map_err)?;

    // 3. Edit Submenu
    let edit_undo = MenuItem::with_id(
        app,
        ids::EDIT_UNDO,
        FolioL10n::text("撤销", "Undo"),
        true,
        None::<&str>,
    )
    .map_err(map_err)?;
    let edit_redo = MenuItem::with_id(
        app,
        ids::EDIT_REDO,
        FolioL10n::text("重做", "Redo"),
        true,
        None::<&str>,
    )
    .map_err(map_err)?;
    let edit_paste_plain = MenuItem::with_id(
        app,
        ids::EDIT_PASTE_PLAIN,
        FolioL10n::text("粘贴并匹配样式", "Paste and Match Style"),
        true,
        Some("CmdOrCtrl+Shift+V"),
    )
    .map_err(map_err)?;
    let edit_find = MenuItem::with_id(
        app,
        ids::EDIT_FIND,
        FolioL10n::text("查找...", "Find..."),
        true,
        Some("CmdOrCtrl+F"),
    )
    .map_err(map_err)?;
    let edit_find_replace = MenuItem::with_id(
        app,
        ids::EDIT_FIND_REPLACE,
        FolioL10n::text("查找和替换...", "Find and Replace..."),
        true,
        Some("CmdOrCtrl+H"),
    )
    .map_err(map_err)?;
    let edit_find_next = MenuItem::with_id(
        app,
        ids::EDIT_FIND_NEXT,
        FolioL10n::text("查找下一个", "Find Next"),
        true,
        Some("CmdOrCtrl+G"),
    )
    .map_err(map_err)?;
    let edit_find_prev = MenuItem::with_id(
        app,
        ids::EDIT_FIND_PREV,
        FolioL10n::text("查找上一个", "Find Previous"),
        true,
        Some("CmdOrCtrl+Shift+G"),
    )
    .map_err(map_err)?;
    let edit_toggle_comment = MenuItem::with_id(
        app,
        ids::EDIT_TOGGLE_COMMENT,
        FolioL10n::text("切换注释", "Toggle Comment"),
        true,
        None::<&str>,
    )
    .map_err(map_err)?;

    let edit_sub = SubmenuBuilder::new(app, FolioL10n::text("编辑", "Edit"))
        .item(&edit_undo)
        .item(&edit_redo)
        .separator()
        .cut_with_text(FolioL10n::text("剪切", "Cut"))
        .copy_with_text(FolioL10n::text("复制", "Copy"))
        .paste_with_text(FolioL10n::text("粘贴", "Paste"))
        .item(&edit_paste_plain)
        .select_all_with_text(FolioL10n::text("全选", "Select All"))
        .separator()
        .item(&edit_find)
        .item(&edit_find_replace)
        .item(&edit_find_next)
        .item(&edit_find_prev)
        .separator()
        .item(&edit_toggle_comment)
        .build()
        .map_err(map_err)?;

    // 4. Format Submenu (accelerators omitted so CodeMirror/doc WebView keep focus-local bindings)
    let fmt_bold = MenuItem::with_id(
        app,
        ids::FORMAT_BOLD,
        FolioL10n::text("粗体", "Bold"),
        true,
        None::<&str>,
    )
    .map_err(map_err)?;
    let fmt_italic = MenuItem::with_id(
        app,
        ids::FORMAT_ITALIC,
        FolioL10n::text("斜体", "Italic"),
        true,
        None::<&str>,
    )
    .map_err(map_err)?;
    let fmt_underline = MenuItem::with_id(
        app,
        ids::FORMAT_UNDERLINE,
        FolioL10n::text("下划线", "Underline"),
        true,
        None::<&str>,
    )
    .map_err(map_err)?;
    let fmt_strike = MenuItem::with_id(
        app,
        ids::FORMAT_STRIKETHROUGH,
        FolioL10n::text("删除线", "Strikethrough"),
        true,
        None::<&str>,
    )
    .map_err(map_err)?;
    let fmt_code = MenuItem::with_id(
        app,
        ids::FORMAT_CODE,
        FolioL10n::text("行内代码", "Inline Code"),
        true,
        None::<&str>,
    )
    .map_err(map_err)?;
    let fmt_highlight = MenuItem::with_id(
        app,
        ids::FORMAT_HIGHLIGHT,
        FolioL10n::text("高亮标记", "Highlight"),
        true,
        None::<&str>,
    )
    .map_err(map_err)?;
    let fmt_link = MenuItem::with_id(
        app,
        ids::FORMAT_LINK,
        FolioL10n::text("插入链接...", "Insert Link..."),
        true,
        None::<&str>,
    )
    .map_err(map_err)?;
    let fmt_clear = MenuItem::with_id(
        app,
        ids::FORMAT_CLEAR,
        FolioL10n::text("清除格式", "Clear Formatting"),
        true,
        None::<&str>,
    )
    .map_err(map_err)?;

    let format_sub = SubmenuBuilder::new(app, FolioL10n::text("格式", "Format"))
        .item(&fmt_bold)
        .item(&fmt_italic)
        .item(&fmt_underline)
        .item(&fmt_strike)
        .item(&fmt_code)
        .item(&fmt_highlight)
        .item(&fmt_link)
        .separator()
        .item(&fmt_clear)
        .build()
        .map_err(map_err)?;

    // 5. Insert Submenu
    let ins_h1 = MenuItem::with_id(app, ids::INSERT_H1, FolioL10n::text("一级标题 (H1)", "Heading 1 (H1)"), true, None::<&str>).map_err(map_err)?;
    let ins_h2 = MenuItem::with_id(app, ids::INSERT_H2, FolioL10n::text("二级标题 (H2)", "Heading 2 (H2)"), true, None::<&str>).map_err(map_err)?;
    let ins_h3 = MenuItem::with_id(app, ids::INSERT_H3, FolioL10n::text("三级标题 (H3)", "Heading 3 (H3)"), true, None::<&str>).map_err(map_err)?;
    let ins_p = MenuItem::with_id(app, ids::INSERT_PARAGRAPH, FolioL10n::text("段落", "Paragraph"), true, None::<&str>).map_err(map_err)?;
    let ins_ul = MenuItem::with_id(app, ids::INSERT_UL, FolioL10n::text("无序列表", "Bulleted List"), true, None::<&str>).map_err(map_err)?;
    let ins_ol = MenuItem::with_id(app, ids::INSERT_OL, FolioL10n::text("有序列表", "Numbered List"), true, None::<&str>).map_err(map_err)?;
    let ins_todo = MenuItem::with_id(app, ids::INSERT_TODO, FolioL10n::text("待办清单", "To-Do List"), true, None::<&str>).map_err(map_err)?;
    let ins_callout = MenuItem::with_id(app, ids::INSERT_CALLOUT, FolioL10n::text("提示框 Callout", "Callout Box"), true, None::<&str>).map_err(map_err)?;
    let ins_code = MenuItem::with_id(app, ids::INSERT_CODE, FolioL10n::text("代码块", "Code Block"), true, None::<&str>).map_err(map_err)?;
    let ins_table = MenuItem::with_id(app, ids::INSERT_TABLE, FolioL10n::text("表格 (3×3)", "Table (3×3)"), true, None::<&str>).map_err(map_err)?;
    let ins_details = MenuItem::with_id(app, ids::INSERT_DETAILS, FolioL10n::text("折叠块 Details", "Details Block"), true, None::<&str>).map_err(map_err)?;
    let ins_hr = MenuItem::with_id(app, ids::INSERT_HR, FolioL10n::text("分割线 HR", "Horizontal Rule"), true, None::<&str>).map_err(map_err)?;
    let ins_image = MenuItem::with_id(app, ids::INSERT_IMAGE, FolioL10n::text("图片...", "Image..."), true, None::<&str>).map_err(map_err)?;

    let insert_sub = SubmenuBuilder::new(app, FolioL10n::text("插入", "Insert"))
        .item(&ins_h1)
        .item(&ins_h2)
        .item(&ins_h3)
        .item(&ins_p)
        .separator()
        .item(&ins_ul)
        .item(&ins_ol)
        .item(&ins_todo)
        .separator()
        .item(&ins_callout)
        .item(&ins_code)
        .item(&ins_table)
        .item(&ins_details)
        .item(&ins_hr)
        .item(&ins_image)
        .build()
        .map_err(map_err)?;

    // 6. View Submenu
    let view_source = MenuItem::with_id(
        app,
        ids::VIEW_SOURCE,
        FolioL10n::text("源码模式", "Source Mode"),
        true,
        Some("CmdOrCtrl+1"),
    )
    .map_err(map_err)?;
    let view_split = MenuItem::with_id(
        app,
        ids::VIEW_SPLIT,
        FolioL10n::text("分屏模式", "Split Mode"),
        true,
        Some("CmdOrCtrl+2"),
    )
    .map_err(map_err)?;
    let view_read = MenuItem::with_id(
        app,
        ids::VIEW_READ,
        FolioL10n::text("阅读模式", "Read Mode"),
        true,
        Some("CmdOrCtrl+3"),
    )
    .map_err(map_err)?;
    let view_toggle_edit = MenuItem::with_id(
        app,
        ids::VIEW_TOGGLE_EDIT,
        FolioL10n::text("切换可视化编辑", "Toggle Visual Editing"),
        true,
        Some("CmdOrCtrl+E"),
    )
    .map_err(map_err)?;
    let view_nav_back = MenuItem::with_id(
        app,
        ids::VIEW_NAV_BACK,
        FolioL10n::text("返回上一位置", "Navigate Back"),
        true,
        Some("Alt+BracketLeft"),
    )
    .map_err(map_err)?;
    let view_nav_forward = MenuItem::with_id(
        app,
        ids::VIEW_NAV_FORWARD,
        FolioL10n::text("前进下一位置", "Navigate Forward"),
        true,
        Some("Alt+BracketRight"),
    )
    .map_err(map_err)?;
    let view_sidebar = MenuItem::with_id(
        app,
        ids::VIEW_TOGGLE_SIDEBAR,
        FolioL10n::text("切换侧边栏", "Toggle Sidebar"),
        true,
        Some("CmdOrCtrl+Shift+B"),
    )
    .map_err(map_err)?;
    let view_inspector = MenuItem::with_id(
        app,
        ids::VIEW_TOGGLE_INSPECTOR,
        FolioL10n::text("切换检查器", "Toggle Inspector"),
        true,
        Some("CmdOrCtrl+Shift+I"),
    )
    .map_err(map_err)?;
    let view_design_overlay = CheckMenuItem::with_id(
        app,
        ids::VIEW_TOGGLE_DESIGN_OVERLAY,
        FolioL10n::text("显示元素线框与盒模型", "Show Element Wireframe & Box Model"),
        true,
        snap.design_checked,
        Some("CmdOrCtrl+Alt+B"),
    )
    .map_err(map_err)?;
    let view_zoom_in = MenuItem::with_id(
        app,
        ids::VIEW_ZOOM_IN,
        FolioL10n::text("放大", "Zoom In"),
        true,
        Some("CmdOrCtrl+Equal"),
    )
    .map_err(map_err)?;
    let view_zoom_out = MenuItem::with_id(
        app,
        ids::VIEW_ZOOM_OUT,
        FolioL10n::text("缩小", "Zoom Out"),
        true,
        Some("CmdOrCtrl+Minus"),
    )
    .map_err(map_err)?;
    let view_zoom_reset = MenuItem::with_id(
        app,
        ids::VIEW_ZOOM_RESET,
        FolioL10n::text("实际大小", "Actual Size"),
        true,
        Some("CmdOrCtrl+0"),
    )
    .map_err(map_err)?;

    let view_sub = SubmenuBuilder::new(app, FolioL10n::text("视图", "View"))
        .item(&view_source)
        .item(&view_split)
        .item(&view_read)
        .item(&view_toggle_edit)
        .separator()
        .item(&view_nav_back)
        .item(&view_nav_forward)
        .separator()
        .item(&view_sidebar)
        .item(&view_inspector)
        .item(&view_design_overlay)
        .separator()
        .item(&view_zoom_in)
        .item(&view_zoom_out)
        .item(&view_zoom_reset)
        .build()
        .map_err(map_err)?;

    // 7. Window Submenu
    let multi_win = snap.open_windows.len() > 1;
    let win_cycle_next = MenuItem::with_id(
        app,
        ids::WIN_CYCLE_NEXT,
        FolioL10n::text("切换下一个窗口", "Cycle to Next Window"),
        multi_win,
        Some("CmdOrCtrl+Backquote"),
    )
    .map_err(map_err)?;
    let win_cycle_prev = MenuItem::with_id(
        app,
        ids::WIN_CYCLE_PREV,
        FolioL10n::text("切换上一个窗口", "Cycle to Previous Window"),
        multi_win,
        Some("CmdOrCtrl+Shift+Backquote"),
    )
    .map_err(map_err)?;

    let mut window_sub_builder = SubmenuBuilder::new(app, FolioL10n::text("窗口", "Window"))
        .minimize_with_text(FolioL10n::text("最小化", "Minimize"))
        .maximize_with_text(FolioL10n::text("缩放", "Zoom"))
        .separator()
        .item(&win_cycle_next)
        .item(&win_cycle_prev);

    if !snap.open_windows.is_empty() {
        window_sub_builder = window_sub_builder.separator();
        for (wl, title, is_focused) in &snap.open_windows {
            let win_item = CheckMenuItem::with_id(
                app,
                format!("{}{wl}", ids::WIN_SELECT_PREFIX),
                title,
                true,
                *is_focused,
                None::<&str>,
            )
            .map_err(map_err)?;
            window_sub_builder = window_sub_builder.item(&win_item);
        }
    }
    let window_sub = window_sub_builder.build().map_err(map_err)?;

    // 8. Help Submenu
    let help_guide = MenuItem::with_id(
        app,
        ids::HELP_QUICK_GUIDE,
        FolioL10n::text("Folio 快速指南", "Folio Quick Guide"),
        true,
        Some("F1"),
    )
    .map_err(map_err)?;
    let help_sub = SubmenuBuilder::new(app, FolioL10n::text("帮助", "Help"))
        .item(&help_guide)
        .build()
        .map_err(map_err)?;

    let menu = MenuBuilder::new(app)
        .items(&[
            &app_sub,
            &file_sub,
            &edit_sub,
            &format_sub,
            &insert_sub,
            &view_sub,
            &window_sub,
            &help_sub,
        ])
        .build()
        .map_err(map_err)?;

    let _ = snap.focused_win;
    app.set_menu(menu).map_err(map_err)?;
    Ok(())
}

pub fn sync_window_title_and_emit(app: &AppHandle, win_label: &str) {
    let title_opt = app.try_state::<SessionRegistry>().and_then(|reg| {
        reg.with_session(win_label, |s| {
            if s.dirty {
                format!("{} *", s.title)
            } else {
                s.title.clone()
            }
        })
    });
    if let Some(display_title) = title_opt {
        if let Some(win) = app.get_window(win_label) {
            let _ = win.set_title(&display_title);
        }
    }
    doc_webview::emit_snapshot_to_ui(app, win_label);
}

fn emit_toast(app: &AppHandle, win_label: &str, level: &str, message: &str) {
    doc_webview::emit_to_ui(
        app,
        win_label,
        EVENT_TOAST,
        doc_webview::ToastPayload {
            level: level.to_string(),
            message: message.to_string(),
        },
    );
}

fn focus_window(app: &AppHandle, win_label: &str) {
    if let Some(win) = app.get_window(win_label) {
        if win.is_minimized().unwrap_or(false) {
            let _ = win.unminimize();
        }
        let _ = win.show();
        let _ = win.set_focus();
    }
    if let Some(reg) = app.try_state::<SessionRegistry>() {
        reg.set_focused(Some(win_label.to_string()));
    }
}

fn find_open_win_by_path(reg: &SessionRegistry, path: &Path) -> Option<String> {
    let target_canon = std::fs::canonicalize(path).unwrap_or_else(|_| path.to_path_buf());
    for wl in reg.ordered_win_labels() {
        let matched = reg
            .with_session(&wl, |s| {
                s.file_path.as_ref().is_some_and(|existing| {
                    let existing_canon =
                        std::fs::canonicalize(existing).unwrap_or_else(|_| existing.clone());
                    existing_canon == target_canon
                })
            })
            .unwrap_or(false);
        if matched {
            return Some(wl);
        }
    }
    None
}

fn doc_webview_for_win(app: &AppHandle, win_label: &str) -> Result<tauri::Webview, String> {
    let doc_label = app
        .try_state::<SessionRegistry>()
        .and_then(|reg| reg.with_session(win_label, |s| s.doc_label.clone()))
        .ok_or_else(|| format!("Document session '{win_label}' not found"))?;
    app.get_webview(&doc_label)
        .ok_or_else(|| format!("Document webview '{doc_label}' not found"))
}

pub async fn capture_clean_body_if_visual(app: &AppHandle, win_label: &str) -> String {
    let state = app.try_state::<SessionRegistry>().and_then(|reg| {
        reg.with_session(win_label, |s| {
            (
                s.is_visual_editing && s.layout_mode != WorkspaceLayoutMode::Source,
                s.doc_label.clone(),
                s.current_body_html.clone(),
            )
        })
    });
    let Some((should_query, doc_label, fallback_body)) = state else {
        return String::new();
    };
    if !should_query {
        return fallback_body;
    }

    let Some(doc_wv) = app.get_webview(&doc_label) else {
        return fallback_body;
    };

    let Ok(val) = export::eval_webview_json(
        &doc_wv,
        "window.__folioAPI ? window.__folioAPI.requestCleanBody() : null",
    )
    .await
    else {
        return fallback_body;
    };

    let Some(raw_body) = val.as_str() else {
        return fallback_body;
    };

    if let Some(reg) = app.try_state::<SessionRegistry>() {
        if let Some(clean) = reg.with_session_mut(win_label, |s| {
            let unfrozen =
                HtmlRoundTripper::unfreeze_scripts(raw_body, &s.model.script_placeholders);
            let clean = HtmlRoundTripper::clean_editor_artifacts(&unfrozen);
            s.update_body_content(clean.clone(), ContentUpdateOrigin::Visual, false);
            clean
        }) {
            return clean;
        }
    }

    fallback_body
}

pub async fn capture_latest_full_html(app: &AppHandle, win_label: &str) -> Result<String, String> {
    let _ = capture_clean_body_if_visual(app, win_label).await;
    let reg = app
        .try_state::<SessionRegistry>()
        .ok_or_else(|| "SessionRegistry state is not managed".to_string())?;
    reg.with_session(win_label, |s| s.current_full_html())
        .ok_or_else(|| format!("Document session '{win_label}' not found"))
}

pub async fn open_blank_window(
    app: &AppHandle,
    template_html: Option<String>,
) -> Result<String, String> {
    let reg = app
        .try_state::<SessionRegistry>()
        .ok_or_else(|| "SessionRegistry state is not managed".to_string())?;
    let prefs = reg.stores().preferences.snapshot();
    let (win_id, _, _, _) = reg.allocate_labels();
    let session = match template_html {
        Some(html) => DocumentSession::new_from_template(win_id, &html, &prefs),
        None => DocumentSession::new_blank(win_id, &prefs),
    };
    let win_label = doc_webview::spawn_document_window(app, session)?;
    focus_window(app, &win_label);
    let _ = rebuild_app_menu(app);
    Ok(win_label)
}

pub async fn open_paths_in_windows(app: &AppHandle, paths: Vec<PathBuf>) -> Vec<String> {
    let Some(reg) = app.try_state::<SessionRegistry>() else {
        return Vec::new();
    };
    let mut opened = Vec::new();
    let prefs = reg.stores().preferences.snapshot();

    for path in paths {
        if let Some(existing_wl) = find_open_win_by_path(&reg, &path) {
            focus_window(app, &existing_wl);
            opened.push(existing_wl);
            continue;
        }

        let (win_id, _, _, _) = reg.allocate_labels();
        match DocumentSession::open_file(win_id, &path, &prefs, reg.stores()) {
            Ok(session) => match doc_webview::spawn_document_window(app, session) {
                Ok(wl) => {
                    focus_window(app, &wl);
                    opened.push(wl);
                }
                Err(err) => {
                    if let Some(active) = reg.focused_or_first_win_label() {
                        emit_toast(app, &active, "error", &err);
                    }
                }
            },
            Err(err) => {
                if let Some(active) = reg.focused_or_first_win_label() {
                    emit_toast(app, &active, "error", &err);
                }
            }
        }
    }

    let _ = rebuild_app_menu(app);
    opened
}

pub async fn prompt_open_file(
    app: &AppHandle,
    owner_win_label: Option<&str>,
) -> Result<Vec<String>, String> {
    let (tx, mut rx) = tauri::async_runtime::channel(1);
    let mut builder = app
        .dialog()
        .file()
        .set_title(FolioL10n::text("打开 HTML 文档", "Open HTML Document"))
        .add_filter("HTML Documents", &["html", "htm"]);

    if let Some(wl) = owner_win_label {
        if let Some(win) = app.get_window(wl) {
            builder = builder.set_parent(&win);
        }
    }

    builder.pick_files(move |picked| {
        let _ = tx.try_send(picked);
    });

    let Some(Some(files)) = rx.recv().await else {
        return Ok(Vec::new());
    };

    let paths: Vec<PathBuf> = files
        .into_iter()
        .filter_map(|fp| fp.into_path().ok())
        .collect();
    if paths.is_empty() {
        return Ok(Vec::new());
    }

    Ok(open_paths_in_windows(app, paths).await)
}

pub async fn prompt_open_folder(app: &AppHandle, win_label: &str) -> Result<(), String> {
    let (tx, mut rx) = tauri::async_runtime::channel(1);
    let mut builder = app
        .dialog()
        .file()
        .set_title(FolioL10n::text("选择总结目录", "Select Summary Folder"));

    if let Some(win) = app.get_window(win_label) {
        builder = builder.set_parent(&win);
    }

    builder.pick_folder(move |picked| {
        let _ = tx.try_send(picked);
    });

    let Some(Some(folder_fp)) = rx.recv().await else {
        return Ok(());
    };
    let folder_path = folder_fp
        .into_path()
        .map_err(|e| format!("Invalid folder path: {e}"))?;

    load_folder_into_win(app, win_label, folder_path).await
}

pub async fn load_folder_into_win(
    app: &AppHandle,
    win_label: &str,
    folder_path: PathBuf,
) -> Result<(), String> {
    let scan_path = folder_path.clone();
    let files = tauri::async_runtime::spawn_blocking(move || DocumentSession::scan_folder(&scan_path))
        .await
        .map_err(|e| format!("Folder scan failed: {e}"))?;

    let dtos: Vec<FolderFileDto> = files
        .into_iter()
        .map(|p| FolderFileDto {
            name: p
                .file_name()
                .map(|n| n.to_string_lossy().into_owned())
                .unwrap_or_default(),
            path: p.to_string_lossy().into_owned(),
        })
        .collect();

    if let Some(reg) = app.try_state::<SessionRegistry>() {
        reg.with_session_mut(win_label, |s| {
            s.folder_path = Some(folder_path);
            s.folder_files = dtos;
            s.sidebar_tab = 1;
            s.is_sidebar_open = true;
        });
    }
    doc_webview::emit_snapshot_to_ui(app, win_label);
    Ok(())
}

pub async fn save_document_for_win(
    app: &AppHandle,
    win_label: &str,
    force_save_as: bool,
) -> Result<bool, String> {
    let _ = capture_clean_body_if_visual(app, win_label).await;

    let info = app
        .try_state::<SessionRegistry>()
        .and_then(|reg| reg.with_session(win_label, |s| (s.file_path.clone(), s.title.clone())))
        .ok_or_else(|| format!("Document session '{win_label}' not found"))?;
    let (existing_path, title) = info;

    let target_path = if !force_save_as {
        if let Some(path) = existing_path {
            path
        } else {
            let Some(chosen) = pick_save_html_path(app, win_label, &title).await? else {
                return Ok(false);
            };
            chosen
        }
    } else {
        let base_stem = existing_path
            .as_ref()
            .and_then(|p| p.file_name())
            .map(|n| FileRenameHelper::stem(&n.to_string_lossy()))
            .unwrap_or_else(|| FileRenameHelper::stem(&title));
        let Some(chosen) = pick_save_html_path(app, win_label, &base_stem).await? else {
            return Ok(false);
        };
        chosen
    };

    let reg = app
        .try_state::<SessionRegistry>()
        .ok_or_else(|| "SessionRegistry state is not managed".to_string())?;
    let prefs = reg.stores().preferences.snapshot();

    let save_res = reg
        .with_session_mut(win_label, |s| s.save_to_path(&target_path, &prefs, reg.stores()))
        .ok_or_else(|| format!("Document session '{win_label}' not found"))?;
    save_res?;

    sync_window_title_and_emit(app, win_label);
    let _ = rebuild_app_menu(app);
    Ok(true)
}

async fn pick_save_html_path(
    app: &AppHandle,
    win_label: &str,
    default_stem_or_name: &str,
) -> Result<Option<PathBuf>, String> {
    let stem = FileRenameHelper::stem(default_stem_or_name);
    let clean_stem = if stem.is_empty() { "Untitled" } else { stem.as_str() };
    let default_name = format!("{clean_stem}.html");

    let (tx, mut rx) = tauri::async_runtime::channel(1);
    let mut builder = app
        .dialog()
        .file()
        .set_title(FolioL10n::text("保存 HTML 文档", "Save HTML Document"))
        .set_file_name(default_name)
        .add_filter("HTML Document", &["html", "htm"]);

    if let Some(win) = app.get_window(win_label) {
        builder = builder.set_parent(&win);
    }

    builder.save_file(move |picked| {
        let _ = tx.try_send(picked);
    });

    let Some(Some(fp)) = rx.recv().await else {
        return Ok(None);
    };
    let path = fp
        .into_path()
        .map_err(|e| format!("Invalid save path: {e}"))?;
    Ok(Some(path))
}

fn force_close_window(app: &AppHandle, win_label: &str) {
    if let Some(reg) = app.try_state::<SessionRegistry>() {
        reg.remove(win_label);
    }
    if let Some(hooks) = app.try_state::<DocHostHooks>() {
        hooks.clear_pending_restore(win_label);
    }
    if let Some(win) = app.get_window(win_label) {
        let _ = win.destroy();
    }
    let _ = rebuild_app_menu(app);
}

pub async fn confirm_and_close_window(app: &AppHandle, win_label: &str) -> Result<bool, String> {
    let Some(_guard) = ClosingPromptGuard::acquire(win_label) else {
        return Ok(false);
    };

    let info = app
        .try_state::<SessionRegistry>()
        .and_then(|reg| reg.with_session(win_label, |s| (s.dirty, s.title.clone())));
    let Some((is_dirty, title)) = info else {
        force_close_window(app, win_label);
        return Ok(true);
    };

    if !is_dirty {
        force_close_window(app, win_label);
        return Ok(true);
    }

    let (tx, mut rx) = tauri::async_runtime::channel(1);
    let dialog_title = FolioL10n::text("未保存的更改", "Unsaved Changes");
    let dialog_msg = FolioL10n::text(
        &format!("文档“{title}”有尚未保存的更改，关闭前是否保存？\n\n选择“是”保存后关闭，“否”放弃更改直接关闭，“取消”返回编辑。"),
        &format!("Do you want to save the changes you made to \"{title}\"?\n\nChoose Yes to save and close, No to discard changes, or Cancel to keep editing."),
    );

    let mut builder = app
        .dialog()
        .message(dialog_msg)
        .title(dialog_title)
        .kind(MessageDialogKind::Warning)
        .buttons(MessageDialogButtons::YesNoCancel);

    if let Some(win) = app.get_window(win_label) {
        let _ = win.set_focus();
        builder = builder.parent(&win);
    }

    builder.show_with_result(move |res| {
        let _ = tx.try_send(res);
    });

    let result = rx.recv().await.unwrap_or(MessageDialogResult::Cancel);
    match result {
        MessageDialogResult::Yes => match save_document_for_win(app, win_label, false).await {
            Ok(true) => {
                force_close_window(app, win_label);
                Ok(true)
            }
            Ok(false) => Ok(false),
            Err(err) => {
                emit_toast(app, win_label, "error", &err);
                Ok(false)
            }
        },
        MessageDialogResult::No => {
            force_close_window(app, win_label);
            Ok(true)
        }
        _ => Ok(false),
    }
}

pub async fn quit_application(app: &AppHandle) {
    let labels = app
        .try_state::<SessionRegistry>()
        .map(|reg| reg.ordered_win_labels())
        .unwrap_or_default();

    for wl in labels {
        match confirm_and_close_window(app, &wl).await {
            Ok(true) => {}
            _ => return,
        }
    }
    app.exit(0);
}

pub async fn switch_layout_mode(
    app: &AppHandle,
    win_label: &str,
    mode: WorkspaceLayoutMode,
) -> Result<(), String> {
    let prev_info = app
        .try_state::<SessionRegistry>()
        .and_then(|reg| reg.with_session(win_label, |s| (s.layout_mode, s.is_visual_editing)))
        .ok_or_else(|| format!("Document session '{win_label}' not found"))?;

    if prev_info.0 == mode {
        return Ok(());
    }

    if prev_info.1 && prev_info.0 != WorkspaceLayoutMode::Source && mode == WorkspaceLayoutMode::Source {
        let _ = capture_clean_body_if_visual(app, win_label).await;
    }

    let update_info = app
        .try_state::<SessionRegistry>()
        .and_then(|reg| {
            reg.with_session_mut(win_label, |s| {
                s.layout_mode = mode;
                s.status_text = compute_status_text(s.layout_mode, s.is_visual_editing);
                let active_design =
                    s.is_design_overlay_enabled && s.layout_mode != WorkspaceLayoutMode::Source;
                let source_sync = if (mode == WorkspaceLayoutMode::Source
                    || mode == WorkspaceLayoutMode::Split)
                    && s.last_synced_source_version != s.content_version
                {
                    s.last_synced_source_version = s.content_version;
                    Some(SourceSyncPayload {
                        win_label: s.win_label.clone(),
                        full_html: s.current_full_html(),
                        content_version: s.content_version,
                        scroll_hint: None,
                        select_range: false,
                    })
                } else {
                    None
                };
                (active_design, source_sync)
            })
        })
        .ok_or_else(|| format!("Document session '{win_label}' not found"))?;

    let (active_design, source_sync) = update_info;

    let _ = doc_webview::set_doc_visible(app, win_label, mode != WorkspaceLayoutMode::Source);
    let _ = doc_webview::eval_doc_js(
        app,
        win_label,
        &bridge_assets::js_set_split_mode(mode == WorkspaceLayoutMode::Split),
    );
    let _ = doc_webview::eval_doc_js(
        app,
        win_label,
        &bridge_assets::js_set_design_overlay(active_design, false),
    );

    if let Some(payload) = source_sync {
        doc_webview::emit_to_ui(app, win_label, EVENT_SOURCE_SYNC, payload);
    }

    doc_webview::emit_snapshot_to_ui(app, win_label);
    Ok(())
}

pub async fn toggle_visual_editing(app: &AppHandle, win_label: &str) -> Result<(), String> {
    let state = app
        .try_state::<SessionRegistry>()
        .and_then(|reg| reg.with_session(win_label, |s| (s.is_visual_editing, s.layout_mode)))
        .ok_or_else(|| format!("Document session '{win_label}' not found"))?;

    let (was_visual, current_layout) = state;

    let saved_scroll_y = if current_layout != WorkspaceLayoutMode::Source {
        if let Ok(doc_wv) = doc_webview_for_win(app, win_label) {
            export::eval_webview_json(
                &doc_wv,
                "Number(window.scrollY || window.pageYOffset || 0)",
            )
            .await
            .ok()
            .and_then(|v| v.as_f64())
            .filter(|v| v.is_finite())
        } else {
            None
        }
    } else {
        None
    };

    if was_visual {
        let _ = capture_clean_body_if_visual(app, win_label).await;
    }

    let source_sync = app
        .try_state::<SessionRegistry>()
        .and_then(|reg| {
            reg.with_session_mut(win_label, |s| {
                if was_visual {
                    s.is_visual_editing = false;
                } else {
                    if s.layout_mode == WorkspaceLayoutMode::Source {
                        s.layout_mode = WorkspaceLayoutMode::Read;
                    }
                    s.is_visual_editing = true;
                }
                s.status_text = compute_status_text(s.layout_mode, s.is_visual_editing);
                if was_visual && s.layout_mode == WorkspaceLayoutMode::Split {
                    s.last_synced_source_version = s.content_version;
                    Some(SourceSyncPayload {
                        win_label: s.win_label.clone(),
                        full_html: s.current_full_html(),
                        content_version: s.content_version,
                        scroll_hint: None,
                        select_range: false,
                    })
                } else {
                    None
                }
            })
        })
        .ok_or_else(|| format!("Document session '{win_label}' not found"))?;

    if !was_visual && current_layout == WorkspaceLayoutMode::Source {
        let _ = doc_webview::set_doc_visible(app, win_label, true);
    }

    if let Some(payload) = source_sync {
        doc_webview::emit_to_ui(app, win_label, EVENT_SOURCE_SYNC, payload);
    }

    doc_webview::reload_doc_webview(app, win_label, saved_scroll_y, None)?;
    sync_window_title_and_emit(app, win_label);
    Ok(())
}

pub fn apply_design_overlay_to_registry(
    reg: &SessionRegistry,
    target_win_label: &str,
    enabled: bool,
    announce: bool,
) -> Vec<(String, bool, bool)> {
    if reg.stores().preferences.show_design_overlay() != enabled {
        reg.stores().preferences.set_show_design_overlay(enabled);
    }
    let mut results = Vec::new();
    for wl in reg.ordered_win_labels() {
        if let Some((active, should_announce)) = reg.with_session_mut(&wl, |s| {
            s.is_design_overlay_enabled = enabled;
            let active = enabled && s.layout_mode != WorkspaceLayoutMode::Source;
            let should_announce =
                announce && wl == target_win_label && s.layout_mode != WorkspaceLayoutMode::Source;
            (active, should_announce)
        }) {
            results.push((wl, active, should_announce));
        }
    }
    results
}

pub fn set_design_overlay(app: &AppHandle, win_label: &str, enabled: bool, announce: bool) {
    let updates = app.try_state::<SessionRegistry>().map(|reg| {
        apply_design_overlay_to_registry(&reg, win_label, enabled, announce)
    });
    if let Some(updates) = updates {
        for (wl, active, should_announce) in updates {
            let _ = doc_webview::eval_doc_js(
                app,
                &wl,
                &bridge_assets::js_set_design_overlay(active, should_announce),
            );
            doc_webview::emit_snapshot_to_ui(app, &wl);
        }
        let _ = rebuild_app_menu(app);
    }
}

pub fn perform_undo_for_win(app: &AppHandle, win_label: &str) -> Result<(), String> {
    perform_undo_redo_internal(app, win_label, false)
}

pub fn perform_redo_for_win(app: &AppHandle, win_label: &str) -> Result<(), String> {
    perform_undo_redo_internal(app, win_label, true)
}

fn perform_undo_redo_internal(
    app: &AppHandle,
    win_label: &str,
    is_redo: bool,
) -> Result<(), String> {
    let reg = app
        .try_state::<SessionRegistry>()
        .ok_or_else(|| "SessionRegistry state is not managed".to_string())?;

    let res = reg.with_session_mut(win_label, |s| {
        let outcome = if is_redo { s.redo() } else { s.undo() }?;
        let css_list: Vec<String> = if outcome.head_changed && !outcome.needs_doc_reload {
            s.style_blocks.iter().map(|b| b.css.clone()).collect()
        } else {
            Vec::new()
        };
        let source_sync = if s.layout_mode != WorkspaceLayoutMode::Read {
            s.last_synced_source_version = s.content_version;
            Some(SourceSyncPayload {
                win_label: s.win_label.clone(),
                full_html: outcome.full_html.clone(),
                content_version: s.content_version,
                scroll_hint: None,
                select_range: false,
            })
        } else {
            None
        };
        Some((outcome, css_list, source_sync))
    });

    let Some(Some((outcome, css_list, source_sync))) = res else {
        return Ok(());
    };

    if outcome.needs_doc_reload {
        doc_webview::reload_doc_webview(app, win_label, None, None)?;
    } else {
        if !css_list.is_empty() {
            let _ = doc_webview::eval_doc_js(
                app,
                win_label,
                &bridge_assets::js_update_style_blocks(&css_list),
            );
        }
        let _ = doc_webview::eval_doc_js(
            app,
            win_label,
            &bridge_assets::js_apply_body_snapshot(&outcome.body_html),
        );
    }

    if let Some(payload) = source_sync {
        doc_webview::emit_to_ui(app, win_label, EVENT_SOURCE_SYNC, payload);
    }

    sync_window_title_and_emit(app, win_label);
    Ok(())
}

fn write_image_file_to_relative_assets(
    doc_path: &Path,
    bytes: &[u8],
    ext: &str,
) -> Result<String, String> {
    let parent = doc_path
        .parent()
        .filter(|p| !p.as_os_str().is_empty())
        .ok_or_else(|| "Document path has no parent directory".to_string())?;
    let assets_dir = parent.join("assets");
    std::fs::create_dir_all(&assets_dir)
        .map_err(|e| format!("Failed to create assets directory: {e}"))?;

    let millis = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_millis())
        .unwrap_or(0);
    let clean_ext = if ext.is_empty() { "png" } else { ext };
    let mut name = format!("{millis}.{clean_ext}");
    let mut target = assets_dir.join(&name);
    let mut counter = 1u32;
    while target.exists() {
        name = format!("{millis}-{counter}.{clean_ext}");
        target = assets_dir.join(&name);
        counter = counter.saturating_add(1);
    }
    std::fs::write(&target, bytes)
        .map_err(|e| format!("Failed to write image asset {}: {e}", target.display()))?;
    Ok(format!("assets/{name}"))
}

pub async fn prompt_and_insert_image(app: &AppHandle, win_label: &str) -> Result<(), String> {
    let (tx, mut rx) = tauri::async_runtime::channel(1);
    let mut builder = app
        .dialog()
        .file()
        .set_title(FolioL10n::text("插入图片", "Insert Image"))
        .add_filter(
            "Images",
            &["png", "jpg", "jpeg", "gif", "webp", "svg", "avif", "bmp"],
        );

    if let Some(win) = app.get_window(win_label) {
        builder = builder.set_parent(&win);
    }

    builder.pick_file(move |picked| {
        let _ = tx.try_send(picked);
    });

    let Some(Some(fp)) = rx.recv().await else {
        return Ok(());
    };
    let img_path = fp
        .into_path()
        .map_err(|e| format!("Invalid image path: {e}"))?;
    let bytes = std::fs::read(&img_path)
        .map_err(|e| format!("Failed to read image {}: {e}", img_path.display()))?;

    let reg = app
        .try_state::<SessionRegistry>()
        .ok_or_else(|| "SessionRegistry state is not managed".to_string())?;
    let insert_mode = reg.stores().preferences.image_insert_mode();
    let doc_path = reg.with_session(win_label, |s| s.file_path.clone()).flatten();

    let ext = img_path
        .extension()
        .and_then(|e| e.to_str())
        .map(str::to_ascii_lowercase)
        .unwrap_or_else(|| "png".to_string());

    let src = if insert_mode == ImageInsertMode::RelativeAssets {
        if let Some(ref dp) = doc_path {
            write_image_file_to_relative_assets(dp, &bytes, &ext)?
        } else {
            let mime = ImageAssetHelper::mime_type_for_extension(&ext);
            ImageAssetHelper::build_data_uri(mime, &bytes)
        }
    } else {
        let mime = ImageAssetHelper::mime_type_for_extension(&ext);
        ImageAssetHelper::build_data_uri(mime, &bytes)
    };

    doc_webview::eval_doc_js(
        app,
        win_label,
        &bridge_assets::js_insert_block("image", Some(&src)),
    )?;
    Ok(())
}

pub fn cycle_window(app: &AppHandle, current_win_label: &str, backward: bool) {
    let Some(reg) = app.try_state::<SessionRegistry>() else {
        return;
    };
    let ordered = reg.ordered_win_labels();
    let current = current_win_label.to_string();
    if let Some(target) = WindowTabCycleMath::next_target_id(&ordered, Some(&current), backward) {
        let target_label = target.clone();
        drop(ordered);
        focus_window(app, &target_label);
        let _ = rebuild_app_menu(app);
    }
}

pub async fn create_quick_snapshot_for_win(
    app: &AppHandle,
    win_label: &str,
    custom_label: Option<String>,
) -> Result<Option<VersionSnapshotSaveOutcome>, String> {
    let file_path_opt = app
        .try_state::<SessionRegistry>()
        .and_then(|reg| reg.with_session(win_label, |s| s.file_path.clone()))
        .flatten();
    let Some(file_path) = file_path_opt else {
        emit_toast(
            app,
            win_label,
            "info",
            &FolioL10n::text(
                "请先保存文档，再创建版本快照。",
                "Please save the document first before creating a version snapshot.",
            ),
        );
        return Ok(None);
    };

    let full_html = capture_latest_full_html(app, win_label).await?;
    let reg = app
        .try_state::<SessionRegistry>()
        .ok_or_else(|| "SessionRegistry state is not managed".to_string())?;

    let outcome = reg.stores().snapshots.save_snapshot(
        &full_html,
        &file_path,
        VersionSnapshotKind::Manual,
        custom_label.as_deref(),
        None,
    );

    if let Some(ref out) = outcome {
        let msg = match out {
            VersionSnapshotSaveOutcome::Created(_) => {
                FolioL10n::text("已保存版本快照", "Version snapshot saved")
            }
            VersionSnapshotSaveOutcome::Deduplicated(_) => FolioL10n::text(
                "内容未变化，已是最新快照",
                "No changes, already the latest snapshot",
            ),
        };
        emit_toast(app, win_label, "success", &msg);
    }
    Ok(outcome)
}

pub async fn export_bundle_html_for_win(app: &AppHandle, win_label: &str) -> Result<(), String> {
    let full_html = capture_latest_full_html(app, win_label).await?;
    let (file_path, title) = app
        .try_state::<SessionRegistry>()
        .and_then(|reg| reg.with_session(win_label, |s| (s.file_path.clone(), s.title.clone())))
        .ok_or_else(|| format!("Document session '{win_label}' not found"))?;

    let base_dir = file_path
        .as_ref()
        .and_then(|p| p.parent())
        .map(Path::to_path_buf);

    let html_for_bundle = full_html.clone();
    let report = tauri::async_runtime::spawn_blocking(move || {
        SingleFileBundler::bundle(&html_for_bundle, base_dir.as_deref())
    })
    .await
    .map_err(|e| format!("Bundle task failed: {e}"))?;

    let stem = file_path
        .as_ref()
        .and_then(|p| p.file_name())
        .map(|n| FileRenameHelper::stem(&n.to_string_lossy()))
        .unwrap_or_else(|| FileRenameHelper::stem(&title));
    let clean_stem = if stem.is_empty() { "Untitled" } else { stem.as_str() };

    let (tx, mut rx) = tauri::async_runtime::channel(1);
    let mut builder = app
        .dialog()
        .file()
        .set_title(FolioL10n::text("导出单文件 HTML", "Export Single-File HTML"))
        .set_file_name(format!("{clean_stem}-standalone.html"))
        .add_filter("HTML Document", &["html", "htm"]);
    if let Some(win) = app.get_window(win_label) {
        builder = builder.set_parent(&win);
    }
    builder.save_file(move |picked| {
        let _ = tx.try_send(picked);
    });

    let Some(Some(fp)) = rx.recv().await else {
        return Ok(());
    };
    let dest = fp
        .into_path()
        .map_err(|e| format!("Invalid destination path: {e}"))?;
    std::fs::write(&dest, report.bundled_html.as_bytes())
        .map_err(|e| format!("Failed to write single-file HTML {}: {e}", dest.display()))?;

    let mut summary = FolioL10n::text(
        &format!(
            "单文件 HTML 已导出（图片 {} / CSS {} / JS {}，跳过远程 {}）",
            report.inlined_image_count,
            report.inlined_css_count,
            report.inlined_js_count,
            report.skipped_remote_count
        ),
        &format!(
            "Single-File HTML exported (images: {}, CSS: {}, JS: {}, skipped remote: {})",
            report.inlined_image_count,
            report.inlined_css_count,
            report.inlined_js_count,
            report.skipped_remote_count
        ),
    );
    if !report.missing_resources.is_empty() {
        let extra = FolioL10n::text(
            &format!("，{} 个本地资源未找到", report.missing_resources.len()),
            &format!(", {} missing local resources", report.missing_resources.len()),
        );
        summary.push_str(&extra);
    }
    emit_toast(app, win_label, "success", &summary);
    Ok(())
}

pub async fn export_pdf_for_win(app: &AppHandle, win_label: &str) -> Result<(), String> {
    let layout = app
        .try_state::<SessionRegistry>()
        .and_then(|reg| reg.with_session(win_label, |s| s.layout_mode))
        .ok_or_else(|| format!("Document session '{win_label}' not found"))?;
    if layout == WorkspaceLayoutMode::Source {
        let msg = FolioL10n::text(
            "请先切换到「阅读」或「分屏」模式后再导出 PDF。",
            "Please switch to Read or Split mode before exporting PDF.",
        );
        emit_toast(app, win_label, "info", &msg);
        return Err(msg);
    }

    let (file_path, title) = app
        .try_state::<SessionRegistry>()
        .and_then(|reg| reg.with_session(win_label, |s| (s.file_path.clone(), s.title.clone())))
        .ok_or_else(|| format!("Document session '{win_label}' not found"))?;

    let stem = file_path
        .as_ref()
        .and_then(|p| p.file_name())
        .map(|n| FileRenameHelper::stem(&n.to_string_lossy()))
        .unwrap_or_else(|| FileRenameHelper::stem(&title));
    let clean_stem = if stem.is_empty() { "Untitled" } else { stem.as_str() };

    let (tx, mut rx) = tauri::async_runtime::channel(1);
    let mut builder = app
        .dialog()
        .file()
        .set_title(FolioL10n::text("导出为 PDF", "Export as PDF"))
        .set_file_name(format!("{clean_stem}.pdf"))
        .add_filter("PDF Document", &["pdf"]);
    if let Some(win) = app.get_window(win_label) {
        builder = builder.set_parent(&win);
    }
    builder.save_file(move |picked| {
        let _ = tx.try_send(picked);
    });

    let Some(Some(fp)) = rx.recv().await else {
        return Ok(());
    };
    let dest = fp
        .into_path()
        .map_err(|e| format!("Invalid PDF destination path: {e}"))?;
    let doc_wv = doc_webview_for_win(app, win_label)?;
    export::export_pdf(doc_wv, dest).await?;
    emit_toast(
        app,
        win_label,
        "success",
        &FolioL10n::text("PDF 已导出", "PDF Exported"),
    );
    Ok(())
}

pub async fn export_png_for_win(app: &AppHandle, win_label: &str) -> Result<(), String> {
    let layout = app
        .try_state::<SessionRegistry>()
        .and_then(|reg| reg.with_session(win_label, |s| s.layout_mode))
        .ok_or_else(|| format!("Document session '{win_label}' not found"))?;
    if layout == WorkspaceLayoutMode::Source {
        let msg = FolioL10n::text(
            "请先切换到「阅读」或「分屏」模式后再导出高清长图。",
            "Please switch to Read or Split mode before exporting full-page PNG.",
        );
        emit_toast(app, win_label, "info", &msg);
        return Err(msg);
    }

    let (file_path, title) = app
        .try_state::<SessionRegistry>()
        .and_then(|reg| reg.with_session(win_label, |s| (s.file_path.clone(), s.title.clone())))
        .ok_or_else(|| format!("Document session '{win_label}' not found"))?;

    let stem = file_path
        .as_ref()
        .and_then(|p| p.file_name())
        .map(|n| FileRenameHelper::stem(&n.to_string_lossy()))
        .unwrap_or_else(|| FileRenameHelper::stem(&title));
    let clean_stem = if stem.is_empty() { "Untitled" } else { stem.as_str() };

    let (tx, mut rx) = tauri::async_runtime::channel(1);
    let mut builder = app
        .dialog()
        .file()
        .set_title(FolioL10n::text("导出为高清长图 PNG", "Export as Full-Page PNG"))
        .set_file_name(format!("{clean_stem}.png"))
        .add_filter("PNG Image", &["png"]);
    if let Some(win) = app.get_window(win_label) {
        builder = builder.set_parent(&win);
    }
    builder.save_file(move |picked| {
        let _ = tx.try_send(picked);
    });

    let Some(Some(fp)) = rx.recv().await else {
        return Ok(());
    };
    let dest = fp
        .into_path()
        .map_err(|e| format!("Invalid PNG destination path: {e}"))?;
    let doc_wv = doc_webview_for_win(app, win_label)?;
    export::export_full_page_png(doc_wv, dest, 2.0).await?;
    emit_toast(
        app,
        win_label,
        "success",
        &FolioL10n::text("高清长图已导出", "Full-Page PNG Exported"),
    );
    Ok(())
}

pub fn print_for_win(app: &AppHandle, win_label: &str) -> Result<(), String> {
    let doc_wv = doc_webview_for_win(app, win_label)?;
    export::print_document(&doc_wv)
}

fn step_zoom_for_win(app: &AppHandle, win_label: &str, delta_step: i32) {
    let current = app
        .try_state::<SessionRegistry>()
        .and_then(|reg| reg.with_session(win_label, |s| s.zoom_level))
        .unwrap_or(ZoomMath::DEFAULT_ZOOM);
    let next = if delta_step > 0 {
        ZoomMath::step_up(current)
    } else if delta_step < 0 {
        ZoomMath::step_down(current)
    } else {
        ZoomMath::DEFAULT_ZOOM
    };
    let _ = doc_webview::set_doc_zoom(app, win_label, next);
}

fn emit_menu_action_to_ui(app: &AppHandle, win_label: &str, action: &str) {
    doc_webview::emit_to_ui(
        app,
        win_label,
        EVENT_MENU_ACTION,
        MenuActionPayload {
            win_label: win_label.to_string(),
            action: action.to_string(),
        },
    );
}

pub fn handle_menu_event(app: &AppHandle, menu_id: &str) {
    let target_win = app
        .try_state::<SessionRegistry>()
        .and_then(|reg| reg.focused_or_first_win_label());
    let app_c = app.clone();
    let action_owned = menu_id.to_string();
    tauri::async_runtime::spawn(async move {
        dispatch_action(app_c, target_win, action_owned).await;
    });
}

pub fn handle_shortcut(app: &AppHandle, win_label: &str, shortcut: &str) {
    let Some(action) = menu_action_for_shortcut(shortcut) else {
        return;
    };
    let app_c = app.clone();
    let target = Some(win_label.to_string());
    let action_owned = action.to_string();
    tauri::async_runtime::spawn(async move {
        dispatch_action(app_c, target, action_owned).await;
    });
}

pub async fn dispatch_action(
    app: AppHandle,
    target_win_label: Option<String>,
    action_id: String,
) {
    if action_id == ids::APP_QUIT {
        quit_application(&app).await;
        return;
    }

    if let Some(win_target) = action_id.strip_prefix(ids::WIN_SELECT_PREFIX) {
        focus_window(&app, win_target);
        let _ = rebuild_app_menu(&app);
        return;
    }

    if let Some(idx_str) = action_id.strip_prefix(ids::RECENT_PREFIX) {
        if let Ok(idx) = idx_str.parse::<usize>() {
            let maybe_path = recent_menu_cache()
                .lock()
                .unwrap_or_else(|e| e.into_inner())
                .get(idx)
                .cloned();
            if let Some(path) = maybe_path {
                if path.exists() {
                    let _ = open_paths_in_windows(&app, vec![path]).await;
                } else {
                    if let Some(reg) = app.try_state::<SessionRegistry>() {
                        reg.stores().recent.remove(&path);
                    }
                    let _ = rebuild_app_menu(&app);
                    if let Some(wl) = target_win_label.as_deref() {
                        emit_toast(
                            &app,
                            wl,
                            "error",
                            &FolioL10n::text("文件已不存在或已被移动", "File no longer exists"),
                        );
                    }
                }
            }
        }
        return;
    }

    if action_id == ids::FILE_CLEAR_RECENT {
        if let Some(reg) = app.try_state::<SessionRegistry>() {
            reg.stores().recent.clear();
        }
        let _ = rebuild_app_menu(&app);
        if let Some(wl) = target_win_label.as_deref() {
            doc_webview::emit_snapshot_to_ui(&app, wl);
        }
        return;
    }

    if action_id == ids::FILE_NEW {
        let _ = open_blank_window(&app, None).await;
        return;
    }

    if action_id == ids::FILE_OPEN {
        let _ = prompt_open_file(&app, target_win_label.as_deref()).await;
        return;
    }

    let Some(wl) = target_win_label.or_else(|| {
        app.try_state::<SessionRegistry>()
            .and_then(|reg| reg.focused_or_first_win_label())
    }) else {
        if action_id == ids::FILE_NEW_TEMPLATE {
            let _ = open_blank_window(&app, Some(SummaryTemplates::blank().html)).await;
        }
        return;
    };

    match action_id.as_str() {
        ids::APP_ABOUT
        | ids::APP_SETTINGS
        | ids::FILE_NEW_TEMPLATE
        | ids::FILE_VERSION_HISTORY
        | ids::EDIT_PASTE_PLAIN
        | ids::EDIT_FIND
        | ids::EDIT_FIND_REPLACE
        | ids::EDIT_FIND_NEXT
        | ids::EDIT_FIND_PREV
        | ids::EDIT_TOGGLE_COMMENT
        | ids::HELP_QUICK_GUIDE => {
            emit_menu_action_to_ui(&app, &wl, &action_id);
        }
        ids::FILE_OPEN_FOLDER => {
            let _ = prompt_open_folder(&app, &wl).await;
        }
        ids::FILE_CLOSE => {
            let _ = confirm_and_close_window(&app, &wl).await;
        }
        ids::FILE_SAVE => {
            if let Err(err) = save_document_for_win(&app, &wl, false).await {
                emit_toast(&app, &wl, "error", &err);
            }
        }
        ids::FILE_SAVE_AS => {
            if let Err(err) = save_document_for_win(&app, &wl, true).await {
                emit_toast(&app, &wl, "error", &err);
            }
        }
        ids::FILE_CREATE_SNAPSHOT => {
            if let Err(err) = create_quick_snapshot_for_win(&app, &wl, None).await {
                emit_toast(&app, &wl, "error", &err);
            }
        }
        ids::FILE_EXPORT_PDF => {
            if let Err(err) = export_pdf_for_win(&app, &wl).await {
                emit_toast(&app, &wl, "error", &err);
            }
        }
        ids::FILE_EXPORT_PNG => {
            if let Err(err) = export_png_for_win(&app, &wl).await {
                emit_toast(&app, &wl, "error", &err);
            }
        }
        ids::FILE_BUNDLE_HTML => {
            if let Err(err) = export_bundle_html_for_win(&app, &wl).await {
                emit_toast(&app, &wl, "error", &err);
            }
        }
        ids::FILE_PRINT => {
            if let Err(err) = print_for_win(&app, &wl) {
                emit_toast(&app, &wl, "error", &err);
            }
        }
        ids::EDIT_UNDO => {
            let is_source = app
                .try_state::<SessionRegistry>()
                .and_then(|reg| reg.with_session(&wl, |s| s.layout_mode == WorkspaceLayoutMode::Source))
                .unwrap_or(false);
            if is_source {
                emit_menu_action_to_ui(&app, &wl, &action_id);
            } else {
                let _ = perform_undo_for_win(&app, &wl);
            }
        }
        ids::EDIT_REDO => {
            let is_source = app
                .try_state::<SessionRegistry>()
                .and_then(|reg| reg.with_session(&wl, |s| s.layout_mode == WorkspaceLayoutMode::Source))
                .unwrap_or(false);
            if is_source {
                emit_menu_action_to_ui(&app, &wl, &action_id);
            } else {
                let _ = perform_redo_for_win(&app, &wl);
            }
        }
        ids::FORMAT_BOLD => {
            let _ = doc_webview::eval_doc_js(&app, &wl, &bridge_assets::js_apply_format("bold", None));
        }
        ids::FORMAT_ITALIC => {
            let _ = doc_webview::eval_doc_js(&app, &wl, &bridge_assets::js_apply_format("italic", None));
        }
        ids::FORMAT_UNDERLINE => {
            let _ = doc_webview::eval_doc_js(&app, &wl, &bridge_assets::js_apply_format("underline", None));
        }
        ids::FORMAT_STRIKETHROUGH => {
            let _ = doc_webview::eval_doc_js(
                &app,
                &wl,
                &bridge_assets::js_apply_format("strikeThrough", None),
            );
        }
        ids::FORMAT_CODE => {
            let _ = doc_webview::eval_doc_js(&app, &wl, &bridge_assets::js_apply_format("code", None));
        }
        ids::FORMAT_HIGHLIGHT => {
            let _ = doc_webview::eval_doc_js(
                &app,
                &wl,
                &bridge_assets::js_apply_format("hiliteColor", Some(DEFAULT_HIGHLIGHT_COLOR)),
            );
        }
        ids::FORMAT_LINK => {
            let is_visual = app
                .try_state::<SessionRegistry>()
                .and_then(|reg| reg.with_session(&wl, |s| s.is_visual_editing))
                .unwrap_or(false);
            if is_visual {
                let _ = doc_webview::eval_doc_js(&app, &wl, &bridge_assets::js_open_link_popover());
            }
        }
        ids::FORMAT_CLEAR => {
            let _ = doc_webview::eval_doc_js(
                &app,
                &wl,
                &bridge_assets::js_apply_format("removeFormat", None),
            );
        }
        ids::INSERT_H1 => {
            let _ = doc_webview::eval_doc_js(&app, &wl, &bridge_assets::js_insert_block("h1", None));
        }
        ids::INSERT_H2 => {
            let _ = doc_webview::eval_doc_js(&app, &wl, &bridge_assets::js_insert_block("h2", None));
        }
        ids::INSERT_H3 => {
            let _ = doc_webview::eval_doc_js(&app, &wl, &bridge_assets::js_insert_block("h3", None));
        }
        ids::INSERT_PARAGRAPH => {
            let _ = doc_webview::eval_doc_js(&app, &wl, &bridge_assets::js_insert_block("p", None));
        }
        ids::INSERT_UL => {
            let _ = doc_webview::eval_doc_js(&app, &wl, &bridge_assets::js_insert_block("ul", None));
        }
        ids::INSERT_OL => {
            let _ = doc_webview::eval_doc_js(&app, &wl, &bridge_assets::js_insert_block("ol", None));
        }
        ids::INSERT_TODO => {
            let _ = doc_webview::eval_doc_js(&app, &wl, &bridge_assets::js_insert_block("todo", None));
        }
        ids::INSERT_CALLOUT => {
            let _ = doc_webview::eval_doc_js(&app, &wl, &bridge_assets::js_insert_block("callout", None));
        }
        ids::INSERT_CODE => {
            let _ = doc_webview::eval_doc_js(&app, &wl, &bridge_assets::js_insert_block("code", None));
        }
        ids::INSERT_TABLE => {
            let _ = doc_webview::eval_doc_js(&app, &wl, &bridge_assets::js_insert_block("table", None));
        }
        ids::INSERT_DETAILS => {
            let _ = doc_webview::eval_doc_js(&app, &wl, &bridge_assets::js_insert_block("details", None));
        }
        ids::INSERT_HR => {
            let _ = doc_webview::eval_doc_js(&app, &wl, &bridge_assets::js_insert_block("hr", None));
        }
        ids::INSERT_IMAGE => {
            if let Err(err) = prompt_and_insert_image(&app, &wl).await {
                emit_toast(&app, &wl, "error", &err);
            }
        }
        ids::VIEW_SOURCE => {
            let _ = switch_layout_mode(&app, &wl, WorkspaceLayoutMode::Source).await;
        }
        ids::VIEW_SPLIT => {
            let _ = switch_layout_mode(&app, &wl, WorkspaceLayoutMode::Split).await;
        }
        ids::VIEW_READ => {
            let _ = switch_layout_mode(&app, &wl, WorkspaceLayoutMode::Read).await;
        }
        ids::VIEW_TOGGLE_EDIT => {
            let _ = toggle_visual_editing(&app, &wl).await;
        }
        ids::VIEW_NAV_BACK => {
            let _ = doc_webview::eval_doc_js(&app, &wl, &bridge_assets::js_navigate_back());
        }
        ids::VIEW_NAV_FORWARD => {
            let _ = doc_webview::eval_doc_js(&app, &wl, &bridge_assets::js_navigate_forward());
        }
        ids::VIEW_TOGGLE_SIDEBAR => {
            if let Some(reg) = app.try_state::<SessionRegistry>() {
                reg.with_session_mut(&wl, |s| {
                    s.is_sidebar_open = !s.is_sidebar_open;
                });
            }
            doc_webview::emit_snapshot_to_ui(&app, &wl);
        }
        ids::VIEW_TOGGLE_INSPECTOR => {
            if let Some(reg) = app.try_state::<SessionRegistry>() {
                reg.with_session_mut(&wl, |s| {
                    s.is_inspector_open = !s.is_inspector_open;
                });
            }
            doc_webview::emit_snapshot_to_ui(&app, &wl);
        }
        ids::VIEW_TOGGLE_DESIGN_OVERLAY => {
            let next = app
                .try_state::<SessionRegistry>()
                .and_then(|reg| reg.with_session(&wl, |s| !s.is_design_overlay_enabled))
                .unwrap_or(false);
            set_design_overlay(&app, &wl, next, true);
        }
        ids::VIEW_ZOOM_IN => {
            step_zoom_for_win(&app, &wl, 1);
        }
        ids::VIEW_ZOOM_OUT => {
            step_zoom_for_win(&app, &wl, -1);
        }
        ids::VIEW_ZOOM_RESET => {
            step_zoom_for_win(&app, &wl, 0);
        }
        ids::WIN_CYCLE_NEXT => {
            cycle_window(&app, &wl, false);
        }
        ids::WIN_CYCLE_PREV => {
            cycle_window(&app, &wl, true);
        }
        _ => {}
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::document::AppStores;
    use folio_core::AppLanguage;
    use std::path::PathBuf;
    use uuid::Uuid;

    #[test]
    fn test_menu_action_for_shortcut_exhaustive() {
        let cases = [
            ("save", ids::FILE_SAVE),
            ("save_as", ids::FILE_SAVE_AS),
            ("new_window", ids::FILE_NEW),
            ("open_file", ids::FILE_OPEN),
            ("close_window", ids::FILE_CLOSE),
            ("print", ids::FILE_PRINT),
            ("mode_read", ids::VIEW_READ),
            ("mode_split", ids::VIEW_SPLIT),
            ("mode_source", ids::VIEW_SOURCE),
            ("toggle_edit", ids::VIEW_TOGGLE_EDIT),
            ("find", ids::EDIT_FIND),
            ("find_replace", ids::EDIT_FIND_REPLACE),
            ("toggle_inspector", ids::VIEW_TOGGLE_INSPECTOR),
            ("toggle_sidebar", ids::VIEW_TOGGLE_SIDEBAR),
            ("zoom_in", ids::VIEW_ZOOM_IN),
            ("zoom_out", ids::VIEW_ZOOM_OUT),
            ("zoom_reset", ids::VIEW_ZOOM_RESET),
            ("next_window", ids::WIN_CYCLE_NEXT),
            ("prev_window", ids::WIN_CYCLE_PREV),
            ("nav_back", ids::VIEW_NAV_BACK),
            ("nav_forward", ids::VIEW_NAV_FORWARD),
            ("undo", ids::EDIT_UNDO),
            ("redo", ids::EDIT_REDO),
            ("toggle_design_overlay", ids::VIEW_TOGGLE_DESIGN_OVERLAY),
            ("version_history", ids::FILE_VERSION_HISTORY),
            ("create_snapshot", ids::FILE_CREATE_SNAPSHOT),
            ("new_from_template", ids::FILE_NEW_TEMPLATE),
            ("open_folder", ids::FILE_OPEN_FOLDER),
            ("find_next", ids::EDIT_FIND_NEXT),
            ("find_prev", ids::EDIT_FIND_PREV),
            ("open_settings", ids::APP_SETTINGS),
            ("quick_guide", ids::HELP_QUICK_GUIDE),
            ("quit", ids::APP_QUIT),
        ];

        for (shortcut, expected) in cases {
            assert_eq!(
                menu_action_for_shortcut(shortcut),
                Some(expected),
                "shortcut '{shortcut}' mismatch"
            );
        }

        // Cross-check all outputs of doc_webview::map_accelerator_to_shortcut
        let accel_vks = [
            (0x53u32, true, false, false),
            (0x53, true, true, false),
            (0x53, true, false, true),
            (0x4E, true, false, false),
            (0x4E, true, true, false),
            (0x4F, true, false, false),
            (0x4F, true, true, false),
            (0x57, true, false, false),
            (0x50, true, false, false),
            (0x51, true, false, false),
            (0xBC, true, false, false),
            (0x70, false, false, false),
            (0x31, true, false, false),
            (0x32, true, false, false),
            (0x33, true, false, false),
            (0x45, true, false, false),
            (0x46, true, false, false),
            (0x47, true, false, false),
            (0x47, true, true, false),
            (0x48, true, false, false),
            (0x48, true, false, true),
            (0x49, true, true, false),
            (0x42, true, true, false),
            (0x42, true, false, true),
            (0xBB, true, false, false),
            (0xBD, true, false, false),
            (0x30, true, false, false),
            (0x09, true, false, false),
            (0x09, true, true, false),
            (0xC0, true, false, false),
            (0xC0, true, true, false),
            (0xDB, false, false, true),
            (0xDD, false, false, true),
        ];
        for (vk, c, s, a) in accel_vks {
            let sc = doc_webview::map_accelerator_to_shortcut(vk, c, s, a)
                .expect("expected mapped shortcut");
            assert!(
                menu_action_for_shortcut(sc).is_some(),
                "unmapped doc_webview shortcut '{sc}'"
            );
        }

        assert_eq!(menu_action_for_shortcut(""), None);
        assert_eq!(menu_action_for_shortcut("unknown_shortcut"), None);
    }

    #[test]
    fn test_format_recent_menu_labels_disambiguation() {
        let paths = vec![
            PathBuf::from("/docs/project-a/report.html"),
            PathBuf::from("/docs/unique-notes.html"),
            PathBuf::from("/docs/project-b/report.html"),
        ];
        let labels = format_recent_menu_labels(&paths);
        assert_eq!(
            labels,
            vec![
                "report.html — project-a".to_string(),
                "unique-notes.html".to_string(),
                "report.html — project-b".to_string(),
            ]
        );
    }

    #[test]
    fn test_filter_cli_html_paths_valid_flags_and_dedup() {
        let root = std::env::temp_dir().join(format!("folio_cli_filter_{}", Uuid::new_v4()));
        let sub = root.join("sub");
        std::fs::create_dir_all(&sub).expect("create temp dir");

        let a_html = root.join("alpha.html");
        let b_htm = sub.join("beta.HTM");
        let c_txt = root.join("notes.txt");
        let missing = root.join("missing.html");

        std::fs::write(&a_html, "<html></html>").unwrap();
        std::fs::write(&b_htm, "<html></html>").unwrap();
        std::fs::write(&c_txt, "plain").unwrap();

        let a_file_url = url::Url::from_file_path(&a_html)
            .expect("valid file url")
            .to_string();
        let b_rel_dup = format!("{}/../sub/beta.HTM", sub.to_string_lossy());

        let args = vec![
            "--dev".to_string(),
            "-v".to_string(),
            root.to_string_lossy().into_owned(),
            c_txt.to_string_lossy().into_owned(),
            missing.to_string_lossy().into_owned(),
            a_html.to_string_lossy().into_owned(),
            a_file_url,
            b_htm.to_string_lossy().into_owned(),
            b_rel_dup,
        ];

        let filtered = filter_cli_html_paths(args);
        assert_eq!(filtered.len(), 2);
        assert_eq!(
            std::fs::canonicalize(&filtered[0]).unwrap(),
            std::fs::canonicalize(&a_html).unwrap()
        );
        assert_eq!(
            std::fs::canonicalize(&filtered[1]).unwrap(),
            std::fs::canonicalize(&b_htm).unwrap()
        );

        let _ = std::fs::remove_dir_all(&root);
    }

    #[test]
    fn test_compute_status_text_and_quick_guide_l10n() {
        FolioL10n::with_language(AppLanguage::SimplifiedChinese, || {
            assert_eq!(compute_status_text(WorkspaceLayoutMode::Source, false), "源码模式");
            assert_eq!(
                compute_status_text(WorkspaceLayoutMode::Split, false),
                "分屏 (实时预览)"
            );
            assert_eq!(
                compute_status_text(WorkspaceLayoutMode::Split, true),
                "分屏 (可视化编辑)"
            );
            assert_eq!(compute_status_text(WorkspaceLayoutMode::Read, false), "阅读模式");
            assert_eq!(compute_status_text(WorkspaceLayoutMode::Read, true), "可视化编辑");

            let (title, body) = quick_guide_text();
            assert!(title.contains("Folio"));
            assert!(body.contains("Ctrl+1"));
            assert!(body.contains("Alt+["));
            assert!(body.contains("F1"));
        });

        FolioL10n::with_language(AppLanguage::English, || {
            assert_eq!(compute_status_text(WorkspaceLayoutMode::Source, false), "Source Mode");
            assert_eq!(
                compute_status_text(WorkspaceLayoutMode::Split, false),
                "Split (Live Preview)"
            );
            assert_eq!(
                compute_status_text(WorkspaceLayoutMode::Split, true),
                "Split (Visual Edit)"
            );
            assert_eq!(compute_status_text(WorkspaceLayoutMode::Read, false), "Read Mode");
            assert_eq!(compute_status_text(WorkspaceLayoutMode::Read, true), "Visual Edit");

            let (title, body) = quick_guide_text();
            assert!(title.contains("Summary Editor"));
            assert!(body.contains("Ctrl+1"));
            assert!(body.contains("Alt+["));
            assert!(body.contains("F1"));
        });
    }

    #[test]
    fn test_apply_design_overlay_syncs_all_windows_and_persists_preference() {
        let temp_dir = std::env::temp_dir().join(format!("folio_menu_test_{}", Uuid::new_v4()));
        std::fs::create_dir_all(&temp_dir).expect("create temp dir");
        let stores = AppStores::for_test(&temp_dir);
        let reg = SessionRegistry::new(stores);
        let prefs = reg.stores().preferences.snapshot();

        let (id1, _, _, _) = reg.allocate_labels();
        let mut s1 = DocumentSession::new_blank(id1, &prefs);
        s1.layout_mode = WorkspaceLayoutMode::Read;
        reg.insert(s1);

        let (id2, _, _, _) = reg.allocate_labels();
        let mut s2 = DocumentSession::new_blank(id2, &prefs);
        s2.layout_mode = WorkspaceLayoutMode::Source;
        reg.insert(s2);

        assert!(!reg.stores().preferences.show_design_overlay());

        // Target win-1 (Read mode) with enabled=true, announce=true
        let updates = apply_design_overlay_to_registry(&reg, "win-1", true, true);
        assert!(reg.stores().preferences.show_design_overlay());

        assert_eq!(updates.len(), 2);
        let win1_upd = updates.iter().find(|(wl, _, _)| wl == "win-1").unwrap();
        let win2_upd = updates.iter().find(|(wl, _, _)| wl == "win-2").unwrap();
        assert_eq!(*win1_upd, ("win-1".to_string(), true, true));
        assert_eq!(*win2_upd, ("win-2".to_string(), false, false));

        // Verify session states in registry
        assert!(reg.with_session("win-1", |s| s.is_design_overlay_enabled).unwrap());
        assert!(reg.with_session("win-2", |s| s.is_design_overlay_enabled).unwrap());

        // Close overlay: enabled=false, announce=false
        let updates_off = apply_design_overlay_to_registry(&reg, "win-1", false, false);
        assert!(!reg.stores().preferences.show_design_overlay());
        assert_eq!(updates_off.len(), 2);
        for (_, active, should_announce) in &updates_off {
            assert!(!*active);
            assert!(!*should_announce);
        }
        assert!(!reg.with_session("win-1", |s| s.is_design_overlay_enabled).unwrap());
        assert!(!reg.with_session("win-2", |s| s.is_design_overlay_enabled).unwrap());

        let _ = std::fs::remove_dir_all(&temp_dir);
    }
}
