import AppKit
import SwiftUI
import WebKit
import FolioCore

// MARK: - Enums

public enum VersionCompareTab: String, CaseIterable, Identifiable {
    case sourceDiff = "源码对比"
    case visualDiff = "效果对比"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .sourceDiff:
            return FolioL10n.text("源码对比", "Source Diff")
        case .visualDiff:
            return FolioL10n.text("效果对比", "Visual Diff")
        }
    }

    public var symbolName: String {
        switch self {
        case .sourceDiff:
            return "chevron.left.forwardslash.chevron.right"
        case .visualDiff:
            return "rectangle.split.2x1"
        }
    }
}

public enum SourceDiffScope: String, CaseIterable, Identifiable {
    case hunksOnly = "仅看变更"
    case fullSource = "完整源码"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .hunksOnly:
            return FolioL10n.text("仅看变更", "Changes Only")
        case .fullSource:
            return FolioL10n.text("完整源码", "Full Source")
        }
    }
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
    @Published public var isVisualScrollSyncEnabled: Bool = true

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
                    self.feedbackMessage = FolioL10n.text("已创建手动快照", "Manual snapshot created")
                    self.reloadSnapshots(preferredID: snapshot.id)
                case .deduplicated(let snapshot):
                    self.feedbackMessage = FolioL10n.text("内容未变化，已是最新快照", "No changes, already at latest snapshot")
                    self.reloadSnapshots(preferredID: snapshot.id)
                case .none:
                    self.feedbackMessage = FolioL10n.text("保存快照失败", "Failed to save snapshot")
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
                    self.feedbackMessage = FolioL10n.text("恢复历史版本失败", "Failed to restore version")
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
        return FolioL10n.text("刚刚", "Just now")
    } else if diff < 3600 {
        let mins = max(1, diff / 60)
        return FolioL10n.isChinese ? "\(mins) 分钟前" : (mins == 1 ? "1 min ago" : "\(mins) mins ago")
    } else if diff < 86400 {
        let hours = diff / 3600
        return FolioL10n.isChinese ? "\(hours) 小时前" : (hours == 1 ? "1 hr ago" : "\(hours) hrs ago")
    } else {
        let days = diff / 86400
        return FolioL10n.isChinese ? "\(days) 天前" : (days == 1 ? "1 day ago" : "\(days) days ago")
    }
}

private func formatSnapshotBytes(_ bytes: Int) -> String {
    let bcf = ByteCountFormatter()
    bcf.allowedUnits = [.useBytes, .useKB, .useMB]
    bcf.countStyle = .file
    return bcf.string(fromByteCount: Int64(bytes))
}

// MARK: - History Window Drag Overlay

private struct HistoryWindowDragOverlay: NSViewRepresentable {
    func makeNSView(context: Context) -> HistoryWindowDragView {
        HistoryWindowDragView()
    }

    func updateNSView(_ nsView: HistoryWindowDragView, context: Context) {}
}

private final class HistoryWindowDragView: NSView {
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
    }
}

// MARK: - Main VersionHistoryView

public struct VersionHistoryView: View {
    @ObservedObject public var viewModel: VersionHistoryViewModel
    @StateObject private var scrollSyncCoordinator = VisualDiffScrollSyncCoordinator()
    @State private var isShowingRestoreAlert: Bool = false
    @State private var languageRevision: Int = 0
    @Namespace private var compareTabNS
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(viewModel: VersionHistoryViewModel) {
        self.viewModel = viewModel
    }

