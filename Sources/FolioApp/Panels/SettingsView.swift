import SwiftUI
import AppKit
import FolioCore

public struct SettingsView: View {
    @State private var appLanguage: AppLanguage = AppPreferences.shared.appLanguage
    @State private var didChangeLanguageThisSession: Bool = false
    @State private var languageRevision: Int = 0
    @State private var windowOpenMode: AppPreferences.WindowOpenMode = AppPreferences.shared.windowOpenMode
    @State private var imageInsertMode: AppPreferences.ImageInsertMode = AppPreferences.shared.imageInsertMode
    @State private var defaultViewMode: AppPreferences.ViewMode = AppPreferences.shared.defaultViewMode
    @State private var sourceFontSize: Double = AppPreferences.shared.sourceFontSize
    @State private var autoWrapLines: Bool = AppPreferences.shared.autoWrapLines
    @State private var autoBackup: Bool = AppPreferences.shared.autoBackup
    @State private var autoScanUnknownHTML: Bool = AppPreferences.shared.autoScanUnknownHTML
    @State private var showDesignOverlay: Bool = AppPreferences.shared.showDesignOverlay
    @State private var trustedDocumentCount: Int = DocumentTrustStore.shared.count()

    public init() {}

    private var needsRelaunchForSystemMenus: Bool {
        didChangeLanguageThisSession || appLanguage.resolved() != FolioL10n.launchSystemLanguage
    }

    private var languageSelectionBinding: Binding<AppLanguage> {
        Binding(
            get: { appLanguage },
            set: { newLanguage in
                guard appLanguage != newLanguage else { return }
                appLanguage = newLanguage
                AppPreferences.shared.appLanguage = newLanguage
                AppPreferences.shared.syncAppleLanguages(for: newLanguage)
                didChangeLanguageThisSession = true
                NotificationCenter.default.post(name: .folioLanguageDidChange, object: nil)
            }
        )
    }

