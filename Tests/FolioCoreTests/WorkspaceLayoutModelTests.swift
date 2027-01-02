import Testing
@testable import FolioCore

@Suite struct WorkspaceLayoutModelTests {

    @Test func testSplitLayoutMathClampingAndDefault() {
        #expect(SplitLayoutMath.defaultRatio == 0.46)
        #expect(SplitLayoutMath.clampRatio(0.1, availableWidth: 1000) == 0.26)
        #expect(SplitLayoutMath.clampRatio(0.9, availableWidth: 1000) == 0.74)
        #expect(SplitLayoutMath.clampRatio(0.1, availableWidth: 400) == 0.25)
        #expect(SplitLayoutMath.clampRatio(0.9, availableWidth: 400) == 0.75)
        #expect(SplitLayoutMath.clampRatio(0.5, availableWidth: 0) == 0.46)
    }

    @Test func testSplitLayoutMathDragCalculation() {
        let ratio = SplitLayoutMath.ratioFromDrag(startRatio: 0.46, deltaX: 100, availableWidth: 1000)
        #expect(abs(ratio - 0.56) < 0.0001)

        let negativeDrag = SplitLayoutMath.ratioFromDrag(startRatio: 0.46, deltaX: -400, availableWidth: 1000)
        #expect(negativeDrag == 0.26)
    }

    @Test func testZoomMathStepPrecisionAndBounds() {
        var zoom = 1.0
        zoom = ZoomMath.stepUp(from: zoom)
        #expect(zoom == 1.1)
        zoom = ZoomMath.stepUp(from: zoom)
        #expect(zoom == 1.2)
        zoom = ZoomMath.stepUp(from: zoom)
        #expect(zoom == 1.3)
        #expect(ZoomMath.percentageString(for: zoom) == "130%")
        #expect(ZoomMath.percentageString(for: 1.0) == "100%")

        #expect(ZoomMath.stepUp(from: 2.0) == 2.0)
        #expect(ZoomMath.stepUp(from: 2.5) == 2.0)
        #expect(ZoomMath.stepDown(from: 0.5) == 0.5)
        #expect(ZoomMath.stepDown(from: 0.4) == 0.5)
    }

    @Test func testWorkspaceLayoutModeMetadata() {
        FolioL10n.withLanguage(.simplifiedChinese) {
            #expect(WorkspaceLayoutMode.allCases == [.source, .split, .read])
            for mode in WorkspaceLayoutMode.allCases {
                #expect(!mode.id.isEmpty)
                #expect(!mode.title.isEmpty)
                #expect(!mode.symbolName.isEmpty)
                #expect(!mode.shortcutHint.isEmpty)
            }
            #expect(WorkspaceLayoutMode.source.title == "源码")
            #expect(WorkspaceLayoutMode.split.title == "分屏")
            #expect(WorkspaceLayoutMode.read.title == "阅读")
            #expect(WorkspaceLayoutMode.source.symbolName == "chevron.left.forwardslash.chevron.right")
            #expect(WorkspaceLayoutMode.split.symbolName == "rectangle.split.2x1")
            #expect(WorkspaceLayoutMode.read.symbolName == "book")
            #expect(WorkspaceLayoutMode.source.shortcutHint == "⌘1")
            #expect(WorkspaceLayoutMode.split.shortcutHint == "⌘2")
            #expect(WorkspaceLayoutMode.read.shortcutHint == "⌘3")
        }

        FolioL10n.withLanguage(.english) {
            #expect(WorkspaceLayoutMode.source.title == "Source")
            #expect(WorkspaceLayoutMode.split.title == "Split")
            #expect(WorkspaceLayoutMode.read.title == "Read")
        }
    }

    @Test func testPaneWidthPlanKeepsSourceWidthStableAcrossReadAndSplit() {
        let totalWidth = 1220.0
        let ratio = SplitLayoutMath.defaultRatio

        let splitPlan = SplitLayoutMath.paneWidthPlan(
            layoutMode: .split,
            settledCanvasMode: .split,
            splitRatio: ratio,
            totalWidth: totalWidth,
            isDragging: false
        )
        let readPlan = SplitLayoutMath.paneWidthPlan(
            layoutMode: .read,
            settledCanvasMode: .read,
            splitRatio: ratio,
            totalWidth: totalWidth,
            isDragging: false
        )

        #expect(splitPlan.stableSourceWidth == readPlan.stableSourceWidth)
        #expect(readPlan.leftWidth == 0)
        #expect(readPlan.rightWidth == totalWidth)
    }

    @Test func testPaneWidthPlanDefersCanvasReflowUntilSplitSettles() {
        let totalWidth = 1220.0
        let ratio = SplitLayoutMath.defaultRatio

        let clamped = SplitLayoutMath.clampRatio(ratio, availableWidth: totalWidth)
        let splitLeft = max(280.0, totalWidth * clamped)
        let expectedSplitRight = max(280.0, totalWidth - splitLeft - 1.0)

        // Animating from read to split: settledCanvasMode is still .read
        let animatingPlan = SplitLayoutMath.paneWidthPlan(
            layoutMode: .split,
            settledCanvasMode: .read,
            splitRatio: ratio,
            totalWidth: totalWidth,
            isDragging: false
        )
        #expect(animatingPlan.stableCanvasWidth == totalWidth)

        // Settled in split
        let settledPlan = SplitLayoutMath.paneWidthPlan(
            layoutMode: .split,
            settledCanvasMode: .split,
            splitRatio: ratio,
            totalWidth: totalWidth,
            isDragging: false
        )
        #expect(settledPlan.stableCanvasWidth == expectedSplitRight)

        // Dragging in split
        let draggingPlan = SplitLayoutMath.paneWidthPlan(
            layoutMode: .split,
            settledCanvasMode: .read,
            splitRatio: ratio,
            totalWidth: totalWidth,
            isDragging: true
        )
        #expect(draggingPlan.stableCanvasWidth == expectedSplitRight)
    }

