use crate::localization::FolioL10n;
use base64::Engine;
use percent_encoding::percent_decode_str;
use regex::Regex;
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use std::collections::HashSet;
use std::fmt;
use std::path::{Path, PathBuf};
use std::sync::OnceLock;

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

fn strip_query_and_fragment(s: &str) -> &str {
    match s.find(['#', '?']) {
        Some(idx) => &s[..idx],
        None => s,
    }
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

fn split_parent_and_filename(normalized: &str) -> (String, String) {
    if is_windows_drive_path(normalized) {
        if let Some(idx) = normalized.rfind(['/', '\\']) {
            let file = &normalized[idx + 1..];
            if idx <= 2 {
                return (format!("{}/", &normalized[..2]), file.to_string());
            }
            return (normalized[..idx].to_string(), file.to_string());
        }
        return (String::new(), normalized.to_string());
    }
    if let Some(idx) = normalized.rfind('/') {
        let file = &normalized[idx + 1..];
        if idx == 0 {
            return ("/".to_string(), file.to_string());
        }
        return (normalized[..idx].to_string(), file.to_string());
    }
    (String::new(), normalized.to_string())
}

fn join_parent_and_name(parent: &str, name: &str) -> PathBuf {
    if parent.is_empty() {
        PathBuf::from(name)
    } else if parent.ends_with('/') || parent.ends_with('\\') {
        PathBuf::from(format!("{parent}{name}"))
    } else {
        PathBuf::from(format!("{parent}/{name}"))
    }
}

fn extension_from_filename(filename: &str) -> &str {
    match filename.rsplit_once('.') {
        Some((_, ext)) => ext,
        None => "",
    }
}

fn is_newline_char(c: char) -> bool {
    matches!(c, '\n' | '\r' | '\u{0085}' | '\u{2028}' | '\u{2029}')
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum FileRenameError {
    EmptyName,
    InvalidCharacters,
    SameName,
    AlreadyExists(String),
}

impl FileRenameError {
    pub fn display_message(&self) -> String {
        match self {
            Self::EmptyName => FolioL10n::text("文件名不能为空", "Filename cannot be empty"),
            Self::InvalidCharacters => FolioL10n::text(
                "文件名不能包含 /、\\、: 或换行符",
                "Filename cannot contain /, \\, : or newlines",
            ),
            Self::SameName => FolioL10n::text(
                "新文件名与当前名称相同",
                "New filename is the same as current name",
            ),
            Self::AlreadyExists(name) => FolioL10n::text(
                &format!("同目录下已存在同名文件：{name}"),
                &format!("A file with the same name already exists in this folder: {name}"),
            ),
        }
    }
}

impl fmt::Display for FileRenameError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        f.write_str(&self.display_message())
    }
}

impl std::error::Error for FileRenameError {}

pub struct FileRenameHelper;

impl FileRenameHelper {
    /// 提取用于编辑框预填的文件名主干（仅大小写不敏感剥离末尾 `.html` / `.htm`）
    pub fn stem(filename: &str) -> String {
        let bytes = filename.as_bytes();
        if bytes.len() >= 5 && bytes[bytes.len() - 5..].eq_ignore_ascii_case(b".html") {
            return filename[..bytes.len() - 5].to_string();
        }
        if bytes.len() >= 4 && bytes[bytes.len() - 4..].eq_ignore_ascii_case(b".htm") {
            return filename[..bytes.len() - 4].to_string();
        }
        filename.to_string()
    }

