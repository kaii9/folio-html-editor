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
                    .accessibilityLabel(FolioL10n.text("未保存", "Unsaved"))
            } else {
                Image(systemName: "doc.text")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .accessibilityLabel(FolioL10n.text("已保存", "Saved"))
            }

            Text(state.statusText)
                .font(.system(size: 11.5, weight: .regular))
                .foregroundStyle(.secondary)

            if state.isVisualEditing && !state.breadcrumb.isEmpty {
                Text("·")
                    .font(.system(size: 11.5, weight: .regular))
                    .foregroundStyle(.secondary)

                Text(state.breadcrumb.joined(separator: " > "))
                    .font(.system(size: 11, weight: .regular, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.head)
            }
        }
        .lineLimit(1)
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
