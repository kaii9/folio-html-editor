use crate::round_tripper::HtmlRoundTripper;
use crate::source_line_index::{SourceLineIndex, SourceRange};
use regex::Regex;
use serde::{Deserialize, Serialize};
use std::ops::Range;
use std::sync::OnceLock;

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SourceElementHint {
    pub tag: String,
    pub element_id: Option<String>,
    pub classes: Vec<String>,
    pub href: Option<String>,
    pub text_snippet: Option<String>,
    pub source_range: SourceRange,
}

const VOID_TAGS: &[&str] = &[
    "area", "base", "br", "col", "embed", "hr", "img", "input", "link", "meta", "param", "source",
    "track", "wbr",
];

const IGNORED_CONTAINERS: &[&str] = &["html", "head", "body"];

fn is_void_tag(tag: &str) -> bool {
    VOID_TAGS.contains(&tag)
}

fn is_ignored_container(tag: &str) -> bool {
    IGNORED_CONTAINERS.contains(&tag)
}

fn floor_char_boundary(text: &str, mut idx: usize) -> usize {
    idx = idx.min(text.len());
    while idx > 0 && !text.is_char_boundary(idx) {
        idx -= 1;
    }
    idx
}

fn ceil_char_boundary(text: &str, mut idx: usize) -> usize {
    idx = idx.min(text.len());
    while idx < text.len() && !text.is_char_boundary(idx) {
        idx += 1;
    }
    idx
}

fn tag_scan_regex() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| {
        Regex::new(
            r#"(?i)(</([a-zA-Z0-9_:-]+)\s*>)|(<([a-zA-Z0-9_:-]+)((?:\s+[^\s"'>/=]+(?:\s*=\s*(?:"[^"]*"|'[^']*'|[^\s>]+))?)*)\s*(/?)>)"#,
        )
        .expect("valid tag_scan regex")
    })
}

fn comment_regex() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| Regex::new(r"(?i)<!--[\s\S]*?(?:-->|$)").expect("valid comment regex"))
}

fn head_open_regex() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| Regex::new(r"(?i)<head\b[^>]*>").expect("valid head_open regex"))
}

fn head_close_regex() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| Regex::new(r"(?i)</head\s*>").expect("valid head_close regex"))
}

fn body_start_regex() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| Regex::new(r"(?i)<body\b").expect("valid body_start regex"))
}

fn body_literal_regex() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| Regex::new(r"(?i)<body").expect("valid body_literal regex"))
}

fn style_ignored_regex() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| {
        Regex::new(r"(?i)<style\b[^>]*>[\s\S]*?(?:</style>|$)").expect("valid style_ignored regex")
    })
}

fn script_ignored_regex() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| {
        Regex::new(r"(?i)<script\b[^>]*>[\s\S]*?(?:</script>|$)")
            .expect("valid script_ignored regex")
    })
}

fn attr_regex() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| {
        Regex::new(r#"(?i)\b(id|class|href)\s*=\s*("([^"]*)"|'([^']*)'|([^\s>]+))"#)
            .expect("valid attr regex")
    })
}

fn strip_tags_regex() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| Regex::new(r"<[^>]+>").expect("valid strip_tags regex"))
}

fn open_tag_name_regex() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| Regex::new(r"^<([a-zA-Z0-9_-]+)").expect("valid open_tag_name regex"))
}

pub struct SourceLocator;

impl SourceLocator {
    /// Extracts the innermost visible HTML element hint at the given UTF-16 offset (Source -> Preview sync).
    pub fn extract_element_hint(html: &str, at_utf16_offset: usize) -> Option<SourceElementHint> {
        if html.is_empty() {
            return None;
        }

        let utf16_len = html.encode_utf16().count();
        let clamped_u16 = at_utf16_offset.min(utf16_len.saturating_sub(1));
        let clamped_byte = SourceLineIndex::utf16_offset_to_byte_index(html, clamped_u16);

        // 1. Ignore offsets inside <head>...</head>, <style>...</style>, <script>...</script>, or <!-- ... -->
        let ignored_ranges = Self::find_ignored_ranges(html);
        for ig in &ignored_ranges {
            if ig.start <= clamped_byte && clamped_byte < ig.end {
                return None;
            }
        }

        // 2. Compute lookback (2000 UTF-16) and lookahead (300 UTF-16) windows with char-boundary alignment
        let lookback_u16 = clamped_u16.saturating_sub(2000);
        let scan_end_u16 = (clamped_u16 + 300).max(clamped_u16 + 1).min(utf16_len);

        let lookback_byte = floor_char_boundary(
            html,
            SourceLineIndex::utf16_offset_to_byte_index(html, lookback_u16),
        );
        let mut scan_end_byte = ceil_char_boundary(
            html,
            SourceLineIndex::utf16_offset_to_byte_index(html, scan_end_u16),
        );
        if clamped_byte < html.len() {
            let ch_end = clamped_byte
                + html[clamped_byte..]
                    .chars()
                    .next()
                    .map_or(0, |c| c.len_utf8());
            if scan_end_byte < ch_end {
                scan_end_byte = ch_end.min(html.len());
            }
        }

        if lookback_byte >= scan_end_byte {
            return None;
        }

        let scan_slice = &html[lookback_byte..scan_end_byte];

        struct TagMatch<'a> {
            start: usize,
            end: usize,
            close_name: Option<&'a str>,
            open_name: Option<&'a str>,
            self_closing_slash: bool,
        }

