use regex::Regex;
use std::sync::OnceLock;

fn md_heading_detect_regex() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| Regex::new(r"^#{1,6}\s").expect("valid md_heading_detect regex"))
}

fn md_list_detect_regex() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| Regex::new(r"^([*+-]|\d+\.)\s").expect("valid md_list_detect regex"))
}

fn md_bold_regex() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| Regex::new(r"\*\*([^*\n]+)\*\*").expect("valid md_bold regex"))
}

fn md_code_regex() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| Regex::new(r"`([^`\n]+)`").expect("valid md_code regex"))
}

fn md_link_regex() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| Regex::new(r"\[([^\]\n]+)\]\(([^)\n]+)\)").expect("valid md_link regex"))
}

fn md_del_regex() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| Regex::new(r"~~([^~\n]+)~~").expect("valid md_del regex"))
}

fn md_italic_regex() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| Regex::new(r"\*([^*\n]+)\*").expect("valid md_italic regex"))
}

fn heading_line_regex() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| Regex::new(r"^(#{1,6})\s+(.*)$").expect("valid heading_line regex"))
}

fn task_list_regex() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| Regex::new(r"^[-*+]\s+\[([ xX])\]\s*(.*)$").expect("valid task_list regex"))
}

fn unordered_list_regex() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| Regex::new(r"^[-*+]\s+(.*)$").expect("valid unordered_list regex"))
}

fn ordered_list_regex() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| Regex::new(r"^\d+\.\s+(.*)$").expect("valid ordered_list regex"))
}

pub struct MarkdownToHTMLConverter;

impl MarkdownToHTMLConverter {
    pub fn looks_like_markdown(text: &str) -> bool {
        let trimmed = text.trim();
        if trimmed.is_empty() {
            return false;
        }

        if trimmed.starts_with('<') && trimmed.contains('>') {
            return false;
        }

        if trimmed.contains("```") {
            return true;
        }

        let normalized = trimmed.replace("\r\n", "\n").replace('\r', "\n");
        for line in normalized.split('\n') {
            let line_trimmed = line.trim();
            if line_trimmed.is_empty() {
                continue;
            }

            if md_heading_detect_regex().is_match(line_trimmed) {
                return true;
            }

            if md_list_detect_regex().is_match(line_trimmed) {
                return true;
            }

            if line_trimmed.starts_with("> ") || line_trimmed == ">" {
                return true;
            }
        }

        if md_bold_regex().is_match(trimmed)
            || md_code_regex().is_match(trimmed)
            || md_link_regex().is_match(trimmed)
        {
            return true;
        }

        false
    }

