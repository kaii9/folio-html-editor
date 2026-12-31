use base64::Engine;
use percent_encoding::percent_decode_str;
use regex::{NoExpand, Regex};
use serde::{Deserialize, Serialize};
use std::path::{Path, PathBuf};
use std::sync::OnceLock;

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SingleFileBundleReport {
    pub bundled_html: String,
    pub inlined_image_count: usize,
    pub inlined_css_count: usize,
    pub inlined_js_count: usize,
    pub skipped_remote_count: usize,
    pub missing_resources: Vec<String>,
}

enum PathKind {
    Skip,
    Remote,
    Local(String),
}

fn style_block_regex() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| {
        Regex::new(r"(?i)(<style\b[^>]*>)([\s\S]*?)(</style\s*>)").expect("valid style regex")
    })
}

fn link_tag_regex() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| Regex::new(r"(?i)<link\b([^>]*)>").expect("valid link regex"))
}

fn img_tag_regex() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| Regex::new(r"(?i)<img\b([^>]*)>").expect("valid img regex"))
}

fn script_tag_regex() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| {
        Regex::new(r"(?i)<script\b([^>]*)>([\s\S]*?)</script\s*>").expect("valid script regex")
    })
}

fn closing_script_regex() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| Regex::new(r"(?i)</script").expect("valid closing script regex"))
}

fn css_url_regex() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| {
        Regex::new(r#"(?i)\burl\(\s*(?:"([^"]*)"|'([^']*)'|([^\s'")]*))\s*\)"#)
            .expect("valid css url regex")
    })
}

fn attr_rel_regex() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| {
        Regex::new(r#"(?i)(?:^|\s)(rel\s*=\s*(?:'([^']*)'|"([^"]*)"|([^\s>]+)))"#)
            .expect("valid rel attr regex")
    })
}

fn attr_href_regex() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| {
        Regex::new(r#"(?i)(?:^|\s)(href\s*=\s*(?:'([^']*)'|"([^"]*)"|([^\s>]+)))"#)
            .expect("valid href attr regex")
    })
}

fn attr_src_regex() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| {
        Regex::new(r#"(?i)(?:^|\s)(src\s*=\s*(?:'([^']*)'|"([^"]*)"|([^\s>]+)))"#)
            .expect("valid src attr regex")
    })
}

fn extract_attribute(re: &Regex, tag: &str) -> Option<(String, usize, usize)> {
    let caps = re.captures(tag)?;
    let full_attr = caps.get(1)?;
    let value = caps
        .get(2)
        .or_else(|| caps.get(3))
        .or_else(|| caps.get(4))?;
    Some((
        value.as_str().to_string(),
        full_attr.start(),
        full_attr.end(),
    ))
}

fn strip_query_and_hash(path: &str) -> &str {
    match path.find(['?', '#']) {
        Some(idx) => &path[..idx],
        None => path,
    }
}

fn classify_path(raw_path: &str) -> PathKind {
    let trimmed = raw_path.trim();
    if trimmed.is_empty() {
        return PathKind::Skip;
    }

    let lower = trimmed.to_ascii_lowercase();
    if lower.starts_with("data:")
        || lower.starts_with("blob:")
        || lower.starts_with('#')
        || lower.starts_with("mailto:")
        || lower.starts_with("javascript:")
    {
        return PathKind::Skip;
    }

    if lower.starts_with("http://") || lower.starts_with("https://") || lower.starts_with("//") {
        return PathKind::Remote;
    }

    let cleaned = strip_query_and_hash(trimmed);
    if cleaned.is_empty() {
        return PathKind::Skip;
    }
    let decoded = percent_decode_str(cleaned).decode_utf8_lossy().into_owned();
    PathKind::Local(decoded)
}

fn is_windows_drive_path(s: &str) -> bool {
    let bytes = s.as_bytes();
    bytes.len() >= 3
        && bytes[0].is_ascii_alphabetic()
        && bytes[1] == b':'
        && (bytes[2] == b'/' || bytes[2] == b'\\')
}

fn lexical_normalize_path(raw: &str) -> PathBuf {
    if is_windows_drive_path(raw) {
        let drive = &raw[..2];
        let rest = &raw[2..];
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
            PathBuf::from(format!("{drive}/"))
        } else {
            PathBuf::from(format!("{drive}/{}", stack.join("/")))
        }
    } else if let Some(rest) = raw.strip_prefix('/') {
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
            PathBuf::from("/")
        } else {
            PathBuf::from(format!("/{}", stack.join("/")))
        }
    } else {
        let mut stack: Vec<&str> = Vec::new();
        for part in raw.split(['/', '\\']) {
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
        PathBuf::from(stack.join("/"))
    }
}

