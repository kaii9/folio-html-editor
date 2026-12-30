import Foundation

public enum AppLanguage: String, CaseIterable, Codable, Equatable, Sendable, Identifiable {
    case system = "system"
    case english = "en"
    case simplifiedChinese = "zh-Hans"

    public var id: String { rawValue }

    /// 根据系统偏好语言列表（默认 Locale.preferredLanguages）解析出实际界面语言：
    /// 首个匹配 zh* 返回 .simplifiedChinese，首个匹配 en* 返回 .english，其余语言兜底返回 .english
    public static func resolveSystemLanguage(preferredLanguages: [String] = Locale.preferredLanguages) -> AppLanguage {
        for raw in preferredLanguages {
            let lower = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if lower.hasPrefix("zh") {
                return .simplifiedChinese
            }
            if lower.hasPrefix("en") {
                return .english
            }
        }
        return .english
    }

    public func resolved(preferredLanguages: [String] = Locale.preferredLanguages) -> AppLanguage {
        switch self {
        case .system:
            return Self.resolveSystemLanguage(preferredLanguages: preferredLanguages)
        case .english, .simplifiedChinese:
            return self
        }
    }

    public var displayName: String {
        switch self {
        case .system:
            return FolioL10n.text("跟随系统", "Follow System")
        case .english:
            return "English"
        case .simplifiedChinese:
            return "简体中文"
        }
    }

    /// 写入 UserDefaults "AppleLanguages" 的覆盖值；.system 返回 nil（代表移除覆盖，恢复跟随系统）
    public var appleLanguagesOverride: [String]? {
        switch self {
        case .system:
            return nil
        case .english:
            return ["en"]
        case .simplifiedChinese:
            return ["zh-Hans"]
        }
    }

    /// 点击「立即重启」时传递给 NSWorkspace.OpenConfiguration.arguments 的启动参数，
    /// 确保新进程即使在 cfprefsd 延迟/拒绝落盘时也能立刻以目标语言启动（含系统 File/Window 菜单）。
    public var relaunchArguments: [String] {
        switch self {
        case .system:
            return []
        case .english:
            return ["-AppleLanguages", "(en)", "-Folio_AppLanguage", "en"]
        case .simplifiedChinese:
            return ["-AppleLanguages", "(zh-Hans)", "-Folio_AppLanguage", "zh-Hans"]
        }
    }
}

public enum FolioL10n {
    @TaskLocal public static var scopedLanguage: AppLanguage? = nil

    /// 进程启动时 macOS AppKit 实际使用的系统语言（用于判断是否需要重启以刷新系统注入菜单）
    public static let launchSystemLanguage: AppLanguage = AppLanguage.resolveSystemLanguage()

    private static let lock = NSLock()
    private static var _overrideLanguage: AppLanguage? = nil

    /// 供单元测试或预览隔离语言环境使用（传入 .system 等同 nil）
    public static var overrideLanguage: AppLanguage? {
        get {
            lock.lock()
            defer { lock.unlock() }
            return _overrideLanguage
        }
        set {
            lock.lock()
            defer { lock.unlock() }
            _overrideLanguage = (newValue == .system) ? nil : newValue
        }
    }

    public static var currentLanguage: AppLanguage {
        if let scoped = scopedLanguage {
            return scoped
        }
        if let override = overrideLanguage {
            return override
        }
        return AppPreferences.shared.appLanguage.resolved()
    }

    public static var isChinese: Bool {
        currentLanguage == .simplifiedChinese
    }

    /// 供 WKWebView / JS 运行时注入的规范化语言标识（"zh-Hans" 或 "en"）
    public static var languageCode: String {
        isChinese ? "zh-Hans" : "en"
    }

    public static func text(_ zh: String, _ en: String) -> String {
        isChinese ? zh : en
    }

    public static func withLanguage<T>(_ language: AppLanguage, _ body: () throws -> T) rethrows -> T {
        try $scopedLanguage.withValue(language.resolved()) {
            try body()
        }
    }

    public static func withLanguage<T>(_ language: AppLanguage, _ body: () async throws -> T) async rethrows -> T {
        try await $scopedLanguage.withValue(language.resolved()) {
            try await body()
        }
    }
}
