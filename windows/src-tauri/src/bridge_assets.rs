use crate::bridge::ReadingAppearance;
use folio_core::SourceElementHint;
use serde::Serialize;
use std::collections::BTreeMap;

const OVERLAY_CSS: &str = include_str!("../../../Sources/FolioApp/Resources/editor-overlay.css");

const SHARED_JS_MODULES: &[(&str, &str)] = &[
    (
        "folio-icons.js",
        include_str!("../../../Sources/FolioApp/Resources/folio-icons.js"),
    ),
    (
        "folio-dom-utils.js",
        include_str!("../../../Sources/FolioApp/Resources/folio-dom-utils.js"),
    ),
    (
        "folio-selection-bar.js",
        include_str!("../../../Sources/FolioApp/Resources/folio-selection-bar.js"),
    ),
    (
        "folio-block-handles.js",
        include_str!("../../../Sources/FolioApp/Resources/folio-block-handles.js"),
    ),
    (
        "folio-slash-menu.js",
        include_str!("../../../Sources/FolioApp/Resources/folio-slash-menu.js"),
    ),
    (
        "folio-table-editor.js",
        include_str!("../../../Sources/FolioApp/Resources/folio-table-editor.js"),
    ),
    (
        "folio-image-editor.js",
        include_str!("../../../Sources/FolioApp/Resources/folio-image-editor.js"),
    ),
    (
        "folio-lightbox.js",
        include_str!("../../../Sources/FolioApp/Resources/folio-lightbox.js"),
    ),
    (
        "folio-keyboard-ime.js",
        include_str!("../../../Sources/FolioApp/Resources/folio-keyboard-ime.js"),
    ),
    (
        "folio-find.js",
        include_str!("../../../Sources/FolioApp/Resources/folio-find.js"),
    ),
    (
        "folio-reader.js",
        include_str!("../../../Sources/FolioApp/Resources/folio-reader.js"),
    ),
    (
        "folio-design-overlay.js",
        include_str!("../../../Sources/FolioApp/Resources/folio-design-overlay.js"),
    ),
    (
        "editor-runtime.js",
        include_str!("../../../Sources/FolioApp/Resources/editor-runtime.js"),
    ),
];

pub fn overlay_css() -> &'static str {
    OVERLAY_CSS
}

pub fn shared_js_modules() -> &'static [(&'static str, &'static str)] {
    SHARED_JS_MODULES
}

fn json_literal<T: Serialize + ?Sized>(value: &T, fallback: &str) -> String {
    serde_json::to_string(value).unwrap_or_else(|_| fallback.to_string())
}

fn sanitize_finite_f64(value: f64) -> f64 {
    if value.is_finite() {
        value
    } else {
        0.0
    }
}