        let mut valid_matches = Vec::new();
        for caps in tag_scan_regex().captures_iter(scan_slice) {
            let Some(full) = caps.get(0) else {
                continue;
            };
            let abs_start = lookback_byte + full.start();
            let abs_end = lookback_byte + full.end();

            let inside_ignored = ignored_ranges
                .iter()
                .any(|ig| abs_start >= ig.start && abs_end <= ig.end);
            if inside_ignored {
                continue;
            }

            let close_name = if caps.get(1).is_some() {
                caps.get(2).map(|m| m.as_str())
            } else {
                None
            };
            let open_name = if caps.get(3).is_some() {
                caps.get(4).map(|m| m.as_str())
            } else {
                None
            };
            let self_closing_slash = caps.get(6).is_some_and(|m| !m.as_str().is_empty());

            valid_matches.push(TagMatch {
                start: abs_start,
                end: abs_end,
                close_name,
                open_name,
                self_closing_slash,
            });
        }

        // 3. Priority: if cursor is directly inside an opening or self-closing <tag ...>, select it immediately
        for m in &valid_matches {
            if m.start <= clamped_byte && clamped_byte < m.end {
                if let Some(raw_open) = m.open_name {
                    let tag_name = raw_open.to_lowercase();
                    if is_ignored_container(&tag_name) {
                        return None;
                    }

                    let is_self_closing = m.self_closing_slash || is_void_tag(&tag_name);
                    let full_tag_str = &html[m.start..m.end];
                    let (element_id, classes, href) = Self::extract_attributes(full_tag_str);

                    if is_self_closing {
                        return Some(SourceElementHint {
                            tag: tag_name,
                            element_id,
                            classes,
                            href,
                            text_snippet: None,
                            source_range: SourceLineIndex::byte_range_to_utf16(
                                html, m.start, m.end,
                            ),
                        });
                    } else if let Some((close_start, close_end)) =
                        Self::find_matching_close_tag(html, &tag_name, m.end, 1200)
                    {
                        let raw_inner = &html[m.end..close_start];
                        let snippet = Self::extract_text_snippet(raw_inner);
                        return Some(SourceElementHint {
                            tag: tag_name,
                            element_id,
                            classes,
                            href,
                            text_snippet: snippet,
                            source_range: SourceLineIndex::byte_range_to_utf16(
                                html, m.start, close_end,
                            ),
                        });
                    } else {
                        return Some(SourceElementHint {
                            tag: tag_name,
                            element_id,
                            classes,
                            href,
                            text_snippet: None,
                            source_range: SourceLineIndex::byte_range_to_utf16(
                                html, m.start, m.end,
                            ),
                        });
                    }
                }
            }
        }

