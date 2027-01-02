import SwiftUI
import UniformTypeIdentifiers
import FolioCore

public struct FolioWorkspaceView: View {
    @ObservedObject public var state: WorkspaceState
    @ObservedObject public var sidebarViewModel: SidebarViewModel
    @ObservedObject public var inspectorViewModel: InspectorViewModel
    public let sourceVC: SourceEditorViewController
    public let webVC: WebEditorViewController

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var isFindFieldFocused: Bool
    @State private var isChromeHTMLDropTargeted: Bool = false

    public init(
        state: WorkspaceState,
        sidebarViewModel: SidebarViewModel,
        inspectorViewModel: InspectorViewModel,
        sourceVC: SourceEditorViewController,
        webVC: WebEditorViewController
    ) {
        self.state = state
        self.sidebarViewModel = sidebarViewModel
        self.inspectorViewModel = inspectorViewModel
        self.sourceVC = sourceVC
        self.webVC = webVC
    }

    public var body: some View {
        let _ = state.languageRevision
        let chromeLayout = WindowChromeMetrics.layout(
            isTabBarVisible: state.isTabBarVisible,
            isFullScreen: state.isFullScreen,
            reportedSafeAreaTop: state.titlebarSafeAreaTop
        )
        VStack(spacing: 0) {
            if chromeLayout.topChromeInset > 0 {
                Color.clear
                    .frame(height: CGFloat(chromeLayout.topChromeInset))
                    .frame(maxWidth: .infinity)
                    .background(.bar)
                    .overlay(alignment: .bottom) {
                        FolioHairline(.horizontal)
                    }
            }

            // 1. Top Liquid Glass Toolbar
            TopToolbarView(state: state)
                .onDrop(of: [.fileURL], isTargeted: $isChromeHTMLDropTargeted) { handleHTMLDrop(providers: $0) }

            // 2. Middle HStack (Sidebar + Center Workspace + Inspector)
            HStack(spacing: 0) {
                // Left Sidebar Container
                HStack(spacing: 0) {
                    SidebarView(viewModel: sidebarViewModel)
                        .frame(width: FolioMetrics.sidebarWidth)
                    FolioHairline(.vertical)
                }
                .frame(width: FolioMetrics.sidebarWidth, alignment: .leading)
                .frame(width: state.isSidebarOpen ? FolioMetrics.sidebarWidth : 0, alignment: .leading)
                .clipped()
                .allowsHitTesting(state.isSidebarOpen)
                .accessibilityHidden(!state.isSidebarOpen)
                .animation(reduceMotion ? nil : .smooth(duration: 0.24, extraBounce: 0), value: state.isSidebarOpen)
                .onDrop(of: [.fileURL], isTargeted: $isChromeHTMLDropTargeted) { handleHTMLDrop(providers: $0) }

                // Center Main Area
                VStack(spacing: 0) {
                    if state.showExternalChangeBanner {
                        externalChangeBannerView
                    }

                    if state.isFindBarVisible {
                        findBarView
                    }

                    SplitWorkspaceView(state: state, sourceVC: sourceVC, webVC: webVC)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                // Right Inspector Container
                HStack(spacing: 0) {
                    FolioHairline(.vertical)
                    InspectorView(viewModel: inspectorViewModel)
                        .frame(width: FolioMetrics.inspectorWidth)
                }
                .frame(width: FolioMetrics.inspectorWidth, alignment: .trailing)
                .frame(width: state.isInspectorOpen ? FolioMetrics.inspectorWidth : 0, alignment: .trailing)
                .clipped()
                .allowsHitTesting(state.isInspectorOpen)
                .accessibilityHidden(!state.isInspectorOpen)
                .animation(reduceMotion ? nil : .smooth(duration: 0.24, extraBounce: 0), value: state.isInspectorOpen)
                .onDrop(of: [.fileURL], isTargeted: $isChromeHTMLDropTargeted) { handleHTMLDrop(providers: $0) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            // 3. Bottom Status Bar
            BottomStatusBarView(state: state)
                .onDrop(of: [.fileURL], isTargeted: $isChromeHTMLDropTargeted) { handleHTMLDrop(providers: $0) }
        }
        .frame(minWidth: 780, minHeight: 520)
        .ignoresSafeArea(.container, edges: .top)
        .overlay {
            if state.isHTMLDropTargeted || isChromeHTMLDropTargeted {
                htmlDropOverlay
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: state.isHTMLDropTargeted || isChromeHTMLDropTargeted)
        .onChange(of: state.isFindBarVisible) { _, isVisible in
            if isVisible {
                DispatchQueue.main.async {
                    isFindFieldFocused = true
                }
            }
        }
        .onAppear {
            if state.isFindBarVisible {
                DispatchQueue.main.async {
                    isFindFieldFocused = true
                }
            }
        }
    }

    // MARK: - External Change Banner (32pt)

    private var externalChangeBannerView: some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.orange)

            Text(FolioL10n.text("检测到文件已被外部程序修改，是否重新加载？", "The file has been modified externally. Reload it?"))
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Color.primary.opacity(0.9))

            Spacer()

            Button(FolioL10n.text("重新加载", "Reload")) {
                state.showExternalChangeBanner = false
                state.onReloadExternal?()
            }
            .buttonStyle(FolioInteractiveButtonStyle(
                cornerRadius: FolioMetrics.cornerRadiusSM,
                horizontalPadding: 8,
                verticalPadding: 3
            ))
            .background(
                RoundedRectangle(cornerRadius: FolioMetrics.cornerRadiusSM, style: .continuous)
                    .fill(Color.orange.opacity(0.18))
            )
            .font(.system(size: 11.5, weight: .medium))
            .foregroundStyle(Color.orange)

            Button(FolioL10n.text("忽略", "Ignore")) {
                state.showExternalChangeBanner = false
                state.onIgnoreExternal?()
            }
            .buttonStyle(FolioInteractiveButtonStyle(
                cornerRadius: FolioMetrics.cornerRadiusSM,
                horizontalPadding: 8,
                verticalPadding: 3
            ))
            .font(.system(size: 11.5, weight: .regular))
            .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 14)
        .frame(height: 32)
        .background(Color.orange.opacity(0.08))
        .overlay(alignment: .bottom) {
            FolioHairline(.horizontal)
        }
    }

