import SwiftUI
import FolioCore

public final class SidebarViewModel: ObservableObject {
    @Published public var selectedTab: Int = 0
    @Published public var fileSearchQuery: String = ""
    @Published public var outlineItems: [OutlineItem] = []
    @Published public var activeHeadingID: String? = nil
    @Published public var folderURL: URL? = nil
    @Published public var folderFiles: [URL] = []
    @Published public var annotations: [ReadingAnnotation] = []

    public var onSelectHeading: ((String) -> Void)?
    public var onOpenFile: ((URL) -> Void)?
    public var onOpenFolderPrompt: (() -> Void)?
    public var onSelectAnnotation: ((Int) -> Void)?
    public var onDeleteAnnotation: ((Int) -> Void)?

    public init() {}
}

public struct SidebarView: View {
    @ObservedObject public var viewModel: SidebarViewModel
    @Namespace private var sidebarRowNS
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var selectedFileURL: URL? = nil
    @State private var languageRevision: Int = 0

    public init(viewModel: SidebarViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        let _ = languageRevision
        VStack(spacing: 0) {
            headerView

            switch viewModel.selectedTab {
            case 0:
                outlineListView
            case 1:
                fileBrowserView
            case 2:
                annotationsListView
            default:
                outlineListView
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.bar)
        .onReceive(NotificationCenter.default.publisher(for: .folioLanguageDidChange)) { _ in
            languageRevision &+= 1
        }
    }

    // MARK: - 32pt Header

    private var headerView: some View {
        HStack(spacing: 6) {
            // Triple text tabs: 文稿 (1) & 大纲 (0) & 批注 (2)
            HStack(spacing: FolioL10n.isChinese ? 4 : 3) {
                Button {
                    let anim: Animation? = reduceMotion ? nil : .easeOut(duration: 0.14)
                    withAnimation(anim) {
                        viewModel.selectedTab = 1
                    }
                } label: {
                    let isSelected = viewModel.selectedTab == 1
                    Text(FolioL10n.text("文稿", "Docs"))
                        .font(.system(size: FolioL10n.isChinese ? 12 : 11.5, weight: isSelected ? .semibold : .regular))
                        .foregroundStyle(isSelected ? Color.primary : Color.secondary)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(isSelected ? FolioColors.subtleActive : .clear)
                        )
                }
                .buttonStyle(.plain)
                .help(FolioL10n.text("文稿文件列表", "Document Files"))
                .accessibilityLabel(FolioL10n.text("文稿文件列表", "Document Files"))

                Button {
                    let anim: Animation? = reduceMotion ? nil : .easeOut(duration: 0.14)
                    withAnimation(anim) {
                        viewModel.selectedTab = 0
                    }
                } label: {
                    let isSelected = viewModel.selectedTab == 0
                    Text(FolioL10n.text("大纲", "Outline"))
                        .font(.system(size: FolioL10n.isChinese ? 12 : 11.5, weight: isSelected ? .semibold : .regular))
                        .foregroundStyle(isSelected ? Color.primary : Color.secondary)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(isSelected ? FolioColors.subtleActive : .clear)
                        )
                }
                .buttonStyle(.plain)
                .help(FolioL10n.text("文档结构大纲", "Document Outline"))
                .accessibilityLabel(FolioL10n.text("文档结构大纲", "Document Outline"))

                Button {
                    let anim: Animation? = reduceMotion ? nil : .easeOut(duration: 0.14)
                    withAnimation(anim) {
                        viewModel.selectedTab = 2
                    }
                } label: {
                    let isSelected = viewModel.selectedTab == 2
                    HStack(spacing: 3) {
                        Text(FolioL10n.text("批注", "Notes"))
                            .font(.system(size: FolioL10n.isChinese ? 12 : 11.5, weight: isSelected ? .semibold : .regular))
                            .foregroundStyle(isSelected ? Color.primary : Color.secondary)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)

                        if !viewModel.annotations.isEmpty {
                            Text("\(viewModel.annotations.count)")
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(Color.secondary.opacity(0.85))
                                .fixedSize(horizontal: true, vertical: false)
                        }
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(isSelected ? FolioColors.subtleActive : .clear)
                    )
                }
                .buttonStyle(.plain)
                .help(FolioL10n.text("文档批注与高亮列表", "Document Annotations and Highlights"))
                .accessibilityLabel(FolioL10n.text("文档批注与高亮列表", "Document Annotations and Highlights"))
            }

            Spacer(minLength: 0)

