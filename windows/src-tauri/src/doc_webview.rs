use crate::bridge::{BridgeMessage, InspectorElementDto, SourceSyncPayload};
use crate::bridge_assets;
use crate::document::{ContentUpdateOrigin, DocumentSession, SessionRegistry};
use crate::{export, scheme};
use base64::Engine as _;
use folio_core::{
    DroppedFileFilter, FolioL10n, HTMLHighlightPatcher, HtmlRoundTripper, ImageInsertMode,
    ImageLinkDetector, LinkResolver, MarkdownToHTMLConverter, OutlineItem, ResolvedLink,
    SourceLocator, SourceRange, StyleBlockManager, WebNavigationDecision, WebNavigationPolicy,
    WorkspaceLayoutMode, ZoomMath,
};
use serde::Serialize;
use std::collections::HashMap;
use std::path::{Path, PathBuf};
use std::process::Command;
use std::sync::{Arc, Mutex};
use std::time::{Duration, SystemTime, UNIX_EPOCH};
use tauri::{AppHandle, Emitter, Manager, Runtime};
use tauri_plugin_dialog::DialogExt;
use tauri_plugin_opener::OpenerExt;
use uuid::Uuid;

pub const EVENT_SNAPSHOT: &str = "workspace://snapshot";
pub const EVENT_SOURCE_SYNC: &str = "workspace://source-sync";
pub const EVENT_LOCATE_SOURCE: &str = "workspace://locate-source";
pub const EVENT_TOAST: &str = "workspace://toast";
pub const EVENT_HTML_DRAG_HOVER: &str = "workspace://html-drag-hover";
pub const EVENT_HOST_SHORTCUT: &str = "workspace://host-shortcut";
pub const EVENT_WINDOW_FOCUSED: &str = "workspace://focused";

#[derive(Debug, Clone, Default)]
pub struct PendingDocRestore {
    pub scroll_y: Option<f64>,
    pub toast_percent: Option<i32>,
    pub caret_point: Option<(f64, f64)>,
}

pub type ShortcutHandler = Arc<dyn Fn(&AppHandle, &str, &str) + Send + Sync>;
pub type OpenPathsHandler = Arc<dyn Fn(&AppHandle, Vec<PathBuf>) + Send + Sync>;
pub type CloseRequestHandler = Arc<dyn Fn(&AppHandle, &str) + Send + Sync>;

#[derive(Clone, Default)]
pub struct DocHostHooks {
    pub shortcut_handler: Arc<Mutex<Option<ShortcutHandler>>>,
    pub open_paths_handler: Arc<Mutex<Option<OpenPathsHandler>>>,
    pub close_request_handler: Arc<Mutex<Option<CloseRequestHandler>>>,
    pub pending_restores: Arc<Mutex<HashMap<String, PendingDocRestore>>>,
}

impl DocHostHooks {
    pub fn new() -> Self {
        Self::default()
    }

    pub fn register_shortcut_handler(&self, handler: ShortcutHandler) {
        let mut guard = self
            .shortcut_handler
            .lock()
            .unwrap_or_else(|e| e.into_inner());
        *guard = Some(handler);
    }

    pub fn register_open_paths_handler(&self, handler: OpenPathsHandler) {
        let mut guard = self
            .open_paths_handler
            .lock()
            .unwrap_or_else(|e| e.into_inner());
        *guard = Some(handler);
    }

    pub fn register_close_request_handler(&self, handler: CloseRequestHandler) {
        let mut guard = self
            .close_request_handler
            .lock()
            .unwrap_or_else(|e| e.into_inner());
        *guard = Some(handler);
    }

    pub fn set_pending_restore(
        &self,
        win_label: &str,
        scroll_y: Option<f64>,
        toast_percent: Option<i32>,
        caret_point: Option<(f64, f64)>,
    ) {
        let mut guard = self
            .pending_restores
            .lock()
            .unwrap_or_else(|e| e.into_inner());
        guard.insert(
            win_label.to_string(),
            PendingDocRestore {
                scroll_y,
                toast_percent,
                caret_point,
            },
        );
    }

    pub fn take_pending_restore(&self, win_label: &str) -> Option<PendingDocRestore> {
        let mut guard = self
            .pending_restores
            .lock()
            .unwrap_or_else(|e| e.into_inner());
        guard.remove(win_label)
    }

