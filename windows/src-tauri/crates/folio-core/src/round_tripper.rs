use crate::model::HtmlDocumentModel;
use regex::{Captures, Regex};
use std::collections::HashMap;
use std::sync::OnceLock;

pub struct HtmlRoundTripper;

fn body_open_regex() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| Regex::new(r"(?i)<body(\s[^>]*)?>").expect("valid body_open regex"))
}

fn body_close_regex() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| Regex::new(r"(?i)</body\s*>").expect("valid body_close regex"))
}

fn html_open_regex() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| Regex::new(r"(?i)<html(\s[^>]*)?>").expect("valid html_open regex"))
}

fn head_open_regex() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| Regex::new(r"(?i)<head(\s[^>]*)?>").expect("valid head_open regex"))
}

fn head_close_regex() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| Regex::new(r"(?i)</head\s*>").expect("valid head_close regex"))
}

fn script_regex() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| {
        Regex::new(r"(?i)<script\b[^>]*/>|<script\b[^>]*>[\s\S]*?</script\s*>")
            .expect("valid script regex")
    })
}

fn template_regex() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| {
        Regex::new(
            r#"(?i)<template\s+[^>]*?data-folio-script-id=["']?([^"'\s>]+)["']?[^>]*/>|<template\s+[^>]*?data-folio-script-id=["']?([^"'\s>]+)["']?[^>]*>[\s\S]*?</template\s*>"#,
        )
        .expect("valid template regex")
    })
}

fn ui_root_regex() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| {
        Regex::new(r#"(?i)<div\b[^>]*\bid=["']__folio_ui_root__["'][^>]*>[\s\S]*?</div\s*>"#)
            .expect("valid ui_root regex")
    })
}

fn internal_script_regex() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| {
        Regex::new(
            r#"(?i)<script\b[^>]*\bdata-folio-internal=["']true["'][^>]*>[\s\S]*?</script\s*>"#,
        )
        .expect("valid internal_script regex")
    })
}

fn chrome_store_regex() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| {
        Regex::new(
            r#"(?i)<template[^>]*id\s*=\s*["']__folio_pristine_chrome_store__["'][^>]*>[\s\S]*?</template\s*>"#,
        )
        .expect("valid chrome_store regex")
    })
}

fn data_folio_attr_regex() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| {
        Regex::new(r#"\s+data-folio-[a-zA-Z0-9_-]+(?:=(?:"[^"]*"|'[^']*'|[^\s>]*))?"#)
            .expect("valid data_folio_attr regex")
    })
}

fn contenteditable_attr_regex() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| {
        Regex::new(r#"\s+contenteditable(?:=(?:"[^"]*"|'[^']*'|[^\s>]*))?"#)
            .expect("valid contenteditable_attr regex")
    })
}

fn head_script_open_regex() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| Regex::new(r"(?i)<script(\b[^>]*)>").expect("valid head_script_open regex"))
}

fn script_tag_start_regex() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| Regex::new(r"(?i)<script\b").expect("valid script_tag_start regex"))
}

const CHROME_CAPTURE_SCRIPT: &str = r#"<script data-folio-internal="true">(function(){try{var map=new Map();var entries=[];var idx=0;var nodes=document.querySelectorAll("aside, nav, [popover], #resume-toast, header");for(var i=0;i<nodes.length;i++){var el=nodes[i];if(el.hasAttribute("data-folio-chrome-id")||(el.closest&&el.closest("[data-folio-chrome-id]"))){continue;}var tag=el.tagName?el.tagName.toUpperCase():"";if(tag==="HEADER"){if(el.closest&&el.closest("main, article"))continue;if(!el.querySelector("button, input, select, nav"))continue;}else if(tag==="ASIDE"||tag==="NAV"){var insideMain=el.closest?el.closest("main, article"):null;if(insideMain){var parentAside=el.closest?el.closest("aside"):null;if(!parentAside||insideMain.contains(parentAside))continue;}}var cid="c"+idx;idx++;map.set(cid,el.outerHTML);entries.push([cid,el.outerHTML]);el.setAttribute("data-folio-chrome-id",cid);}window.__folioPristineChrome=map;var store=document.getElementById("__folio_pristine_chrome_store__");if(!store){store=document.createElement("template");store.id="__folio_pristine_chrome_store__";store.setAttribute("data-folio-internal","true");document.documentElement.appendChild(store);}store.textContent=JSON.stringify(entries);}catch(e){}if(document.currentScript){document.currentScript.remove();}})();</script>"#;

