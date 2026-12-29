import AppKit
import SwiftUI
import WebKit
import FolioCore

// MARK: - Enums

public enum VersionCompareTab: String, CaseIterable, Identifiable {
    case sourceDiff = "源码对比"
    case visualDiff = "效果对比"

    public var id: String { rawValue }
}

public enum SourceDiffScope: String, CaseIterable, Identifiable {
    case hunksOnly = "仅看变更"
    case fullSource = "完整源码"

    public var id: String { rawValue }
}

// MARK: - ViewModel

public final class VersionHistoryViewModel: ObservableObject {
    @Published public var snapshots: [VersionSnapshot] = []
    @Published public var selectedSnapshotID: String? = nil
    @Published public var compareTab: VersionCompareTab = .sourceDiff
    @Published public var sourceDiffScope: SourceDiffScope = .hunksOnly
    @Published public var currentHTML: String
    @Published public var selectedSnapshotHTML: String = ""
    @Published public var diffResult: HTMLDiffResult
    @Published public var isComputingDiff: Bool = false
    @Published public var activeHunkIndex: Int = 0
    @Published public var isShowingCreateNote: Bool = false
    @Published public var snapshotNoteDraft: String = ""
    @Published public var feedbackMessage: String? = nil
    @Published public var isRestoring: Bool = false

    public let documentURL: URL?
    public let documentTitle: String
    public let initialSessionHTML: String

    public var onRefreshSnapshots: () -> [VersionSnapshot]
    public var onLoadSnapshotHTML: (String) -> String?
    public var onCreateManualSnapshot: (String?, @escaping (VersionSnapshotSaveOutcome?) -> Void) -> Void
    public var onDeleteSnapshot: (String) -> Void
    public var onRestoreSnapshot: (String, @escaping (Bool) -> Void) -> Void
    public var onCaptureCurrentHTML: (@escaping (String) -> Void) -> Void
    public var onClose: () -> Void

    private var diffGeneration: UInt64 = 0

    public var selectedSnapshot: VersionSnapshot? {
        guard let id = selectedSnapshotID else { return nil }
        return snapshots.first(where: { $0.id == id })
    }

    public init(
        documentURL: URL?,
        documentTitle: String,
        currentHTML: String,
        initialSessionHTML: String = "",
        onRefreshSnapshots: @escaping () -> [VersionSnapshot],
        onLoadSnapshotHTML: @escaping (String) -> String?,
        onCreateManualSnapshot: @escaping (String?, @escaping (VersionSnapshotSaveOutcome?) -> Void) -> Void,
        onDeleteSnapshot: @escaping (String) -> Void,
        onRestoreSnapshot: @escaping (String, @escaping (Bool) -> Void) -> Void,
        onCaptureCurrentHTML: @escaping (@escaping (String) -> Void) -> Void,
        onClose: @escaping () -> Void
    ) {
        self.documentURL = documentURL
        self.documentTitle = documentTitle
        self.currentHTML = currentHTML
        self.initialSessionHTML = initialSessionHTML
        self.onRefreshSnapshots = onRefreshSnapshots
        self.onLoadSnapshotHTML = onLoadSnapshotHTML
        self.onCreateManualSnapshot = onCreateManualSnapshot
        self.onDeleteSnapshot = onDeleteSnapshot
        self.onRestoreSnapshot = onRestoreSnapshot
        self.onCaptureCurrentHTML = onCaptureCurrentHTML
        self.onClose = onClose
        self.diffResult = HTMLDiffResult(
            allLines: [],
            hunks: [],
            stats: HTMLDiffStats(addedLines: 0, removedLines: 0, unchangedLines: 0, hunkCount: 0)
        )

        reloadSnapshots()
    }

    public func reloadSnapshots(preferredID: String? = nil) {
        let freshSnapshots = onRefreshSnapshots()
        self.snapshots = freshSnapshots

        let targetID: String?
        if let preferredID = preferredID, freshSnapshots.contains(where: { $0.id == preferredID }) {
            targetID = preferredID
        } else {
            let currentSHA = FileContentFingerprint(data: Data(currentHTML.utf8)).sha256Hex
            if let firstDifferent = freshSnapshots.first(where: { $0.contentSHA256 != currentSHA }) {
                targetID = firstDifferent.id
            } else {
                targetID = freshSnapshots.first?.id
            }
        }

        self.selectedSnapshotID = targetID
        recomputeDiff()
    }

