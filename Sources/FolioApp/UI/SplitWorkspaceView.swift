import AppKit
import SwiftUI
import FolioCore

public struct SplitWorkspaceView: View {
    @ObservedObject public var state: WorkspaceState
    public let sourceVC: SourceEditorViewController
    public let webVC: WebEditorViewController

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var settledCanvasMode: WorkspaceLayoutMode
    @State private var settledSourceMode: WorkspaceLayoutMode
    @State private var dragStartRatio: Double? = nil
    @State private var isHoveringDivider: Bool = false
    @State private var isCursorPushed: Bool = false
    @State private var isSecurityPopoverPresented: Bool = false

    public init(
        state: WorkspaceState,
        sourceVC: SourceEditorViewController,
        webVC: WebEditorViewController
    ) {
        self.state = state
        self.sourceVC = sourceVC
        self.webVC = webVC
        _settledCanvasMode = State(initialValue: state.layoutMode == .read ? .read : .split)
        _settledSourceMode = State(initialValue: state.layoutMode == .source ? .source : .split)
    }

    private var isDragging: Bool {
        dragStartRatio != nil
    }

    private var securityShieldColor: Color {
        if state.securityReport.isClean {
            return Color.secondary
        }
        switch state.securityPolicy {
        case .isolated:
            return Color.orange
        case .scriptsOnly:
            return Color.accentColor
        case .trusted:
            return Color.green
        }
    }

