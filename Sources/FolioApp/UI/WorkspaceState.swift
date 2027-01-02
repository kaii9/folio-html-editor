import Foundation
import Combine
import FolioCore

public enum ReadingAppearance: String, CaseIterable, Identifiable, Sendable {
    case original
    case sepia
    case dark

    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .original: return FolioL10n.text("原样显示", "Original")
        case .sepia: return FolioL10n.text("暖纸护眼", "Sepia")
        case .dark: return FolioL10n.text("暗夜阅读", "Dark")
        }
    }
    public var symbolName: String {
        switch self {
        case .original: return "sun.max"
        case .sepia: return "book.pages"
        case .dark: return "moon"
        }
    }
    public var subtitle: String {
        switch self {
        case .original: return FolioL10n.text("保留文档原始配色", "Keep original colors")
        case .sepia: return FolioL10n.text("柔和暖纸底色，减轻刺眼感", "Warm paper tint")
        case .dark: return FolioL10n.text("夜间暗色画布，保留图片原色", "Dark canvas, preserves images")
        }
    }
}

public final class WorkspaceState: ObservableObject {
    @Published public var layoutMode: WorkspaceLayoutMode = .read
    @Published public var isVisualEditing: Bool = false
    @Published public var isSidebarOpen: Bool = true
    @Published public var isInspectorOpen: Bool = false
    @Published public var isDesignOverlayEnabled: Bool = AppPreferences.shared.showDesignOverlay
    @Published public var languageRevision: Int = 0
    @Published public var splitRatio: Double = SplitLayoutMath.defaultRatio
    @Published public var documentTitle: String = FolioL10n.text("未命名.html", "Untitled.html")
    @Published public var isDocumentEdited: Bool = false
    @Published public var statusText: String = FolioL10n.text("阅读模式", "Read Mode")
    @Published public var breadcrumb: [String] = []
    @Published public var selectedBreadcrumbIndex: Int? = nil
    @Published public var wordCount: Int = 0
    @Published public var charCount: Int = 0
    @Published public var zoomLevel: Double = ZoomMath.defaultZoom
    @Published public var readingProgress: Double = 0
    @Published public var readingAppearance: ReadingAppearance = .original
    @Published public var isFindBarVisible: Bool = false
    @Published public var isReplaceVisible: Bool = false
    @Published public var findQuery: String = ""
    @Published public var replaceQuery: String = ""
    @Published public var findCurrentMatch: Int = 0
    @Published public var findTotalMatches: Int = 0
    @Published public var showExternalChangeBanner: Bool = false
    @Published public var copyFeedbackToken: UUID? = nil
    @Published public var isMergeDropTarget: Bool = false
    @Published public var isHTMLDropTargeted: Bool = false
    @Published public var securityPolicy: DocumentSecurityPolicy = .trusted
    @Published public var securityReport: HTMLSecurityReport = HTMLSecurityReport(findings: [], externalDomains: [])
    @Published public var isTabBarVisible: Bool = false
    @Published public var isFullScreen: Bool = false
    @Published public var titlebarSafeAreaTop: Double = 0

    public var onSelectSecurityPolicy: ((DocumentSecurityPolicy, Bool) -> Void)?
    public var onShowSecurityReport: (() -> Void)?

    public var onSelectLayoutMode: ((WorkspaceLayoutMode) -> Void)?
    public var onToggleVisualEditing: (() -> Void)?
    public var onToggleDesignOverlay: (() -> Void)?
    public var onSetDesignOverlay: ((Bool) -> Void)?
    public var onSelectReadingAppearance: ((ReadingAppearance) -> Void)?
    public var onCopySource: (() -> Void)?
    public var onFormatSource: (() -> Void)?
    public var onZoomIn: (() -> Void)?
    public var onZoomOut: (() -> Void)?
    public var onZoomReset: (() -> Void)?
    public var onFindQueryChanged: ((String) -> Void)?
    public var onFindNext: (() -> Void)?
    public var onFindPrevious: (() -> Void)?
    public var onReplaceCurrent: (() -> Void)?
    public var onReplaceAll: (() -> Void)?
    public var onCloseFind: (() -> Void)?
    public var onReloadExternal: (() -> Void)?
    public var onIgnoreExternal: (() -> Void)?
    public var onNavigateBack: (() -> Void)?
    public var onNavigateForward: (() -> Void)?
    public var onSelectBreadcrumbIndex: ((Int) -> Void)?
    public var onRenameDocument: ((String) -> String?)?
    public var onOpenVersionHistory: (() -> Void)?

    public init() {}
}