    public func selectSnapshot(_ id: String) {
        guard selectedSnapshotID != id else { return }
        selectedSnapshotID = id
        recomputeDiff()
    }

    public func recomputeDiff() {
        diffGeneration &+= 1
        let gen = diffGeneration

        guard let snapshotID = selectedSnapshotID,
              let oldHTML = onLoadSnapshotHTML(snapshotID) else {
            self.selectedSnapshotHTML = ""
            self.diffResult = HTMLDiffResult(
                allLines: [],
                hunks: [],
                stats: HTMLDiffStats(addedLines: 0, removedLines: 0, unchangedLines: 0, hunkCount: 0)
            )
            self.isComputingDiff = false
            self.activeHunkIndex = 0
            return
        }

        self.isComputingDiff = true
        let newHTML = self.currentHTML

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let diff = HTMLDiffEngine.diff(old: oldHTML, new: newHTML, contextLines: 3)
            DispatchQueue.main.async {
                guard let self = self, self.diffGeneration == gen else { return }
                self.selectedSnapshotHTML = oldHTML
                self.diffResult = diff
                self.activeHunkIndex = 0
                self.isComputingDiff = false
            }
        }
    }

    public func createManualSnapshot() {
        let trimmed = snapshotNoteDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        let note = trimmed.isEmpty ? nil : trimmed
        onCreateManualSnapshot(note) { [weak self] outcome in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.isShowingCreateNote = false
                self.snapshotNoteDraft = ""
                switch outcome {
                case .created(let snapshot):
                    self.feedbackMessage = "已创建手动快照"
                    self.reloadSnapshots(preferredID: snapshot.id)
                case .deduplicated(let snapshot):
                    self.feedbackMessage = "内容未变化，已是最新快照"
                    self.reloadSnapshots(preferredID: snapshot.id)
                case .none:
                    self.feedbackMessage = "保存快照失败"
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
                    if self?.feedbackMessage != nil {
                        self?.feedbackMessage = nil
                    }
                }
            }
        }
    }

    public func deleteSnapshot(_ id: String) {
        guard let idx = snapshots.firstIndex(where: { $0.id == id }) else { return }
        var nextPreferredID: String? = nil
        if selectedSnapshotID == id {
            if idx + 1 < snapshots.count {
                nextPreferredID = snapshots[idx + 1].id
            } else if idx - 1 >= 0 {
                nextPreferredID = snapshots[idx - 1].id
            }
        } else {
            nextPreferredID = selectedSnapshotID
        }

        onDeleteSnapshot(id)
        reloadSnapshots(preferredID: nextPreferredID)
    }

    public func restoreSelectedSnapshot() {
        guard let id = selectedSnapshotID, !isRestoring else { return }
        isRestoring = true
        onRestoreSnapshot(id) { [weak self] success in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.isRestoring = false
                if success {
                    self.onClose()
                } else {
                    self.feedbackMessage = "恢复历史版本失败"
                }
            }
        }
    }
}

// MARK: - Formatters & Helpers

private let snapshotDateFormatter: DateFormatter = {
    let f = DateFormatter()
    f.dateFormat = "MM-dd HH:mm:ss"
    return f
}()

private func relativeTimeDisplay(for timestamp: TimeInterval) -> String {
    let diff = Int(Date().timeIntervalSince1970 - timestamp)
    if diff < 60 {
        return "刚刚"
    } else if diff < 3600 {
        return "\(max(1, diff / 60)) 分钟前"
    } else if diff < 86400 {
        return "\(diff / 3600) 小时前"
    } else {
        return "\(diff / 86400) 天前"
    }
}

private func formatSnapshotBytes(_ bytes: Int) -> String {
    let bcf = ByteCountFormatter()
    bcf.allowedUnits = [.useBytes, .useKB, .useMB]
    bcf.countStyle = .file
    return bcf.string(fromByteCount: Int64(bytes))
}

// MARK: - Main VersionHistoryView

public struct VersionHistoryView: View {
    @ObservedObject public var viewModel: VersionHistoryViewModel
    @State private var isShowingRestoreAlert: Bool = false