    public var body: some View {
        let _ = languageRevision
        Form {
            Section(FolioL10n.text("通用与视图", "General & View")) {
                Picker(FolioL10n.text("界面语言", "Language"), selection: languageSelectionBinding) {
                    ForEach(AppLanguage.allCases) { lang in
                        Text(lang.displayName).tag(lang)
                    }
                }

                if needsRelaunchForSystemMenus {
                    HStack(alignment: .center, spacing: 8) {
                        Text(FolioL10n.text(
                            "重启 Folio 后，系统菜单（文件 / 窗口）与打开/保存弹窗将同步切换。",
                            "Relaunch Folio to apply to system menus (File / Window) and Open/Save dialogs."
                        ))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        Spacer(minLength: 8)
                        Button(FolioL10n.text("立即重启", "Relaunch Now")) {
                            relaunchApplication()
                        }
                        .controlSize(.small)
                    }
                }

                Picker(FolioL10n.text("多文档窗口模式", "Multi-Document Window Mode"), selection: $windowOpenMode) {
                    Text(FolioL10n.text("混合模式（默认，同时支持标签页与独立窗口）", "Hybrid Mode (Default, supports tabs and separate windows)")).tag(AppPreferences.WindowOpenMode.hybrid)
                    Text(FolioL10n.text("单窗口多标签页（所有文件在同一窗口打开）", "Tabbed Single Window (All files open in one window)")).tag(AppPreferences.WindowOpenMode.tabbedSingleWindow)
                    Text(FolioL10n.text("每文件独立窗口（每个文件专属独立窗口）", "Separate Windows per File (Each file has its own window)")).tag(AppPreferences.WindowOpenMode.separateWindows)
                }
                .onChange(of: windowOpenMode) { _, newMode in
                    AppPreferences.shared.windowOpenMode = newMode
                    NotificationCenter.default.post(name: .folioPreferencesDidChange, object: nil)
                }

                Picker(FolioL10n.text("默认视图模式", "Default View Mode"), selection: $defaultViewMode) {
                    Text(FolioL10n.text("Read 阅读模式（推荐，像浏览器一样阅读）", "Read Mode (Recommended, read like a browser)")).tag(AppPreferences.ViewMode.read)
                    Text(FolioL10n.text("Edit 内容编辑（像 Word 一样编辑）", "Edit Content (Edit like Word)")).tag(AppPreferences.ViewMode.edit)
                    Text(FolioL10n.text("Design 样式设计", "Design Styles")).tag(AppPreferences.ViewMode.design)
                    Text(FolioL10n.text("Split 分屏联动", "Split View")).tag(AppPreferences.ViewMode.split)
                    Text(FolioL10n.text("Code 源码模式", "Code Source")).tag(AppPreferences.ViewMode.source)
                }
                .onChange(of: defaultViewMode) { _, newMode in
                    AppPreferences.shared.defaultViewMode = newMode
                }

                Toggle(FolioL10n.text("显示画布元素悬停线框与盒模型", "Show Canvas Element Wireframe & Box Model"), isOn: $showDesignOverlay)
                    .onChange(of: showDesignOverlay) { _, newValue in
                        if AppPreferences.shared.showDesignOverlay != newValue {
                            AppPreferences.shared.showDesignOverlay = newValue
                            NotificationCenter.default.post(name: .folioPreferencesDidChange, object: nil)
                        }
                    }

                Text(FolioL10n.text(
                    "默认关闭以保持纯净阅读。开启后（或点击画布顶栏线框按钮），鼠标悬停将显示元素边框，点击可查看 Padding / Margin 盒模型与尺寸。",
                    "Off by default for distraction-free reading. When enabled (or toggled from the canvas bar), hovering outlines elements and clicking displays Padding/Margin box model & dimensions."
                ))
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            Section(FolioL10n.text("图片插入策略", "Image Insertion Strategy")) {
                Picker(FolioL10n.text("粘贴/拖入图片存储", "Paste / Drop Image Storage"), selection: $imageInsertMode) {
                    Text(FolioL10n.text("Base64 内嵌（推荐，单文件随处分享不丢图）", "Base64 Inline (Recommended, single-file shareable without missing images)")).tag(AppPreferences.ImageInsertMode.base64)
                    Text(FolioL10n.text("保存至同级 assets/ 相对目录", "Save to sibling assets/ directory")).tag(AppPreferences.ImageInsertMode.relativeAssets)
                }
                .onChange(of: imageInsertMode) { _, newMode in
                    AppPreferences.shared.imageInsertMode = newMode
                }
            }

            Section(FolioL10n.text("源码编辑器", "Source Editor")) {
                Slider(value: $sourceFontSize, in: 11...20, step: 1) {
                    Text(FolioL10n.text("源码字号 (\(Int(sourceFontSize)) pt)", "Source Font Size (\(Int(sourceFontSize)) pt)"))
                }
                .onChange(of: sourceFontSize) { _, newSize in
                    AppPreferences.shared.sourceFontSize = newSize
                    NotificationCenter.default.post(name: .folioPreferencesDidChange, object: nil)
                }

                Toggle(FolioL10n.text("自动换行 (Soft Wrap)", "Soft Wrap"), isOn: $autoWrapLines)
                    .onChange(of: autoWrapLines) { _, newValue in
                        AppPreferences.shared.autoWrapLines = newValue
                        NotificationCenter.default.post(name: .folioPreferencesDidChange, object: nil)
                    }
            }

            Section(FolioL10n.text("文件与备份", "File & Backup")) {
                Toggle(FolioL10n.text("保存前自动创建 .bak 备份副本", "Auto-create .bak backup before saving"), isOn: $autoBackup)
                    .onChange(of: autoBackup) { _, newValue in
                        AppPreferences.shared.autoBackup = newValue
                    }
            }

            Section(FolioL10n.text("安全与隔离", "Security & Isolation")) {
                Toggle(FolioL10n.text("打开陌生 HTML 时自动安全检查并在发现风险时弹窗", "Automatically scan unfamiliar HTML and alert on security risks"), isOn: $autoScanUnknownHTML)
                    .onChange(of: autoScanUnknownHTML) { _, newValue in
                        AppPreferences.shared.autoScanUnknownHTML = newValue
                    }

                Text(FolioL10n.text("关闭后将以信任模式打开文件；原生应用桥接始终受独立沙箱保护。", "When disabled, files open in trusted mode. Native application bridge is always sandboxed."))
                    .font(.caption)
                    .foregroundStyle(.secondary)

                HStack {
                    Text(FolioL10n.text("已记住的文件安全决策：\(trustedDocumentCount) 条", "Remembered file security decisions: \(trustedDocumentCount)"))
                    Spacer()
                    Button(FolioL10n.text("清除记录", "Clear Records")) {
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
            appLanguage = AppPreferences.shared.appLanguage
            autoScanUnknownHTML = AppPreferences.shared.autoScanUnknownHTML
            showDesignOverlay = AppPreferences.shared.showDesignOverlay
            trustedDocumentCount = DocumentTrustStore.shared.count()
        }
        .onReceive(NotificationCenter.default.publisher(for: .folioPreferencesDidChange)) { _ in
            let latest = AppPreferences.shared.showDesignOverlay
            if showDesignOverlay != latest {
                showDesignOverlay = latest
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .folioLanguageDidChange)) { _ in
            languageRevision &+= 1
        }
    }

    private func relaunchApplication() {
        let targetLanguage = appLanguage
        AppPreferences.shared.appLanguage = targetLanguage
        AppPreferences.shared.syncAppleLanguages(for: targetLanguage)
        _ = CFPreferencesAppSynchronize(kCFPreferencesCurrentApplication)

        let bundleURL = Bundle.main.bundleURL
        guard bundleURL.pathExtension == "app" else { return }
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        config.arguments = targetLanguage.relaunchArguments
        NSWorkspace.shared.openApplication(at: bundleURL, configuration: config) { _, error in
            guard error == nil else { return }
            DispatchQueue.main.async {
                NSApp.terminate(nil)
            }
        }
    }
}
