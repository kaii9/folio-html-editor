import SwiftUI
import FolioCore

public final class SidebarViewModel: ObservableObject {
    @Published public var selectedTab: Int = 0
    @Published public var fileSearchQuery: String = ""
    @Published public var outlineItems: [OutlineItem] = []
    @Published public var activeHeadingID: String? = nil
    @Published public var folderURL: URL? = nil
    @Published public var folderFiles: [URL] = []

    public var onSelectHeading: ((String) -> Void)?
    public var onOpenFile: ((URL) -> Void)?
    public var onOpenFolderPrompt: (() -> Void)?

    public init() {}
}

public struct SidebarView: View {
    @ObservedObject public var viewModel: SidebarViewModel
    @Namespace private var sidebarRowNS
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var selectedFileURL: URL? = nil

    public init(viewModel: SidebarViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        VStack(spacing: 0) {
            headerView

            if viewModel.selectedTab == 0 {
                outlineListView
            } else {
                fileBrowserView
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.bar)
    }

    // MARK: - 42pt Header

    private var headerView: some View {
        HStack(spacing: 12) {
            // Dual text tabs: 文稿 (1) & 大纲 (0)
            HStack(spacing: 12) {
                Button {
                    let anim: Animation? = reduceMotion ? nil : .easeOut(duration: 0.14)
                    withAnimation(anim) {
                        viewModel.selectedTab = 1
                    }
                } label: {
                    Text("文稿")
                        .font(.system(size: 12.5, weight: viewModel.selectedTab == 1 ? .semibold : .regular))
                        .foregroundStyle(viewModel.selectedTab == 1 ? Color.primary : Color.secondary)
                }
                .buttonStyle(.plain)
                .help("文稿文件列表")
                .accessibilityLabel("文稿文件列表")

                Button {
                    let anim: Animation? = reduceMotion ? nil : .easeOut(duration: 0.14)
                    withAnimation(anim) {
                        viewModel.selectedTab = 0
                    }
                } label: {
                    Text("大纲")
                        .font(.system(size: 12.5, weight: viewModel.selectedTab == 0 ? .semibold : .regular))
                        .foregroundStyle(viewModel.selectedTab == 0 ? Color.primary : Color.secondary)
                }
                .buttonStyle(.plain)
                .help("文档结构大纲")
                .accessibilityLabel("文档结构大纲")
            }

            Spacer(minLength: 0)

            Button {
                viewModel.onOpenFolderPrompt?()
            } label: {
                Image(systemName: "folder.badge.plus")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(FolioInteractiveButtonStyle(horizontalPadding: 5, verticalPadding: 4))
            .help("打开文件夹 (⇧⌘O)")
            .accessibilityLabel("打开文件夹")
        }
        .padding(.horizontal, 12)
        .frame(height: FolioMetrics.paneHeaderHeight)
        .frame(maxWidth: .infinity)
        .background(.bar)
        .overlay(alignment: .bottom) {
            FolioHairline(.horizontal)
        }
    }

    // MARK: - Outline Tab

    private var outlineListView: some View {
        ScrollView {
            if viewModel.outlineItems.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "list.bullet.indent")
                        .font(.system(size: 26))
                        .foregroundStyle(.secondary.opacity(0.55))
                        .padding(.top, 40)
                    Text("暂无大纲")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.secondary)
                    Text("添加 H1–H6 标题后自动生成")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary.opacity(0.8))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 16)
                }
                .frame(maxWidth: .infinity)
            } else {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(viewModel.outlineItems) { item in
                        let isActive = (item.id == viewModel.activeHeadingID)
                        Button {
                            viewModel.onSelectHeading?(item.id)
                        } label: {
                            HStack(spacing: 6) {
                                Text("H\(item.level)")
                                    .font(.system(size: 10, weight: .medium, design: .monospaced))
                                    .foregroundStyle(isActive ? Color.primary : Color.secondary.opacity(0.65))
                                    .frame(width: 18, alignment: .leading)

                                Text(item.title)
                                    .font(.system(size: 12.5, weight: item.level == 1 ? .medium : .regular))
                                    .foregroundStyle(isActive ? Color.primary : Color.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.tail)

                                Spacer(minLength: 0)
                            }
                            .padding(.leading, CGFloat((item.level - 1) * 10 + 6))
                            .padding(.trailing, 6)
                            .padding(.vertical, 5.5)
                            .background {
                                if isActive {
                                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                                        .fill(FolioColors.subtleActive)
                                        .matchedGeometryEffect(id: "outline-active-row", in: sidebarRowNS)
                                        .allowsHitTesting(false)
                                }
                            }
                            .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 6)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: viewModel.activeHeadingID)
            }
        }
    }

    // MARK: - Files Tab

    private var fileBrowserView: some View {
        VStack(spacing: 0) {
            if viewModel.folderURL != nil {
                // Top minimal search bar
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)

                    TextField("搜索文件...", text: $viewModel.fileSearchQuery)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))

                    if !viewModel.fileSearchQuery.isEmpty {
                        Button {
                            viewModel.fileSearchQuery = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Color.primary.opacity(0.05))
                )
                .padding(.horizontal, 8)
                .padding(.vertical, 6)

                let filtered = filteredFiles
                if filtered.isEmpty {
                    VStack(spacing: 8) {
                        Text("未找到匹配文件")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .padding(.top, 28)

                        if !viewModel.fileSearchQuery.isEmpty {
                            Button("清除搜索") {
                                viewModel.fileSearchQuery = ""
                            }
                            .font(.system(size: 11))
                            .buttonStyle(.plain)
                            .foregroundStyle(Color.accentColor)
                        }
                    }
                    .frame(maxWidth: .infinity)
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 2) {
                            ForEach(filtered, id: \.self) { fileURL in
                                let isSelected = (selectedFileURL == fileURL)
                                Button {
                                    selectedFileURL = fileURL
                                    viewModel.onOpenFile?(fileURL)
                                } label: {
                                    HStack(spacing: 6) {
                                        Image(systemName: "doc.text")
                                            .font(.system(size: 12))
                                            .foregroundStyle(isSelected ? Color.primary : Color.secondary)
                                            .frame(width: 16, alignment: .center)

                                        Text(fileURL.lastPathComponent)
                                            .font(.system(size: 12.5, weight: isSelected ? .medium : .regular))
                                            .foregroundStyle(isSelected ? Color.primary : Color.primary.opacity(0.85))
                                            .lineLimit(1)
                                            .truncationMode(.middle)

                                        Spacer(minLength: 0)
                                    }
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 5.5)
                                    .background {
                                        if isSelected {
                                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                                .fill(FolioColors.subtleActive)
                                                .matchedGeometryEffect(id: "file-active-row", in: sidebarRowNS)
                                                .allowsHitTesting(false)
                                        }
                                    }
                                    .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 4)
                        .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: selectedFileURL)
                    }
                }
            } else {
                VStack(spacing: 12) {
                    Image(systemName: "folder")
                        .font(.system(size: 28))
                        .foregroundStyle(.secondary.opacity(0.55))
                        .padding(.top, 40)

                    Text("未打开文件夹")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.secondary)

                    Text("打开文件夹浏览同级 HTML 文件")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary.opacity(0.8))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 16)

                    Button("打开文件夹…") {
                        viewModel.onOpenFolderPrompt?()
                    }
                    .buttonStyle(FolioInteractiveButtonStyle(horizontalPadding: 10, verticalPadding: 5))
                    .font(.system(size: 12, weight: .medium))
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .padding(.horizontal, 12)
            }
        }
    }

    private var filteredFiles: [URL] {
        if viewModel.fileSearchQuery.isEmpty {
            return viewModel.folderFiles
        }
        return viewModel.folderFiles.filter {
            $0.lastPathComponent.localizedCaseInsensitiveContains(viewModel.fileSearchQuery)
        }
    }
}
