import Foundation

public enum WorkspaceLayoutMode: String, CaseIterable, Codable, Sendable, Identifiable {
    case source = "source"
    case split = "split"
    case read = "read"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .source:
            return FolioL10n.text("源码", "Source")
        case .split:
            return FolioL10n.text("分屏", "Split")
        case .read:
            return FolioL10n.text("阅读", "Read")
        }
    }

    public var symbolName: String {
        switch self {
        case .source:
            return "chevron.left.forwardslash.chevron.right"
        case .split:
            return "rectangle.split.2x1"
        case .read:
            return "book"
        }
    }

    public var shortcutHint: String {
        switch self {
        case .source:
            return "⌘1"
        case .split:
            return "⌘2"
        case .read:
            return "⌘3"
        }
    }
}

public struct PaneWidthPlan: Equatable, Sendable {
    public let leftWidth: Double
    public let rightWidth: Double
    public let stableSourceWidth: Double
    public let stableCanvasWidth: Double

    public init(leftWidth: Double, rightWidth: Double, stableSourceWidth: Double, stableCanvasWidth: Double) {
        self.leftWidth = leftWidth
        self.rightWidth = rightWidth
        self.stableSourceWidth = stableSourceWidth
        self.stableCanvasWidth = stableCanvasWidth
    }
}

public enum SplitLayoutMath {
    public static let defaultRatio: Double = 0.46
    public static let minPaneWidth: Double = 260.0

    public static func paneWidthPlan(
        layoutMode: WorkspaceLayoutMode,
        settledCanvasMode: WorkspaceLayoutMode,
        settledSourceMode: WorkspaceLayoutMode? = nil,
        splitRatio: Double,
        totalWidth: Double,
        isDragging: Bool
    ) -> PaneWidthPlan {
        let clamped = clampRatio(splitRatio, availableWidth: totalWidth)
        let splitLeft = max(280.0, totalWidth * clamped)
        let splitRight = max(280.0, totalWidth - splitLeft - 1.0)
        let fullWidth = max(280.0, totalWidth)

        let leftWidth: Double
        let rightWidth: Double
        switch layoutMode {
        case .source:
            leftWidth = totalWidth
            rightWidth = 0
        case .split:
            leftWidth = totalWidth * clamped
            rightWidth = max(0, totalWidth - leftWidth - 1.0)
        case .read:
            leftWidth = 0
            rightWidth = totalWidth
        }

        let effectiveSourceMode = settledSourceMode ?? (layoutMode == .source ? .source : .split)
        let stableSourceWidth: Double
        switch layoutMode {
        case .source:
            stableSourceWidth = fullWidth
        case .split:
            if isDragging {
                stableSourceWidth = splitLeft
            } else if effectiveSourceMode == .source {
                stableSourceWidth = fullWidth
            } else {
                stableSourceWidth = splitLeft
            }
        case .read:
            if effectiveSourceMode == .source {
                stableSourceWidth = fullWidth
            } else {
                stableSourceWidth = splitLeft
            }
        }

        let stableCanvasWidth: Double
        switch layoutMode {
        case .read:
            stableCanvasWidth = fullWidth
        case .split:
            if isDragging {
                stableCanvasWidth = splitRight
            } else if settledCanvasMode == .read {
                stableCanvasWidth = fullWidth
            } else {
                stableCanvasWidth = splitRight
            }
        case .source:
            if settledCanvasMode == .split {
                stableCanvasWidth = splitRight
            } else {
                stableCanvasWidth = fullWidth
            }
        }

        return PaneWidthPlan(
            leftWidth: leftWidth,
            rightWidth: rightWidth,
            stableSourceWidth: stableSourceWidth,
            stableCanvasWidth: stableCanvasWidth
        )
    }