fn wrap_fragment_html(body_content: &str) -> String {
    format!(
        "<!DOCTYPE html>\n<html>\n<head>\n  <meta charset=\"utf-8\">\n  <meta name=\"viewport\" content=\"width=device-width, initial-scale=1.0\">\n  <meta name=\"folio-mode\" content=\"edit\">\n  <style>\n    body {{ font-family: -apple-system, BlinkMacSystemFont, \"Segoe UI\", Roboto, Helvetica, Arial, sans-serif; line-height: 1.6; padding: 2rem; color: #1d1d1f; background: #ffffff; }}\n    @media (prefers-color-scheme: dark) {{ body {{ color: #f5f5f7; background: #1c1c1e; }} }}\n  </style>\n</head>\n<body data-folio-fragment=\"true\">\n{}\n</body>\n</html>",
        body_content
    )
}

impl HtmlRoundTripper {
    pub fn decompose(html: &str) -> HtmlDocumentModel {
        let Some(body_open_match) = body_open_regex().find(html) else {
            return HtmlDocumentModel {
                is_fragment: true,
                body_inner_html: html.to_string(),
                raw_original_html: html.to_string(),
                ..Default::default()
            };
        };

        let body_open_start = body_open_match.start();
        let body_open_end = body_open_match.end();

        let search_after_body_open = &html[body_open_end..];
        let Some(last_body_close) = body_close_regex().find_iter(search_after_body_open).last()
        else {
            return HtmlDocumentModel {
                is_fragment: true,
                body_inner_html: html.to_string(),
                raw_original_html: html.to_string(),
                ..Default::default()
            };
        };

        let body_close_start = body_open_end + last_body_close.start();

        let body_open_tag = html[body_open_start..body_open_end].to_string();
        let body_inner_html = html[body_open_end..body_close_start].to_string();
        let trailing = html[body_close_start..].to_string();

        let before_body = &html[..body_open_start];

        let (preamble, html_open_tag, after_html_start) =
            if let Some(html_match) = html_open_regex().find(before_body) {
                (
                    html[..html_match.start()].to_string(),
                    html[html_match.start()..html_match.end()].to_string(),
                    html_match.end(),
                )
            } else {
                (String::new(), String::new(), 0)
            };

        let after_html = &html[after_html_start..body_open_start];

        let mut between_html_and_head = String::new();
        let mut head_section = String::new();
        let between_head_and_body;

        if let Some(head_open_match) = head_open_regex().find(after_html) {
            let head_open_start = after_html_start + head_open_match.start();
            let head_open_end = after_html_start + head_open_match.end();
            let after_head_open = &html[head_open_end..body_open_start];

            if let Some(head_close_match) = head_close_regex().find(after_head_open) {
                let head_close_end = head_open_end + head_close_match.end();
                between_html_and_head = html[after_html_start..head_open_start].to_string();
                head_section = html[head_open_start..head_close_end].to_string();
                between_head_and_body = html[head_close_end..body_open_start].to_string();
            } else {
                between_head_and_body = after_html.to_string();
            }
        } else {
            between_head_and_body = after_html.to_string();
        }

        HtmlDocumentModel {
            is_fragment: false,
            preamble,
            html_open_tag,
            between_html_and_head,
            head_section,
            between_head_and_body,
            body_open_tag,
            body_inner_html,
            trailing,
            script_placeholders: HashMap::new(),
            raw_original_html: html.to_string(),
        }
    }

    pub fn freeze_scripts(html: &str, prefix: &str) -> (String, HashMap<String, String>) {
        let mut result = String::with_capacity(html.len());
        let mut script_map = HashMap::new();
        let mut current_index = 0usize;
        let mut counter = 0usize;

        for m in script_regex().find_iter(html) {
            result.push_str(&html[current_index..m.start()]);
            let script_id = format!("{}{}", prefix, counter);
            counter += 1;
            script_map.insert(script_id.clone(), m.as_str().to_string());
            result.push_str("<template data-folio-script-id=\"");
            result.push_str(&script_id);
            result.push_str("\"></template>");
            current_index = m.end();
        }

        result.push_str(&html[current_index..]);
        (result, script_map)
    }

    pub fn unfreeze_scripts(html: &str, script_map: &HashMap<String, String>) -> String {
        let mut result = String::with_capacity(html.len());
        let mut current_index = 0usize;

        for caps in template_regex().captures_iter(html) {
            let Some(full_match) = caps.get(0) else {
                continue;
            };
            result.push_str(&html[current_index..full_match.start()]);

            let script_id = caps.get(1).or_else(|| caps.get(2)).map(|m| m.as_str());
            if let Some(original_script) = script_id.and_then(|id| script_map.get(id)) {
                result.push_str(original_script);
            } else {
                result.push_str(full_match.as_str());
            }

            current_index = full_match.end();
        }

        result.push_str(&html[current_index..]);
        result
    }

