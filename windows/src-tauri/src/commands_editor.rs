use crate::bridge::{ReadingAppearance, SourceSyncPayload};
use crate::bridge_assets;
use crate::commands_workspace::{resolve_ui_win_label, GetFullSourceResponse};
use crate::doc_webview;
use crate::document::{ContentUpdateOrigin, DocumentSession, SessionRegistry};
use crate::export;
use crate::menu;
use folio_core::{
    HTMLFormatter, HTMLHighlightPatcher, SourceLocator, WorkspaceLayoutMode, ZoomMath,
};
use serde::{Deserialize, Serialize};
use std::time::Duration;
use tauri::{AppHandle, Manager, State, Webview};

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct SyncSourceResponse {
    pub accepted: bool,
    pub content_version: u64,
    pub head_changed: bool,
    pub needs_doc_reload: bool,
    pub dirty: bool,
}

#[derive(Debug, Clone, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct FindMatchCounts {
    pub total: usize,
    pub current: usize,
    #[serde(default)]
    pub replaced: usize,
}

#[derive(Debug, Clone)]
pub struct SourceSyncUpdate {
    pub response: SyncSourceResponse,
    pub changed: bool,
    pub body_changed: bool,
    pub style_blocks_css: Vec<String>,
    pub body_html: String,
}

fn parse_usize_field(val: &serde_json::Value, key: &str) -> usize {
    let Some(v) = val.get(key) else {
        return 0;
    };
    if let Some(u) = v.as_u64() {
        return usize::try_from(u).unwrap_or(0);
    }
    if let Some(i) = v.as_i64() {
        return if i >= 0 {
            usize::try_from(i).unwrap_or(0)
        } else {
            0
        };
    }
    if let Some(f) = v.as_f64() {
        if f.is_finite() && f >= 0.0 {
            return f.trunc() as usize;
        }
    }
    0
}

pub fn parse_find_match_counts(val: &serde_json::Value) -> FindMatchCounts {
    if !val.is_object() {
        return FindMatchCounts::default();
    }
    FindMatchCounts {
        total: parse_usize_field(val, "total"),
        current: parse_usize_field(val, "current"),
        replaced: parse_usize_field(val, "replaced"),
    }
}

pub fn compute_next_zoom(current: f64, delta_step: i32) -> f64 {
    if delta_step > 0 {
        ZoomMath::step_up(current)
    } else if delta_step < 0 {
        ZoomMath::step_down(current)
    } else {
        ZoomMath::DEFAULT_ZOOM
    }
}

pub fn apply_source_edit_to_session(
    session: &mut DocumentSession,
    source: String,
    base_version: Option<u64>,
) -> SourceSyncUpdate {
    if let Some(base) = base_version {
        if base < session.content_version {
            return SourceSyncUpdate {
                response: SyncSourceResponse {
                    accepted: false,
                    content_version: session.content_version,
                    head_changed: false,
                    needs_doc_reload: false,
                    dirty: session.dirty,
                },
                changed: false,
                body_changed: false,
                style_blocks_css: Vec::new(),
                body_html: session.current_body_html.clone(),
            };
        }
    }

    let old_body = session.current_body_html.clone();
    let outcome = session.update_full_source(source, ContentUpdateOrigin::Source, true);
    session.last_synced_source_version = session.content_version;
    let body_changed = old_body != session.current_body_html;

    SourceSyncUpdate {
        response: SyncSourceResponse {
            accepted: true,
            content_version: session.content_version,
            head_changed: outcome.head_changed,
            needs_doc_reload: outcome.needs_doc_reload,
            dirty: session.dirty,
        },
        changed: outcome.changed,
        body_changed,
        style_blocks_css: outcome.style_blocks_css,
        body_html: session.current_body_html.clone(),
    }
}

