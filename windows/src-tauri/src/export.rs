use base64::Engine as _;
use folio_core::ImageExportMath;
use image::{DynamicImage, ImageFormat, RgbaImage};
use serde::Deserialize;
use std::io::Cursor;
use std::path::PathBuf;
use std::time::Duration;
use tauri::Runtime;

#[derive(Debug, Clone, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct MeasuredPageRect {
    pub scroll_y: f64,
    pub scroll_height: f64,
    pub viewport_width: f64,
    pub viewport_height: f64,
    pub previous_ui_root_visibility: String,
}

pub fn stitch_vertical_png_tiles(
    total_width: u32,
    total_height: u32,
    tiles: &[(u32, &[u8])],
) -> Result<Vec<u8>, String> {
    if total_width == 0 || total_height == 0 {
        return Err("Invalid canvas dimensions for PNG stitching".to_string());
    }

    let mut canvas = RgbaImage::new(total_width, total_height);

    for &(dest_y_px, png_bytes) in tiles {
        let decoded = image::load_from_memory_with_format(png_bytes, ImageFormat::Png)
            .map_err(|e| format!("Failed to decode PNG tile: {e}"))?;
        let tile_rgba = decoded.to_rgba8();

        if dest_y_px >= total_height {
            continue;
        }

        let copy_w = tile_rgba.width().min(total_width);
        let copy_h = tile_rgba.height().min(total_height - dest_y_px);
        if copy_w == 0 || copy_h == 0 {
            continue;
        }

        if copy_w == tile_rgba.width() && copy_h == tile_rgba.height() {
            image::imageops::replace(&mut canvas, &tile_rgba, 0, i64::from(dest_y_px));
        } else {
            let cropped = image::imageops::crop_imm(&tile_rgba, 0, 0, copy_w, copy_h);
            image::imageops::replace(&mut canvas, &*cropped, 0, i64::from(dest_y_px));
        }
    }

    let mut out = Vec::new();
    let mut cursor = Cursor::new(&mut out);
    DynamicImage::ImageRgba8(canvas)
        .write_to(&mut cursor, ImageFormat::Png)
        .map_err(|e| format!("Failed to encode stitched PNG: {e}"))?;
    Ok(out)
}

pub fn extract_cdp_base64_data(cdp_result_json: &str) -> Result<Vec<u8>, String> {
    let parsed: serde_json::Value = serde_json::from_str(cdp_result_json)
        .map_err(|e| format!("Failed to parse CDP JSON result: {e}"))?;
    let data_b64 = parsed
        .get("data")
        .and_then(|v| v.as_str())
        .ok_or_else(|| "Missing 'data' base64 string in CDP response".to_string())?;
    base64::engine::general_purpose::STANDARD
        .decode(data_b64.trim())
        .map_err(|e| format!("Failed to decode base64 CDP payload: {e}"))
}

async fn sleep_ms(ms: u64) {
    let (tx, mut rx) = tauri::async_runtime::channel::<()>(1);
    tauri::async_runtime::spawn_blocking(move || {
        std::thread::sleep(Duration::from_millis(ms));
        let _ = tx.blocking_send(());
    });
    let _ = rx.recv().await;
}

pub async fn eval_webview_json<R: Runtime>(
    webview: &tauri::Webview<R>,
    js: &str,
) -> Result<serde_json::Value, String> {
    let (tx, mut rx) = tauri::async_runtime::channel::<String>(1);
    webview
        .eval_with_callback(js, move |result| {
            let _ = tx.try_send(result);
        })
        .map_err(|e| format!("eval_with_callback failed: {e}"))?;

    let raw = rx
        .recv()
        .await
        .ok_or_else(|| "WebView eval callback channel closed".to_string())?;
    if raw.trim().is_empty() {
        return Err("WebView eval returned empty payload".to_string());
    }
    serde_json::from_str(&raw).map_err(|e| format!("Failed to parse WebView eval JSON: {e}"))
}