    public var body: some View {
        let _ = languageRevision
        HStack(spacing: 0) {
            timelineSidebarView
                .frame(width: 268)
                .background(.bar)

            FolioHairline(.vertical)

            comparisonMainView
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minWidth: 880, minHeight: 560)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            scrollSyncCoordinator.isSyncEnabled = viewModel.isVisualScrollSyncEnabled
        }
        .onChange(of: viewModel.isVisualScrollSyncEnabled) { _, newValue in
            scrollSyncCoordinator.isSyncEnabled = newValue
        }
        .onReceive(NotificationCenter.default.publisher(for: .folioLanguageDidChange)) { _ in
            languageRevision &+= 1
        }
    }

    // MARK: - Left Timeline Sidebar

    private var timelineSidebarView: some View {
        VStack(spacing: 0) {
            // Top 52 pt header bar
            HStack {
                HStack(spacing: 6) {
                    Text(FolioL10n.text("历史版本", "Version History"))
                        .font(.system(size: 13, weight: .semibold))
                        .lineLimit(1)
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
                    Image(systemName: "plus")
                        .font(.system(size: 11, weight: .semibold))
                }
                .buttonStyle(FolioInteractiveButtonStyle(
                    isSelected: viewModel.isShowingCreateNote,
                    horizontalPadding: 6,
                    verticalPadding: 4
                ))
                .disabled(viewModel.documentURL == nil)
                .help(viewModel.documentURL == nil ? FolioL10n.text("请先保存文档", "Save document first") : FolioL10n.text("保存当前快照", "Save Current Snapshot"))
                .accessibilityLabel(FolioL10n.text("保存快照", "Save Snapshot"))
                .focusEffectDisabled()
            }
            .frame(height: 52)
            .padding(.leading, 76)
            .padding(.trailing, 12)
            .background {
                HistoryWindowDragOverlay()
                    .background(.bar)
            }
            .overlay(alignment: .bottom) {
                FolioHairline(.horizontal)
            }

            // Manual snapshot note expansion
            if viewModel.isShowingCreateNote {
                VStack(spacing: 6) {
                    HStack(spacing: 6) {
                        TextField(FolioL10n.text("输入快照备注（可选）", "Snapshot note (optional)"), text: $viewModel.snapshotNoteDraft)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 12))
                            .onSubmit {
                                viewModel.createManualSnapshot()
                            }

                        Button(FolioL10n.text("保存", "Save")) {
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
                    Text(viewModel.documentURL == nil ? FolioL10n.text("保存文档后将自动记录历史版本快照", "Snapshots will be recorded after saving the document") : FolioL10n.text("暂无历史版本快照，点击右上角保存当前快照", "No version snapshots yet. Click + to save current snapshot"))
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
            topControlBar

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
        GeometryReader { geo in
            let sideMaxWidth = max(140, (geo.size.width - 240) / 2 - 16)
            ZStack {
                leftHeaderInfo(maxWidth: sideMaxWidth)
                centerTabSwitcher
                rightHeaderActions
            }
            .frame(width: geo.size.width, height: 52)
        }
        .frame(height: 52)
        .padding(.horizontal, 14)
        .background {
            HistoryWindowDragOverlay()
                .background(.bar)
        }
        .overlay(alignment: .bottom) {
            FolioHairline(.horizontal)
        }
    }

    private func leftHeaderInfo(maxWidth: CGFloat) -> some View {
        HStack(spacing: 8) {
            if let snapshot = viewModel.selectedSnapshot {
                VStack(alignment: .leading, spacing: 2) {
                    Text(snapshot.label)
                        .font(.system(size: 12.5, weight: .semibold))
                        .lineLimit(1)
                        .truncationMode(.tail)

                    if viewModel.isComputingDiff {
                        Text(FolioL10n.text("正在计算差异...", "Computing diff..."))
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                    } else if viewModel.diffResult.stats.isIdentical {
                        Text(FolioL10n.text("内容完全一致", "Identical content"))
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(.secondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(Color.primary.opacity(0.08)))
                            .lineLimit(1)
                    } else {
                        HStack(spacing: 4) {
                            Text("+\(viewModel.diffResult.stats.addedLines)")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(.green)
                            Text("-\(viewModel.diffResult.stats.removedLines)")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(.red)
                            Text(FolioL10n.isChinese ? "· \(viewModel.diffResult.stats.hunkCount) 处变更" : "· \(viewModel.diffResult.stats.hunkCount) changes")
                                .font(.system(size: 11))
                                .foregroundColor(.secondary)
                        }
                        .lineLimit(1)
                    }
                }
            } else {
                Text(FolioL10n.text("未选择快照", "No snapshot selected"))
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundColor(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
        .frame(maxWidth: maxWidth, alignment: .leading)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var centerTabSwitcher: some View {
        HStack(spacing: 2) {
            ForEach(VersionCompareTab.allCases) { tab in
                let isSelected = viewModel.compareTab == tab
                Button {
                    viewModel.compareTab = tab
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: tab.symbolName)
                            .font(.system(size: 11.5, weight: .medium))
                        Text(tab.title)
                            .font(.system(size: 12.5, weight: .medium))
                            .lineLimit(1)
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    .foregroundStyle(isSelected ? Color.primary : Color.secondary)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 5)
                    .background {
                        if isSelected {
                            activeTabPill
                        }
                    }
                    .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(.plain)
                .focusEffectDisabled()
                .accessibilityLabel(tab.title)
            }
        }
        .padding(3)
        .folioGlassPill(cornerRadius: 10)
        .fixedSize(horizontal: true, vertical: false)
        .animation(reduceMotion ? nil : .smooth(duration: 0.22, extraBounce: 0), value: viewModel.compareTab)
    }

    @ViewBuilder
    private var activeTabPill: some View {
        if colorScheme == .dark {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.white.opacity(0.18))
                .matchedGeometryEffect(id: "history-compare-tab", in: compareTabNS)
                .allowsHitTesting(false)
        } else {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.white)
                .shadow(color: Color.black.opacity(0.10), radius: 2, x: 0, y: 1)
                .matchedGeometryEffect(id: "history-compare-tab", in: compareTabNS)
                .allowsHitTesting(false)
        }
    }

    private var rightHeaderActions: some View {
        HStack(spacing: 10) {
            Button(FolioL10n.text("恢复此版本", "Restore This Version")) {
                isShowingRestoreAlert = true
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.regular)
            .fixedSize(horizontal: true, vertical: false)
            .disabled(
                viewModel.selectedSnapshotID == nil ||
                viewModel.diffResult.stats.isIdentical ||
                viewModel.isRestoring
            )
            .focusEffectDisabled()
            .alert(FolioL10n.text("恢复此历史版本？", "Restore this version?"), isPresented: $isShowingRestoreAlert) {
                Button(FolioL10n.text("取消", "Cancel"), role: .cancel) {}
                Button(FolioL10n.text("恢复此版本", "Restore This Version"), role: .destructive) {
                    viewModel.restoreSelectedSnapshot()
                }
            } message: {
                Text(FolioL10n.text("回滚前会自动将当前内容保存为「回滚前备份」，且支持 ⌘Z 撤销。", "A pre-restore backup will be created automatically, and you can undo with ⌘Z."))
            }

            Button(FolioL10n.text("完成", "Done")) {
                viewModel.onClose()
            }
            .buttonStyle(FolioInteractiveButtonStyle(horizontalPadding: 10, verticalPadding: 5))
            .keyboardShortcut(.cancelAction)
            .focusEffectDisabled()
            .fixedSize(horizontal: true, vertical: false)
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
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
                    Text(FolioL10n.text("快照版本 · \(viewModel.selectedSnapshot?.label ?? "未选择")", "Snapshot · \(viewModel.selectedSnapshot?.label ?? "None")"))
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer()
                }
                .frame(height: 32)
                .padding(.horizontal, 12)
                .background(.bar)
                .overlay(alignment: .bottom) {
                    FolioHairline(.horizontal)
                }

                if viewModel.selectedSnapshotID != nil {
                    SnapshotPreviewWebView(
                        html: viewModel.selectedSnapshotHTML,
                        baseURL: viewModel.documentURL?.deletingLastPathComponent(),
                        syncCoordinator: scrollSyncCoordinator,
                        syncPane: .left
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    VStack(spacing: 10) {
                        Spacer()
                        Image(systemName: "doc.text.magnifyingglass")
                            .font(.system(size: 32))
                            .foregroundColor(.secondary.opacity(0.5))
                        Text(FolioL10n.text("未选择历史快照", "No Snapshot Selected"))
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(.secondary)
                        Text(FolioL10n.text("在左侧选择任意快照即可并排对比渲染效果", "Select any snapshot on the left to compare visual rendering side by side"))
                            .font(.system(size: 11.5))
                            .foregroundColor(.secondary.opacity(0.8))
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 20)
                        Spacer()
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.primary.opacity(0.02))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            FolioHairline(.vertical)

            // Right column: Current Preview
            VStack(spacing: 0) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(Color.green)
                        .frame(width: 8, height: 8)
                    Text(FolioL10n.text("当前版本", "Current Version"))
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer()

                    Button {
                        viewModel.isVisualScrollSyncEnabled.toggle()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: viewModel.isVisualScrollSyncEnabled ? "link" : "link.badge.plus")
                                .font(.system(size: 11))
                            Text(FolioL10n.text("同步滚动", "Sync Scroll"))
                                .font(.system(size: 11, weight: .medium))
                        }
                    }
                    .buttonStyle(FolioInteractiveButtonStyle(
                        isSelected: viewModel.isVisualScrollSyncEnabled,
                        horizontalPadding: 6,
                        verticalPadding: 2.5
                    ))
                    .focusEffectDisabled()
                    .help(FolioL10n.text("切换左右渲染视图按比例同步滚动", "Toggle proportional scroll sync between views"))
                }
                .frame(height: 32)
                .padding(.horizontal, 12)
                .background(.bar)
                .overlay(alignment: .bottom) {
                    FolioHairline(.horizontal)
                }

                SnapshotPreviewWebView(
                    html: viewModel.currentHTML,
                    baseURL: viewModel.documentURL?.deletingLastPathComponent(),
                    syncCoordinator: scrollSyncCoordinator,
                    syncPane: .right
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
                    .focusEffectDisabled()
                    .help(FolioL10n.text("删除此快照", "Delete this snapshot"))
                }
            }

            HStack(spacing: 6) {
                Text("\(snapshotDateFormatter.string(from: Date(timeIntervalSince1970: snapshot.timestamp))) · \(relativeTimeDisplay(for: snapshot.timestamp))")
                    .font(.system(size: 10.5))
                    .foregroundColor(.secondary)
                    .lineLimit(1)

                Spacer()

                Text(FolioL10n.text("\(snapshot.lineCount) 行 · \(formatSnapshotBytes(snapshot.byteCount))", "\(snapshot.lineCount) lines · \(formatSnapshotBytes(snapshot.byteCount))"))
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
                    HStack(spacing: 2) {
                        ForEach(SourceDiffScope.allCases) { scope in
                            let isSelected = viewModel.sourceDiffScope == scope
                            Button {
                                viewModel.sourceDiffScope = scope
                            } label: {
                                Text(scope.title)
                                    .font(.system(size: 11.5, weight: isSelected ? .medium : .regular))
                                    .foregroundColor(isSelected ? .primary : .secondary)
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 3.5)
                                    .background(
                                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                                            .fill(isSelected ? FolioColors.subtleActive : Color.clear)
                                    )
                            }
                            .buttonStyle(.plain)
                            .focusEffectDisabled()
                        }
                    }
                    .padding(2)
                    .folioGlassPill(cornerRadius: 8)

                    Spacer()

                    if viewModel.sourceDiffScope == .hunksOnly && !viewModel.diffResult.hunks.isEmpty {
                        HStack(spacing: 6) {
                            Text(FolioL10n.isChinese ? "第 \(viewModel.activeHunkIndex + 1)/\(viewModel.diffResult.hunks.count) 处" : "\(viewModel.activeHunkIndex + 1) of \(viewModel.diffResult.hunks.count)")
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
                            .focusEffectDisabled()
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
                            .focusEffectDisabled()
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
                if viewModel.selectedSnapshotID == nil {
                    VStack(spacing: 10) {
                        Spacer()
                        Image(systemName: "doc.text.magnifyingglass")
                            .font(.system(size: 32))
                            .foregroundColor(.secondary.opacity(0.5))
                        Text(FolioL10n.text("请先在左侧选择历史快照", "Select a snapshot on the left"))
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(.secondary)
                        Text(FolioL10n.text("在左侧选择任意快照即可查看详细代码差异", "Select any snapshot on the left to inspect detailed code diff"))
                            .font(.system(size: 11.5))
                            .foregroundColor(.secondary.opacity(0.8))
                        Spacer()
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if viewModel.isComputingDiff {
                    VStack(spacing: 8) {
                        ProgressView()
                            .controlSize(.small)
                        Text(FolioL10n.text("正在计算差异...", "Computing diff..."))
                            .font(.system(size: 12))
                            .foregroundColor(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if viewModel.diffResult.stats.isIdentical && viewModel.sourceDiffScope == .hunksOnly {
                    VStack(spacing: 12) {
                        Image(systemName: "checkmark.circle")
                            .font(.system(size: 32))
                            .foregroundColor(.green)
                        Text(FolioL10n.text("所选快照与当前内容完全一致", "Selected snapshot is identical to current content"))
                            .font(.system(size: 13, weight: .medium))
                            .foregroundColor(.secondary)
                        Button(FolioL10n.text("查看完整源码", "View Full Source")) {
                            viewModel.sourceDiffScope = .fullSource
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .focusEffectDisabled()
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

// MARK: - Visual Diff Scroll Sync Coordinator

public final class VisualDiffScrollSyncCoordinator: ObservableObject {
    public enum Pane { case left, right }
    public var isSyncEnabled: Bool = true
    weak var leftWebView: WKWebView?
    weak var rightWebView: WKWebView?

    public init() {}

    func register(_ webView: WKWebView, pane: Pane) {
        switch pane {
        case .left: leftWebView = webView
        case .right: rightWebView = webView
        }
    }

    func unregister(_ webView: WKWebView, pane: Pane) {
        switch pane {
        case .left:
            if leftWebView === webView { leftWebView = nil }
        case .right:
            if rightWebView === webView { rightWebView = nil }
        }
    }

    func didScroll(pane: Pane, ratio: Double) {
        guard isSyncEnabled else { return }
        let clamped = min(max(ratio, 0.0), 1.0)
        let target = (pane == .left) ? rightWebView : leftWebView
        target?.evaluateJavaScript(
            "window.__folioPreviewScrollToRatio && window.__folioPreviewScrollToRatio(\(clamped));",
            in: nil,
            in: SnapshotPreviewWebView.previewSyncWorld,
            completionHandler: nil
        )
    }
}

// MARK: - Weak Script Message Handler for Preview Scroll

private final class WeakPreviewScrollHandler: NSObject, WKScriptMessageHandler {
    weak var delegate: WKScriptMessageHandler?

    init(delegate: WKScriptMessageHandler) {
        self.delegate = delegate
        super.init()
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        delegate?.userContentController(userContentController, didReceive: message)
    }
}

// MARK: - SnapshotPreviewWebView

public struct SnapshotPreviewWebView: NSViewRepresentable {
    public static let previewSyncWorld: WKContentWorld = .world(name: "FolioPreviewSyncWorld")

    public let html: String
    public let baseURL: URL?
    public let syncCoordinator: VisualDiffScrollSyncCoordinator?
    public let syncPane: VisualDiffScrollSyncCoordinator.Pane?

    public init(
        html: String,
        baseURL: URL? = nil,
        syncCoordinator: VisualDiffScrollSyncCoordinator? = nil,
        syncPane: VisualDiffScrollSyncCoordinator.Pane? = nil
    ) {
        self.html = html
        self.baseURL = baseURL
        self.syncCoordinator = syncCoordinator
        self.syncPane = syncPane
    }

    public func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    public func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.mediaTypesRequiringUserActionForPlayback = .all
        config.defaultWebpagePreferences.allowsContentJavaScript = false

        context.coordinator.syncCoordinator = syncCoordinator
        context.coordinator.syncPane = syncPane

        if syncCoordinator != nil, syncPane != nil {
            let syncScriptSource = """
            (function() {
                let suppressUntil = 0;
                let rafPending = false;

                window.addEventListener("scroll", function() {
                    if (Date.now() < suppressUntil) { return; }
                    if (rafPending) { return; }
                    rafPending = true;
                    requestAnimationFrame(function() {
                        rafPending = false;
                        if (Date.now() < suppressUntil) { return; }
                        const docEl = document.documentElement;
                        const body = document.body;
                        const scrollH = Math.max(docEl ? docEl.scrollHeight : 0, body ? body.scrollHeight : 0);
                        const maxScroll = Math.max(0, scrollH - window.innerHeight);
                        const ratio = maxScroll > 0 ? (window.scrollY / maxScroll) : 0;
                        if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.folioPreviewScroll) {
                            window.webkit.messageHandlers.folioPreviewScroll.postMessage(ratio);
                        }
                    });
                }, { passive: true });

                window.__folioPreviewScrollToRatio = function(ratio) {
                    suppressUntil = Date.now() + 90;
                    const docEl = document.documentElement;
                    const body = document.body;
                    const scrollH = Math.max(docEl ? docEl.scrollHeight : 0, body ? body.scrollHeight : 0);
                    const maxScroll = Math.max(0, scrollH - window.innerHeight);
                    window.scrollTo({
                        top: Math.round(maxScroll * Math.min(1, Math.max(0, ratio))),
                        left: 0,
                        behavior: "instant"
                    });
                };
            })();
            """
            let userScript = WKUserScript(
                source: syncScriptSource,
                injectionTime: .atDocumentEnd,
                forMainFrameOnly: true,
                in: Self.previewSyncWorld
            )
            config.userContentController.addUserScript(userScript)

            let weakHandler = WeakPreviewScrollHandler(delegate: context.coordinator)
            config.userContentController.add(
                weakHandler,
                contentWorld: Self.previewSyncWorld,
                name: "folioPreviewScroll"
            )
        }

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        context.coordinator.lastLoadedHTML = html

        if let syncCoordinator = syncCoordinator, let syncPane = syncPane {
            syncCoordinator.register(webView, pane: syncPane)
        }

        webView.loadHTMLString(html, baseURL: baseURL)
        return webView
    }

    public func updateNSView(_ nsView: WKWebView, context: Context) {
        context.coordinator.syncCoordinator = syncCoordinator
        context.coordinator.syncPane = syncPane
        if let syncCoordinator = syncCoordinator, let syncPane = syncPane {
            syncCoordinator.register(nsView, pane: syncPane)
        }

        if context.coordinator.lastLoadedHTML != html {
            context.coordinator.lastLoadedHTML = html
            nsView.loadHTMLString(html, baseURL: baseURL)
        }
    }

    public static func dismantleNSView(_ nsView: WKWebView, coordinator: Coordinator) {
        if let pane = coordinator.syncPane {
            coordinator.syncCoordinator?.unregister(nsView, pane: pane)
            nsView.configuration.userContentController.removeScriptMessageHandler(
                forName: "folioPreviewScroll",
                contentWorld: Self.previewSyncWorld
            )
        }
        nsView.stopLoading()
        nsView.navigationDelegate = nil
    }

    public final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        var lastLoadedHTML: String? = nil
        weak var syncCoordinator: VisualDiffScrollSyncCoordinator?
        var syncPane: VisualDiffScrollSyncCoordinator.Pane?

        public func userContentController(
            _ userContentController: WKUserContentController,
            didReceive message: WKScriptMessage
        ) {
            guard message.name == "folioPreviewScroll" else { return }
            let ratio: Double
            if let num = message.body as? NSNumber {
                ratio = num.doubleValue
            } else if let d = message.body as? Double {
                ratio = d
            } else {
                return
            }
            guard let pane = syncPane else { return }
            syncCoordinator?.didScroll(pane: pane, ratio: ratio)
        }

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