pub fn build_doc_init_script(
    theme: &str,
    lang: &str,
    reading_appearance: ReadingAppearance,
) -> String {
    let css_json = json_literal(OVERLAY_CSS, "\"\"");
    let theme_json = json_literal(theme, "\"light\"");
    let lang_json = json_literal(lang, "\"en\"");
    let appearance_json = json_literal(reading_appearance.as_str(), "\"original\"");

    let total_js_len: usize = SHARED_JS_MODULES.iter().map(|(_, s)| s.len() + 32).sum();
    let mut script = String::with_capacity(css_json.len() + total_js_len + 2048);

    script.push_str(
        r#"(function() {
  "use strict";
  var __href = String((window.location && window.location.href) || "");
  if (!/^(?:folio-doc:\/\/|https?:\/\/folio-doc\.localhost(?:[:\/?#]|$))/i.test(__href)) {
    return;
  }

  var __capturedPost = null;
  if (window.chrome && window.chrome.webview && typeof window.chrome.webview.postMessage === "function") {
    __capturedPost = window.chrome.webview.postMessage.bind(window.chrome.webview);
  } else if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.folioBridge && typeof window.webkit.messageHandlers.folioBridge.postMessage === "function") {
    __capturedPost = window.webkit.messageHandlers.folioBridge.postMessage.bind(window.webkit.messageHandlers.folioBridge);
  }
  if (__capturedPost) {
    try {
      Object.defineProperty(window, "__FOLIO_POST_HOST__", {
        value: __capturedPost,
        writable: false,
        configurable: false,
        enumerable: false
      });
    } catch (_) {}
  }

  window.__FOLIO_PLATFORM__ = "windows";
"#,
    );

    script.push_str("  window.__FOLIO_OVERLAY_CSS__ = ");
    script.push_str(&css_json);
    script.push_str(";\n");

    script.push_str("  window.__FOLIO_THEME__ = ");
    script.push_str(&theme_json);
    script.push_str(";\n");

    script.push_str("  window.__FOLIO_LANG__ = ");
    script.push_str(&lang_json);
    script.push_str(";\n");

    script.push_str("  window.__FOLIO_READING_APPEARANCE__ = ");
    script.push_str(&appearance_json);
    script.push_str(";\n");

    script.push_str(
        r#"
  document.addEventListener("keydown", function(e) {
    if (!e || e.isComposing || e.keyCode === 229) return;
    if (!(e.ctrlKey && !e.metaKey && !e.altKey)) return;

    var meta = document.querySelector('meta[name="folio-mode"]');
    if (!meta || meta.getAttribute("content") !== "edit") return;

    var rawTarget = (typeof e.composedPath === "function" && e.composedPath().length > 0)
      ? e.composedPath()[0]
      : e.target;
    var el = rawTarget && rawTarget.nodeType === 3 ? rawTarget.parentElement : rawTarget;
    if (rawTarget && rawTarget.id === "__folio_ui_root__") return;
    if (el && el.tagName) {
      var tag = el.tagName.toUpperCase();
      if (tag === "INPUT" || tag === "TEXTAREA" || tag === "SELECT") return;
      if (el.closest && el.closest("input, textarea, select")) return;
    }

    var key = String(e.key || "").toLowerCase();
    var shortcut = null;
    if (key === "z" && !e.shiftKey) {
      shortcut = "undo";
    } else if ((key === "z" && e.shiftKey) || (key === "y" && !e.shiftKey)) {
      shortcut = "redo";
    }
    if (!shortcut) return;

    e.preventDefault();
    e.stopPropagation();
    if (typeof __capturedPost === "function") {
      __capturedPost({ type: "hostShortcut", shortcut: shortcut });
    }
  }, true);

  function __boot() {
"#,
    );

    for (name, content) in SHARED_JS_MODULES {
        script.push_str("\n// --- ");
        script.push_str(name);
        script.push_str(" ---\n");
        script.push_str(content);
        script.push('\n');
    }

    script.push_str(
        r#"  }

  if (document.readyState === "loading") {
    document.addEventListener("DOMContentLoaded", __boot, { once: true });
  } else {
    __boot();
  }
})();
"#,
    );

    script
}

pub fn js_restore_scroll_y(y: f64, toast_percent: Option<i32>) -> String {
    let y_json = json_literal(&sanitize_finite_f64(y).max(0.0), "0");
    let toast_json = json_literal(&toast_percent, "null");
    format!("window.__folioAPI && window.__folioAPI.restoreScrollY({y_json}, {toast_json});")
}

pub fn js_place_caret_at_point(x: f64, y: f64) -> String {
    let x_json = json_literal(&sanitize_finite_f64(x), "0");
    let y_json = json_literal(&sanitize_finite_f64(y), "0");
    format!("window.__folioAPI && window.__folioAPI.placeCaretAtPoint({x_json}, {y_json});")
}

pub fn js_set_split_mode(enabled: bool) -> String {
    format!("window.__folioAPI && window.__folioAPI.setSplitMode({enabled});")
}

pub fn js_set_design_overlay(enabled: bool, announce: bool) -> String {
    format!("window.__folioAPI && window.__folioAPI.setDesignOverlayEnabled({enabled}, {announce});")
}

pub fn js_set_reading_appearance(appearance: ReadingAppearance) -> String {
    let mode_json = json_literal(appearance.as_str(), "\"original\"");
    format!("window.__folioAPI && window.__folioAPI.setReadingAppearance({mode_json});")
}

pub fn js_set_language(lang: &str) -> String {
    let lang_json = json_literal(lang, "\"en\"");
    format!(
        "window.__FOLIO_LANG__ = {lang_json};\nif (window.__folioAPI && typeof window.__folioAPI.setLanguage === \"function\") {{\n  window.__folioAPI.setLanguage({lang_json});\n}}"
    )
}

pub fn js_select_breadcrumb_index(index: usize) -> String {
    format!("window.__folioAPI && window.__folioAPI.selectBreadcrumbIndex({index});")
}

pub fn js_apply_body_snapshot(body_html: &str) -> String {
    let body_json = json_literal(body_html, "\"\"");
    format!("window.__folioAPI && window.__folioAPI.applyBodySnapshot({body_json});")
}

pub fn js_apply_format(command: &str, value: Option<&str>) -> String {
    let cmd_json = json_literal(command, "\"\"");
    let val_json = json_literal(&value, "null");
    format!("window.__folioAPI && window.__folioAPI.applyFormat({cmd_json}, {val_json});")
}

pub fn js_open_link_popover() -> String {
    "window.__folioAPI && window.__folioAPI.openLinkPopover();".to_string()
}

pub fn js_insert_block(kind: &str, payload: Option<&str>) -> String {
    let kind_json = json_literal(kind, "\"\"");
    let payload_json = json_literal(&payload, "null");
    format!("window.__folioAPI && window.__folioAPI.insertBlock({kind_json}, {payload_json});")
}

pub fn js_insert_html(html: &str) -> String {
    let html_json = json_literal(html, "\"\"");
    format!("window.__folioAPI && window.__folioAPI.insertHTMLAtCursor({html_json});")
}

pub fn js_insert_plain_text(text: &str) -> String {
    let text_json = json_literal(text, "\"\"");
    format!("window.__folioAPI && window.__folioAPI.insertPlainTextAtCursor({text_json});")
}

pub fn js_scroll_to_heading(id: &str) -> String {
    let id_json = json_literal(id, "\"\"");
    format!("window.__folioAPI && window.__folioAPI.scrollToHeading({id_json});")
}

pub fn js_scroll_to_annotation(index: usize) -> String {
    format!("window.__folioAPI && window.__folioAPI.scrollToAnnotation({index});")
}

pub fn js_replace_active_image(src: &str) -> String {
    let src_json = json_literal(src, "\"\"");
    format!("window.__folioAPI && window.__folioAPI.replaceActiveImage({src_json});")
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct PreviewHintPayload<'a> {
    tag: &'a str,
    #[serde(rename = "elementID")]
    element_id: &'a str,
    classes: &'a [String],
    href: &'a str,
    text_snippet: &'a str,
}

pub fn js_locate_element_in_preview(hint: &SourceElementHint) -> String {
    let payload = PreviewHintPayload {
        tag: &hint.tag,
        element_id: hint.element_id.as_deref().unwrap_or(""),
        classes: &hint.classes,
        href: hint.href.as_deref().unwrap_or(""),
        text_snippet: hint.text_snippet.as_deref().unwrap_or(""),
    };
    let hint_json = json_literal(&payload, "{}");
    format!("window.__folioAPI && window.__folioAPI.locateElementInPreview({hint_json});")
}

pub fn js_update_style_blocks(css_list: &[String]) -> String {
    let css_json = json_literal(css_list, "[]");
    format!("window.__folioAPI && window.__folioAPI.updateStyleBlocks({css_json});")
}

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct SelectedElementPatchPayload<'a> {
    element_id: &'a str,
    classes: &'a [String],
    inline_style: &'a BTreeMap<String, String>,
}

