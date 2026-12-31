use folio_core::{DocumentSecurityPolicy, HtmlDocumentModel, HtmlRoundTripper};
use http::{Response, StatusCode};
use percent_encoding::percent_decode_str;
use std::path::{Path, PathBuf};
use url::Url;

pub fn doc_entry_url(rev: u64) -> String {
    format!("folio-doc://localhost/index.html?rev={rev}")
}

pub fn is_doc_webview_origin(url_str: &str) -> bool {
    let Ok(parsed) = Url::parse(url_str.trim()) else {
        return false;
    };
    let scheme = parsed.scheme();
    if scheme.eq_ignore_ascii_case("folio-doc") {
        return matches!(parsed.host_str(), None | Some("") | Some("localhost"));
    }
    if scheme.eq_ignore_ascii_case("http") || scheme.eq_ignore_ascii_case("https") {
        return parsed
            .host_str()
            .is_some_and(|h| h.eq_ignore_ascii_case("folio-doc.localhost"));
    }
    false
}

#[derive(Debug, Clone)]
pub struct SchemeDocumentSnapshot {
    pub model: HtmlDocumentModel,
    pub current_body_html: String,
    pub file_path: Option<PathBuf>,
    pub is_visual_editing: bool,
    pub security_policy: DocumentSecurityPolicy,
}

fn text_response(status: StatusCode, message: &str) -> Response<Vec<u8>> {
    Response::builder()
        .status(status)
        .header("Content-Type", "text/plain; charset=utf-8")
        .header("X-Content-Type-Options", "nosniff")
        .body(message.as_bytes().to_vec())
        .expect("valid text response")
}

fn has_windows_drive_prefix(s: &str) -> bool {
    let trimmed = s.trim_start_matches(['/', '\\']);
    let bytes = trimmed.as_bytes();
    bytes.len() >= 2 && bytes[0].is_ascii_alphabetic() && bytes[1] == b':'
}

fn normalize_request_path(request_uri_path: &str) -> String {
    let trimmed = request_uri_path.trim();
    let lower = trimmed.to_ascii_lowercase();
    let raw_path = if lower.starts_with("folio-doc://")
        || lower.starts_with("http://")
        || lower.starts_with("https://")
    {
        if let Ok(parsed) = Url::parse(trimmed) {
            parsed.path().to_string()
        } else {
            trimmed.to_string()
        }
    } else {
        trimmed.to_string()
    };

    let without_qf = raw_path
        .split(['?', '#'])
        .next()
        .unwrap_or("");
    without_qf.trim_start_matches('/').to_string()
}

pub fn mime_type_for_extension(ext: &str) -> &'static str {
    match ext.trim().trim_start_matches('.').to_ascii_lowercase().as_str() {
        "html" | "htm" => "text/html; charset=utf-8",
        "css" => "text/css; charset=utf-8",
        "js" | "mjs" => "text/javascript; charset=utf-8",
        "png" => "image/png",
        "jpg" | "jpeg" => "image/jpeg",
        "gif" => "image/gif",
        "svg" => "image/svg+xml",
        "webp" => "image/webp",
        "avif" => "image/avif",
        "bmp" => "image/bmp",
        "ico" => "image/x-icon",
        "pdf" => "application/pdf",
        "json" => "application/json",
        "txt" => "text/plain; charset=utf-8",
        "woff" => "font/woff",
        "woff2" => "font/woff2",
        "ttf" => "font/ttf",
        "otf" => "font/otf",
        "mp4" => "video/mp4",
        "webm" => "video/webm",
        "ogg" => "audio/ogg",
        "mp3" => "audio/mpeg",
        "wav" => "audio/wav",
        "m4a" => "audio/mp4",
        _ => "application/octet-stream",
    }
}

