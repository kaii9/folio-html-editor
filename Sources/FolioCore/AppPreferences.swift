import Foundation

public final class AppPreferences: Sendable {
    public static let shared = AppPreferences()

    public enum ImageInsertMode: String, CaseIterable, Codable, Sendable {
        case base64 = "base64"
        case relativeAssets = "relativeAssets"
    }

    public enum WindowOpenMode: String, CaseIterable, Codable, Sendable {
        case tabbedSingleWindow = "tabbed"
        case separateWindows = "separate"
        case hybrid = "hybrid"
    }

    public enum ViewMode: String, CaseIterable, Codable, Sendable {
        case read = "read"
        case edit = "edit"
        case design = "design"
        case split = "split"
        case source = "source"

        /// 兼容旧版本存储值（"visual" -> .edit），未知或空值回退为 .read
        public static func fromStoredValue(_ raw: String?) -> ViewMode {
            guard let raw else { return .read }
            if raw == "visual" { return .edit }
            return ViewMode(rawValue: raw) ?? .read
        }

        /// 是否需要 WebView 处于可编辑 DOM 模式（冻结脚本、允许 contenteditable）
        public var isEditableWebView: Bool {
            switch self {
            case .edit, .design, .split: return true
            case .read, .source: return false
            }
        }
    }

    private enum Keys {
        static let appLanguage = "Folio_AppLanguage"
        static let imageInsertMode = "Folio_ImageInsertMode"
        static let defaultViewMode = "Folio_DefaultViewMode"
        static let sourceFontSize = "Folio_SourceFontSize"
        static let autoWrapLines = "Folio_AutoWrapLines"
        static let autoBackup = "Folio_AutoBackup"
        static let windowOpenMode = "Folio_WindowOpenMode"
        static let autoScanUnknownHTML = "Folio_AutoScanUnknownHTML"
        static let showDesignOverlay = "Folio_ShowDesignOverlay"
    }

    public var appLanguage: AppLanguage {
        get {
            guard let raw = UserDefaults.standard.string(forKey: Keys.appLanguage) else {
                return .system
            }
            return AppLanguage(rawValue: raw) ?? .system
        }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: Keys.appLanguage)
            _ = CFPreferencesAppSynchronize(kCFPreferencesCurrentApplication)
        }
    }

    /// 同步 macOS 进程级语言覆盖键 "AppleLanguages"（仅应在用户显式修改应用内语言时调用）
    public func syncAppleLanguages(for language: AppLanguage, defaults: UserDefaults = .standard) {
        if let override = language.appleLanguagesOverride {
            defaults.set(override, forKey: "AppleLanguages")
        } else {
            defaults.removeObject(forKey: "AppleLanguages")
        }
        if defaults === UserDefaults.standard {
            _ = CFPreferencesAppSynchronize(kCFPreferencesCurrentApplication)
        }
    }

    public var imageInsertMode: ImageInsertMode {
        get {
            let val = UserDefaults.standard.string(forKey: Keys.imageInsertMode) ?? ImageInsertMode.base64.rawValue
            return ImageInsertMode(rawValue: val) ?? .base64
        }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: Keys.imageInsertMode)
        }
    }

    public var defaultViewMode: ViewMode {
        get {
            ViewMode.fromStoredValue(UserDefaults.standard.string(forKey: Keys.defaultViewMode))
        }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: Keys.defaultViewMode)
        }
    }

    public var sourceFontSize: Double {
        get {
            let val = UserDefaults.standard.double(forKey: Keys.sourceFontSize)
            return val > 0 ? val : 14.0
        }
        set {
            UserDefaults.standard.set(newValue, forKey: Keys.sourceFontSize)
        }
    }

    public var autoWrapLines: Bool {
        get {
            if UserDefaults.standard.object(forKey: Keys.autoWrapLines) == nil {
                return true
            }
            return UserDefaults.standard.bool(forKey: Keys.autoWrapLines)
        }
        set {
            UserDefaults.standard.set(newValue, forKey: Keys.autoWrapLines)
        }
    }

    public var autoBackup: Bool {
        get {
            return UserDefaults.standard.bool(forKey: Keys.autoBackup)
        }
        set {
            UserDefaults.standard.set(newValue, forKey: Keys.autoBackup)
        }
    }

    public var windowOpenMode: WindowOpenMode {
        get {
            guard let val = UserDefaults.standard.string(forKey: Keys.windowOpenMode) else {
                return .hybrid
            }
            return WindowOpenMode(rawValue: val) ?? .hybrid
        }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: Keys.windowOpenMode)
        }
    }

    public var autoScanUnknownHTML: Bool {
        get {
            if UserDefaults.standard.object(forKey: Keys.autoScanUnknownHTML) == nil {
                return true
            }
            return UserDefaults.standard.bool(forKey: Keys.autoScanUnknownHTML)
        }
        set {
            UserDefaults.standard.set(newValue, forKey: Keys.autoScanUnknownHTML)
        }
    }

    public var showDesignOverlay: Bool {
        get { UserDefaults.standard.bool(forKey: Keys.showDesignOverlay) }
        set { UserDefaults.standard.set(newValue, forKey: Keys.showDesignOverlay) }
    }
}

public extension Notification.Name {
    static let folioPreferencesDidChange = Notification.Name("FolioPreferencesDidChange")
    static let folioLanguageDidChange = Notification.Name("FolioLanguageDidChange")
}

