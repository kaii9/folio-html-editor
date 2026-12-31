use regex::Regex;
use serde::{Deserialize, Serialize};
use std::sync::OnceLock;

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ReadingAnnotation {
    pub id: String,
    pub index: usize,
    pub text: String,
    pub note: Option<String>,
    pub color: String,
}

fn non_visible_regex() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| {
        Regex::new(
            r"(?i)<!--[\s\S]*?-->|<script\b[^>]*>(?:[\s\S]*?</script>)?|<style\b[^>]*>(?:[\s\S]*?</style>)?|<template\b[^>]*>(?:[\s\S]*?</template>)?|<[^>]+>",
        )
        .expect("valid non_visible regex")
    })
}

fn mark_regex() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| {
        Regex::new(r"(?i)<mark\b([^>]*)>([\s\S]*?)</mark\s*>").expect("valid mark regex")
    })
}

fn note_attr_extract_regex() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| {
        Regex::new(r#"(?i)data-note\s*=\s*(?:"([^"]*)"|'([^']*)')"#)
            .expect("valid note_attr_extract regex")
    })
}

fn note_attr_replace_regex() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| {
        Regex::new(r#"(?i)\s*data-note\s*=\s*(?:"[^"]*"|'[^']*')"#)
            .expect("valid note_attr_replace regex")
    })
}

fn color_attr_regex() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| Regex::new(r#"(?i)background:\s*([^;"']+)"#).expect("valid color_attr regex"))
}

fn html_tag_regex() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| Regex::new(r"<[^>]+>").expect("valid html_tag regex"))
}

pub struct HTMLHighlightPatcher;

impl HTMLHighlightPatcher {
    pub const DEFAULT_COLOR: &'static str = "rgba(250, 204, 21, 0.35)";

    pub fn apply_highlight(body_html: &str, selected_text: &str) -> Option<String> {
        Self::apply_highlight_with_options(
            body_html,
            selected_text,
            "",
            "",
            Self::DEFAULT_COLOR,
            None,
        )
    }

    pub fn apply_highlight_with_options(
        body_html: &str,
        selected_text: &str,
        context_before: &str,
        context_after: &str,
        color: &str,
        note: Option<&str>,
    ) -> Option<String> {
        if selected_text.is_empty() || selected_text.trim().is_empty() {
            return None;
        }

        // 1 & 2. 扫描出所有不可见区域并计算纯文本可见区间
        let mut visible_ranges: Vec<(usize, usize)> = Vec::new();
        let mut current_index = 0usize;

        for m in non_visible_regex().find_iter(body_html) {
            if current_index < m.start() {
                visible_ranges.push((current_index, m.start()));
            }
            if m.end() > current_index {
                current_index = m.end();
            }
        }
        if current_index < body_html.len() {
            visible_ranges.push((current_index, body_html.len()));
        }

        // 3. 在纯文本可见区间内查找所有匹配 selected_text 的候选位置
        let mut candidate_ranges: Vec<(usize, usize)> = Vec::new();
        for (v_start, v_end) in visible_ranges {
            let slice = &body_html[v_start..v_end];
            for (rel_start, _) in slice.match_indices(selected_text) {
                let abs_start = v_start + rel_start;
                let abs_end = abs_start + selected_text.len();
                candidate_ranges.push((abs_start, abs_end));
            }
        }

        if candidate_ranges.is_empty() {
            return None;
        }

        // 4. 根据 context_before / context_after 对候选打分
        let mut best_range = candidate_ranges[0];
        let mut highest_score: isize = -1;

        for &(cand_start, cand_end) in &candidate_ranges {
            let actual_before =
                Self::extract_surrounding_plain_text_before(body_html, cand_start, 24);
            let actual_after =
                Self::extract_surrounding_plain_text_after(body_html, cand_end, 24);

            let score = (Self::common_suffix_chars(&actual_before, context_before)
                + Self::common_prefix_chars(&actual_after, context_after)) as isize;
            if score > highest_score {
                highest_score = score;
                best_range = (cand_start, cand_end);
            }
        }

        // 5. 替换最佳匹配项为 <mark ...>selected_text</mark>
        let trimmed_note = note.map(|n| n.trim()).filter(|n| !n.is_empty());
        let mark_tag = if let Some(trimmed) = trimmed_note {
            let escaped_note = Self::escape_html_attribute(trimmed);
            format!(
                "<mark style=\"background: {}; border-radius: 3px; padding: 0 2px;\" data-note=\"{}\">{}</mark>",
                color, escaped_note, selected_text
            )
        } else {
            format!(
                "<mark style=\"background: {}; border-radius: 3px; padding: 0 2px;\">{}</mark>",
                color, selected_text
            )
        };

        let mut result = String::with_capacity(body_html.len() + mark_tag.len());
        result.push_str(&body_html[..best_range.0]);
        result.push_str(&mark_tag);
        result.push_str(&body_html[best_range.1..]);
        Some(result)
    }