    public init(viewModel: VersionHistoryViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        HStack(spacing: 0) {
            timelineSidebarView
                .frame(width: 264)
                .background(.bar)

            FolioHairline(.vertical)

            comparisonMainView
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minWidth: 860, minHeight: 560)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Left Timeline Sidebar

    private var timelineSidebarView: some View {
        VStack(spacing: 0) {
            // Top 48 pt header bar
            HStack {
                HStack(spacing: 6) {
                    Text("历史版本")
                        .font(.system(size: 13, weight: .semibold))
                    Text("\(viewModel.snapshots.count)")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(Capsule().fill(Color.primary.opacity(0.08)))
                }

                Spacer()

                Button {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        viewModel.isShowingCreateNote.toggle()
                    }
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "plus")
                            .font(.system(size: 10, weight: .semibold))
                        Text("保存快照")
                            .font(.system(size: 11.5, weight: .medium))
                    }
                }
                .buttonStyle(FolioInteractiveButtonStyle(
                    isSelected: viewModel.isShowingCreateNote,
                    horizontalPadding: 7,
                    verticalPadding: 4
                ))
                .disabled(viewModel.documentURL == nil)
                .help(viewModel.documentURL == nil ? "请先保存文档" : "保存当前快照")
            }
            .frame(height: 48)
            .padding(.horizontal, 12)

            FolioHairline(.horizontal)

            // Manual snapshot note expansion
            if viewModel.isShowingCreateNote {
                VStack(spacing: 6) {
                    HStack(spacing: 6) {
                        TextField("输入快照备注（可选）", text: $viewModel.snapshotNoteDraft)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 12))
                            .onSubmit {
                                viewModel.createManualSnapshot()
                            }

                        Button("保存") {
                            viewModel.createManualSnapshot()
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color.primary.opacity(0.03))

                    FolioHairline(.horizontal)
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }

            // Feedback banner
            if let feedback = viewModel.feedbackMessage {
                HStack {
                    Text(feedback)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(.secondary)
                    Spacer()
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 4.5)
                .background(Color.accentColor.opacity(0.08))
                .transition(.opacity)

                FolioHairline(.horizontal)
            }