pub fn build_folio_doc_response(
    request_uri_path: &str,
    snapshot: Option<&SchemeDocumentSnapshot>,
) -> Response<Vec<u8>> {
    let normalized = normalize_request_path(request_uri_path);

    if normalized.is_empty() || normalized == "index.html" {
        let Some(doc) = snapshot else {
            return text_response(StatusCode::NOT_FOUND, "Document not ready");
        };

        let mut render_model = doc.model.clone();
        render_model.body_inner_html = doc.current_body_html.clone();

        let html = if doc.is_visual_editing {
            render_model.script_placeholders.clear();
            HtmlRoundTripper::build_interactive_editable_html(&render_model)
        } else {
            HtmlRoundTripper::recompose(&render_model, &doc.current_body_html)
        };

        let mut builder = Response::builder()
            .status(StatusCode::OK)
            .header("Content-Type", "text/html; charset=utf-8")
            .header("Cache-Control", "no-store, no-cache, must-revalidate")
            .header("X-Content-Type-Options", "nosniff");

        if let Some(csp) = doc.security_policy.content_security_policy_header() {
            builder = builder.header("Content-Security-Policy", csp);
        }

        return builder
            .body(html.into_bytes())
            .expect("valid html response");
    }

    let Some(doc) = snapshot else {
        return text_response(StatusCode::NOT_FOUND, "Document not ready");
    };
    let Some(doc_file) = doc.file_path.as_deref() else {
        return text_response(
            StatusCode::NOT_FOUND,
            "Unsaved documents cannot load local resources via relative paths",
        );
    };

    if normalized.contains('\0') {
        return text_response(StatusCode::FORBIDDEN, "Access denied");
    }

    let Ok(decoded_cow) = percent_decode_str(&normalized).decode_utf8() else {
        return text_response(StatusCode::FORBIDDEN, "Access denied");
    };
    let decoded = decoded_cow.as_ref();

    if decoded.contains('\0')
        || decoded.starts_with('/')
        || decoded.starts_with('\\')
        || has_windows_drive_prefix(&normalized)
        || has_windows_drive_prefix(decoded)
    {
        return text_response(StatusCode::FORBIDDEN, "Access denied");
    }

    let mut segments: Vec<&str> = Vec::new();
    for part in decoded.split(['/', '\\']) {
        match part {
            "" | "." => {}
            ".." => {
                if segments.pop().is_none() {
                    return text_response(StatusCode::FORBIDDEN, "Access denied");
                }
            }
            other => {
                if has_windows_drive_prefix(other) {
                    return text_response(StatusCode::FORBIDDEN, "Access denied");
                }
                segments.push(other);
            }
        }
    }

    if segments.is_empty() {
        return text_response(StatusCode::FORBIDDEN, "Access denied");
    }

    let Some(base_dir) = doc_file.parent().filter(|p| !p.as_os_str().is_empty()) else {
        return text_response(StatusCode::NOT_FOUND, "Document directory not found");
    };
    let Ok(canon_base) = std::fs::canonicalize(base_dir) else {
        return text_response(StatusCode::NOT_FOUND, "Document directory not found");
    };

    let mut candidate_path = base_dir.to_path_buf();
    for seg in segments {
        candidate_path.push(seg);
    }

    let canon_target = match std::fs::canonicalize(&candidate_path) {
        Ok(p) => p,
        Err(_) => {
            if let Ok(meta) = std::fs::symlink_metadata(&candidate_path) {
                if meta.file_type().is_symlink() {
                    return text_response(StatusCode::FORBIDDEN, "Access denied");
                }
            }
            return text_response(StatusCode::NOT_FOUND, "File not found");
        }
    };

    if !canon_target.starts_with(&canon_base) || canon_target == canon_base {
        return text_response(StatusCode::FORBIDDEN, "Access denied");
    }

    if canon_target.is_dir() {
        return text_response(StatusCode::FORBIDDEN, "Access denied");
    }

    let ext = Path::new(&canon_target)
        .extension()
        .and_then(|e| e.to_str())
        .unwrap_or("");

    if !doc.security_policy.allows_external_network()
        && !DocumentSecurityPolicy::is_safe_relative_asset_extension(ext)
    {
        return text_response(
            StatusCode::FORBIDDEN,
            "Reading this file type as a subresource is blocked in security isolation mode",
        );
    }

    let Ok(bytes) = std::fs::read(&canon_target) else {
        return text_response(StatusCode::NOT_FOUND, "File not found");
    };

    let content_type = mime_type_for_extension(ext);
    Response::builder()
        .status(StatusCode::OK)
        .header("Content-Type", content_type)
        .header("X-Content-Type-Options", "nosniff")
        .header("Content-Length", bytes.len())
        .body(bytes)
        .expect("valid asset response")
}

