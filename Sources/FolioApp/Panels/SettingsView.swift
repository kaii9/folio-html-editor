import SwiftUI
import FolioCore

public struct SettingsView: View {
    @State private var windowOpenMode: AppPreferences.WindowOpenMode = AppPreferences.shared.windowOpenMode
    @State private var imageInsertMode: AppPreferences.ImageInsertMode = AppPreferences.shared.imageInsertMode
    @State private var defaultViewMode: AppPreferences.ViewMode = AppPreferences.shared.defaultViewMode
    @State private var sourceFontSize: Double = AppPreferences.shared.sourceFontSize
    @State private var autoWrapLines: Bool = AppPreferences.shared.autoWrapLines
    @State private var autoBackup: Bool = AppPreferences.shared.autoBackup
    @State private var autoScanUnknownHTML: Bool = AppPreferences.shared.autoScanUnknownHTML
    @State private var trustedDocumentCount: Int = DocumentTrustStore.shared.count()

    public init() {}

    public var body: some View {
        Form {
            Section("通用与视图") {
                Picker("多文档窗口模式", selection: $windowOpenMode) {
                    Text("混合模式（默认，同时支持标签页与独立窗口）").tag(AppPreferences.WindowOpenMode.hybrid)
                    Text("单窗口多标签页（所有文件在同一窗口打开）").tag(AppPreferences.WindowOpenMode.tabbedSingleWindow)
                    Text("每文件独立窗口（每个文件专属独立窗口）").tag(AppPreferences.WindowOpenMode.separateWindows)
                }
                .onChange(of: windowOpenMode) { _, newMode in
                    AppPreferences.shared.windowOpenMode = newMode
                    NotificationCenter.default.post(name: .folioPreferencesDidChange, object: nil)
                }

                Picker("默认视图模式", selection: $defaultViewMode) {
                    Text("Read 阅读模式（推荐，像浏览器一样阅读）").tag(AppPreferences.ViewMode.read)
                    Text("Edit 内容编辑（像 Word 一样编辑）").tag(AppPreferences.ViewMode.edit)
                    Text("Design 样式设计").tag(AppPreferences.ViewMode.design)
                    Text("Split 分屏联动").tag(AppPreferences.ViewMode.split)
                    Text("Code 源码模式").tag(AppPreferences.ViewMode.source)
                }
                .onChange(of: defaultViewMode) { _, newMode in
                    AppPreferences.shared.defaultViewMode = newMode
                }
            }

            Section("图片插入策略") {
                Picker("粘贴/拖入图片存储", selection: $imageInsertMode) {
                    Text("Base64 内嵌（推荐，单文件随处分享不丢图）").tag(AppPreferences.ImageInsertMode.base64)
                    Text("保存至同级 assets/ 相对目录").tag(AppPreferences.ImageInsertMode.relativeAssets)
                }
                .onChange(of: imageInsertMode) { _, newMode in
                    AppPreferences.shared.imageInsertMode = newMode
                }
            }

            Section("源码编辑器") {
                Slider(value: $sourceFontSize, in: 11...20, step: 1) {
                    Text("源码字号 (\(Int(sourceFontSize)) pt)")
                }
                .onChange(of: sourceFontSize) { _, newSize in
                    AppPreferences.shared.sourceFontSize = newSize
                    NotificationCenter.default.post(name: .folioPreferencesDidChange, object: nil)
                }

                Toggle("自动换行 (Soft Wrap)", isOn: $autoWrapLines)
                    .onChange(of: autoWrapLines) { _, newValue in
                        AppPreferences.shared.autoWrapLines = newValue
                        NotificationCenter.default.post(name: .folioPreferencesDidChange, object: nil)
                    }
            }

            Section("文件与备份") {
                Toggle("保存前自动创建 .bak 备份副本", isOn: $autoBackup)
                    .onChange(of: autoBackup) { _, newValue in
                        AppPreferences.shared.autoBackup = newValue
                    }
            }

            Section("安全与隔离") {
                Toggle("打开陌生 HTML 时自动安全检查并在发现风险时弹窗", isOn: $autoScanUnknownHTML)
                    .onChange(of: autoScanUnknownHTML) { _, newValue in
                        AppPreferences.shared.autoScanUnknownHTML = newValue
                    }

                Text("关闭后将以信任模式打开文件；原生应用桥接始终受独立沙箱保护。")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                HStack {
                    Text("已记住的文件安全决策：\(trustedDocumentCount) 条")
                    Spacer()
                    Button("清除记录") {
                        DocumentTrustStore.shared.clearAll()
                        trustedDocumentCount = 0
                    }
                    .disabled(trustedDocumentCount == 0)
                }
            }
        }
        .formStyle(.grouped)
        .frame(minWidth: 480, minHeight: 520)
        .onAppear {
            autoScanUnknownHTML = AppPreferences.shared.autoScanUnknownHTML
            trustedDocumentCount = DocumentTrustStore.shared.count()
        }
    }
}