    pub fn clean_editor_artifacts(html: &str) -> String {
        let cleaned = ui_root_regex().replace_all(html, "");
        let cleaned = internal_script_regex().replace_all(&cleaned, "");
        let cleaned = chrome_store_regex().replace_all(&cleaned, "");
        let cleaned = data_folio_attr_regex().replace_all(&cleaned, "");
        let cleaned = contenteditable_attr_regex().replace_all(&cleaned, "");
        cleaned.into_owned()
    }

    pub fn build_editable_html(model: &HtmlDocumentModel) -> (String, HashMap<String, String>) {
        let (frozen_body, script_map) = Self::freeze_scripts(&model.body_inner_html, "s");

        if model.is_fragment {
            return (wrap_fragment_html(&frozen_body), script_map);
        }

        let mut editable_head = model.head_section.clone();
        if !editable_head.is_empty() {
            editable_head = head_script_open_regex()
                .replace_all(&editable_head, |caps: &Captures| {
                    let attrs = caps.get(1).map(|m| m.as_str()).unwrap_or("");
                    format!("<script type=\"text/folio-frozen\"{}>", attrs)
                })
                .into_owned();

            if let Some(m) = head_open_regex().find(&editable_head) {
                editable_head.insert_str(m.end(), "\n  <meta name=\"folio-mode\" content=\"edit\">");
            }
        }

        let full_html = format!(
            "{}{}{}{}{}{}{}{}",
            model.preamble,
            model.html_open_tag,
            model.between_html_and_head,
            editable_head,
            model.between_head_and_body,
            model.body_open_tag,
            frozen_body,
            model.trailing
        );

        (full_html, script_map)
    }

    pub fn build_interactive_editable_html(model: &HtmlDocumentModel) -> String {
        let mut interactive_body = model.body_inner_html.clone();
        if let Some(m) = script_tag_start_regex().find(&interactive_body) {
            interactive_body.insert_str(m.start(), CHROME_CAPTURE_SCRIPT);
        } else {
            interactive_body.push_str(CHROME_CAPTURE_SCRIPT);
        }

        if model.is_fragment {
            return wrap_fragment_html(&interactive_body);
        }

        let mut editable_head = model.head_section.clone();
        if !editable_head.is_empty() {
            if let Some(m) = head_open_regex().find(&editable_head) {
                editable_head.insert_str(m.end(), "\n  <meta name=\"folio-mode\" content=\"edit\">");
            }
        }

        format!(
            "{}{}{}{}{}{}{}{}",
            model.preamble,
            model.html_open_tag,
            model.between_html_and_head,
            editable_head,
            model.between_head_and_body,
            model.body_open_tag,
            interactive_body,
            model.trailing
        )
    }

    pub fn recompose(model: &HtmlDocumentModel, new_body_inner_html: &str) -> String {
        let unfrozen = Self::unfreeze_scripts(new_body_inner_html, &model.script_placeholders);
        let cleaned_body = Self::clean_editor_artifacts(&unfrozen);

        if model.is_fragment {
            return cleaned_body;
        }

        format!(
            "{}{}{}{}{}{}{}{}",
            model.preamble,
            model.html_open_tag,
            model.between_html_and_head,
            model.head_section,
            model.between_head_and_body,
            model.body_open_tag,
            cleaned_body,
            model.trailing
        )
    }
}

#[cfg(test)]
mod tests {
    use super::HtmlRoundTripper;
    use std::path::PathBuf;

    #[test]
    fn test_standard_document_decomposition_and_lossless_recompose() {
        let original_html = "<!DOCTYPE html>\n\
            <html lang=\"zh-CN\" class=\"dark\">\n\
            <head>\n\
              <meta charset=\"utf-8\">\n\
              <title>测试文档</title>\n\
              <style>body { color: red; }</style>\n\
            </head>\n\
            <body class=\"main-body\" data-theme=\"dark\">\n\
              <h1>标题</h1>\n\
              <p>正文内容</p>\n\
            </body>\n\
            </html>\n<!-- trailing comment -->";

        let model = HtmlRoundTripper::decompose(original_html);
        assert!(!model.is_fragment);
        assert!(model.preamble.contains("<!DOCTYPE html>"));
        assert_eq!(model.html_open_tag, "<html lang=\"zh-CN\" class=\"dark\">");
        assert!(model.head_section.contains("<title>测试文档</title>"));
        assert_eq!(
            model.body_open_tag,
            "<body class=\"main-body\" data-theme=\"dark\">"
        );
        assert!(model.body_inner_html.contains("<h1>标题</h1>"));
        assert!(model.trailing.contains("</html>"));
        assert!(model.trailing.contains("<!-- trailing comment -->"));

        let recomposed = HtmlRoundTripper::recompose(&model, &model.body_inner_html);
        assert_eq!(recomposed.as_bytes(), original_html.as_bytes());
    }