    // MARK: - Lightweight Find Bar (36pt) with Optional Replace Row (32pt)

    private var findBarView: some View {
        VStack(spacing: 0) {
            // Find Row (36pt)
            HStack(spacing: 8) {
                if state.isVisualEditing {
                    Button {
                        state.isReplaceVisible.toggle()
                    } label: {
                        Image(systemName: state.isReplaceVisible ? "chevron.down" : "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 16, height: 16)
                    }
                    .buttonStyle(FolioInteractiveButtonStyle(horizontalPadding: 2, verticalPadding: 2))
                    .help(state.isReplaceVisible ? FolioL10n.text("折叠替换栏", "Collapse Replace Bar") : FolioL10n.text("展开替换栏 (⌥⌘F)", "Expand Replace Bar (⌥⌘F)"))
                    .accessibilityLabel(FolioL10n.text("展开/折叠替换栏", "Expand/Collapse Replace Bar"))
                }

                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)

                    TextField(FolioL10n.text("在文档中查找...", "Find in document..."), text: $state.findQuery)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                        .focused($isFindFieldFocused)
                        .onSubmit {
                            state.onFindNext?()
                        }

                    if !state.findQuery.isEmpty {
                        Text(state.findTotalMatches > 0 ? "\(state.findCurrentMatch)/\(state.findTotalMatches)" : FolioL10n.text("无匹配", "No matches"))
                            .font(.system(size: 11, design: .monospaced))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4.5)
                .background(
                    RoundedRectangle(cornerRadius: FolioMetrics.cornerRadiusSM, style: .continuous)
                        .fill(Color.primary.opacity(0.05))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: FolioMetrics.cornerRadiusSM, style: .continuous)
                        .strokeBorder(FolioColors.hairline, lineWidth: 1)
                )

                HStack(spacing: 2) {
                    Button {
                        state.onFindPrevious?()
                    } label: {
                        Image(systemName: "chevron.up")
                            .font(.system(size: 11, weight: .medium))
                            .frame(width: 20, height: 20)
                    }
                    .buttonStyle(FolioInteractiveButtonStyle(horizontalPadding: 2, verticalPadding: 2))
                    .help(FolioL10n.text("上一处匹配 (⇧⌘G / ⇧Enter)", "Previous Match (⇧⌘G / ⇧Enter)"))
                    .accessibilityLabel(FolioL10n.text("上一处匹配", "Previous Match"))

                    Button {
                        state.onFindNext?()
                    } label: {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 11, weight: .medium))
                            .frame(width: 20, height: 20)
                    }
                    .buttonStyle(FolioInteractiveButtonStyle(horizontalPadding: 2, verticalPadding: 2))
                    .help(FolioL10n.text("下一处匹配 (⌘G / Enter)", "Next Match (⌘G / Enter)"))
                    .accessibilityLabel(FolioL10n.text("下一处匹配", "Next Match"))
                }