pub fn js_update_selected_element(
    element_id: &str,
    classes: &[String],
    inline_style: &BTreeMap<String, String>,
) -> String {
    let payload = SelectedElementPatchPayload {
        element_id,
        classes,
        inline_style,
    };
    let patch_json = json_literal(&payload, "{}");
    format!("window.__folioAPI && window.__folioAPI.updateSelectedElement({patch_json});")
}

pub fn js_find_in_page(query: &str) -> String {
    let query_json = json_literal(query, "\"\"");
    format!(
        "window.__folioAPI ? window.__folioAPI.findInPage({query_json}) : {{ total: 0, current: 0 }}"
    )
}

pub fn js_find_next() -> String {
    "window.__folioAPI ? window.__folioAPI.findNext() : { total: 0, current: 0 }".to_string()
}

pub fn js_find_prev() -> String {
    "window.__folioAPI ? window.__folioAPI.findPrev() : { total: 0, current: 0 }".to_string()
}

pub fn js_clear_find() -> String {
    "window.__folioAPI && window.__folioAPI.clearFind();".to_string()
}

pub fn js_replace_current(replacement: &str) -> String {
    let rep_json = json_literal(replacement, "\"\"");
    format!(
        "window.__folioAPI ? window.__folioAPI.replaceCurrent({rep_json}) : {{ total: 0, current: 0 }}"
    )
}

pub fn js_replace_all(replacement: &str) -> String {
    let rep_json = json_literal(replacement, "\"\"");
    format!(
        "window.__folioAPI ? window.__folioAPI.replaceAll({rep_json}) : {{ total: 0, current: 0, replaced: 0 }}"
    )
}