fn strip_windows_verbatim_prefix(path: &Path) -> PathBuf {
    let s = path.to_string_lossy();
    if let Some(rest) = s.strip_prefix(r"\\?\UNC\") {
        PathBuf::from(format!(r"\\{rest}"))
    } else if let Some(rest) = s.strip_prefix(r"\\?\") {
        PathBuf::from(rest)
    } else {
        path.to_path_buf()
    }
}

fn resolve_safe_asset_path(
    decoded_path: &str,
    target_dir: &Path,
    root_base_dir: &Path,
) -> Option<PathBuf> {
    if decoded_path.is_empty() || decoded_path.contains('\0') {
        return None;
    }

    let norm_root = lexical_normalize_path(&root_base_dir.to_string_lossy());
    let norm_target_dir = lexical_normalize_path(&target_dir.to_string_lossy());

    let norm_raw = if decoded_path.starts_with('/')
        || is_windows_drive_path(decoded_path)
        || decoded_path.starts_with("\\\\")
    {
        lexical_normalize_path(decoded_path)
    } else {
        let dir_str = norm_target_dir.to_string_lossy();
        let combined = if dir_str.is_empty() {
            decoded_path.to_string()
        } else if dir_str.ends_with('/') || dir_str.ends_with('\\') {
            format!("{dir_str}{decoded_path}")
        } else {
            format!("{dir_str}/{decoded_path}")
        };
        lexical_normalize_path(&combined)
    };

    if norm_root.exists() && norm_raw.exists() {
        let canon_root = strip_windows_verbatim_prefix(&std::fs::canonicalize(&norm_root).ok()?);
        let canon_resolved =
            strip_windows_verbatim_prefix(&std::fs::canonicalize(&norm_raw).ok()?);
        if !canon_resolved.starts_with(&canon_root) {
            return None;
        }
        return Some(norm_raw);
    }

    if !norm_raw.starts_with(&norm_root) {
        return None;
    }
    Some(norm_raw)
}

fn mime_type_for_path(path: &Path) -> &'static str {
    let ext = path
        .extension()
        .and_then(|e| e.to_str())
        .map(str::to_ascii_lowercase)
        .unwrap_or_default();
    match ext.as_str() {
        "png" => "image/png",
        "jpg" | "jpeg" => "image/jpeg",
        "gif" => "image/gif",
        "svg" => "image/svg+xml",
        "webp" => "image/webp",
        "avif" => "image/avif",
        "ico" => "image/x-icon",
        "woff" => "font/woff",
        "woff2" => "font/woff2",
        "ttf" => "font/ttf",
        "otf" => "font/otf",
        "css" => "text/css",
        "js" => "text/javascript",
        _ => "application/octet-stream",
    }
}

fn inline_css_urls(
    css: &str,
    css_dir: &Path,
    root_base_dir: &Path,
    inlined_image_count: &mut usize,
    missing_resources: &mut Vec<String>,
) -> String {
    let re = css_url_regex();
    let mut out = String::with_capacity(css.len());
    let mut last_end = 0;

    for caps in re.captures_iter(css) {
        let Some(whole) = caps.get(0) else { continue };
        let Some(url_match) = caps
            .get(1)
            .or_else(|| caps.get(2))
            .or_else(|| caps.get(3))
        else {
            continue;
        };
        let url_str = url_match.as_str();
        match classify_path(url_str) {
            PathKind::Skip | PathKind::Remote => {}
            PathKind::Local(decoded_path) => {
                let Some(file_path) =
                    resolve_safe_asset_path(&decoded_path, css_dir, root_base_dir)
                else {
                    missing_resources.push(url_str.to_string());
                    continue;
                };
                let Ok(data) = std::fs::read(&file_path) else {
                    missing_resources.push(url_str.to_string());
                    continue;
                };
                let mime = mime_type_for_path(&file_path);
                let b64 = base64::engine::general_purpose::STANDARD.encode(&data);
                let data_uri = format!("data:{mime};base64,{b64}");
                out.push_str(&css[last_end..whole.start()]);
                out.push_str(&format!("url(\"{data_uri}\")"));
                last_end = whole.end();
                *inlined_image_count += 1;
            }
        }
    }

    if last_end == 0 {
        css.to_string()
    } else {
        out.push_str(&css[last_end..]);
        out
    }
}