    pub fn remove_highlight_by_context(
        body_html: &str,
        selected_text: &str,
        context_before: &str,
        context_after: &str,
    ) -> Option<String> {
        if selected_text.is_empty() || selected_text.trim().is_empty() {
            return None;
        }

        struct Candidate<'a> {
            full_start: usize,
            full_end: usize,
            inner_text: &'a str,
            score: usize,
        }

        let mut candidates: Vec<Candidate<'_>> = Vec::new();

        for caps in mark_regex().captures_iter(body_html) {
            let Some(full_match) = caps.get(0) else {
                continue;
            };
            let Some(inner_match) = caps.get(2) else {
                continue;
            };

            let inner_text = inner_match.as_str();
            if inner_text != selected_text {
                continue;
            }

            let actual_before =
                Self::extract_surrounding_plain_text_before(body_html, full_match.start(), 24);
            let actual_after =
                Self::extract_surrounding_plain_text_after(body_html, full_match.end(), 24);

            let score = Self::common_suffix_chars(&actual_before, context_before)
                + Self::common_prefix_chars(&actual_after, context_after);

            candidates.push(Candidate {
                full_start: full_match.start(),
                full_end: full_match.end(),
                inner_text,
                score,
            });
        }

        let mut best_candidate = candidates.first()?;
        for candidate in candidates.iter().skip(1) {
            if candidate.score > best_candidate.score {
                best_candidate = candidate;
            }
        }