    pub fn convert(markdown: &str) -> String {
        let normalized = markdown.replace("\r\n", "\n").replace('\r', "\n");
        let lines: Vec<&str> = normalized.split('\n').collect();
        let mut result_blocks: Vec<String> = Vec::new();

        let mut i = 0usize;
        while i < lines.len() {
            let raw_line = lines[i];
            let trimmed = raw_line.trim();

            if trimmed.is_empty() {
                i += 1;
                continue;
            }

            // 1. 围栏代码块
            if trimmed.starts_with("```") {
                let mut code_lines: Vec<&str> = Vec::new();
                i += 1;
                while i < lines.len() {
                    let c_line = lines[i];
                    if c_line.trim().starts_with("```") {
                        i += 1;
                        break;
                    }
                    code_lines.push(c_line);
                    i += 1;
                }
                let code_content = Self::escape_html(&code_lines.join("\n"));
                result_blocks.push(format!("<pre><code>{}</code></pre>", code_content));
                continue;
            }

            // 2. ATX 标题 (#..######)
            if let Some((level, text)) = Self::match_heading(trimmed) {
                let inline_html = Self::parse_inline(&text);
                result_blocks.push(format!("<h{}>{}</h{}>", level, inline_html, level));
                i += 1;
                continue;
            }

            // 3. 分割线 (--- / *** / ___)
            if Self::is_horizontal_rule(trimmed) {
                result_blocks.push("<hr>".to_string());
                i += 1;
                continue;
            }

            // 4. 引用块 (连续 > 行)
            if Self::is_blockquote_line(trimmed) {
                let mut quote_lines: Vec<String> = Vec::new();
                while i < lines.len() {
                    let q_trimmed = lines[i].trim();
                    if Self::is_blockquote_line(q_trimmed) {
                        if let Some(rest) = q_trimmed.strip_prefix("> ") {
                            quote_lines.push(rest.to_string());
                        } else if let Some(rest) = q_trimmed.strip_prefix('>') {
                            quote_lines.push(rest.trim().to_string());
                        }
                        i += 1;
                    } else {
                        break;
                    }
                }
                let quote_text = quote_lines.join("\n");
                let inline_html = Self::parse_inline(&quote_text);
                result_blocks.push(format!("<blockquote><p>{}</p></blockquote>", inline_html));
                continue;
            }

            // 5. 待办列表 (- [ ] / - [x] / - [X])
            if Self::is_task_list_item(trimmed) {
                let mut task_items_html: Vec<String> = Vec::new();
                while i < lines.len() {
                    let t_trimmed = lines[i].trim();
                    let Some((checked, content)) = Self::parse_task_list_item(t_trimmed) else {
                        break;
                    };
                    let check_attr = if checked { " checked" } else { "" };
                    let inline_html = Self::parse_inline(&content);
                    task_items_html.push(format!(
                        "<li><input type=\"checkbox\"{}> {}</li>",
                        check_attr, inline_html
                    ));
                    i += 1;
                }
                result_blocks.push(format!(
                    "<ul class=\"task-list\">{}</ul>",
                    task_items_html.join("")
                ));
                continue;
            }

            // 6. 无序列表 (- / * / +)
            if Self::is_unordered_list_item(trimmed) {
                let mut list_items_html: Vec<String> = Vec::new();
                while i < lines.len() {
                    let u_trimmed = lines[i].trim();
                    if Self::is_task_list_item(u_trimmed) {
                        break;
                    }
                    let Some(content) = Self::parse_unordered_list_item(u_trimmed) else {
                        break;
                    };
                    let inline_html = Self::parse_inline(&content);
                    list_items_html.push(format!("<li>{}</li>", inline_html));
                    i += 1;
                }
                result_blocks.push(format!("<ul>{}</ul>", list_items_html.join("")));
                continue;
            }

            // 7. 有序列表 (1. )
            if Self::is_ordered_list_item(trimmed) {
                let mut list_items_html: Vec<String> = Vec::new();
                while i < lines.len() {
                    let o_trimmed = lines[i].trim();
                    let Some(content) = Self::parse_ordered_list_item(o_trimmed) else {
                        break;
                    };
                    let inline_html = Self::parse_inline(&content);
                    list_items_html.push(format!("<li>{}</li>", inline_html));
                    i += 1;
                }
                result_blocks.push(format!("<ol>{}</ol>", list_items_html.join("")));
                continue;
            }

            // 8. 普通段落 (连续非空普通行)
            let mut paragraph_lines: Vec<&str> = Vec::new();
            while i < lines.len() {
                let p_line = lines[i];
                let p_trimmed = p_line.trim();
                if p_trimmed.is_empty()
                    || p_trimmed.starts_with("```")
                    || Self::match_heading(p_trimmed).is_some()
                    || Self::is_horizontal_rule(p_trimmed)
                    || Self::is_blockquote_line(p_trimmed)
                    || Self::is_task_list_item(p_trimmed)
                    || Self::is_unordered_list_item(p_trimmed)
                    || Self::is_ordered_list_item(p_trimmed)
                {
                    break;
                }
                paragraph_lines.push(p_line);
                i += 1;
            }
            if !paragraph_lines.is_empty() {
                let p_content = paragraph_lines.join("\n");
                let inline_html = Self::parse_inline(&p_content);
                result_blocks.push(format!("<p>{}</p>", inline_html));
            }
        }

        result_blocks.join("\n")
    }

    pub fn parse_inline(text: &str) -> String {
        // 1. 先进行基础 HTML 转义
        let mut escaped = Self::escape_html(text);

        // 2. 保护行内 `code`，避免内部被后续规则误匹配
        let mut code_snippets: Vec<String> = Vec::new();
        let code_matches: Vec<(usize, usize, usize, usize)> = md_code_regex()
            .captures_iter(&escaped)
            .filter_map(|caps| {
                let full_m = caps.get(0)?;
                let code_m = caps.get(1)?;
                Some((full_m.start(), full_m.end(), code_m.start(), code_m.end()))
            })
            .collect();

        for (full_start, full_end, code_start, code_end) in code_matches.into_iter().rev() {
            let code_content = escaped[code_start..code_end].to_string();
            let placeholder = format!("\x1bCODE_{}\x1b", code_snippets.len());
            code_snippets.push(code_content);
            escaped.replace_range(full_start..full_end, &placeholder);
        }

        // 3. 安全链接解析: [label](url)
        let link_matches: Vec<(usize, usize, usize, usize, usize, usize)> = md_link_regex()
            .captures_iter(&escaped)
            .filter_map(|caps| {
                let full_m = caps.get(0)?;
                let label_m = caps.get(1)?;
                let url_m = caps.get(2)?;
                Some((
                    full_m.start(),
                    full_m.end(),
                    label_m.start(),
                    label_m.end(),
                    url_m.start(),
                    url_m.end(),
                ))
            })
            .collect();

        for (full_start, full_end, label_start, label_end, url_start, url_end) in
            link_matches.into_iter().rev()
        {
            let label = escaped[label_start..label_end].to_string();
            let raw_url = escaped[url_start..url_end].trim().to_string();
            let lower_url = raw_url.to_ascii_lowercase();

            let replacement =
                if lower_url.starts_with("javascript:") || lower_url.starts_with("data:") {
                    label
                } else {
                    format!("<a href=\"{}\">{}</a>", raw_url, label)
                };
            escaped.replace_range(full_start..full_end, &replacement);
        }

        // 4. 粗体: **bold**
        escaped = md_bold_regex()
            .replace_all(&escaped, "<strong>$1</strong>")
            .into_owned();

        // 5. 删除线: ~~del~~
        escaped = md_del_regex()
            .replace_all(&escaped, "<del>$1</del>")
            .into_owned();

        // 6. 斜体: *italic*
        escaped = md_italic_regex()
            .replace_all(&escaped, "<em>$1</em>")
            .into_owned();

        // 7. 还原行内代码
        for (index, code) in code_snippets.iter().enumerate() {
            let placeholder = format!("\x1bCODE_{}\x1b", index);
            escaped = escaped.replace(&placeholder, &format!("<code>{}</code>", code));
        }

        escaped
    }

