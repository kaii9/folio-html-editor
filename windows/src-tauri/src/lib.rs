pub mod bridge;
pub mod bridge_assets;
pub mod commands_editor;
pub mod commands_tools;
pub mod commands_workspace;
pub mod doc_webview;
pub mod document;
pub mod export;
pub mod menu;
pub mod scheme;

use crate::doc_webview::DocHostHooks;
use crate::document::{AppStores, DocumentSession, SessionRegistry};
use folio_core::CoreStatus;
use std::sync::Arc;
use tauri::Manager;

#[tauri::command]
fn get_core_status() -> CoreStatus {
    folio_core::core_status()
}

#[cfg_attr(mobile, tauri::mobile_entry_point)]
pub fn run() {
    let stores = AppStores::default_stores();
    stores.preferences.sync_language_to_l10n();
    let registry = SessionRegistry::new(stores);
    let hooks = DocHostHooks::new();

    let builder = tauri::Builder::default()
        .plugin(tauri_plugin_dialog::init())
        .plugin(tauri_plugin_opener::init())
        .manage(registry)
        .manage(hooks)
        .on_menu_event(|app, event| menu::handle_menu_event(app, event.id().as_ref()));

    let builder = doc_webview::register_folio_doc_protocol(builder);

    builder
        .setup(|app| {
            let app_handle = app.handle();

            if let Some(host_hooks) = app_handle.try_state::<DocHostHooks>() {
                host_hooks.register_shortcut_handler(Arc::new(|app_h, win_label, shortcut| {
                    menu::handle_shortcut(app_h, win_label, shortcut);
                }));
                host_hooks.register_open_paths_handler(Arc::new(|app_h, paths| {
                    let app_c = app_h.clone();
                    tauri::async_runtime::spawn(async move {
                        let _ = menu::open_paths_in_windows(&app_c, paths).await;
                    });
                }));
                host_hooks.register_close_request_handler(Arc::new(|app_h, win_label| {
                    let app_c = app_h.clone();
                    let wl = win_label.to_string();
                    tauri::async_runtime::spawn(async move {
                        let _ = menu::confirm_and_close_window(&app_c, &wl).await;
                    });
                }));
            }

            let reg = app_handle.state::<SessionRegistry>();
            let prefs = reg.stores().preferences.snapshot();
            let cli_paths = menu::filter_cli_html_paths(std::env::args().skip(1));
            let mut last_opened_win: Option<String> = None;

            for path in cli_paths {
                let (win_id, _, _, _) = reg.allocate_labels();
                if let Ok(session) = DocumentSession::open_file(win_id, &path, &prefs, reg.stores()) {
                    if let Ok(wl) = doc_webview::spawn_document_window(app_handle, session) {
                        last_opened_win = Some(wl);
                    }
                }
            }

            if last_opened_win.is_none() {
                let (win_id, _, _, _) = reg.allocate_labels();
                let blank_session = DocumentSession::new_blank(win_id, &prefs);
                let wl = doc_webview::spawn_document_window(app_handle, blank_session)
                    .map_err(std::io::Error::other)?;
                last_opened_win = Some(wl);
            }

            if let Some(ref target_wl) = last_opened_win {
                if let Some(win) = app_handle.get_window(target_wl) {
                    if win.is_minimized().unwrap_or(false) {
                        let _ = win.unminimize();
                    }
                    let _ = win.show();
                    let _ = win.set_focus();
                }
                reg.set_focused(Some(target_wl.clone()));
            }

            let _ = menu::rebuild_app_menu(app_handle);
            Ok(())
        })
        .invoke_handler(tauri::generate_handler![
            get_core_status,
            // commands_workspace (23)
            commands_workspace::get_workspace_snapshot,
            commands_workspace::get_full_source,
            commands_workspace::list_templates,
            commands_workspace::new_blank_window,
            commands_workspace::new_window_from_template,
            commands_workspace::open_file_dialog,
            commands_workspace::open_file_path,
            commands_workspace::open_folder_dialog,
            commands_workspace::load_folder,
            commands_workspace::get_recent_paths,
            commands_workspace::clear_recent_paths,
            commands_workspace::save_document,
            commands_workspace::save_document_as,
            commands_workspace::rename_document,
            commands_workspace::reload_external_document,
            commands_workspace::ignore_external_change,
            commands_workspace::close_window_confirm,
            commands_workspace::set_doc_bounds,
            commands_workspace::set_doc_visible,
            commands_workspace::focus_doc_webview,
            commands_workspace::focus_document_window,
            commands_workspace::cycle_document_window,
            commands_workspace::list_open_windows,
            // commands_editor (33)
            commands_editor::set_layout_mode,
            commands_editor::toggle_visual_editing,
            commands_editor::set_design_overlay,
            commands_editor::set_reading_appearance,
            commands_editor::set_sidebar_open,
            commands_editor::set_inspector_open,
            commands_editor::set_sidebar_tab,
            commands_editor::zoom_in,
            commands_editor::zoom_out,
            commands_editor::zoom_reset,
            commands_editor::undo_document,
            commands_editor::redo_document,
            commands_editor::capture_full_source,
            commands_editor::sync_source_edit,
            commands_editor::format_html_source,
            commands_editor::format_doc_command,
            commands_editor::open_doc_link_popover,
            commands_editor::insert_doc_block,
            commands_editor::insert_image_dialog,
            commands_editor::paste_plain_text_to_doc,
            commands_editor::scroll_to_heading,
            commands_editor::scroll_to_annotation,
            commands_editor::delete_annotation,
            commands_editor::locate_in_preview,
            commands_editor::select_breadcrumb_index,
            commands_editor::nav_doc_back,
            commands_editor::nav_doc_forward,
            commands_editor::find_in_doc,
            commands_editor::find_next_in_doc,
            commands_editor::find_prev_in_doc,
            commands_editor::replace_current_in_doc,
            commands_editor::replace_all_in_doc,
            commands_editor::clear_find_in_doc,
            // commands_tools (23)
            commands_tools::update_inspector_element,
            commands_tools::update_css_block,
            commands_tools::append_css_block,
            commands_tools::update_root_variable,
            commands_tools::upsert_class_rule,
            commands_tools::insert_base_theme,
            commands_tools::list_version_snapshots,
            commands_tools::load_version_snapshot,
            commands_tools::create_version_snapshot,
            commands_tools::delete_version_snapshot,
            commands_tools::restore_version_snapshot,
            commands_tools::compute_html_diff,
            commands_tools::apply_security_policy,
            commands_tools::clear_trusted_documents,
            commands_tools::trusted_documents_count,
            commands_tools::get_preferences,
            commands_tools::update_preferences,
            commands_tools::get_quick_guide_info,
            commands_tools::bundle_single_file_html,
            commands_tools::export_pdf,
            commands_tools::export_full_page_png,
            commands_tools::print_document,
            commands_tools::reveal_in_explorer,
        ])
        .run(tauri::generate_context!())
        .expect("error while running tauri application");
}

