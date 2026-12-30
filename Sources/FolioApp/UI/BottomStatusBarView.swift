import SwiftUI
import FolioCore

public struct BottomStatusBarView: View {
    @ObservedObject public var state: WorkspaceState

    public init(state: WorkspaceState) {
        self.state = state
    }

    public var body: some View {
        let _ = state.languageRevision
        HStack(spacing: 12) {
            leftSection
            Spacer(minLength: 8)
            rightSection
        }
        .padding(.horizontal, 14)
        .frame(height: FolioMetrics.statusBarHeight)
        .frame(maxWidth: .infinity)
        .background(.bar)
        .overlay(alignment: .top) {
            FolioHairline(.horizontal)
        }
    }

    // MARK: - Left Section

    private var leftSection: some View {
        HStack(spacing: 8) {
            if state.isDocumentEdited {
                Image(systemName: "circle.fill")
                    .font(.system(size: 6))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: true, vertical: false)
                    .accessibilityLabel(FolioL10n.text("未保存", "Unsaved"))
            } else {
                Image(systemName: "doc.text")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: true, vertical: false)
                    .accessibilityLabel(FolioL10n.text("已保存", "Saved"))
            }

            Text(state.statusText)
                .font(.system(size: 11.5, weight: .regular))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: true, vertical: false)

            if (state.isVisualEditing || state.isInspectorOpen || state.isDesignOverlayEnabled) && state.layoutMode != .source && !state.breadcrumb.isEmpty {
                Text("·")
                    .font(.system(size: 11.5, weight: .regular))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: true, vertical: false)

                breadcrumbBar
            }
        }
        .lineLimit(1)
    }

    private var activeBreadcrumbIndex: Int {
        if let selected = state.selectedBreadcrumbIndex,
           (0..<state.breadcrumb.count).contains(selected) {
            return selected
        }
        return state.breadcrumb.count - 1
    }

    private var breadcrumbBar: some View {
        let activeIdx = activeBreadcrumbIndex
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 2) {
                ForEach(Array(state.breadcrumb.enumerated()), id: \.offset) { index, label in
                    if index > 0 {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundStyle(.tertiary)
                    }

                    let isActive = (index == activeIdx)
                    let isDescendant = (index > activeIdx)

                    Button {
                        state.selectedBreadcrumbIndex = index
                        state.onSelectBreadcrumbIndex?(index)
                    } label: {
                        Text(label)
                            .font(.system(size: 11, weight: isActive ? .semibold : .regular, design: .monospaced))
                            .foregroundStyle(
                                isActive
                                    ? Color.accentColor
                                    : (isDescendant ? Color.secondary.opacity(0.62) : Color.secondary.opacity(0.95))
                            )
                            .lineLimit(1)
                    }
                    .buttonStyle(
                        FolioInteractiveButtonStyle(
                            isSelected: isActive,
                            cornerRadius: 4,
                            horizontalPadding: 5,
                            verticalPadding: 1.5
                        )
                    )
                    .background(
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(isActive ? Color.accentColor.opacity(0.14) : Color.clear)
                    )
                    .help(FolioL10n.text("点击选中 <\(label)>", "Click to select <\(label)>"))
                    .accessibilityLabel(FolioL10n.text("选中元素 \(label)", "Select element \(label)"))
                }
            }
        }
        .defaultScrollAnchor(.trailing)
        .frame(height: 22)
        .layoutPriority(-1)
    }

    // MARK: - Right Section

    private var countText: String {
        if state.wordCount > 0 && state.charCount > 0 {
            return FolioL10n.text("\(state.wordCount) 字", state.wordCount == 1 ? "1 word" : "\(state.wordCount) words")
        } else if state.charCount > 0 {
            return FolioL10n.text("\(state.charCount) 字符", state.charCount == 1 ? "1 char" : "\(state.charCount) chars")
        } else {
            return FolioL10n.text("\(state.wordCount) 字", state.wordCount == 1 ? "1 word" : "\(state.wordCount) words")
        }
    }

    private var rightSection: some View {
        HStack(spacing: 12) {
            Text(countText)
                .monospacedDigit()
                .font(.system(size: 11.5, weight: .regular))
                .foregroundStyle(.secondary)

            Text("HTML")
                .font(.system(size: 11.5, weight: .regular))
                .foregroundStyle(.secondary)

            Text("UTF-8")
                .font(.system(size: 11.5, weight: .regular))
                .foregroundStyle(.secondary)
        }
        .fixedSize(horizontal: true, vertical: false)
    }
}
