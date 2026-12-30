import SwiftUI
import FolioCore

public struct SecurityReviewSheetView: View {
    public let documentTitle: String
    public let hasSavedFileURL: Bool
    public let report: HTMLSecurityReport
    public let currentPolicy: DocumentSecurityPolicy
    public let isInitialPrompt: Bool
    public let onChoosePolicy: (DocumentSecurityPolicy, Bool) -> Void
    public let onDismiss: () -> Void

    @State private var rememberForFile: Bool = true
    @State private var languageRevision: Int = 0

    public init(
        documentTitle: String,
        hasSavedFileURL: Bool,
        report: HTMLSecurityReport,
        currentPolicy: DocumentSecurityPolicy,
        isInitialPrompt: Bool,
        onChoosePolicy: @escaping (DocumentSecurityPolicy, Bool) -> Void,
        onDismiss: @escaping () -> Void
    ) {
        self.documentTitle = documentTitle
        self.hasSavedFileURL = hasSavedFileURL
        self.report = report
        self.currentPolicy = currentPolicy
        self.isInitialPrompt = isInitialPrompt
        self.onChoosePolicy = onChoosePolicy
        self.onDismiss = onDismiss
    }

    private var shieldIconName: String {
        guard let highest = report.highestSeverity else {
            return "checkmark.shield.fill"
        }
        switch highest {
        case .high: return "exclamationmark.shield.fill"
        case .medium: return "lock.shield.fill"
        case .low: return "shield.lefthalf.filled"
        }
    }

    private var shieldIconColor: Color {
        guard let highest = report.highestSeverity else {
            return Color.green
        }
        switch highest {
        case .high: return Color.red
        case .medium: return Color.orange
        case .low: return Color.accentColor
        }
    }