#[cfg(windows)]
pub async fn call_devtools_protocol_method<R: Runtime>(
    webview: &tauri::Webview<R>,
    method: &str,
    params: serde_json::Value,
) -> Result<String, String> {
    use webview2_com::CallDevToolsProtocolMethodCompletedHandler;
    use windows::core::HSTRING;

    let params_json = serde_json::to_string(&params)
        .map_err(|e| format!("Failed to serialize CDP parameters: {e}"))?;
    let method_owned = method.to_string();
    let (tx, mut rx) = tauri::async_runtime::channel::<Result<String, String>>(1);

    webview
        .with_webview(move |platform_webview| unsafe {
            let result: Result<(), String> = (|| {
                let core = platform_webview
                    .controller()
                    .CoreWebView2()
                    .map_err(|e| format!("CoreWebView2() failed: {e}"))?;
                let tx_cb = tx.clone();
                let handler = CallDevToolsProtocolMethodCompletedHandler::create(Box::new(
                    move |hr_res, res_json| {
                        let outcome = match hr_res {
                            Ok(()) => Ok(res_json),
                            Err(err) => Err(format!("CDP method failed: {err}")),
                        };
                        let _ = tx_cb.try_send(outcome);
                        Ok(())
                    },
                ));
                core.CallDevToolsProtocolMethod(
                    &HSTRING::from(method_owned.as_str()),
                    &HSTRING::from(params_json.as_str()),
                    &handler,
                )
                .map_err(|e| format!("CallDevToolsProtocolMethod failed: {e}"))
            })();
            if let Err(err) = result {
                let _ = tx.try_send(Err(err));
            }
        })
        .map_err(|e| format!("with_webview failed: {e}"))?;

    rx.recv()
        .await
        .ok_or_else(|| "CDP completion channel closed".to_string())?
}

#[cfg(not(windows))]
pub async fn call_devtools_protocol_method<R: Runtime>(
    _webview: &tauri::Webview<R>,
    _method: &str,
    _params: serde_json::Value,
) -> Result<String, String> {
    Err("WebView2 CDP export is only supported on Windows".to_string())
}

#[cfg(windows)]
fn set_controller_transparent_background<R: Runtime>(
    webview: &tauri::Webview<R>,
    transparent: bool,
) {
    use webview2_com::Microsoft::Web::WebView2::Win32::{
        COREWEBVIEW2_COLOR, ICoreWebView2Controller2,
    };
    use windows::core::Interface;

    let _ = webview.with_webview(move |platform_webview| unsafe {
        if let Ok(controller2) = platform_webview
            .controller()
            .cast::<ICoreWebView2Controller2>()
        {
            let color = if transparent {
                COREWEBVIEW2_COLOR {
                    R: 0,
                    G: 0,
                    B: 0,
                    A: 0,
                }
            } else {
                COREWEBVIEW2_COLOR {
                    R: 255,
                    G: 255,
                    B: 255,
                    A: 255,
                }
            };
            let _ = controller2.SetDefaultBackgroundColor(color);
        }
    });
}

#[cfg(not(windows))]
fn set_controller_transparent_background<R: Runtime>(
    _webview: &tauri::Webview<R>,
    _transparent: bool,
) {
}

fn restore_page_state<R: Runtime>(
    webview: &tauri::Webview<R>,
    original_scroll_y: f64,
    previous_ui_root_visibility: &str,
) {
    let safe_scroll_y = if original_scroll_y.is_finite() {
        original_scroll_y.max(0.0)
    } else {
        0.0
    };
    let vis_json = serde_json::to_string(previous_ui_root_visibility)
        .unwrap_or_else(|_| "\"\"".to_string());
    let restore_js = format!(
        r#"(() => {{
  const uiRoot = document.getElementById('__folio_ui_root__');
  if (uiRoot) {{
    uiRoot.style.visibility = {vis_json};
  }}
  window.scrollTo({{ top: {safe_scroll_y}, left: 0, behavior: 'instant' }});
}})()"#
    );
    let _ = webview.eval(&restore_js);
}

