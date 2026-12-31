use regex::Regex;
use serde::{Deserialize, Serialize};
use std::collections::{BTreeMap, HashSet};
use std::sync::OnceLock;

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct StyleBlock {
    pub id: String,
    pub index: usize,
    pub open_tag: String,
    pub css: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CSSVariable {
    pub name: String,
    pub value: String,
    pub is_color: bool,
}

impl CSSVariable {
    pub fn id(&self) -> &str {
        &self.name
    }
}

fn style_extract_regex() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| {
        Regex::new(r"(?i)(<style\b([^>]*)>)([\s\S]*?)</style\s*>")
            .expect("valid style_extract regex")
    })
}

fn style_replace_regex() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| {
        Regex::new(r"(?i)(<style\b[^>]*>)([\s\S]*?)(</style\s*>)")
            .expect("valid style_replace regex")
    })
}

fn head_close_regex() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| Regex::new(r"(?i)</head\s*>").expect("valid head_close regex"))
}

fn id_attr_regex() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| {
        Regex::new(r#"(?i)\bid=["']?([^"'\s>]+)["']?"#).expect("valid id_attr regex")
    })
}

fn root_decl_regex() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| {
        Regex::new(r"(--[a-zA-Z0-9_-]+)\s*:\s*([^;}\n]+)").expect("valid root_decl regex")
    })
}

fn is_css_ident_byte(b: u8) -> bool {
    b.is_ascii_alphanumeric() || b == b'_' || b == b'-'
}

fn contains_root_selector(selector: &str) -> bool {
    let bytes = selector.as_bytes();
    for (start, _) in selector.match_indices(":root") {
        let before_ok = start == 0 || !is_css_ident_byte(bytes[start - 1]);
        let end = start + ":root".len();
        let after_ok = end == bytes.len() || !is_css_ident_byte(bytes[end]);
        if before_ok && after_ok {
            return true;
        }
    }
    false
}

pub struct StyleBlockManager;

impl StyleBlockManager {
    pub fn extract_style_blocks(head_section: &str) -> Vec<StyleBlock> {
        let mut blocks = Vec::new();
        for (index, caps) in style_extract_regex().captures_iter(head_section).enumerate() {
            let Some(open_tag_m) = caps.get(1) else {
                continue;
            };
            let Some(attr_m) = caps.get(2) else {
                continue;
            };
            let Some(content_m) = caps.get(3) else {
                continue;
            };

            let open_tag = open_tag_m.as_str().to_string();
            let attributes = attr_m.as_str();
            let css = content_m.as_str().to_string();
            let id = Self::extract_id(attributes).unwrap_or_else(|| format!("style-{}", index));

            blocks.push(StyleBlock {
                id,
                index,
                open_tag,
                css,
            });
        }
        blocks
    }

    pub fn replace_style_block(head_section: &str, target_index: usize, new_css: &str) -> String {
        let mut result = String::with_capacity(head_section.len() + new_css.len());
        let mut current_index = 0usize;

        for (match_idx, caps) in style_replace_regex().captures_iter(head_section).enumerate() {
            let Some(full_m) = caps.get(0) else {
                continue;
            };
            let Some(open_m) = caps.get(1) else {
                continue;
            };
            let Some(close_m) = caps.get(3) else {
                continue;
            };

            result.push_str(&head_section[current_index..full_m.start()]);
            if match_idx == target_index {
                result.push_str(open_m.as_str());
                result.push_str(new_css);
                result.push_str(close_m.as_str());
            } else {
                result.push_str(full_m.as_str());
            }
            current_index = full_m.end();
        }

        result.push_str(&head_section[current_index..]);
        result
    }

    pub fn replace_style_blocks(head_section: &str, new_css_list: &[String]) -> String {
        let mut current_head = head_section.to_string();
        for (index, new_css) in new_css_list.iter().enumerate() {
            current_head = Self::replace_style_block(&current_head, index, new_css);
        }
        current_head
    }