    pub fn resolve_target_path<F>(
        current_path: &Path,
        proposed_input: &str,
        mut file_exists: F,
    ) -> Result<PathBuf, FileRenameError>
    where
        F: FnMut(&Path) -> bool,
    {
        let trimmed = proposed_input.trim();
        if trimmed.is_empty() {
            return Err(FileRenameError::EmptyName);
        }

        if trimmed == "."
            || trimmed == ".."
            || trimmed.chars().any(|c| {
                matches!(
                    c,
                    '/' | '\\'
                        | ':'
                        | '\0'
                        | '\r'
                        | '\n'
                        | '\u{0085}'
                        | '\u{2028}'
                        | '\u{2029}'
                        | '<'
                        | '>'
                        | '"'
                        | '|'
                        | '?'
                        | '*'
                )
            })
        {
            return Err(FileRenameError::InvalidCharacters);
        }

        let current_normalized = lexical_normalize_path(&current_path.to_string_lossy());
        let current_norm_str = current_normalized.to_string_lossy().into_owned();
        let (parent_dir, current_filename) = split_parent_and_filename(&current_norm_str);

        let trimmed_bytes = trimmed.as_bytes();
        let has_html_ext = (trimmed_bytes.len() >= 5
            && trimmed_bytes[trimmed_bytes.len() - 5..].eq_ignore_ascii_case(b".html"))
            || (trimmed_bytes.len() >= 4
                && trimmed_bytes[trimmed_bytes.len() - 4..].eq_ignore_ascii_case(b".htm"));

        let final_name = if has_html_ext {
            trimmed.to_string()
        } else {
            let current_ext = extension_from_filename(&current_filename);
            let ext = if current_ext.eq_ignore_ascii_case("htm") {
                ".htm"
            } else {
                ".html"
            };
            format!("{trimmed}{ext}")
        };

        let target_path = join_parent_and_name(&parent_dir, &final_name);
        let target_normalized = lexical_normalize_path(&target_path.to_string_lossy());
        let target_norm_str = target_normalized.to_string_lossy();

        if target_norm_str.as_ref() == current_norm_str.as_str() {
            return Err(FileRenameError::SameName);
        }

        let is_case_only = target_norm_str.to_lowercase() == current_norm_str.to_lowercase();
        if !is_case_only && file_exists(&target_path) {
            return Err(FileRenameError::AlreadyExists(final_name));
        }

        Ok(target_path)
    }

    pub fn resolve_target_path_fs(
        current_path: &Path,
        proposed_input: &str,
    ) -> Result<PathBuf, FileRenameError> {
        Self::resolve_target_path(current_path, proposed_input, |p| p.exists())
    }
}

pub struct DroppedFileFilter;

impl DroppedFileFilter {
    /// 从拖入的路径或 `file://` URL 列表中筛选出本地 `.html` / `.htm` 文件路径（忽略大小写，按词法标准化路径去重并保持顺序）
    pub fn extract_html_file_paths(inputs: &[impl AsRef<str>]) -> Vec<PathBuf> {
        let mut seen_paths = HashSet::new();
        let mut result = Vec::new();

        for input in inputs {
            let trimmed = input.as_ref().trim();
            if trimmed.is_empty() {
                continue;
            }

            let lower = trimmed.to_ascii_lowercase();
            let local_path_str = if lower.starts_with("file://") {
                let without_qf = strip_query_and_fragment(trimmed);
                let without_qf_lower = without_qf.to_ascii_lowercase();
                let raw_path = if without_qf_lower.starts_with("file://localhost") {
                    &without_qf["file://localhost".len()..]
                } else {
                    &without_qf["file://".len()..]
                };

                let mut decoded = percent_decode_str(raw_path).decode_utf8_lossy().into_owned();
                if has_leading_slash_windows_drive(&decoded) {
                    decoded = decoded[1..].to_string();
                }
                if !decoded.starts_with('/') && !is_windows_drive_path(&decoded) {
                    continue;
                }
                decoded
            } else if !is_windows_drive_path(trimmed) && explicit_scheme_regex().is_match(trimmed) {
                continue;
            } else {
                trimmed.to_string()
            };

            if local_path_str.ends_with('/') || local_path_str.ends_with('\\') {
                continue;
            }

            if Path::new(&local_path_str).is_dir() {
                continue;
            }

            let normalized = lexical_normalize_path(&local_path_str);
            if normalized.is_dir() {
                continue;
            }

            let norm_str = normalized.to_string_lossy().into_owned();
            let (_, filename) = split_parent_and_filename(&norm_str);
            let ext = extension_from_filename(&filename);
            if !ext.eq_ignore_ascii_case("html") && !ext.eq_ignore_ascii_case("htm") {
                continue;
            }

            if seen_paths.insert(norm_str) {
                result.push(normalized);
            }
        }

        result
    }

    pub fn contains_html_file(inputs: &[impl AsRef<str>]) -> bool {
        !Self::extract_html_file_paths(inputs).is_empty()
    }
}

