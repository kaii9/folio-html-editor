import SwiftUI
import FolioCore

public struct TemplatePickerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var selectedTemplateID: String = SummaryTemplates.blank.id
    @State private var languageRevision: Int = 0

    public var onSelectTemplate: ((SummaryTemplate) -> Void)?
    public var onClose: (() -> Void)?

    public init(
        onSelectTemplate: ((SummaryTemplate) -> Void)? = nil,
        onClose: (() -> Void)? = nil
    ) {
        self.onSelectTemplate = onSelectTemplate
        self.onClose = onClose
    }

    public var body: some View {
        let _ = languageRevision
        VStack(spacing: 20) {
            Text(FolioL10n.text("新建总结文档", "New Summary Document"))
                .font(.headline)

            VStack(spacing: 12) {
                ForEach(SummaryTemplates.all) { template in
                    let info = localizedTemplateInfo(template)
                    Button(action: {
                        selectedTemplateID = template.id
                    }) {
                        HStack(alignment: .top, spacing: 14) {
                            Image(systemName: iconForTemplate(template.id))
                                .font(.system(size: 24))
                                .foregroundColor(.accentColor)
                                .frame(width: 32)

                            VStack(alignment: .leading, spacing: 4) {
                                Text(info.name)
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundColor(.primary)
                                Text(info.description)
                                    .font(.system(size: 12))
                                    .foregroundColor(.secondary)
                                    .multilineTextAlignment(.leading)
                            }
                            Spacer()

                            if selectedTemplateID == template.id {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundColor(.accentColor)
                            }
                        }
                        .padding(12)
                        .background(
                            RoundedRectangle(cornerRadius: 8)
                                .stroke(selectedTemplateID == template.id ? Color.accentColor : Color.secondary.opacity(0.2), lineWidth: selectedTemplateID == template.id ? 2 : 1)
                                .background(selectedTemplateID == template.id ? Color.accentColor.opacity(0.06) : Color.clear)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }

            HStack {
                Button(FolioL10n.text("取消", "Cancel")) {
                    onClose?()
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Spacer()

                Button(FolioL10n.text("创建文档", "Create Document")) {
                    if let chosen = SummaryTemplates.all.first(where: { $0.id == selectedTemplateID }) {
                        onSelectTemplate?(chosen)
                    }
                    onClose?()
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
            }
            .padding(.top, 8)
        }
        .padding(24)
        .frame(width: 480)
        .onReceive(NotificationCenter.default.publisher(for: .folioLanguageDidChange)) { _ in
            languageRevision &+= 1
        }
    }

    private func localizedTemplateInfo(_ template: SummaryTemplate) -> (name: String, description: String) {
        switch template.id {
        case "blank":
            return (
                FolioL10n.text("现代空白总结", "Modern Blank Summary"),
                FolioL10n.text("轻量自适应排版，适合自由书写与快速记录", "Lightweight adaptive layout for freeform writing and quick notes")
            )
        case "tech-summary":
            return (
                FolioL10n.text("技术与读书深度总结", "Tech & Reading Deep Dive"),
                FolioL10n.text("包含核心结论、架构对比、实现细节与待办清单的高质量总结模板", "Structured summary template with key takeaways, architecture comparison, details, and action items")
            )
        case "meeting-minutes":
            return (
                FolioL10n.text("高效会议纪要", "Focused Meeting Minutes"),
                FolioL10n.text("包含参会人、讨论议题、核心决议与待办责任人的规范纪要", "Structured notes with attendees, agenda, decisions, and action item owners")
            )
        default:
            return (template.name, template.description)
        }
    }

    private func iconForTemplate(_ id: String) -> String {
        switch id {
        case "blank": return "doc.text"
        case "tech-summary": return "laptopcomputer"
        case "meeting-minutes": return "person.3"
        default: return "doc"
        }
    }
}
