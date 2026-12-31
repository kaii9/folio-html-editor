use crate::bridge::{SourceSyncPayload, WorkspaceSnapshotDto};
use crate::doc_webview;
use crate::document::SessionRegistry;
use crate::menu;
use folio_core::{SummaryTemplate, SummaryTemplates, WorkspaceLayoutMode};
use serde::Serialize;
use std::path::PathBuf;
use tauri::{AppHandle, Manager, Runtime, State, Webview};

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct GetFullSourceResponse {
    pub full_html: String,
    pub content_version: u64,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct OpenWindowDto {
    pub win_label: String,
    pub title: String,
    pub dirty: bool,
    pub focused: bool,
}

pub fn is_authorized_ui_label(label: &str) -> bool {
    label.starts_with("ui-")
}

pub fn ensure_ui_webview<R: Runtime>(webview: &tauri::Webview<R>) -> Result<(), String> {
    let label = webview.label();
    if is_authorized_ui_label(label) {
        Ok(())
    } else {
        Err(format!(
            "Unauthorized webview caller '{label}': only ui-* webviews are allowed"
        ))
    }
}

pub fn resolve_ui_win_label<R: Runtime>(
    webview: &tauri::Webview<R>,
    reg: &SessionRegistry,
) -> Result<String, String> {
    ensure_ui_webview(webview)?;
    let label = webview.label();
    reg.win_label_for_webview(label)
        .ok_or_else(|| format!("Document session not found for UI webview '{label}'"))
}

pub fn resolve_ui_win_label_from_str(
    webview_label: &str,
    reg: &SessionRegistry,
) -> Result<String, String> {
    if !is_authorized_ui_label(webview_label) {
        return Err(format!(
            "Unauthorized webview caller '{webview_label}': only ui-* webviews are allowed"
        ));
    }
    reg.win_label_for_webview(webview_label)
        .ok_or_else(|| format!("Document session not found for UI webview '{webview_label}'"))
}

pub fn compute_effective_doc_visibility(
    requested_visible: bool,
    layout_mode: WorkspaceLayoutMode,
) -> bool {
    requested_visible && layout_mode != WorkspaceLayoutMode::Source
}

pub fn template_html_by_id(template_id: &str) -> String {
    SummaryTemplates::all()
        .into_iter()
        .find(|t| t.id == template_id)
        .map(|t| t.html)
        .unwrap_or_else(|| SummaryTemplates::blank().html)
}

pub fn collect_recent_paths(reg: &SessionRegistry) -> Vec<String> {
    reg.stores()
        .recent
        .recent_paths(true)
        .into_iter()
        .map(|p| p.to_string_lossy().into_owned())
        .collect()
}

pub fn collect_open_windows(reg: &SessionRegistry) -> Vec<OpenWindowDto> {
    let focused = reg.focused_or_first_win_label();
    let ordered = reg.ordered_win_labels();
    let mut windows = Vec::with_capacity(ordered.len());
    for wl in ordered {
        if let Some(dto) = reg.with_session(&wl, |s| OpenWindowDto {
            win_label: s.win_label.clone(),
            title: s.title.clone(),
            dirty: s.dirty,
            focused: focused.as_deref() == Some(wl.as_str()),
        }) {
            windows.push(dto);
        }
    }
    windows
}

#[tauri::command]
pub fn get_workspace_snapshot(
    webview: Webview,
    state: State<'_, SessionRegistry>,
) -> Result<WorkspaceSnapshotDto, String> {
    let win_label = resolve_ui_win_label(&webview, &state)?;
    state
        .with_session(&win_label, |s| s.to_snapshot_dto())
        .ok_or_else(|| format!("Document session '{win_label}' not found"))
}

#[tauri::command]
pub fn get_full_source(
    webview: Webview,
    state: State<'_, SessionRegistry>,
) -> Result<GetFullSourceResponse, String> {
    let win_label = resolve_ui_win_label(&webview, &state)?;
    state
        .with_session(&win_label, |s| GetFullSourceResponse {
            full_html: s.current_full_html(),
            content_version: s.content_version,
        })
        .ok_or_else(|| format!("Document session '{win_label}' not found"))
}

#[tauri::command]
pub fn list_templates(webview: Webview) -> Result<Vec<SummaryTemplate>, String> {
    ensure_ui_webview(&webview)?;
    Ok(SummaryTemplates::all())
}

#[tauri::command]
pub async fn new_blank_window(app: AppHandle, webview: Webview) -> Result<String, String> {
    ensure_ui_webview(&webview)?;
    menu::open_blank_window(&app, None).await
}

#[tauri::command]
pub async fn new_window_from_template(
    app: AppHandle,
    webview: Webview,
    template_id: String,
) -> Result<String, String> {
    ensure_ui_webview(&webview)?;
    menu::open_blank_window(&app, Some(template_html_by_id(&template_id))).await
}

#[tauri::command]
pub async fn open_file_dialog(
    app: AppHandle,
    webview: Webview,
    state: State<'_, SessionRegistry>,
) -> Result<Vec<String>, String> {
    let win_label = resolve_ui_win_label(&webview, &state)?;
    menu::prompt_open_file(&app, Some(&win_label)).await
}

#[tauri::command]
pub async fn open_file_path(
    app: AppHandle,
    webview: Webview,
    path: String,
) -> Result<Vec<String>, String> {
    ensure_ui_webview(&webview)?;
    if path.trim().is_empty() {
        return Err("File path must not be empty".to_string());
    }
    Ok(menu::open_paths_in_windows(&app, vec![PathBuf::from(path)]).await)
}

#[tauri::command]
pub async fn open_folder_dialog(
    app: AppHandle,
    webview: Webview,
    state: State<'_, SessionRegistry>,
) -> Result<(), String> {
    let win_label = resolve_ui_win_label(&webview, &state)?;
    menu::prompt_open_folder(&app, &win_label).await
}

#[tauri::command]
pub async fn load_folder(
    app: AppHandle,
    webview: Webview,
    state: State<'_, SessionRegistry>,
    path: String,
) -> Result<(), String> {
    let win_label = resolve_ui_win_label(&webview, &state)?;
    if path.trim().is_empty() {
        return Err("Folder path must not be empty".to_string());
    }
    menu::load_folder_into_win(&app, &win_label, PathBuf::from(path)).await
}

#[tauri::command]
pub fn get_recent_paths(
    webview: Webview,
    state: State<'_, SessionRegistry>,
) -> Result<Vec<String>, String> {
    ensure_ui_webview(&webview)?;
    Ok(collect_recent_paths(&state))
}

#[tauri::command]
pub fn clear_recent_paths(
    app: AppHandle,
    webview: Webview,
    state: State<'_, SessionRegistry>,
) -> Result<(), String> {
    let win_label = resolve_ui_win_label(&webview, &state)?;
    state.stores().recent.clear();
    let _ = menu::rebuild_app_menu(&app);
    doc_webview::emit_snapshot_to_ui(&app, &win_label);
    Ok(())
}

#[tauri::command]
pub async fn save_document(
    app: AppHandle,
    webview: Webview,
    state: State<'_, SessionRegistry>,
) -> Result<bool, String> {
    let win_label = resolve_ui_win_label(&webview, &state)?;
    menu::save_document_for_win(&app, &win_label, false).await
}

#[tauri::command]
pub async fn save_document_as(
    app: AppHandle,
    webview: Webview,
    state: State<'_, SessionRegistry>,
) -> Result<bool, String> {
    let win_label = resolve_ui_win_label(&webview, &state)?;
    menu::save_document_for_win(&app, &win_label, true).await
}

#[tauri::command]
pub fn rename_document(
    app: AppHandle,
    webview: Webview,
    state: State<'_, SessionRegistry>,
    new_name: String,
) -> Result<String, String> {
    let win_label = resolve_ui_win_label(&webview, &state)?;
    let prefs = state.stores().preferences.snapshot();
    let new_path = state
        .with_session_mut(&win_label, |s| s.rename_file(&new_name, &prefs, state.stores()))
        .ok_or_else(|| format!("Document session '{win_label}' not found"))??;

    menu::sync_window_title_and_emit(&app, &win_label);
    let _ = menu::rebuild_app_menu(&app);
    Ok(new_path.to_string_lossy().into_owned())
}

#[tauri::command]
pub fn reload_external_document(
    app: AppHandle,
    webview: Webview,
    state: State<'_, SessionRegistry>,
) -> Result<(), String> {
    let win_label = resolve_ui_win_label(&webview, &state)?;
    let prefs = state.stores().preferences.snapshot();
    let payload = state
        .with_session_mut(&win_label, |s| -> Result<SourceSyncPayload, String> {
            s.reload_from_disk(&prefs, state.stores())?;
            s.last_synced_source_version = s.content_version;
            Ok(SourceSyncPayload {
                win_label: s.win_label.clone(),
                full_html: s.current_full_html(),
                content_version: s.content_version,
                scroll_hint: None,
                select_range: false,
            })
        })
        .ok_or_else(|| format!("Document session '{win_label}' not found"))??;

    doc_webview::reload_doc_webview(&app, &win_label, None, None)?;
    doc_webview::emit_to_ui(&app, &win_label, doc_webview::EVENT_SOURCE_SYNC, payload);
    menu::sync_window_title_and_emit(&app, &win_label);
    let _ = menu::rebuild_app_menu(&app);
    Ok(())
}

#[tauri::command]
pub fn ignore_external_change(
    app: AppHandle,
    webview: Webview,
    state: State<'_, SessionRegistry>,
) -> Result<(), String> {
    let win_label = resolve_ui_win_label(&webview, &state)?;
    state
        .with_session_mut(&win_label, |s| {
            s.external_change_pending = false;
        })
        .ok_or_else(|| format!("Document session '{win_label}' not found"))?;

    doc_webview::emit_snapshot_to_ui(&app, &win_label);
    Ok(())
}

#[tauri::command]
pub async fn close_window_confirm(
    app: AppHandle,
    webview: Webview,
    state: State<'_, SessionRegistry>,
) -> Result<bool, String> {
    let win_label = resolve_ui_win_label(&webview, &state)?;
    menu::confirm_and_close_window(&app, &win_label).await
}

#[tauri::command]
pub fn set_doc_bounds(
    app: AppHandle,
    webview: Webview,
    state: State<'_, SessionRegistry>,
    x: f64,
    y: f64,
    width: f64,
    height: f64,
) -> Result<(), String> {
    let win_label = resolve_ui_win_label(&webview, &state)?;
    doc_webview::update_doc_bounds(&app, &win_label, x, y, width, height)
}

#[tauri::command]
pub fn set_doc_visible(
    app: AppHandle,
    webview: Webview,
    state: State<'_, SessionRegistry>,
    visible: bool,
) -> Result<(), String> {
    let win_label = resolve_ui_win_label(&webview, &state)?;
    let layout_mode = state
        .with_session(&win_label, |s| s.layout_mode)
        .ok_or_else(|| format!("Document session '{win_label}' not found"))?;
    let effective = compute_effective_doc_visibility(visible, layout_mode);
    doc_webview::set_doc_visible(&app, &win_label, effective)
}

#[tauri::command]
pub fn focus_doc_webview(
    app: AppHandle,
    webview: Webview,
    state: State<'_, SessionRegistry>,
) -> Result<(), String> {
    let win_label = resolve_ui_win_label(&webview, &state)?;
    doc_webview::focus_doc(&app, &win_label)
}

#[tauri::command]
pub fn focus_document_window(
    app: AppHandle,
    webview: Webview,
    state: State<'_, SessionRegistry>,
    target_win_label: String,
) -> Result<(), String> {
    ensure_ui_webview(&webview)?;
    let exists = state.with_session(&target_win_label, |_| ()).is_some();
    if !exists {
        return Err(format!("Document session '{target_win_label}' not found"));
    }

    let window = app
        .get_window(&target_win_label)
        .ok_or_else(|| format!("Document window '{target_win_label}' not found"))?;
    if window.is_minimized().unwrap_or(false) {
        window
            .unminimize()
            .map_err(|e| format!("Failed to unminimize window '{target_win_label}': {e}"))?;
    }
    window
        .show()
        .map_err(|e| format!("Failed to show window '{target_win_label}': {e}"))?;
    window
        .set_focus()
        .map_err(|e| format!("Failed to focus window '{target_win_label}': {e}"))?;

    state.set_focused(Some(target_win_label));
    let _ = menu::rebuild_app_menu(&app);
    Ok(())
}

#[tauri::command]
pub fn cycle_document_window(
    app: AppHandle,
    webview: Webview,
    state: State<'_, SessionRegistry>,
    backward: bool,
) -> Result<(), String> {
    let win_label = resolve_ui_win_label(&webview, &state)?;
    menu::cycle_window(&app, &win_label, backward);
    Ok(())
}

#[tauri::command]
pub fn list_open_windows(
    webview: Webview,
    state: State<'_, SessionRegistry>,
) -> Result<Vec<OpenWindowDto>, String> {
    ensure_ui_webview(&webview)?;
    Ok(collect_open_windows(&state))
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::document::{AppStores, DocumentSession};
    use folio_core::AppPreferencesData;
    use uuid::Uuid;

    #[test]
    fn test_is_authorized_ui_label_and_effective_doc_visibility() {
        assert!(is_authorized_ui_label("ui-1"));
        assert!(is_authorized_ui_label("ui-42"));

        assert!(!is_authorized_ui_label("doc-1"));
        assert!(!is_authorized_ui_label("win-1"));
        assert!(!is_authorized_ui_label(""));
        assert!(!is_authorized_ui_label("UI-1"));

        assert!(!compute_effective_doc_visibility(true, WorkspaceLayoutMode::Source));
        assert!(!compute_effective_doc_visibility(false, WorkspaceLayoutMode::Source));

        assert!(compute_effective_doc_visibility(true, WorkspaceLayoutMode::Read));
        assert!(!compute_effective_doc_visibility(false, WorkspaceLayoutMode::Read));

        assert!(compute_effective_doc_visibility(true, WorkspaceLayoutMode::Split));
        assert!(!compute_effective_doc_visibility(false, WorkspaceLayoutMode::Split));
    }

    #[test]
    fn test_template_lookup_and_recent_window_list_helpers() {
        let tech = SummaryTemplates::tech_summary();
        let meeting = SummaryTemplates::meeting_minutes();
        let blank = SummaryTemplates::blank();

        assert_eq!(template_html_by_id("tech-summary"), tech.html);
        assert_eq!(template_html_by_id("meeting-minutes"), meeting.html);
        assert_eq!(template_html_by_id("unknown-template-id"), blank.html);

        let temp_dir = std::env::temp_dir().join(format!("folio_cmd_ws_{}", Uuid::new_v4()));
        std::fs::create_dir_all(&temp_dir).expect("create temp dir");

        let stores = AppStores::for_test(&temp_dir.join("stores"));
        let recent_a = temp_dir.join("alpha.html");
        let recent_b = temp_dir.join("beta.html");
        std::fs::write(&recent_a, "<html><body>A</body></html>").unwrap();
        std::fs::write(&recent_b, "<html><body>B</body></html>").unwrap();
        stores.recent.record(&recent_a);
        stores.recent.record(&recent_b);

        let reg = SessionRegistry::new(stores);
        let prefs = AppPreferencesData::default();

        let (id1, _, _, _) = reg.allocate_labels();
        let mut s1 = DocumentSession::new_blank(id1, &prefs);
        s1.title = "Doc One".to_string();
        s1.dirty = true;
        reg.insert(s1);

        let (id2, _, _, _) = reg.allocate_labels();
        let mut s2 = DocumentSession::new_blank(id2, &prefs);
        s2.title = "Doc Two".to_string();
        reg.insert(s2);

        assert_eq!(
            resolve_ui_win_label_from_str("ui-1", &reg),
            Ok("win-1".to_string())
        );
        assert_eq!(
            resolve_ui_win_label_from_str("ui-2", &reg),
            Ok("win-2".to_string())
        );
        assert!(resolve_ui_win_label_from_str("doc-1", &reg).is_err());
        assert!(resolve_ui_win_label_from_str("ui-999", &reg).is_err());

        reg.set_focused(Some("win-2".to_string()));
        let windows = collect_open_windows(&reg);
        assert_eq!(
            windows,
            vec![
                OpenWindowDto {
                    win_label: "win-1".to_string(),
                    title: "Doc One".to_string(),
                    dirty: true,
                    focused: false,
                },
                OpenWindowDto {
                    win_label: "win-2".to_string(),
                    title: "Doc Two".to_string(),
                    dirty: false,
                    focused: true,
                },
            ]
        );

        let recents = collect_recent_paths(&reg);
        assert_eq!(recents.len(), 2);
        assert!(recents[0].ends_with("beta.html"));
        assert!(recents[1].ends_with("alpha.html"));

        let _ = std::fs::remove_dir_all(&temp_dir);
    }
}