    public var body: some View {
        let _ = state.languageRevision
        GeometryReader { geo in
            let totalWidth = geo.size.width
            let showSource = (state.layoutMode == .source || state.layoutMode == .split)
            let showCanvas = (state.layoutMode == .read || state.layoutMode == .split)
            let isSplit = (state.layoutMode == .split)

            let plan = SplitLayoutMath.paneWidthPlan(
                layoutMode: state.layoutMode,
                settledCanvasMode: settledCanvasMode,
                settledSourceMode: settledSourceMode,
                splitRatio: state.splitRatio,
                totalWidth: Double(totalWidth),
                isDragging: isDragging
            )

            HStack(spacing: 0) {
                // Source Pane
                VStack(spacing: 0) {
                    sourcePaneHeader
                    SourceEditorHost(controller: sourceVC)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .frame(width: CGFloat(plan.stableSourceWidth), alignment: .leading)
                .transaction { $0.animation = nil }
                .frame(width: CGFloat(plan.leftWidth), alignment: .leading)
                .clipped()
                .allowsHitTesting(showSource)
                .accessibilityHidden(!showSource)

                // Divider (Split mode only)
                if isSplit {
                    dividerView(totalWidth: totalWidth)
                }

                // Canvas Pane
                VStack(spacing: 0) {
                    canvasPaneHeader
                    WebEditorHost(controller: webVC)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .frame(width: CGFloat(plan.stableCanvasWidth), alignment: .leading)
                .transaction { $0.animation = nil }
                .frame(width: CGFloat(plan.rightWidth), alignment: .leading)
                .clipped()
                .allowsHitTesting(showCanvas)
                .accessibilityHidden(!showCanvas)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(isDragging ? nil : (reduceMotion ? nil : .smooth(duration: 0.26, extraBounce: 0)), value: state.layoutMode)
            .task(id: state.layoutMode) {
                let target = state.layoutMode
                if target == .read {
                    var tx = Transaction()
                    tx.disablesAnimations = true
                    withTransaction(tx) {
                        settledCanvasMode = .read
                    }
                    return
                }
                if target == .source {
                    var tx = Transaction()
                    tx.disablesAnimations = true
                    withTransaction(tx) {
                        settledSourceMode = .source
                    }
                    return
                }
                if reduceMotion {
                    var tx = Transaction()
                    tx.disablesAnimations = true
                    withTransaction(tx) {
                        settledCanvasMode = .split
                        settledSourceMode = .split
                    }
                    return
                }
                try? await Task.sleep(nanoseconds: 280_000_000)
                guard !Task.isCancelled else { return }
                var tx = Transaction()
                tx.disablesAnimations = true
                withTransaction(tx) {
                    settledCanvasMode = .split
                    settledSourceMode = .split
                }
            }
            .coordinateSpace(name: "folioSplitSpace")
            .onChange(of: state.layoutMode) { _, newMode in
                DispatchQueue.main.async {
                    guard let window = NSApp.keyWindow else { return }
                    if let firstResp = window.firstResponder as? NSView {
                        if newMode == .read && (sourceVC.view.isDescendant(of: firstResp) || firstResp.isDescendant(of: sourceVC.view)) {
                            window.makeFirstResponder(webVC.webView)
                        } else if newMode == .source && (webVC.view.isDescendant(of: firstResp) || firstResp.isDescendant(of: webVC.view)) {
                            window.makeFirstResponder(sourceVC.textView)
                        }
                    }
                }
            }
            .onDisappear {
                setResizeCursor(false)
            }
        }
    }

    // MARK: - Source Pane Header (42pt)

    private var sourcePaneHeader: some View {
        HStack(spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "chevron.left.forwardslash.chevron.right")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                Text("HTML")
                    .font(.system(size: 12.5, weight: .medium))
            }

            Spacer(minLength: 8)

            HStack(spacing: 8) {
                Button {
                    state.onFormatSource?()
                } label: {
                    Text(FolioL10n.text("格式化", "Format"))
                        .font(.system(size: 11.5, weight: .medium))
                }
                .buttonStyle(FolioInteractiveButtonStyle(horizontalPadding: 8, verticalPadding: 4))
                .help(FolioL10n.text("格式化 HTML (对齐缩进)", "Format HTML (Indent & Align)"))
                .accessibilityLabel(FolioL10n.text("格式化 HTML", "Format HTML"))

                Text(FolioL10n.text("源码", "Source"))
                    .font(.system(size: 12, weight: .regular))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 14)
        .frame(height: FolioMetrics.paneHeaderHeight)
        .frame(maxWidth: .infinity)
        .background(.bar)
        .overlay(alignment: .bottom) {
            FolioHairline(.horizontal)
        }
    }

    // MARK: - Canvas Pane Header (42pt)

    private var canvasPaneHeader: some View {
        HStack(spacing: 0) {
            HStack(spacing: 5) {
                Image(systemName: state.isVisualEditing ? "pencil.line" : "eye")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(state.isVisualEditing ? Color.accentColor : Color.secondary)

                Text(state.isVisualEditing ? FolioL10n.text("编辑中", "Editing") : FolioL10n.text("只读预览", "Preview"))
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(state.isVisualEditing ? Color.accentColor : Color.primary)
                    .lineLimit(1)
                    .truncationMode(.tail)

                if !state.isVisualEditing && state.readingProgress >= 0.01 {
                    Text("· \(Int((state.readingProgress * 100).rounded()))%")
                        .font(.system(size: 11.5, weight: .regular))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }

            Spacer(minLength: 8)

            HStack(spacing: 8) {
                Button {
                    state.onToggleVisualEditing?()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: state.isVisualEditing ? "checkmark.circle.fill" : "square.and.pencil")
                            .font(.system(size: 11.5, weight: .semibold))
                        Text(state.isVisualEditing ? FolioL10n.text("完成编辑", "Done") : FolioL10n.text("编辑正文", "Edit"))
                            .font(.system(size: 12, weight: .semibold))
                            .lineLimit(1)
                        Text("⌘E")
                            .font(.system(size: 10.5, weight: .medium, design: .rounded))
                            .opacity(state.isVisualEditing ? 0.85 : 0.72)
                            .lineLimit(1)
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    .foregroundStyle(state.isVisualEditing ? Color.white : Color.accentColor)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4.5)
                    .background(
                        Capsule()
                            .fill(state.isVisualEditing ? Color.accentColor : Color.accentColor.opacity(0.13))
                    )
                    .overlay(
                        Capsule()
                            .strokeBorder(
                                state.isVisualEditing ? Color.accentColor : Color.accentColor.opacity(0.32),
                                lineWidth: 1
                            )
                    )
                }
                .buttonStyle(.plain)
                .help(state.isVisualEditing ? FolioL10n.text("退出可视化编辑回到只读阅读 (⌘E)", "Exit visual editing and return to read-only (⌘E)") : FolioL10n.text("进入可视化编辑修改正文 (⌘E)", "Enter visual editing to modify body (⌘E)"))
                .accessibilityLabel(state.isVisualEditing ? FolioL10n.text("完成编辑", "Done Editing") : FolioL10n.text("编辑正文", "Edit Body"))

                FolioHairline(.vertical)
                    .frame(height: 14)

                Button {
                    isSecurityPopoverPresented.toggle()
                } label: {
                    Image(systemName: state.securityPolicy.symbolName)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(securityShieldColor)
                        .frame(width: 24, height: 22)
                }
                .buttonStyle(FolioInteractiveButtonStyle(isSelected: isSecurityPopoverPresented, horizontalPadding: 4, verticalPadding: 3))
                .focusEffectDisabled()
                .popover(isPresented: $isSecurityPopoverPresented, arrowEdge: .bottom) {
                    SecurityStatusPopoverView(
                        currentPolicy: state.securityPolicy,
                        report: state.securityReport,
                        hasSavedFileURL: webVC.document?.fileURL != nil,
                        onSelectPolicy: { policy, remember in
                            isSecurityPopoverPresented = false
                            state.onSelectSecurityPolicy?(policy, remember)
                        },
                        onOpenReport: {
                            isSecurityPopoverPresented = false
                            state.onShowSecurityReport?()
                        }
                    )
                }
                .help(FolioL10n.text("安全模式：\(state.securityPolicy.title)（点击切换或查看扫描报告）", "Security Mode: \(state.securityPolicy.title) (Click to switch or view report)"))
                .accessibilityLabel(FolioL10n.text("安全模式", "Security Mode"))

                FolioHairline(.vertical)
                    .frame(height: 14)

                Menu {
                    ForEach(ReadingAppearance.allCases) { appearance in
                        Button {
                            state.readingAppearance = appearance
                            state.onSelectReadingAppearance?(appearance)
                        } label: {
                            if state.readingAppearance == appearance {
                                Label(appearance.title, systemImage: "checkmark")
                            } else {
                                Text(appearance.title)
                            }
                        }
                    }
                } label: {
                    Image(systemName: state.readingAppearance.symbolName)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(state.readingAppearance == .original ? Color.secondary : Color.accentColor)
                        .frame(width: 24, height: 22)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .frame(width: 26, height: 22)
                .help(FolioL10n.text("阅读护眼主题：\(state.readingAppearance.title)（纯视图，不修改源码）", "Reading Theme: \(state.readingAppearance.title) (View only, does not modify source)"))
                .accessibilityLabel(FolioL10n.text("阅读护眼主题", "Reading Theme"))

                FolioHairline(.vertical)
                    .frame(height: 14)

                // Zoom controls
                HStack(spacing: 4) {
                    Button {
                        state.onZoomOut?()
                    } label: {
                        Image(systemName: "minus")
                            .font(.system(size: 11, weight: .medium))
                            .frame(width: 20, height: 20)
                    }
                    .buttonStyle(FolioInteractiveButtonStyle(horizontalPadding: 2, verticalPadding: 2))
                    .help(FolioL10n.text("缩小 (⌘-)", "Zoom Out (⌘-)"))
                    .accessibilityLabel(FolioL10n.text("缩小", "Zoom Out"))

                    Button {
                        state.onZoomReset?()
                    } label: {
                        Text(ZoomMath.percentageString(for: state.zoomLevel))
                            .font(.system(size: 12, weight: .medium))
                            .monospacedDigit()
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .contentTransition(reduceMotion ? .identity : .numericText(value: state.zoomLevel))
                            .animation(reduceMotion ? nil : .smooth(duration: 0.18), value: state.zoomLevel)
                            .padding(.horizontal, 4)
                    }
                    .buttonStyle(FolioInteractiveButtonStyle(horizontalPadding: 4, verticalPadding: 2))
                    .help(FolioL10n.text("恢复 100%", "Reset to 100%"))
                    .accessibilityLabel(FolioL10n.text("恢复 100% 缩放", "Reset Zoom to 100%"))

                    Button {
                        state.onZoomIn?()
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 11, weight: .medium))
                            .frame(width: 20, height: 20)
                    }
                    .buttonStyle(FolioInteractiveButtonStyle(horizontalPadding: 2, verticalPadding: 2))
                    .help(FolioL10n.text("放大 (⌘+)", "Zoom In (⌘+)"))
                    .accessibilityLabel(FolioL10n.text("放大", "Zoom In"))
                }
            }
        }
        .padding(.horizontal, 14)
        .frame(height: FolioMetrics.paneHeaderHeight)
        .frame(maxWidth: .infinity)
        .background(.bar)
        .overlay(alignment: .bottom) {
            FolioHairline(.horizontal)
        }
    }