    pub fn clear_pending_restore(&self, win_label: &str) {
        let mut guard = self
            .pending_restores
            .lock()
            .unwrap_or_else(|e| e.into_inner());
        guard.remove(win_label);
    }
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ToastPayload {
    pub level: String,
    pub message: String,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct LocateSourcePayload {
    pub win_label: String,
    pub range: SourceRange,
    pub select_range: bool,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct HostShortcutPayload {
    pub win_label: String,
    pub shortcut: String,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct WindowFocusedPayload {
    pub win_label: String,
    pub focused: bool,
}

#[derive(Debug, Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct HtmlDragHoverPayload {
    pub win_label: String,
    pub hovering: bool,
}

pub fn emit_to_ui<T: Serialize + Clone>(
    app: &AppHandle,
    win_label: &str,
    event: &str,
    payload: T,
) {
    let ui_label = app
        .try_state::<SessionRegistry>()
        .and_then(|reg| reg.with_session(win_label, |s| s.ui_label.clone()));
    if let Some(target_ui) = ui_label {
        let _ = app.emit_to(tauri::EventTarget::webview(target_ui), event, payload);
    }
}

pub fn emit_snapshot_to_ui(app: &AppHandle, win_label: &str) {
    let snapshot_and_ui = app
        .try_state::<SessionRegistry>()
        .and_then(|reg| reg.with_session(win_label, |s| (s.ui_label.clone(), s.to_snapshot_dto())));
    if let Some((target_ui, dto)) = snapshot_and_ui {
        let _ = app.emit_to(
            tauri::EventTarget::webview(target_ui),
            EVENT_SNAPSHOT,
            dto,
        );
    }
}

fn emit_toast(app: &AppHandle, win_label: &str, level: &str, message: &str) {
    emit_to_ui(
        app,
        win_label,
        EVENT_TOAST,
        ToastPayload {
            level: level.to_string(),
            message: message.to_string(),
        },
    );
}

pub fn register_folio_doc_protocol<R: Runtime>(builder: tauri::Builder<R>) -> tauri::Builder<R> {
    builder.register_uri_scheme_protocol("folio-doc", |ctx, request| {
        let label = ctx.webview_label();
        if !label.starts_with("doc-") {
            return http::Response::builder()
                .status(http::StatusCode::FORBIDDEN)
                .header("Content-Type", "text/plain; charset=utf-8")
                .header("X-Content-Type-Options", "nosniff")
                .body(b"Forbidden".to_vec())
                .expect("valid 403 response");
        }

        let snapshot = ctx
            .app_handle()
            .try_state::<SessionRegistry>()
            .and_then(|reg| reg.scheme_snapshot_for_webview(label));

        scheme::build_folio_doc_response(request.uri().path(), snapshot.as_ref())
    })
}

pub fn is_allowed_ui_navigation(url: &url::Url) -> bool {
    let scheme = url.scheme().to_ascii_lowercase();
    let host = url.host_str().map(|h| h.to_ascii_lowercase());
    match scheme.as_str() {
        "tauri" => matches!(host.as_deref(), Some("localhost")),
        "http" => match host.as_deref() {
            Some("tauri.localhost") => true,
            Some("localhost") | Some("127.0.0.1") => url.port() == Some(1420),
            _ => false,
        },
        "https" => matches!(host.as_deref(), Some("tauri.localhost")),
        _ => false,
    }
}

pub fn is_allowed_doc_navigation(url: &url::Url) -> bool {
    if scheme::is_doc_webview_origin(url.as_str()) {
        return true;
    }
    if url.as_str().eq_ignore_ascii_case("about:blank") {
        return true;
    }
    matches!(url.scheme().to_ascii_lowercase().as_str(), "data" | "blob")
}

pub fn map_accelerator_to_shortcut(
    vk: u32,
    ctrl: bool,
    shift: bool,
    alt: bool,
) -> Option<&'static str> {
    match vk {
        // Ctrl+Z / Ctrl+Shift+Z / Ctrl+Y are intentionally left to the DOM-aware keydown listener
        0x5A | 0x59 => None,
        // 'S'
        0x53 if ctrl && !shift && alt => Some("create_snapshot"),
        0x53 if ctrl && !shift && !alt => Some("save"),
        0x53 if ctrl && shift && !alt => Some("save_as"),
        // 'N'
        0x4E if ctrl && !shift && !alt => Some("new_window"),
        0x4E if ctrl && shift && !alt => Some("new_from_template"),
        // 'O'
        0x4F if ctrl && !shift && !alt => Some("open_file"),
        0x4F if ctrl && shift && !alt => Some("open_folder"),
        // 'W'
        0x57 if ctrl && !shift && !alt => Some("close_window"),
        // 'P'
        0x50 if ctrl && !shift && !alt => Some("print"),
        // '1', '2', '3' (1=Source, 2=Split, 3=Read — matching menu bar and macOS Cmd+1/2/3)
        0x31 if ctrl && !shift && !alt => Some("mode_source"),
        0x32 if ctrl && !shift && !alt => Some("mode_split"),
        0x33 if ctrl && !shift && !alt => Some("mode_read"),
        // 'E'
        0x45 if ctrl && !shift && !alt => Some("toggle_edit"),
        // 'F'
        0x46 if ctrl && !shift && !alt => Some("find"),
        // 'G'
        0x47 if ctrl && !shift && !alt => Some("find_next"),
        0x47 if ctrl && shift && !alt => Some("find_prev"),
        // 'H'
        0x48 if ctrl && !shift && alt => Some("version_history"),
        0x48 if ctrl && !alt => Some("find_replace"),
        // 'I'
        0x49 if ctrl && shift && !alt => Some("toggle_inspector"),
        // 'B'
        0x42 if ctrl && !shift && alt => Some("toggle_design_overlay"),
        0x42 if ctrl && shift && !alt => Some("toggle_sidebar"),
        // 'Q'
        0x51 if ctrl && !shift && !alt => Some("quit"),
        // ',' (VK_OEM_COMMA)
        0xBC if ctrl && !shift && !alt => Some("open_settings"),
        // F1
        0x70 if !ctrl && !shift && !alt => Some("quick_guide"),
        // '+' / '=' / Numpad +
        0xBB | 0x6B if ctrl && !alt => Some("zoom_in"),
        // '-' / Numpad -
        0xBD | 0x6D if ctrl && !alt => Some("zoom_out"),
        // '0' / Numpad 0
        0x30 | 0x60 if ctrl && !shift && !alt => Some("zoom_reset"),
        // Tab / VK_OEM_3 (`/~)
        0x09 | 0xC0 if ctrl && !shift && !alt => Some("next_window"),
        0x09 | 0xC0 if ctrl && shift && !alt => Some("prev_window"),
        // Alt+[ / Alt+]
        0xDB if !ctrl && !shift && alt => Some("nav_back"),
        0xDD if !ctrl && !shift && alt => Some("nav_forward"),
        _ => None,
    }
}

fn dispatch_host_shortcut(app: &AppHandle, win_label: &str, shortcut: &str) {
    let custom = app
        .try_state::<DocHostHooks>()
        .and_then(|hooks| hooks.shortcut_handler.lock().ok().and_then(|g| g.clone()));
    if let Some(handler) = custom {
        handler(app, win_label, shortcut);
    } else {
        emit_to_ui(
            app,
            win_label,
            EVENT_HOST_SHORTCUT,
            HostShortcutPayload {
                win_label: win_label.to_string(),
                shortcut: shortcut.to_string(),
            },
        );
    }
}

fn apply_pending_restore_for_win(app: &AppHandle, win_label: &str) {
    let Some(hooks) = app.try_state::<DocHostHooks>() else {
        return;
    };
    let Some(restore) = hooks.take_pending_restore(win_label) else {
        return;
    };

    if let Some(scroll_y) = restore.scroll_y {
        let js = bridge_assets::js_restore_scroll_y(scroll_y, restore.toast_percent);
        let _ = eval_doc_js(app, win_label, &js);
    }

    if let Some((cx, cy)) = restore.caret_point {
        let app_c = app.clone();
        let win_c = win_label.to_string();
        tauri::async_runtime::spawn(async move {
            let (tx, mut rx) = tauri::async_runtime::channel::<()>(1);
            tauri::async_runtime::spawn_blocking(move || {
                std::thread::sleep(Duration::from_millis(80));
                let _ = tx.blocking_send(());
            });
            let _ = rx.recv().await;
            let js = bridge_assets::js_place_caret_at_point(cx, cy);
            let _ = eval_doc_js(&app_c, &win_c, &js);
        });
    }
}

pub fn spawn_document_window(
    app: &AppHandle,
    mut session: DocumentSession,
) -> Result<String, String> {
    let registry = app
        .try_state::<SessionRegistry>()
        .ok_or_else(|| "SessionRegistry state is not managed".to_string())?;

    let win_label = session.win_label.clone();
    let ui_label = session.ui_label.clone();
    let doc_label = session.doc_label.clone();
    let title = session.title.clone();
    let layout_mode = session.layout_mode;
    let zoom_level = session.zoom_level;
    let language = session.language.clone();
    let reading_appearance = session.reading_appearance;
    let reload_seq = session.reload_seq;

    let app_for_watcher = app.clone();
    session.set_external_change_callback(Some(Arc::new(move |changed_win_label| {
        if let Some(reg) = app_for_watcher.try_state::<SessionRegistry>() {
            reg.with_session_mut(changed_win_label, |s| {
                s.external_change_pending = true;
            });
        }
        emit_snapshot_to_ui(&app_for_watcher, changed_win_label);
    })));

    if let Some(ref path) = session.file_path {
        if let Some(entry) = registry.stores().progress.load(&path.to_string_lossy()) {
            if entry.scroll_y > 40.0 {
                let toast_pct = (entry.progress * 100.0).round() as i32;
                if let Some(hooks) = app.try_state::<DocHostHooks>() {
                    hooks.set_pending_restore(
                        &win_label,
                        Some(entry.scroll_y),
                        Some(toast_pct),
                        None,
                    );
                }
            }
        }
    }

    let doc_url_str = scheme::doc_entry_url(reload_seq);
    let doc_url = url::Url::parse(&doc_url_str)
        .map_err(|e| format!("Invalid doc entry URL '{doc_url_str}': {e}"))?;
    let init_script =
        bridge_assets::build_doc_init_script("light", &language, reading_appearance);

    registry.insert(session);

    let window = match tauri::window::WindowBuilder::new(app, &win_label)
        .title(&title)
        .inner_size(1280.0, 820.0)
        .min_inner_size(760.0, 520.0)
        .build()
    {
        Ok(w) => w,
        Err(err) => {
            registry.remove(&win_label);
            if let Some(hooks) = app.try_state::<DocHostHooks>() {
                hooks.clear_pending_restore(&win_label);
            }
            return Err(format!("Failed to create window '{win_label}': {err}"));
        }
    };

    let initial_size = window
        .inner_size()
        .unwrap_or_else(|_| tauri::PhysicalSize::new(1280, 820));

    let ui_builder = tauri::webview::WebviewBuilder::new(
        &ui_label,
        tauri::WebviewUrl::App("index.html".into()),
    )
    .auto_resize()
    .on_navigation(|url| is_allowed_ui_navigation(url));

    let ui_webview = match window.add_child(
        ui_builder,
        tauri::LogicalPosition::new(0.0, 0.0),
        initial_size,
    ) {
        Ok(wv) => wv,
        Err(err) => {
            let _ = window.close();
            registry.remove(&win_label);
            if let Some(hooks) = app.try_state::<DocHostHooks>() {
                hooks.clear_pending_restore(&win_label);
            }
            return Err(format!("Failed to add UI webview '{ui_label}': {err}"));
        }
    };

    let app_for_drop = app.clone();
    let win_for_drop = win_label.clone();
    ui_webview.on_webview_event(move |event| {
        if let tauri::WebviewEvent::DragDrop(drop_event) = event {
            match drop_event {
                tauri::DragDropEvent::Enter { paths, .. } => {
                    let strs: Vec<String> = paths
                        .iter()
                        .map(|p| p.to_string_lossy().into_owned())
                        .collect();
                    let hovering = DroppedFileFilter::contains_html_file(&strs);
                    emit_to_ui(
                        &app_for_drop,
                        &win_for_drop,
                        EVENT_HTML_DRAG_HOVER,
                        HtmlDragHoverPayload {
                            win_label: win_for_drop.clone(),
                            hovering,
                        },
                    );
                }
                tauri::DragDropEvent::Leave => {
                    emit_to_ui(
                        &app_for_drop,
                        &win_for_drop,
                        EVENT_HTML_DRAG_HOVER,
                        HtmlDragHoverPayload {
                            win_label: win_for_drop.clone(),
                            hovering: false,
                        },
                    );
                }
                tauri::DragDropEvent::Drop { paths, .. } => {
                    emit_to_ui(
                        &app_for_drop,
                        &win_for_drop,
                        EVENT_HTML_DRAG_HOVER,
                        HtmlDragHoverPayload {
                            win_label: win_for_drop.clone(),
                            hovering: false,
                        },
                    );
                    let strs: Vec<String> = paths
                        .iter()
                        .map(|p| p.to_string_lossy().into_owned())
                        .collect();
                    let html_paths = DroppedFileFilter::extract_html_file_paths(&strs);
                    if !html_paths.is_empty() {
                        let handler = app_for_drop.try_state::<DocHostHooks>().and_then(|hooks| {
                            hooks
                                .open_paths_handler
                                .lock()
                                .ok()
                                .and_then(|g| g.clone())
                        });
                        if let Some(cb) = handler {
                            cb(&app_for_drop, html_paths);
                        }
                    }
                }
                _ => {}
            }
        }
    });

    let app_for_new_win = app.clone();
    let win_for_new_win = win_label.clone();
    let app_for_page_load = app.clone();
    let win_for_page_load = win_label.clone();

    let doc_builder = tauri::webview::WebviewBuilder::new(
        &doc_label,
        tauri::WebviewUrl::External(doc_url),
    )
    .initialization_script(&init_script)
    .disable_drag_drop_handler()
    .browser_accelerator_keys(false)
    .zoom_hotkeys_enabled(false)
    .on_navigation(|url| is_allowed_doc_navigation(url))
    .on_new_window(move |url, _features| {
        if WebNavigationPolicy::decide(Some(url.as_str()), None, true)
            == WebNavigationDecision::OpenExternally
        {
            resolve_and_open_link(&app_for_new_win, &win_for_new_win, url.as_str());
        }
        tauri::webview::NewWindowResponse::Deny
    })
    .on_page_load(move |_wv, payload| {
        if payload.event() == tauri::webview::PageLoadEvent::Finished {
            apply_pending_restore_for_win(&app_for_page_load, &win_for_page_load);
        }
    });

    let doc_webview = match window.add_child(
        doc_builder,
        tauri::LogicalPosition::new(0.0, 38.0),
        tauri::LogicalSize::new(800.0, 600.0),
    ) {
        Ok(wv) => wv,
        Err(err) => {
            let _ = window.close();
            registry.remove(&win_label);
            if let Some(hooks) = app.try_state::<DocHostHooks>() {
                hooks.clear_pending_restore(&win_label);
            }
            return Err(format!("Failed to add doc webview '{doc_label}': {err}"));
        }
    };

    if layout_mode == WorkspaceLayoutMode::Source {
        let _ = doc_webview.hide();
    }
    if (zoom_level - 1.0).abs() > f64::EPSILON {
        let _ = doc_webview.set_zoom(zoom_level);
    }

    #[cfg(windows)]
    {
        use webview2_com::Microsoft::Web::WebView2::Win32::{
            COREWEBVIEW2_KEY_EVENT_KIND, COREWEBVIEW2_KEY_EVENT_KIND_KEY_DOWN,
            COREWEBVIEW2_KEY_EVENT_KIND_SYSTEM_KEY_DOWN,
        };
        use webview2_com::{AcceleratorKeyPressedEventHandler, WebMessageReceivedEventHandler};
        use windows::Win32::UI::Input::KeyboardAndMouse::{
            GetKeyState, VK_CONTROL, VK_MENU, VK_SHIFT,
        };
        use windows::core::PWSTR;

        let app_for_msg = app.clone();
        let win_for_msg = win_label.clone();
        let app_for_accel = app.clone();
        let win_for_accel = win_label.clone();

        let _ = doc_webview.with_webview(move |platform_webview| unsafe {
            if let Ok(core) = platform_webview.controller().CoreWebView2() {
                let mut token_msg = 0i64;
                let msg_handler = WebMessageReceivedEventHandler::create(Box::new(
                    move |_, args| {
                        let Some(args) = args else {
                            return Ok(());
                        };
                        let mut src_pwstr = PWSTR::null();
                        if args.Source(&mut src_pwstr).is_err() {
                            return Ok(());
                        }
                        let src = webview2_com::take_pwstr(src_pwstr);
                        if !scheme::is_doc_webview_origin(&src) {
                            return Ok(());
                        }
                        let mut json_pwstr = PWSTR::null();
                        if args.WebMessageAsJson(&mut json_pwstr).is_err() {
                            return Ok(());
                        }
                        let raw_json = webview2_com::take_pwstr(json_pwstr);
                        let app_c = app_for_msg.clone();
                        let win_c = win_for_msg.clone();
                        tauri::async_runtime::spawn(async move {
                            handle_doc_bridge_message(&app_c, &win_c, &raw_json);
                        });
                        Ok(())
                    },
                ));
                let _ = core.add_WebMessageReceived(&msg_handler, &mut token_msg);
            }

            let mut token_accel = 0i64;
            let accel_handler = AcceleratorKeyPressedEventHandler::create(Box::new(
                move |_, args| {
                    let Some(args) = args else {
                        return Ok(());
                    };
                    let mut kind = COREWEBVIEW2_KEY_EVENT_KIND::default();
                    if args.KeyEventKind(&mut kind).is_err() {
                        return Ok(());
                    }
                    if kind != COREWEBVIEW2_KEY_EVENT_KIND_KEY_DOWN
                        && kind != COREWEBVIEW2_KEY_EVENT_KIND_SYSTEM_KEY_DOWN
                    {
                        return Ok(());
                    }
                    let mut vk = 0u32;
                    if args.VirtualKey(&mut vk).is_err() {
                        return Ok(());
                    }
                    let ctrl = GetKeyState(i32::from(VK_CONTROL.0)) < 0;
                    let shift = GetKeyState(i32::from(VK_SHIFT.0)) < 0;
                    let alt = GetKeyState(i32::from(VK_MENU.0)) < 0;
                    if let Some(shortcut) = map_accelerator_to_shortcut(vk, ctrl, shift, alt) {
                        let _ = args.SetHandled(true);
                        dispatch_host_shortcut(&app_for_accel, &win_for_accel, shortcut);
                    }
                    Ok(())
                },
            ));
            let _ = platform_webview
                .controller()
                .add_AcceleratorKeyPressed(&accel_handler, &mut token_accel);
        });
    }

    let app_for_win = app.clone();
    let win_for_events = win_label.clone();
    window.on_window_event(move |event| match event {
        tauri::WindowEvent::Focused(true) => {
            if let Some(reg) = app_for_win.try_state::<SessionRegistry>() {
                reg.set_focused(Some(win_for_events.clone()));
            }
            emit_to_ui(
                &app_for_win,
                &win_for_events,
                EVENT_WINDOW_FOCUSED,
                WindowFocusedPayload {
                    win_label: win_for_events.clone(),
                    focused: true,
                },
            );
        }
        tauri::WindowEvent::CloseRequested { api, .. } => {
            let is_dirty = app_for_win
                .try_state::<SessionRegistry>()
                .and_then(|reg| reg.with_session(&win_for_events, |s| s.dirty))
                .unwrap_or(false);
            if is_dirty {
                let handler = app_for_win.try_state::<DocHostHooks>().and_then(|hooks| {
                    hooks
                        .close_request_handler
                        .lock()
                        .ok()
                        .and_then(|g| g.clone())
                });
                if let Some(cb) = handler {
                    api.prevent_close();
                    cb(&app_for_win, &win_for_events);
                    return;
                }
            }
            if let Some(reg) = app_for_win.try_state::<SessionRegistry>() {
                reg.remove(&win_for_events);
            }
            if let Some(hooks) = app_for_win.try_state::<DocHostHooks>() {
                hooks.clear_pending_restore(&win_for_events);
            }
        }
        tauri::WindowEvent::Destroyed => {
            if let Some(reg) = app_for_win.try_state::<SessionRegistry>() {
                reg.remove(&win_for_events);
            }
            if let Some(hooks) = app_for_win.try_state::<DocHostHooks>() {
                hooks.clear_pending_restore(&win_for_events);
            }
        }
        _ => {}
    });

    Ok(win_label)
}

fn get_doc_webview(app: &AppHandle, win_label: &str) -> Result<tauri::Webview, String> {
    let doc_label = app
        .try_state::<SessionRegistry>()
        .and_then(|reg| reg.with_session(win_label, |s| s.doc_label.clone()))
        .ok_or_else(|| format!("Document session '{win_label}' not found"))?;
    app.get_webview(&doc_label)
        .ok_or_else(|| format!("Document webview '{doc_label}' not found"))
}

pub fn update_doc_bounds(
    app: &AppHandle,
    win_label: &str,
    x: f64,
    y: f64,
    width: f64,
    height: f64,
) -> Result<(), String> {
    let webview = get_doc_webview(app, win_label)?;
    let safe_x = if x.is_finite() { x } else { 0.0 };
    let safe_y = if y.is_finite() { y } else { 0.0 };
    let safe_w = if width.is_finite() { width.max(0.0) } else { 0.0 };
    let safe_h = if height.is_finite() { height.max(0.0) } else { 0.0 };

    webview
        .set_bounds(tauri::Rect {
            position: tauri::LogicalPosition::new(safe_x, safe_y).into(),
            size: tauri::LogicalSize::new(safe_w, safe_h).into(),
        })
        .map_err(|e| format!("Failed to update doc bounds for '{win_label}': {e}"))
}

pub fn set_doc_visible(app: &AppHandle, win_label: &str, visible: bool) -> Result<(), String> {
    let webview = get_doc_webview(app, win_label)?;
    if visible {
        webview
            .show()
            .map_err(|e| format!("Failed to show doc webview for '{win_label}': {e}"))
    } else {
        webview
            .hide()
            .map_err(|e| format!("Failed to hide doc webview for '{win_label}': {e}"))
    }
}

pub fn focus_doc(app: &AppHandle, win_label: &str) -> Result<(), String> {
    let webview = get_doc_webview(app, win_label)?;
    webview
        .set_focus()
        .map_err(|e| format!("Failed to focus doc webview for '{win_label}': {e}"))
}

pub fn set_doc_zoom(app: &AppHandle, win_label: &str, zoom: f64) -> Result<(), String> {
    let clamped = if zoom.is_finite() {
        zoom.clamp(ZoomMath::MIN_ZOOM, ZoomMath::MAX_ZOOM)
    } else {
        ZoomMath::DEFAULT_ZOOM
    };
    let webview = get_doc_webview(app, win_label)?;
    webview
        .set_zoom(clamped)
        .map_err(|e| format!("Failed to set zoom for '{win_label}': {e}"))?;

    if let Some(reg) = app.try_state::<SessionRegistry>() {
        reg.with_session_mut(win_label, |s| {
            s.zoom_level = clamped;
        });
    }
    emit_snapshot_to_ui(app, win_label);
    Ok(())
}

pub fn reload_doc_webview(
    app: &AppHandle,
    win_label: &str,
    restore_scroll_y: Option<f64>,
    caret_point: Option<(f64, f64)>,
) -> Result<(), String> {
    if restore_scroll_y.is_some() || caret_point.is_some() {
        if let Some(hooks) = app.try_state::<DocHostHooks>() {
            hooks.set_pending_restore(win_label, restore_scroll_y, None, caret_point);
        }
    }

    let (doc_label, reload_seq) = app
        .try_state::<SessionRegistry>()
        .and_then(|reg| {
            reg.with_session_mut(win_label, |s| {
                s.reload_seq = s.reload_seq.wrapping_add(1);
                (s.doc_label.clone(), s.reload_seq)
            })
        })
        .ok_or_else(|| format!("Document session '{win_label}' not found"))?;

    let webview = app
        .get_webview(&doc_label)
        .ok_or_else(|| format!("Document webview '{doc_label}' not found"))?;
    let next_url_str = scheme::doc_entry_url(reload_seq);
    let next_url = url::Url::parse(&next_url_str)
        .map_err(|e| format!("Invalid doc entry URL '{next_url_str}': {e}"))?;
    webview
        .navigate(next_url)
        .map_err(|e| format!("Failed to navigate doc webview '{doc_label}': {e}"))?;

    emit_snapshot_to_ui(app, win_label);
    Ok(())
}

pub fn eval_doc_js(app: &AppHandle, win_label: &str, script: &str) -> Result<(), String> {
    let webview = get_doc_webview(app, win_label)?;
    webview
        .eval(script)
        .map_err(|e| format!("Failed to eval JS on doc webview '{win_label}': {e}"))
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

fn resolve_and_open_link(app: &AppHandle, win_label: &str, href: &str) {
    let doc_path = app
        .try_state::<SessionRegistry>()
        .and_then(|reg| reg.with_session(win_label, |s| s.file_path.clone()))
        .flatten();

    match LinkResolver::resolve(href, doc_path.as_deref()) {
        ResolvedLink::InPageAnchor(anchor_id) => {
            let js = bridge_assets::js_scroll_to_heading(&anchor_id);
            let _ = eval_doc_js(app, win_label, &js);
        }
        ResolvedLink::ExternalUrl(url_str) => {
            if let Err(err) = app.opener().open_url(&url_str, None::<&str>) {
                emit_toast(
                    app,
                    win_label,
                    "error",
                    &format!(
                        "{}: {err}",
                        FolioL10n::text("打开外部链接失败", "Failed to Open External Link")
                    ),
                );
            }
        }
        ResolvedLink::LocalFile(file_path) => {
            if file_path.exists() {
                if let Err(err) = app
                    .opener()
                    .open_path(file_path.to_string_lossy().into_owned(), None::<&str>)
                {
                    emit_toast(
                        app,
                        win_label,
                        "error",
                        &format!(
                            "{}: {err}",
                            FolioL10n::text("打开本地文件失败", "Failed to Open Local File")
                        ),
                    );
                }
            } else {
                let msg = FolioL10n::text(
                    &format!("未找到目标文件：{}", file_path.display()),
                    &format!("Target file not found: {}", file_path.display()),
                );
                emit_toast(app, win_label, "error", &msg);
            }
        }
        ResolvedLink::Invalid => {}
    }
}

fn safe_image_mime_and_ext(mime_hint: &str, name_or_path_hint: &str) -> (&'static str, &'static str) {
    let mime_lower = mime_hint.trim().to_ascii_lowercase();
    let from_mime = match mime_lower.as_str() {
        "image/png" => Some(("image/png", "png")),
        "image/jpeg" | "image/jpg" => Some(("image/jpeg", "jpg")),
        "image/gif" => Some(("image/gif", "gif")),
        "image/webp" => Some(("image/webp", "webp")),
        "image/svg+xml" => Some(("image/svg+xml", "svg")),
        "image/avif" => Some(("image/avif", "avif")),
        "image/bmp" | "image/x-ms-bmp" => Some(("image/bmp", "bmp")),
        _ => None,
    };
    if let Some(pair) = from_mime {
        return pair;
    }

    let ext_lower = Path::new(name_or_path_hint)
        .extension()
        .and_then(|e| e.to_str())
        .map(|s| s.to_ascii_lowercase())
        .unwrap_or_default();
    match ext_lower.as_str() {
        "jpg" | "jpeg" => ("image/jpeg", "jpg"),
        "gif" => ("image/gif", "gif"),
        "webp" => ("image/webp", "webp"),
        "svg" => ("image/svg+xml", "svg"),
        "avif" => ("image/avif", "avif"),
        "bmp" => ("image/bmp", "bmp"),
        _ => ("image/png", "png"),
    }
}

fn write_image_to_relative_assets(doc_path: &Path, bytes: &[u8], ext: &str) -> Result<String, String> {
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
    let mut file_name = format!("{millis}.{ext}");
    let mut target = assets_dir.join(&file_name);
    let mut counter = 1u32;
    while target.exists() {
        file_name = format!("{millis}-{counter}.{ext}");
        target = assets_dir.join(&file_name);
        counter = counter.saturating_add(1);
    }

    std::fs::write(&target, bytes)
        .map_err(|e| format!("Failed to write image asset {}: {e}", target.display()))?;
    Ok(format!("assets/{file_name}"))
}

fn build_image_src_for_doc(
    doc_path: Option<&Path>,
    insert_mode: ImageInsertMode,
    bytes: &[u8],
    mime: &str,
    ext: &str,
) -> Result<String, String> {
    if insert_mode == ImageInsertMode::RelativeAssets {
        if let Some(path) = doc_path {
            return write_image_to_relative_assets(path, bytes, ext);
        }
    }
    let encoded = base64::engine::general_purpose::STANDARD.encode(bytes);
    Ok(format!("data:{mime};base64,{encoded}"))
}

fn decode_base64_clean(raw: &str) -> Result<Vec<u8>, String> {
    let cleaned: String = raw.chars().filter(|c| !c.is_ascii_whitespace()).collect();
    base64::engine::general_purpose::STANDARD
        .decode(cleaned.as_bytes())
        .map_err(|e| format!("Invalid base64 image payload: {e}"))
}

fn unwrap_bridge_json_input(raw_json: &str) -> String {
    let trimmed = raw_json.trim();
    if trimmed.starts_with('"') {
        if let Ok(serde_json::Value::String(inner)) =
            serde_json::from_str::<serde_json::Value>(trimmed)
        {
            return inner;
        }
    }
    trimmed.to_string()
}

pub fn handle_doc_bridge_message(app: &AppHandle, win_label: &str, raw_json: &str) {
    let normalized_json = unwrap_bridge_json_input(raw_json);
    let Some(msg) = BridgeMessage::parse_json_str(&normalized_json) else {
        return;
    };

    let Some(registry) = app.try_state::<SessionRegistry>() else {
        return;
    };

    match msg {
        BridgeMessage::Ready => {
            let state = registry.with_session(win_label, |s| {
                let is_split = s.layout_mode == WorkspaceLayoutMode::Split;
                let is_design =
                    s.is_design_overlay_enabled && s.layout_mode != WorkspaceLayoutMode::Source;
                (is_split, is_design, s.reading_appearance, s.language.clone())
            });
            if let Some((is_split, is_design, appearance, lang)) = state {
                let _ = eval_doc_js(app, win_label, &bridge_assets::js_set_split_mode(is_split));
                let _ = eval_doc_js(
                    app,
                    win_label,
                    &bridge_assets::js_set_design_overlay(is_design, false),
                );
                let _ = eval_doc_js(
                    app,
                    win_label,
                    &bridge_assets::js_set_reading_appearance(appearance),
                );
                let _ = eval_doc_js(app, win_label, &bridge_assets::js_set_language(&lang));
            }
            apply_pending_restore_for_win(app, win_label);
        }

        BridgeMessage::InitialStats { word_count } => {
            registry.with_session_mut(win_label, |s| {
                s.breadcrumb.clear();
                s.selected_breadcrumb_index = None;
                s.word_count = word_count;
            });
            emit_snapshot_to_ui(app, win_label);
        }

        BridgeMessage::ContentChanged {
            body_html,
            word_count,
            is_checkpoint,
        } => {
            let sync_payload = registry.with_session_mut(win_label, |s| {
                let unfrozen =
                    HtmlRoundTripper::unfreeze_scripts(&body_html, &s.model.script_placeholders);
                let clean = HtmlRoundTripper::clean_editor_artifacts(&unfrozen);
                s.update_body_content(clean, ContentUpdateOrigin::Visual, is_checkpoint);
                s.word_count = word_count;
                if s.layout_mode == WorkspaceLayoutMode::Split {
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
            });
            if let Some(Some(payload)) = sync_payload {
                emit_to_ui(app, win_label, EVENT_SOURCE_SYNC, payload);
            }
            emit_snapshot_to_ui(app, win_label);
        }

        BridgeMessage::SelectionChanged {
            breadcrumb,
            active_breadcrumb_index,
            ..
        } => {
            registry.with_session_mut(win_label, |s| {
                let selected_idx = active_breadcrumb_index.or_else(|| {
                    if breadcrumb.is_empty() {
                        None
                    } else {
                        Some(breadcrumb.len() - 1)
                    }
                });
                s.breadcrumb = breadcrumb;
                s.selected_breadcrumb_index = selected_idx;
            });
            emit_snapshot_to_ui(app, win_label);
        }

        BridgeMessage::OutlineChanged { items } => {
            let outline_items: Vec<OutlineItem> = items
                .into_iter()
                .enumerate()
                .map(|(idx, item)| OutlineItem {
                    id: item.id,
                    level: usize::try_from(item.level.max(1)).unwrap_or(1),
                    title: item.text,
                    index: idx,
                    raw_tag: String::new(),
                })
                .collect();
            registry.with_session_mut(win_label, |s| {
                s.outline = outline_items;
            });
            emit_snapshot_to_ui(app, win_label);
        }

        BridgeMessage::ActiveHeadingChanged { id } => {
            registry.with_session_mut(win_label, |s| {
                s.active_heading_id = id;
            });
            emit_snapshot_to_ui(app, win_label);
        }

        BridgeMessage::ElementSelected {
            tag,
            element_id,
            classes,
            inline_style,
            breadcrumb,
            active_breadcrumb_index,
            text_snippet,
        } => {
            let locate_range = registry.with_session_mut(win_label, |s| {
                if !breadcrumb.is_empty() {
                    s.selected_breadcrumb_index = active_breadcrumb_index
                        .or_else(|| Some(breadcrumb.len() - 1));
                    s.breadcrumb = breadcrumb;
                }
                s.inspector_element = InspectorElementDto {
                    tag: tag.clone(),
                    id: element_id.clone().unwrap_or_default(),
                    classes: classes.clone(),
                    styles: inline_style,
                    text_snippet: text_snippet.clone(),
                };
                s.style_blocks = StyleBlockManager::extract_style_blocks(&s.model.head_section);
                s.root_variables = StyleBlockManager::extract_root_variables(&s.model.head_section);

                if s.layout_mode == WorkspaceLayoutMode::Split {
                    let full_html = s.current_full_html();
                    SourceLocator::find_range(
                        &full_html,
                        &tag,
                        element_id.as_deref().filter(|id| !id.is_empty()),
                        &classes,
                        None,
                        text_snippet.as_deref(),
                        None,
                    )
                } else {
                    None
                }
            });

            if let Some(Some(range)) = locate_range {
                emit_to_ui(
                    app,
                    win_label,
                    EVENT_LOCATE_SOURCE,
                    LocateSourcePayload {
                        win_label: win_label.to_string(),
                        range,
                        select_range: false,
                    },
                );
            }
            emit_snapshot_to_ui(app, win_label);
        }

        BridgeMessage::InspectSource {
            tag,
            element_id,
            classes,
            href,
            inline_style,
            text_snippet,
            outer_html_snippet,
        } => {
            let locate_range = registry.with_session_mut(win_label, |s| {
                s.inspector_element = InspectorElementDto {
                    tag: tag.clone(),
                    id: element_id.clone().unwrap_or_default(),
                    classes: classes.clone(),
                    styles: inline_style,
                    text_snippet: text_snippet.clone(),
                };
                s.style_blocks = StyleBlockManager::extract_style_blocks(&s.model.head_section);
                s.root_variables = StyleBlockManager::extract_root_variables(&s.model.head_section);

                if s.layout_mode == WorkspaceLayoutMode::Split {
                    let full_html = s.current_full_html();
                    SourceLocator::find_range(
                        &full_html,
                        &tag,
                        element_id.as_deref().filter(|id| !id.is_empty()),
                        &classes,
                        href.as_deref(),
                        text_snippet.as_deref(),
                        outer_html_snippet.as_deref(),
                    )
                } else {
                    None
                }
            });

            if let Some(Some(range)) = locate_range {
                emit_to_ui(
                    app,
                    win_label,
                    EVENT_LOCATE_SOURCE,
                    LocateSourcePayload {
                        win_label: win_label.to_string(),
                        range,
                        select_range: true,
                    },
                );
            }
            emit_snapshot_to_ui(app, win_label);
        }

        BridgeMessage::ReadingProgress { scroll_y, progress } => {
            let clamped_progress = if progress.is_finite() {
                progress.clamp(0.0, 1.0)
            } else {
                0.0
            };
            let safe_scroll = if scroll_y.is_finite() {
                scroll_y.max(0.0)
            } else {
                0.0
            };

            let info = registry.with_session_mut(win_label, |s| {
                let prev_pct = (s.reading_progress * 100.0).round() as i32;
                let next_pct = (clamped_progress * 100.0).round() as i32;
                s.reading_progress = clamped_progress;
                (prev_pct != next_pct, s.file_path.clone())
            });

            if let Some((pct_changed, maybe_path)) = info {
                if let Some(path) = maybe_path {
                    registry.stores().progress.save_async(
                        &path.to_string_lossy(),
                        safe_scroll,
                        clamped_progress,
                        None,
                    );
                }
                if pct_changed {
                    emit_snapshot_to_ui(app, win_label);
                }
            }
        }

        BridgeMessage::ReadHighlight {
            action,
            text,
            context_before,
            context_after,
            color,
            note,
            index,
        } => {
            let result = registry.with_session_mut(win_label, |s| {
                let updated = match action.as_str() {
                    "add" => HTMLHighlightPatcher::apply_highlight_with_options(
                        &s.current_body_html,
                        &text,
                        &context_before,
                        &context_after,
                        &color,
                        note.as_deref(),
                    ),
                    "remove" => {
                        if let Some(idx) = index {
                            HTMLHighlightPatcher::remove_highlight_at(&s.current_body_html, idx)
                        } else {
                            HTMLHighlightPatcher::remove_highlight_by_context(
                                &s.current_body_html,
                                &text,
                                &context_before,
                                &context_after,
                            )
                        }
                    }
                    "updateNote" | "note" => {
                        if let Some(idx) = index {
                            HTMLHighlightPatcher::update_highlight_note(
                                &s.current_body_html,
                                idx,
                                note.as_deref(),
                            )
                        } else {
                            None
                        }
                    }
                    _ => None,
                };

                let Some(next_body) = updated else {
                    return None;
                };

                s.update_body_content(next_body, ContentUpdateOrigin::Visual, true);
                if s.layout_mode == WorkspaceLayoutMode::Split {
                    s.last_synced_source_version = s.content_version;
                    Some(Some(SourceSyncPayload {
                        win_label: s.win_label.clone(),
                        full_html: s.current_full_html(),
                        content_version: s.content_version,
                        scroll_hint: None,
                        select_range: false,
                    }))
                } else {
                    Some(None)
                }
            });

            if let Some(Some(maybe_sync)) = result {
                if let Some(payload) = maybe_sync {
                    emit_to_ui(app, win_label, EVENT_SOURCE_SYNC, payload);
                }
                emit_snapshot_to_ui(app, win_label);
            }
        }

        BridgeMessage::RequestSmartPaste { plain_text } => {
            let js = if MarkdownToHTMLConverter::looks_like_markdown(&plain_text) {
                let html = MarkdownToHTMLConverter::convert(&plain_text);
                bridge_assets::js_insert_html(&html)
            } else {
                bridge_assets::js_insert_plain_text(&plain_text)
            };
            let _ = eval_doc_js(app, win_label, &js);
        }

        BridgeMessage::LinkClicked { href, .. } => {
            resolve_and_open_link(app, win_label, &href);
        }

        BridgeMessage::RequestImagePaste {
            mime_type,
            base64_data,
            suggested_name,
        } => {
            let insert_mode = registry.stores().preferences.image_insert_mode();
            let doc_path = registry
                .with_session(win_label, |s| s.file_path.clone())
                .flatten();
            let (safe_mime, ext) = safe_image_mime_and_ext(&mime_type, &suggested_name);

            let bytes = match decode_base64_clean(&base64_data) {
                Ok(b) => b,
                Err(err) => {
                    emit_toast(
                        app,
                        win_label,
                        "error",
                        &format!(
                            "{}: {err}",
                            FolioL10n::text("粘贴图片失败", "Failed to Paste Image")
                        ),
                    );
                    return;
                }
            };

            match build_image_src_for_doc(doc_path.as_deref(), insert_mode, &bytes, safe_mime, ext) {
                Ok(src) => {
                    let js = bridge_assets::js_insert_block("image", Some(&src));
                    let _ = eval_doc_js(app, win_label, &js);
                }
                Err(err) => {
                    emit_toast(
                        app,
                        win_label,
                        "error",
                        &format!(
                            "{}: {err}",
                            FolioL10n::text("保存粘贴图片失败", "Failed to Save Pasted Image")
                        ),
                    );
                }
            }
        }

        BridgeMessage::RequestImageReplace => {
            let app_c = app.clone();
            let win_c = win_label.to_string();
            app.dialog()
                .file()
                .set_title(FolioL10n::text("替换图片", "Replace Image"))
                .add_filter(
                    "Images",
                    &["png", "jpg", "jpeg", "gif", "webp", "svg", "avif", "bmp"],
                )
                .pick_file(move |picked| {
                    let Some(file_path) = picked.and_then(|fp| fp.into_path().ok()) else {
                        return;
                    };
                    let bytes = match std::fs::read(&file_path) {
                        Ok(b) => b,
                        Err(err) => {
                            emit_toast(
                                &app_c,
                                &win_c,
                                "error",
                                &format!(
                                    "{}: {err}",
                                    FolioL10n::text("无法读取所选图片", "Failed to Read Selected Image")
                                ),
                            );
                            return;
                        }
                    };
                    let Some(reg) = app_c.try_state::<SessionRegistry>() else {
                        return;
                    };
                    let insert_mode = reg.stores().preferences.image_insert_mode();
                    let doc_path = reg
                        .with_session(&win_c, |s| s.file_path.clone())
                        .flatten();
                    let file_name = file_path.to_string_lossy();
                    let (safe_mime, ext) = safe_image_mime_and_ext("", &file_name);
                    match build_image_src_for_doc(
                        doc_path.as_deref(),
                        insert_mode,
                        &bytes,
                        safe_mime,
                        ext,
                    ) {
                        Ok(src) => {
                            let js = bridge_assets::js_replace_active_image(&src);
                            let _ = eval_doc_js(&app_c, &win_c, &js);
                        }
                        Err(err) => {
                            emit_toast(
                                &app_c,
                                &win_c,
                                "error",
                                &format!(
                                    "{}: {err}",
                                    FolioL10n::text("替换图片失败", "Failed to Replace Image")
                                ),
                            );
                        }
                    }
                });
        }

        BridgeMessage::ExportElementPng {
            x,
            y,
            width,
            height,
        } => {
            let base_name = registry
                .with_session(win_label, |s| {
                    s.file_path
                        .as_ref()
                        .and_then(|p| p.file_stem())
                        .map(|stem| stem.to_string_lossy().into_owned())
                        .filter(|name| !name.is_empty())
                        .unwrap_or_else(|| s.title.clone())
                })
                .unwrap_or_else(|| "element".to_string());

            let app_c = app.clone();
            let win_c = win_label.to_string();
            app.dialog()
                .file()
                .set_title(FolioL10n::text("导出透明 PNG", "Export Transparent PNG"))
                .set_file_name(format!("{base_name}-element.png"))
                .add_filter("PNG Image", &["png"])
                .save_file(move |picked| {
                    let Some(dest) = picked.and_then(|fp| fp.into_path().ok()) else {
                        return;
                    };
                    let Ok(webview) = get_doc_webview(&app_c, &win_c) else {
                        return;
                    };
                    tauri::async_runtime::spawn(async move {
                        match export::export_transparent_element_png(
                            webview, x, y, width, height, dest, 2.0,
                        )
                        .await
                        {
                            Ok(()) => emit_toast(
                                &app_c,
                                &win_c,
                                "success",
                                &FolioL10n::text("透明 PNG 已导出", "Transparent PNG Exported"),
                            ),
                            Err(err) => emit_toast(
                                &app_c,
                                &win_c,
                                "error",
                                &format!(
                                    "{}: {err}",
                                    FolioL10n::text(
                                        "导出透明 PNG 失败",
                                        "Failed to Export Transparent PNG"
                                    )
                                ),
                            ),
                        }
                    });
                });
        }

        BridgeMessage::DownloadImage { src, suggested_name } => {
            let trimmed = src.trim().to_string();
            if trimmed.is_empty() {
                return;
            }
            let alt_opt = if suggested_name.trim().is_empty() {
                None
            } else {
                Some(suggested_name.as_str())
            };
            let default_name = ImageLinkDetector::suggested_filename(&trimmed, alt_opt);
            let doc_path = registry
                .with_session(win_label, |s| s.file_path.clone())
                .flatten();

            let app_c = app.clone();
            let win_c = win_label.to_string();
            app.dialog()
                .file()
                .set_title(FolioL10n::text("保存图片", "Save Image"))
                .set_file_name(default_name)
                .save_file(move |picked| {
                    let Some(dest) = picked.and_then(|fp| fp.into_path().ok()) else {
                        return;
                    };
                    tauri::async_runtime::spawn_blocking(move || {
                        let outcome = save_image_source_to_dest(
                            &trimmed,
                            doc_path.as_deref(),
                            &dest,
                        );
                        match outcome {
                            Ok(()) => emit_toast(
                                &app_c,
                                &win_c,
                                "success",
                                &FolioL10n::text("图片已保存", "Image Saved"),
                            ),
                            Err(err) => emit_toast(
                                &app_c,
                                &win_c,
                                "error",
                                &format!(
                                    "{}: {err}",
                                    FolioL10n::text("保存图片失败", "Failed to Save Image")
                                ),
                            ),
                        }
                    });
                });
        }

        BridgeMessage::OpenImageExternal { src } => {
            let trimmed = src.trim();
            if trimmed.is_empty() {
                return;
            }
            if trimmed.to_ascii_lowercase().starts_with("data:image/") {
                let Some((header, payload)) = trimmed.split_once(',') else {
                    return;
                };
                let mime = header
                    .strip_prefix("data:")
                    .and_then(|h| h.split(';').next())
                    .unwrap_or("image/png");
                let (_, ext) = safe_image_mime_and_ext(mime, "");
                let Ok(bytes) = decode_base64_clean(payload) else {
                    emit_toast(
                        app,
                        win_label,
                        "error",
                        &FolioL10n::text("无法解码图片数据", "Failed to Decode Image Data"),
                    );
                    return;
                };
                let tmp_path =
                    std::env::temp_dir().join(format!("folio_img_{}.{ext}", Uuid::new_v4()));
                if let Err(err) = std::fs::write(&tmp_path, bytes) {
                    emit_toast(
                        app,
                        win_label,
                        "error",
                        &format!(
                            "{}: {err}",
                            FolioL10n::text("创建临时图片失败", "Failed to Write Temp Image")
                        ),
                    );
                    return;
                }
                if let Err(err) = app
                    .opener()
                    .open_path(tmp_path.to_string_lossy().into_owned(), None::<&str>)
                {
                    emit_toast(
                        app,
                        win_label,
                        "error",
                        &format!(
                            "{}: {err}",
                            FolioL10n::text("打开图片失败", "Failed to Open Image")
                        ),
                    );
                }
            } else {
                resolve_and_open_link(app, win_label, trimmed);
            }
        }

        BridgeMessage::RequestEditAtPoint {
            scroll_y,
            client_x,
            client_y,
        } => {
            let needs_reload = registry
                .with_session_mut(win_label, |s| {
                    if s.layout_mode == WorkspaceLayoutMode::Source {
                        s.layout_mode = WorkspaceLayoutMode::Read;
                    }
                    if !s.is_visual_editing {
                        s.is_visual_editing = true;
                        s.status_text = compute_status_text(s.layout_mode, s.is_visual_editing);
                        true
                    } else {
                        false
                    }
                })
                .unwrap_or(false);

            if needs_reload {
                let safe_scroll = if scroll_y.is_finite() {
                    scroll_y.max(0.0)
                } else {
                    0.0
                };
                let _ = reload_doc_webview(
                    app,
                    win_label,
                    Some(safe_scroll),
                    Some((client_x, client_y)),
                );
            }
        }

        BridgeMessage::HostShortcut { shortcut } => {
            dispatch_host_shortcut(app, win_label, &shortcut);
        }

        BridgeMessage::Unknown { .. } => {}
    }
}

fn save_image_source_to_dest(
    src: &str,
    doc_path: Option<&Path>,
    dest: &Path,
) -> Result<(), String> {
    let lower = src.to_ascii_lowercase();
    if lower.starts_with("data:") {
        let (_, payload) = src
            .split_once(',')
            .ok_or_else(|| "Invalid data URI".to_string())?;
        let bytes = decode_base64_clean(payload)?;
        std::fs::write(dest, bytes)
            .map_err(|e| format!("Failed to write file {}: {e}", dest.display()))?;
        return Ok(());
    }

    if lower.starts_with("http://") || lower.starts_with("https://") {
        let parsed = url::Url::parse(src).map_err(|e| format!("Invalid image URL: {e}"))?;
        let scheme = parsed.scheme().to_ascii_lowercase();
        if (scheme != "http" && scheme != "https") || parsed.host_str().is_none() {
            return Err("Unsupported remote image URL".to_string());
        }

        #[cfg(windows)]
        let curl_bin = "curl.exe";
        #[cfg(not(windows))]
        let curl_bin = "curl";

        let mut cmd = Command::new(curl_bin);
        cmd.arg("--fail")
            .arg("--silent")
            .arg("--show-error")
            .arg("--location")
            .arg("--max-time")
            .arg("30")
            .arg("--output")
            .arg(dest)
            .arg("--")
            .arg(parsed.as_str());

        #[cfg(windows)]
        {
            use std::os::windows::process::CommandExt;
            const CREATE_NO_WINDOW: u32 = 0x0800_0000;
            cmd.creation_flags(CREATE_NO_WINDOW);
        }

        let output = cmd
            .output()
            .map_err(|e| format!("Failed to invoke {curl_bin}: {e}"))?;
        if !output.status.success() {
            let stderr = String::from_utf8_lossy(&output.stderr).trim().to_string();
            return Err(if stderr.is_empty() {
                format!("HTTP download failed with status {}", output.status)
            } else {
                stderr
            });
        }
        return Ok(());
    }

    match LinkResolver::resolve(src, doc_path) {
        ResolvedLink::LocalFile(local_path) => {
            let canon_local = std::fs::canonicalize(&local_path)
                .map_err(|e| format!("Image file not found ({}): {e}", local_path.display()))?;
            if let Some(doc_p) = doc_path {
                if let Some(base_dir) = doc_p.parent().filter(|p| !p.as_os_str().is_empty()) {
                    let canon_base = std::fs::canonicalize(base_dir)
                        .map_err(|e| format!("Failed to resolve document directory: {e}"))?;
                    if !canon_local.starts_with(&canon_base) {
                        return Err(FolioL10n::text(
                            "出于安全限制，不允许读取文档目录以外的图片文件",
                            "For security reasons, reading image files outside the document folder is not permitted",
                        ));
                    }
                }
            }
            std::fs::copy(&canon_local, dest)
                .map(|_| ())
                .map_err(|e| format!("Failed to copy image file: {e}"))
        }
        _ => Err("Unsupported image source".to_string()),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_map_accelerator_to_shortcut() {
        // File & window shortcuts
        assert_eq!(map_accelerator_to_shortcut(0x53, true, false, false), Some("save"));
        assert_eq!(map_accelerator_to_shortcut(0x53, true, true, false), Some("save_as"));
        assert_eq!(map_accelerator_to_shortcut(0x53, true, false, true), Some("create_snapshot"));
        assert_eq!(map_accelerator_to_shortcut(0x4E, true, false, false), Some("new_window"));
        assert_eq!(map_accelerator_to_shortcut(0x4E, true, true, false), Some("new_from_template"));
        assert_eq!(map_accelerator_to_shortcut(0x4F, true, false, false), Some("open_file"));
        assert_eq!(map_accelerator_to_shortcut(0x4F, true, true, false), Some("open_folder"));
        assert_eq!(map_accelerator_to_shortcut(0x57, true, false, false), Some("close_window"));
        assert_eq!(map_accelerator_to_shortcut(0x50, true, false, false), Some("print"));
        assert_eq!(map_accelerator_to_shortcut(0x51, true, false, false), Some("quit"));
        assert_eq!(map_accelerator_to_shortcut(0xBC, true, false, false), Some("open_settings"));
        assert_eq!(map_accelerator_to_shortcut(0x70, false, false, false), Some("quick_guide"));

        // Mode & view shortcuts
        assert_eq!(map_accelerator_to_shortcut(0x31, true, false, false), Some("mode_source"));
        assert_eq!(map_accelerator_to_shortcut(0x32, true, false, false), Some("mode_split"));
        assert_eq!(map_accelerator_to_shortcut(0x33, true, false, false), Some("mode_read"));
        assert_eq!(map_accelerator_to_shortcut(0x45, true, false, false), Some("toggle_edit"));
        assert_eq!(map_accelerator_to_shortcut(0x46, true, false, false), Some("find"));
        assert_eq!(map_accelerator_to_shortcut(0x47, true, false, false), Some("find_next"));
        assert_eq!(map_accelerator_to_shortcut(0x47, true, true, false), Some("find_prev"));
        assert_eq!(map_accelerator_to_shortcut(0x48, true, false, false), Some("find_replace"));
        assert_eq!(map_accelerator_to_shortcut(0x48, true, true, false), Some("find_replace"));
        assert_eq!(map_accelerator_to_shortcut(0x48, true, false, true), Some("version_history"));
        assert_eq!(map_accelerator_to_shortcut(0x49, true, true, false), Some("toggle_inspector"));
        assert_eq!(map_accelerator_to_shortcut(0x42, true, true, false), Some("toggle_sidebar"));
        assert_eq!(map_accelerator_to_shortcut(0x42, true, false, true), Some("toggle_design_overlay"));

        // Zoom & window navigation
        assert_eq!(map_accelerator_to_shortcut(0xBB, true, false, false), Some("zoom_in"));
        assert_eq!(map_accelerator_to_shortcut(0xBB, true, true, false), Some("zoom_in"));
        assert_eq!(map_accelerator_to_shortcut(0x6B, true, false, false), Some("zoom_in"));
        assert_eq!(map_accelerator_to_shortcut(0xBD, true, false, false), Some("zoom_out"));
        assert_eq!(map_accelerator_to_shortcut(0x6D, true, false, false), Some("zoom_out"));
        assert_eq!(map_accelerator_to_shortcut(0x30, true, false, false), Some("zoom_reset"));
        assert_eq!(map_accelerator_to_shortcut(0x60, true, false, false), Some("zoom_reset"));
        assert_eq!(map_accelerator_to_shortcut(0x09, true, false, false), Some("next_window"));
        assert_eq!(map_accelerator_to_shortcut(0x09, true, true, false), Some("prev_window"));
        assert_eq!(map_accelerator_to_shortcut(0xC0, true, false, false), Some("next_window"));
        assert_eq!(map_accelerator_to_shortcut(0xC0, true, true, false), Some("prev_window"));
        assert_eq!(map_accelerator_to_shortcut(0xDB, false, false, true), Some("nav_back"));
        assert_eq!(map_accelerator_to_shortcut(0xDD, false, false, true), Some("nav_forward"));

        // Undo / Redo MUST NOT be intercepted at WebView2 accelerator level
        assert_eq!(map_accelerator_to_shortcut(0x5A, true, false, false), None);
        assert_eq!(map_accelerator_to_shortcut(0x5A, true, true, false), None);
        assert_eq!(map_accelerator_to_shortcut(0x5A, true, false, true), None);
        assert_eq!(map_accelerator_to_shortcut(0x59, true, false, false), None);

        // Unmodified keys or non-matching combos should not match
        assert_eq!(map_accelerator_to_shortcut(0x53, false, false, false), None);
        assert_eq!(map_accelerator_to_shortcut(0x42, true, false, false), None);
    }

    #[test]
    fn test_navigation_guards_for_ui_and_doc() {
        let ui_allowed = [
            "tauri://localhost/index.html",
            "http://tauri.localhost/",
            "https://tauri.localhost/workspace",
            "http://localhost:1420/",
            "http://127.0.0.1:1420/index.html",
        ];
        for raw in ui_allowed {
            let u = url::Url::parse(raw).expect("valid ui url");
            assert!(is_allowed_ui_navigation(&u), "UI should allow {raw}");
        }

        let ui_rejected = [
            "https://evil.com/",
            "folio-doc://localhost/index.html",
            "http://folio-doc.localhost/",
            "file:///C:/Users/test/a.html",
            "http://localhost:8080/",
            "javascript:alert(1)",
        ];
        for raw in ui_rejected {
            let u = url::Url::parse(raw).expect("valid rejected ui url");
            assert!(!is_allowed_ui_navigation(&u), "UI must reject {raw}");
        }

        let doc_allowed = [
            "folio-doc://localhost/index.html?rev=1",
            "http://folio-doc.localhost/index.html",
            "https://folio-doc.localhost/assets/pic.png",
            "about:blank",
            "data:text/html,<h1>Hi</h1>",
            "blob:https://folio-doc.localhost/1234",
        ];
        for raw in doc_allowed {
            let u = url::Url::parse(raw).expect("valid doc url");
            assert!(is_allowed_doc_navigation(&u), "doc should allow {raw}");
        }

        let doc_rejected = [
            "https://evil.com/",
            "tauri://localhost/index.html",
            "http://tauri.localhost/",
            "http://folio-doc.localhost.evil.com/",
            "file:///C:/secret.txt",
            "javascript:alert(1)",
        ];
        for raw in doc_rejected {
            let u = url::Url::parse(raw).expect("valid rejected doc url");
            assert!(!is_allowed_doc_navigation(&u), "doc must reject {raw}");
        }
    }
}
