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
    @State private var isAppearancePopoverPresented: Bool = false
    @State private var isHoveringAppearanceButton: Bool = false
    @State private var isDesignOverlayPopoverPresented: Bool = false
    @State private var isHoveringDesignButton: Bool = false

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

    // MARK: - Source Pane Header (32pt)

    private var sourcePaneHeader: some View {
        HStack(spacing: 0) {
            HStack(spacing: 5) {
                Image(systemName: "chevron.left.forwardslash.chevron.right")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                Text("HTML")
                    .font(.system(size: 11.5, weight: .medium))
            }

            Spacer(minLength: 8)

            HStack(spacing: 8) {
                Button {
                    state.onFormatSource?()
                } label: {
                    Text(FolioL10n.text("格式化", "Format"))
                        .font(.system(size: 11.5, weight: .medium))
                }
                .buttonStyle(FolioInteractiveButtonStyle(horizontalPadding: 7, verticalPadding: 3))
                .help(FolioL10n.text("格式化 HTML (对齐缩进)", "Format HTML (Indent & Align)"))
                .accessibilityLabel(FolioL10n.text("格式化 HTML", "Format HTML"))

                Text(FolioL10n.text("源码", "Source"))
                    .font(.system(size: 11.5, weight: .regular))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 14)
        .frame(height: FolioMetrics.paneHeaderHeight)
        .frame(maxWidth: .infinity)
        .background(FolioColors.secondaryBar)
        .background(Color(nsColor: .windowBackgroundColor))
        .overlay(alignment: .bottom) {
            FolioHairline(.horizontal)
        }
    }

    // MARK: - Canvas Pane Header (32pt)

    private var canvasPaneHeader: some View {
        HStack(spacing: 0) {
            HStack(spacing: 4.5) {
                Image(systemName: state.isVisualEditing ? "pencil.line" : "eye")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(state.isVisualEditing ? Color.accentColor : Color.secondary)

                Text(state.isVisualEditing ? FolioL10n.text("编辑中", "Editing") : FolioL10n.text("只读预览", "Preview"))
                    .font(.system(size: 11.5, weight: .medium))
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
            .padding(.horizontal, 7)
            .padding(.vertical, 2.5)
            .background(
                Capsule()
                    .fill(state.isVisualEditing ? Color.accentColor.opacity(0.12) : Color.primary.opacity(0.05))
            )

            Spacer(minLength: 8)

            HStack(spacing: 6) {
                Button {
                    state.onToggleVisualEditing?()
                } label: {
                    HStack(spacing: 4.5) {
                        Image(systemName: state.isVisualEditing ? "checkmark.circle.fill" : "square.and.pencil")
                            .font(.system(size: 11, weight: .semibold))
                        Text(state.isVisualEditing ? FolioL10n.text("完成编辑", "Done") : FolioL10n.text("编辑正文", "Edit"))
                            .font(.system(size: 11.5, weight: .semibold))
                            .lineLimit(1)
                        Text("⌘E")
                            .font(.system(size: 10, weight: .medium, design: .rounded))
                            .opacity(state.isVisualEditing ? 0.85 : 0.72)
                            .lineLimit(1)
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    .foregroundStyle(state.isVisualEditing ? Color.white : Color.accentColor)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 3)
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

                HStack(spacing: 2) {
                    Button {
                        isSecurityPopoverPresented.toggle()
                    } label: {
                        Image(systemName: state.securityPolicy.symbolName)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(securityShieldColor)
                            .frame(width: 20, height: 18)
                    }
                    .buttonStyle(FolioInteractiveButtonStyle(isSelected: isSecurityPopoverPresented, cornerRadius: 5, horizontalPadding: 3, verticalPadding: 2))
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

                    Button {
                        isAppearancePopoverPresented.toggle()
                    } label: {
                        Image(systemName: state.readingAppearance.symbolName)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle((state.readingAppearance == .original && !isHoveringAppearanceButton && !isAppearancePopoverPresented) ? Color.secondary : Color.accentColor)
                            .scaleEffect(reduceMotion ? 1.0 : (isHoveringAppearanceButton ? 1.12 : 1.0))
                            .rotationEffect(.degrees((!reduceMotion && isHoveringAppearanceButton && state.readingAppearance == .original) ? 18 : 0))
                            .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: isHoveringAppearanceButton)
                            .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
                            .frame(width: 20, height: 18)
                    }
                    .buttonStyle(FolioInteractiveButtonStyle(isSelected: isAppearancePopoverPresented || state.readingAppearance != .original, cornerRadius: 5, horizontalPadding: 3, verticalPadding: 2))
                    .onHover { hovering in
                        isHoveringAppearanceButton = hovering
                    }
                    .focusEffectDisabled()
                    .popover(isPresented: $isAppearancePopoverPresented, arrowEdge: .bottom) {
                        ReadingAppearancePopoverView(
                            currentAppearance: state.readingAppearance,
                            onSelect: { appearance in
                                state.readingAppearance = appearance
                                state.onSelectReadingAppearance?(appearance)
                                isAppearancePopoverPresented = false
                            }
                        )
                    }
                    .help(FolioL10n.text("阅读护眼主题：\(state.readingAppearance.title)（纯视图，不修改源码）", "Reading Theme: \(state.readingAppearance.title) (View only, does not modify source)"))
                    .accessibilityLabel(FolioL10n.text("阅读护眼主题", "Reading Theme"))

                    Button {
                        isDesignOverlayPopoverPresented.toggle()
                    } label: {
                        Image(systemName: "square.dashed")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle((state.isDesignOverlayEnabled || isHoveringDesignButton || isDesignOverlayPopoverPresented) ? Color.accentColor : Color.secondary)
                            .scaleEffect(reduceMotion ? 1.0 : (isHoveringDesignButton ? 1.12 : 1.0))
                            .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: isHoveringDesignButton)
                            .frame(width: 20, height: 18)
                    }
                    .buttonStyle(FolioInteractiveButtonStyle(isSelected: isDesignOverlayPopoverPresented || state.isDesignOverlayEnabled, cornerRadius: 5, horizontalPadding: 3, verticalPadding: 2))
                    .onHover { hovering in
                        isHoveringDesignButton = hovering
                    }
                    .focusEffectDisabled()
                    .popover(isPresented: $isDesignOverlayPopoverPresented, arrowEdge: .bottom) {
                        DesignOverlayPopoverView(
                            isEnabled: state.isDesignOverlayEnabled,
                            onSetEnabled: { enabled in
                                if let onSet = state.onSetDesignOverlay {
                                    onSet(enabled)
                                } else if enabled != state.isDesignOverlayEnabled {
                                    state.onToggleDesignOverlay?()
                                }
                            }
                        )
                    }
                    .help(FolioL10n.text(
                        "元素线框与盒模型：\(state.isDesignOverlayEnabled ? "已开启" : "已关闭")（点击打开设置与说明 · ⌥⌘B）",
                        "Element Wireframe & Box Model: \(state.isDesignOverlayEnabled ? "On" : "Off") (Click for settings & guide · ⌥⌘B)"
                    ))
                    .accessibilityLabel(FolioL10n.text("元素线框与盒模型", "Element Wireframe & Box Model"))
                }
                .padding(.horizontal, 3)
                .padding(.vertical, 2)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(FolioColors.controlGroupBackground)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(FolioColors.controlGroupBorder, lineWidth: 0.75)
                )

                // Zoom controls
                HStack(spacing: 1) {
                    Button {
                        state.onZoomOut?()
                    } label: {
                        Image(systemName: "minus")
                            .font(.system(size: 10.5, weight: .medium))
                            .frame(width: 18, height: 18)
                    }
                    .buttonStyle(FolioInteractiveButtonStyle(cornerRadius: 5, horizontalPadding: 2, verticalPadding: 2))
                    .help(FolioL10n.text("缩小 (⌘-)", "Zoom Out (⌘-)"))
                    .accessibilityLabel(FolioL10n.text("缩小", "Zoom Out"))

                    Button {
                        state.onZoomReset?()
                    } label: {
                        Text(ZoomMath.percentageString(for: state.zoomLevel))
                            .font(.system(size: 11.5, weight: .medium))
                            .monospacedDigit()
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                            .contentTransition(reduceMotion ? .identity : .numericText(value: state.zoomLevel))
                            .animation(reduceMotion ? nil : .smooth(duration: 0.18), value: state.zoomLevel)
                            .padding(.horizontal, 4)
                    }
                    .buttonStyle(FolioInteractiveButtonStyle(cornerRadius: 5, horizontalPadding: 3, verticalPadding: 2))
                    .help(FolioL10n.text("恢复 100%", "Reset to 100%"))
                    .accessibilityLabel(FolioL10n.text("恢复 100% 缩放", "Reset Zoom to 100%"))

                    Button {
                        state.onZoomIn?()
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 10.5, weight: .medium))
                            .frame(width: 18, height: 18)
                    }
                    .buttonStyle(FolioInteractiveButtonStyle(cornerRadius: 5, horizontalPadding: 2, verticalPadding: 2))
                    .help(FolioL10n.text("放大 (⌘+)", "Zoom In (⌘+)"))
                    .accessibilityLabel(FolioL10n.text("放大", "Zoom In"))
                }
                .padding(.horizontal, 3)
                .padding(.vertical, 2)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(FolioColors.controlGroupBackground)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(FolioColors.controlGroupBorder, lineWidth: 0.75)
                )
            }
        }
        .padding(.horizontal, 14)
        .frame(height: FolioMetrics.paneHeaderHeight)
        .frame(maxWidth: .infinity)
        .background(FolioColors.secondaryBar)
        .background(Color(nsColor: .windowBackgroundColor))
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