pub fn js_navigate_back() -> String {
    "window.__folioAPI ? window.__folioAPI.navigateBack() : false".to_string()
}

pub fn js_navigate_forward() -> String {
    "window.__folioAPI ? window.__folioAPI.navigateForward() : false".to_string()
}

#[cfg(test)]
mod tests {
    use super::*;
    use folio_core::SourceRange;
    use serde_json::Value;

    #[test]
    fn test_embedded_assets_complete_and_ordered() {
        assert!(!overlay_css().trim().is_empty());

        let modules = shared_js_modules();
        let expected_names = [
            "folio-icons.js",
            "folio-dom-utils.js",
            "folio-selection-bar.js",
            "folio-block-handles.js",
            "folio-slash-menu.js",
            "folio-table-editor.js",
            "folio-image-editor.js",
            "folio-lightbox.js",
            "folio-keyboard-ime.js",
            "folio-find.js",
            "folio-reader.js",
            "folio-design-overlay.js",
            "editor-runtime.js",
        ];
        assert_eq!(modules.len(), expected_names.len());
        for (idx, expected) in expected_names.iter().enumerate() {
            assert_eq!(modules[idx].0, *expected);
            assert!(
                !modules[idx].1.trim().is_empty(),
                "module {} must not be empty",
                expected
            );
        }
    }

    #[test]
    fn test_build_doc_init_script_contains_windows_flags_and_js_helpers() {
        let script = build_doc_init_script("dark", "zh-Hans", ReadingAppearance::Sepia);
        assert!(script.contains(r#"window.__FOLIO_PLATFORM__ = "windows";"#));
        assert!(script.contains("__FOLIO_POST_HOST__"));
        assert!(script.contains("DOMContentLoaded"));
        assert!(script.contains("hostShortcut"));
        assert!(script.contains(r#"window.__FOLIO_THEME__ = "dark";"#));
        assert!(script.contains(r#"window.__FOLIO_LANG__ = "zh-Hans";"#));
        assert!(script.contains(r#"window.__FOLIO_READING_APPEARANCE__ = "sepia";"#));
        assert!(script.contains("folio-doc"));

        let hint = SourceElementHint {
            tag: "a".to_string(),
            element_id: Some("nav\"1".to_string()),
            classes: vec!["btn".to_string(), "primary".to_string()],
            href: Some("https://example.com?a=1&b=\"2\"".to_string()),
            text_snippet: Some("Line1\nLine2".to_string()),
            source_range: SourceRange::new(0, 10),
        };
        let locate_js = js_locate_element_in_preview(&hint);
        let locate_arg = locate_js
            .strip_prefix("window.__folioAPI && window.__folioAPI.locateElementInPreview(")
            .and_then(|s| s.strip_suffix(");"))
            .expect("valid locateElementInPreview wrapper");
        let locate_val: Value =
            serde_json::from_str(locate_arg).expect("locateElementInPreview arg must be valid JSON");
        assert_eq!(locate_val["tag"], "a");
        assert_eq!(locate_val["elementID"], "nav\"1");
        assert_eq!(locate_val["classes"][0], "btn");
        assert_eq!(locate_val["href"], "https://example.com?a=1&b=\"2\"");
        assert_eq!(locate_val["textSnippet"], "Line1\nLine2");

        let mut style_map = BTreeMap::new();
        style_map.insert("color".to_string(), "#2563eb".to_string());
        style_map.insert("font-family".to_string(), "\"Inter\", sans-serif".to_string());
        let update_js =
            js_update_selected_element("hero-1", &["card".to_string(), "lead".to_string()], &style_map);
        let update_arg = update_js
            .strip_prefix("window.__folioAPI && window.__folioAPI.updateSelectedElement(")
            .and_then(|s| s.strip_suffix(");"))
            .expect("valid updateSelectedElement wrapper");
        let update_val: Value =
            serde_json::from_str(update_arg).expect("updateSelectedElement arg must be valid JSON");
        assert_eq!(update_val["elementId"], "hero-1");
        assert_eq!(update_val["classes"][1], "lead");
        assert_eq!(update_val["inlineStyle"]["color"], "#2563eb");
        assert_eq!(
            update_val["inlineStyle"]["font-family"],
            "\"Inter\", sans-serif"
        );

        let lang_js = js_set_language("zh-Hans\"\n");
        assert!(lang_js.contains(r#"window.__FOLIO_LANG__ = "zh-Hans\"\n";"#));
        assert!(lang_js.contains(r#"window.__folioAPI.setLanguage("zh-Hans\"\n")"#));
    }
}