            // Timeline list or empty state
            if viewModel.snapshots.isEmpty {
                VStack(spacing: 12) {
                    Spacer()
                    Image(systemName: "clock.arrow.circlepath")
                        .font(.system(size: 32))
                        .foregroundColor(.secondary.opacity(0.5))
                    Text(viewModel.documentURL == nil ? "保存文档后将自动记录历史版本快照" : "暂无历史版本快照，点击右上角保存当前快照")
                        .font(.system(size: 12))
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 20)
                    Spacer()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 4) {
                        ForEach(viewModel.snapshots) { snapshot in
                            SnapshotRowView(
                                snapshot: snapshot,
                                isSelected: viewModel.selectedSnapshotID == snapshot.id,
                                onSelect: {
                                    viewModel.selectSnapshot(snapshot.id)
                                },
                                onDelete: {
                                    viewModel.deleteSnapshot(snapshot.id)
                                }
                            )
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 8)
                }
            }
        }
    }

    // MARK: - Right Main Comparison Area

    private var comparisonMainView: some View {
        VStack(spacing: 0) {
            // Top 48 pt control bar
            topControlBar
                .frame(height: 48)
                .background(.bar)
                .overlay(alignment: .bottom) {
                    FolioHairline(.horizontal)
                }

            // Main Tab Content
            if viewModel.compareTab == .sourceDiff {
                SourceDiffView(viewModel: viewModel)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                visualDiffView
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    // MARK: - Top Control Bar

    private var topControlBar: some View {
        HStack(spacing: 12) {
            // Left: Snapshot label and diff stats
            HStack(spacing: 8) {
                if let snapshot = viewModel.selectedSnapshot {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(snapshot.label)
                            .font(.system(size: 12.5, weight: .semibold))
                            .lineLimit(1)

                        if viewModel.isComputingDiff {
                            Text("正在计算差异...")
                                .font(.system(size: 11))
                                .foregroundColor(.secondary)
                        } else if viewModel.diffResult.stats.isIdentical {
                            Text("内容完全一致")
                                .font(.system(size: 11, weight: .medium))
                                .foregroundColor(.secondary)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 1)
                                .background(Capsule().fill(Color.primary.opacity(0.08)))
                        } else {
                            HStack(spacing: 4) {
                                Text("+\(viewModel.diffResult.stats.addedLines)")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundColor(.green)
                                Text("-\(viewModel.diffResult.stats.removedLines)")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundColor(.red)
                                Text("· \(viewModel.diffResult.stats.hunkCount) 处变更")
                                    .font(.system(size: 11))
                                    .foregroundColor(.secondary)
                            }
                        }
                    }
                } else {
                    Text("未选择快照")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundColor(.secondary)
                }
            }
            .frame(minWidth: 180, alignment: .leading)

            Spacer()

            // Center: Liquid Glass segment switcher
            HStack(spacing: 2) {
                ForEach(VersionCompareTab.allCases) { tab in
                    Button {
                        viewModel.compareTab = tab
                    } label: {
                        Text(tab.rawValue)
                            .font(.system(size: 12, weight: viewModel.compareTab == tab ? .semibold : .regular))
                            .foregroundColor(viewModel.compareTab == tab ? .primary : .secondary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 4.5)
                            .background(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(viewModel.compareTab == tab ? FolioColors.subtleActive : Color.clear)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(3)
            .folioGlassPill(cornerRadius: FolioMetrics.cornerRadiusMD)

            Spacer()

            // Right: Restore button + Close button
            HStack(spacing: 10) {
                Button("恢复此版本") {
                    isShowingRestoreAlert = true
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.regular)
                .disabled(
                    viewModel.selectedSnapshotID == nil ||
                    viewModel.diffResult.stats.isIdentical ||
                    viewModel.isRestoring
                )
                .alert("恢复此历史版本？", isPresented: $isShowingRestoreAlert) {
                    Button("取消", role: .cancel) {}
                    Button("恢复此版本", role: .destructive) {
                        viewModel.restoreSelectedSnapshot()
                    }
                } message: {
                    Text("回滚前会自动将当前内容保存为「回滚前备份」，且支持 ⌘Z 撤销。")
                }

                Button("完成") {
                    viewModel.onClose()
                }
                .keyboardShortcut(.cancelAction)
            }
            .frame(minWidth: 180, alignment: .trailing)
        }
        .padding(.horizontal, 14)
    }

    // MARK: - Visual Diff View

    private var visualDiffView: some View {
        HStack(spacing: 0) {
            // Left column: Snapshot Preview
            VStack(spacing: 0) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(Color.orange)
                        .frame(width: 8, height: 8)
                    Text("快照版本 · \(viewModel.selectedSnapshot?.label ?? "未选择")")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                    Spacer()
                }
                .frame(height: 30)
                .padding(.horizontal, 12)
                .background(.bar)
                .overlay(alignment: .bottom) {
                    FolioHairline(.horizontal)
                }

                SnapshotPreviewWebView(
                    html: viewModel.selectedSnapshotHTML,
                    baseURL: viewModel.documentURL?.deletingLastPathComponent()
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            FolioHairline(.vertical)

            // Right column: Current Preview
            VStack(spacing: 0) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(Color.green)
                        .frame(width: 8, height: 8)
                    Text("当前版本")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundColor(.secondary)
                    Spacer()
                }
                .frame(height: 30)
                .padding(.horizontal, 12)
                .background(.bar)
                .overlay(alignment: .bottom) {
                    FolioHairline(.horizontal)
                }

                SnapshotPreviewWebView(
                    html: viewModel.currentHTML,
                    baseURL: viewModel.documentURL?.deletingLastPathComponent()
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

// MARK: - Snapshot Row View

private struct SnapshotRowView: View {
    let snapshot: VersionSnapshot
    let isSelected: Bool
    let onSelect: () -> Void
    let onDelete: () -> Void

    @State private var isHovered: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                kindBadge
                Text(snapshot.label)
                    .font(.system(size: 12.5, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer()

                if isHovered {
                    Button(action: onDelete) {
                        Image(systemName: "trash")
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("删除此快照")
                }
            }

            HStack(spacing: 6) {
                Text("\(snapshotDateFormatter.string(from: Date(timeIntervalSince1970: snapshot.timestamp))) · \(relativeTimeDisplay(for: snapshot.timestamp))")
                    .font(.system(size: 10.5))
                    .foregroundColor(.secondary)
                    .lineLimit(1)

                Spacer()

                Text("\(snapshot.lineCount) 行 · \(formatSnapshotBytes(snapshot.byteCount))")
                    .font(.system(size: 10.5))
                    .foregroundColor(.secondary.opacity(0.8))
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: FolioMetrics.cornerRadiusSM, style: .continuous)
                .fill(isSelected ? Color.accentColor.opacity(0.14) : (isHovered ? FolioColors.subtleHover : Color.clear))
        )
        .overlay(
            RoundedRectangle(cornerRadius: FolioMetrics.cornerRadiusSM, style: .continuous)
                .stroke(isSelected ? Color.accentColor.opacity(0.4) : Color.clear, lineWidth: 1)
        )
        .contentShape(Rectangle())
        .onTapGesture {
            onSelect()
        }
        .onHover { hovering in
            isHovered = hovering
        }
    }

    @ViewBuilder
    private var kindBadge: some View {
        let (icon, color): (String, Color) = {
            switch snapshot.kind {
            case .initial:
                return ("flag", Color.blue)
            case .autoSave:
                return ("clock", Color.secondary)
            case .manual:
                return ("bookmark.fill", Color.accentColor)
            case .preRestore:
                return ("arrow.uturn.backward.circle", Color.orange)
            }
        }()

        HStack(spacing: 3) {
            Image(systemName: icon)
                .font(.system(size: 9, weight: .semibold))
            Text(snapshot.kind.displayTitle)
                .font(.system(size: 10, weight: .medium))
        }
        .foregroundColor(color)
        .padding(.horizontal, 5)
        .padding(.vertical, 2)
        .background(
            Capsule()
                .fill(color.opacity(0.12))
        )
    }
}

// MARK: - Source Diff View

private struct SourceDiffView: View {
    @ObservedObject var viewModel: VersionHistoryViewModel

    var body: some View {
        ScrollViewReader { proxy in
            VStack(spacing: 0) {
                // Secondary 34 pt toolbar
                HStack {
                    Picker("", selection: $viewModel.sourceDiffScope) {
                        ForEach(SourceDiffScope.allCases) { scope in
                            Text(scope.rawValue).tag(scope)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 160)

                    Spacer()

                    if viewModel.sourceDiffScope == .hunksOnly && !viewModel.diffResult.hunks.isEmpty {
                        HStack(spacing: 6) {
                            Text("第 \(viewModel.activeHunkIndex + 1)/\(viewModel.diffResult.hunks.count) 处")
                                .font(.system(size: 11.5))
                                .foregroundColor(.secondary)

                            Button {
                                if viewModel.activeHunkIndex > 0 {
                                    viewModel.activeHunkIndex -= 1
                                    withAnimation(.easeInOut(duration: 0.2)) {
                                        proxy.scrollTo("hunk-\(viewModel.diffResult.hunks[viewModel.activeHunkIndex].id)", anchor: .top)
                                    }
                                }
                            } label: {
                                Image(systemName: "chevron.up")
                                    .font(.system(size: 10, weight: .semibold))
                                    .frame(width: 18, height: 18)
                                    .background(RoundedRectangle(cornerRadius: 4).fill(FolioColors.subtleHover))
                            }
                            .buttonStyle(.plain)
                            .disabled(viewModel.activeHunkIndex <= 0)

                            Button {
                                if viewModel.activeHunkIndex < viewModel.diffResult.hunks.count - 1 {
                                    viewModel.activeHunkIndex += 1
                                    withAnimation(.easeInOut(duration: 0.2)) {
                                        proxy.scrollTo("hunk-\(viewModel.diffResult.hunks[viewModel.activeHunkIndex].id)", anchor: .top)
                                    }
                                }
                            } label: {
                                Image(systemName: "chevron.down")
                                    .font(.system(size: 10, weight: .semibold))
                                    .frame(width: 18, height: 18)
                                    .background(RoundedRectangle(cornerRadius: 4).fill(FolioColors.subtleHover))
                            }
                            .buttonStyle(.plain)
                            .disabled(viewModel.activeHunkIndex >= viewModel.diffResult.hunks.count - 1)
                        }
                    }
                }
                .frame(height: 34)
                .padding(.horizontal, 12)
                .background(.bar)
                .overlay(alignment: .bottom) {
                    FolioHairline(.horizontal)
                }

                // Diff Content Area
                if viewModel.isComputingDiff {
                    VStack(spacing: 8) {
                        ProgressView()
                            .controlSize(.small)
                        Text("正在计算差异...")
                            .font(.system(size: 12))
                            .foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if viewModel.diffResult.stats.isIdentical && viewModel.sourceDiffScope == .hunksOnly {
                    VStack(spacing: 12) {
                        Image(systemName: "checkmark.circle")
                            .font(.system(size: 32))
                            .foregroundColor(.green)
                        Text("所选快照与当前内容完全一致")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(.secondary)
                        Button("查看完整源码") {
                            viewModel.sourceDiffScope = .fullSource
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    GeometryReader { diffGeo in
                        ScrollView([.vertical, .horizontal]) {
                            LazyVStack(alignment: .leading, spacing: 0) {
                                if viewModel.sourceDiffScope == .hunksOnly {
                                    ForEach(viewModel.diffResult.hunks) { hunk in
                                        hunkHeaderView(hunk: hunk)
                                            .id("hunk-\(hunk.id)")

                                        ForEach(hunk.lines) { line in
                                            diffLineRow(line: line)
                                        }
                                    }
                                } else {
                                    ForEach(viewModel.diffResult.allLines) { line in
                                        diffLineRow(line: line)
                                    }
                                }
                            }
                            .frame(minWidth: diffGeo.size.width, alignment: .leading)
                            .padding(.vertical, 4)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
    }

    private func hunkHeaderView(hunk: HTMLDiffHunk) -> some View {
        HStack {
            Text(hunk.headerTitle)
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .foregroundColor(.secondary)
                .padding(.leading, 108)
            Spacer()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 3.5)
        .background(Color.secondary.opacity(0.08))
        .overlay(alignment: .bottom) {
            FolioHairline(.horizontal)
        }
    }

    private func diffLineRow(line: HTMLDiffLine) -> some View {
        let (bg, symbol, symbolColor): (Color, String, Color) = {
            switch line.kind {
            case .added:
                return (Color.green.opacity(0.13), "+", Color.green)
            case .removed:
                return (Color.red.opacity(0.13), "-", Color.red)
            case .unchanged:
                return (Color.clear, " ", Color.clear)
            }
        }()

        return HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text(line.oldLineNumber.map { String($0) } ?? "")
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(.secondary.opacity(0.6))
                .frame(width: 42, alignment: .trailing)
                .padding(.trailing, 6)

            Text(line.newLineNumber.map { String($0) } ?? "")
                .font(.system(size: 11, design: .monospaced))
                .foregroundColor(.secondary.opacity(0.6))
                .frame(width: 42, alignment: .trailing)
                .padding(.trailing, 8)

            Text(symbol)
                .font(.system(size: 12, weight: .bold, design: .monospaced))
                .foregroundColor(symbolColor)
                .frame(width: 16, alignment: .center)

            Text(line.text.isEmpty ? " " : line.text)
                .font(.system(size: 12, design: .monospaced))
                .foregroundColor(line.kind == .removed ? .secondary : .primary)
                .textSelection(.enabled)
                .padding(.leading, 4)

            Spacer(minLength: 16)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(minHeight: 18)
        .padding(.vertical, 1)
        .background(bg)
    }
}

// MARK: - SnapshotPreviewWebView

public struct SnapshotPreviewWebView: NSViewRepresentable {
    public let html: String
    public let baseURL: URL?

    public init(html: String, baseURL: URL? = nil) {
        self.html = html
        self.baseURL = baseURL
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    public func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.mediaTypesRequiringUserActionForPlayback = .all
        config.defaultWebpagePreferences.allowsContentJavaScript = false

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        context.coordinator.lastLoadedHTML = html
        webView.loadHTMLString(html, baseURL: baseURL)
        return webView
    }

    public func updateNSView(_ nsView: WKWebView, context: Context) {
        if context.coordinator.lastLoadedHTML != html {
            context.coordinator.lastLoadedHTML = html
            nsView.loadHTMLString(html, baseURL: baseURL)
        }
    }

    public static func dismantleNSView(_ nsView: WKWebView, coordinator: Coordinator) {
        nsView.stopLoading()
        nsView.navigationDelegate = nil
    }

    public final class Coordinator: NSObject, WKNavigationDelegate {
        var lastLoadedHTML: String? = nil

        public func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
        ) {
            if navigationAction.navigationType == .other,
               navigationAction.targetFrame?.isMainFrame == true {
                if let url = navigationAction.request.url {
                    if url.scheme == "about" || url.isFileURL {
                        decisionHandler(.allow)
                        return
                    }
                } else {
                    decisionHandler(.allow)
                    return
                }
            }
            decisionHandler(.cancel)
        }
    }
}
