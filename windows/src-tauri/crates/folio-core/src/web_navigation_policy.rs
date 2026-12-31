use regex::Regex;
use serde::{Deserialize, Serialize};
use std::sync::OnceLock;
use url::Url;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum WebNavigationDecision {
    AllowInWebView,
    OpenExternally,
    CancelSilently,
}

fn scheme_regex() -> &'static Regex {
    static RE: OnceLock<Regex> = OnceLock::new();
    RE.get_or_init(|| Regex::new(r"^([a-zA-Z][a-zA-Z0-9+.-]*):").expect("valid scheme regex"))
}

fn extract_scheme(raw_url: &str) -> String {
    if let Ok(parsed) = Url::parse(raw_url) {
        return parsed.scheme().to_ascii_lowercase();
    }
    if let Some(caps) = scheme_regex().captures(raw_url) {
        if let Some(m) = caps.get(1) {
            return m.as_str().to_ascii_lowercase();
        }
    }
    String::new()
}

pub struct WebNavigationPolicy;

impl WebNavigationPolicy {
    pub fn decide(
        url: Option<&str>,
        is_main_frame: Option<bool>,
        is_link_activated: bool,
    ) -> WebNavigationDecision {
        let Some(raw_url) = url else {
            return WebNavigationDecision::AllowInWebView;
        };

        let scheme = extract_scheme(raw_url);

        match is_main_frame {
            Some(false) => {
                if matches!(
                    scheme.as_str(),
                    "http" | "https" | "folio-doc" | "about" | "data" | "blob"
                ) {
                    WebNavigationDecision::AllowInWebView
                } else {
                    WebNavigationDecision::CancelSilently
                }
            }
            None => {
                if is_link_activated
                    && matches!(
                        scheme.as_str(),
                        "http" | "https" | "mailto" | "file" | "folio-doc"
                    )
                {
                    WebNavigationDecision::OpenExternally
                } else {
                    WebNavigationDecision::CancelSilently
                }
            }
            Some(true) => {
                if is_link_activated {
                    WebNavigationDecision::OpenExternally
                } else if matches!(scheme.as_str(), "folio-doc" | "about" | "data" | "blob") {
                    WebNavigationDecision::AllowInWebView
                } else {
                    WebNavigationDecision::CancelSilently
                }
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::{WebNavigationDecision, WebNavigationPolicy};

    #[test]
    fn test_embedded_iframe_video_loads_in_webview_without_opening_browser() {
        let bilibili_url = "https://player.bilibili.com/player.html?isOutside=true&bvid=BV13ctf6RECM";
        assert_eq!(
            WebNavigationPolicy::decide(Some(bilibili_url), Some(false), false),
            WebNavigationDecision::AllowInWebView
        );

        assert_eq!(
            WebNavigationPolicy::decide(Some("about:blank"), Some(false), false),
            WebNavigationDecision::AllowInWebView
        );

        assert_eq!(
            WebNavigationPolicy::decide(Some("bilibili://video/123"), Some(false), false),
            WebNavigationDecision::CancelSilently
        );
    }

    #[test]
    fn test_main_frame_document_load_allows_folio_doc_and_blocks_auto_external_redirect() {
        assert_eq!(
            WebNavigationPolicy::decide(
                Some("folio-doc://document/index.html?rev=1"),
                Some(true),
                false
            ),
            WebNavigationDecision::AllowInWebView
        );

        assert_eq!(
            WebNavigationPolicy::decide(
                Some("https://player.bilibili.com/player.html?isOutside=true&bvid=BV13ctf6RECM"),
                Some(true),
                false
            ),
            WebNavigationDecision::CancelSilently
        );

        assert_eq!(
            WebNavigationPolicy::decide(Some("http://example.com"), Some(true), false),
            WebNavigationDecision::CancelSilently
        );
    }

    #[test]
    fn test_user_clicked_main_frame_links_open_externally() {
        assert_eq!(
            WebNavigationPolicy::decide(
                Some("https://www.bilibili.com/video/BV13ctf6RECM/"),
                Some(true),
                true
            ),
            WebNavigationDecision::OpenExternally
        );

        assert_eq!(
            WebNavigationPolicy::decide(Some("file:///Users/kai/a.md"), Some(true), true),
            WebNavigationDecision::OpenExternally
        );

        assert_eq!(
            WebNavigationPolicy::decide(Some("folio-doc://document/readme.md"), Some(true), true),
            WebNavigationDecision::OpenExternally
        );
    }

    #[test]
    fn test_blank_target_popup_requires_explicit_user_click() {
        assert_eq!(
            WebNavigationPolicy::decide(
                Some("https://www.bilibili.com/video/BV13ctf6RECM/"),
                None,
                true
            ),
            WebNavigationDecision::OpenExternally
        );

        assert_eq!(
            WebNavigationPolicy::decide(Some("https://ads.example.com"), None, false),
            WebNavigationDecision::CancelSilently
        );

        assert_eq!(
            WebNavigationPolicy::decide(Some("javascript:alert(1)"), None, true),
            WebNavigationDecision::CancelSilently
        );
    }

    #[test]
    fn test_nil_url_allows_safely() {
        assert_eq!(
            WebNavigationPolicy::decide(None, Some(true), false),
            WebNavigationDecision::AllowInWebView
        );
        assert_eq!(
            WebNavigationPolicy::decide(None, Some(false), false),
            WebNavigationDecision::AllowInWebView
        );
        assert_eq!(
            WebNavigationPolicy::decide(None, None, true),
            WebNavigationDecision::AllowInWebView
        );
    }
}
