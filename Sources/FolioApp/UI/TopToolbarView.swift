import AppKit
import SwiftUI
import FolioCore

public struct TopToolbarView: View {
    @ObservedObject public var state: WorkspaceState
    @Namespace private var modeNS
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    @State private var isRenamePopoverPresented: Bool = false
    @State private var renameDraft: String = ""
    @State private var renameError: String? = nil
    @State private var isTitleHovered: Bool = false
    @FocusState private var isNameFieldFocused: Bool

    public init(state: WorkspaceState) {
        self.state = state
    }

    public var body: some View {
        let _ = state.languageRevision
        let chromeLayout = WindowChromeMetrics.layout(
            isTabBarVisible: state.isTabBarVisible,
            isFullScreen: state.isFullScreen,
            reportedSafeAreaTop: state.titlebarSafeAreaTop
        )
        GeometryReader { geo in
            let sideMaxWidth = max(110, (geo.size.width - 236) / 2 - 12)
            ZStack {
                leftSection(maxWidth: sideMaxWidth, leadingInset: CGFloat(chromeLayout.toolbarLeadingInset))
                centerSection
                rightSection

                if state.isMergeDropTarget {
                    mergeDropBanner
                }
            }
            .frame(width: geo.size.width, height: FolioMetrics.toolbarHeight)
        }
        .frame(height: FolioMetrics.toolbarHeight)
        .frame(maxWidth: .infinity)
        .background {
            WindowDragOverlay()
                .background(.bar)
        }
        .overlay(alignment: .bottom) {
            FolioHairline(.horizontal)
        }
    }

    // MARK: - Merge Drop Banner

    private var mergeDropBanner: some View {
        HStack(spacing: 6) {
            Image(systemName: "rectangle.stack.badge.plus")
                .font(.system(size: 12, weight: .semibold))
            Text(FolioL10n.text("松开以合并为标签页", "Release to merge into tab"))
                .font(.system(size: 12.5, weight: .medium))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 5)
        .background {
            Capsule()
                .fill(.ultraThinMaterial)
                .overlay {
                    Capsule()
                        .stroke(Color.accentColor.opacity(0.6), lineWidth: 1.5)
                }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            RoundedRectangle(cornerRadius: 8)
                .stroke(Color.accentColor.opacity(0.5), lineWidth: 2)
                .background(Color.accentColor.opacity(0.12))
        }
        .allowsHitTesting(false)
        .transition(.opacity)
    }

    // MARK: - Left Section