        let mut result = String::with_capacity(body_html.len());
        result.push_str(&body_html[..best_candidate.full_start]);
        result.push_str(best_candidate.inner_text);
        result.push_str(&body_html[best_candidate.full_end..]);
        Some(result)
    }

    pub fn extract_annotations(body_html: &str) -> Vec<ReadingAnnotation> {
        let mut annotations = Vec::new();

        for (index, caps) in mark_regex().captures_iter(body_html).enumerate() {
            let Some(attrs_match) = caps.get(1) else {
                continue;
            };
            let Some(inner_match) = caps.get(2) else {
                continue;
            };

            let attrs = attrs_match.as_str();
            let inner_html = inner_match.as_str();
            let text = Self::strip_html_tags(inner_html).trim().to_string();

            let mut note: Option<String> = None;
            if let Some(note_caps) = note_attr_extract_regex().captures(attrs) {
                if let Some(val_match) = note_caps.get(1).or_else(|| note_caps.get(2)) {
                    let unescaped = Self::unescape_html_attribute(val_match.as_str());
                    if !unescaped.trim().is_empty() {
                        note = Some(unescaped);
                    }
                }
            }

            let mut color = Self::DEFAULT_COLOR.to_string();
            if let Some(color_caps) = color_attr_regex().captures(attrs) {
                if let Some(color_match) = color_caps.get(1) {
                    let matched_color = color_match.as_str().trim();
                    if !matched_color.is_empty() {
                        color = matched_color.to_string();
                    }
                }
            }

            annotations.push(ReadingAnnotation {
                id: format!("ann-{}", index),
                index,
                text,
                note,
                color,
            });
        }

        annotations
    }

    pub fn update_highlight_note(
        body_html: &str,
        target_index: usize,
        note: Option<&str>,
    ) -> Option<String> {
        let caps = mark_regex().captures_iter(body_html).nth(target_index)?;
        let full_match = caps.get(0)?;
        let attrs_match = caps.get(1)?;
        let inner_match = caps.get(2)?;

        let mut attrs = attrs_match.as_str().to_string();
        let trimmed_note = note.map(|n| n.trim()).filter(|n| !n.is_empty());

        if let Some(trimmed) = trimmed_note {
            let escaped_note = Self::escape_html_attribute(trimmed);
            let new_attr_string = format!(" data-note=\"{}\"", escaped_note);
            if let Some(existing_match) = note_attr_replace_regex().find(&attrs) {
                attrs.replace_range(existing_match.start()..existing_match.end(), &new_attr_string);
            } else {
                attrs.push_str(&new_attr_string);
            }
        } else {
            attrs = note_attr_replace_regex().replace_all(&attrs, "").into_owned();
        }

        let new_open_tag = format!("<mark{}>", attrs);
        let mut result = String::with_capacity(body_html.len() + new_open_tag.len());
        result.push_str(&body_html[..full_match.start()]);
        result.push_str(&new_open_tag);
        result.push_str(&body_html[inner_match.start()..]);
        Some(result)
    }

    pub fn remove_highlight_at(body_html: &str, target_index: usize) -> Option<String> {
        let caps = mark_regex().captures_iter(body_html).nth(target_index)?;
        let full_match = caps.get(0)?;
        let inner_match = caps.get(2)?;

        let mut result = String::with_capacity(body_html.len());
        result.push_str(&body_html[..full_match.start()]);
        result.push_str(inner_match.as_str());
        result.push_str(&body_html[full_match.end()..]);
        Some(result)
    }

    fn escape_html_attribute(s: &str) -> String {
        s.replace('&', "&amp;")
            .replace('"', "&quot;")
            .replace('<', "&lt;")
            .replace('>', "&gt;")
    }

    fn unescape_html_attribute(s: &str) -> String {
        s.replace("&quot;", "\"")
            .replace("&lt;", "<")
            .replace("&gt;", ">")
            .replace("&amp;", "&")
    }

    fn extract_surrounding_plain_text_before(html: &str, index: usize, limit: usize) -> String {
        if limit == 0 || index == 0 {
            return String::new();
        }

        let mut window_start = html[..index]
            .char_indices()
            .rev()
            .nth(499)
            .map(|(i, _)| i)
            .unwrap_or(0);

        if let Some(last_open) = html[..window_start].rfind('<') {
            if let Some(rel_close) = html[last_open..].find('>') {
                let next_close = last_open + rel_close;
                if next_close > window_start {
                    window_start = last_open;
                }
            }
        }

        let slice = &html[window_start..index];
        let plain = Self::strip_html_tags(slice);
        let tail_start = plain
            .char_indices()
            .rev()
            .nth(limit - 1)
            .map(|(i, _)| i)
            .unwrap_or(0);
        plain[tail_start..].to_string()
    }

    fn extract_surrounding_plain_text_after(html: &str, index: usize, limit: usize) -> String {
        if limit == 0 || index >= html.len() {
            return String::new();
        }

        let mut window_end = html[index..]
            .char_indices()
            .nth(500)
            .map(|(i, _)| index + i)
            .unwrap_or(html.len());

        if let Some(rel_open) = html[index..window_end].rfind('<') {
            let next_open = index + rel_open;
            if let Some(rel_close) = html[next_open..].find('>') {
                let next_close = next_open + rel_close;
                if next_close >= window_end {
                    window_end = next_close + 1;
                }
            }
        }

        let slice = &html[index..window_end];
        let plain = Self::strip_html_tags(slice);
        plain.chars().take(limit).collect()
    }

    fn strip_html_tags(s: &str) -> String {
        html_tag_regex().replace_all(s, "").into_owned()
    }

    fn common_suffix_chars(a: &str, b: &str) -> usize {
        if a.is_empty() || b.is_empty() {
            return 0;
        }
        a.chars()
            .rev()
            .zip(b.chars().rev())
            .take_while(|(ca, cb)| ca == cb)
            .count()
    }

    fn common_prefix_chars(a: &str, b: &str) -> usize {
        if a.is_empty() || b.is_empty() {
            return 0;
        }
        a.chars()
            .zip(b.chars())
            .take_while(|(ca, cb)| ca == cb)
            .count()
    }
}