pub fn remove_annotation_in_session(
    session: &mut DocumentSession,
    index: usize,
) -> Option<(String, Option<SourceSyncPayload>)> {
    let next_body = HTMLHighlightPatcher::remove_highlight_at(&session.current_body_html, index)?;
    if !session.update_body_content(next_body.clone(), ContentUpdateOrigin::External, true) {
        return None;
    }
    let source_sync = if session.layout_mode != WorkspaceLayoutMode::Read {
        session.last_synced_source_version = session.content_version;
        Some(SourceSyncPayload {
            win_label: session.win_label.clone(),
            full_html: session.current_full_html(),
            content_version: session.content_version,
            scroll_hint: None,
            select_range: false,
        })
    } else {
        None
    };
    Some((next_body, source_sync))
}

pub fn doc_webview_for_win(
    app: &AppHandle,
    win_label: &str,
    reg: &SessionRegistry,
) -> Result<tauri::Webview, String> {
    let doc_label = reg
        .with_session(win_label, |s| s.doc_label.clone())
        .ok_or_else(|| format!("Document session '{win_label}' not found"))?;
    app.get_webview(&doc_label)
        .ok_or_else(|| format!("Document webview '{doc_label}' not found"))
}

async fn sleep_ms(ms: u64) {
    let (tx, mut rx) = tauri::async_runtime::channel::<()>(1);
    tauri::async_runtime::spawn_blocking(move || {
        std::thread::sleep(Duration::from_millis(ms));
        let _ = tx.blocking_send(());
    });
    let _ = rx.recv().await;
}

fn step_zoom(
    app: &AppHandle,
    win_label: &str,
    reg: &SessionRegistry,
    delta_step: i32,
) -> Result<f64, String> {
    let current = reg
        .with_session(win_label, |s| s.zoom_level)
        .ok_or_else(|| format!("Document session '{win_label}' not found"))?;
    let next = compute_next_zoom(current, delta_step);
    doc_webview::set_doc_zoom(app, win_label, next)?;
    Ok(next)
}

async fn eval_find_counts(
    app: &AppHandle,
    win_label: &str,
    reg: &SessionRegistry,
    js: &str,
) -> Result<FindMatchCounts, String> {
    let doc_wv = doc_webview_for_win(app, win_label, reg)?;
    let val = export::eval_webview_json(&doc_wv, js).await?;
    Ok(parse_find_match_counts(&val))
}

#[tauri::command]
pub async fn set_layout_mode(
    app: AppHandle,
    webview: Webview,
    state: State<'_, SessionRegistry>,
    mode: WorkspaceLayoutMode,
) -> Result<(), String> {
    let win_label = resolve_ui_win_label(&webview, &state)?;
    menu::switch_layout_mode(&app, &win_label, mode).await
}

#[tauri::command]
pub async fn toggle_visual_editing(
    app: AppHandle,
    webview: Webview,
    state: State<'_, SessionRegistry>,
) -> Result<(), String> {
    let win_label = resolve_ui_win_label(&webview, &state)?;
    menu::toggle_visual_editing(&app, &win_label).await
}

#[tauri::command]
pub fn set_design_overlay(
    app: AppHandle,
    webview: Webview,
    state: State<'_, SessionRegistry>,
    enabled: bool,
    announce: bool,
) -> Result<(), String> {
    let win_label = resolve_ui_win_label(&webview, &state)?;
    menu::set_design_overlay(&app, &win_label, enabled, announce);
    Ok(())
}

#[tauri::command]
pub fn set_reading_appearance(
    app: AppHandle,
    webview: Webview,
    state: State<'_, SessionRegistry>,
    appearance: ReadingAppearance,
) -> Result<(), String> {
    let win_label = resolve_ui_win_label(&webview, &state)?;
    state
        .with_session_mut(&win_label, |s| {
            s.reading_appearance = appearance;
        })
        .ok_or_else(|| format!("Document session '{win_label}' not found"))?;
    let eval_res = doc_webview::eval_doc_js(
        &app,
        &win_label,
        &bridge_assets::js_set_reading_appearance(appearance),
    );
    doc_webview::emit_snapshot_to_ui(&app, &win_label);
    eval_res
}