private struct ReadingAppearancePopoverView: View {
    let currentAppearance: ReadingAppearance
    let onSelect: (ReadingAppearance) -> Void

    @State private var languageRevision: Int = 0

    private func swatchFillColor(for appearance: ReadingAppearance) -> Color {
        switch appearance {
        case .original:
            return Color.white
        case .sepia:
            return Color(red: 0xF6 / 255.0, green: 0xF0 / 255.0, blue: 0xE4 / 255.0)
        case .dark:
            return Color(red: 0x1C / 255.0, green: 0x1C / 255.0, blue: 0x1E / 255.0)
        }
    }

    private func swatchBorderColor(for appearance: ReadingAppearance, isSelected: Bool) -> Color {
        if isSelected {
            return Color.accentColor.opacity(0.85)
        }
        switch appearance {
        case .original:
            return Color.black.opacity(0.16)
        case .sepia:
            return Color(red: 0.45, green: 0.36, blue: 0.24).opacity(0.24)
        case .dark:
            return Color.white.opacity(0.20)
        }
    }

    private func swatchIconColor(for appearance: ReadingAppearance) -> Color {
        switch appearance {
        case .original:
            return Color(red: 0.22, green: 0.22, blue: 0.25)
        case .sepia:
            return Color(red: 0x5B / 255.0, green: 0x46 / 255.0, blue: 0x2B / 255.0)
        case .dark:
            return Color(red: 0.92, green: 0.92, blue: 0.95)
        }
    }

