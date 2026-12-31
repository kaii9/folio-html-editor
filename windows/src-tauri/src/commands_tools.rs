use crate::bridge::SourceSyncPayload;
use crate::bridge_assets;
use crate::commands_editor::doc_webview_for_win;
use crate::commands_workspace::{ensure_ui_webview, resolve_ui_win_label};
use crate::doc_webview;
use crate::document::{
    AppStores, ContentUpdateOrigin, DocumentSession, SessionRegistry, SourceUpdateOutcome,
};
use crate::export;
use crate::menu;
use folio_core::{
    AppPreferencesData, DocumentSecurityPolicy, FolioL10n, HTMLDiffEngine, HTMLDiffResult,
    HtmlDocumentModel, HtmlRoundTripper, StyleBlockManager, VersionSnapshot, VersionSnapshotKind,
    VersionSnapshotSaveOutcome, WorkspaceLayoutMode,
};
use serde::Serialize;
use std::collections::BTreeMap;
use std::path::Path;
use tauri::{AppHandle, State, Webview};
use tauri_plugin_opener::OpenerExt;

const BASE_THEME_CSS: &str =
    ":root {\n  --bg: #ffffff;\n  --text: #1d1d1f;\n  --accent: #0071e3;\n}";

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct QuickGuideDto {
    pub title: String,
    pub body: String,
    pub version: String,
    pub app_name: String,
}

#[derive(Debug, Clone)]
pub struct HeadUpdateSync {
    pub outcome: SourceUpdateOutcome,
    pub full_html: String,
    pub content_version: u64,
    pub layout_mode: WorkspaceLayoutMode,
}

pub fn apply_head_update_to_session<F>(
    session: &mut DocumentSession,
    mut_head: F,
) -> HeadUpdateSync
where
    F: FnOnce(&str) -> String,
{
    let updated_head = mut_head(&session.model.head_section);
    let temp_model = HtmlDocumentModel {
        head_section: updated_head,
        ..session.model.clone()
    };
    let updated_full = HtmlRoundTripper::recompose(&temp_model, &session.current_body_html);
    let outcome = session.update_full_source(updated_full, ContentUpdateOrigin::Source, true);
    if outcome.changed && session.layout_mode != WorkspaceLayoutMode::Read {
        session.last_synced_source_version = session.content_version;
    }
    HeadUpdateSync {
        outcome,
        full_html: session.current_full_html(),
        content_version: session.content_version,
        layout_mode: session.layout_mode,
    }
}