    // MARK: - Divider

    private func dividerView(totalWidth: CGFloat) -> some View {
        ZStack {
            Rectangle()
                .fill(FolioColors.hairline)
                .frame(width: 1)

            Capsule()
                .fill(Color.primary.opacity(isDragging || isHoveringDivider ? 0.32 : 0.16))
                .frame(width: 3, height: 28)
        }
        .frame(width: 1)
        .overlay {
            Rectangle()
                .fill(Color.clear)
                .frame(width: FolioMetrics.dividerHitWidth)
                .contentShape(Rectangle())
                .onHover { hovering in
                    isHoveringDivider = hovering
                    setResizeCursor(hovering || isDragging)
                }
                .gesture(
                    DragGesture(minimumDistance: 1, coordinateSpace: .named("folioSplitSpace"))
                        .onChanged { value in
                            if dragStartRatio == nil {
                                dragStartRatio = state.splitRatio
                                settledCanvasMode = .split
                                settledSourceMode = .split
                            }
                            guard let start = dragStartRatio else { return }
                            var transaction = Transaction()
                            transaction.disablesAnimations = true
                            withTransaction(transaction) {
                                state.splitRatio = SplitLayoutMath.ratioFromDrag(
                                    startRatio: start,
                                    deltaX: Double(value.translation.width),
                                    availableWidth: Double(totalWidth)
                                )
                            }
                        }
                        .onEnded { _ in
                            dragStartRatio = nil
                            setResizeCursor(isHoveringDivider)
                        }
                )
                .onTapGesture(count: 2) {
                    if reduceMotion {
                        state.splitRatio = SplitLayoutMath.defaultRatio
                    } else {
                        withAnimation(.smooth(duration: 0.26, extraBounce: 0)) {
                            state.splitRatio = SplitLayoutMath.defaultRatio
                        }
                    }
                }
        }
    }

    private func setResizeCursor(_ active: Bool) {
        if active && !isCursorPushed {
            NSCursor.resizeLeftRight.push()
            isCursorPushed = true
        } else if !active && isCursorPushed {
            NSCursor.pop()
            isCursorPushed = false
        }
    }
}
