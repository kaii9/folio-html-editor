use percent_encoding::{percent_decode_str, utf8_percent_encode, AsciiSet, CONTROLS};
use regex::Regex;
use serde::{Deserialize, Serialize};
use std::path::{Path, PathBuf};
use std::sync::OnceLock;
use url::Url;

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase", tag = "kind", content = "value")]
pub enum ResolvedLink {
    InPageAnchor(String),
    ExternalUrl(String),
    LocalFile(PathBuf),
    Invalid,
}

const FRAGMENT_ENCODE_SET: &AsciiSet = &CONTROLS.add(b' ').add(b'"').add(b'<').add(b'>').add(b'`');

fn explicit_scheme_regex() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| Regex::new(r"^[a-zA-Z][a-zA-Z0-9+.-]*:").expect("valid scheme regex"))
}

fn is_windows_drive_path(s: &str) -> bool {
    let bytes = s.as_bytes();
    bytes.len() >= 3
        && bytes[0].is_ascii_alphabetic()
        && bytes[1] == b':'
        && (bytes[2] == b'/' || bytes[2] == b'\\')
}

fn has_leading_slash_windows_drive(s: &str) -> bool {
    let bytes = s.as_bytes();
    bytes.len() >= 4
        && bytes[0] == b'/'
        && bytes[1].is_ascii_alphabetic()
        && bytes[2] == b':'
        && (bytes[3] == b'/' || bytes[3] == b'\\')
}