    var body: some View {
        let _ = languageRevision
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center, spacing: 8) {
                Image(systemName: "sparkles")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(Color.accentColor)

                VStack(alignment: .leading, spacing: 1.5) {
                    Text(FolioL10n.text("阅读显示模式", "Reading Appearance"))
                        .font(.system(size: 12.5, weight: .semibold))
                    Text(FolioL10n.text("仅改变视图显示，不修改源码", "View only, source untouched"))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 4)
            .padding(.top, 2)
            .padding(.bottom, 2)

            FolioHairline(.horizontal)
                .padding(.vertical, 2)

            ForEach(ReadingAppearance.allCases) { appearance in
                let isSelected = appearance == currentAppearance
                Button {
                    onSelect(appearance)
                } label: {
                    HStack(alignment: .center, spacing: 9) {
                        ZStack {
                            RoundedRectangle(cornerRadius: FolioMetrics.cornerRadiusSM, style: .continuous)
                                .fill(swatchFillColor(for: appearance))
                                .overlay {
                                    RoundedRectangle(cornerRadius: FolioMetrics.cornerRadiusSM, style: .continuous)
                                        .strokeBorder(
                                            swatchBorderColor(for: appearance, isSelected: isSelected),
                                            lineWidth: isSelected ? 1.25 : 0.75
                                        )
                                }

                            Image(systemName: appearance.symbolName)
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(swatchIconColor(for: appearance))
                        }
                        .frame(width: 28, height: 28)

                        VStack(alignment: .leading, spacing: 1.5) {
                            Text(appearance.title)
                                .font(.system(size: 12.5, weight: isSelected ? .semibold : .medium))
                                .foregroundStyle(Color.primary)
                            Text(appearance.subtitle)
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                                .multilineTextAlignment(.leading)
                        }

                        Spacer(minLength: 4)

                        if isSelected {
                            Image(systemName: "checkmark")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(Color.accentColor)
                        }
                    }
                    .padding(.horizontal, 4)
                    .padding(.vertical, 3)
                    .contentShape(Rectangle())
                }
                .buttonStyle(FolioInteractiveButtonStyle(isSelected: isSelected, cornerRadius: FolioMetrics.cornerRadiusSM, horizontalPadding: 4, verticalPadding: 4))
                .focusEffectDisabled()
            }
        }
        .padding(10)
        .frame(width: 248)
        .onReceive(NotificationCenter.default.publisher(for: .folioLanguageDidChange)) { _ in
            languageRevision &+= 1
        }
    }
}

private struct DesignOverlayPopoverView: View {
    let isEnabled: Bool
    let onSetEnabled: (Bool) -> Void

    @State private var languageRevision: Int = 0