#[tauri::command]
pub fn set_sidebar_open(
    app: AppHandle,
    webview: Webview,
    state: State<'_, SessionRegistry>,
    open: bool,
) -> Result<(), String> {
    let win_label = resolve_ui_win_label(&webview, &state)?;
    state
        .with_session_mut(&win_label, |s| {
            s.is_sidebar_open = open;
        })
        .ok_or_else(|| format!("Document session '{win_label}' not found"))?;
    doc_webview::emit_snapshot_to_ui(&app, &win_label);
    Ok(())
}

#[tauri::command]
pub fn set_inspector_open(
    app: AppHandle,
    webview: Webview,
    state: State<'_, SessionRegistry>,
    open: bool,
) -> Result<(), String> {
    let win_label = resolve_ui_win_label(&webview, &state)?;
    state
        .with_session_mut(&win_label, |s| {
            s.is_inspector_open = open;
        })
        .ok_or_else(|| format!("Document session '{win_label}' not found"))?;
    doc_webview::emit_snapshot_to_ui(&app, &win_label);
    Ok(())
}

#[tauri::command]
pub fn set_sidebar_tab(
    app: AppHandle,
    webview: Webview,
    state: State<'_, SessionRegistry>,
    tab: u8,
) -> Result<(), String> {
    let win_label = resolve_ui_win_label(&webview, &state)?;
    state
        .with_session_mut(&win_label, |s| {
            s.sidebar_tab = tab.min(2);
        })
        .ok_or_else(|| format!("Document session '{win_label}' not found"))?;
    doc_webview::emit_snapshot_to_ui(&app, &win_label);
    Ok(())
}

#[tauri::command]
pub fn zoom_in(
    app: AppHandle,
    webview: Webview,
    state: State<'_, SessionRegistry>,
) -> Result<f64, String> {
    let win_label = resolve_ui_win_label(&webview, &state)?;
    step_zoom(&app, &win_label, &state, 1)
}

#[tauri::command]
pub fn zoom_out(
    app: AppHandle,
    webview: Webview,
    state: State<'_, SessionRegistry>,
) -> Result<f64, String> {
    let win_label = resolve_ui_win_label(&webview, &state)?;
    step_zoom(&app, &win_label, &state, -1)
}

#[tauri::command]
pub fn zoom_reset(
    app: AppHandle,
    webview: Webview,
    state: State<'_, SessionRegistry>,
) -> Result<f64, String> {
    let win_label = resolve_ui_win_label(&webview, &state)?;
    step_zoom(&app, &win_label, &state, 0)
}

#[tauri::command]
pub fn undo_document(
    app: AppHandle,
    webview: Webview,
    state: State<'_, SessionRegistry>,
) -> Result<(), String> {
    let win_label = resolve_ui_win_label(&webview, &state)?;
    menu::perform_undo_for_win(&app, &win_label)
}

#[tauri::command]
pub fn redo_document(
    app: AppHandle,
    webview: Webview,
    state: State<'_, SessionRegistry>,
) -> Result<(), String> {
    let win_label = resolve_ui_win_label(&webview, &state)?;
    menu::perform_redo_for_win(&app, &win_label)
}

#[tauri::command]
pub async fn capture_full_source(
    app: AppHandle,
    webview: Webview,
    state: State<'_, SessionRegistry>,
) -> Result<GetFullSourceResponse, String> {
    let win_label = resolve_ui_win_label(&webview, &state)?;
    let full_html = menu::capture_latest_full_html(&app, &win_label).await?;
    let content_version = state
        .with_session(&win_label, |s| s.content_version)
        .ok_or_else(|| format!("Document session '{win_label}' not found"))?;
    Ok(GetFullSourceResponse {
        full_html,
        content_version,
    })
}