    pub fn append_style_block(head_section: &str, css: &str, id: Option<&str>) -> String {
        let id_attr = match id {
            Some(id_val) => format!(" id=\"{}\"", id_val),
            None => String::new(),
        };
        let new_style_tag = format!("\n  <style{}>\n{}\n  </style>\n", id_attr, css);

        if let Some(m) = head_close_regex().find(head_section) {
            let mut updated = String::with_capacity(head_section.len() + new_style_tag.len());
            updated.push_str(&head_section[..m.start()]);
            updated.push_str(&new_style_tag);
            updated.push_str(&head_section[m.start()..]);
            return updated;
        }

        format!("{}{}", head_section, new_style_tag)
    }

    fn extract_id(attributes: &str) -> Option<String> {
        id_attr_regex()
            .captures(attributes)
            .and_then(|caps| caps.get(1))
            .map(|m| m.as_str().to_string())
    }

    pub fn is_color_value(s: &str) -> bool {
        let trimmed = s.trim();
        if let Some(hex) = trimmed.strip_prefix('#') {
            let len = hex.len();
            if (len == 3 || len == 4 || len == 6 || len == 8)
                && hex.bytes().all(|b| b.is_ascii_hexdigit())
            {
                return true;
            }
        }
        let lower = trimmed.to_ascii_lowercase();
        lower.starts_with("rgb(")
            || lower.starts_with("rgba(")
            || lower.starts_with("hsl(")
            || lower.starts_with("hsla(")
    }

    pub fn extract_root_variables(head_section: &str) -> Vec<CSSVariable> {
        let blocks = Self::extract_style_blocks(head_section);
        let mut result = Vec::new();
        let mut seen = HashSet::new();
        let decl_re = root_decl_regex();

        for block in blocks {
            let body_ranges = Self::find_top_level_root_body_ranges(&block.css);
            for (start, end) in body_ranges {
                let body = &block.css[start..end];
                let body_bytes = body.as_bytes();
                for caps in decl_re.captures_iter(body) {
                    let Some(name_m) = caps.get(1) else {
                        continue;
                    };
                    let Some(val_m) = caps.get(2) else {
                        continue;
                    };
                    if name_m.start() > 0 && is_css_ident_byte(body_bytes[name_m.start() - 1]) {
                        continue;
                    }
                    let name = name_m.as_str().to_string();
                    let val = val_m.as_str().trim().to_string();
                    if seen.insert(name.clone()) {
                        let is_color = Self::is_color_value(&val);
                        result.push(CSSVariable {
                            name,
                            value: val,
                            is_color,
                        });
                    }
                }
            }
        }

        result
    }

    pub fn update_root_variable(head_section: &str, name: &str, new_value: &str) -> String {
        let blocks = Self::extract_style_blocks(head_section);
        if blocks.is_empty() {
            return head_section.to_string();
        }

        let pattern = format!(r"({}\s*:\s*)([^;}}\n]+)", regex::escape(name));
        let Ok(re) = Regex::new(&pattern) else {
            return head_section.to_string();
        };

        let mut current_head = head_section.to_string();

        for block in blocks {
            let mut css = block.css;
            let body_ranges = Self::find_top_level_root_body_ranges(&css);
            if body_ranges.is_empty() {
                continue;
            }

            let mut block_modified = false;

            for (body_start, body_end) in body_ranges.into_iter().rev() {
                let val_ranges: Vec<(usize, usize)> = {
                    let body = &css[body_start..body_end];
                    let body_bytes = body.as_bytes();
                    re.captures_iter(body)
                        .filter_map(|caps| {
                            let m1 = caps.get(1)?;
                            let m2 = caps.get(2)?;
                            if m1.start() > 0 && is_css_ident_byte(body_bytes[m1.start() - 1]) {
                                return None;
                            }
                            Some((body_start + m2.start(), body_start + m2.end()))
                        })
                        .collect()
                };

                for (v_start, v_end) in val_ranges.into_iter().rev() {
                    css.replace_range(v_start..v_end, new_value);
                    block_modified = true;
                }
            }

            if block_modified {
                current_head = Self::replace_style_block(&current_head, block.index, &css);
            }
        }

        current_head
    }