/// Pure lexical normalization supporting both POSIX `/...` and Windows `C:\...` / `C:/...` paths
/// without touching the filesystem or failing cross-platform like `Url::to_file_path()`.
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
            PathBuf::from(format!("{}/", drive))
        } else {
            PathBuf::from(format!("{}/{}", drive, stack.join("/")))
        }
    } else if let Some(rest) = raw.strip_prefix('/') {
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

fn parent_dir_string(doc_path: &Path) -> String {
    let doc_str = doc_path.to_string_lossy();
    if is_windows_drive_path(&doc_str) {
        if let Some(idx) = doc_str.rfind(['/', '\\']) {
            if idx <= 2 {
                return format!("{}/", &doc_str[..2]);
            }
            return doc_str[..idx].to_string();
        }
        return doc_str.into_owned();
    }
    doc_path
        .parent()
        .map(|p| p.to_string_lossy().into_owned())
        .unwrap_or_default()
}

fn resolve_relative_to_document(rel_path: &str, doc_path: &Path) -> PathBuf {
    let base_dir = parent_dir_string(doc_path);
    if base_dir.is_empty() {
        lexical_normalize_path(rel_path)
    } else if base_dir.ends_with('/') || base_dir.ends_with('\\') {
        lexical_normalize_path(&format!("{}{}", base_dir, rel_path))
    } else {
        lexical_normalize_path(&format!("{}/{}", base_dir, rel_path))
    }
}

fn strip_query_and_fragment(s: &str) -> &str {
    match s.find(['#', '?']) {
        Some(idx) => &s[..idx],
        None => s,
    }
}

fn minimal_url_encode(raw: &str) -> String {
    utf8_percent_encode(raw, FRAGMENT_ENCODE_SET).to_string()
}

pub struct LinkResolver;

impl LinkResolver {
    pub fn resolve(href: &str, document_path: Option<&Path>) -> ResolvedLink {
        // 1. Trim whitespace; empty -> Invalid
        let trimmed = href.trim();
        if trimmed.is_empty() {
            return ResolvedLink::Invalid;
        }

        // 2. In-page anchor "#..."
        if let Some(raw_anchor) = trimmed.strip_prefix('#') {
            let decoded = percent_decode_str(raw_anchor)
                .decode_utf8_lossy()
                .into_owned();
            if decoded.is_empty() {
                return ResolvedLink::Invalid;
            }
            return ResolvedLink::InPageAnchor(decoded);
        }

        // 3. Reject javascript: and data: (case-insensitive)
        let lowercased = trimmed.to_ascii_lowercase();
        if lowercased.starts_with("javascript:") || lowercased.starts_with("data:") {
            return ResolvedLink::Invalid;
        }

        // 4. Handle folio-doc:// (case-insensitive)
        if lowercased.starts_with("folio-doc://") {
            let parsed = Url::parse(trimmed)
                .or_else(|_| Url::parse(&minimal_url_encode(trimmed)));
            let Ok(url) = parsed else {
                return ResolvedLink::Invalid;
            };

            let raw_path = url.path().trim_start_matches('/');
            let decoded_path = percent_decode_str(raw_path)
                .decode_utf8_lossy()
                .into_owned();

            if decoded_path.is_empty() || decoded_path == "index.html" {
                if let Some(fragment) = url.fragment() {
                    if !fragment.is_empty() {
                        let decoded_frag = percent_decode_str(fragment)
                            .decode_utf8_lossy()
                            .into_owned();
                        if !decoded_frag.is_empty() {
                            return ResolvedLink::InPageAnchor(decoded_frag);
                        }
                    }
                }
                return ResolvedLink::Invalid;
            } else {
                let Some(doc_path) = document_path else {
                    return ResolvedLink::Invalid;
                };
                return ResolvedLink::LocalFile(resolve_relative_to_document(
                    &decoded_path,
                    doc_path,
                ));
            }
        }

        // 5. Handle file:// (case-insensitive) with cross-platform lexical normalization
        if lowercased.starts_with("file://") {
            let without_qf = strip_query_and_fragment(trimmed);
            let without_qf_lower = without_qf.to_ascii_lowercase();
            let raw_path = if without_qf_lower.starts_with("file://localhost") {
                &without_qf["file://localhost".len()..]
            } else {
                &without_qf["file://".len()..]
            };

            let mut decoded_path = percent_decode_str(raw_path)
                .decode_utf8_lossy()
                .into_owned();

            if has_leading_slash_windows_drive(&decoded_path) {
                decoded_path = decoded_path[1..].to_string();
            }

            if decoded_path.starts_with('/') || is_windows_drive_path(&decoded_path) {
                return ResolvedLink::LocalFile(lexical_normalize_path(&decoded_path));
            } else {
                return ResolvedLink::Invalid;
            }
        }

        // 6. Explicit external schemes (excluding Windows drive paths like C:\...)
        if !is_windows_drive_path(trimmed) && explicit_scheme_regex().is_match(trimmed) {
            if Url::parse(trimmed).is_ok() {
                return ResolvedLink::ExternalUrl(trimmed.to_string());
            }
            let encoded = minimal_url_encode(trimmed);
            if Url::parse(&encoded).is_ok() {
                return ResolvedLink::ExternalUrl(encoded);
            }
            return ResolvedLink::Invalid;
        }

        // 7. Local absolute or relative path
        let raw_path = strip_query_and_fragment(trimmed);
        let decoded = percent_decode_str(raw_path)
            .decode_utf8_lossy()
            .into_owned();
        if decoded.is_empty() {
            return ResolvedLink::Invalid;
        }

        if decoded.starts_with('/') || is_windows_drive_path(&decoded) {
            ResolvedLink::LocalFile(lexical_normalize_path(&decoded))
        } else if let Some(doc_path) = document_path {
            ResolvedLink::LocalFile(resolve_relative_to_document(&decoded, doc_path))
        } else {
            ResolvedLink::Invalid
        }
    }
}

#[cfg(test)]
mod tests {
    use super::{LinkResolver, ResolvedLink};
    use std::path::{Path, PathBuf};

    #[test]
    fn test_file_url_with_percent_encoded_chinese_markdown() {
        let input = "file:///Users/kai/Downloads/go_project/%E7%AE%80%E5%8E%86%E9%A1%B9%E7%9B%AE/codingJudge/docs/README.md";
        let resolved = LinkResolver::resolve(input, None);
        assert_eq!(
            resolved,
            ResolvedLink::LocalFile(PathBuf::from(
                "/Users/kai/Downloads/go_project/简历项目/codingJudge/docs/README.md"
            ))
        );
    }

    #[test]
    fn test_file_url_with_unencoded_chinese_and_spaces_and_fragment() {
        let input = "file:///Users/kai/Downloads/测试 目录/笔记.md#第1节";
        let resolved = LinkResolver::resolve(input, None);
        assert_eq!(
            resolved,
            ResolvedLink::LocalFile(PathBuf::from("/Users/kai/Downloads/测试 目录/笔记.md"))
        );
    }

    #[test]
    fn test_relative_markdown_and_parent_directory_links() {
        let document_path = Path::new("/Users/kai/Downloads/roadmap/index.html");

        let rel1 = "./docs/01-Go基础.md#intro";
        assert_eq!(
            LinkResolver::resolve(rel1, Some(document_path)),
            ResolvedLink::LocalFile(PathBuf::from(
                "/Users/kai/Downloads/roadmap/docs/01-Go基础.md"
            ))
        );

        let rel2 = "../notes/%E9%9D%A2%E8%AF%95.md";
        assert_eq!(
            LinkResolver::resolve(rel2, Some(document_path)),
            ResolvedLink::LocalFile(PathBuf::from("/Users/kai/Downloads/notes/面试.md"))
        );
    }

    #[test]
    fn test_folio_doc_scheme_relative_link_and_anchor() {
        let document_path = Path::new("/Users/kai/Downloads/roadmap/index.html");

        let link1 = "folio-doc://document/docs/README.md";
        assert_eq!(
            LinkResolver::resolve(link1, Some(document_path)),
            ResolvedLink::LocalFile(PathBuf::from("/Users/kai/Downloads/roadmap/docs/README.md"))
        );

        let link2 = "folio-doc://document/index.html#overview";
        assert_eq!(
            LinkResolver::resolve(link2, Some(document_path)),
            ResolvedLink::InPageAnchor("overview".to_string())
        );
    }

    #[test]
    fn test_in_page_anchor_external_and_security_schemes() {
        assert_eq!(
            LinkResolver::resolve("#overview", None),
            ResolvedLink::InPageAnchor("overview".to_string())
        );
        assert_eq!(
            LinkResolver::resolve("https://example.com/a?b=1", None),
            ResolvedLink::ExternalUrl("https://example.com/a?b=1".to_string())
        );
        assert_eq!(
            LinkResolver::resolve("mailto:test@example.com", None),
            ResolvedLink::ExternalUrl("mailto:test@example.com".to_string())
        );
        assert_eq!(
            LinkResolver::resolve("javascript:alert(1)", None),
            ResolvedLink::Invalid
        );
        assert_eq!(
            LinkResolver::resolve("data:text/html,<script>alert(1)</script>", None),
            ResolvedLink::Invalid
        );
        assert_eq!(LinkResolver::resolve("", None), ResolvedLink::Invalid);

        // Unsaved document (document_path: None) with relative path -> Invalid
        assert_eq!(
            LinkResolver::resolve("README.md", None),
            ResolvedLink::Invalid
        );

        // Absolute file:// still resolves to LocalFile
        assert_eq!(
            LinkResolver::resolve("file:///tmp/a.md", None),
            ResolvedLink::LocalFile(PathBuf::from("/tmp/a.md"))
        );
    }

    #[test]
    fn test_windows_drive_paths_and_file_urls() {
        let win_file_url = "file:///C:/Users/demo/%E7%AC%94%E8%AE%B0.md";
        assert_eq!(
            LinkResolver::resolve(win_file_url, None),
            ResolvedLink::LocalFile(PathBuf::from("C:/Users/demo/笔记.md"))
        );

        let win_doc_path = Path::new("C:\\docs\\index.html");
        assert_eq!(
            LinkResolver::resolve("../assets/a.png", Some(win_doc_path)),
            ResolvedLink::LocalFile(PathBuf::from("C:/assets/a.png"))
        );

        // Direct Windows drive path must not be mistaken for a URL scheme
        assert_eq!(
            LinkResolver::resolve("C:\\Users\\demo\\doc.html#top", None),
            ResolvedLink::LocalFile(PathBuf::from("C:/Users/demo/doc.html"))
        );
    }
}
