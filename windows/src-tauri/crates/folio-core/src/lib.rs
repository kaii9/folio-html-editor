pub mod diff_engine;
pub mod file_helpers;
pub mod highlight_patcher;
pub mod html_formatter;
pub mod layout_math;
pub mod link_resolver;
pub mod localization;
pub mod markdown_converter;
pub mod model;
pub mod outline_extractor;
pub mod preferences;
pub mod round_tripper;
pub mod security_scanner;
pub mod single_file_bundler;
pub mod source_line_index;
pub mod source_locator;
pub mod stores;
pub mod style_block_manager;
pub mod templates;
pub mod web_navigation_policy;

pub use diff_engine::{
    DiffLineKind, HTMLDiffEngine, HTMLDiffHunk, HTMLDiffLine, HTMLDiffResult, HTMLDiffStats,
};
pub use file_helpers::{
    DroppedFileFilter, FileContentFingerprint, FileRenameError, FileRenameHelper, ImageAssetHelper,
    ImageLinkDetector,
};
pub use highlight_patcher::{HTMLHighlightPatcher, ReadingAnnotation};
pub use html_formatter::HTMLFormatter;
pub use layout_math::{
    ImageExportMath, LogicalPoint, LogicalRect, PaneWidthPlan, SnapshotTileRect, SplitLayoutMath,
    WindowChromeLayout, WindowChromeMetrics, WindowTabCycleMath, WorkspaceLayoutMode, ZoomMath,
};
pub use link_resolver::{LinkResolver, ResolvedLink};
pub use localization::{AppLanguage, FolioL10n};
pub use markdown_converter::MarkdownToHTMLConverter;
pub use model::HtmlDocumentModel;
pub use outline_extractor::{OutlineExtractor, OutlineItem};
pub use preferences::{
    AppPreferencesData, AppPreferencesStore, ImageInsertMode, ViewMode, WindowOpenMode,
};
pub use round_tripper::HtmlRoundTripper;
pub use security_scanner::{
    DocumentSecurityPolicy, HTMLSecurityReport, HTMLSecurityScanner, SecurityFinding,
    SecurityFindingKind, SecurityRiskSeverity,
};
pub use single_file_bundler::{SingleFileBundleReport, SingleFileBundler};
pub use source_line_index::{SourceLineIndex, SourceRange};
pub use source_locator::{SourceElementHint, SourceLocator};
pub use stores::{
    DocumentTrustRecord, DocumentTrustStore, ReadingProgressEntry, ReadingProgressStore,
    RecentDocumentsStore, VersionSnapshot, VersionSnapshotKind, VersionSnapshotSaveOutcome,
    VersionSnapshotStore,
};
pub use style_block_manager::{CSSVariable, StyleBlock, StyleBlockManager};
pub use templates::{SummaryTemplate, SummaryTemplates};
pub use web_navigation_policy::{WebNavigationDecision, WebNavigationPolicy};

use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CoreStatus {
    pub ready: bool,
    pub engine: String,
    pub version: String,
}

pub fn core_status() -> CoreStatus {
    CoreStatus {
        ready: true,
        engine: "folio-core".to_string(),
        version: env!("CARGO_PKG_VERSION").to_string(),
    }
}