    pub fn upsert_class_rule(
        head_section: &str,
        class_name: &str,
        declarations: &BTreeMap<String, String>,
    ) -> String {
        let trimmed_class = class_name.trim();
        let clean_class = trimmed_class.strip_prefix('.').unwrap_or(trimmed_class);
        if clean_class.is_empty() || declarations.is_empty() {
            return head_section.to_string();
        }

        let blocks = Self::extract_style_blocks(head_section);
        if blocks.is_empty() {
            let decl_lines: Vec<String> = declarations
                .iter()
                .map(|(k, v)| format!("  {}: {};", k, v))
                .collect();
            let rule_css = format!(".{} {{\n{}\n}}\n", clean_class, decl_lines.join("\n"));
            return Self::append_style_block(head_section, &rule_css, None);
        }

        let Some(last_block) = blocks.last() else {
            return head_section.to_string();
        };
        let mut last_css = last_block.css.clone();

        let class_pattern = format!(r"\.{}\s*\{{([^}}]*)\}}", regex::escape(clean_class));
        let Ok(class_re) = Regex::new(&class_pattern) else {
            return head_section.to_string();
        };

        let last_css_bytes = last_css.as_bytes();
        let matched_body_range = class_re.captures_iter(&last_css).find_map(|caps| {
            let full_m = caps.get(0)?;
            let body_m = caps.get(1)?;
            let before_ok = full_m.start() == 0 || !is_css_ident_byte(last_css_bytes[full_m.start() - 1]);
            let class_end = full_m.start() + 1 + clean_class.len();
            let after_ok = class_end >= last_css_bytes.len() || !is_css_ident_byte(last_css_bytes[class_end]);
            if before_ok && after_ok {
                Some((body_m.start(), body_m.end()))
            } else {
                None
            }
        });

        if let Some((body_start, body_end)) = matched_body_range {
            let mut updated_body = last_css[body_start..body_end].to_string();
            for (key, val) in declarations {
                let prop_pattern = format!(r"({}\s*:\s*)([^;}}\n]+)", regex::escape(key));
                let Ok(prop_re) = Regex::new(&prop_pattern) else {
                    continue;
                };

                let val_range = {
                    let body_bytes = updated_body.as_bytes();
                    prop_re.captures_iter(&updated_body).find_map(|caps| {
                        let m1 = caps.get(1)?;
                        let m2 = caps.get(2)?;
                        if m1.start() > 0 && is_css_ident_byte(body_bytes[m1.start() - 1]) {
                            return None;
                        }
                        Some((m2.start(), m2.end()))
                    })
                };

                if let Some((v_start, v_end)) = val_range {
                    updated_body.replace_range(v_start..v_end, val);
                } else {
                    let trimmed = updated_body.trim();
                    if !trimmed.is_empty() && !trimmed.ends_with(';') {
                        updated_body.push(';');
                    }
                    if !updated_body.ends_with('\n') {
                        updated_body.push('\n');
                    }
                    updated_body.push_str(&format!("  {}: {};\n", key, val));
                }
            }
            last_css.replace_range(body_start..body_end, &updated_body);
            Self::replace_style_block(head_section, last_block.index, &last_css)
        } else {
            let decl_lines: Vec<String> = declarations
                .iter()
                .map(|(k, v)| format!("  {}: {};", k, v))
                .collect();
            let rule_css = format!(".{} {{\n{}\n}}\n", clean_class, decl_lines.join("\n"));
            if !last_css.is_empty() && !last_css.ends_with('\n') {
                last_css.push('\n');
            }
            if !last_css.is_empty() && !last_css.ends_with("\n\n") {
                last_css.push('\n');
            }
            last_css.push_str(&rule_css);
            Self::replace_style_block(head_section, last_block.index, &last_css)
        }
    }

