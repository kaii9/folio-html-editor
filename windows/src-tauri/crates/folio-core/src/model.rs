use serde::{Deserialize, Serialize};
use std::collections::HashMap;

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, Default)]
pub struct HtmlDocumentModel {
    pub is_fragment: bool,
    pub preamble: String,
    pub html_open_tag: String,
    pub between_html_and_head: String,
    pub head_section: String,
    pub between_head_and_body: String,
    pub body_open_tag: String,
    pub body_inner_html: String,
    pub trailing: String,
    pub script_placeholders: HashMap<String, String>,
    pub raw_original_html: String,
}