    #[test]
    fn test_crlf_line_endings_preserved_losslessly() {
        let crlf_html = "<!DOCTYPE html>\r\n\
            <html>\r\n\
            <head>\r\n\
              <meta charset=\"utf-8\">\r\n\
              <title>CRLF Test</title>\r\n\
            </head>\r\n\
            <body>\r\n\
              <h1>Windows Line Endings</h1>\r\n\
              <p>Line 1\r\nLine 2</p>\r\n\
            </body>\r\n\
            </html>\r\n";

        let model = HtmlRoundTripper::decompose(crlf_html);
        assert!(!model.is_fragment);
        assert!(model.preamble.ends_with("\r\n"));
        assert!(model.head_section.contains("\r\n"));
        assert!(model.body_inner_html.contains("\r\n"));

        let recomposed = HtmlRoundTripper::recompose(&model, &model.body_inner_html);
        assert_eq!(recomposed.as_bytes(), crlf_html.as_bytes());
    }

    #[test]
    fn test_fragment_decomposition_and_recompose() {
        let fragment_html = "<div class=\"card\">\n\
              <h2>片段标题</h2>\n\
              <p>这是纯 HTML 片段，没有 html 或 body 标签。</p>\n\
            </div>";

        let model = HtmlRoundTripper::decompose(fragment_html);
        assert!(model.is_fragment);
        assert_eq!(model.body_inner_html, fragment_html);

        let recomposed = HtmlRoundTripper::recompose(&model, &model.body_inner_html);
        assert_eq!(recomposed, fragment_html);
    }

    #[test]
    fn test_script_freezing_and_restoration() {
        let body_with_scripts = "<p>段落 1</p>\n\
            <script src=\"https://example.com/early.js\" />\n\
            <script>\n\
              const message = \"Hello Folio\";\n\
              console.log(message);\n\
            </script>\n\
            <p>段落 2</p>\n\
            <script src=\"https://example.com/lib.js\" async></script>";

        let (frozen, script_map) = HtmlRoundTripper::freeze_scripts(body_with_scripts, "s");
        assert!(!frozen.contains("<script"));
        assert!(frozen.contains("<template data-folio-script-id=\"s0\"></template>"));
        assert!(frozen.contains("<template data-folio-script-id=\"s1\"></template>"));
        assert!(frozen.contains("<template data-folio-script-id=\"s2\"></template>"));
        assert_eq!(script_map.len(), 3);

        let restored = HtmlRoundTripper::unfreeze_scripts(&frozen, &script_map);
        assert_eq!(restored, body_with_scripts);
    }

    #[test]
    fn test_editor_artifact_cleaning_and_greater_than_preservation() {
        let dirty_body = "<div id=\"__folio_ui_root__\"><button>Floating UI</button></div>\n\
            <script data-folio-internal=\"true\">window.__x=1;</script>\n\
            <template id=\"__folio_pristine_chrome_store__\">[]</template>\n\
            <p data-folio-id=\"p-1\" contenteditable=\"true\" class=\"lead\">正常正文</p>\n\
            <h2 contenteditable=\"false\" data-folio-block=\"h2\">标题</h2>\n\
            <pre><code class=\"language-rust\">\n\
            if a > b && count > 0 {\n\
                return true;\n\
            }\n\
            </code></pre>\n\
            <p>结论：3 > 2 且 alpha > beta</p>";

        let cleaned = HtmlRoundTripper::clean_editor_artifacts(dirty_body);
        assert!(!cleaned.contains("__folio_ui_root__"));
        assert!(!cleaned.contains("data-folio-internal"));
        assert!(!cleaned.contains("__folio_pristine_chrome_store__"));
        assert!(!cleaned.contains("data-folio-id"));
        assert!(!cleaned.contains("data-folio-block"));
        assert!(!cleaned.contains("contenteditable"));
        assert!(cleaned.contains("<p class=\"lead\">正常正文</p>"));
        assert!(cleaned.contains("<h2>标题</h2>"));
        assert!(cleaned.contains("a > b"));
        assert!(cleaned.contains("count > 0"));
        assert!(cleaned.contains("3 > 2"));
        assert!(cleaned.contains("alpha > beta"));
    }