    fn find_top_level_root_body_ranges(css: &str) -> Vec<(usize, usize)> {
        let mut ranges = Vec::new();
        let bytes = css.as_bytes();
        let len = bytes.len();
        let mut index = 0usize;
        let mut depth = 0usize;
        let mut in_comment = false;
        let mut selector_buffer = String::new();

        while index < len {
            if in_comment {
                if bytes[index..].starts_with(b"*/") {
                    in_comment = false;
                    index += 2;
                } else {
                    index += 1;
                }
                continue;
            } else if bytes[index..].starts_with(b"/*") {
                in_comment = true;
                index += 2;
                continue;
            }

            if bytes[index] == b'"' || bytes[index] == b'\'' {
                let quote = bytes[index];
                index += 1;
                while index < len {
                    if bytes[index] == b'\\' {
                        index += 1;
                        if index < len {
                            let ch_len = css[index..].chars().next().map_or(1, |c| c.len_utf8());
                            index += ch_len;
                        }
                    } else if bytes[index] == quote {
                        index += 1;
                        break;
                    } else {
                        index += 1;
                    }
                }
                continue;
            }

            let b = bytes[index];
            if b == b'{' {
                if depth == 0 {
                    let trimmed_sel = selector_buffer.trim();
                    let is_root = contains_root_selector(trimmed_sel);

                    let body_start = index + 1;
                    let mut inner_depth = 1usize;
                    let mut scan_idx = body_start;
                    let mut inner_comment = false;
                    let mut closed = false;

                    while scan_idx < len && inner_depth > 0 {
                        if inner_comment {
                            if bytes[scan_idx..].starts_with(b"*/") {
                                inner_comment = false;
                                scan_idx += 2;
                            } else {
                                scan_idx += 1;
                            }
                            continue;
                        } else if bytes[scan_idx..].starts_with(b"/*") {
                            inner_comment = true;
                            scan_idx += 2;
                            continue;
                        }

                        if bytes[scan_idx] == b'"' || bytes[scan_idx] == b'\'' {
                            let q = bytes[scan_idx];
                            scan_idx += 1;
                            while scan_idx < len {
                                if bytes[scan_idx] == b'\\' {
                                    scan_idx += 1;
                                    if scan_idx < len {
                                        let ch_len =
                                            css[scan_idx..].chars().next().map_or(1, |c| c.len_utf8());
                                        scan_idx += ch_len;
                                    }
                                } else if bytes[scan_idx] == q {
                                    scan_idx += 1;
                                    break;
                                } else {
                                    scan_idx += 1;
                                }
                            }
                            continue;
                        }

                        if bytes[scan_idx] == b'{' {
                            inner_depth += 1;
                            scan_idx += 1;
                        } else if bytes[scan_idx] == b'}' {
                            inner_depth -= 1;
                            if inner_depth == 0 {
                                if is_root {
                                    ranges.push((body_start, scan_idx));
                                }
                                index = scan_idx;
                                closed = true;
                                break;
                            }
                            scan_idx += 1;
                        } else {
                            scan_idx += 1;
                        }
                    }

                    selector_buffer.clear();
                    depth = 0;
                    if closed {
                        index += 1;
                    } else {
                        index += 1;
                    }
                    continue;
                } else {
                    depth += 1;
                    index += 1;
                }
            } else if b == b'}' {
                depth = depth.saturating_sub(1);
                selector_buffer.clear();
                index += 1;
            } else if b == b';' && depth == 0 {
                selector_buffer.clear();
                index += 1;
            } else if depth == 0 {
                let ch = css[index..].chars().next().expect("valid UTF-8 boundary");
                selector_buffer.push(ch);
                index += ch.len_utf8();
            } else {
                index += 1;
            }
        }

        ranges
    }
}

#[cfg(test)]
mod tests {
    use super::StyleBlockManager;
    use std::collections::BTreeMap;

