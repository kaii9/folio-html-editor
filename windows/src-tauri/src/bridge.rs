use folio_core::{
    CSSVariable, DocumentSecurityPolicy, HTMLSecurityReport, OutlineItem, ReadingAnnotation,
    SourceElementHint, StyleBlock, WorkspaceLayoutMode,
};
use serde::{Deserialize, Serialize};
use serde_json::Value;
use std::collections::BTreeMap;

const DEFAULT_HIGHLIGHT_COLOR: &str = "rgba(250, 204, 21, 0.35)";

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct OutlineChangedItem {
    pub id: String,
    pub level: i32,
    pub text: String,
}

#[derive(Debug, Clone, PartialEq)]
pub enum BridgeMessage {
    Ready,
    InitialStats {
        word_count: usize,
    },
    ContentChanged {
        body_html: String,
        word_count: usize,
        is_checkpoint: bool,
    },
    SelectionChanged {
        formats: Vec<String>,
        in_table: bool,
        breadcrumb: Vec<String>,
        active_breadcrumb_index: Option<usize>,
        link_href: Option<String>,
    },
    OutlineChanged {
        items: Vec<OutlineChangedItem>,
    },
    ElementSelected {
        tag: String,
        element_id: Option<String>,
        classes: Vec<String>,
        inline_style: BTreeMap<String, String>,
        breadcrumb: Vec<String>,
        active_breadcrumb_index: Option<usize>,
        text_snippet: Option<String>,
    },
    RequestImagePaste {
        mime_type: String,
        base64_data: String,
        suggested_name: String,
    },
    RequestSmartPaste {
        plain_text: String,
    },
    LinkClicked {
        href: String,
        is_external: bool,
    },
    ActiveHeadingChanged {
        id: String,
    },
    ReadHighlight {
        action: String,
        text: String,
        context_before: String,
        context_after: String,
        color: String,
        note: Option<String>,
        index: Option<usize>,
    },
    RequestImageReplace,
    ExportElementPng {
        x: f64,
        y: f64,
        width: f64,
        height: f64,
    },
    InspectSource {
        tag: String,
        element_id: Option<String>,
        classes: Vec<String>,
        href: Option<String>,
        inline_style: BTreeMap<String, String>,
        text_snippet: Option<String>,
        outer_html_snippet: Option<String>,
    },
    ReadingProgress {
        scroll_y: f64,
        progress: f64,
    },
    RequestEditAtPoint {
        scroll_y: f64,
        client_x: f64,
        client_y: f64,
    },
    DownloadImage {
        src: String,
        suggested_name: String,
    },
    OpenImageExternal {
        src: String,
    },
    HostShortcut {
        shortcut: String,
    },
    Unknown {
        msg_type: String,
    },
}

fn parse_usize(val: Option<&Value>) -> Option<usize> {
    let v = val?;
    if let Some(u) = v.as_u64() {
        return usize::try_from(u).ok();
    }
    if let Some(i) = v.as_i64() {
        return if i >= 0 { usize::try_from(i).ok() } else { None };
    }
    if let Some(f) = v.as_f64() {
        if f.is_finite() && f >= 0.0 {
            return Some(f.trunc() as usize);
        }
    }
    None
}

fn parse_i32(val: Option<&Value>) -> Option<i32> {
    let v = val?;
    if let Some(i) = v.as_i64() {
        return i32::try_from(i).ok();
    }
    if let Some(u) = v.as_u64() {
        return i32::try_from(u).ok();
    }
    if let Some(f) = v.as_f64() {
        if f.is_finite() && f >= f64::from(i32::MIN) && f <= f64::from(i32::MAX) {
            return Some(f.trunc() as i32);
        }
    }
    None
}

fn parse_f64(val: Option<&Value>) -> Option<f64> {
    let f = val?.as_f64()?;
    if f.is_finite() {
        Some(f)
    } else {
        None
    }
}

fn parse_str_opt(val: Option<&Value>) -> Option<String> {
    val?.as_str().map(ToOwned::to_owned)
}