        // 4. Lightweight stack matching for nearest unclosed opening tag before cursor
        struct OpenTagItem<'a> {
            tag_name: String,
            start: usize,
            end: usize,
            tag_str: &'a str,
        }

        let mut stack: Vec<OpenTagItem<'_>> = Vec::new();
        for m in &valid_matches {
            if m.start > clamped_byte {
                break;
            }
            if let Some(raw_close) = m.close_name {
                let close_name = raw_close.to_lowercase();
                if is_ignored_container(&close_name) {
                    continue;
                }
                if m.end <= clamped_byte {
                    if let Some(idx) = stack.iter().rposition(|item| item.tag_name == close_name) {
                        stack.truncate(idx);
                    }
                }
            } else if let Some(raw_open) = m.open_name {
                let open_name = raw_open.to_lowercase();
                if is_ignored_container(&open_name) {
                    continue;
                }
                let is_self_closing = m.self_closing_slash || is_void_tag(&open_name);
                if is_self_closing {
                    continue;
                }
                stack.push(OpenTagItem {
                    tag_name: open_name,
                    start: m.start,
                    end: m.end,
                    tag_str: &html[m.start..m.end],
                });
            }
        }

        let target = stack.last()?;
        let (element_id, classes, href) = Self::extract_attributes(target.tag_str);

        if let Some((close_start, close_end)) =
            Self::find_matching_close_tag(html, &target.tag_name, target.end, 1200)
        {
            let raw_inner = &html[target.end..close_start];
            let snippet = Self::extract_text_snippet(raw_inner);
            Some(SourceElementHint {
                tag: target.tag_name.clone(),
                element_id,
                classes,
                href,
                text_snippet: snippet,
                source_range: SourceLineIndex::byte_range_to_utf16(html, target.start, close_end),
            })
        } else {
            Some(SourceElementHint {
                tag: target.tag_name.clone(),
                element_id,
                classes,
                href,
                text_snippet: None,
                source_range: SourceLineIndex::byte_range_to_utf16(html, target.start, target.end),
            })
        }
    }

    fn find_ignored_ranges(html: &str) -> Vec<Range<usize>> {
        let mut ranges = Vec::new();

        for m in comment_regex().find_iter(html) {
            ranges.push(m.start()..m.end());
        }

        // Manual scan for <head ...> up to earliest </head>, <body\b, or EOF (no lookaround!)
        let mut pos = 0usize;
        while pos < html.len() {
            let Some(m) = head_open_regex().find(&html[pos..]) else {
                break;
            };
            let abs_start = pos + m.start();
            let abs_after_open = pos + m.end();
            let tail = &html[abs_after_open..];

            let close_end = head_close_regex()
                .find(tail)
                .map(|cm| abs_after_open + cm.end());
            let body_start = body_start_regex()
                .find(tail)
                .map(|bm| abs_after_open + bm.start());

            let abs_end = match (close_end, body_start) {
                (Some(ce), Some(bs)) => ce.min(bs),
                (Some(ce), None) => ce,
                (None, Some(bs)) => bs,
                (None, None) => html.len(),
            };
            ranges.push(abs_start..abs_end);
            pos = abs_end.max(abs_after_open);
        }

        for m in style_ignored_regex().find_iter(html) {
            ranges.push(m.start()..m.end());
        }

        for m in script_ignored_regex().find_iter(html) {
            ranges.push(m.start()..m.end());
        }

        ranges
    }

    fn extract_attributes(tag_str: &str) -> (Option<String>, Vec<String>, Option<String>) {
        let mut element_id: Option<String> = None;
        let mut classes: Vec<String> = Vec::new();
        let mut href: Option<String> = None;

        for caps in attr_regex().captures_iter(tag_str) {
            let Some(name_m) = caps.get(1) else {
                continue;
            };
            let val_m = caps.get(3).or_else(|| caps.get(4)).or_else(|| caps.get(5));
            let Some(val_m) = val_m else {
                continue;
            };

            let name = name_m.as_str().to_lowercase();
            let val = val_m.as_str().trim();

            if name == "id" {
                if !val.is_empty() {
                    element_id = Some(val.to_string());
                }
            } else if name == "class" {
                classes = val
                    .split_whitespace()
                    .filter(|s| !s.is_empty())
                    .map(|s| s.to_string())
                    .collect();
            } else if name == "href" && !val.is_empty() {
                href = Some(val.to_string());
            }
        }

        (element_id, classes, href)
    }

    fn extract_text_snippet(raw_inner: &str) -> Option<String> {
        let no_tags = strip_tags_regex().replace_all(raw_inner, " ");
        let compressed: String = no_tags.split_whitespace().collect::<Vec<_>>().join(" ");
        if compressed.is_empty() {
            None
        } else {
            Some(compressed.chars().take(32).collect())
        }
    }

    fn find_matching_close_tag(
        html: &str,
        tag_name: &str,
        search_start_byte: usize,
        max_distance_utf16: usize,
    ) -> Option<(usize, usize)> {
        if search_start_byte >= html.len() {
            return None;
        }
        let utf16_len = html.encode_utf16().count();
        let start_u16 = SourceLineIndex::byte_index_to_utf16_offset(html, search_start_byte);
        let end_u16 = start_u16.saturating_add(max_distance_utf16).min(utf16_len);
        let scan_end_byte = ceil_char_boundary(
            html,
            SourceLineIndex::utf16_offset_to_byte_index(html, end_u16),
        );

        if scan_end_byte <= search_start_byte {
            return None;
        }

        let scan_slice = &html[search_start_byte..scan_end_byte];
        let escaped_tag = regex::escape(tag_name);
        let pattern = format!(
            r#"(?i)(<!--[\s\S]*?-->)|(<\s*/\s*{}\s*>)|(<\s*{}\b(?:\s+[^\s"'>/=]+(?:\s*=\s*(?:"[^"]*"|'[^']*'|[^\s>]+))?)*\s*(/?)>)"#,
            escaped_tag, escaped_tag
        );
        let regex = Regex::new(&pattern).ok()?;

        let mut depth: isize = 1;
        for caps in regex.captures_iter(scan_slice) {
            if caps.get(1).is_some() {
                continue;
            } else if let Some(close_m) = caps.get(2) {
                depth -= 1;
                if depth == 0 {
                    let close_start = search_start_byte + close_m.start();
                    let close_end = search_start_byte + close_m.end();
                    return Some((close_start, close_end));
                }
            } else if caps.get(3).is_some() {
                let is_self_closing = caps.get(4).is_some_and(|m| !m.as_str().is_empty())
                    || is_void_tag(&tag_name.to_lowercase());
                if !is_self_closing {
                    depth += 1;
                }
            }
        }
        None
    }

    /// Finds the best matching UTF-16 `SourceRange` in `html` for the given element attributes and snippets.
    pub fn find_range(
        html: &str,
        tag: &str,
        element_id: Option<&str>,
        classes: &[String],
        href: Option<&str>,
        text_snippet: Option<&str>,
        outer_html_snippet: Option<&str>,
    ) -> Option<SourceRange> {
        if html.is_empty() {
            return None;
        }

        let clean_tag = tag.trim().to_lowercase();
        let clean_id = element_id.map(str::trim).filter(|s| !s.is_empty());
        let clean_href = href.map(str::trim).filter(|s| !s.is_empty());
        let clean_classes: Vec<&str> = classes
            .iter()
            .map(|s| s.trim())
            .filter(|s| !s.is_empty())
            .collect();

        let search_start = body_literal_regex()
            .find(html)
            .map(|m| m.start())
            .unwrap_or(0);
        let body_slice = &html[search_start..];
        let utf16_len = html.encode_utf16().count();

        // P0: Exact outerHTMLSnippet match after cleaning editor artifacts
        if let Some(raw_outer) = outer_html_snippet
            .map(str::trim)
            .filter(|s| !s.is_empty() && s.chars().count() <= 600)
        {
            let cleaned_outer_owned = HtmlRoundTripper::clean_editor_artifacts(raw_outer);
            let cleaned_outer = cleaned_outer_owned.trim();
            if !cleaned_outer.is_empty() {
                if let Some(rel) = body_slice.find(cleaned_outer) {
                    let abs_start = search_start + rel;
                    return Some(SourceLineIndex::byte_range_to_utf16(
                        html,
                        abs_start,
                        abs_start + cleaned_outer.len(),
                    ));
                }
                if search_start > 0 {
                    if let Some(abs_start) = html.find(cleaned_outer) {
                        return Some(SourceLineIndex::byte_range_to_utf16(
                            html,
                            abs_start,
                            abs_start + cleaned_outer.len(),
                        ));
                    }
                }
            }
        }

        // P1: elementID match
        if let Some(id) = clean_id {
            let escaped_id = regex::escape(id);
            let tag_pattern = if clean_tag.is_empty() {
                "[a-zA-Z0-9_-]+".to_string()
            } else {
                regex::escape(&clean_tag)
            };
            let pattern = format!(
                r#"(?i)<(?:{})\b[^>]*\bid\s*=\s*["']{}["'][^>]*>"#,
                tag_pattern, escaped_id
            );
            if let Ok(regex) = Regex::new(&pattern) {
                let first_match = regex
                    .find(body_slice)
                    .map(|m| (search_start + m.start(), search_start + m.end()))
                    .or_else(|| {
                        if search_start > 0 {
                            regex.find(html).map(|m| (m.start(), m.end()))
                        } else {
                            None
                        }
                    });

                if let Some((open_start, open_end)) = first_match {
                    let open_str = &html[open_start..open_end];
                    let matched_tag_name = if !clean_tag.is_empty() {
                        clean_tag.clone()
                    } else if let Some(caps) = open_tag_name_regex().captures(open_str) {
                        caps.get(1)
                            .map(|m| m.as_str().to_lowercase())
                            .unwrap_or_default()
                    } else {
                        String::new()
                    };

                    if !matched_tag_name.is_empty() {
                        let scan_start_u16 =
                            SourceLineIndex::byte_index_to_utf16_offset(html, open_end);
                        let scan_end_u16 = scan_start_u16.saturating_add(600).min(utf16_len);
                        let scan_end_byte = ceil_char_boundary(
                            html,
                            SourceLineIndex::utf16_offset_to_byte_index(html, scan_end_u16),
                        );

                        if scan_end_byte > open_end {
                            let close_pattern =
                                format!(r"(?i)</\s*{}\s*>", regex::escape(&matched_tag_name));
                            if let Ok(close_regex) = Regex::new(&close_pattern) {
                                if let Some(close_m) =
                                    close_regex.find(&html[open_end..scan_end_byte])
                                {
                                    let close_end = open_end + close_m.end();
                                    return Some(SourceLineIndex::byte_range_to_utf16(
                                        html, open_start, close_end,
                                    ));
                                }
                            }
                        }
                    }

                    return Some(SourceLineIndex::byte_range_to_utf16(
                        html, open_start, open_end,
                    ));
                }
            }

            let generic_id_pattern = format!(r#"(?i)\bid\s*=\s*["']{}["']"#, escaped_id);
            if let Ok(generic_regex) = Regex::new(&generic_id_pattern) {
                let first_match = generic_regex
                    .find(body_slice)
                    .map(|m| (search_start + m.start(), search_start + m.end()))
                    .or_else(|| {
                        if search_start > 0 {
                            generic_regex.find(html).map(|m| (m.start(), m.end()))
                        } else {
                            None
                        }
                    });

                if let Some((m_start, m_end)) = first_match {
                    let match_range = SourceLineIndex::byte_range_to_utf16(html, m_start, m_end);
                    let (line_start, line_end) =
                        SourceLineIndex::utf16_line_range(html, match_range);
                    return Some(SourceLineIndex::byte_range_to_utf16(
                        html, line_start, line_end,
                    ));
                }
            }
        }

        // P2: Multi-dimensional disambiguation (tag + classes + href + text_snippet)
        let clean_snippet: Option<String> = text_snippet
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .map(|s| s.chars().take(24).collect())
            .filter(|s: &String| !s.is_empty());

        if let Some(ref snippet) = clean_snippet {
            let mut match_positions: Vec<(usize, usize)> = Vec::new();
            let mut scan_pos = search_start;
            while scan_pos < html.len() {
                if let Some(rel) = html[scan_pos..].find(snippet.as_str()) {
                    let abs_start = scan_pos + rel;
                    let abs_end = abs_start + snippet.len();
                    match_positions.push((abs_start, abs_end));
                    scan_pos = abs_end.max(abs_start + 1);
                } else {
                    break;
                }
            }

            if match_positions.is_empty() && search_start > 0 {
                scan_pos = 0;
                while scan_pos < html.len() {
                    if let Some(rel) = html[scan_pos..].find(snippet.as_str()) {
                        let abs_start = scan_pos + rel;
                        let abs_end = abs_start + snippet.len();
                        match_positions.push((abs_start, abs_end));
                        scan_pos = abs_end.max(abs_start + 1);
                    } else {
                        break;
                    }
                }
            }

            if !match_positions.is_empty() {
                struct Candidate {
                    pos: (usize, usize),
                    score: usize,
                    candidate_range: Option<SourceRange>,
                }

                let tag_pattern = if clean_tag.is_empty() {
                    "[a-zA-Z0-9_-]+".to_string()
                } else {
                    regex::escape(&clean_tag)
                };
                let open_tag_regex = Regex::new(&format!(r"(?i)<({})\b[^>]*>", tag_pattern)).ok();

                let mut candidates = Vec::with_capacity(match_positions.len());
                for (pos_start, pos_end) in match_positions {
                    let pos_u16 = SourceLineIndex::byte_index_to_utf16_offset(html, pos_start);
                    let lookback_u16 = pos_u16.saturating_sub(300);
                    let lookback_byte = floor_char_boundary(
                        html,
                        SourceLineIndex::utf16_offset_to_byte_index(html, lookback_u16),
                    );

                    let best_open = open_tag_regex.as_ref().and_then(|re| {
                        re.captures_iter(&html[lookback_byte..pos_start])
                            .last()
                            .and_then(|caps| {
                                let full = caps.get(0)?;
                                let cap_tag = caps.get(1).map(|m| m.as_str());
                                Some((
                                    lookback_byte + full.start(),
                                    lookback_byte + full.end(),
                                    cap_tag,
                                ))
                            })
                    });

                    if let Some((open_start, open_end, cap_tag)) = best_open {
                        let mut score = 2usize;
                        let open_str = &html[open_start..open_end];

                        if let Some(h) = clean_href {
                            if open_str.contains(&format!("href=\"{}\"", h))
                                || open_str.contains(&format!("href='{}'", h))
                            {
                                score += 5;
                            }
                        }

                        if !clean_classes.is_empty() {
                            let (_, open_classes, _) = Self::extract_attributes(open_str);
                            for cls in &clean_classes {
                                if open_classes.iter().any(|c| c.eq_ignore_ascii_case(cls)) {
                                    score += 3;
                                }
                            }
                        }

                        let matched_tag_name = if !clean_tag.is_empty() {
                            clean_tag.clone()
                        } else {
                            cap_tag.map(|s| s.to_lowercase()).unwrap_or_default()
                        };

                        let mut candidate_range = None;
                        if !matched_tag_name.is_empty() {
                            let scan_start_u16 =
                                SourceLineIndex::byte_index_to_utf16_offset(html, open_end);
                            let scan_end_u16 = scan_start_u16.saturating_add(600).min(utf16_len);
                            let scan_end_byte = ceil_char_boundary(
                                html,
                                SourceLineIndex::utf16_offset_to_byte_index(html, scan_end_u16),
                            );
                            if scan_end_byte > open_end {
                                let close_pattern =
                                    format!(r"(?i)</\s*{}\s*>", regex::escape(&matched_tag_name));
                                if let Ok(close_regex) = Regex::new(&close_pattern) {
                                    if let Some(close_m) =
                                        close_regex.find(&html[open_end..scan_end_byte])
                                    {
                                        let close_end = open_end + close_m.end();
                                        candidate_range = Some(
                                            SourceLineIndex::byte_range_to_utf16(
                                                html, open_start, close_end,
                                            ),
                                        );
                                    }
                                }
                            }
                        }

                        candidates.push(Candidate {
                            pos: (pos_start, pos_end),
                            score,
                            candidate_range,
                        });
                    } else {
                        candidates.push(Candidate {
                            pos: (pos_start, pos_end),
                            score: 0,
                            candidate_range: None,
                        });
                    }
                }

                // Keep FIRST element on score ties
                let mut best: Option<&Candidate> = None;
                for cand in &candidates {
                    if best.is_none_or(|b| cand.score > b.score) {
                        best = Some(cand);
                    }
                }

                if let Some(best) = best {
                    if let Some(exact) = best.candidate_range {
                        return Some(exact);
                    } else {
                        let pos_range =
                            SourceLineIndex::byte_range_to_utf16(html, best.pos.0, best.pos.1);
                        let (line_start, line_end) =
                            SourceLineIndex::utf16_line_range(html, pos_range);
                        return Some(SourceLineIndex::byte_range_to_utf16(
                            html, line_start, line_end,
                        ));
                    }
                }
            }
        }

        // P3: Fallback
        if let Some(ref snippet) = clean_snippet {
            if let Some(pos) = html.find(snippet.as_str()) {
                let fallback_range =
                    SourceLineIndex::byte_range_to_utf16(html, pos, pos + snippet.len());
                let (line_start, line_end) =
                    SourceLineIndex::utf16_line_range(html, fallback_range);
                return Some(SourceLineIndex::byte_range_to_utf16(
                    html, line_start, line_end,
                ));
            }
        }

        if let Some(h) = clean_href {
            let href_pattern = format!(r#"(?i)\bhref\s*=\s*["']{}["']"#, regex::escape(h));
            if let Ok(href_regex) = Regex::new(&href_pattern) {
                let first_match = href_regex
                    .find(body_slice)
                    .map(|m| (search_start + m.start(), search_start + m.end()))
                    .or_else(|| {
                        if search_start > 0 {
                            href_regex.find(html).map(|m| (m.start(), m.end()))
                        } else {
                            None
                        }
                    });

                if let Some((m_start, m_end)) = first_match {
                    let match_range = SourceLineIndex::byte_range_to_utf16(html, m_start, m_end);
                    let (line_start, line_end) =
                        SourceLineIndex::utf16_line_range(html, match_range);
                    return Some(SourceLineIndex::byte_range_to_utf16(
                        html, line_start, line_end,
                    ));
                }
            }
        }

        None
    }

    /// Toggles HTML comment `<!-- ... -->` around the line(s) covered by `selected_range`.
    pub fn toggle_html_comment(text: &str, selected_range: SourceRange) -> (String, SourceRange) {
        if text.is_empty() {
            return ("<!--  -->".to_string(), SourceRange::new(0, 9));
        }

        let utf16_len = text.encode_utf16().count();
        let safe_loc = selected_range.location.min(utf16_len);
        let safe_len = selected_range.length.min(utf16_len - safe_loc);
        let safe_range = SourceRange::new(safe_loc, safe_len);

        let (line_start, line_end) = SourceLineIndex::utf16_line_range(text, safe_range);
        let line_content = &text[line_start..line_end];

        let (body, trailing_newline) = if let Some(stripped) = line_content.strip_suffix("\r\n") {
            (stripped, "\r\n")
        } else if let Some(stripped) = line_content.strip_suffix('\n') {
            (stripped, "\n")
        } else if let Some(stripped) = line_content.strip_suffix('\r') {
            (stripped, "\r")
        } else {
            (line_content, "")
        };

        let ws_len = body
            .bytes()
            .take_while(|&b| b == b' ' || b == b'\t')
            .count();
        let leading_ws = &body[..ws_len];
        let core = &body[ws_len..];

        let new_line_content =
            if core.starts_with("<!--") && core.ends_with("-->") && core.len() >= 7 {
                let mut inner = &core[4..core.len() - 3];
                if inner.len() >= 2 && inner.starts_with(' ') && inner.ends_with(' ') {
                    inner = &inner[1..inner.len() - 1];
                } else {
                    if let Some(s) = inner.strip_prefix(' ') {
                        inner = s;
                    }
                    if let Some(s) = inner.strip_suffix(' ') {
                        inner = s;
                    }
                }
                format!("{}{}{}", leading_ws, inner, trailing_newline)
            } else {
                format!("{}<!-- {} -->{}", leading_ws, core, trailing_newline)
            };

        let mut new_text = String::with_capacity(text.len() + 16);
        new_text.push_str(&text[..line_start]);
        new_text.push_str(&new_line_content);
        new_text.push_str(&text[line_end..]);

        let new_loc = SourceLineIndex::byte_index_to_utf16_offset(text, line_start);
        let new_len = new_line_content.encode_utf16().count();
        (new_text, SourceRange::new(new_loc, new_len))
    }

    /// Indents or unindents all lines covered by `selected_range`.
    pub fn indent_lines(
        text: &str,
        selected_range: SourceRange,
        unindent: bool,
        indent_unit: &str,
    ) -> (String, SourceRange) {
        if text.is_empty() {
            if unindent {
                return (text.to_string(), selected_range);
            } else {
                return (
                    indent_unit.to_string(),
                    SourceRange::new(0, indent_unit.encode_utf16().count()),
                );
            }
        }

        let utf16_len = text.encode_utf16().count();
        let safe_loc = selected_range.location.min(utf16_len);
        let safe_len = selected_range.length.min(utf16_len - safe_loc);
        let safe_range = SourceRange::new(safe_loc, safe_len);

        let (line_start, line_end) = SourceLineIndex::utf16_line_range(text, safe_range);
        let block = &text[line_start..line_end];
        let lines = SourceLineIndex::split_lines_with_terminators(block);

        let mut replaced_block = String::with_capacity(block.len() + lines.len() * indent_unit.len());
        for (ls, ce, le) in lines {
            let line_content = &block[ls..ce];
            let line_terminator = &block[ce..le];

            let processed_line = if unindent {
                if !indent_unit.is_empty() && line_content.starts_with(indent_unit) {
                    &line_content[indent_unit.len()..]
                } else if let Some(rest) = line_content.strip_prefix('\t') {
                    rest
                } else if let Some(rest) = line_content.strip_prefix(' ') {
                    rest
                } else {
                    line_content
                }
            } else {
                replaced_block.push_str(indent_unit);
                line_content
            };

            replaced_block.push_str(processed_line);
            replaced_block.push_str(line_terminator);
        }

        let mut new_text = String::with_capacity(text.len() + replaced_block.len());
        new_text.push_str(&text[..line_start]);
        new_text.push_str(&replaced_block);
        new_text.push_str(&text[line_end..]);

        let new_loc = SourceLineIndex::byte_index_to_utf16_offset(text, line_start);
        let new_len = replaced_block.encode_utf16().count();
        (new_text, SourceRange::new(new_loc, new_len))
    }
}

#[cfg(test)]
mod tests {
    use super::SourceLocator;
    use crate::source_line_index::{SourceLineIndex, SourceRange};

    fn slice_utf16<'a>(text: &'a str, range: SourceRange) -> &'a str {
        let start = SourceLineIndex::utf16_offset_to_byte_index(text, range.location);
        let end = SourceLineIndex::utf16_offset_to_byte_index(text, range.end());
        &text[start..end]
    }

    fn find_utf16_range(text: &str, needle: &str) -> SourceRange {
        let byte_start = text.find(needle).expect("needle should exist");
        SourceLineIndex::byte_range_to_utf16(text, byte_start, byte_start + needle.len())
    }

    #[test]
    fn test_find_range_by_id_and_by_text_snippet() {
        let html = "<!DOCTYPE html>\n\
<html>\n\
<head>\n\
  <title>测试文档</title>\n\
</head>\n\
<body>\n\
  <h1 id=\"title\">文档主标题</h1>\n\
  <h2 id=\"arch\">架构设计</h2>\n\
  <p class=\"lead\">Go 并发模型详解</p>\n\
  <p>这是后续总结内容。</p>\n\
</body>\n\
</html>";

        // 1. Locate id="arch"
        let arch_range = SourceLocator::find_range(html, "h2", Some("arch"), &[], None, None, None);
        assert!(arch_range.is_some());
        if let Some(range) = arch_range {
            assert_eq!(slice_utf16(html, range), "<h2 id=\"arch\">架构设计</h2>");
        }

        // 2. Locate id: None, text_snippet: "Go 并发模型详解"
        let snippet_range =
            SourceLocator::find_range(html, "p", None, &[], None, Some("Go 并发模型详解"), None);
        assert!(snippet_range.is_some());
        if let Some(range) = snippet_range {
            assert_eq!(
                slice_utf16(html, range),
                "<p class=\"lead\">Go 并发模型详解</p>"
            );
        }

        // 3. Non-existent id and text snippet
        let not_found = SourceLocator::find_range(
            html,
            "div",
            Some("non_existent_id"),
            &[],
            None,
            Some("完全不存在的文本片段"),
            None,
        );
        assert!(not_found.is_none());
    }

    #[test]
    fn test_find_range_distinguishes_duplicate_text_buttons_by_class_and_outer_html() {
        let html = "<!DOCTYPE html>\n\
<html>\n\
<body>\n\
  <div class=\"top-nav\">\n\
    <a class=\"next-stage\" id=\"next-stage\" href=\"#orientation\">从材料与业务开始</a>\n\
  </div>\n\
  <div class=\"hero-actions\"><a class=\"button\" href=\"#route\">查看学习顺序</a><a class=\"button secondary\" href=\"#orientation\">从材料与业务开始</a><button class=\"quiet\" id=\"print-guide\">打印 / 保存为 PDF</button></div>\n\
</body>\n\
</html>";

        // Button 1: 查看学习顺序
        let btn1 = SourceLocator::find_range(
            html,
            "a",
            None,
            &["button".to_string()],
            Some("#route"),
            Some("查看学习顺序"),
            Some("<a class=\"button\" href=\"#route\">查看学习顺序</a>"),
        )
        .expect("btn1 should be found");
        assert_eq!(
            slice_utf16(html, btn1),
            "<a class=\"button\" href=\"#route\">查看学习顺序</a>"
        );

        // Button 2: duplicate label button on the same line
        let btn2 = SourceLocator::find_range(
            html,
            "a",
            None,
            &["button".to_string(), "secondary".to_string()],
            Some("#orientation"),
            Some("从材料与业务开始"),
            Some("<a class=\"button secondary\" href=\"#orientation\">从材料与业务开始</a>"),
        )
        .expect("btn2 should be found");
        assert_eq!(
            slice_utf16(html, btn2),
            "<a class=\"button secondary\" href=\"#orientation\">从材料与业务开始</a>"
        );

        // Button 3: 打印 / 保存为 PDF
        let btn3 = SourceLocator::find_range(
            html,
            "button",
            Some("print-guide"),
            &["quiet".to_string()],
            None,
            Some("打印 / 保存为 PDF"),
            Some("<button class=\"quiet\" id=\"print-guide\">打印 / 保存为 PDF</button>"),
        )
        .expect("btn3 should be found");
        assert_eq!(
            slice_utf16(html, btn3),
            "<button class=\"quiet\" id=\"print-guide\">打印 / 保存为 PDF</button>"
        );
    }

    #[test]
    fn test_find_range_by_outer_html_snippet_cleans_editor_artifacts() {
        let html = "<!DOCTYPE html>\n\
<html>\n\
<body>\n\
  <a class=\"button secondary\" href=\"#orientation\">从材料与业务开始</a>\n\
</body>\n\
</html>";

        let snippet_with_artifacts = "<a class=\"button secondary\" href=\"#orientation\" data-folio-ce=\"true\" contenteditable=\"true\">从材料与业务开始</a>";
        let range = SourceLocator::find_range(
            html,
            "a",
            None,
            &["button".to_string(), "secondary".to_string()],
            Some("#orientation"),
            Some("从材料与业务开始"),
            Some(snippet_with_artifacts),
        )
        .expect("range should be found after cleaning artifacts");

        assert_eq!(
            slice_utf16(html, range),
            "<a class=\"button secondary\" href=\"#orientation\">从材料与业务开始</a>"
        );
    }

    #[test]
    fn test_find_range_disambiguates_by_href_and_classes_without_outer_html() {
        let html = "<!DOCTYPE html>\n\
<html>\n\
<body>\n\
  <div class=\"top-nav\">\n\
    <a class=\"next-stage\" id=\"next-stage\" href=\"#orientation\">从材料与业务开始</a>\n\
  </div>\n\
  <div class=\"hero-actions\">\n\
    <a class=\"button\" href=\"#route\">查看学习顺序</a>\n\
    <a class=\"button secondary\" href=\"#orientation\">从材料与业务开始</a>\n\
    <button class=\"quiet\" id=\"print-guide\">打印 / 保存为 PDF</button>\n\
  </div>\n\
</body>\n\
</html>";

        let range = SourceLocator::find_range(
            html,
            "a",
            None,
            &["button".to_string(), "secondary".to_string()],
            Some("#orientation"),
            Some("从材料与业务开始"),
            None,
        )
        .expect("range should be disambiguated");

        assert_eq!(
            slice_utf16(html, range),
            "<a class=\"button secondary\" href=\"#orientation\">从材料与业务开始</a>"
        );
    }

    #[test]
    fn test_toggle_html_comment_wrap_and_unwrap() {
        let original = "  <p>Hello</p>\n";
        let range = SourceRange::new(2, 10);

        let (first_text, first_sel) = SourceLocator::toggle_html_comment(original, range);
        assert_eq!(first_text, "  <!-- <p>Hello</p> -->\n");

        let (second_text, _) = SourceLocator::toggle_html_comment(&first_text, first_sel);
        assert_eq!(second_text, original);

        // Multi-line comment wrap and unwrap
        let multi_line = "  <h1>标题</h1>\n  <p>段落</p>\n";
        let multi_u16_len = multi_line.encode_utf16().count();
        let multi_range = SourceRange::new(2, multi_u16_len - 4);
        let (multi_wrapped, multi_sel) =
            SourceLocator::toggle_html_comment(multi_line, multi_range);
        assert!(multi_wrapped.contains("<!--"));
        assert!(multi_wrapped.contains("-->"));

        let (multi_unwrapped, _) = SourceLocator::toggle_html_comment(&multi_wrapped, multi_sel);
        assert_eq!(multi_unwrapped, multi_line);
    }

    #[test]
    fn test_indent_and_unindent_multiple_lines() {
        let lines = "第一行内容\n第二行内容\n";
        let full_range = SourceRange::new(0, lines.encode_utf16().count());

        let (indented_text, indented_sel) = SourceLocator::indent_lines(lines, full_range, false, "  ");
        assert_eq!(indented_text, "  第一行内容\n  第二行内容\n");

        let (unindented_text, _) =
            SourceLocator::indent_lines(&indented_text, indented_sel, true, "  ");
        assert_eq!(unindented_text, lines);

        // Unindenting lines without leading whitespace should not strip body chars
        let no_indent = "无前导空白的行\n同样无缩进\n";
        let (safe_unindent, _) = SourceLocator::indent_lines(
            no_indent,
            SourceRange::new(0, no_indent.encode_utf16().count()),
            true,
            "  ",
        );
        assert_eq!(safe_unindent, no_indent);

        // Single space and tab fallback unindent
        let tab_indented = "\tTab缩进行\n 一格空格行\n";
        let (tab_unindented, _) = SourceLocator::indent_lines(
            tab_indented,
            SourceRange::new(0, tab_indented.encode_utf16().count()),
            true,
            "  ",
        );
        assert_eq!(tab_unindented, "Tab缩进行\n一格空格行\n");
    }

    #[test]
    fn test_extract_element_hint_inside_opening_tag_and_inner_text() {
        let html = "<!DOCTYPE html>\n\
<html>\n\
<body>\n\
  <h2 id=\"sec-1\" class=\"title\">架构设计</h2>\n\
</body>\n\
</html>";

        let open_tag_range = find_utf16_range(html, "<h2 id=\"sec-1\" class=\"title\">");
        let text_range = find_utf16_range(html, "架构设计");

        // 1. Click inside opening tag
        let h1 = SourceLocator::extract_element_hint(html, open_tag_range.location + 8)
            .expect("hint from tag");
        assert_eq!(h1.tag, "h2");
        assert_eq!(h1.element_id.as_deref(), Some("sec-1"));
        assert_eq!(h1.classes, vec!["title"]);
        assert_eq!(h1.text_snippet.as_deref(), Some("架构设计"));
        assert_eq!(
            slice_utf16(html, h1.source_range),
            "<h2 id=\"sec-1\" class=\"title\">架构设计</h2>"
        );

        // 2. Click inside inner text
        let h2 = SourceLocator::extract_element_hint(html, text_range.location + 2)
            .expect("hint from text");
        assert_eq!(h2.tag, "h2");
        assert_eq!(h2.element_id.as_deref(), Some("sec-1"));
        assert_eq!(h2.classes, vec!["title"]);
        assert_eq!(h2.text_snippet.as_deref(), Some("架构设计"));
        assert_eq!(
            slice_utf16(html, h2.source_range),
            "<h2 id=\"sec-1\" class=\"title\">架构设计</h2>"
        );
    }

    #[test]
    fn test_extract_element_hint_distinguishes_minified_inline_buttons() {
        let html = "<div class=\"hero-actions\"><a class=\"button\" href=\"#route\">查看学习顺序</a><a class=\"button secondary\" href=\"#orientation\">从材料与业务开始</a><button class=\"quiet\" id=\"print-guide\">打印 / 保存为 PDF</button></div>";

        let btn1_text = find_utf16_range(html, "查看学习顺序");
        let btn2_text = find_utf16_range(html, "从材料与业务开始");
        let btn3_text = find_utf16_range(html, "打印 / 保存为 PDF");

        let h1 = SourceLocator::extract_element_hint(html, btn1_text.location + 1).expect("btn1");
        assert_eq!(h1.tag, "a");
        assert_eq!(h1.classes, vec!["button"]);
        assert_eq!(h1.href.as_deref(), Some("#route"));
        assert_eq!(h1.text_snippet.as_deref(), Some("查看学习顺序"));
        assert_eq!(
            slice_utf16(html, h1.source_range),
            "<a class=\"button\" href=\"#route\">查看学习顺序</a>"
        );

        let h2 = SourceLocator::extract_element_hint(html, btn2_text.location + 1).expect("btn2");
        assert_eq!(h2.tag, "a");
        assert_eq!(h2.classes, vec!["button", "secondary"]);
        assert_eq!(h2.href.as_deref(), Some("#orientation"));
        assert_eq!(h2.text_snippet.as_deref(), Some("从材料与业务开始"));
        assert_eq!(
            slice_utf16(html, h2.source_range),
            "<a class=\"button secondary\" href=\"#orientation\">从材料与业务开始</a>"
        );

        let h3 = SourceLocator::extract_element_hint(html, btn3_text.location + 1).expect("btn3");
        assert_eq!(h3.tag, "button");
        assert_eq!(h3.classes, vec!["quiet"]);
        assert_eq!(h3.element_id.as_deref(), Some("print-guide"));
        assert_eq!(h3.text_snippet.as_deref(), Some("打印 / 保存为 PDF"));
        assert_eq!(
            slice_utf16(html, h3.source_range),
            "<button class=\"quiet\" id=\"print-guide\">打印 / 保存为 PDF</button>"
        );
    }

    #[test]
    fn test_extract_element_hint_ignores_head_style_and_script_regions() {
        let html = "<!DOCTYPE html>\n\
<html>\n\
<head>\n\
  <title>测试文档</title>\n\
  <style>\n\
    body { font-size: 14px; }\n\
  </style>\n\
</head>\n\
<body>\n\
  <!-- 这是 HTML 注释 -->\n\
  <script>\n\
    console.log(\"hello\");\n\
  </script>\n\
  <p>正文内容</p>\n\
</body>\n\
</html>";

        let title_range = find_utf16_range(html, "测试文档");
        assert!(SourceLocator::extract_element_hint(html, title_range.location).is_none());

        let style_range = find_utf16_range(html, "font-size");
        assert!(SourceLocator::extract_element_hint(html, style_range.location).is_none());

        let comment_range = find_utf16_range(html, "HTML 注释");
        assert!(SourceLocator::extract_element_hint(html, comment_range.location).is_none());

        let script_range = find_utf16_range(html, "console.log");
        assert!(SourceLocator::extract_element_hint(html, script_range.location).is_none());

        let p_range = find_utf16_range(html, "正文内容");
        let p_hint = SourceLocator::extract_element_hint(html, p_range.location)
            .expect("body paragraph should resolve");
        assert_eq!(p_hint.tag, "p");
    }

    #[test]
    fn test_extract_element_hint_handles_self_closing_image_tag() {
        let html = "<div class=\"gallery\">\n\
  <img class=\"hero-img\" src=\"a.png\" alt=\"示例\">\n\
</div>";
        let img_range = find_utf16_range(html, "<img class=\"hero-img\" src=\"a.png\" alt=\"示例\">");
        let hint = SourceLocator::extract_element_hint(html, img_range.location + 10)
            .expect("img hint should exist");
        assert_eq!(hint.tag, "img");
        assert_eq!(hint.classes, vec!["hero-img"]);
        assert_eq!(hint.text_snippet, None);
        assert_eq!(hint.source_range, img_range);
    }
}