#[cfg(test)]
mod tests {
    use crate::menu::filter_cli_html_paths;
    use serde_json::Value;

    #[test]
    fn test_tauri_conf_bundle_and_file_associations() {
        let raw = include_str!("../tauri.conf.json");
        let conf: Value =
            serde_json::from_str(raw).expect("tauri.conf.json should be valid JSON");

        assert_eq!(conf["productName"].as_str(), Some("Folio"));
        assert_eq!(conf["version"].as_str(), Some("1.3.0"));
        assert_eq!(conf["version"].as_str(), Some(env!("CARGO_PKG_VERSION")));
        assert_eq!(conf["identifier"].as_str(), Some("com.folio.html-editor"));

        let bundle = &conf["bundle"];
        assert_eq!(bundle["active"].as_bool(), Some(true));

        let targets = bundle["targets"]
            .as_array()
            .expect("bundle.targets should be an array");
        assert!(targets.iter().any(|v| v.as_str() == Some("nsis")));
        assert!(targets.iter().any(|v| v.as_str() == Some("msi")));

        assert!(!bundle["publisher"]
            .as_str()
            .unwrap_or_default()
            .trim()
            .is_empty());
        assert!(!bundle["shortDescription"]
            .as_str()
            .unwrap_or_default()
            .trim()
            .is_empty());
        assert!(!bundle["longDescription"]
            .as_str()
            .unwrap_or_default()
            .trim()
            .is_empty());

        let associations = bundle["fileAssociations"]
            .as_array()
            .expect("bundle.fileAssociations should be an array");
        assert!(!associations.is_empty());

        let first = &associations[0];
        let exts = first["ext"]
            .as_array()
            .expect("fileAssociations[0].ext should be an array");
        assert!(exts.iter().any(|v| v.as_str() == Some("html")));
        assert!(exts.iter().any(|v| v.as_str() == Some("htm")));
        assert_eq!(first["mimeType"].as_str(), Some("text/html"));
        assert_eq!(first["role"].as_str(), Some("Editor"));
        assert!(!first["description"]
            .as_str()
            .unwrap_or_default()
            .trim()
            .is_empty());

        let windows = &bundle["windows"];
        assert_eq!(
            windows["webviewInstallMode"]["type"].as_str(),
            Some("downloadBootstrapper")
        );
        assert_eq!(windows["webviewInstallMode"]["silent"].as_bool(), Some(true));
        assert_eq!(
            windows["nsis"]["installMode"].as_str(),
            Some("currentUser")
        );

        let nsis_langs = windows["nsis"]["languages"]
            .as_array()
            .expect("bundle.windows.nsis.languages should be an array");
        assert!(nsis_langs.iter().any(|v| v.as_str() == Some("SimpChinese")));
        assert!(nsis_langs.iter().any(|v| v.as_str() == Some("English")));
        assert_eq!(windows["wix"]["language"].as_str(), Some("en-US"));

        let temp_dir = std::env::temp_dir().join(format!(
            "folio_tauri_assoc_test_{}",
            uuid::Uuid::new_v4()
        ));
        std::fs::create_dir_all(&temp_dir).expect("create temp test dir");

        let html_file = temp_dir.join("summary.html");
        let htm_file = temp_dir.join("legacy.htm");
        let txt_file = temp_dir.join("notes.txt");
        std::fs::write(&html_file, "<html><body>html</body></html>").expect("write html file");
        std::fs::write(&htm_file, "<html><body>htm</body></html>").expect("write htm file");
        std::fs::write(&txt_file, "plain text").expect("write txt file");

        let filtered = filter_cli_html_paths([
            "--minimized",
            html_file.to_str().unwrap(),
            htm_file.to_str().unwrap(),
            txt_file.to_str().unwrap(),
        ]);

        let _ = std::fs::remove_dir_all(&temp_dir);

        assert_eq!(filtered.len(), 2);
        assert_eq!(filtered[0], html_file);
        assert_eq!(filtered[1], htm_file);
    }
}
