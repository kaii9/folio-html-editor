import SwiftUI
import FolioCore

public struct TemplatePickerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var selectedTemplateID: String = SummaryTemplates.blank.id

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
        VStack(spacing: 20) {
            Text("新建总结文档")
                .font(.headline)

            VStack(spacing: 12) {
                ForEach(SummaryTemplates.all) { template in
                    Button(action: {
                        selectedTemplateID = template.id
                    }) {
                        HStack(alignment: .top, spacing: 14) {
                            Image(systemName: iconForTemplate(template.id))
                                .font(.system(size: 24))
                                .foregroundColor(.accentColor)
                                .frame(width: 32)

                            VStack(alignment: .leading, spacing: 4) {
                                Text(template.name)
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundColor(.primary)
                                Text(template.description)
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
                Button("取消") {
                    onClose?()
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Spacer()

                Button("创建文档") {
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