                Button {
                    state.isFindBarVisible = false
                    state.isReplaceVisible = false
                    state.onCloseFind?()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 18, height: 18)
                }
                .buttonStyle(FolioInteractiveButtonStyle(horizontalPadding: 2, verticalPadding: 2))
                .help(FolioL10n.text("关闭查找 (Esc)", "Close Find (Esc)"))
                .accessibilityLabel(FolioL10n.text("关闭查找", "Close Find"))
            }
            .padding(.horizontal, 14)
            .frame(height: 36)

            // Replace Row (32pt)
            if state.isVisualEditing && state.isReplaceVisible {
                FolioHairline(.horizontal)

                HStack(spacing: 8) {
                    if state.isVisualEditing {
                        Spacer()
                            .frame(width: 16)
                    }

                    HStack(spacing: 6) {
                        Image(systemName: "pencil")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)

                        TextField(FolioL10n.text("替换为...", "Replace with..."), text: $state.replaceQuery)
                            .textFieldStyle(.plain)
                            .font(.system(size: 12))
                            .onSubmit {
                                state.onReplaceCurrent?()
                            }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3.5)
                    .background(
                        RoundedRectangle(cornerRadius: FolioMetrics.cornerRadiusSM, style: .continuous)
                            .fill(Color.primary.opacity(0.05))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: FolioMetrics.cornerRadiusSM, style: .continuous)
                            .strokeBorder(FolioColors.hairline, lineWidth: 1)
                    )

                    HStack(spacing: 6) {
                        Button(FolioL10n.text("替换", "Replace")) {
                            state.onReplaceCurrent?()
                        }
                        .buttonStyle(FolioInteractiveButtonStyle(
                            cornerRadius: FolioMetrics.cornerRadiusSM,
                            horizontalPadding: 8,
                            verticalPadding: 3
                        ))
                        .font(.system(size: 11.5, weight: .medium))
                        .help(FolioL10n.text("替换当前匹配", "Replace current match"))

                        Button(FolioL10n.text("全部", "All")) {
                            state.onReplaceAll?()
                        }
                        .buttonStyle(FolioInteractiveButtonStyle(
                            cornerRadius: FolioMetrics.cornerRadiusSM,
                            horizontalPadding: 8,
                            verticalPadding: 3
                        ))
                        .font(.system(size: 11.5, weight: .medium))
                        .help(FolioL10n.text("全部替换", "Replace all"))
                    }

                    Spacer()
                        .frame(width: 18)
                }
                .padding(.horizontal, 14)
                .frame(height: 32)
            }
        }
        .background(.ultraThinMaterial)
        .overlay(alignment: .bottom) {
            FolioHairline(.horizontal)
        }
        .onChange(of: state.findQuery) { _, query in
            state.onFindQueryChanged?(query)
        }
        .onKeyPress(.escape) {
            state.isFindBarVisible = false
            state.isReplaceVisible = false
            state.onCloseFind?()
            return .handled
        }
        .onKeyPress(characters: .newlines) { press in
            if press.modifiers.contains(.shift) {
                state.onFindPrevious?()
                return .handled
            }
            return .ignored
        }
    }

    // MARK: - HTML Drag & Drop Handling

    private func handleHTMLDrop(providers: [NSItemProvider]) -> Bool {
        let validProviders = providers.filter { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }
        guard !validProviders.isEmpty else { return false }

        let group = DispatchGroup()
        let lock = NSLock()
        var collectedURLs: [URL] = []

        for provider in validProviders {
            group.enter()
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, error in
                defer { group.leave() }
                guard error == nil, let item else { return }

                var extractedURL: URL?
                if let url = item as? URL {
                    extractedURL = url
                } else if let nsURL = item as? NSURL {
                    extractedURL = nsURL as URL
                } else if let data = item as? Data {
                    if let url = URL(dataRepresentation: data, relativeTo: nil) {
                        extractedURL = url
                    } else if let string = String(data: data, encoding: .utf8),
                              let url = URL(string: string.trimmingCharacters(in: .whitespacesAndNewlines)) {
                        extractedURL = url
                    }
                } else if let str = item as? String, let url = URL(string: str) {
                    extractedURL = url
                }

                if let extractedURL {
                    lock.lock()
                    collectedURLs.append(extractedURL)
                    lock.unlock()
                }
            }
        }

        group.notify(queue: .main) {
            let htmlURLs = DroppedFileFilter.extractHTMLFileURLs(from: collectedURLs)
            for url in htmlURLs {
                NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { _, _, _ in }
            }
        }

        return true
    }

    private var htmlDropOverlay: some View {
        ZStack(alignment: .bottom) {
            RoundedRectangle(cornerRadius: FolioMetrics.cornerRadiusMD, style: .continuous)
                .strokeBorder(Color.accentColor.opacity(0.65), lineWidth: 2)
                .padding(2)

            HStack(spacing: 8) {
                Image(systemName: "doc.badge.plus")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color.accentColor)

                Text(FolioL10n.text("松开以打开 HTML 文件", "Release to open HTML file"))
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Color.primary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .folioGlassPill(cornerRadius: 20)
            .shadow(color: Color.black.opacity(0.12), radius: 10, x: 0, y: 4)
            .padding(.bottom, 48)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .allowsHitTesting(false)
        .transition(.opacity)
    }
}