pub struct SingleFileBundler;

impl SingleFileBundler {
    pub fn bundle(html: &str, base_directory_path: Option<&Path>) -> SingleFileBundleReport {
        let Some(base_dir_raw) = base_directory_path else {
            return SingleFileBundleReport {
                bundled_html: html.to_string(),
                inlined_image_count: 0,
                inlined_css_count: 0,
                inlined_js_count: 0,
                skipped_remote_count: 0,
                missing_resources: Vec::new(),
            };
        };

        let base_dir = lexical_normalize_path(&base_dir_raw.to_string_lossy());
        let mut inlined_image_count = 0usize;
        let mut inlined_css_count = 0usize;
        let mut inlined_js_count = 0usize;
        let mut skipped_remote_count = 0usize;
        let mut missing_resources = Vec::new();

        let mut current_html = html.to_string();

        // 1. Process inline <style>...</style> blocks in original HTML
        {
            let re = style_block_regex();
            let mut out = String::with_capacity(current_html.len());
            let mut last_end = 0;
            for caps in re.captures_iter(&current_html) {
                let (Some(whole), Some(open_tag), Some(css_content), Some(close_tag)) =
                    (caps.get(0), caps.get(1), caps.get(2), caps.get(3))
                else {
                    continue;
                };
                let inlined = inline_css_urls(
                    css_content.as_str(),
                    &base_dir,
                    &base_dir,
                    &mut inlined_image_count,
                    &mut missing_resources,
                );
                if inlined != css_content.as_str() {
                    out.push_str(&current_html[last_end..whole.start()]);
                    out.push_str(open_tag.as_str());
                    out.push_str(&inlined);
                    out.push_str(close_tag.as_str());
                    last_end = whole.end();
                }
            }
            if last_end > 0 {
                out.push_str(&current_html[last_end..]);
                current_html = out;
            }
        }

        // 2. Process <link ...> stylesheet tags
        {
            let re = link_tag_regex();
            let mut out = String::with_capacity(current_html.len());
            let mut last_end = 0;
            for caps in re.captures_iter(&current_html) {
                let Some(whole) = caps.get(0) else { continue };
                let tag = whole.as_str();
                let Some((rel_val, _, _)) = extract_attribute(attr_rel_regex(), tag) else {
                    continue;
                };
                let trimmed_rel = rel_val.trim().to_ascii_lowercase();
                let is_stylesheet = trimmed_rel == "stylesheet"
                    || trimmed_rel.split_whitespace().any(|tok| tok == "stylesheet");
                if !is_stylesheet {
                    continue;
                }
                let Some((raw_href, _, _)) = extract_attribute(attr_href_regex(), tag) else {
                    continue;
                };
                match classify_path(&raw_href) {
                    PathKind::Skip => {}
                    PathKind::Remote => {
                        skipped_remote_count += 1;
                    }
                    PathKind::Local(decoded_path) => {
                        let Some(file_path) =
                            resolve_safe_asset_path(&decoded_path, &base_dir, &base_dir)
                        else {
                            missing_resources.push(raw_href);
                            continue;
                        };
                        let Ok(css_content) = std::fs::read_to_string(&file_path) else {
                            missing_resources.push(raw_href);
                            continue;
                        };
                        let css_dir = file_path.parent().unwrap_or(&base_dir);
                        let inlined_css = inline_css_urls(
                            &css_content,
                            css_dir,
                            &base_dir,
                            &mut inlined_image_count,
                            &mut missing_resources,
                        );
                        let safe_attr = raw_href.replace('"', "&quot;");
                        let style_tag =
                            format!("<style data-bundled-from=\"{safe_attr}\">\n{inlined_css}\n</style>");
                        out.push_str(&current_html[last_end..whole.start()]);
                        out.push_str(&style_tag);
                        last_end = whole.end();
                        inlined_css_count += 1;
                    }
                }
            }
            if last_end > 0 {
                out.push_str(&current_html[last_end..]);
                current_html = out;
            }
        }

        // 3. Process <img ...> tags
        {
            let re = img_tag_regex();
            let mut out = String::with_capacity(current_html.len());
            let mut last_end = 0;
            for caps in re.captures_iter(&current_html) {
                let Some(whole) = caps.get(0) else { continue };
                let tag = whole.as_str();
                let Some((raw_src, src_start, src_end)) = extract_attribute(attr_src_regex(), tag)
                else {
                    continue;
                };
                match classify_path(&raw_src) {
                    PathKind::Skip => {}
                    PathKind::Remote => {
                        skipped_remote_count += 1;
                    }
                    PathKind::Local(decoded_path) => {
                        let Some(file_path) =
                            resolve_safe_asset_path(&decoded_path, &base_dir, &base_dir)
                        else {
                            missing_resources.push(raw_src);
                            continue;
                        };
                        let Ok(data) = std::fs::read(&file_path) else {
                            missing_resources.push(raw_src);
                            continue;
                        };
                        let mime = mime_type_for_path(&file_path);
                        let b64 = base64::engine::general_purpose::STANDARD.encode(&data);
                        let data_uri = format!("data:{mime};base64,{b64}");
                        let new_tag = format!(
                            "{}src=\"{data_uri}\"{}",
                            &tag[..src_start],
                            &tag[src_end..]
                        );
                        out.push_str(&current_html[last_end..whole.start()]);
                        out.push_str(&new_tag);
                        last_end = whole.end();
                        inlined_image_count += 1;
                    }
                }
            }
            if last_end > 0 {
                out.push_str(&current_html[last_end..]);
                current_html = out;
            }
        }

        // 4. Process <script ...>...</script> tags
        {
            let re = script_tag_regex();
            let close_re = closing_script_regex();
            let mut out = String::with_capacity(current_html.len());
            let mut last_end = 0;
            for caps in re.captures_iter(&current_html) {
                let (Some(whole), Some(open_attrs)) = (caps.get(0), caps.get(1)) else {
                    continue;
                };
                let Some((raw_src, _, _)) =
                    extract_attribute(attr_src_regex(), open_attrs.as_str())
                else {
                    continue;
                };
                match classify_path(&raw_src) {
                    PathKind::Skip => {}
                    PathKind::Remote => {
                        skipped_remote_count += 1;
                    }
                    PathKind::Local(decoded_path) => {
                        let Some(file_path) =
                            resolve_safe_asset_path(&decoded_path, &base_dir, &base_dir)
                        else {
                            missing_resources.push(raw_src);
                            continue;
                        };
                        let Ok(js_content) = std::fs::read_to_string(&file_path) else {
                            missing_resources.push(raw_src);
                            continue;
                        };
                        let escaped_js =
                            close_re.replace_all(&js_content, NoExpand("<\\/script"));
                        let safe_attr = raw_src.replace('"', "&quot;");
                        let script_tag = format!(
                            "<script data-bundled-from=\"{safe_attr}\">\n{escaped_js}\n</script>"
                        );
                        out.push_str(&current_html[last_end..whole.start()]);
                        out.push_str(&script_tag);
                        last_end = whole.end();
                        inlined_js_count += 1;
                    }
                }
            }
            if last_end > 0 {
                out.push_str(&current_html[last_end..]);
                current_html = out;
            }
        }

        SingleFileBundleReport {
            bundled_html: current_html,
            inlined_image_count,
            inlined_css_count,
            inlined_js_count,
            skipped_remote_count,
            missing_resources,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::{resolve_safe_asset_path, strip_windows_verbatim_prefix, SingleFileBundler};
    use std::path::{Path, PathBuf};
    use uuid::Uuid;

    #[test]
    fn test_bundles_local_image_css_with_nested_url_and_js_into_single_file() {
        let temp_dir =
            std::env::temp_dir().join(format!("SingleFileBundlerTest-{}", Uuid::new_v4()));
        let styles_dir = temp_dir.join("styles");
        let assets_dir = temp_dir.join("assets");
        std::fs::create_dir_all(&styles_dir).expect("create styles dir");
        std::fs::create_dir_all(&assets_dir).expect("create assets dir");

        let dummy_png = [0x89u8, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];
        std::fs::write(temp_dir.join("图片.png"), dummy_png).expect("write image");
        std::fs::write(assets_dir.join("bg.png"), dummy_png).expect("write bg");

        let css_content = "body { background: url('../assets/bg.png'); color: #333; }";
        std::fs::write(styles_dir.join("main.css"), css_content).expect("write css");

        let js_content = "console.log('hello </script> world');";
        std::fs::write(temp_dir.join("app.js"), js_content).expect("write js");

        let original_html = r#"<!DOCTYPE html>
<html>
<head>
  <link rel="stylesheet" href="styles/main.css">
  <link rel="stylesheet" href="https://cdn.example.com/a.css">
</head>
<body>
  <img src="图片.png" alt="中文" class="photo" width="120">
  <img src="data:image/png;base64,AAAA" alt="inlined">
  <script src="app.js"></script>
</body>
</html>"#;

        let report = SingleFileBundler::bundle(original_html, Some(&temp_dir));

        let _ = std::fs::remove_dir_all(&temp_dir);

        assert_eq!(report.inlined_image_count, 2);
        assert_eq!(report.inlined_css_count, 1);
        assert_eq!(report.inlined_js_count, 1);
        assert_eq!(report.skipped_remote_count, 1);
        assert!(report.missing_resources.is_empty());

        assert!(report.bundled_html.contains("data:image/png;base64,"));
        assert!(report
            .bundled_html
            .contains("<style data-bundled-from=\"styles/main.css\">"));
        assert!(report
            .bundled_html
            .contains("<script data-bundled-from=\"app.js\">"));
        assert!(report.bundled_html.contains("<\\/script> world"));
        assert!(report.bundled_html.contains("https://cdn.example.com/a.css"));
        assert!(report.bundled_html.contains("alt=\"中文\""));
        assert!(report.bundled_html.contains("class=\"photo\""));
        assert!(report.bundled_html.contains("width=\"120\""));
        assert!(report.bundled_html.contains("data:image/png;base64,AAAA"));
    }

    #[test]
    fn test_records_missing_local_resources_without_crashing() {
        let temp_dir =
            std::env::temp_dir().join(format!("SingleFileBundlerTest-{}", Uuid::new_v4()));
        std::fs::create_dir_all(&temp_dir).expect("create temp dir");

        let original_html = r#"<!DOCTYPE html>
<html>
<head>
  <link rel="stylesheet" href="missing-styles.css">
</head>
<body>
  <img src="missing-image.png" alt="Missing">
  <script src="missing-script.js"></script>
</body>
</html>"#;

        let report = SingleFileBundler::bundle(original_html, Some(&temp_dir));

        let _ = std::fs::remove_dir_all(&temp_dir);

        assert_eq!(report.inlined_image_count, 0);
        assert_eq!(report.inlined_css_count, 0);
        assert_eq!(report.inlined_js_count, 0);
        assert!(report
            .missing_resources
            .contains(&"missing-styles.css".to_string()));
        assert!(report
            .missing_resources
            .contains(&"missing-image.png".to_string()));
        assert!(report
            .missing_resources
            .contains(&"missing-script.js".to_string()));

        assert!(report
            .bundled_html
            .contains("<link rel=\"stylesheet\" href=\"missing-styles.css\">"));
        assert!(report
            .bundled_html
            .contains("<img src=\"missing-image.png\" alt=\"Missing\">"));
        assert!(report
            .bundled_html
            .contains("<script src=\"missing-script.js\"></script>"));
    }

    #[test]
    fn test_rejects_parent_directory_traversal_outside_base_dir() {
        let temp_dir =
            std::env::temp_dir().join(format!("SingleFileBundlerTest-{}", Uuid::new_v4()));
        let base_dir = temp_dir.join("base");
        let sibling_dir = temp_dir.join("sibling");
        let prefix_sibling_dir = temp_dir.join("base-secret");
        std::fs::create_dir_all(&base_dir).expect("create base dir");
        std::fs::create_dir_all(&sibling_dir).expect("create sibling dir");
        std::fs::create_dir_all(&prefix_sibling_dir).expect("create prefix sibling dir");

        std::fs::write(sibling_dir.join("secret.png"), [1u8, 2, 3, 4]).expect("write secret png");
        std::fs::write(sibling_dir.join("secret.css"), "body { color: red; }")
            .expect("write secret css");
        std::fs::write(sibling_dir.join("secret.js"), "var secret = true;")
            .expect("write secret js");
        std::fs::write(prefix_sibling_dir.join("trap.png"), [9u8, 9]).expect("write trap png");

        let original_html = r#"<!DOCTYPE html>
<html>
<head>
  <link rel="stylesheet" href="../../etc/passwd">
  <link rel="stylesheet" href="../sibling/secret.css">
</head>
<body>
  <img src="../../etc/passwd" alt="passwd">
  <img src="../sibling/secret.png" alt="secret">
  <img src="../base-secret/trap.png" alt="trap">
  <script src="../sibling/secret.js"></script>
</body>
</html>"#;

        let report = SingleFileBundler::bundle(original_html, Some(&base_dir));

        let _ = std::fs::remove_dir_all(&temp_dir);

        assert_eq!(report.inlined_image_count, 0);
        assert_eq!(report.inlined_css_count, 0);
        assert_eq!(report.inlined_js_count, 0);
        assert!(report
            .missing_resources
            .contains(&"../../etc/passwd".to_string()));
        assert!(report
            .missing_resources
            .contains(&"../sibling/secret.css".to_string()));
        assert!(report
            .missing_resources
            .contains(&"../sibling/secret.png".to_string()));
        assert!(report
            .missing_resources
            .contains(&"../base-secret/trap.png".to_string()));
        assert!(report
            .missing_resources
            .contains(&"../sibling/secret.js".to_string()));

        assert!(!report.bundled_html.contains("body { color: red; }"));
        assert!(!report.bundled_html.contains("var secret = true;"));
        assert!(report
            .bundled_html
            .contains("<link rel=\"stylesheet\" href=\"../../etc/passwd\">"));
        assert!(report
            .bundled_html
            .contains("<link rel=\"stylesheet\" href=\"../sibling/secret.css\">"));
        assert!(report
            .bundled_html
            .contains("<img src=\"../../etc/passwd\" alt=\"passwd\">"));
        assert!(report
            .bundled_html
            .contains("<img src=\"../sibling/secret.png\" alt=\"secret\">"));
        assert!(report
            .bundled_html
            .contains("<script src=\"../sibling/secret.js\"></script>"));

        // Verify cross-platform Windows lexical boundary & verbatim prefix helper
        assert_eq!(
            resolve_safe_asset_path(
                "../docs-secret/a.png",
                Path::new("C:\\docs"),
                Path::new("C:\\docs")
            ),
            None
        );
        assert_eq!(
            resolve_safe_asset_path(
                "sub\\..\\assets\\a.png",
                Path::new("C:\\docs"),
                Path::new("C:\\docs")
            ),
            Some(PathBuf::from("C:/docs/assets/a.png"))
        );
        assert_eq!(
            strip_windows_verbatim_prefix(Path::new(r"\\?\C:\docs\a.png")),
            PathBuf::from(r"C:\docs\a.png")
        );
    }

    #[test]
    fn test_nil_base_directory_returns_original_html_unchanged() {
        let original_html = r#"<!DOCTYPE html>
<html>
<head>
  <link rel="stylesheet" href="styles.css">
  <link rel="stylesheet" href="https://cdn.example.com/app.css">
</head>
<body>
  <img src="avatar.png" alt="Avatar">
  <script src="main.js"></script>
</body>
</html>"#;

        let report = SingleFileBundler::bundle(original_html, None);

        assert_eq!(report.bundled_html, original_html);
        assert_eq!(report.inlined_image_count, 0);
        assert_eq!(report.inlined_css_count, 0);
        assert_eq!(report.inlined_js_count, 0);
        assert_eq!(report.skipped_remote_count, 0);
        assert!(report.missing_resources.is_empty());
    }

    #[test]
    fn test_inlines_style_block_relative_urls() {
        let temp_dir =
            std::env::temp_dir().join(format!("SingleFileBundlerTest-{}", Uuid::new_v4()));
        std::fs::create_dir_all(&temp_dir).expect("create temp dir");

        let dummy_png = [0x89u8, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];
        std::fs::write(temp_dir.join("banner.png"), dummy_png).expect("write banner");

        let original_html = r#"<!DOCTYPE html>
<html>
<head>
  <style>
    .banner { background-image: url("banner.png"); }
  </style>
</head>
<body>
  <div class="banner"></div>
</body>
</html>"#;

        let report = SingleFileBundler::bundle(original_html, Some(&temp_dir));

        let _ = std::fs::remove_dir_all(&temp_dir);

        assert_eq!(report.inlined_image_count, 1);
        assert_eq!(report.inlined_css_count, 0);
        assert!(report.missing_resources.is_empty());
        assert!(report.bundled_html.contains("data:image/png;base64,"));
    }
}