#[cfg(test)]
mod tests {
    use super::{
        build_folio_doc_response, doc_entry_url, is_doc_webview_origin, SchemeDocumentSnapshot,
    };
    use folio_core::{DocumentSecurityPolicy, HtmlRoundTripper};
    use http::StatusCode;
    use serde_json::Value;
    use std::path::PathBuf;
    use uuid::Uuid;

    fn sample_snapshot(
        file_path: Option<PathBuf>,
        is_visual_editing: bool,
        security_policy: DocumentSecurityPolicy,
    ) -> SchemeDocumentSnapshot {
        let html = "<!DOCTYPE html><html><head><title>Doc</title></head><body><p>Hello Folio</p></body></html>";
        let model = HtmlRoundTripper::decompose(html);
        let current_body_html = model.body_inner_html.clone();
        SchemeDocumentSnapshot {
            model,
            current_body_html,
            file_path,
            is_visual_editing,
            security_policy,
        }
    }

    #[test]
    fn test_index_html_read_and_edit_csp_headers() {
        assert_eq!(doc_entry_url(3), "folio-doc://localhost/index.html?rev=3");

        let not_ready = build_folio_doc_response("/index.html", None);
        assert_eq!(not_ready.status(), StatusCode::NOT_FOUND);

        let isolated_read = sample_snapshot(None, false, DocumentSecurityPolicy::Isolated);
        for req_path in ["/index.html", "/", "/index.html?rev=1#top"] {
            let resp = build_folio_doc_response(req_path, Some(&isolated_read));
            assert_eq!(resp.status(), StatusCode::OK);

            let csp = resp
                .headers()
                .get("Content-Security-Policy")
                .and_then(|v| v.to_str().ok())
                .expect("isolated response must include CSP");
            assert!(csp.contains("script-src 'none'"));

            let nosniff = resp
                .headers()
                .get("X-Content-Type-Options")
                .and_then(|v| v.to_str().ok());
            assert_eq!(nosniff, Some("nosniff"));

            let cache_control = resp
                .headers()
                .get("Cache-Control")
                .and_then(|v| v.to_str().ok())
                .expect("must have Cache-Control");
            assert!(cache_control.contains("no-store"));

            let body_str = String::from_utf8(resp.body().clone()).unwrap();
            assert!(!body_str.contains(r#"<meta name="folio-mode" content="edit">"#));
            assert!(body_str.contains("<p>Hello Folio</p>"));
        }

        let trusted_edit = sample_snapshot(None, true, DocumentSecurityPolicy::Trusted);
        let edit_resp = build_folio_doc_response("/index.html?rev=2", Some(&trusted_edit));
        assert_eq!(edit_resp.status(), StatusCode::OK);
        assert!(edit_resp.headers().get("Content-Security-Policy").is_none());

        let edit_html = String::from_utf8(edit_resp.body().clone()).unwrap();
        assert!(edit_html.contains(r#"<meta name="folio-mode" content="edit">"#));
        assert!(edit_html.contains("<p>Hello Folio</p>"));
    }

    #[test]
    fn test_relative_asset_traversal_blocked_and_safe_asset_served() {
        let root = std::env::temp_dir().join(format!("folio_scheme_test_{}", Uuid::new_v4()));
        let doc_dir = root.join("docs");
        let assets_dir = doc_dir.join("assets");
        std::fs::create_dir_all(&assets_dir).expect("create docs/assets");

        let secret_file = root.join("secret.txt");
        std::fs::write(&secret_file, b"TOP_SECRET").expect("write secret");
        std::fs::write(root.join("outside.png"), b"OUTSIDE").expect("write outside png");
        let doc_file = doc_dir.join("summary.html");
        std::fs::write(&doc_file, b"<html><body></body></html>").expect("write doc");

        let png_bytes = b"\x89PNG\r\n\x1a\nfake_png";
        std::fs::write(assets_dir.join("photo.png"), png_bytes).expect("write photo.png");
        std::fs::write(doc_dir.join("run.bat"), b"@echo off").expect("write run.bat");
        std::fs::write(doc_dir.join("app.exe"), b"MZ").expect("write app.exe");

        // Unsaved document cannot load relative resources
        let unsaved = sample_snapshot(None, false, DocumentSecurityPolicy::Trusted);
        let unsaved_resp = build_folio_doc_response("/assets/photo.png", Some(&unsaved));
        assert_eq!(unsaved_resp.status(), StatusCode::NOT_FOUND);

        // Traversal and absolute/drive paths blocked in Isolated mode
        let isolated = sample_snapshot(
            Some(doc_file.clone()),
            false,
            DocumentSecurityPolicy::Isolated,
        );
        for blocked in [
            "/../secret.txt",
            "../secret.txt",
            "/%2e%2e/secret.txt",
            "%2e%2e/secret.txt",
            "/C:/Windows/win.ini",
            r"..\outside.png",
            r"/..\outside.png",
        ] {
            let resp = build_folio_doc_response(blocked, Some(&isolated));
            assert_eq!(
                resp.status(),
                StatusCode::FORBIDDEN,
                "expected 403 for traversal path {blocked:?}"
            );
        }

        // Unsafe extensions blocked under Isolated
        for unsafe_asset in ["/app.exe", "/run.bat"] {
            let resp = build_folio_doc_response(unsafe_asset, Some(&isolated));
            assert_eq!(
                resp.status(),
                StatusCode::FORBIDDEN,
                "expected 403 for unsafe extension {unsafe_asset:?}"
            );
        }

        // Safe relative asset served with 200 and accurate Content-Type
        let ok_resp = build_folio_doc_response("/assets/photo.png?v=1", Some(&isolated));
        assert_eq!(ok_resp.status(), StatusCode::OK);
        assert_eq!(
            ok_resp
                .headers()
                .get("Content-Type")
                .and_then(|v| v.to_str().ok()),
            Some("image/png")
        );
        assert_eq!(
            ok_resp
                .headers()
                .get("X-Content-Type-Options")
                .and_then(|v| v.to_str().ok()),
            Some("nosniff")
        );
        assert_eq!(ok_resp.body().as_slice(), png_bytes);

        let _ = std::fs::remove_dir_all(&root);
    }

    #[test]
    fn test_doc_origin_validation() {
        assert!(is_doc_webview_origin("folio-doc://localhost/index.html"));
        assert!(is_doc_webview_origin("http://folio-doc.localhost/index.html"));
        assert!(is_doc_webview_origin("https://folio-doc.localhost/a.png"));
        assert!(!is_doc_webview_origin("https://evil.com"));
        assert!(!is_doc_webview_origin("http://folio-doc.localhost.evil.com"));
        assert!(!is_doc_webview_origin("folio-doc://evil.com/index.html"));
    }

    #[test]
    fn test_capabilities_acl_restricts_to_ui_webviews() {
        let cap_path = PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("capabilities/default.json");
        let raw = std::fs::read_to_string(&cap_path).expect("read capabilities/default.json");
        let val: Value = serde_json::from_str(&raw).expect("parse capabilities/default.json");
        let obj = val.as_object().expect("capabilities root must be object");

        assert!(
            !obj.contains_key("windows"),
            "capabilities must not contain windows key"
        );
        let webviews = obj
            .get("webviews")
            .and_then(Value::as_array)
            .expect("capabilities must contain webviews array");
        let strs: Vec<&str> = webviews.iter().filter_map(Value::as_str).collect();
        assert_eq!(strs, vec!["ui-*"]);
        assert!(!strs.iter().any(|s| s.starts_with("doc-")));
    }
}