    fn escape_html(text: &str) -> String {
        text.replace('&', "&amp;")
            .replace('<', "&lt;")
            .replace('>', "&gt;")
    }

    fn match_heading(line: &str) -> Option<(usize, String)> {
        let caps = heading_line_regex().captures(line)?;
        let hashes = caps.get(1)?.as_str();
        let text = caps.get(2)?.as_str().trim().to_string();
        Some((hashes.len(), text))
    }

    fn is_horizontal_rule(line: &str) -> bool {
        let trimmed = line.replace(' ', "");
        let mut chars = trimmed.chars();
        let Some(first) = chars.next() else {
            return false;
        };
        if first != '-' && first != '*' && first != '_' {
            return false;
        }
        trimmed.chars().count() >= 3 && chars.all(|c| c == first)
    }

    fn is_blockquote_line(line: &str) -> bool {
        line.starts_with("> ") || line == ">"
    }

    fn is_task_list_item(line: &str) -> bool {
        task_list_regex().is_match(line)
    }

    fn parse_task_list_item(line: &str) -> Option<(bool, String)> {
        let caps = task_list_regex().captures(line)?;
        let mark = caps.get(1)?.as_str();
        let checked = mark.eq_ignore_ascii_case("x");
        let content = caps.get(2)?.as_str().trim().to_string();
        Some((checked, content))
    }

    fn is_unordered_list_item(line: &str) -> bool {
        unordered_list_regex().is_match(line)
    }

    fn parse_unordered_list_item(line: &str) -> Option<String> {
        let caps = unordered_list_regex().captures(line)?;
        Some(caps.get(1)?.as_str().trim().to_string())
    }

    fn is_ordered_list_item(line: &str) -> bool {
        ordered_list_regex().is_match(line)
    }

    fn parse_ordered_list_item(line: &str) -> Option<String> {
        let caps = ordered_list_regex().captures(line)?;
        Some(caps.get(1)?.as_str().trim().to_string())
    }
}

#[cfg(test)]
mod tests {
    use super::MarkdownToHTMLConverter;

    #[test]
    fn test_looks_like_markdown_detection() {
        assert!(MarkdownToHTMLConverter::looks_like_markdown("## 标题\n- 条目"));
        assert!(MarkdownToHTMLConverter::looks_like_markdown("使用 **粗体** 和 `go test`"));
        assert!(!MarkdownToHTMLConverter::looks_like_markdown("这是一段普通中文句子。"));
        assert!(!MarkdownToHTMLConverter::looks_like_markdown(
            r#"<div class="card"><p>已有 HTML</p></div>"#
        ));
        assert!(!MarkdownToHTMLConverter::looks_like_markdown(""));
        assert!(!MarkdownToHTMLConverter::looks_like_markdown("   \n\t  "));
    }

    #[test]
    fn test_convert_headings_lists_task_lists_and_code_blocks() {
        let input = "## 核心结论\n- [x] 已完成\n- [ ] 待办\n```go\nif a < b && c > d {}\n```";
        let html = MarkdownToHTMLConverter::convert(input);

        assert!(html.contains("<h2>核心结论</h2>"));
        assert!(html.contains(r#"<ul class="task-list">"#));
        assert!(html.contains(r#"<li><input type="checkbox" checked> 已完成</li>"#));
        assert!(html.contains(r#"<li><input type="checkbox"> 待办</li>"#));
        assert!(html.contains("<pre><code>if a &lt; b &amp;&amp; c &gt; d {}</code></pre>"));
    }

    #[test]
    fn test_convert_inline_formatting_and_safe_links() {
        let input = "参考 **重点** 与 `main.go`，见 [文档](https://example.com) 及 [恶意](javascript:alert(1))";
        let html = MarkdownToHTMLConverter::convert(input);

        assert!(html.contains("<strong>重点</strong>"));
        assert!(html.contains("<code>main.go</code>"));
        assert!(html.contains(r#"<a href="https://example.com">文档</a>"#));
        assert!(!html.contains("javascript:"));
        assert!(html.contains("恶意"));
    }

    #[test]
    fn test_convert_blockquote_ordered_list_and_horizontal_rule() {
        let input = "> 这是一段引用文本\n> 第二行引用\n\n---\n\n1. 第一项\n2. 第二项";
        let html = MarkdownToHTMLConverter::convert(input);

        assert!(html.contains("<blockquote><p>这是一段引用文本\n第二行引用</p></blockquote>"));
        assert!(html.contains("<hr>"));
        assert!(html.contains("<ol><li>第一项</li><li>第二项</li></ol>"));
    }
}