pub fn restore_session_from_snapshot(
    session: &mut DocumentSession,
    snapshot_html: String,
    current_captured_html: &str,
    stores: &AppStores,
) -> SourceUpdateOutcome {
    if let Some(ref path) = session.file_path {
        let _ = stores.snapshots.save_snapshot(
            current_captured_html,
            path,
            VersionSnapshotKind::PreRestore,
            None,
            None,
        );
    }
    let outcome = session.update_full_source(snapshot_html, ContentUpdateOrigin::External, true);
    if outcome.changed && session.layout_mode != WorkspaceLayoutMode::Read {
        session.last_synced_source_version = session.content_version;
    }
    outcome
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SessionPreferenceSync {
    pub win_label: String,
    pub language: String,
    pub design_overlay_changed: bool,
    pub design_overlay_active: bool,
    pub design_overlay_announce: bool,
}

pub fn apply_preferences_to_registry(
    reg: &SessionRegistry,
    prefs: AppPreferencesData,
) -> (AppPreferencesData, Vec<SessionPreferenceSync>) {
    let prev_pref_overlay = reg.stores().preferences.show_design_overlay();
    reg.stores().preferences.set_all(prefs);
    let saved = reg.stores().preferences.snapshot();
    let lang = FolioL10n::language_code().to_string();
    let focused_win = reg.focused_or_first_win_label();
    let overlay_pref_changed = prev_pref_overlay != saved.show_design_overlay;
    let win_labels = reg.ordered_win_labels();
    let mut updates = Vec::with_capacity(win_labels.len());

    for win_label in win_labels {
        let updated = reg.with_session_mut(&win_label, |s| {
            s.language = lang.clone();
            s.status_text = menu::compute_status_text(s.layout_mode, s.is_visual_editing);

            let session_overlay_changed = s.is_design_overlay_enabled != saved.show_design_overlay;
            if overlay_pref_changed || session_overlay_changed {
                s.is_design_overlay_enabled = saved.show_design_overlay;
            }
            let design_overlay_changed = overlay_pref_changed || session_overlay_changed;
            let design_overlay_active =
                s.is_design_overlay_enabled && s.layout_mode != WorkspaceLayoutMode::Source;
            let design_overlay_announce = design_overlay_changed
                && focused_win.as_deref() == Some(win_label.as_str())
                && s.layout_mode != WorkspaceLayoutMode::Source;

            SessionPreferenceSync {
                win_label: win_label.clone(),
                language: lang.clone(),
                design_overlay_changed,
                design_overlay_active,
                design_overlay_announce,
            }
        });
        if let Some(sync) = updated {
            updates.push(sync);
        }
    }

    (saved, updates)
}

async fn capture_doc_scroll_y(
    app: &AppHandle,
    win_label: &str,
    reg: &SessionRegistry,
    layout_mode: WorkspaceLayoutMode,
) -> Option<f64> {
    if layout_mode == WorkspaceLayoutMode::Source {
        return None;
    }
    let doc_wv = doc_webview_for_win(app, win_label, reg).ok()?;
    export::eval_webview_json(
        &doc_wv,
        "Number(window.scrollY || window.pageYOffset || 0)",
    )
    .await
    .ok()
    .and_then(|v| v.as_f64())
    .filter(|v| v.is_finite())
}

async fn sync_head_update_to_windows(
    app: &AppHandle,
    win_label: &str,
    reg: &SessionRegistry,
    sync: HeadUpdateSync,
) -> Result<(), String> {
    if !sync.outcome.changed {
        return Ok(());
    }

    if sync.outcome.needs_doc_reload {
        let saved_scroll_y = capture_doc_scroll_y(app, win_label, reg, sync.layout_mode).await;
        doc_webview::reload_doc_webview(app, win_label, saved_scroll_y, None)?;
    } else if !sync.outcome.style_blocks_css.is_empty() {
        doc_webview::eval_doc_js(
            app,
            win_label,
            &bridge_assets::js_update_style_blocks(&sync.outcome.style_blocks_css),
        )?;
    }

    if sync.layout_mode != WorkspaceLayoutMode::Read {
        doc_webview::emit_to_ui(
            app,
            win_label,
            doc_webview::EVENT_SOURCE_SYNC,
            SourceSyncPayload {
                win_label: win_label.to_string(),
                full_html: sync.full_html,
                content_version: sync.content_version,
                scroll_hint: None,
                select_range: false,
            },
        );
    }

    menu::sync_window_title_and_emit(app, win_label);
    Ok(())
}

// ============================================================================
// Inspector Commands
// ============================================================================

#[tauri::command]
pub fn update_inspector_element(
    app: AppHandle,
    webview: Webview,
    state: State<'_, SessionRegistry>,
    element_id: String,
    classes: Vec<String>,
    inline_style: BTreeMap<String, String>,
) -> Result<(), String> {
    let win_label = resolve_ui_win_label(&webview, &state)?;
    state
        .with_session_mut(&win_label, |s| {
            s.inspector_element.id = element_id.clone();
            s.inspector_element.classes = classes.clone();
            for (prop, val) in &inline_style {
                if val.is_empty() {
                    s.inspector_element.styles.remove(prop);
                } else {
                    s.inspector_element.styles.insert(prop.clone(), val.clone());
                }
            }
        })
        .ok_or_else(|| format!("Document session '{win_label}' not found"))?;

    let eval_res = doc_webview::eval_doc_js(
        &app,
        &win_label,
        &bridge_assets::js_update_selected_element(&element_id, &classes, &inline_style),
    );
    doc_webview::emit_snapshot_to_ui(&app, &win_label);
    eval_res
}

#[tauri::command]
pub async fn update_css_block(
    app: AppHandle,
    webview: Webview,
    state: State<'_, SessionRegistry>,
    block_index: usize,
    css: String,
) -> Result<(), String> {
    let win_label = resolve_ui_win_label(&webview, &state)?;
    let sync = state
        .with_session_mut(&win_label, |s| {
            apply_head_update_to_session(s, |head| {
                StyleBlockManager::replace_style_block(head, block_index, &css)
            })
        })
        .ok_or_else(|| format!("Document session '{win_label}' not found"))?;

    sync_head_update_to_windows(&app, &win_label, &state, sync).await
}

#[tauri::command]
pub async fn append_css_block(
    app: AppHandle,
    webview: Webview,
    state: State<'_, SessionRegistry>,
    css: Option<String>,
    id: Option<String>,
) -> Result<(), String> {
    let win_label = resolve_ui_win_label(&webview, &state)?;
    let css_text = css.unwrap_or_else(|| {
        format!(
            "/* {} */\nbody {{\n}}\n",
            FolioL10n::text("自定义新样式块", "Custom style block")
        )
    });
    let clean_id = id
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(ToOwned::to_owned);

    let sync = state
        .with_session_mut(&win_label, |s| {
            apply_head_update_to_session(s, |head| {
                StyleBlockManager::append_style_block(head, &css_text, clean_id.as_deref())
            })
        })
        .ok_or_else(|| format!("Document session '{win_label}' not found"))?;

    sync_head_update_to_windows(&app, &win_label, &state, sync).await
}

#[tauri::command]
pub async fn update_root_variable(
    app: AppHandle,
    webview: Webview,
    state: State<'_, SessionRegistry>,
    name: String,
    value: String,
) -> Result<(), String> {
    let win_label = resolve_ui_win_label(&webview, &state)?;
    let sync = state
        .with_session_mut(&win_label, |s| {
            apply_head_update_to_session(s, |head| {
                StyleBlockManager::update_root_variable(head, &name, &value)
            })
        })
        .ok_or_else(|| format!("Document session '{win_label}' not found"))?;

    sync_head_update_to_windows(&app, &win_label, &state, sync).await
}

#[tauri::command]
pub async fn upsert_class_rule(
    app: AppHandle,
    webview: Webview,
    state: State<'_, SessionRegistry>,
    class_name: String,
    declarations: BTreeMap<String, String>,
) -> Result<(), String> {
    let win_label = resolve_ui_win_label(&webview, &state)?;
    let sync = state
        .with_session_mut(&win_label, |s| {
            apply_head_update_to_session(s, |head| {
                StyleBlockManager::upsert_class_rule(head, &class_name, &declarations)
            })
        })
        .ok_or_else(|| format!("Document session '{win_label}' not found"))?;

    sync_head_update_to_windows(&app, &win_label, &state, sync).await
}

#[tauri::command]
pub async fn insert_base_theme(
    app: AppHandle,
    webview: Webview,
    state: State<'_, SessionRegistry>,
) -> Result<(), String> {
    let win_label = resolve_ui_win_label(&webview, &state)?;
    let maybe_sync = state
        .with_session_mut(&win_label, |s| {
            if s.root_variables.is_empty() {
                Some(apply_head_update_to_session(s, |head| {
                    StyleBlockManager::append_style_block(head, BASE_THEME_CSS, Some("theme-vars"))
                }))
            } else {
                None
            }
        })
        .ok_or_else(|| format!("Document session '{win_label}' not found"))?;

    if let Some(sync) = maybe_sync {
        sync_head_update_to_windows(&app, &win_label, &state, sync).await?;
    }
    Ok(())
}

// ============================================================================
// Version History & Diff Commands
// ============================================================================

#[tauri::command]
pub fn list_version_snapshots(
    webview: Webview,
    state: State<'_, SessionRegistry>,
) -> Result<Vec<VersionSnapshot>, String> {
    let win_label = resolve_ui_win_label(&webview, &state)?;
    let file_path = state
        .with_session(&win_label, |s| s.file_path.clone())
        .ok_or_else(|| format!("Document session '{win_label}' not found"))?;
    let Some(path) = file_path else {
        return Ok(Vec::new());
    };
    Ok(state.stores().snapshots.list_snapshots(&path))
}

#[tauri::command]
pub fn load_version_snapshot(
    webview: Webview,
    state: State<'_, SessionRegistry>,
    id: String,
) -> Result<Option<String>, String> {
    let win_label = resolve_ui_win_label(&webview, &state)?;
    let file_path = state
        .with_session(&win_label, |s| s.file_path.clone())
        .ok_or_else(|| format!("Document session '{win_label}' not found"))?;
    let Some(path) = file_path else {
        return Ok(None);
    };
    Ok(state.stores().snapshots.load_snapshot_content(&id, &path))
}

#[tauri::command]
pub async fn create_version_snapshot(
    app: AppHandle,
    webview: Webview,
    state: State<'_, SessionRegistry>,
    label: Option<String>,
) -> Result<Option<VersionSnapshotSaveOutcome>, String> {
    let win_label = resolve_ui_win_label(&webview, &state)?;
    menu::create_quick_snapshot_for_win(&app, &win_label, label).await
}

#[tauri::command]
pub fn delete_version_snapshot(
    webview: Webview,
    state: State<'_, SessionRegistry>,
    id: String,
) -> Result<(), String> {
    let win_label = resolve_ui_win_label(&webview, &state)?;
    let file_path = state
        .with_session(&win_label, |s| s.file_path.clone())
        .ok_or_else(|| format!("Document session '{win_label}' not found"))?;
    if let Some(path) = file_path {
        state.stores().snapshots.delete_snapshot(&id, &path);
    }
    Ok(())
}

#[tauri::command]
pub async fn restore_version_snapshot(
    app: AppHandle,
    webview: Webview,
    state: State<'_, SessionRegistry>,
    id: String,
) -> Result<bool, String> {
    let win_label = resolve_ui_win_label(&webview, &state)?;
    let file_path = state
        .with_session(&win_label, |s| s.file_path.clone())
        .ok_or_else(|| format!("Document session '{win_label}' not found"))?;
    let Some(path) = file_path else {
        return Ok(false);
    };
    let Some(snapshot_html) = state.stores().snapshots.load_snapshot_content(&id, &path) else {
        return Ok(false);
    };

    let current_captured_html = menu::capture_latest_full_html(&app, &win_label).await?;
    let source_sync = state
        .with_session_mut(&win_label, |s| {
            let outcome = restore_session_from_snapshot(
                s,
                snapshot_html,
                &current_captured_html,
                state.stores(),
            );
            if outcome.changed && s.layout_mode != WorkspaceLayoutMode::Read {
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
        .ok_or_else(|| format!("Document session '{win_label}' not found"))?;

    if let Some(payload) = source_sync {
        doc_webview::emit_to_ui(&app, &win_label, doc_webview::EVENT_SOURCE_SYNC, payload);
    }
    doc_webview::reload_doc_webview(&app, &win_label, None, None)?;
    menu::sync_window_title_and_emit(&app, &win_label);
    doc_webview::emit_to_ui(
        &app,
        &win_label,
        doc_webview::EVENT_TOAST,
        doc_webview::ToastPayload {
            level: "success".to_string(),
            message: FolioL10n::text(
                "已恢复到所选版本快照（已自动备份当前版本）",
                "Restored selected version snapshot (current version backed up)",
            ),
        },
    );
    Ok(true)
}

#[tauri::command]
pub fn compute_html_diff(
    webview: Webview,
    old_html: String,
    new_html: String,
    context_lines: Option<usize>,
) -> Result<HTMLDiffResult, String> {
    ensure_ui_webview(&webview)?;
    Ok(HTMLDiffEngine::diff(
        &old_html,
        &new_html,
        context_lines.unwrap_or(3),
    ))
}

// ============================================================================
// Security, Preferences, Quick Guide, Export & Explorer Commands
// ============================================================================

#[tauri::command]
pub async fn apply_security_policy(
    app: AppHandle,
    webview: Webview,
    state: State<'_, SessionRegistry>,
    policy: DocumentSecurityPolicy,
    remember_for_file: bool,
) -> Result<(), String> {
    let win_label = resolve_ui_win_label(&webview, &state)?;
    let (layout_mode, needs_reload) = state
        .with_session(&win_label, |s| (s.layout_mode, s.security_policy != policy))
        .ok_or_else(|| format!("Document session '{win_label}' not found"))?;

    let saved_scroll_y = if layout_mode != WorkspaceLayoutMode::Source && needs_reload {
        capture_doc_scroll_y(&app, &win_label, &state, layout_mode).await
    } else {
        None
    };

    let changed = state
        .with_session_mut(&win_label, |s| {
            s.apply_security_policy(policy, remember_for_file, state.stores())
        })
        .ok_or_else(|| format!("Document session '{win_label}' not found"))?;

    if changed {
        doc_webview::reload_doc_webview(&app, &win_label, saved_scroll_y, None)?;
    }
    doc_webview::emit_snapshot_to_ui(&app, &win_label);
    Ok(())
}

#[tauri::command]
pub fn clear_trusted_documents(
    webview: Webview,
    state: State<'_, SessionRegistry>,
) -> Result<usize, String> {
    ensure_ui_webview(&webview)?;
    state.stores().trust.clear_all();
    Ok(state.stores().trust.count())
}

#[tauri::command]
pub fn trusted_documents_count(
    webview: Webview,
    state: State<'_, SessionRegistry>,
) -> Result<usize, String> {
    ensure_ui_webview(&webview)?;
    Ok(state.stores().trust.count())
}

#[tauri::command]
pub fn get_preferences(
    webview: Webview,
    state: State<'_, SessionRegistry>,
) -> Result<AppPreferencesData, String> {
    ensure_ui_webview(&webview)?;
    Ok(state.stores().preferences.snapshot())
}

#[tauri::command]
pub fn update_preferences(
    app: AppHandle,
    webview: Webview,
    state: State<'_, SessionRegistry>,
    prefs: AppPreferencesData,
) -> Result<AppPreferencesData, String> {
    ensure_ui_webview(&webview)?;
    let (saved, syncs) = apply_preferences_to_registry(&state, prefs);
    for upd in syncs {
        let _ = doc_webview::eval_doc_js(&app, &upd.win_label, &bridge_assets::js_set_language(&upd.language));
        if upd.design_overlay_changed {
            let _ = doc_webview::eval_doc_js(
                &app,
                &upd.win_label,
                &bridge_assets::js_set_design_overlay(upd.design_overlay_active, upd.design_overlay_announce),
            );
        }
        doc_webview::emit_snapshot_to_ui(&app, &upd.win_label);
    }
    let _ = menu::rebuild_app_menu(&app);
    Ok(saved)
}

#[tauri::command]
pub fn get_quick_guide_info(app: AppHandle, webview: Webview) -> Result<QuickGuideDto, String> {
    ensure_ui_webview(&webview)?;
    let (title, body) = menu::quick_guide_text();
    let version = app.package_info().version.to_string();
    let app_name = app
        .config()
        .product_name
        .clone()
        .unwrap_or_else(|| app.package_info().name.clone());
    Ok(QuickGuideDto {
        title,
        body,
        version,
        app_name,
    })
}

#[tauri::command]
pub async fn bundle_single_file_html(
    app: AppHandle,
    webview: Webview,
    state: State<'_, SessionRegistry>,
) -> Result<(), String> {
    let win_label = resolve_ui_win_label(&webview, &state)?;
    menu::export_bundle_html_for_win(&app, &win_label).await
}

#[tauri::command]
pub async fn export_pdf(
    app: AppHandle,
    webview: Webview,
    state: State<'_, SessionRegistry>,
) -> Result<(), String> {
    let win_label = resolve_ui_win_label(&webview, &state)?;
    menu::export_pdf_for_win(&app, &win_label).await
}

#[tauri::command]
pub async fn export_full_page_png(
    app: AppHandle,
    webview: Webview,
    state: State<'_, SessionRegistry>,
) -> Result<(), String> {
    let win_label = resolve_ui_win_label(&webview, &state)?;
    menu::export_png_for_win(&app, &win_label).await
}

#[tauri::command]
pub fn print_document(
    app: AppHandle,
    webview: Webview,
    state: State<'_, SessionRegistry>,
) -> Result<(), String> {
    let win_label = resolve_ui_win_label(&webview, &state)?;
    menu::print_for_win(&app, &win_label)
}

#[tauri::command]
pub fn reveal_in_explorer(
    app: AppHandle,
    webview: Webview,
    path: String,
) -> Result<(), String> {
    ensure_ui_webview(&webview)?;
    let trimmed = path.trim();
    if trimmed.is_empty() {
        return Err("Path must not be empty".to_string());
    }
    let target = Path::new(trimmed);
    if !target.exists() {
        return Err(format!("Path does not exist: {}", target.display()));
    }
    app.opener()
        .reveal_item_in_dir(target)
        .map_err(|e| format!("Failed to reveal item in explorer: {e}"))
}

#[cfg(test)]
mod tests {
    use super::*;
    use folio_core::AppLanguage;
    use uuid::Uuid;

    static PREFS_L10N_TEST_LOCK: std::sync::Mutex<()> = std::sync::Mutex::new(());

    struct L10nResetGuard;

    impl Drop for L10nResetGuard {
        fn drop(&mut self) {
            FolioL10n::set_override_language(None);
            FolioL10n::set_default_language(AppLanguage::System);
        }
    }

    #[test]
    fn test_head_style_updates_and_diff_engine() {
        let prefs = AppPreferencesData::default();
        let initial_html = "<!DOCTYPE html>\n<html>\n<head>\n  <meta charset=\"utf-8\">\n  <style id=\"base\">\n    :root { --accent: #0071e3; }\n    body { color: var(--accent); }\n  </style>\n</head>\n<body>\n  <p>Hello Inspector</p>\n</body>\n</html>";
        let mut session = DocumentSession::new_from_template(1, initial_html, &prefs);
        session.layout_mode = WorkspaceLayoutMode::Split;
        assert_eq!(session.content_version, 0);
        assert_eq!(session.root_variables.len(), 1);
        assert_eq!(session.root_variables[0].value, "#0071e3");

        let before_var_html = session.current_full_html();
        let var_sync = apply_head_update_to_session(&mut session, |head| {
            StyleBlockManager::update_root_variable(head, "--accent", "#ff3b30")
        });
        assert!(var_sync.outcome.changed);
        assert!(var_sync.outcome.head_changed);
        assert!(!var_sync.outcome.needs_doc_reload);
        assert_eq!(var_sync.outcome.style_blocks_css.len(), 1);
        assert!(var_sync.outcome.style_blocks_css[0].contains("--accent: #ff3b30;"));
        assert_eq!(session.root_variables[0].value, "#ff3b30");
        assert_eq!(session.content_version, 1);
        assert_eq!(session.last_synced_source_version, 1);

        let append_sync = apply_head_update_to_session(&mut session, |head| {
            StyleBlockManager::append_style_block(
                head,
                ":root {\n  --bg: #ffffff;\n  --text: #1d1d1f;\n  --surface: #f5f5f7;\n}",
                Some("theme-vars"),
            )
        });
        assert!(append_sync.outcome.changed);
        assert!(append_sync.outcome.head_changed);
        assert!(append_sync.outcome.needs_doc_reload);
        assert_eq!(session.style_blocks.len(), 2);
        assert_eq!(session.style_blocks[1].id, "theme-vars");
        assert!(session.root_variables.iter().any(|v| v.name == "--bg"));
        assert!(session.root_variables.iter().any(|v| v.name == "--surface"));
        assert_eq!(session.content_version, 2);
        assert_eq!(session.last_synced_source_version, 2);

        let diff_res = HTMLDiffEngine::diff(&before_var_html, &append_sync.full_html, 2);
        assert!(!diff_res.stats.is_identical());
        assert!(diff_res.stats.added_lines >= 6);
        assert_eq!(diff_res.stats.removed_lines, 1);
        assert!(diff_res.stats.hunk_count >= 1);

        let undone_append = session.undo().expect("undo append theme-vars");
        assert!(undone_append.needs_doc_reload);
        assert_eq!(session.style_blocks.len(), 1);
        assert!(!session.root_variables.iter().any(|v| v.name == "--bg"));
        assert_eq!(session.root_variables[0].value, "#ff3b30");

        let undone_var = session.undo().expect("undo root variable update");
        assert!(!undone_var.needs_doc_reload);
        assert_eq!(session.root_variables[0].value, "#0071e3");
        assert_eq!(session.current_full_html(), before_var_html);
    }

    #[test]
    fn test_restore_snapshot_creates_pre_restore_and_preserves_file_path() {
        let _lock = PREFS_L10N_TEST_LOCK.lock().unwrap_or_else(|e| e.into_inner());
        let _reset = L10nResetGuard;
        let temp_dir = std::env::temp_dir().join(format!("folio_cmd_tools_{}", Uuid::new_v4()));
        std::fs::create_dir_all(&temp_dir).expect("create temp dir");

        let stores = AppStores::for_test(&temp_dir.join("stores"));
        let mut prefs = AppPreferencesData::default();
        prefs.app_language = AppLanguage::English;

        let doc_path = temp_dir.join("summary.html");
        let original_html = "<!DOCTYPE html>\n<html>\n<head><title>Summary</title></head>\n<body><p>V1 Original</p></body>\n</html>";
        std::fs::write(&doc_path, original_html).expect("write test html");

        let mut session = DocumentSession::open_file(1, &doc_path, &prefs, &stores)
            .expect("open_file should succeed");
        session.layout_mode = WorkspaceLayoutMode::Split;
        stores.snapshots.flush_pending_writes_for_testing();

        let saved_v1 = stores
            .snapshots
            .save_snapshot(original_html, &doc_path, VersionSnapshotKind::Manual, Some("v1"), None)
            .expect("save v1 snapshot");
        let v1_id = match saved_v1 {
            VersionSnapshotSaveOutcome::Created(s) | VersionSnapshotSaveOutcome::Deduplicated(s) => {
                s.id
            }
        };

        assert!(session.update_body_content(
            "<p>V2 Unsaved Draft</p>".to_string(),
            ContentUpdateOrigin::Visual,
            true
        ));
        let current_captured = session.current_full_html();
        assert!(current_captured.contains("V2 Unsaved Draft"));

        let snapshot_html = stores
            .snapshots
            .load_snapshot_content(&v1_id, &doc_path)
            .expect("load v1 snapshot html");
        let restore_outcome =
            restore_session_from_snapshot(&mut session, snapshot_html, &current_captured, &stores);

        assert!(restore_outcome.changed);
        assert_eq!(session.file_path.as_deref(), Some(doc_path.as_path()));
        assert!(session.current_full_html().contains("V1 Original"));
        assert!(!session.current_full_html().contains("V2 Unsaved Draft"));
        assert_eq!(session.last_synced_source_version, session.content_version);

        let all_snapshots = stores.snapshots.list_snapshots(&doc_path);
        let pre_restore = all_snapshots
            .iter()
            .find(|s| s.kind == VersionSnapshotKind::PreRestore)
            .expect("PreRestore snapshot must be created");
        let pre_restore_html = stores
            .snapshots
            .load_snapshot_content(&pre_restore.id, &doc_path)
            .expect("PreRestore snapshot content must exist");
        assert_eq!(pre_restore_html, current_captured);

        // Trust store count & clear behavior
        stores.trust.save(
            DocumentSecurityPolicy::Trusted,
            &doc_path,
            &session.content_sha256,
            None,
        );
        assert_eq!(stores.trust.count(), 1);
        stores.trust.clear_all();
        assert_eq!(stores.trust.count(), 0);

        // apply_preferences_to_registry syncs language and status_text across all registered sessions
        let reg = SessionRegistry::new(stores);
        let (id1, _, _, _) = reg.allocate_labels();
        let mut s1 = DocumentSession::new_blank(id1, &prefs);
        s1.layout_mode = WorkspaceLayoutMode::Read;
        s1.is_visual_editing = false;
        reg.insert(s1);

        let (id2, _, _, _) = reg.allocate_labels();
        let mut s2 = DocumentSession::new_blank(id2, &prefs);
        s2.layout_mode = WorkspaceLayoutMode::Split;
        s2.is_visual_editing = true;
        reg.insert(s2);

        let mut zh_prefs = AppPreferencesData::default();
        zh_prefs.app_language = AppLanguage::SimplifiedChinese;
        let (saved_prefs, updates) = apply_preferences_to_registry(&reg, zh_prefs);
        assert_eq!(saved_prefs.app_language, AppLanguage::SimplifiedChinese);
        assert_eq!(
            updates,
            vec![
                SessionPreferenceSync {
                    win_label: "win-1".to_string(),
                    language: "zh-Hans".to_string(),
                    design_overlay_changed: false,
                    design_overlay_active: false,
                    design_overlay_announce: false,
                },
                SessionPreferenceSync {
                    win_label: "win-2".to_string(),
                    language: "zh-Hans".to_string(),
                    design_overlay_changed: false,
                    design_overlay_active: false,
                    design_overlay_announce: false,
                },
            ]
        );

        let s1_state = reg
            .with_session("win-1", |s| (s.language.clone(), s.status_text.clone()))
            .expect("win-1 session");
        assert_eq!(s1_state, ("zh-Hans".to_string(), "阅读模式".to_string()));

        let s2_state = reg
            .with_session("win-2", |s| (s.language.clone(), s.status_text.clone()))
            .expect("win-2 session");
        assert_eq!(
            s2_state,
            ("zh-Hans".to_string(), "分屏 (可视化编辑)".to_string())
        );

        let _ = std::fs::remove_dir_all(&temp_dir);
    }

    #[test]
    fn test_apply_preferences_syncs_design_overlay_across_sessions() {
        let _lock = PREFS_L10N_TEST_LOCK.lock().unwrap_or_else(|e| e.into_inner());
        let _reset = L10nResetGuard;
        let temp_dir = std::env::temp_dir().join(format!(
            "folio_pref_sync_test_{}",
            uuid::Uuid::new_v4()
        ));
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

        reg.set_focused(Some("win-1".to_string()));

        // 1. Only change language -> design_overlay_changed = false
        let mut lang_prefs = reg.stores().preferences.snapshot();
        lang_prefs.app_language = AppLanguage::English;
        let (_, lang_updates) = apply_preferences_to_registry(&reg, lang_prefs);
        assert_eq!(lang_updates.len(), 2);
        for upd in lang_updates {
            assert!(!upd.design_overlay_changed);
            assert!(!upd.design_overlay_active);
            assert!(!upd.design_overlay_announce);
        }

        // 2. Toggle show_design_overlay: false -> true
        let mut overlay_on_prefs = reg.stores().preferences.snapshot();
        overlay_on_prefs.show_design_overlay = true;
        let (_, on_updates) = apply_preferences_to_registry(&reg, overlay_on_prefs);
        assert_eq!(on_updates.len(), 2);

        let u1 = on_updates.iter().find(|u| u.win_label == "win-1").unwrap();
        let u2 = on_updates.iter().find(|u| u.win_label == "win-2").unwrap();

        // win-1 is focused and non-Source: changed=true, active=true, announce=true
        assert!(u1.design_overlay_changed);
        assert!(u1.design_overlay_active);
        assert!(u1.design_overlay_announce);

        // win-2 is Source mode: changed=true, active=false, announce=false
        assert!(u2.design_overlay_changed);
        assert!(!u2.design_overlay_active);
        assert!(!u2.design_overlay_announce);

        // Both sessions have is_design_overlay_enabled == true
        assert!(reg.with_session("win-1", |s| s.is_design_overlay_enabled).unwrap());
        assert!(reg.with_session("win-2", |s| s.is_design_overlay_enabled).unwrap());

        // 3. Toggle show_design_overlay: true -> false with win-2 focused
        reg.set_focused(Some("win-2".to_string()));
        let mut overlay_off_prefs = reg.stores().preferences.snapshot();
        overlay_off_prefs.show_design_overlay = false;
        let (_, off_updates) = apply_preferences_to_registry(&reg, overlay_off_prefs);

        let off1 = off_updates.iter().find(|u| u.win_label == "win-1").unwrap();
        let off2 = off_updates.iter().find(|u| u.win_label == "win-2").unwrap();

        // win-1 is non-Source but not focused -> announce=false
        assert!(off1.design_overlay_changed);
        assert!(!off1.design_overlay_active);
        assert!(!off1.design_overlay_announce);

        // win-2 is focused but Source -> announce=false
        assert!(off2.design_overlay_changed);
        assert!(!off2.design_overlay_active);
        assert!(!off2.design_overlay_announce);

        assert!(!reg.with_session("win-1", |s| s.is_design_overlay_enabled).unwrap());
        assert!(!reg.with_session("win-2", |s| s.is_design_overlay_enabled).unwrap());

        let _ = std::fs::remove_dir_all(&temp_dir);
    }
}
