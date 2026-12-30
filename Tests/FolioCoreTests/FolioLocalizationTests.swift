import Foundation
import Testing
@testable import FolioCore

@Suite(.serialized) struct FolioLocalizationTests {

    @Test func testSystemLanguageResolution() {
        #expect(AppLanguage.resolveSystemLanguage(preferredLanguages: ["zh-Hans-CN", "en-US"]) == .simplifiedChinese)
        #expect(AppLanguage.resolveSystemLanguage(preferredLanguages: ["zh-Hant-TW"]) == .simplifiedChinese)
        #expect(AppLanguage.resolveSystemLanguage(preferredLanguages: ["en-US", "zh-Hans"]) == .english)
        #expect(AppLanguage.resolveSystemLanguage(preferredLanguages: ["ja-JP", "fr-FR"]) == .english)
        #expect(AppLanguage.resolveSystemLanguage(preferredLanguages: []) == .english)
    }

    @Test func testWithLanguageSwitchesCoreStringsCleanly() {
        let statsIdentical = HTMLDiffStats(addedLines: 0, removedLines: 0, unchangedLines: 5, hunkCount: 0)
        let statsDiffSingle = HTMLDiffStats(addedLines: 2, removedLines: 1, unchangedLines: 3, hunkCount: 1)
        let statsDiffMulti = HTMLDiffStats(addedLines: 5, removedLines: 3, unchangedLines: 10, hunkCount: 2)

        FolioL10n.withLanguage(.simplifiedChinese) {
            #expect(FolioL10n.currentLanguage == .simplifiedChinese)
            #expect(FolioL10n.isChinese == true)
            #expect(FolioL10n.languageCode == "zh-Hans")

            // WorkspaceLayoutMode
            #expect(WorkspaceLayoutMode.source.title == "源码")
            #expect(WorkspaceLayoutMode.split.title == "分屏")
            #expect(WorkspaceLayoutMode.read.title == "阅读")

            // DocumentSecurityPolicy
            #expect(DocumentSecurityPolicy.isolated.title == "安全隔离")
            #expect(DocumentSecurityPolicy.scriptsOnly.title == "仅放行本地脚本")
            #expect(DocumentSecurityPolicy.trusted.title == "信任此文件")

            // VersionSnapshotKind
            #expect(VersionSnapshotKind.initial.displayTitle == "初始基准")
            #expect(VersionSnapshotKind.autoSave.displayTitle == "自动保存")
            #expect(VersionSnapshotKind.manual.displayTitle == "手动快照")
            #expect(VersionSnapshotKind.preRestore.displayTitle == "回滚前备份")

            // HTMLDiffStats
            #expect(statsIdentical.summaryText == "内容完全一致")
            #expect(statsDiffSingle.summaryText == "+2 -1（1 处变更）")
            #expect(statsDiffMulti.summaryText == "+5 -3（2 处变更）")

            // SecurityRiskSeverity
            #expect(SecurityRiskSeverity.low.displayTitle == "低风险")
            #expect(SecurityRiskSeverity.medium.displayTitle == "中风险")
            #expect(SecurityRiskSeverity.high.displayTitle == "高风险")

            // FileRenameError
            #expect(FileRenameError.emptyName.errorDescription == "文件名不能为空")
            #expect(FileRenameError.invalidCharacters.errorDescription == "文件名不能包含 /、\\、: 或换行符")
            #expect(FileRenameError.sameName.errorDescription == "新文件名与当前名称相同")
            #expect(FileRenameError.alreadyExists("doc.html").errorDescription == "同目录下已存在同名文件：doc.html")

            // AppLanguage
            #expect(AppLanguage.system.displayName == "跟随系统")
            #expect(AppLanguage.english.displayName == "English")
            #expect(AppLanguage.simplifiedChinese.displayName == "简体中文")
        }

        FolioL10n.withLanguage(.english) {
            #expect(FolioL10n.currentLanguage == .english)
            #expect(FolioL10n.isChinese == false)
            #expect(FolioL10n.languageCode == "en")

            // WorkspaceLayoutMode
            #expect(WorkspaceLayoutMode.source.title == "Source")
            #expect(WorkspaceLayoutMode.split.title == "Split")
            #expect(WorkspaceLayoutMode.read.title == "Read")

            // DocumentSecurityPolicy
            #expect(DocumentSecurityPolicy.isolated.title == "Isolated")
            #expect(DocumentSecurityPolicy.scriptsOnly.title == "Scripts Only")
            #expect(DocumentSecurityPolicy.trusted.title == "Trust Document")

            // VersionSnapshotKind
            #expect(VersionSnapshotKind.initial.displayTitle == "Baseline")
            #expect(VersionSnapshotKind.autoSave.displayTitle == "Auto-Save")
            #expect(VersionSnapshotKind.manual.displayTitle == "Manual Snapshot")
            #expect(VersionSnapshotKind.preRestore.displayTitle == "Pre-Restore Backup")

            // HTMLDiffStats
            #expect(statsIdentical.summaryText == "No changes")
            #expect(statsDiffSingle.summaryText == "+2 -1 (1 change)")
            #expect(statsDiffMulti.summaryText == "+5 -3 (2 changes)")

            // SecurityRiskSeverity
            #expect(SecurityRiskSeverity.low.displayTitle == "Low Risk")
            #expect(SecurityRiskSeverity.medium.displayTitle == "Medium Risk")
            #expect(SecurityRiskSeverity.high.displayTitle == "High Risk")

            // FileRenameError
            #expect(FileRenameError.emptyName.errorDescription == "Filename cannot be empty")
            #expect(FileRenameError.invalidCharacters.errorDescription == "Filename cannot contain /, \\, : or newlines")
            #expect(FileRenameError.sameName.errorDescription == "New filename is the same as current name")
            #expect(FileRenameError.alreadyExists("doc.html").errorDescription == "A file with the same name already exists in this folder: doc.html")

            // AppLanguage
            #expect(AppLanguage.system.displayName == "Follow System")
            #expect(AppLanguage.english.displayName == "English")
            #expect(AppLanguage.simplifiedChinese.displayName == "简体中文")
        }
    }