pub struct ImageAssetHelper;

impl ImageAssetHelper {
    /// 根据文件扩展名返回标准图片 MIME 类型（png/jpg/jpeg/gif/svg/webp/avif，其余默认 image/png）
    pub fn mime_type_for_extension(ext: &str) -> &'static str {
        let clean = ext.trim().trim_start_matches('.').to_ascii_lowercase();
        match clean.as_str() {
            "png" => "image/png",
            "jpg" | "jpeg" => "image/jpeg",
            "gif" => "image/gif",
            "svg" => "image/svg+xml",
            "webp" => "image/webp",
            "avif" => "image/avif",
            _ => "image/png",
        }
    }

    /// 构造标准 Base64 Data URI：`data:<mimeType>;base64,<base64>`
    pub fn build_data_uri(mime_type: &str, data: &[u8]) -> String {
        let b64 = base64::engine::general_purpose::STANDARD.encode(data);
        format!("data:{mime_type};base64,{b64}")
    }

    /// 清理 Alt 文本：去除换行符与多余首尾空白，限制最长 200 个 Unicode 字符
    pub fn sanitize_alt_text(raw: &str) -> String {
        let stripped: String = raw.chars().filter(|&c| !is_newline_char(c)).collect();
        let trimmed = stripped.trim();
        trimmed.chars().take(200).collect()
    }

    /// 规范化图片宽度百分比（限制在 10..=100，返回如 "75%"）
    pub fn width_percentage_css(percent: i32) -> String {
        let clamped = percent.clamp(10, 100);
        format!("{clamped}%")
    }
}

pub struct ImageLinkDetector;

impl ImageLinkDetector {
    const VALID_EXTENSIONS: [&'static str; 8] =
        ["png", "jpg", "jpeg", "gif", "webp", "svg", "avif", "bmp"];

    /// 判断给定 URL / 路径是否指向常见图片资源
    pub fn is_image_url(raw_url: &str) -> bool {
        let trimmed = raw_url.trim();
        if trimmed.is_empty() {
            return false;
        }
        if trimmed
            .get(..11)
            .is_some_and(|prefix| prefix.eq_ignore_ascii_case("data:image/"))
        {
            return true;
        }

        let clean_path = strip_query_and_fragment(trimmed);
        let last_segment = clean_path
            .split(['/', '\\'])
            .filter(|s| !s.is_empty())
            .last()
            .unwrap_or(clean_path);
        let Some((_, ext)) = last_segment.rsplit_once('.') else {
            return false;
        };
        let lower_ext = ext.to_ascii_lowercase();
        Self::VALID_EXTENSIONS.contains(&lower_ext.as_str())
    }

    /// 为图片下载生成合法安全的文件名
    pub fn suggested_filename(src: &str, alt: Option<&str>) -> String {
        let trimmed_src = src.trim();
        let lower_src = trimmed_src.to_ascii_lowercase();

        if lower_src.starts_with("data:image/") {
            let ext = Self::extract_data_uri_extension(&lower_src).unwrap_or("png");
            if let Some(alt_text) = alt {
                let clean_alt = Self::sanitize_filename(alt_text);
                if !clean_alt.is_empty() {
                    if clean_alt
                        .to_ascii_lowercase()
                        .ends_with(&format!(".{ext}"))
                    {
                        return clean_alt;
                    } else {
                        return format!("{clean_alt}.{ext}");
                    }
                }
            }
            return format!("image.{ext}");
        }

        let clean_path = strip_query_and_fragment(trimmed_src);
        if let Some(last_component) = clean_path.split(['/', '\\']).filter(|s| !s.is_empty()).last()
        {
            let decoded = percent_decode_str(last_component)
                .decode_utf8_lossy()
                .into_owned();
            if let Some((_, ext_raw)) = decoded.rsplit_once('.') {
                let ext = ext_raw.to_ascii_lowercase();
                if Self::VALID_EXTENSIONS.contains(&ext.as_str()) {
                    let sanitized = Self::sanitize_filename(&decoded);
                    if !sanitized.is_empty()
                        && sanitized
                            .to_ascii_lowercase()
                            .ends_with(&format!(".{ext}"))
                    {
                        return sanitized;
                    }
                }
            }
        }

        if let Some(alt_text) = alt {
            let clean_alt = Self::sanitize_filename(alt_text);
            if !clean_alt.is_empty() {
                let lower_alt = clean_alt.to_ascii_lowercase();
                for valid_ext in Self::VALID_EXTENSIONS {
                    if lower_alt.ends_with(&format!(".{valid_ext}")) {
                        return clean_alt;
                    }
                }
                return format!("{clean_alt}.png");
            }
        }

        "image.png".to_string()
    }

    fn extract_data_uri_extension(lower_src: &str) -> Option<&'static str> {
        let after_prefix = lower_src.strip_prefix("data:image/")?;
        let end_idx = after_prefix.find([';', ',', '+'])?;
        let subtype = &after_prefix[..end_idx];
        if let Some(&found) = Self::VALID_EXTENSIONS.iter().find(|&&e| e == subtype) {
            return Some(found);
        }
        if subtype.contains("svg") {
            return Some("svg");
        }
        None
    }