fn parse_string_vec(val: Option<&Value>) -> Vec<String> {
    let Some(arr) = val.and_then(Value::as_array) else {
        return Vec::new();
    };
    arr.iter()
        .filter_map(|item| item.as_str().map(ToOwned::to_owned))
        .collect()
}

fn parse_string_map(val: Option<&Value>) -> BTreeMap<String, String> {
    let Some(obj) = val.and_then(Value::as_object) else {
        return BTreeMap::new();
    };
    let mut map = BTreeMap::new();
    for (k, v) in obj {
        if let Some(s) = v.as_str() {
            map.insert(k.clone(), s.to_string());
        }
    }
    map
}

impl BridgeMessage {
    pub fn parse_json_str(raw: &str) -> Option<Self> {
        let val: Value = serde_json::from_str(raw).ok()?;
        Self::parse_value(&val)
    }

    pub fn parse_value(val: &Value) -> Option<Self> {
        let dict = val.as_object()?;
        let msg_type = dict.get("type")?.as_str()?;

        match msg_type {
            "ready" => Some(Self::Ready),
            "initialStats" => {
                let word_count = parse_usize(dict.get("wordCount")).unwrap_or(0);
                Some(Self::InitialStats { word_count })
            }
            "contentChanged" => {
                let body_html = parse_str_opt(dict.get("bodyHTML")).unwrap_or_default();
                let word_count = parse_usize(dict.get("wordCount")).unwrap_or(0);
                let is_checkpoint = dict
                    .get("isCheckpoint")
                    .and_then(Value::as_bool)
                    .unwrap_or(false);
                Some(Self::ContentChanged {
                    body_html,
                    word_count,
                    is_checkpoint,
                })
            }
            "selectionChanged" => {
                let formats = parse_string_vec(dict.get("formats"));
                let in_table = dict
                    .get("inTable")
                    .and_then(Value::as_bool)
                    .unwrap_or(false);
                let breadcrumb = parse_string_vec(dict.get("breadcrumb"));
                let active_breadcrumb_index = parse_usize(dict.get("activeBreadcrumbIndex"));
                let link_href = parse_str_opt(dict.get("linkHref"));
                Some(Self::SelectionChanged {
                    formats,
                    in_table,
                    breadcrumb,
                    active_breadcrumb_index,
                    link_href,
                })
            }
            "outlineChanged" => {
                let mut items = Vec::new();
                if let Some(raw_items) = dict.get("items").and_then(Value::as_array) {
                    for raw_item in raw_items {
                        if let Some(item_obj) = raw_item.as_object() {
                            let id = parse_str_opt(item_obj.get("id")).unwrap_or_default();
                            let level = parse_i32(item_obj.get("level")).unwrap_or(1);
                            let text = parse_str_opt(item_obj.get("text")).unwrap_or_default();
                            items.push(OutlineChangedItem { id, level, text });
                        }
                    }
                }
                Some(Self::OutlineChanged { items })
            }
            "elementSelected" => {
                let tag = parse_str_opt(dict.get("tag")).unwrap_or_else(|| "p".to_string());
                let element_id = parse_str_opt(dict.get("elementId"));
                let classes = parse_string_vec(dict.get("classes"));
                let inline_style = parse_string_map(dict.get("inlineStyle"));
                let breadcrumb = parse_string_vec(dict.get("breadcrumb"));
                let active_breadcrumb_index = parse_usize(dict.get("activeBreadcrumbIndex"));
                let text_snippet = parse_str_opt(dict.get("textSnippet"));
                Some(Self::ElementSelected {
                    tag,
                    element_id,
                    classes,
                    inline_style,
                    breadcrumb,
                    active_breadcrumb_index,
                    text_snippet,
                })
            }
            "requestImagePaste" => {
                let mime_type =
                    parse_str_opt(dict.get("mimeType")).unwrap_or_else(|| "image/png".to_string());
                let base64_data = parse_str_opt(dict.get("base64Data")).unwrap_or_default();
                let suggested_name = parse_str_opt(dict.get("suggestedName"))
                    .unwrap_or_else(|| "image.png".to_string());
                Some(Self::RequestImagePaste {
                    mime_type,
                    base64_data,
                    suggested_name,
                })
            }
            "requestSmartPaste" => {
                let plain_text = parse_str_opt(dict.get("plainText")).unwrap_or_default();
                Some(Self::RequestSmartPaste { plain_text })
            }
            "linkClicked" => {
                let href = parse_str_opt(dict.get("href")).unwrap_or_default();
                let is_external = dict
                    .get("isExternal")
                    .and_then(Value::as_bool)
                    .unwrap_or(false);
                Some(Self::LinkClicked { href, is_external })
            }
            "activeHeadingChanged" => {
                let id = parse_str_opt(dict.get("id")).unwrap_or_default();
                Some(Self::ActiveHeadingChanged { id })
            }
            "readHighlight" => {
                let action =
                    parse_str_opt(dict.get("action")).unwrap_or_else(|| "add".to_string());
                let text = parse_str_opt(dict.get("text")).unwrap_or_default();
                let context_before = parse_str_opt(dict.get("contextBefore")).unwrap_or_default();
                let context_after = parse_str_opt(dict.get("contextAfter")).unwrap_or_default();
                let color = parse_str_opt(dict.get("color"))
                    .unwrap_or_else(|| DEFAULT_HIGHLIGHT_COLOR.to_string());
                let note = parse_str_opt(dict.get("note"));
                let index = parse_usize(dict.get("index"));
                Some(Self::ReadHighlight {
                    action,
                    text,
                    context_before,
                    context_after,
                    color,
                    note,
                    index,
                })
            }
            "requestImageReplace" => Some(Self::RequestImageReplace),
            "exportElementPNG" => {
                let x = parse_f64(dict.get("x")).unwrap_or(0.0);
                let y = parse_f64(dict.get("y")).unwrap_or(0.0);
                let width = parse_f64(dict.get("width")).unwrap_or(0.0);
                let height = parse_f64(dict.get("height")).unwrap_or(0.0);
                Some(Self::ExportElementPng {
                    x,
                    y,
                    width,
                    height,
                })
            }
            "inspectSource" => {
                let tag = parse_str_opt(dict.get("tag")).unwrap_or_else(|| "p".to_string());
                let element_id = parse_str_opt(dict.get("elementId"));
                let classes = parse_string_vec(dict.get("classes"));
                let href = parse_str_opt(dict.get("href"));
                let inline_style = parse_string_map(dict.get("inlineStyle"));
                let text_snippet = parse_str_opt(dict.get("textSnippet"));
                let outer_html_snippet = parse_str_opt(dict.get("outerHTMLSnippet"));
                Some(Self::InspectSource {
                    tag,
                    element_id,
                    classes,
                    href,
                    inline_style,
                    text_snippet,
                    outer_html_snippet,
                })
            }
            "readingProgress" => {
                let scroll_y = parse_f64(dict.get("scrollY")).unwrap_or(0.0);
                let progress = parse_f64(dict.get("progress")).unwrap_or(0.0);
                Some(Self::ReadingProgress { scroll_y, progress })
            }
            "requestEditAtPoint" => {
                let scroll_y = parse_f64(dict.get("scrollY")).unwrap_or(0.0);
                let client_x = parse_f64(dict.get("clientX")).unwrap_or(0.0);
                let client_y = parse_f64(dict.get("clientY")).unwrap_or(0.0);
                Some(Self::RequestEditAtPoint {
                    scroll_y,
                    client_x,
                    client_y,
                })
            }
            "downloadImage" => {
                let src = parse_str_opt(dict.get("src")).unwrap_or_default();
                let suggested_name = parse_str_opt(dict.get("suggestedName")).unwrap_or_default();
                Some(Self::DownloadImage {
                    src,
                    suggested_name,
                })
            }
            "openImageExternal" => {
                let src = parse_str_opt(dict.get("src")).unwrap_or_default();
                Some(Self::OpenImageExternal { src })
            }
            "hostShortcut" => {
                let shortcut = parse_str_opt(dict.get("shortcut")).unwrap_or_default();
                Some(Self::HostShortcut { shortcut })
            }
            other => Some(Self::Unknown {
                msg_type: other.to_string(),
            }),
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum ReadingAppearance {
    #[default]
    Original,
    Sepia,
    Dark,
}

impl ReadingAppearance {
    pub fn as_str(&self) -> &'static str {
        match self {
            Self::Original => "original",
            Self::Sepia => "sepia",
            Self::Dark => "dark",
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct FolderFileDto {
    pub name: String,
    pub path: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct InspectorElementDto {
    pub tag: String,
    pub id: String,
    pub classes: Vec<String>,
    pub styles: BTreeMap<String, String>,
    pub text_snippet: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WorkspaceSnapshotDto {
    pub win_label: String,
    pub ui_label: String,
    pub doc_label: String,
    pub title: String,
    pub file_path: Option<String>,
    pub dirty: bool,
    pub layout_mode: WorkspaceLayoutMode,
    pub is_visual_editing: bool,
    pub is_design_overlay_enabled: bool,
    pub reading_appearance: ReadingAppearance,
    pub is_sidebar_open: bool,
    pub is_inspector_open: bool,
    pub sidebar_tab: u8,
    pub zoom_level: f64,
    pub word_count: usize,
    pub char_count: usize,
    pub reading_progress: f64,
    pub status_text: String,
    pub breadcrumb: Vec<String>,
    pub selected_breadcrumb_index: Option<usize>,
    pub active_heading_id: String,
    pub security_policy: DocumentSecurityPolicy,
    pub security_report: HTMLSecurityReport,
    pub should_prompt_security_review: bool,
    pub external_change_pending: bool,
    pub can_undo: bool,
    pub can_redo: bool,
    pub language: String,
    pub folder_path: Option<String>,
    pub folder_files: Vec<FolderFileDto>,
    pub outline: Vec<OutlineItem>,
    pub annotations: Vec<ReadingAnnotation>,
    pub style_blocks: Vec<StyleBlock>,
    pub root_variables: Vec<CSSVariable>,
    pub inspector_element: InspectorElementDto,
    pub reload_seq: u64,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SourceSyncPayload {
    pub win_label: String,
    pub full_html: String,
    pub content_version: u64,
    pub scroll_hint: Option<SourceElementHint>,
    pub select_range: bool,
}

#[cfg(test)]
mod tests {
    use super::{BridgeMessage, OutlineChangedItem, ReadingAppearance};
    use std::collections::BTreeMap;

    #[test]
    fn test_parse_all_18_bridge_messages_and_host_shortcut() {
        assert_eq!(
            BridgeMessage::parse_json_str(r#"{"type":"ready"}"#),
            Some(BridgeMessage::Ready)
        );

        assert_eq!(
            BridgeMessage::parse_json_str(r#"{"type":"initialStats","wordCount":42.0}"#),
            Some(BridgeMessage::InitialStats { word_count: 42 })
        );
        assert_eq!(
            BridgeMessage::parse_json_str(r#"{"type":"initialStats"}"#),
            Some(BridgeMessage::InitialStats { word_count: 0 })
        );

        assert_eq!(
            BridgeMessage::parse_json_str(
                r#"{"type":"contentChanged","bodyHTML":"<p>hi</p>","wordCount":1,"isCheckpoint":true}"#
            ),
            Some(BridgeMessage::ContentChanged {
                body_html: "<p>hi</p>".to_string(),
                word_count: 1,
                is_checkpoint: true,
            })
        );
        assert_eq!(
            BridgeMessage::parse_json_str(r#"{"type":"contentChanged"}"#),
            Some(BridgeMessage::ContentChanged {
                body_html: String::new(),
                word_count: 0,
                is_checkpoint: false,
            })
        );

        assert_eq!(
            BridgeMessage::parse_json_str(
                r#"{"type":"selectionChanged","formats":["bold","italic"],"inTable":true,"breadcrumb":["body","p"],"activeBreadcrumbIndex":1.0,"linkHref":null}"#
            ),
            Some(BridgeMessage::SelectionChanged {
                formats: vec!["bold".to_string(), "italic".to_string()],
                in_table: true,
                breadcrumb: vec!["body".to_string(), "p".to_string()],
                active_breadcrumb_index: Some(1),
                link_href: None,
            })
        );

        assert_eq!(
            BridgeMessage::parse_json_str(
                r#"{"type":"outlineChanged","items":[{"id":"h-1","level":2.0,"text":"Section 1"},{"id":"h-2"}]}"#
            ),
            Some(BridgeMessage::OutlineChanged {
                items: vec![
                    OutlineChangedItem {
                        id: "h-1".to_string(),
                        level: 2,
                        text: "Section 1".to_string(),
                    },
                    OutlineChangedItem {
                        id: "h-2".to_string(),
                        level: 1,
                        text: String::new(),
                    },
                ],
            })
        );

        let mut expected_style = BTreeMap::new();
        expected_style.insert("color".to_string(), "red".to_string());
        assert_eq!(
            BridgeMessage::parse_json_str(
                r#"{"type":"elementSelected","tag":"h2","elementId":null,"classes":["lead"],"inlineStyle":{"color":"red"},"breadcrumb":["body","h2"],"activeBreadcrumbIndex":1,"textSnippet":"Title"}"#
            ),
            Some(BridgeMessage::ElementSelected {
                tag: "h2".to_string(),
                element_id: None,
                classes: vec!["lead".to_string()],
                inline_style: expected_style.clone(),
                breadcrumb: vec!["body".to_string(), "h2".to_string()],
                active_breadcrumb_index: Some(1),
                text_snippet: Some("Title".to_string()),
            })
        );
        assert_eq!(
            BridgeMessage::parse_json_str(r#"{"type":"elementSelected"}"#),
            Some(BridgeMessage::ElementSelected {
                tag: "p".to_string(),
                element_id: None,
                classes: Vec::new(),
                inline_style: BTreeMap::new(),
                breadcrumb: Vec::new(),
                active_breadcrumb_index: None,
                text_snippet: None,
            })
        );

        assert_eq!(
            BridgeMessage::parse_json_str(
                r#"{"type":"requestImagePaste","mimeType":"image/webp","base64Data":"AAAA","suggestedName":"clip.webp"}"#
            ),
            Some(BridgeMessage::RequestImagePaste {
                mime_type: "image/webp".to_string(),
                base64_data: "AAAA".to_string(),
                suggested_name: "clip.webp".to_string(),
            })
        );
        assert_eq!(
            BridgeMessage::parse_json_str(r#"{"type":"requestImagePaste"}"#),
            Some(BridgeMessage::RequestImagePaste {
                mime_type: "image/png".to_string(),
                base64_data: String::new(),
                suggested_name: "image.png".to_string(),
            })
        );

        assert_eq!(
            BridgeMessage::parse_json_str(r#"{"type":"requestSmartPaste","plainText":"hello"}"#),
            Some(BridgeMessage::RequestSmartPaste {
                plain_text: "hello".to_string(),
            })
        );

        assert_eq!(
            BridgeMessage::parse_json_str(
                r#"{"type":"linkClicked","href":"https://example.com","isExternal":true}"#
            ),
            Some(BridgeMessage::LinkClicked {
                href: "https://example.com".to_string(),
                is_external: true,
            })
        );

        assert_eq!(
            BridgeMessage::parse_json_str(r#"{"type":"activeHeadingChanged","id":"folio-h-2"}"#),
            Some(BridgeMessage::ActiveHeadingChanged {
                id: "folio-h-2".to_string(),
            })
        );

        assert_eq!(
            BridgeMessage::parse_json_str(
                r#"{"type":"readHighlight","action":"note","text":"Rust","contextBefore":"in ","contextAfter":" code","color":"rgba(0,0,0,0.2)","note":null,"index":3.0}"#
            ),
            Some(BridgeMessage::ReadHighlight {
                action: "note".to_string(),
                text: "Rust".to_string(),
                context_before: "in ".to_string(),
                context_after: " code".to_string(),
                color: "rgba(0,0,0,0.2)".to_string(),
                note: None,
                index: Some(3),
            })
        );
        assert_eq!(
            BridgeMessage::parse_json_str(r#"{"type":"readHighlight"}"#),
            Some(BridgeMessage::ReadHighlight {
                action: "add".to_string(),
                text: String::new(),
                context_before: String::new(),
                context_after: String::new(),
                color: "rgba(250, 204, 21, 0.35)".to_string(),
                note: None,
                index: None,
            })
        );

        assert_eq!(
            BridgeMessage::parse_json_str(r#"{"type":"requestImageReplace"}"#),
            Some(BridgeMessage::RequestImageReplace)
        );

        assert_eq!(
            BridgeMessage::parse_json_str(
                r#"{"type":"exportElementPNG","x":10,"y":20.5,"width":300,"height":150.25}"#
            ),
            Some(BridgeMessage::ExportElementPng {
                x: 10.0,
                y: 20.5,
                width: 300.0,
                height: 150.25,
            })
        );

        assert_eq!(
            BridgeMessage::parse_json_str(
                r#"{"type":"inspectSource","tag":"a","elementId":"nav-1","classes":["btn"],"href":"https://folio.dev","inlineStyle":{"color":"red"},"textSnippet":"Docs","outerHTMLSnippet":"<a id=\"nav-1\">Docs</a>"}"#
            ),
            Some(BridgeMessage::InspectSource {
                tag: "a".to_string(),
                element_id: Some("nav-1".to_string()),
                classes: vec!["btn".to_string()],
                href: Some("https://folio.dev".to_string()),
                inline_style: expected_style,
                text_snippet: Some("Docs".to_string()),
                outer_html_snippet: Some("<a id=\"nav-1\">Docs</a>".to_string()),
            })
        );

        assert_eq!(
            BridgeMessage::parse_json_str(
                r#"{"type":"readingProgress","scrollY":256,"progress":0.42}"#
            ),
            Some(BridgeMessage::ReadingProgress {
                scroll_y: 256.0,
                progress: 0.42,
            })
        );

        assert_eq!(
            BridgeMessage::parse_json_str(
                r#"{"type":"requestEditAtPoint","scrollY":120,"clientX":88.5,"clientY":210}"#
            ),
            Some(BridgeMessage::RequestEditAtPoint {
                scroll_y: 120.0,
                client_x: 88.5,
                client_y: 210.0,
            })
        );

        assert_eq!(
            BridgeMessage::parse_json_str(
                r#"{"type":"downloadImage","src":"https://example.com/a.png","suggestedName":"a.png"}"#
            ),
            Some(BridgeMessage::DownloadImage {
                src: "https://example.com/a.png".to_string(),
                suggested_name: "a.png".to_string(),
            })
        );

        assert_eq!(
            BridgeMessage::parse_json_str(
                r#"{"type":"openImageExternal","src":"assets/diagram.svg"}"#
            ),
            Some(BridgeMessage::OpenImageExternal {
                src: "assets/diagram.svg".to_string(),
            })
        );

        assert_eq!(
            BridgeMessage::parse_json_str(r#"{"type":"hostShortcut","shortcut":"Ctrl+S"}"#),
            Some(BridgeMessage::HostShortcut {
                shortcut: "Ctrl+S".to_string(),
            })
        );

        assert_eq!(
            BridgeMessage::parse_json_str(r#"{"type":"futureEvent","foo":1}"#),
            Some(BridgeMessage::Unknown {
                msg_type: "futureEvent".to_string(),
            })
        );

        assert_eq!(BridgeMessage::parse_json_str(r#"{"foo":"bar"}"#), None);
        assert_eq!(BridgeMessage::parse_json_str(r#"{"type":123}"#), None);
        assert_eq!(BridgeMessage::parse_json_str(r#"not json"#), None);

        assert_eq!(ReadingAppearance::default(), ReadingAppearance::Original);
        assert_eq!(ReadingAppearance::Original.as_str(), "original");
        assert_eq!(ReadingAppearance::Sepia.as_str(), "sepia");
        assert_eq!(ReadingAppearance::Dark.as_str(), "dark");
    }
}