    @Test func testPaneWidthPlanDefersSourceReflowAndPreservesHiddenCanvasAcrossSourceSplit() {
        let totalWidth = 1220.0
        let ratio = SplitLayoutMath.defaultRatio
        let clamped = SplitLayoutMath.clampRatio(ratio, availableWidth: totalWidth)
        let expectedSplitLeft = max(280.0, totalWidth * clamped)
        let expectedSplitRight = max(280.0, totalWidth - expectedSplitLeft - 1.0)

        // Switching split -> source keeps hidden canvas width at splitRight (0 WebView reflow)
        let sourceAfterSplit = SplitLayoutMath.paneWidthPlan(
            layoutMode: .source,
            settledCanvasMode: .split,
            settledSourceMode: .source,
            splitRatio: ratio,
            totalWidth: totalWidth,
            isDragging: false
        )
        #expect(sourceAfterSplit.stableSourceWidth == totalWidth)
        #expect(sourceAfterSplit.stableCanvasWidth == expectedSplitRight)

        // Animating source -> split keeps source at fullWidth and canvas at splitRight (0 reflow on either pane)
        let sourceToSplitAnimating = SplitLayoutMath.paneWidthPlan(
            layoutMode: .split,
            settledCanvasMode: .split,
            settledSourceMode: .source,
            splitRatio: ratio,
            totalWidth: totalWidth,
            isDragging: false
        )
        #expect(sourceToSplitAnimating.stableSourceWidth == totalWidth)
        #expect(sourceToSplitAnimating.stableCanvasWidth == expectedSplitRight)

        // After settling in split, source snaps cleanly to splitLeft
        let sourceToSplitSettled = SplitLayoutMath.paneWidthPlan(
            layoutMode: .split,
            settledCanvasMode: .split,
            settledSourceMode: .split,
            splitRatio: ratio,
            totalWidth: totalWidth,
            isDragging: false
        )
        #expect(sourceToSplitSettled.stableSourceWidth == expectedSplitLeft)
        #expect(sourceToSplitSettled.stableCanvasWidth == expectedSplitRight)

        // Dragging immediately snaps both source and canvas widths
        let draggingFromSource = SplitLayoutMath.paneWidthPlan(
            layoutMode: .split,
            settledCanvasMode: .read,
            settledSourceMode: .source,
            splitRatio: ratio,
            totalWidth: totalWidth,
            isDragging: true
        )
        #expect(draggingFromSource.stableSourceWidth == expectedSplitLeft)
        #expect(draggingFromSource.stableCanvasWidth == expectedSplitRight)

        // Switching source -> read preserves hidden source width at fullWidth (0 TextKit reflow)
        let readAfterSource = SplitLayoutMath.paneWidthPlan(
            layoutMode: .read,
            settledCanvasMode: .read,
            settledSourceMode: .source,
            splitRatio: ratio,
            totalWidth: totalWidth,
            isDragging: false
        )
        #expect(readAfterSource.stableSourceWidth == totalWidth)
        #expect(readAfterSource.stableCanvasWidth == totalWidth)
    }

    @Test func testWindowChromeMetricsSingleMultiTabAndFullScreen() {
        #expect(WindowChromeMetrics.compactToolbarHeight == 36)
        #expect(WindowChromeMetrics.compactPaneHeaderHeight == 32)
        #expect(WindowChromeMetrics.compactStatusBarHeight == 26)

        let singleWindow = WindowChromeMetrics.layout(
            isTabBarVisible: false,
            isFullScreen: false,
            reportedSafeAreaTop: 28
        )
        #expect(singleWindow.topChromeInset == 0)
        #expect(singleWindow.toolbarLeadingInset == 78)
        #expect(singleWindow.showsNativeWindowTitle == false)

        let multiTabWindow = WindowChromeMetrics.layout(
            isTabBarVisible: true,
            isFullScreen: false,
            reportedSafeAreaTop: 56
        )
        #expect(multiTabWindow.topChromeInset == 56)
        #expect(multiTabWindow.toolbarLeadingInset == 14)
        #expect(multiTabWindow.showsNativeWindowTitle == true)

        let multiTabFallback = WindowChromeMetrics.layout(
            isTabBarVisible: true,
            isFullScreen: false,
            reportedSafeAreaTop: 0
        )
        #expect(multiTabFallback.topChromeInset == 56)
        #expect(multiTabFallback.toolbarLeadingInset == 14)
        #expect(multiTabFallback.showsNativeWindowTitle == true)

        let fullScreenWindow = WindowChromeMetrics.layout(
            isTabBarVisible: true,
            isFullScreen: true,
            reportedSafeAreaTop: 56
        )
        #expect(fullScreenWindow.topChromeInset == 0)
        #expect(fullScreenWindow.toolbarLeadingInset == 14)
        #expect(fullScreenWindow.showsNativeWindowTitle == false)
    }
}