    #[test]
    fn test_extract_style_blocks() {
        let head_section = r#"<head>
  <meta charset="utf-8">
  <style id="theme-vars">
    :root { --bg: #fff; }
  </style>
  <title>测试</title>
  <style type="text/css">
    body { margin: 0; }
  </style>
</head>"#;

        let blocks = StyleBlockManager::extract_style_blocks(head_section);
        assert_eq!(blocks.len(), 2);

        assert_eq!(blocks[0].id, "theme-vars");
        assert!(blocks[0].css.contains("--bg: #fff;"));

        assert_eq!(blocks[1].id, "style-1");
        assert!(blocks[1].css.contains("body { margin: 0; }"));
    }

    #[test]
    fn test_replace_style_block() {
        let head_section = r#"<head>
  <style id="base">:root { --accent: blue; }</style>
  <style id="components">.btn { padding: 4px; }</style>
</head>"#;

        let updated = StyleBlockManager::replace_style_block(
            head_section,
            1,
            ".btn { padding: 8px; border-radius: 4px; }",
        );

        assert!(updated.contains(r#"<style id="base">:root { --accent: blue; }</style>"#));
        assert!(updated.contains(
            r#"<style id="components">.btn { padding: 8px; border-radius: 4px; }</style>"#
        ));
        assert!(!updated.contains("padding: 4px;"));
    }

    #[test]
    fn test_append_style_block() {
        let head_section = r#"<head><meta charset="utf-8"><title>页面</title></head>"#;
        let updated = StyleBlockManager::append_style_block(
            head_section,
            "body { background: #000; }",
            Some("dark-mode"),
        );

        assert!(updated.contains(r#"<style id="dark-mode">"#));
        assert!(updated.contains("body { background: #000; }"));
        assert!(updated.ends_with("</head>"));
    }

    #[test]
    fn test_extract_and_update_root_variables() {
        let head_section = r#"<head>
  <meta charset="utf-8">
  <style id="theme-vars">
    :root { --bg: #ffffff; --accent: #0071e3; --radius: 8px; }
    @media (prefers-color-scheme: dark) { :root { --bg: #1c1c1e; } }
  </style>
</head>"#;

        let vars = StyleBlockManager::extract_root_variables(head_section);
        assert_eq!(vars.len(), 3);

        let bg_var = vars.iter().find(|v| v.name == "--bg").unwrap();
        assert_eq!(bg_var.id(), "--bg");
        assert_eq!(bg_var.value, "#ffffff");
        assert!(bg_var.is_color);

        let accent_var = vars.iter().find(|v| v.name == "--accent").unwrap();
        assert_eq!(accent_var.value, "#0071e3");
        assert!(accent_var.is_color);

        let radius_var = vars.iter().find(|v| v.name == "--radius").unwrap();
        assert_eq!(radius_var.value, "8px");
        assert!(!radius_var.is_color);

        let updated_head =
            StyleBlockManager::update_root_variable(head_section, "--accent", "#2563eb");
        assert!(updated_head.contains("--accent: #2563eb;"));
        assert!(updated_head
            .contains("@media (prefers-color-scheme: dark) { :root { --bg: #1c1c1e; } }"));
        assert!(!updated_head.contains("--accent: #0071e3;"));
    }

    #[test]
    fn test_upsert_class_rule_updates_existing_and_appends_new() {
        let head_section = r#"<head>
  <style>
    .card { padding: 12px; }
  </style>
</head>"#;

        let mut decls1 = BTreeMap::new();
        decls1.insert("padding".to_string(), "20px".to_string());
        decls1.insert("border-radius".to_string(), "12px".to_string());

        let updated = StyleBlockManager::upsert_class_rule(head_section, "card", &decls1);
        assert!(updated.contains("padding: 20px"));
        assert!(updated.contains("border-radius: 12px"));

        let mut decls2 = BTreeMap::new();
        decls2.insert("background-color".to_string(), "#f0f0f0".to_string());

        let with_callout =
            StyleBlockManager::upsert_class_rule(&updated, "callout-custom", &decls2);
        assert!(with_callout.contains(".callout-custom {"));
        assert!(with_callout.contains("background-color: #f0f0f0;"));
        assert!(with_callout.contains("</style>"));

        let empty_head = "<head></head>";
        let mut decls3 = BTreeMap::new();
        decls3.insert("margin".to_string(), "0px".to_string());

        let created = StyleBlockManager::upsert_class_rule(empty_head, "banner", &decls3);
        assert!(created.contains("<style>"));
        assert!(created.contains(".banner {"));
        assert!(created.contains("margin: 0px;"));
        assert!(created.contains("</style>"));
    }

    #[test]
    fn test_css_variable_color_detection() {
        assert!(StyleBlockManager::is_color_value("#fff"));
        assert!(StyleBlockManager::is_color_value("#ffffff"));
        assert!(StyleBlockManager::is_color_value("#ffffff80"));
        assert!(StyleBlockManager::is_color_value("rgb(255, 0, 0)"));
        assert!(StyleBlockManager::is_color_value("rgba(0, 0, 0, 0.5)"));
        assert!(StyleBlockManager::is_color_value("hsl(120, 100%, 50%)"));
        assert!(StyleBlockManager::is_color_value("hsla(120, 100%, 50%, 0.8)"));
        assert!(!StyleBlockManager::is_color_value("16px"));
        assert!(!StyleBlockManager::is_color_value("bold"));
        assert!(!StyleBlockManager::is_color_value("sans-serif"));
    }
}
