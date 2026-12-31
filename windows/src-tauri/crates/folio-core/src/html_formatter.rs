use regex::Regex;
use std::collections::HashSet;
use std::sync::OnceLock;

fn void_tags() -> &'static HashSet<&'static str> {
    static SET: OnceLock<HashSet<&'static str>> = OnceLock::new();
    SET.get_or_init(|| {
        [
            "area", "base", "br", "col", "embed", "hr", "img", "input", "link", "meta", "param",
            "source", "track", "wbr", "!doctype",
        ]
        .into_iter()
        .collect()
    })
}

fn block_tags() -> &'static HashSet<&'static str> {
    static SET: OnceLock<HashSet<&'static str>> = OnceLock::new();
    SET.get_or_init(|| {
        [
            "html",
            "head",
            "body",
            "div",
            "p",
            "h1",
            "h2",
            "h3",
            "h4",
            "h5",
            "h6",
            "ul",
            "ol",
            "li",
            "table",
            "thead",
            "tbody",
            "tfoot",
            "tr",
            "th",
            "td",
            "blockquote",
            "section",
            "article",
            "header",
            "footer",
            "nav",
            "aside",
            "main",
            "figure",
            "figcaption",
            "details",
            "summary",
            "form",
            "fieldset",
            "hr",
            "title",
            "link",
            "meta",
            "!doctype",
        ]
        .into_iter()
        .collect()
    })
}

fn pre_regex() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| Regex::new(r"(?i)<pre\b[^>]*>[\s\S]*?</pre\s*>").expect("valid pre regex"))
}

fn style_regex() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| {
        Regex::new(r"(?i)<style\b[^>]*>[\s\S]*?</style\s*>").expect("valid style regex")
    })
}

fn script_regex() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| {
        Regex::new(r"(?i)<script\b[^>]*>[\s\S]*?</script\s*>").expect("valid script regex")
    })
}

fn textarea_regex() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| {
        Regex::new(r"(?i)<textarea\b[^>]*>[\s\S]*?</textarea\s*>").expect("valid textarea regex")
    })
}

fn code_regex() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| Regex::new(r"(?i)<code\b[^>]*>[\s\S]*?</code\s*>").expect("valid code regex"))
}

fn comment_regex() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| Regex::new(r"<!--[\s\S]*?-->").expect("valid comment regex"))
}

fn inline_simple_regex() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| {
        Regex::new(
            r"(?i)<(h[1-6]|p|title|summary|li|th|td|a|span|strong|em|b|i|u|mark)\b([^>]*)>([^<\r\n]+)</([a-z0-9]+)>",
        )
        .expect("valid inline_simple regex")
    })
}

fn token_regex() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| Regex::new(r"(<[^>]+>|___FOLIO_[A-Z0-9_]+___)").expect("valid token regex"))
}

pub struct HTMLFormatter;

impl HTMLFormatter {
    pub fn format(html: &str) -> String {
        Self::format_with_indent(html, "  ")
    }

    pub fn format_with_indent(html: &str, indent_string: &str) -> String {
        let mut working_html = html.to_string();
        let mut protected_list: Vec<(String, String)> = Vec::new();
        let mut prot_index = 0usize;

        // 1. Protect 6 classes of blocks in exact order
        Self::protect_pattern(
            pre_regex(),
            &mut working_html,
            &mut protected_list,
            &mut prot_index,
        );
        Self::protect_pattern(
            style_regex(),
            &mut working_html,
            &mut protected_list,
            &mut prot_index,
        );
        Self::protect_pattern(
            script_regex(),
            &mut working_html,
            &mut protected_list,
            &mut prot_index,
        );
        Self::protect_pattern(
            textarea_regex(),
            &mut working_html,
            &mut protected_list,
            &mut prot_index,
        );
        Self::protect_pattern(
            code_regex(),
            &mut working_html,
            &mut protected_list,
            &mut prot_index,
        );
        Self::protect_pattern(
            comment_regex(),
            &mut working_html,
            &mut protected_list,
            &mut prot_index,
        );

        // 2. Collapse simple single-line elements without backreferences
        let mut inline_matches: Vec<(usize, usize)> = Vec::new();
        let mut last_end = 0usize;
        for caps in inline_simple_regex().captures_iter(&working_html) {
            let Some(full_m) = caps.get(0) else {
                continue;
            };
            let Some(open_m) = caps.get(1) else {
                continue;
            };
            let Some(close_m) = caps.get(4) else {
                continue;
            };
            if full_m.start() < last_end {
                continue;
            }
            if open_m.as_str().eq_ignore_ascii_case(close_m.as_str()) {
                inline_matches.push((full_m.start(), full_m.end()));
                last_end = full_m.end();
            }
        }

        for (start, end) in inline_matches.into_iter().rev() {
            let token = format!("___FOLIO_INLINE_{}___", prot_index);
            prot_index += 1;
            let original = working_html[start..end].to_string();
            protected_list.push((token.clone(), original));
            working_html.replace_range(start..end, &token);
        }

        // 3. Tokenize by tags and text
        let mut lines: Vec<String> = Vec::new();
        let mut indent_level = 0usize;
        let mut last_index = 0usize;
        let v_tags = void_tags();
        let b_tags = block_tags();

        for m in token_regex().find_iter(&working_html) {
            let between = working_html[last_index..m.start()].trim();
            if !between.is_empty() {
                lines.push(format!("{}{}", indent_string.repeat(indent_level), between));
            }

            let token = m.as_str();
            last_index = m.end();

            if token.starts_with("___FOLIO_") {
                lines.push(format!("{}{}", indent_string.repeat(indent_level), token));
                continue;
            }

            let (tag_name, is_closing, is_self_closing) = Self::parse_tag(token);

            if is_closing {
                if b_tags.contains(tag_name.as_str()) {
                    indent_level = indent_level.saturating_sub(1);
                }
                lines.push(format!("{}{}", indent_string.repeat(indent_level), token));
            } else if is_self_closing || v_tags.contains(tag_name.as_str()) {
                lines.push(format!("{}{}", indent_string.repeat(indent_level), token));
            } else {
                lines.push(format!("{}{}", indent_string.repeat(indent_level), token));
                if b_tags.contains(tag_name.as_str()) {
                    indent_level += 1;
                }
            }
        }

        let trailing_text = working_html[last_index..].trim();
        if !trailing_text.is_empty() {
            lines.push(format!(
                "{}{}",
                indent_string.repeat(indent_level),
                trailing_text
            ));
        }

        let formatted = lines.join("\n");

        // 4. Restore protected blocks in reverse order
        Self::restore_protected(&formatted, &protected_list)
    }