    /// 将比例限制在两栏均不小于 minPaneWidth 的合法范围；当可用宽度 < minPaneWidth * 2 时兜底限制在 [0.25, 0.75]
    public static func clampRatio(_ ratio: Double, availableWidth: Double) -> Double {
        guard availableWidth > 0 else {
            return defaultRatio
        }
        let doubleMinPane = minPaneWidth * 2.0
        if availableWidth >= doubleMinPane {
            let minRatio = minPaneWidth / availableWidth
            let maxRatio = 1.0 - minRatio
            return min(max(ratio, minRatio), maxRatio)
        } else {
            return min(max(ratio, 0.25), 0.75)
        }
    }

    /// 基于拖动起始比例、水平位移 deltaX 与可用总宽度计算新的合法比例
    public static func ratioFromDrag(startRatio: Double, deltaX: Double, availableWidth: Double) -> Double {
        guard availableWidth > 0 else {
            return clampRatio(startRatio, availableWidth: availableWidth)
        }
        let deltaRatio = deltaX / availableWidth
        return clampRatio(startRatio + deltaRatio, availableWidth: availableWidth)
    }
}

public enum ZoomMath {
    public static let defaultZoom: Double = 1.0
    public static let minZoom: Double = 0.5
    public static let maxZoom: Double = 2.0
    public static let step: Double = 0.1

    /// 向上递增 10%，消除浮点误差（如 1.1 + 0.1 精确得到 1.2，上限 2.0）
    public static func stepUp(from zoom: Double) -> Double {
        let rounded = (zoom * 10.0).rounded()
        let next = (rounded + 1.0) / 10.0
        return min(max(next, minZoom), maxZoom)
    }

    /// 向下递减 10%，消除浮点误差（下限 0.5）
    public static func stepDown(from zoom: Double) -> Double {
        let rounded = (zoom * 10.0).rounded()
        let prev = (rounded - 1.0) / 10.0
        return min(max(prev, minZoom), maxZoom)
    }

    /// 格式化百分比（如 "100%"、"110%"）
    public static func percentageString(for zoom: Double) -> String {
        let percent = Int((zoom * 100.0).rounded())
        return "\(percent)%"
    }
}

public struct WindowChromeLayout: Equatable, Sendable {
    public let topChromeInset: Double
    public let toolbarLeadingInset: Double
    public let showsNativeWindowTitle: Bool

    public init(topChromeInset: Double, toolbarLeadingInset: Double, showsNativeWindowTitle: Bool) {
        self.topChromeInset = topChromeInset
        self.toolbarLeadingInset = toolbarLeadingInset
        self.showsNativeWindowTitle = showsNativeWindowTitle
    }
}

public enum WindowChromeMetrics {
    public static let compactToolbarHeight: Double = 36.0
    public static let compactPaneHeaderHeight: Double = 32.0
    public static let compactStatusBarHeight: Double = 26.0
    public static let standardTitlebarSafeTop: Double = 28.0
    public static let multiTabFallbackSafeTop: Double = 56.0
    public static let trafficLightLeadingInset: Double = 78.0
    public static let standardLeadingInset: Double = 14.0

    public static func layout(
        isTabBarVisible: Bool,
        isFullScreen: Bool,
        reportedSafeAreaTop: Double
    ) -> WindowChromeLayout {
        if isFullScreen {
            return WindowChromeLayout(
                topChromeInset: 0.0,
                toolbarLeadingInset: standardLeadingInset,
                showsNativeWindowTitle: false
            )
        }
        if isTabBarVisible {
            let safeTop = reportedSafeAreaTop > 32.0 ? reportedSafeAreaTop : multiTabFallbackSafeTop
            return WindowChromeLayout(
                topChromeInset: safeTop,
                toolbarLeadingInset: standardLeadingInset,
                showsNativeWindowTitle: true
            )
        }
        return WindowChromeLayout(
            topChromeInset: 0.0,
            toolbarLeadingInset: trafficLightLeadingInset,
            showsNativeWindowTitle: false
        )
    }
}
