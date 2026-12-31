use regex::Regex;
use serde::{Deserialize, Serialize};
use std::sync::OnceLock;

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct OutlineItem {
    pub id: String,
    pub level: usize,
    pub title: String,
    pub index: usize,
    pub raw_tag: String,
}

fn heading_open_regex() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| Regex::new(r"(?i)<h([1-4])(\b[^>]*)>").expect("valid heading_open regex"))
}

fn heading_close_regex(level: usize) -> &'static Regex {
    static RE1: OnceLock<Regex> = OnceLock::new();
    static RE2: OnceLock<Regex> = OnceLock::new();
    static RE3: OnceLock<Regex> = OnceLock::new();
    static RE4: OnceLock<Regex> = OnceLock::new();
    match level {
        1 => RE1.get_or_init(|| Regex::new(r"(?i)</h1\s*>").expect("valid h1 close regex")),
        2 => RE2.get_or_init(|| Regex::new(r"(?i)</h2\s*>").expect("valid h2 close regex")),
        3 => RE3.get_or_init(|| Regex::new(r"(?i)</h3\s*>").expect("valid h3 close regex")),
        _ => RE4.get_or_init(|| Regex::new(r"(?i)</h4\s*>").expect("valid h4 close regex")),
    }
}

fn id_attr_regex() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| Regex::new(r#"(?i)\bid=["']?([^"'\s>]+)["']?"#).expect("valid id_attr regex"))
}

fn html_tag_regex() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| Regex::new(r"<[^>]+>").expect("valid html_tag regex"))
}

fn whitespace_regex() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| Regex::new(r"\s+").expect("valid whitespace regex"))
}

struct MatchedHeading<'a> {
    full_start: usize,
    full_end: usize,
    level: usize,
    attributes: &'a str,
    inner_html: &'a str,
    raw_tag: &'a str,
}

pub struct OutlineExtractor;

impl OutlineExtractor {
    fn find_headings(html: &str) -> Vec<MatchedHeading<'_>> {
        let mut matches = Vec::new();
        let mut pos = 0usize;

        while pos < html.len() {
            let Some(caps) = heading_open_regex().captures(&html[pos..]) else {
                break;
            };
            let Some(open_full) = caps.get(0) else {
                break;
            };
            let abs_open_start = pos + open_full.start();
            let abs_open_end = pos + open_full.end();

            let level = caps
                .get(1)
                .and_then(|m| m.as_str().parse::<usize>().ok())
                .unwrap_or(1);
            let attributes = caps.get(2).map(|m| m.as_str()).unwrap_or("");

            if let Some(close_match) = heading_close_regex(level).find(&html[abs_open_end..]) {
                let abs_close_start = abs_open_end + close_match.start();
                let abs_close_end = abs_open_end + close_match.end();

                matches.push(MatchedHeading {
                    full_start: abs_open_start,
                    full_end: abs_close_end,
                    level,
                    attributes,
                    inner_html: &html[abs_open_end..abs_close_start],
                    raw_tag: &html[abs_open_start..abs_close_end],
                });

                pos = abs_close_end;
            } else {
                pos = abs_open_end;
            }
        }