    fn protect_pattern(
        regex: &Regex,
        text: &mut String,
        list: &mut Vec<(String, String)>,
        counter: &mut usize,
    ) {
        let ranges: Vec<(usize, usize)> = regex.find_iter(text).map(|m| (m.start(), m.end())).collect();
        for (start, end) in ranges.into_iter().rev() {
            let token = format!("___FOLIO_PROT_{}___", *counter);
            *counter += 1;
            let original = text[start..end].to_string();
            list.push((token.clone(), original));
            text.replace_range(start..end, &token);
        }
    }

    fn restore_protected(text: &str, list: &[(String, String)]) -> String {
        let mut restored = text.to_string();
        for (token, original) in list.iter().rev() {
            restored = restored.replace(token, original);
        }
        restored
    }

    fn parse_tag(tag: &str) -> (String, bool, bool) {
        let mut trimmed = tag.trim();
        if !trimmed.starts_with('<') || !trimmed.ends_with('>') {
            return (String::new(), false, false);
        }

        trimmed = trimmed[1..trimmed.len() - 1].trim();

        let is_self_closing = trimmed.ends_with('/');
        if is_self_closing {
            trimmed = trimmed[..trimmed.len() - 1].trim();
        }

        let is_closing = trimmed.starts_with('/');
        if is_closing {
            trimmed = trimmed[1..].trim();
        }

        let name = trimmed
            .split_whitespace()
            .next()
            .map(|s| s.to_ascii_lowercase())
            .unwrap_or_default();
        (name, is_closing, is_self_closing)
    }
}

#[cfg(test)]
mod tests {
    use super::HTMLFormatter;

    #[test]
    fn test_basic_indentation() {
        let unformatted =
            "<html><head><title>Test</title></head><body><div><p>Hello</p></div></body></html>";
        let formatted = HTMLFormatter::format_with_indent(unformatted, "  ");

        assert!(formatted.contains("<html>"));
        assert!(formatted.contains("  <head>"));
        assert!(formatted.contains("    <title>Test</title>"));
        assert!(formatted.contains("  <body>"));
        assert!(formatted.contains("    <div>"));
        assert!(formatted.contains("      <p>Hello</p>"));
    }

    #[test]
    fn test_pre_and_code_whitespace_strictly_preserved() {
        let exact_code = "func calculateSum(a: Int, b: Int) -> Int {\n    // Indented comment\n    let result = a + b\n    return result\n}";

        let html_with_pre = format!(
            "<div>\n  <p>代码示例：</p>\n  <pre><code class=\"swift\">{}</code></pre>\n  <p>结束</p>\n</div>",
            exact_code
        );

        let formatted = HTMLFormatter::format_with_indent(&html_with_pre, "  ");
        assert!(formatted.contains(exact_code));
    }

    #[test]
    fn test_style_and_script_preserved() {
        let exact_css = ":root {\n  --custom-var: 42px;\n}";
        let html = format!("<head><style>{}</style></head>", exact_css);
        let formatted = HTMLFormatter::format(&html);

        assert!(formatted.contains(exact_css));
    }

    #[test]
    fn test_nested_and_sequential_protected_blocks_restoration() {
        let snippet1 = "let a = 1 < 2 && 3 > 2;";
        let snippet2 = "/* nested style rule */\nbody > main { color: #333; }";
        let snippet3 = "<textarea>Line 1\n  Line 2\nLine 3</textarea>";

        let raw = format!(
            "<html><head><style>{}</style></head><body><pre><code>{}</code></pre>{}<!-- comment with > and < --></body></html>",
            snippet2, snippet1, snippet3
        );

        let formatted = HTMLFormatter::format(&raw);

        assert!(formatted.contains(snippet1));
        assert!(formatted.contains(snippet2));
        assert!(formatted.contains(snippet3));
        assert!(formatted.contains("<!-- comment with > and < -->"));
        assert!(!formatted.contains("___FOLIO_PROT_"));
        assert!(!formatted.contains("___FOLIO_INLINE_"));
    }
}