    private func leftSection(maxWidth: CGFloat, leadingInset: CGFloat) -> some View {
        HStack(spacing: 8) {
            Button {
                if reduceMotion {
                    state.isSidebarOpen.toggle()
                } else {
                    withAnimation(.smooth(duration: 0.24, extraBounce: 0)) {
                        state.isSidebarOpen.toggle()
                    }
                }
            } label: {
                Image(systemName: "sidebar.left")
                    .font(.system(size: 12.5, weight: .medium))
            }
            .buttonStyle(FolioInteractiveButtonStyle(isSelected: state.isSidebarOpen, horizontalPadding: 6, verticalPadding: 4))
            .help(FolioL10n.text("切换文稿侧栏 (⌘0)", "Toggle Document Sidebar (⌘0)"))
            .accessibilityLabel(FolioL10n.text("切换文稿侧栏", "Toggle Document Sidebar"))

            HStack(spacing: 5) {
                Text(state.documentTitle)
                    .font(.system(size: 12.5, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .contentShape(Rectangle())
                    .onTapGesture(count: 2) {
                        openRenamePopover()
                    }

                if state.isDocumentEdited {
                    Circle()
                        .fill(Color.secondary)
                        .frame(width: 6, height: 6)
                        .help(FolioL10n.text("有未保存的修改", "Unsaved changes"))
                        .accessibilityLabel(FolioL10n.text("有未保存的修改", "Unsaved changes"))
                }

                Button {
                    openRenamePopover()
                } label: {
                    Image(systemName: "pencil")
                        .font(.system(size: 11, weight: .medium))
                        .opacity(isTitleHovered ? 0.95 : 0.48)
                }
                .buttonStyle(.plain)
                .help(FolioL10n.text("重命名文件", "Rename File"))
                .accessibilityLabel(FolioL10n.text("重命名文件", "Rename File"))
            }
            .onHover { hovering in
                isTitleHovered = hovering
            }
            .popover(isPresented: $isRenamePopoverPresented, arrowEdge: .bottom) {
                renamePopoverContent
            }
        }
        .padding(.leading, leadingInset)
        .frame(maxWidth: maxWidth, alignment: .leading)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func openRenamePopover() {
        renameDraft = FileRenameHelper.stem(for: state.documentTitle)
        renameError = nil
        isRenamePopoverPresented = true
    }

    private func performRename() {
        if let err = state.onRenameDocument?(renameDraft) {
            renameError = err
        } else {
            renameError = nil
            isRenamePopoverPresented = false
        }
    }

    private var renamePopoverContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(FolioL10n.text("重命名文件", "Rename File"))
                .font(.system(size: 12.5, weight: .semibold))

            TextField(FolioL10n.text("输入新文件名", "Enter new file name"), text: $renameDraft)
                .textFieldStyle(.roundedBorder)
                .focused($isNameFieldFocused)
                .onSubmit {
                    performRename()
                }

            if let error = renameError, !error.isEmpty {
                Text(error)
                    .font(.system(size: 11))
                    .foregroundStyle(.red)
            }

            HStack {
                Spacer()
                Button(FolioL10n.text("取消", "Cancel")) {
                    renameError = nil
                    isRenamePopoverPresented = false
                }
                Button(FolioL10n.text("重命名", "Rename")) {
                    performRename()
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(14)
        .frame(width: 280)
        .task {
            isNameFieldFocused = true
        }
    }

    // MARK: - Center Section (Mode Switcher)

    private var centerSection: some View {
        HStack(spacing: 2) {
            ForEach(WorkspaceLayoutMode.allCases) { mode in
                let isSelected = state.layoutMode == mode
                Button {
                    if let onSelect = state.onSelectLayoutMode {
                        onSelect(mode)
                    } else {
                        state.layoutMode = mode
                    }
                } label: {
                    HStack(spacing: 4.5) {
                        Image(systemName: mode.symbolName)
                            .font(.system(size: 11.5, weight: .medium))
                        Text(mode.title)
                            .font(.system(size: 12, weight: .medium))
                    }
                    .foregroundStyle(isSelected ? Color.primary : Color.secondary)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 3.5)
                    .background {
                        if isSelected {
                            activePillView
                        }
                    }
                    .contentShape(RoundedRectangle(cornerRadius: 6.5, style: .continuous))
                }
                .buttonStyle(.plain)
                .help("\(mode.title) (\(mode.shortcutHint))")
                .accessibilityLabel(mode.title)
            }
        }
        .padding(2.5)
        .folioGlassPill(cornerRadius: 9)
        .animation(reduceMotion ? nil : .smooth(duration: 0.26, extraBounce: 0), value: state.layoutMode)
    }

    @ViewBuilder
    private var activePillView: some View {
        if colorScheme == .dark {
            RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                .fill(Color.white.opacity(0.18))
                .matchedGeometryEffect(id: "active-mode-pill", in: modeNS)
                .allowsHitTesting(false)
        } else {
            RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                .fill(Color.white)
                .shadow(color: Color.black.opacity(0.10), radius: 2, x: 0, y: 1)
                .matchedGeometryEffect(id: "active-mode-pill", in: modeNS)
                .allowsHitTesting(false)
        }
    }

    // MARK: - Right Section

    private var rightSection: some View {
        HStack(spacing: 6) {
            Button {
                state.copyFeedbackToken = UUID()
                state.onCopySource?()
            } label: {
                HStack(spacing: 5) {
                    if state.copyFeedbackToken != nil {
                        Image(systemName: "checkmark")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.green)
                        Text(FolioL10n.text("已复制", "Copied"))
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(.green)
                    } else {
                        Image(systemName: "doc.on.doc")
                            .font(.system(size: 11, weight: .regular))
                        Text(FolioL10n.text("复制源码", "Copy Source"))
                            .font(.system(size: 11.5, weight: .medium))
                    }
                }
                .frame(width: FolioL10n.isChinese ? 78 : 94)
                .contentTransition(.opacity)
            }
            .buttonStyle(FolioInteractiveButtonStyle(horizontalPadding: 6, verticalPadding: 3.5))
            .help(FolioL10n.text("复制整篇 HTML 源码", "Copy Entire HTML Source"))
            .accessibilityLabel(FolioL10n.text("复制源码", "Copy Source"))
            .task(id: state.copyFeedbackToken) {
                guard state.copyFeedbackToken != nil else { return }
                try? await Task.sleep(nanoseconds: 1_200_000_000)
                state.copyFeedbackToken = nil
            }

            Button {
                state.onOpenVersionHistory?()
            } label: {
                Image(systemName: "clock.arrow.circlepath")
                    .font(.system(size: 12.5, weight: .medium))
            }
            .buttonStyle(FolioInteractiveButtonStyle(horizontalPadding: 6, verticalPadding: 4))
            .help(FolioL10n.text("历史版本与对比 (⌃⌘H)", "Version History & Diff (⌃⌘H)"))
            .accessibilityLabel(FolioL10n.text("历史版本与对比", "Version History & Diff"))

            Button {
                if reduceMotion {
                    state.isInspectorOpen.toggle()
                } else {
                    withAnimation(.smooth(duration: 0.24, extraBounce: 0)) {
                        state.isInspectorOpen.toggle()
                    }
                }
            } label: {
                Image(systemName: "sidebar.right")
                    .font(.system(size: 12.5, weight: .medium))
            }
            .buttonStyle(FolioInteractiveButtonStyle(isSelected: state.isInspectorOpen, horizontalPadding: 6, verticalPadding: 4))
            .help(FolioL10n.text("切换样式与 CSS 检查器 (⌥⌘I)", "Toggle Style & CSS Inspector (⌥⌘I)"))
            .accessibilityLabel(FolioL10n.text("切换检查器", "Toggle Inspector"))
        }
        .padding(.trailing, 14)
        .frame(maxWidth: .infinity, alignment: .trailing)
    }
}

// MARK: - Window Drag Overlay

private struct WindowDragOverlay: NSViewRepresentable {
    func makeNSView(context: Context) -> WindowDragView {
        WindowDragView()
    }

    func updateNSView(_ nsView: WindowDragView, context: Context) {}
}

private final class WindowDragView: NSView {
    override var mouseDownCanMoveWindow: Bool {
        true
    }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 {
            window?.performZoom(nil)
            return
        }
        guard let win = window else {
            super.mouseDown(with: event)
            return
        }
        win.performDrag(with: event)
        WindowMergeCoordinator.shared.finishDrag(for: win)
    }
}