pub async fn export_full_page_png<R: Runtime>(
    webview: tauri::Webview<R>,
    destination: PathBuf,
    scale: f64,
) -> Result<(), String> {
    let clamped_scale = ImageExportMath::clamped_scale(scale);
    let measure_js = r#"(() => {
  const scrollY = window.scrollY || window.pageYOffset || 0;
  const docEl = document.documentElement;
  const body = document.body;
  const scrollHeight = Math.max(
    docEl ? docEl.scrollHeight || 0 : 0,
    body ? body.scrollHeight || 0 : 0,
    docEl ? docEl.offsetHeight || 0 : 0,
    body ? body.offsetHeight || 0 : 0,
    docEl ? docEl.clientHeight || 0 : 0
  );
  const viewportWidth = window.innerWidth || (docEl ? docEl.clientWidth : 0) || (body ? body.clientWidth : 0) || 0;
  const viewportHeight = window.innerHeight || (docEl ? docEl.clientHeight : 0) || 0;
  const uiRoot = document.getElementById('__folio_ui_root__');
  let previousUiRootVisibility = '';
  if (uiRoot) {
    previousUiRootVisibility = uiRoot.style.visibility || '';
    uiRoot.style.visibility = 'hidden';
  }
  return {
    scrollY,
    scrollHeight,
    viewportWidth,
    viewportHeight,
    previousUiRootVisibility
  };
})()"#;

    let measured_val = eval_webview_json(&webview, measure_js).await?;
    let measured: MeasuredPageRect = serde_json::from_value(measured_val)
        .map_err(|e| format!("Failed to deserialize measured page rect: {e}"))?;

    let original_scroll_y = measured.scroll_y;
    let prev_vis = measured.previous_ui_root_visibility.clone();

    let capture_result: Result<Vec<u8>, String> = async {
        let tiles = ImageExportMath::compute_vertical_tiles_default(
            measured.viewport_width,
            measured.scroll_height,
            measured.viewport_height,
        );
        if tiles.is_empty() {
            return Err("Page has zero exportable dimensions".to_string());
        }

        let total_height_logical = tiles
            .last()
            .map(|t| t.y + t.height)
            .unwrap_or(measured.scroll_height);
        let pixel_width = (measured.viewport_width * clamped_scale).round() as u32;
        let pixel_height = (total_height_logical * clamped_scale).round() as u32;
        if pixel_width == 0 || pixel_height == 0 {
            return Err("Computed PNG output dimensions are zero".to_string());
        }

        let mut captured_tiles: Vec<(u32, Vec<u8>)> = Vec::with_capacity(tiles.len());

        for tile in &tiles {
            let scroll_js = format!(
                "(() => {{ window.scrollTo({{ top: {}, left: 0, behavior: 'instant' }}); return Number(window.scrollY || window.pageYOffset || 0); }})()",
                tile.y
            );
            let _ = eval_webview_json(&webview, &scroll_js).await;
            sleep_ms(75).await;

            let actual_scroll_y = eval_webview_json(
                &webview,
                "Number(window.scrollY || window.pageYOffset || 0)",
            )
            .await
            .ok()
            .and_then(|v| v.as_f64())
            .filter(|v| v.is_finite())
            .unwrap_or(tile.y);

            let local_y = (tile.y - actual_scroll_y).max(0.0);
            let cdp_res = call_devtools_protocol_method(
                &webview,
                "Page.captureScreenshot",
                serde_json::json!({
                    "format": "png",
                    "fromSurface": true,
                    "clip": {
                        "x": 0.0,
                        "y": local_y,
                        "width": tile.width,
                        "height": tile.height,
                        "scale": clamped_scale
                    }
                }),
            )
            .await?;

            let png_bytes = extract_cdp_base64_data(&cdp_res)?;
            let dest_y_px = (tile.y * clamped_scale).round().max(0.0) as u32;
            captured_tiles.push((dest_y_px, png_bytes));
        }

        let tile_refs: Vec<(u32, &[u8])> = captured_tiles
            .iter()
            .map(|(y, bytes)| (*y, bytes.as_slice()))
            .collect();
        stitch_vertical_png_tiles(pixel_width, pixel_height, &tile_refs)
    }
    .await;

    restore_page_state(&webview, original_scroll_y, &prev_vis);

    let stitched = capture_result?;
    std::fs::write(&destination, &stitched)
        .map_err(|e| format!("Failed to write PNG to {}: {e}", destination.display()))
}

pub async fn export_transparent_element_png<R: Runtime>(
    webview: tauri::Webview<R>,
    x: f64,
    y: f64,
    width: f64,
    height: f64,
    destination: PathBuf,
    scale: f64,
) -> Result<(), String> {
    if !x.is_finite()
        || !y.is_finite()
        || !width.is_finite()
        || !height.is_finite()
        || width <= 0.0
        || height <= 0.0
    {
        return Err("Invalid element clip rectangle for transparent PNG export".to_string());
    }

    let clamped_scale = ImageExportMath::clamped_scale(scale);
    let prep_js = r#"(() => {
  const existing = document.getElementById('__folio_transparent_export__');
  if (existing) existing.remove();
  const style = document.createElement('style');
  style.id = '__folio_transparent_export__';
  style.textContent = 'html, body { background: transparent !important; background-color: transparent !important; background-image: none !important; }';
  (document.head || document.documentElement).appendChild(style);

  const uiRoot = document.getElementById('__folio_ui_root__');
  let previousUiRootVisibility = '';
  if (uiRoot) {
    previousUiRootVisibility = uiRoot.style.visibility || '';
    uiRoot.style.visibility = 'hidden';
  }
  return { previousUiRootVisibility };
})()"#;

    let prep_val = eval_webview_json(&webview, prep_js).await?;
    let prev_vis = prep_val
        .get("previousUiRootVisibility")
        .and_then(|v| v.as_str())
        .unwrap_or("")
        .to_string();

    set_controller_transparent_background(&webview, true);

    let capture_res: Result<Vec<u8>, String> = async {
        call_devtools_protocol_method(
            &webview,
            "Emulation.setDefaultBackgroundColorOverride",
            serde_json::json!({
                "color": { "r": 0, "g": 0, "b": 0, "a": 0 }
            }),
        )
        .await?;

        sleep_ms(60).await;

        let cdp_res = call_devtools_protocol_method(
            &webview,
            "Page.captureScreenshot",
            serde_json::json!({
                "format": "png",
                "fromSurface": true,
                "clip": {
                    "x": x,
                    "y": y,
                    "width": width,
                    "height": height,
                    "scale": clamped_scale
                }
            }),
        )
        .await?;

        extract_cdp_base64_data(&cdp_res)
    }
    .await;

    let vis_json = serde_json::to_string(&prev_vis).unwrap_or_else(|_| "\"\"".to_string());
    let cleanup_js = format!(
        r#"(() => {{
  const style = document.getElementById('__folio_transparent_export__');
  if (style) style.remove();
  const uiRoot = document.getElementById('__folio_ui_root__');
  if (uiRoot) {{
    uiRoot.style.visibility = {vis_json};
  }}
}})()"#
    );
    let _ = webview.eval(&cleanup_js);
    let _ = call_devtools_protocol_method(
        &webview,
        "Emulation.setDefaultBackgroundColorOverride",
        serde_json::json!({}),
    )
    .await;
    set_controller_transparent_background(&webview, false);

    let png_bytes = capture_res?;
    std::fs::write(&destination, &png_bytes)
        .map_err(|e| format!("Failed to write transparent PNG to {}: {e}", destination.display()))
}