#[cfg(test)]
mod tests {
    use super::HTMLHighlightPatcher;

    #[test]
    fn test_apply_highlight_wraps_visible_text_only() {
        let input_html =
            r#"<p class="note" data-note="并发">Go 并发模型很强</p><script>const s = "并发";</script>"#;

        let result = HTMLHighlightPatcher::apply_highlight(input_html, "并发");
        assert!(result.is_some());

        let updated = result.unwrap();
        let expected = r#"<p class="note" data-note="并发">Go <mark style="background: rgba(250, 204, 21, 0.35); border-radius: 3px; padding: 0 2px;">并发</mark>模型很强</p><script>const s = "并发";</script>"#;
        assert_eq!(updated, expected);
        assert!(updated.contains(r#"data-note="并发""#));
        assert!(updated.contains(r#"<script>const s = "并发";</script>"#));
    }

    #[test]
    fn test_apply_highlight_disambiguates_by_context() {
        let input_html = "<p>第一段讨论事务隔离</p><p>第二段讨论事务提交</p>";

        let result = HTMLHighlightPatcher::apply_highlight_with_options(
            input_html,
            "事务",
            "第二段讨论",
            "提交",
            HTMLHighlightPatcher::DEFAULT_COLOR,
            None,
        );
        assert!(result.is_some());

        let updated = result.unwrap();
        let expected = "<p>第一段讨论事务隔离</p><p>第二段讨论<mark style=\"background: rgba(250, 204, 21, 0.35); border-radius: 3px; padding: 0 2px;\">事务</mark>提交</p>";
        assert_eq!(updated, expected);
    }

    #[test]
    fn test_remove_highlight_unwraps_matching_mark() {
        let original =
            r#"<p class="note" data-note="并发">Go 并发模型很强</p><script>const s = "并发";</script>"#;

        let highlighted = HTMLHighlightPatcher::apply_highlight(original, "并发");
        assert!(highlighted.is_some());

        let restored = HTMLHighlightPatcher::remove_highlight_by_context(
            &highlighted.unwrap(),
            "并发",
            "",
            "",
        );
        assert!(restored.is_some());
        assert_eq!(restored.unwrap(), original);
    }

    #[test]
    fn test_apply_highlight_custom_color_and_empty_text() {
        let html = "<p>Hello World</p>";
        assert_eq!(HTMLHighlightPatcher::apply_highlight(html, ""), None);
        assert_eq!(HTMLHighlightPatcher::apply_highlight(html, "   "), None);
        assert_eq!(
            HTMLHighlightPatcher::apply_highlight(html, "NotFound"),
            None
        );

        let custom_color = "rgba(74, 222, 128, 0.28)";
        let result = HTMLHighlightPatcher::apply_highlight_with_options(
            html,
            "World",
            "",
            "",
            custom_color,
            None,
        );
        assert_eq!(
            result.as_deref(),
            Some(
                r#"<p>Hello <mark style="background: rgba(74, 222, 128, 0.28); border-radius: 3px; padding: 0 2px;">World</mark></p>"#
            )
        );
    }

    #[test]
    fn test_apply_highlight_with_note_escapes_attributes_and_extracts() {
        let input_html = "<p>Rust 的所有权机制保证了内存安全</p>";
        let note_content = r#""引号" & <tag> 测试"#;

        let highlighted = HTMLHighlightPatcher::apply_highlight_with_options(
            input_html,
            "所有权机制",
            "",
            "",
            HTMLHighlightPatcher::DEFAULT_COLOR,
            Some(note_content),
        );
        assert!(highlighted.is_some());

        let html = highlighted.unwrap();
        assert!(html.contains(r#"data-note="&quot;引号&quot; &amp; &lt;tag&gt; 测试""#));

        let annotations = HTMLHighlightPatcher::extract_annotations(&html);
        assert_eq!(annotations.len(), 1);
        assert_eq!(annotations[0].index, 0);
        assert_eq!(annotations[0].id, "ann-0");
        assert_eq!(annotations[0].text, "所有权机制");
        assert_eq!(annotations[0].note.as_deref(), Some(note_content));
        assert_eq!(annotations[0].color, "rgba(250, 204, 21, 0.35)");
    }

    #[test]
    fn test_update_highlight_note_adds_modifies_and_clears_note() {
        let input_html = r#"<p><mark style="background: rgba(250, 204, 21, 0.35);">第一项</mark> 与 <mark style="background: rgba(74, 222, 128, 0.28);" data-note="原有笔记">第二项</mark></p>"#;

        // 1. 给 index 0 添加 note
        let added = HTMLHighlightPatcher::update_highlight_note(input_html, 0, Some("新增笔记"));
        assert!(added.is_some());
        let added = added.unwrap();

        let annotations1 = HTMLHighlightPatcher::extract_annotations(&added);
        assert_eq!(annotations1.len(), 2);
        assert_eq!(annotations1[0].note.as_deref(), Some("新增笔记"));
        assert_eq!(annotations1[1].note.as_deref(), Some("原有笔记"));

        // 2. 修改 index 1 的 note
        let modified = HTMLHighlightPatcher::update_highlight_note(&added, 1, Some("修改后的笔记"));
        assert!(modified.is_some());
        let modified = modified.unwrap();

        let annotations2 = HTMLHighlightPatcher::extract_annotations(&modified);
        assert_eq!(annotations2[0].note.as_deref(), Some("新增笔记"));
        assert_eq!(annotations2[1].note.as_deref(), Some("修改后的笔记"));

        // 3. 清空 index 1 的 note
        let cleared = HTMLHighlightPatcher::update_highlight_note(&modified, 1, None);
        assert!(cleared.is_some());
        let cleared = cleared.unwrap();

        let annotations3 = HTMLHighlightPatcher::extract_annotations(&cleared);
        assert_eq!(annotations3[0].note.as_deref(), Some("新增笔记"));
        assert_eq!(annotations3[1].note, None);

        // 4. 越界测试
        assert_eq!(
            HTMLHighlightPatcher::update_highlight_note(input_html, 99, Some("越界")),
            None
        );
    }

    #[test]
    fn test_remove_highlight_by_index_unwraps_exact_mark() {
        let input_html =
            r#"<p><mark style="background: #ff0;">第一段</mark> 中间文字 <mark style="background: #0f0;">第二段</mark> 结尾</p>"#;

        let result1 = HTMLHighlightPatcher::remove_highlight_at(input_html, 1);
        assert_eq!(
            result1.as_deref(),
            Some(r#"<p><mark style="background: #ff0;">第一段</mark> 中间文字 第二段 结尾</p>"#)
        );

        let result0 = HTMLHighlightPatcher::remove_highlight_at(input_html, 0);
        assert_eq!(
            result0.as_deref(),
            Some(r#"<p>第一段 中间文字 <mark style="background: #0f0;">第二段</mark> 结尾</p>"#)
        );

        assert_eq!(HTMLHighlightPatcher::remove_highlight_at(input_html, 2), None);
    }
}