        matches
    }

    /// Extracts H1-H4 headings from the given HTML string.
    pub fn extract(html: &str) -> Vec<OutlineItem> {
        let mut items = Vec::new();
        for (index, h) in Self::find_headings(html).into_iter().enumerate() {
            let id = Self::extract_id(h.attributes).unwrap_or_else(|| format!("folio-h-{}", index));
            let plain_title = Self::strip_html_and_decode(h.inner_html);

            items.push(OutlineItem {
                id,
                level: h.level,
                title: if plain_title.is_empty() {
                    "（无标题）".to_string()
                } else {
                    plain_title
                },
                index,
                raw_tag: h.raw_tag.to_string(),
            });
        }
        items
    }

    /// Ensures that all H1-H4 elements in the HTML possess an `id` attribute.
    /// If an element lacks an `id`, injects a stable `id="folio-h-N"`.
    pub fn ensure_heading_ids(html: &str) -> (String, Vec<OutlineItem>) {
        let headings = Self::find_headings(html);
        if headings.is_empty() {
            return (html.to_string(), Vec::new());
        }

        let mut result = String::with_capacity(html.len() + headings.len() * 16);
        let mut items = Vec::with_capacity(headings.len());
        let mut current_index = 0usize;

        for (index, h) in headings.into_iter().enumerate() {
            result.push_str(&html[current_index..h.full_start]);

            let plain_title = Self::strip_html_and_decode(h.inner_html);
            let (heading_id, updated_tag) = if let Some(existing_id) = Self::extract_id(h.attributes)
            {
                (existing_id, h.raw_tag.to_string())
            } else {
                let generated_id = format!("folio-h-{}", index);
                let tag = format!(
                    "<h{}{} id=\"{}\">{}</h{}>",
                    h.level, h.attributes, generated_id, h.inner_html, h.level
                );
                (generated_id, tag)
            };

            result.push_str(&updated_tag);

            items.push(OutlineItem {
                id: heading_id,
                level: h.level,
                title: if plain_title.is_empty() {
                    "（无标题）".to_string()
                } else {
                    plain_title
                },
                index,
                raw_tag: updated_tag,
            });

            current_index = h.full_end;
        }

        result.push_str(&html[current_index..]);
        (result, items)
    }

    fn extract_id(attributes: &str) -> Option<String> {
        id_attr_regex()
            .captures(attributes)
            .and_then(|caps| caps.get(1))
            .map(|m| m.as_str().to_string())
    }

    /// Strips HTML tags and unescapes basic HTML entities.
    pub fn strip_html_and_decode(html: &str) -> String {
        let stripped = html_tag_regex().replace_all(html, "");
        let mut text = stripped.into_owned();

        let entity_map = [
            ("&nbsp;", " "),
            ("&amp;", "&"),
            ("&lt;", "<"),
            ("&gt;", ">"),
            ("&quot;", "\""),
            ("&#39;", "'"),
            ("&apos;", "'"),
        ];
        for (entity, replacement) in entity_map {
            text = text.replace(entity, replacement);
        }

        let normalized = whitespace_regex().replace_all(&text, " ");
        normalized.trim().to_string()
    }
}

#[cfg(test)]
mod tests {
    use super::OutlineExtractor;

    #[test]
    fn test_extract_headings_with_existing_and_generated_ids() {
        let sample_html = r#"<header>
  <h1 id="custom-main-title">文档总览 <code>v2.0</code></h1>
</header>
<section>
  <h2>第一章：背景与目标</h2>
  <p>正文内容...</p>
  <h3>1.1 痛点分析 &amp; 核心诉求</h3>
  <h4>1.1.1 细节剖析</h4>
  <h5>五级标题（应被忽略）</h5>
</section>"#;

        let outline = OutlineExtractor::extract(sample_html);
        assert_eq!(outline.len(), 4);

        assert_eq!(outline[0].id, "custom-main-title");
        assert_eq!(outline[0].level, 1);
        assert_eq!(outline[0].title, "文档总览 v2.0");

        assert_eq!(outline[1].id, "folio-h-1");
        assert_eq!(outline[1].level, 2);
        assert_eq!(outline[1].title, "第一章：背景与目标");

        assert_eq!(outline[2].id, "folio-h-2");
        assert_eq!(outline[2].level, 3);
        assert_eq!(outline[2].title, "1.1 痛点分析 & 核心诉求");

        assert_eq!(outline[3].id, "folio-h-3");
        assert_eq!(outline[3].level, 4);
        assert_eq!(outline[3].title, "1.1.1 细节剖析");

        // Unclosed opening heading should be skipped without blocking subsequent headings
        let unclosed_html = "<h1>未闭合<h2>有效二级标题</h2>";
        let recovered = OutlineExtractor::extract(unclosed_html);
        assert_eq!(recovered.len(), 1);
        assert_eq!(recovered[0].level, 2);
        assert_eq!(recovered[0].title, "有效二级标题");
        assert_eq!(recovered[0].id, "folio-h-0");
    }

    #[test]
    fn test_ensure_heading_ids() {
        let html_without_ids = r#"<h1>主标题</h1>
<p>测试</p>
<h2 id="already-set">已有 ID 标题</h2>
<h2>缺少 ID 标题</h2>"#;

        let (updated_html, items) = OutlineExtractor::ensure_heading_ids(html_without_ids);
        assert!(updated_html.contains(r#"<h1 id="folio-h-0">主标题</h1>"#));
        assert!(updated_html.contains(r#"<h2 id="already-set">已有 ID 标题</h2>"#));
        assert!(updated_html.contains(r#"<h2 id="folio-h-2">缺少 ID 标题</h2>"#));
        assert_eq!(items.len(), 3);
        assert_eq!(items[0].id, "folio-h-0");
        assert_eq!(items[1].id, "already-set");
        assert_eq!(items[2].id, "folio-h-2");
    }
}