pub async fn export_pdf<R: Runtime>(
    webview: tauri::Webview<R>,
    destination: PathBuf,
) -> Result<(), String> {
    let cdp_res = call_devtools_protocol_method(
        &webview,
        "Page.printToPDF",
        serde_json::json!({
            "printBackground": true,
            "preferCSSPageSize": true
        }),
    )
    .await?;

    let pdf_bytes = extract_cdp_base64_data(&cdp_res)?;
    std::fs::write(&destination, &pdf_bytes)
        .map_err(|e| format!("Failed to write PDF to {}: {e}", destination.display()))
}

pub fn print_document<R: Runtime>(webview: &tauri::Webview<R>) -> Result<(), String> {
    webview
        .eval("window.print()")
        .map_err(|e| format!("Failed to trigger document print: {e}"))
}

#[cfg(test)]
mod tests {
    use super::*;
    use image::Rgba;

    fn encode_solid_png(width: u32, height: u32, color: [u8; 4]) -> Vec<u8> {
        let mut img = RgbaImage::new(width, height);
        for pixel in img.pixels_mut() {
            *pixel = Rgba(color);
        }
        let mut out = Vec::new();
        let mut cursor = Cursor::new(&mut out);
        DynamicImage::ImageRgba8(img)
            .write_to(&mut cursor, ImageFormat::Png)
            .expect("encode solid test PNG");
        out
    }

    #[test]
    fn test_stitch_vertical_png_tiles_and_extract_cdp_data() {
        let red_tile = encode_solid_png(40, 30, [255, 0, 0, 255]);
        let blue_tile = encode_solid_png(40, 20, [0, 0, 255, 255]);

        let stitched_bytes = stitch_vertical_png_tiles(
            40,
            50,
            &[(0, red_tile.as_slice()), (30, blue_tile.as_slice())],
        )
        .expect("stitch two vertical PNG tiles");

        let stitched = image::load_from_memory_with_format(&stitched_bytes, ImageFormat::Png)
            .expect("decode stitched PNG")
            .to_rgba8();

        assert_eq!(stitched.width(), 40);
        assert_eq!(stitched.height(), 50);
        assert_eq!(stitched.get_pixel(0, 0).0, [255, 0, 0, 255]);
        assert_eq!(stitched.get_pixel(20, 29).0, [255, 0, 0, 255]);
        assert_eq!(stitched.get_pixel(0, 30).0, [0, 0, 255, 255]);
        assert_eq!(stitched.get_pixel(39, 49).0, [0, 0, 255, 255]);

        // Verify boundary cropping when a tile slightly overflows target canvas
        let oversized_tile = encode_solid_png(44, 25, [0, 255, 0, 255]);
        let cropped_bytes = stitch_vertical_png_tiles(
            40,
            50,
            &[(0, red_tile.as_slice()), (30, oversized_tile.as_slice())],
        )
        .expect("stitch with oversized tile must crop cleanly");
        let cropped = image::load_from_memory_with_format(&cropped_bytes, ImageFormat::Png)
            .expect("decode cropped PNG")
            .to_rgba8();
        assert_eq!(cropped.width(), 40);
        assert_eq!(cropped.height(), 50);
        assert_eq!(cropped.get_pixel(39, 49).0, [0, 255, 0, 255]);

        let decoded = extract_cdp_base64_data(r#"{"data":"aGVsbG8="}"#)
            .expect("extract valid base64 CDP data");
        assert_eq!(decoded, b"hello");

        assert!(extract_cdp_base64_data(r#"{"other":"abc"}"#).is_err());
        assert!(extract_cdp_base64_data(r#"not-json"#).is_err());
    }
}