#[tauri::command]
pub async fn sync_source_edit(
    app: AppHandle,
    webview: Webview,
    state: State<'_, SessionRegistry>,
    source: String,
    base_version: Option<u64>,
) -> Result<SyncSourceResponse, String> {
    let win_label = resolve_ui_win_label(&webview, &state)?;
    let (update, layout_mode) = state
        .with_session_mut(&win_label, |s| {
            let upd = apply_source_edit_to_session(s, source, base_version);
            (upd, s.layout_mode)
        })
        .ok_or_else(|| format!("Document session '{win_label}' not found"))?;

    if update.response.accepted && update.changed {
        if update.response.needs_doc_reload {
            let saved_scroll_y = if layout_mode != WorkspaceLayoutMode::Source {
                if let Ok(doc_wv) = doc_webview_for_win(&app, &win_label, &state) {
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
            doc_webview::reload_doc_webview(&app, &win_label, saved_scroll_y, None)?;
        } else {
            if !update.style_blocks_css.is_empty() {
                doc_webview::eval_doc_js(
                    &app,
                    &win_label,
                    &bridge_assets::js_update_style_blocks(&update.style_blocks_css),
                )?;
            }
            if update.body_changed {
                doc_webview::eval_doc_js(
                    &app,
                    &win_label,
                    &bridge_assets::js_apply_body_snapshot(&update.body_html),
                )?;
            }
        }
        menu::sync_window_title_and_emit(&app, &win_label);
    }

    Ok(update.response)
}

#[tauri::command]
pub fn format_html_source(
    webview: Webview,
    state: State<'_, SessionRegistry>,
    source: String,
) -> Result<String, String> {
    let _win_label = resolve_ui_win_label(&webview, &state)?;
    Ok(HTMLFormatter::format(&source))
}

#[tauri::command]
pub fn format_doc_command(
    app: AppHandle,
    webview: Webview,
    state: State<'_, SessionRegistry>,
    command: String,
    value: Option<String>,
) -> Result<(), String> {
    let win_label = resolve_ui_win_label(&webview, &state)?;
    doc_webview::eval_doc_js(
        &app,
        &win_label,
        &bridge_assets::js_apply_format(&command, value.as_deref()),
    )
}

#[tauri::command]
pub fn open_doc_link_popover(
    app: AppHandle,
    webview: Webview,
    state: State<'_, SessionRegistry>,
) -> Result<(), String> {
    let win_label = resolve_ui_win_label(&webview, &state)?;
    doc_webview::eval_doc_js(&app, &win_label, &bridge_assets::js_open_link_popover())
}

#[tauri::command]
pub fn insert_doc_block(
    app: AppHandle,
    webview: Webview,
    state: State<'_, SessionRegistry>,
    kind: String,
    payload: Option<String>,
) -> Result<(), String> {
    let win_label = resolve_ui_win_label(&webview, &state)?;
    doc_webview::eval_doc_js(
        &app,
        &win_label,
        &bridge_assets::js_insert_block(&kind, payload.as_deref()),
    )
}

#[tauri::command]
pub async fn insert_image_dialog(
    app: AppHandle,
    webview: Webview,
    state: State<'_, SessionRegistry>,
) -> Result<(), String> {
    let win_label = resolve_ui_win_label(&webview, &state)?;
    menu::prompt_and_insert_image(&app, &win_label).await
}

#[tauri::command]
pub fn paste_plain_text_to_doc(
    app: AppHandle,
    webview: Webview,
    state: State<'_, SessionRegistry>,
    plain_text: String,
) -> Result<(), String> {
    let win_label = resolve_ui_win_label(&webview, &state)?;
    doc_webview::eval_doc_js(
        &app,
        &win_label,
        &bridge_assets::js_insert_plain_text(&plain_text),
    )
}

#[tauri::command]
pub async fn scroll_to_heading(
    app: AppHandle,
    webview: Webview,
    state: State<'_, SessionRegistry>,
    id: String,
) -> Result<(), String> {
    let win_label = resolve_ui_win_label(&webview, &state)?;
    let layout = state
        .with_session(&win_label, |s| s.layout_mode)
        .ok_or_else(|| format!("Document session '{win_label}' not found"))?;
    if layout == WorkspaceLayoutMode::Source {
        menu::switch_layout_mode(&app, &win_label, WorkspaceLayoutMode::Split).await?;
        sleep_ms(90).await;
    }
    doc_webview::eval_doc_js(&app, &win_label, &bridge_assets::js_scroll_to_heading(&id))
}

#[tauri::command]
pub async fn scroll_to_annotation(
    app: AppHandle,
    webview: Webview,
    state: State<'_, SessionRegistry>,
    index: usize,
) -> Result<(), String> {
    let win_label = resolve_ui_win_label(&webview, &state)?;
    let layout = state
        .with_session(&win_label, |s| s.layout_mode)
        .ok_or_else(|| format!("Document session '{win_label}' not found"))?;
    if layout == WorkspaceLayoutMode::Source {
        menu::switch_layout_mode(&app, &win_label, WorkspaceLayoutMode::Split).await?;
        sleep_ms(90).await;
    }
    doc_webview::eval_doc_js(
        &app,
        &win_label,
        &bridge_assets::js_scroll_to_annotation(index),
    )
}

#[tauri::command]
pub fn delete_annotation(
    app: AppHandle,
    webview: Webview,
    state: State<'_, SessionRegistry>,
    index: usize,
) -> Result<(), String> {
    let win_label = resolve_ui_win_label(&webview, &state)?;
    let outcome = state
        .with_session_mut(&win_label, |s| remove_annotation_in_session(s, index))
        .ok_or_else(|| format!("Document session '{win_label}' not found"))?;

    if let Some((body_html, source_sync)) = outcome {
        doc_webview::eval_doc_js(
            &app,
            &win_label,
            &bridge_assets::js_apply_body_snapshot(&body_html),
        )?;
        if let Some(payload) = source_sync {
            doc_webview::emit_to_ui(&app, &win_label, doc_webview::EVENT_SOURCE_SYNC, payload);
        }
        menu::sync_window_title_and_emit(&app, &win_label);
    }
    Ok(())
}

#[tauri::command]
pub async fn locate_in_preview(
    app: AppHandle,
    webview: Webview,
    state: State<'_, SessionRegistry>,
    utf16_offset: usize,
) -> Result<bool, String> {
    let win_label = resolve_ui_win_label(&webview, &state)?;
    let (hint, layout_mode) = state
        .with_session(&win_label, |s| {
            let full_html = s.current_full_html();
            let hint = SourceLocator::extract_element_hint(&full_html, utf16_offset);
            (hint, s.layout_mode)
        })
        .ok_or_else(|| format!("Document session '{win_label}' not found"))?;

    let Some(hint) = hint else {
        return Ok(false);
    };

    if layout_mode == WorkspaceLayoutMode::Source {
        menu::switch_layout_mode(&app, &win_label, WorkspaceLayoutMode::Split).await?;
        sleep_ms(110).await;
    }

    doc_webview::eval_doc_js(
        &app,
        &win_label,
        &bridge_assets::js_locate_element_in_preview(&hint),
    )?;
    Ok(true)
}

#[tauri::command]
pub fn select_breadcrumb_index(
    app: AppHandle,
    webview: Webview,
    state: State<'_, SessionRegistry>,
    index: usize,
) -> Result<(), String> {
    let win_label = resolve_ui_win_label(&webview, &state)?;
    doc_webview::eval_doc_js(
        &app,
        &win_label,
        &bridge_assets::js_select_breadcrumb_index(index),
    )
}

#[tauri::command]
pub async fn nav_doc_back(
    app: AppHandle,
    webview: Webview,
    state: State<'_, SessionRegistry>,
) -> Result<bool, String> {
    let win_label = resolve_ui_win_label(&webview, &state)?;
    let doc_wv = doc_webview_for_win(&app, &win_label, &state)?;
    let val = export::eval_webview_json(&doc_wv, &bridge_assets::js_navigate_back()).await?;
    Ok(val.as_bool().unwrap_or(false))
}

#[tauri::command]
pub async fn nav_doc_forward(
    app: AppHandle,
    webview: Webview,
    state: State<'_, SessionRegistry>,
) -> Result<bool, String> {
    let win_label = resolve_ui_win_label(&webview, &state)?;
    let doc_wv = doc_webview_for_win(&app, &win_label, &state)?;
    let val = export::eval_webview_json(&doc_wv, &bridge_assets::js_navigate_forward()).await?;
    Ok(val.as_bool().unwrap_or(false))
}

#[tauri::command]
pub async fn find_in_doc(
    app: AppHandle,
    webview: Webview,
    state: State<'_, SessionRegistry>,
    query: String,
) -> Result<FindMatchCounts, String> {
    let win_label = resolve_ui_win_label(&webview, &state)?;
    eval_find_counts(&app, &win_label, &state, &bridge_assets::js_find_in_page(&query)).await
}

#[tauri::command]
pub async fn find_next_in_doc(
    app: AppHandle,
    webview: Webview,
    state: State<'_, SessionRegistry>,
) -> Result<FindMatchCounts, String> {
    let win_label = resolve_ui_win_label(&webview, &state)?;
    eval_find_counts(&app, &win_label, &state, &bridge_assets::js_find_next()).await
}

#[tauri::command]
pub async fn find_prev_in_doc(
    app: AppHandle,
    webview: Webview,
    state: State<'_, SessionRegistry>,
) -> Result<FindMatchCounts, String> {
    let win_label = resolve_ui_win_label(&webview, &state)?;
    eval_find_counts(&app, &win_label, &state, &bridge_assets::js_find_prev()).await
}

#[tauri::command]
pub async fn replace_current_in_doc(
    app: AppHandle,
    webview: Webview,
    state: State<'_, SessionRegistry>,
    replacement: String,
) -> Result<FindMatchCounts, String> {
    let win_label = resolve_ui_win_label(&webview, &state)?;
    eval_find_counts(
        &app,
        &win_label,
        &state,
        &bridge_assets::js_replace_current(&replacement),
    )
    .await
}

#[tauri::command]
pub async fn replace_all_in_doc(
    app: AppHandle,
    webview: Webview,
    state: State<'_, SessionRegistry>,
    replacement: String,
) -> Result<FindMatchCounts, String> {
    let win_label = resolve_ui_win_label(&webview, &state)?;
    eval_find_counts(
        &app,
        &win_label,
        &state,
        &bridge_assets::js_replace_all(&replacement),
    )
    .await
}

#[tauri::command]
pub fn clear_find_in_doc(
    app: AppHandle,
    webview: Webview,
    state: State<'_, SessionRegistry>,
) -> Result<(), String> {
    let win_label = resolve_ui_win_label(&webview, &state)?;
    doc_webview::eval_doc_js(&app, &win_label, &bridge_assets::js_clear_find())
}

#[cfg(test)]
mod tests {
    use super::*;
    use folio_core::AppPreferencesData;

    #[test]
    fn test_apply_source_edit_stale_css_hot_patch_and_head_reload() {
        let prefs = AppPreferencesData::default();
        let initial_html = "<!DOCTYPE html>\n<html>\n<head>\n  <meta charset=\"utf-8\">\n  <style id=\"theme\">\n    body { color: #111; }\n  </style>\n</head>\n<body>\n  <p>Original Body</p>\n</body>\n</html>";
        let mut session = DocumentSession::new_from_template(1, initial_html, &prefs);
        assert_eq!(session.content_version, 0);

        // 1. Body edit brings content_version to 1 and includes an annotation mark
        let body_with_mark = "\n  <p>Body with <mark style=\"background: rgba(250, 204, 21, 0.35);\" data-note=\"note-1\">Key Point</mark></p>\n".to_string();
        assert!(session.update_body_content(body_with_mark, ContentUpdateOrigin::Visual, true));
        assert_eq!(session.content_version, 1);
        assert_eq!(session.annotations.len(), 1);

        // 2. Stale base_version = Some(0) must be rejected without mutating session
        let snapshot_before_stale = session.current_full_html();
        let stale_update = apply_source_edit_to_session(
            &mut session,
            "<html><body><p>Stale Overwrite</p></body></html>".to_string(),
            Some(0),
        );
        assert!(!stale_update.response.accepted);
        assert!(!stale_update.changed);
        assert_eq!(stale_update.response.content_version, 1);
        assert_eq!(session.content_version, 1);
        assert_eq!(session.current_full_html(), snapshot_before_stale);

        // 3. Matching base_version = Some(1) updating only CSS triggers hot patch (no doc reload)
        let css_source = session
            .current_full_html()
            .replace("color: #111;", "color: #2563eb;");
        let css_update = apply_source_edit_to_session(&mut session, css_source, Some(1));
        assert!(css_update.response.accepted);
        assert!(css_update.changed);
        assert!(css_update.response.head_changed);
        assert!(!css_update.response.needs_doc_reload);
        assert!(!css_update.body_changed);
        assert!(!css_update.style_blocks_css.is_empty());
        assert!(css_update.style_blocks_css[0].contains("color: #2563eb;"));
        assert_eq!(css_update.response.content_version, 2);
        assert_eq!(session.last_synced_source_version, 2);

        // 4. Matching base_version = Some(2) inserting <title> in <head> requires doc reload
        let head_source = session
            .current_full_html()
            .replace("</head>", "  <title>Updated</title>\n</head>");
        let head_update = apply_source_edit_to_session(&mut session, head_source, Some(2));
        assert!(head_update.response.accepted);
        assert!(head_update.changed);
        assert!(head_update.response.head_changed);
        assert!(head_update.response.needs_doc_reload);
        assert_eq!(head_update.response.content_version, 3);
        assert_eq!(session.last_synced_source_version, 3);

        // 5. Delete annotation pure logic & Undo restoration
        assert!(remove_annotation_in_session(&mut session, 99).is_none());
        let (cleaned_body, _) =
            remove_annotation_in_session(&mut session, 0).expect("annotation 0 should be removed");
        assert!(!cleaned_body.contains("<mark"));
        assert!(cleaned_body.contains("Key Point"));
        assert!(session.annotations.is_empty());
        assert_eq!(session.content_version, 4);

        let undone = session.undo().expect("undo annotation deletion");
        assert!(undone.body_html.contains("<mark"));
        assert_eq!(session.annotations.len(), 1);
        assert_eq!(session.annotations[0].text, "Key Point");
    }

    #[test]
    fn test_parse_find_match_counts_and_zoom_math() {
        assert_eq!(
            parse_find_match_counts(&serde_json::json!({
                "total": 5,
                "current": 2,
                "replaced": 3
            })),
            FindMatchCounts {
                total: 5,
                current: 2,
                replaced: 3,
            }
        );

        assert_eq!(
            parse_find_match_counts(&serde_json::json!({
                "total": 4.0,
                "current": 1
            })),
            FindMatchCounts {
                total: 4,
                current: 1,
                replaced: 0,
            }
        );

        assert_eq!(
            parse_find_match_counts(&serde_json::json!({})),
            FindMatchCounts::default()
        );
        assert_eq!(
            parse_find_match_counts(&serde_json::Value::Null),
            FindMatchCounts::default()
        );
        assert_eq!(
            parse_find_match_counts(&serde_json::json!({
                "total": -3,
                "current": "invalid"
            })),
            FindMatchCounts::default()
        );

        assert_eq!(compute_next_zoom(1.0, 1), 1.1);
        assert_eq!(compute_next_zoom(1.1, 1), 1.2);
        assert_eq!(compute_next_zoom(2.0, 1), 2.0);
        assert_eq!(compute_next_zoom(1.0, -1), 0.9);
        assert_eq!(compute_next_zoom(0.5, -1), 0.5);
        assert_eq!(compute_next_zoom(1.6, 0), ZoomMath::DEFAULT_ZOOM);
    }
}