    var body: some View {
        let _ = languageRevision
        VStack(alignment: .leading, spacing: 8) {
            // Top Header
            HStack(alignment: .center, spacing: 8) {
                Image(systemName: "square.dashed")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(isEnabled ? Color.accentColor : Color.secondary)

                VStack(alignment: .leading, spacing: 1.5) {
                    Text(FolioL10n.text("元素线框与盒模型", "Element Wireframe & Box Model"))
                        .font(.system(size: 12.5, weight: .semibold))
                    Text("⌥⌘B")
                        .font(.system(size: 10.5, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 4)

                HStack(spacing: 4) {
                    Circle()
                        .fill(isEnabled ? Color.green : Color.secondary.opacity(0.65))
                        .frame(width: 6, height: 6)
                    Text(isEnabled ? FolioL10n.text("已开启", "On") : FolioL10n.text("已关闭", "Off"))
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(isEnabled ? Color.primary : Color.secondary)
                }
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(
                    Capsule()
                        .fill(isEnabled ? Color.green.opacity(0.14) : Color.primary.opacity(0.06))
                )
            }
            .padding(.horizontal, 2)

            FolioHairline(.horizontal)

            // Switch Row
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 1.5) {
                    Text(FolioL10n.text("开启画布元素检查", "Enable Element Inspection"))
                        .font(.system(size: 12, weight: .medium))
                    Text(FolioL10n.text("阅读、编辑与分屏预览均适用", "Works in Read, Edit & Split views"))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 4)

                Toggle(isOn: Binding(get: { isEnabled }, set: { onSetEnabled($0) })) {
                    EmptyView()
                }
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
            }
            .padding(.horizontal, 2)

            FolioHairline(.horizontal)

            // Feature Legend List
            VStack(alignment: .leading, spacing: 8) {
                // 1. Hover Outline
                HStack(alignment: .top, spacing: 9) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(Color(red: 0.0, green: 0.48, blue: 1.0).opacity(0.10))
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .strokeBorder(
                                Color(red: 0.0, green: 0.48, blue: 1.0),
                                style: StrokeStyle(lineWidth: 1.25, dash: [2.5, 2])
                            )
                    }
                    .frame(width: 22, height: 22)
                    .padding(.top, 1)

                    VStack(alignment: .leading, spacing: 1.5) {
                        Text(FolioL10n.text("悬停轮廓", "Hover Outline"))
                            .font(.system(size: 11.5, weight: .semibold))
                        Text(FolioL10n.text("移动鼠标即可实时显示元素边界与标签类名", "Hover anywhere to inspect element bounds and tag/class"))
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                // 2. Padding / Margin Box Model
                HStack(alignment: .top, spacing: 9) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(Color(red: 246 / 255.0, green: 178 / 255.0, blue: 107 / 255.0).opacity(0.45))
                            .overlay {
                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                    .strokeBorder(Color(red: 246 / 255.0, green: 178 / 255.0, blue: 107 / 255.0), lineWidth: 0.9)
                            }
                        RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                            .fill(Color(red: 147 / 255.0, green: 196 / 255.0, blue: 125 / 255.0).opacity(0.55))
                            .overlay {
                                RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                                    .strokeBorder(Color(red: 147 / 255.0, green: 196 / 255.0, blue: 125 / 255.0), lineWidth: 0.8)
                            }
                            .frame(width: 13, height: 13)
                    }
                    .frame(width: 22, height: 22)
                    .padding(.top, 1)

                    VStack(alignment: .leading, spacing: 1.5) {
                        Text(FolioL10n.text("Padding / Margin 盒模型", "Padding / Margin Box Model"))
                            .font(.system(size: 11.5, weight: .semibold))
                        Text(FolioL10n.text("点击元素展示四边内外边距色带与像素宽高", "Click an element to visualize padding/margin bands & pixel dimensions"))
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                // 3. Breadcrumb Parent Selector
                HStack(alignment: .top, spacing: 9) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(Color.primary.opacity(0.06))
                        Image(systemName: "rectangle.3.group")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Color.accentColor)
                    }
                    .frame(width: 22, height: 22)
                    .padding(.top, 1)

                    VStack(alignment: .leading, spacing: 1.5) {
                        Text(FolioL10n.text("面包屑点选父容器", "Breadcrumb Parent Selector"))
                            .font(.system(size: 11.5, weight: .semibold))
                        Text(FolioL10n.text("点击底栏面包屑可向上锁定父卡片，配合右侧检查器（⌥⌘I）精确调参", "Click bottom breadcrumbs to lock parent containers and inspect styles"))
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(.horizontal, 2)

            FolioHairline(.horizontal)

            // Bottom Note
            Text(FolioL10n.text(
                "默认关闭以保持纯净阅读；分屏模式下按住 ⌘ 定位源码时会自动暂隐。",
                "Off by default for distraction-free reading. Automatically yields to ⌘-inspect in Split view."
            ))
            .font(.system(size: 10.5))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 2)
        }
        .padding(12)
        .frame(width: 288)
        .onReceive(NotificationCenter.default.publisher(for: .folioLanguageDidChange)) { _ in
            languageRevision &+= 1
        }
    }
}