    #[test]
    fn test_sample_summary_fixture_round_trip() {
        let fixture_path = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
            .join("../../../../Fixtures/sample-summary.html");
        assert!(
            fixture_path.exists(),
            "Fixture not found at {:?}",
            fixture_path
        );

        let original_html =
            std::fs::read_to_string(&fixture_path).expect("read sample-summary.html");
        let mut model = HtmlRoundTripper::decompose(&original_html);
        assert!(!model.is_fragment);

        let (editable_html, script_map) = HtmlRoundTripper::build_editable_html(&model);
        assert!(editable_html.contains("<meta name=\"folio-mode\" content=\"edit\">"));
        model.script_placeholders = script_map;

        let (frozen_body, _) = HtmlRoundTripper::freeze_scripts(&model.body_inner_html, "s");

        let edited_body = format!(
            "{}<div id=\"__folio_ui_root__\"><div class=\"folio-floating-toolbar\"></div></div>",
            frozen_body
                .replace(
                    "2026 年度技术与业务复盘总结",
                    "2026 年度技术与业务复盘总结（已更新）"
                )
                .replace(
                    "记录关键成果、架构演进与未来规划",
                    "记录关键成果、架构演进与未来规划（新增备忘说明）"
                )
        );

        let saved_html = HtmlRoundTripper::recompose(&model, &edited_body);
        assert!(saved_html.contains("2026 年度技术与业务复盘总结（已更新）"));
        assert!(saved_html.contains("记录关键成果、架构演进与未来规划（新增备忘说明）"));
        assert!(!saved_html.contains("contenteditable"));
        assert!(!saved_html.contains("__folio_ui_root__"));
        assert!(!saved_html.contains("data-folio-"));
        assert!(saved_html.contains(&model.head_section));

        let undo_html = HtmlRoundTripper::recompose(&model, &frozen_body);
        assert_eq!(undo_html.as_bytes(), original_html.as_bytes());
    }

    #[test]
    fn test_build_editable_html_neutralizes_head_scripts_and_injects_meta() {
        let original_html = "<!DOCTYPE html>\n\
            <html>\n\
            <head data-mode=\"1\">\n\
              <meta charset=\"utf-8\">\n\
              <script id=\"head-js\" defer>console.log('init');</script>\n\
            </head>\n\
            <body>\n\
              <p>Hello</p>\n\
              <script>console.log('body');</script>\n\
            </body>\n\
            </html>";

        let model = HtmlRoundTripper::decompose(original_html);
        let (editable_html, script_map) = HtmlRoundTripper::build_editable_html(&model);

        assert!(editable_html.contains("<meta name=\"folio-mode\" content=\"edit\">"));
        assert!(editable_html.contains("<script type=\"text/folio-frozen\" id=\"head-js\" defer>"));
        assert!(editable_html.contains("<template data-folio-script-id=\"s0\"></template>"));
        assert!(!editable_html.contains("<script>console.log('body');</script>"));
        assert_eq!(script_map.len(), 1);
    }

    #[test]
    fn test_build_interactive_editable_html_preserves_scripts_and_injects_capture_before_first_script(
    ) {
        let original_html = "<!DOCTYPE html>\n\
            <html>\n\
            <head>\n\
              <meta charset=\"utf-8\">\n\
              <title>交互式文档</title>\n\
              <script>console.log(\"head script\");</script>\n\
            </head>\n\
            <body>\n\
              <header><button>收起目录</button></header>\n\
              <aside><nav><a href=\"#s1\">1</a></nav></aside>\n\
              <main><p>正文</p></main>\n\
              <script>initTOC();</script>\n\
            </body>\n\
            </html>";

        let model = HtmlRoundTripper::decompose(original_html);
        let interactive_html = HtmlRoundTripper::build_interactive_editable_html(&model);

        assert!(interactive_html.contains("<meta name=\"folio-mode\" content=\"edit\">"));
        assert!(!interactive_html.contains("text/folio-frozen"));
        assert!(!interactive_html.contains("data-folio-script-id"));
        assert!(interactive_html.contains("<script>initTOC();</script>"));
        assert!(interactive_html.contains("data-folio-internal=\"true\""));

        let capture_pos = interactive_html
            .find("data-folio-internal=\"true\"")
            .expect("capture script must exist");
        let toc_pos = interactive_html
            .find("<script>initTOC();</script>")
            .expect("original body script must exist");
        assert!(capture_pos < toc_pos);
    }
}