    @Test func testAppLanguagePreferenceDefaultAndPersistence() {
        let original = AppPreferences.shared.appLanguage
        defer {
            AppPreferences.shared.appLanguage = original
        }

        UserDefaults.standard.removeObject(forKey: "Folio_AppLanguage")
        #expect(AppPreferences.shared.appLanguage == .system)

        AppPreferences.shared.appLanguage = .simplifiedChinese
        #expect(AppPreferences.shared.appLanguage == .simplifiedChinese)
        #expect(UserDefaults.standard.string(forKey: "Folio_AppLanguage") == "zh-Hans")

        AppPreferences.shared.appLanguage = .english
        #expect(AppPreferences.shared.appLanguage == .english)
        #expect(UserDefaults.standard.string(forKey: "Folio_AppLanguage") == "en")

        AppPreferences.shared.appLanguage = .system
        #expect(AppPreferences.shared.appLanguage == .system)
    }

    @Test func testAppleLanguagesOverrideAndSync() throws {
        #expect(AppLanguage.english.appleLanguagesOverride == ["en"])
        #expect(AppLanguage.simplifiedChinese.appleLanguagesOverride == ["zh-Hans"])
        #expect(AppLanguage.system.appleLanguagesOverride == nil)

        let suiteName = "com.folio.tests.appleLanguages.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer {
            defaults.removePersistentDomain(forName: suiteName)
        }

        AppPreferences.shared.syncAppleLanguages(for: .english, defaults: defaults)
        #expect(defaults.stringArray(forKey: "AppleLanguages") == ["en"])
        #expect((defaults.persistentDomain(forName: suiteName)?["AppleLanguages"] as? [String]) == ["en"])

        AppPreferences.shared.syncAppleLanguages(for: .simplifiedChinese, defaults: defaults)
        #expect(defaults.stringArray(forKey: "AppleLanguages") == ["zh-Hans"])
        #expect((defaults.persistentDomain(forName: suiteName)?["AppleLanguages"] as? [String]) == ["zh-Hans"])

        AppPreferences.shared.syncAppleLanguages(for: .system, defaults: defaults)
        #expect(defaults.persistentDomain(forName: suiteName)?["AppleLanguages"] == nil)
    }

    @Test func testRelaunchArguments() {
        #expect(AppLanguage.system.relaunchArguments == [])
        #expect(AppLanguage.english.relaunchArguments == ["-AppleLanguages", "(en)", "-Folio_AppLanguage", "en"])
        #expect(AppLanguage.simplifiedChinese.relaunchArguments == ["-AppleLanguages", "(zh-Hans)", "-Folio_AppLanguage", "zh-Hans"])
    }
}