            Button {
                viewModel.onOpenFolderPrompt?()
            } label: {
                Image(systemName: "folder.badge.plus")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(FolioInteractiveButtonStyle(horizontalPadding: 5, verticalPadding: 3))
            .help(FolioL10n.text("打开文件夹 (⇧⌘O)", "Open Folder (⇧⌘O)"))
            .accessibilityLabel(FolioL10n.text("打开文件夹", "Open Folder"))
        }
        .padding(.horizontal, 10)
        .frame(height: FolioMetrics.paneHeaderHeight)
        .frame(maxWidth: .infinity)
        .background(FolioColors.secondaryBar)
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
                    Text(FolioL10n.text("暂无大纲", "No Outline"))
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.secondary)
                    Text(FolioL10n.text("添加 H1–H6 标题后自动生成", "Automatically generated after adding H1–H6 headings"))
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
                            .padding(.vertical, 4.5)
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

                    TextField(FolioL10n.text("搜索文件...", "Search files..."), text: $viewModel.fileSearchQuery)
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
                        Text(FolioL10n.text("未找到匹配文件", "No matching files"))
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .padding(.top, 28)

                        if !viewModel.fileSearchQuery.isEmpty {
                            Button(FolioL10n.text("清除搜索", "Clear Search")) {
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

                    Text(FolioL10n.text("未打开文件夹", "No Folder Opened"))
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.secondary)

                    Text(FolioL10n.text("打开文件夹浏览同级 HTML 文件", "Open a folder to browse sibling HTML files"))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary.opacity(0.8))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 16)

                    Button(FolioL10n.text("打开文件夹…", "Open Folder…")) {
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

    // MARK: - Annotations Tab

    private var annotationsListView: some View {
        ScrollView {
            if viewModel.annotations.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "highlighter")
                        .font(.system(size: 26))
                        .foregroundStyle(.secondary.opacity(0.55))
                        .padding(.top, 40)
                    Text(FolioL10n.text("暂无高亮与批注", "No Highlights or Annotations"))
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.secondary)
                    Text(FolioL10n.text("阅读模式下选中文字即可荧光高亮或添加笔记", "Select text in Read mode to highlight or add notes"))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary.opacity(0.8))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 16)
                }
                .frame(maxWidth: .infinity)
            } else {
                LazyVStack(alignment: .leading, spacing: 6) {
                    ForEach(viewModel.annotations) { item in
                        HStack(alignment: .top, spacing: 8) {
                            Button {
                                viewModel.onSelectAnnotation?(item.index)
                            } label: {
                                HStack(alignment: .top, spacing: 8) {
                                    Circle()
                                        .fill(annotationDotColor(from: item.color))
                                        .frame(width: 8, height: 8)
                                        .padding(.top, 4)

                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(item.text)
                                            .font(.system(size: 12.5, weight: .regular))
                                            .foregroundStyle(Color.primary)
                                            .lineLimit(2)
                                            .truncationMode(.tail)
                                            .multilineTextAlignment(.leading)

                                        if let note = item.note, !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                            HStack(alignment: .top, spacing: 6) {
                                                RoundedRectangle(cornerRadius: 1)
                                                    .fill(Color.accentColor)
                                                    .frame(width: 2)
                                                Text(note)
                                                    .font(.system(size: 11.5))
                                                    .foregroundStyle(Color.secondary)
                                                    .lineLimit(3)
                                                    .multilineTextAlignment(.leading)
                                            }
                                            .padding(.top, 1)
                                        }
                                    }

                                    Spacer(minLength: 0)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            Button {
                                viewModel.onDeleteAnnotation?(item.index)
                            } label: {
                                Image(systemName: "trash")
                                    .font(.system(size: 11))
                                    .foregroundStyle(Color.secondary.opacity(0.6))
                                    .padding(4)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .help(FolioL10n.text("删除批注", "Delete Annotation"))
                            .accessibilityLabel(FolioL10n.text("删除批注", "Delete Annotation"))
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(Color.primary.opacity(0.03))
                        )
                    }
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 6)
            }
        }
    }

    private func annotationDotColor(from colorString: String) -> Color {
        let trimmed = colorString.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("rgba") || trimmed.hasPrefix("rgb") {
            let digits = trimmed.components(separatedBy: CharacterSet(charactersIn: "0123456789.").inverted)
                .filter { !$0.isEmpty }
            if digits.count >= 3 {
                let r = Double(digits[0]) ?? 250
                let g = Double(digits[1]) ?? 204
                let b = Double(digits[2]) ?? 21
                let a = digits.count >= 4 ? (Double(digits[3]) ?? 1.0) : 1.0
                return Color(red: r / 255.0, green: g / 255.0, blue: b / 255.0, opacity: max(a, 0.85))
            }
        } else if trimmed.hasPrefix("#") {
            var hexInt: UInt64 = 0
            let scanner = Scanner(string: trimmed.trimmingCharacters(in: CharacterSet(charactersIn: "#")))
            if scanner.scanHexInt64(&hexInt) {
                let r = Double((hexInt >> 16) & 0xFF) / 255.0
                let g = Double((hexInt >> 8) & 0xFF) / 255.0
                let b = Double(hexInt & 0xFF) / 255.0
                return Color(red: r, green: g, blue: b)
            }
        }
        return Color.yellow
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