    public var body: some View {
        let _ = languageRevision
        VStack(alignment: .leading, spacing: 14) {
            // Top Area
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: shieldIconName)
                    .font(.system(size: 32, weight: .semibold))
                    .foregroundStyle(shieldIconColor)
                    .frame(width: 38, height: 38)

                VStack(alignment: .leading, spacing: 3) {
                    Text(report.summaryTitle)
                        .font(.system(size: 15, weight: .semibold))

                    Text(documentTitle)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)

                    Text(
                        isInitialPrompt
                        ? FolioL10n.text("已自动在「安全隔离」状态下打开该文档，尚未执行任何页面脚本或外网请求。请确认后选择放行级别：", "Document opened in Isolated mode automatically without executing page scripts or external network requests. Please choose a security level:")
                        : FolioL10n.text("当前安全策略：\(currentPolicy.title)（原生应用桥接始终受独立沙箱保护）", "Current security policy: \(currentPolicy.title) (Native bridge is always protected by sandbox)")
                    )
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 2)
                }
            }

            // Findings List
            if !report.findings.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text(FolioL10n.text("检测发现项（\(report.findings.count)）", "Security Findings (\(report.findings.count))"))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.secondary)

                    ScrollView {
                        VStack(spacing: 8) {
                            ForEach(report.findings) { finding in
                                HStack(alignment: .top, spacing: 10) {
                                    severityCapsule(finding.severity)
                                        .padding(.top, 1)

                                    VStack(alignment: .leading, spacing: 2) {
                                        HStack(spacing: 6) {
                                            Text(finding.title)
                                                .font(.system(size: 12.5, weight: .medium))
                                            Text("×\(finding.count)")
                                                .font(.system(size: 11, weight: .regular))
                                                .foregroundStyle(.secondary)
                                                .monospacedDigit()
                                        }
                                        Text(finding.detail)
                                            .font(.system(size: 11.5))
                                            .foregroundStyle(.secondary)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 8)
                                .background(
                                    RoundedRectangle(cornerRadius: FolioMetrics.cornerRadiusSM, style: .continuous)
                                        .fill(FolioColors.glassTrack)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: FolioMetrics.cornerRadiusSM, style: .continuous)
                                        .strokeBorder(FolioColors.hairline, lineWidth: 1)
                                )
                            }
                        }
                        .padding(.vertical, 1)
                    }
                    .frame(maxHeight: 220)
                }
            }

            // External Domains List
            if !report.externalDomains.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text(FolioL10n.text("涉及外部域名（\(report.externalDomains.count)）", "External Domains (\(report.externalDomains.count))"))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.secondary)

                    let displayed = report.externalDomains.prefix(8).joined(separator: ", ")
                    let summaryText = report.externalDomains.count > 8
                        ? (FolioL10n.isChinese ? "\(displayed) 等共 \(report.externalDomains.count) 个域名" : "\(displayed) and \(report.externalDomains.count - 8) more (\(report.externalDomains.count) total)")
                        : displayed

                    Text(summaryText)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            RoundedRectangle(cornerRadius: FolioMetrics.cornerRadiusSM, style: .continuous)
                                .fill(FolioColors.glassTrack)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: FolioMetrics.cornerRadiusSM, style: .continuous)
                                .strokeBorder(FolioColors.hairline, lineWidth: 1)
                        )
                }
            }

            // Remember Choice Toggle
            if hasSavedFileURL {
                Toggle(FolioL10n.text("记住对此文件的选择（文件内容变动后将重新检查）", "Remember choice for this file (will re-check if content changes)"), isOn: $rememberForFile)
                    .font(.system(size: 12))
                    .toggleStyle(.checkbox)
                    .padding(.top, 2)
            }

            FolioHairline(.horizontal)
                .padding(.top, 4)

            // Bottom Actions
            HStack(spacing: 10) {
                if !isInitialPrompt && report.isClean {
                    Spacer()
                    Button {
                        onDismiss()
                    } label: {
                        Text(FolioL10n.text("完成", "Done"))
                            .lineLimit(1)
                    }
                    .buttonStyle(.borderedProminent)
                    .focusEffectDisabled()
                } else {
                    Button {
                        onChoosePolicy(.isolated, rememberForFile)
                    } label: {
                        Text(FolioL10n.text("保持安全隔离", "Keep Isolated"))
                            .lineLimit(1)
                    }
                    .keyboardShortcut(.cancelAction)
                    .focusEffectDisabled()

                    Spacer(minLength: 8)

                    Button {
                        onChoosePolicy(.scriptsOnly, rememberForFile)
                    } label: {
                        Text(FolioL10n.text("仅放行本地脚本", "Allow Local Scripts Only"))
                            .lineLimit(1)
                    }
                    .focusEffectDisabled()

                    Button {
                        onChoosePolicy(.trusted, rememberForFile)
                    } label: {
                        Text(FolioL10n.text("信任此文件", "Trust This Document"))
                            .lineLimit(1)
                    }
                    .buttonStyle(.borderedProminent)
                    .focusEffectDisabled()
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(20)
        .frame(width: 520)
        .onReceive(NotificationCenter.default.publisher(for: .folioLanguageDidChange)) { _ in
            languageRevision &+= 1
        }
    }

    private func severityCapsule(_ severity: SecurityRiskSeverity) -> some View {
        let title: String
        let color: Color
        switch severity {
        case .high:
            title = FolioL10n.text("高风险", "High Risk")
            color = .red
        case .medium:
            title = FolioL10n.text("中风险", "Medium Risk")
            color = .orange
        case .low:
            title = FolioL10n.text("低风险", "Low Risk")
            color = .blue
        }
        return Text(title)
            .font(.system(size: 10.5, weight: .semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(
                Capsule()
                    .fill(color.opacity(0.14))
            )
    }
}

public struct SecurityStatusPopoverView: View {
    public let currentPolicy: DocumentSecurityPolicy
    public let report: HTMLSecurityReport
    public let hasSavedFileURL: Bool
    public let onSelectPolicy: (DocumentSecurityPolicy, Bool) -> Void
    public let onOpenReport: () -> Void

    @State private var languageRevision: Int = 0

    public init(
        currentPolicy: DocumentSecurityPolicy,
        report: HTMLSecurityReport,
        hasSavedFileURL: Bool,
        onSelectPolicy: @escaping (DocumentSecurityPolicy, Bool) -> Void,
        onOpenReport: @escaping () -> Void
    ) {
        self.currentPolicy = currentPolicy
        self.report = report
        self.hasSavedFileURL = hasSavedFileURL
        self.onSelectPolicy = onSelectPolicy
        self.onOpenReport = onOpenReport
    }

    private func policySymbolColor(_ policy: DocumentSecurityPolicy) -> Color {
        switch policy {
        case .isolated:
            return Color.orange
        case .scriptsOnly:
            return Color.accentColor
        case .trusted:
            return Color.green
        }
    }

    public var body: some View {
        let _ = languageRevision
        VStack(alignment: .leading, spacing: 6) {
            // Header summary
            HStack(alignment: .center, spacing: 8) {
                Image(systemName: currentPolicy.symbolName)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(policySymbolColor(currentPolicy))

                VStack(alignment: .leading, spacing: 1.5) {
                    Text(report.summaryTitle)
                        .font(.system(size: 12.5, weight: .semibold))
                    if !report.externalDomains.isEmpty {
                        Text(FolioL10n.isChinese ? "涉及 \(report.externalDomains.count) 个外部域名" : "\(report.externalDomains.count) external domain\(report.externalDomains.count == 1 ? "" : "s")")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    } else if report.isClean {
                        Text(FolioL10n.text("纯静态安全内容", "Pure static safe content"))
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
            }
            .padding(.horizontal, 4)
            .padding(.top, 2)
            .padding(.bottom, 2)

            FolioHairline(.horizontal)
                .padding(.vertical, 2)

            // Policy Rows
            ForEach(DocumentSecurityPolicy.allCases) { policy in
                Button {
                    onSelectPolicy(policy, hasSavedFileURL)
                } label: {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: policy.symbolName)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(policySymbolColor(policy))
                            .frame(width: 16, height: 16)
                            .padding(.top, 1.5)

                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 4) {
                                Text(policy.title)
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(Color.primary)
                                Spacer()
                                if policy == currentPolicy {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundStyle(Color.accentColor)
                                }
                            }
                            Text(policy.detailDescription)
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                                .multilineTextAlignment(.leading)
                        }
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 5)
                    .contentShape(Rectangle())
                }
                .buttonStyle(FolioInteractiveButtonStyle(isSelected: policy == currentPolicy, cornerRadius: FolioMetrics.cornerRadiusSM, horizontalPadding: 2, verticalPadding: 2))
                .focusEffectDisabled()
            }

            FolioHairline(.horizontal)
                .padding(.vertical, 2)

            // Open full report button
            Button {
                onOpenReport()
            } label: {
                HStack {
                    Text(FolioL10n.text("查看详细扫描报告…", "View Detailed Report…"))
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(Color.accentColor)
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
                .contentShape(Rectangle())
            }
            .buttonStyle(FolioInteractiveButtonStyle(cornerRadius: FolioMetrics.cornerRadiusSM, horizontalPadding: 2, verticalPadding: 2))
            .focusEffectDisabled()
        }
        .padding(12)
        .frame(width: 312)
        .onReceive(NotificationCenter.default.publisher(for: .folioLanguageDidChange)) { _ in
            languageRevision &+= 1
        }
    }
}