    fn sanitize_filename(raw: &str) -> String {
        let filtered: String = raw
            .chars()
            .filter(|&ch| {
                !matches!(
                    ch,
                    '/' | '\\' | ':' | '\t' | '\0' | '\r' | '\n' | '\u{0085}' | '\u{2028}' | '\u{2029}'
                )
            })
            .collect();
        filtered.trim().trim_matches('.').trim().to_string()
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct FileContentFingerprint {
    pub size: usize,
    pub sha256_hex: String,
}

impl FileContentFingerprint {
    pub fn from_bytes(data: &[u8]) -> Self {
        let mut hasher = Sha256::new();
        hasher.update(data);
        let digest = hasher.finalize();
        let mut sha256_hex = String::with_capacity(64);
        for byte in digest {
            use std::fmt::Write;
            let _ = write!(&mut sha256_hex, "{byte:02x}");
        }
        Self {
            size: data.len(),
            sha256_hex,
        }
    }

    pub fn from_file(path: &Path) -> Option<Self> {
        let data = std::fs::read(path).ok()?;
        Some(Self::from_bytes(&data))
    }
}

#[cfg(test)]
mod tests {
    use super::{
        DroppedFileFilter, FileContentFingerprint, FileRenameError, FileRenameHelper,
        ImageAssetHelper, ImageLinkDetector,
    };
    use crate::localization::{AppLanguage, FolioL10n};
    use base64::Engine;
    use std::path::{Path, PathBuf};
    use uuid::Uuid;

    #[test]
    fn test_file_rename_stem_invalid_extension_conflict_and_case_only() {
        assert_eq!(FileRenameHelper::stem("document.html"), "document");
        assert_eq!(FileRenameHelper::stem("document.htm"), "document");
        assert_eq!(FileRenameHelper::stem("DOCUMENT.HTML"), "DOCUMENT");
        assert_eq!(FileRenameHelper::stem("DOCUMENT.HTM"), "DOCUMENT");
        assert_eq!(FileRenameHelper::stem("my.notes.html"), "my.notes");
        assert_eq!(FileRenameHelper::stem("readme.txt"), "readme.txt");
        assert_eq!(FileRenameHelper::stem("archive.html.bak"), "archive.html.bak");
        assert_eq!(FileRenameHelper::stem("noextension"), "noextension");
        assert_eq!(FileRenameHelper::stem("演示.HTML"), "演示");
        assert_eq!(FileRenameHelper::stem("演示"), "演示");

        let current_html = Path::new("/Users/test/Documents/article.html");
        let current_htm = Path::new("/Users/test/Documents/legacy.htm");

        assert_eq!(
            FileRenameHelper::resolve_target_path(current_html, "", |_| false),
            Err(FileRenameError::EmptyName)
        );
        assert_eq!(
            FileRenameHelper::resolve_target_path(current_html, "   \n\t  ", |_| false),
            Err(FileRenameError::EmptyName)
        );

        let invalid_inputs = [
            "foo/bar",
            "foo\\bar",
            "foo:bar",
            "foo\nbar",
            "foo\r\nbar",
            "foo\0bar",
            ".",
            "..",
            "bad<name",
            "bad>name",
            "bad\"name",
            "bad|name",
            "bad?name",
            "bad*name",
        ];
        for invalid in invalid_inputs {
            assert_eq!(
                FileRenameHelper::resolve_target_path(current_html, invalid, |_| false),
                Err(FileRenameError::InvalidCharacters),
                "expected InvalidCharacters for {invalid:?}"
            );
        }

        let res1 = FileRenameHelper::resolve_target_path(current_html, "new_article", |_| false)
            .expect("expected success with .html");
        assert_eq!(
            res1,
            PathBuf::from("/Users/test/Documents/new_article.html")
        );

        let res2 = FileRenameHelper::resolve_target_path(current_htm, "new_legacy", |_| false)
            .expect("expected success with .htm");
        assert_eq!(res2, PathBuf::from("/Users/test/Documents/new_legacy.htm"));

        let res3 = FileRenameHelper::resolve_target_path(current_html, "custom.htm", |_| false)
            .expect("expected success with custom .htm");
        assert_eq!(res3, PathBuf::from("/Users/test/Documents/custom.htm"));

        let report_path = Path::new("/Users/test/Documents/report.html");
        assert_eq!(
            FileRenameHelper::resolve_target_path(report_path, "report", |_| false),
            Err(FileRenameError::SameName)
        );
        assert_eq!(
            FileRenameHelper::resolve_target_path(report_path, "report.html", |_| false),
            Err(FileRenameError::SameName)
        );
        assert_eq!(
            FileRenameHelper::resolve_target_path(report_path, "  report.html  ", |_| false),
            Err(FileRenameError::SameName)
        );

        let conflict =
            FileRenameHelper::resolve_target_path(report_path, "existing_summary", |p| {
                p.file_name().and_then(|n| n.to_str()) == Some("existing_summary.html")
            });
        assert_eq!(
            conflict,
            Err(FileRenameError::AlreadyExists(
                "existing_summary.html".to_string()
            ))
        );

        let case_path = Path::new("/Users/test/Documents/mySummary.html");
        let case_only =
            FileRenameHelper::resolve_target_path(case_path, "Mysummary.html", |_| true)
                .expect("expected success for case-only rename");
        assert_eq!(
            case_only,
            PathBuf::from("/Users/test/Documents/Mysummary.html")
        );

        // Windows path handling tests
        let win_report = Path::new("C:\\docs\\report.html");
        assert_eq!(
            FileRenameHelper::resolve_target_path(win_report, "report", |_| false),
            Err(FileRenameError::SameName)
        );
        assert_eq!(
            FileRenameHelper::resolve_target_path(win_report, "Report.html", |_| true),
            Ok(PathBuf::from("C:/docs/Report.html"))
        );
        assert_eq!(
            FileRenameHelper::resolve_target_path(win_report, "next_draft", |_| false),
            Ok(PathBuf::from("C:/docs/next_draft.html"))
        );
        assert_eq!(
            FileRenameHelper::resolve_target_path(
                Path::new("C:\\docs\\sub\\..\\report.html"),
                "report",
                |_| false
            ),
            Err(FileRenameError::SameName)
        );

        FolioL10n::with_language(AppLanguage::English, || {
            assert_eq!(
                FileRenameError::EmptyName.display_message(),
                "Filename cannot be empty"
            );
            assert_eq!(
                FileRenameError::AlreadyExists("a.html".into()).display_message(),
                "A file with the same name already exists in this folder: a.html"
            );
        });
        FolioL10n::with_language(AppLanguage::SimplifiedChinese, || {
            assert_eq!(
                FileRenameError::EmptyName.display_message(),
                "文件名不能为空"
            );
        });
    }

    #[test]
    fn test_dropped_file_filter_filters_dedups_and_rejects_directories() {
        let html_inputs = [
            "/Users/test/index.html",
            "/Users/test/page.htm",
            "/Users/test/ARTICLE.HTML",
            "/Users/test/Doc.Htm",
            "/Users/test/Mixed.HtMl",
        ];
        let extracted = DroppedFileFilter::extract_html_file_paths(&html_inputs);
        assert_eq!(extracted.len(), 5);
        assert_eq!(
            extracted,
            html_inputs.iter().map(PathBuf::from).collect::<Vec<_>>()
        );
        assert!(DroppedFileFilter::contains_html_file(&html_inputs));

        // Real temporary directory named "folder.html"
        let temp_dir = std::env::temp_dir().join(format!("FolioDropTest_{}", Uuid::new_v4()));
        let html_named_dir = temp_dir.join("folder.html");
        std::fs::create_dir_all(&html_named_dir).expect("create temp dir");

        let non_html_inputs = [
            "https://example.com/test.html",
            "http://example.com/page.htm",
            "/Users/test/image.png",
            "/Users/test/photo.jpg",
            "/Users/test/document.pdf",
            "/Users/test/notes.txt",
            "/Users/test/README.md",
            "/Users/test/virtual_folder.html/",
            "C:\\Users\\test\\virtual_folder.html\\",
            html_named_dir.to_str().unwrap(),
        ];
        let extracted_non = DroppedFileFilter::extract_html_file_paths(&non_html_inputs);
        assert!(extracted_non.is_empty());
        assert!(!DroppedFileFilter::contains_html_file(&non_html_inputs));

        let _ = std::fs::remove_dir_all(&temp_dir);

        // Deduplication preserving order
        let dedup_inputs = [
            "/Users/test/first.html",
            "/Users/test/second.htm",
            "/Users/test/third.html",
            "/Users/test/first.html",
            "/Users/test/sub/../second.htm",
        ];
        let deduped = DroppedFileFilter::extract_html_file_paths(&dedup_inputs);
        assert_eq!(
            deduped,
            vec![
                PathBuf::from("/Users/test/first.html"),
                PathBuf::from("/Users/test/second.htm"),
                PathBuf::from("/Users/test/third.html"),
            ]
        );

        // Windows local paths & file:// URLs
        let win_inputs = [
            "file:///C:/Users/demo/%E7%AC%94%E8%AE%B0.html",
            "C:\\Users\\demo\\笔记.html",
            "C:\\Users\\demo\\notes.htm",
            "https://example.com/ignored.html",
        ];
        let win_extracted = DroppedFileFilter::extract_html_file_paths(&win_inputs);
        assert_eq!(
            win_extracted,
            vec![
                PathBuf::from("C:/Users/demo/笔记.html"),
                PathBuf::from("C:/Users/demo/notes.htm"),
            ]
        );

        let empty: [&str; 0] = [];
        assert!(DroppedFileFilter::extract_html_file_paths(&empty).is_empty());
        assert!(!DroppedFileFilter::contains_html_file(&empty));
    }

    #[test]
    fn test_image_asset_helper_mime_data_uri_alt_and_width() {
        assert_eq!(ImageAssetHelper::mime_type_for_extension("png"), "image/png");
        assert_eq!(ImageAssetHelper::mime_type_for_extension("PNG"), "image/png");
        assert_eq!(ImageAssetHelper::mime_type_for_extension(".png"), "image/png");

        assert_eq!(
            ImageAssetHelper::mime_type_for_extension("jpg"),
            "image/jpeg"
        );
        assert_eq!(
            ImageAssetHelper::mime_type_for_extension("jpeg"),
            "image/jpeg"
        );
        assert_eq!(
            ImageAssetHelper::mime_type_for_extension(".JPG"),
            "image/jpeg"
        );
        assert_eq!(
            ImageAssetHelper::mime_type_for_extension(".JPEG"),
            "image/jpeg"
        );

        assert_eq!(ImageAssetHelper::mime_type_for_extension("gif"), "image/gif");
        assert_eq!(ImageAssetHelper::mime_type_for_extension(".GIF"), "image/gif");

        assert_eq!(
            ImageAssetHelper::mime_type_for_extension("svg"),
            "image/svg+xml"
        );
        assert_eq!(
            ImageAssetHelper::mime_type_for_extension(".svg"),
            "image/svg+xml"
        );

        assert_eq!(
            ImageAssetHelper::mime_type_for_extension("webp"),
            "image/webp"
        );
        assert_eq!(
            ImageAssetHelper::mime_type_for_extension(".WEBP"),
            "image/webp"
        );

        assert_eq!(
            ImageAssetHelper::mime_type_for_extension("avif"),
            "image/avif"
        );
        assert_eq!(
            ImageAssetHelper::mime_type_for_extension(".avif"),
            "image/avif"
        );

        assert_eq!(ImageAssetHelper::mime_type_for_extension("bmp"), "image/png");
        assert_eq!(ImageAssetHelper::mime_type_for_extension(""), "image/png");
        assert_eq!(ImageAssetHelper::mime_type_for_extension("   "), "image/png");
        assert_eq!(
            ImageAssetHelper::mime_type_for_extension(".unknown"),
            "image/png"
        );

        let sample_bytes: [u8; 8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];
        let uri = ImageAssetHelper::build_data_uri("image/png", &sample_bytes);
        assert!(uri.starts_with("data:image/png;base64,"));
        let b64_part = uri.strip_prefix("data:image/png;base64,").unwrap();
        let decoded = base64::engine::general_purpose::STANDARD
            .decode(b64_part)
            .unwrap();
        assert_eq!(decoded, sample_bytes);

        let svg_bytes = b"<svg xmlns='http://www.w3.org/2000/svg'></svg>";
        let svg_uri = ImageAssetHelper::build_data_uri("image/svg+xml", svg_bytes);
        assert!(svg_uri.starts_with("data:image/svg+xml;base64,"));

        assert_eq!(
            ImageAssetHelper::sanitize_alt_text("   simple alt   "),
            "simple alt"
        );
        assert_eq!(
            ImageAssetHelper::sanitize_alt_text("Line1\nLine2"),
            "Line1Line2"
        );
        assert_eq!(
            ImageAssetHelper::sanitize_alt_text("Line1\r\nLine2\rLine3"),
            "Line1Line2Line3"
        );
        assert_eq!(ImageAssetHelper::sanitize_alt_text("   \n\r\n   "), "");

        let exactly_200 = "a".repeat(200);
        assert_eq!(ImageAssetHelper::sanitize_alt_text(&exactly_200), exactly_200);

        let over_200 = "中".repeat(250);
        let sanitized_over_200 = ImageAssetHelper::sanitize_alt_text(&over_200);
        assert_eq!(sanitized_over_200.chars().count(), 200);

        let combo = format!("{}\n\n{}", "c".repeat(100), "d".repeat(150));
        assert_eq!(
            ImageAssetHelper::sanitize_alt_text(&combo),
            format!("{}{}", "c".repeat(100), "d".repeat(100))
        );

        assert_eq!(ImageAssetHelper::width_percentage_css(-10), "10%");
        assert_eq!(ImageAssetHelper::width_percentage_css(0), "10%");
        assert_eq!(ImageAssetHelper::width_percentage_css(9), "10%");
        assert_eq!(ImageAssetHelper::width_percentage_css(10), "10%");
        assert_eq!(ImageAssetHelper::width_percentage_css(75), "75%");
        assert_eq!(ImageAssetHelper::width_percentage_css(100), "100%");
        assert_eq!(ImageAssetHelper::width_percentage_css(150), "100%");
    }

    #[test]
    fn test_image_link_detector_urls_and_sanitized_filenames() {
        assert!(ImageLinkDetector::is_image_url(
            "https://example.com/image.gif"
        ));
        assert!(ImageLinkDetector::is_image_url("/local/path/banner.webp"));
        assert!(ImageLinkDetector::is_image_url(
            "https://assets.example.com/photo.png?v=1&width=800"
        ));
        assert!(ImageLinkDetector::is_image_url(
            "assets/icons.svg#icon-user"
        ));
        assert!(ImageLinkDetector::is_image_url(
            "data:image/png;base64,iVBORw0KGgoAAAANSUhEUg=="
        ));
        assert!(ImageLinkDetector::is_image_url("pic.jpeg"));
        assert!(ImageLinkDetector::is_image_url("hero.avif"));
        assert!(ImageLinkDetector::is_image_url("graphic.bmp"));
        assert!(ImageLinkDetector::is_image_url("C:\\assets\\pic.png"));

        assert!(!ImageLinkDetector::is_image_url(
            "https://example.com/index.html"
        ));
        assert!(!ImageLinkDetector::is_image_url("docs/README.md"));
        assert!(!ImageLinkDetector::is_image_url(
            "https://example.com/blog/2026/how-to-code"
        ));
        assert!(!ImageLinkDetector::is_image_url(
            "https://example.com/download.zip?file=test"
        ));
        assert!(!ImageLinkDetector::is_image_url(""));
        assert!(!ImageLinkDetector::is_image_url("   "));

        assert_eq!(
            ImageLinkDetector::suggested_filename(
                "https://assets.zouht.com/img/blog/4399-04.gif",
                None
            ),
            "4399-04.gif"
        );
        assert_eq!(
            ImageLinkDetector::suggested_filename("assets/%E6%BC%94%E7%A4%BA.png?t=1", None),
            "演示.png"
        );
        assert_eq!(
            ImageLinkDetector::suggested_filename("/var/folders/k3/img.JPEG#preview", None),
            "img.JPEG"
        );
        assert_eq!(
            ImageLinkDetector::suggested_filename("C:\\images\\chart.webp", None),
            "chart.webp"
        );

        assert_eq!(
            ImageLinkDetector::suggested_filename(
                "data:image/webp;base64,AAA",
                Some("cat 命令演示")
            ),
            "cat 命令演示.webp"
        );
        assert_eq!(
            ImageLinkDetector::suggested_filename(
                "data:image/png;base64,iVBORw0KGgoAAAANSUhEUg==",
                None
            ),
            "image.png"
        );
        assert_eq!(
            ImageLinkDetector::suggested_filename(
                "data:image/png;base64,iVBORw0KGgoAAAANSUhEUg==",
                Some("   ")
            ),
            "image.png"
        );
        assert_eq!(
            ImageLinkDetector::suggested_filename(
                "data:image/svg+xml;base64,PHN2Zz48L3N2Zz4=",
                Some("架构图")
            ),
            "架构图.svg"
        );

        let sanitized1 = ImageLinkDetector::suggested_filename(
            "data:image/png;base64,AAA",
            Some("../../etc/pass:wd\nfile"),
        );
        assert!(!sanitized1.contains('/'));
        assert!(!sanitized1.contains('\\'));
        assert!(!sanitized1.contains(':'));
        assert!(!sanitized1.contains('\n'));
        assert!(!sanitized1.contains('\r'));
        assert!(!sanitized1.starts_with(".."));
        assert_eq!(sanitized1, "etcpasswdfile.png");

        let sanitized2 = ImageLinkDetector::suggested_filename(
            "https://example.com/api/unknown-format",
            Some("folder/sub:name\r\ntest"),
        );
        assert_eq!(sanitized2, "foldersubnametest.png");
    }

    #[test]
    fn test_file_content_fingerprint_consistency_and_change_detection() {
        let temp_dir = std::env::temp_dir().join(format!("FolioFingerprintTest_{}", Uuid::new_v4()));
        std::fs::create_dir_all(&temp_dir).expect("create temp dir");
        let test_file = temp_dir.join("doc.html");

        let content = "<html><body><p>Hello Folio</p></body></html>";
        std::fs::write(&test_file, content).expect("write initial");

        let fp1 = FileContentFingerprint::from_file(&test_file).expect("fp1");
        assert_eq!(fp1.size, content.len());
        assert_eq!(fp1.sha256_hex.len(), 64);
        assert_eq!(fp1, FileContentFingerprint::from_bytes(content.as_bytes()));

        // Overwrite with exact same bytes
        std::fs::write(&test_file, content).expect("overwrite");
        let fp2 = FileContentFingerprint::from_file(&test_file).expect("fp2");
        assert_eq!(fp1, fp2);

        // Modify 1 character
        let modified = "<html><body><p>Hello Folio!</p></body></html>";
        std::fs::write(&test_file, modified).expect("write modified");
        let fp3 = FileContentFingerprint::from_file(&test_file).expect("fp3");
        assert_eq!(fp3.sha256_hex.len(), 64);
        assert_ne!(fp1, fp3);

        // Non-existent file
        assert_eq!(
            FileContentFingerprint::from_file(&temp_dir.join("missing.html")),
            None
        );

        let _ = std::fs::remove_dir_all(&temp_dir);
    }
}
