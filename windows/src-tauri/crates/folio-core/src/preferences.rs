use crate::localization::{AppLanguage, FolioL10n};
use serde::{Deserialize, Serialize};
use serde_json::Value;
use std::path::{Path, PathBuf};
use std::sync::Mutex;
use uuid::Uuid;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum ImageInsertMode {
    #[serde(rename = "base64")]
    Base64,
    #[serde(rename = "relativeAssets")]
    RelativeAssets,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum WindowOpenMode {
    #[serde(rename = "tabbed")]
    TabbedSingleWindow,
    #[serde(rename = "separate")]
    SeparateWindows,
    #[serde(rename = "hybrid")]
    Hybrid,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum ViewMode {
    #[serde(rename = "read")]
    Read,
    #[serde(rename = "edit")]
    Edit,
    #[serde(rename = "design")]
    Design,
    #[serde(rename = "split")]
    Split,
    #[serde(rename = "source")]
    Source,
}

impl ViewMode {
    /// 兼容旧版本存储值（"visual" -> Edit），未知或空值回退为 Read
    pub fn from_stored_value(raw: Option<&str>) -> Self {
        match raw {
            None => Self::Read,
            Some("visual") | Some("edit") => Self::Edit,
            Some("read") => Self::Read,
            Some("design") => Self::Design,
            Some("split") => Self::Split,
            Some("source") => Self::Source,
            Some(_) => Self::Read,
        }
    }

    /// 是否需要 WebView 处于可编辑 DOM 模式（冻结脚本、允许 contenteditable）
    pub fn is_editable_web_view(&self) -> bool {
        matches!(self, Self::Edit | Self::Design | Self::Split)
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AppPreferencesData {
    pub app_language: AppLanguage,
    pub image_insert_mode: ImageInsertMode,
    pub default_view_mode: ViewMode,
    pub source_font_size: f64,
    pub auto_wrap_lines: bool,
    pub auto_backup: bool,
    pub window_open_mode: WindowOpenMode,
    pub auto_scan_unknown_html: bool,
    #[serde(default)]
    pub show_design_overlay: bool,
}

impl Default for AppPreferencesData {
    fn default() -> Self {
        Self {
            app_language: AppLanguage::System,
            image_insert_mode: ImageInsertMode::Base64,
            default_view_mode: ViewMode::Read,
            source_font_size: 14.0,
            auto_wrap_lines: true,
            auto_backup: false,
            window_open_mode: WindowOpenMode::Hybrid,
            auto_scan_unknown_html: true,
            show_design_overlay: false,
        }
    }
}

impl AppPreferencesData {
    /// 容错反序列化：JSON 损坏则返回默认值；单个字段解析失败时仅该字段回退默认值
    pub fn from_json_str(raw: &str) -> Self {
        let mut prefs = Self::default();
        let Ok(Value::Object(map)) = serde_json::from_str::<Value>(raw) else {
            return prefs;
        };

        if let Some(val) = map.get("appLanguage") {
            if let Ok(lang) = serde_json::from_value::<AppLanguage>(val.clone()) {
                prefs.app_language = lang;
            }
        }

        if let Some(val) = map.get("imageInsertMode") {
            if let Ok(mode) = serde_json::from_value::<ImageInsertMode>(val.clone()) {
                prefs.image_insert_mode = mode;
            }
        }

        if let Some(val) = map.get("defaultViewMode") {
            if let Some(s) = val.as_str() {
                prefs.default_view_mode = ViewMode::from_stored_value(Some(s));
            }
        }

        if let Some(val) = map.get("sourceFontSize") {
            if let Some(size) = val.as_f64() {
                if size.is_finite() && size > 0.0 {
                    prefs.source_font_size = size;
                }
            }
        }

        if let Some(val) = map.get("autoWrapLines") {
            if let Some(b) = val.as_bool() {
                prefs.auto_wrap_lines = b;
            }
        }

        if let Some(val) = map.get("autoBackup") {
            if let Some(b) = val.as_bool() {
                prefs.auto_backup = b;
            }
        }

        if let Some(val) = map.get("windowOpenMode") {
            if let Ok(mode) = serde_json::from_value::<WindowOpenMode>(val.clone()) {
                prefs.window_open_mode = mode;
            }
        }

        if let Some(val) = map
            .get("autoScanUnknownHtml")
            .or_else(|| map.get("autoScanUnknownHTML"))
        {
            if let Some(b) = val.as_bool() {
                prefs.auto_scan_unknown_html = b;
            }
        }

        if let Some(val) = map.get("showDesignOverlay") {
            if let Some(b) = val.as_bool() {
                prefs.show_design_overlay = b;
            }
        }

        prefs
    }

    fn sanitized_font_size(size: f64) -> f64 {
        if size.is_finite() && size > 0.0 {
            size
        } else {
            14.0
        }
    }
}

pub struct AppPreferencesStore {
    file_path: PathBuf,
    cache: Mutex<AppPreferencesData>,
}

impl AppPreferencesStore {
    pub fn default_path() -> PathBuf {
        dirs::config_dir()
            .unwrap_or_else(std::env::temp_dir)
            .join("Folio")
            .join("preferences.json")
    }

    pub fn default_store() -> Self {
        Self::new(Self::default_path())
    }

    pub fn new(file_path: PathBuf) -> Self {
        let initial = Self::read_from_path(&file_path);
        Self {
            file_path,
            cache: Mutex::new(initial),
        }
    }

    pub fn file_path(&self) -> &Path {
        &self.file_path
    }

    pub fn snapshot(&self) -> AppPreferencesData {
        let guard = self.cache.lock().unwrap_or_else(|e| e.into_inner());
        let mut data = guard.clone();
        data.source_font_size = AppPreferencesData::sanitized_font_size(data.source_font_size);
        data
    }

    pub fn set_all(&self, mut data: AppPreferencesData) {
        data.source_font_size = AppPreferencesData::sanitized_font_size(data.source_font_size);
        let lang = data.app_language;
        {
            let mut guard = self.cache.lock().unwrap_or_else(|e| e.into_inner());
            *guard = data.clone();
            let _ = Self::write_to_path(&self.file_path, &guard);
        }
        FolioL10n::set_default_language(lang);
    }

    pub fn reload_from_disk(&self) -> AppPreferencesData {
        let loaded = Self::read_from_path(&self.file_path);
        let lang = loaded.app_language;
        {
            let mut guard = self.cache.lock().unwrap_or_else(|e| e.into_inner());
            *guard = loaded.clone();
        }
        FolioL10n::set_default_language(lang);
        loaded
    }

    pub fn sync_language_to_l10n(&self) {
        let lang = self.app_language();
        FolioL10n::set_default_language(lang);
    }

    pub fn app_language(&self) -> AppLanguage {
        let guard = self.cache.lock().unwrap_or_else(|e| e.into_inner());
        guard.app_language
    }

    pub fn set_app_language(&self, value: AppLanguage) {
        {
            let mut guard = self.cache.lock().unwrap_or_else(|e| e.into_inner());
            guard.app_language = value;
            let _ = Self::write_to_path(&self.file_path, &guard);
        }
        FolioL10n::set_default_language(value);
    }

    pub fn image_insert_mode(&self) -> ImageInsertMode {
        let guard = self.cache.lock().unwrap_or_else(|e| e.into_inner());
        guard.image_insert_mode
    }

    pub fn set_image_insert_mode(&self, value: ImageInsertMode) {
        let mut guard = self.cache.lock().unwrap_or_else(|e| e.into_inner());
        guard.image_insert_mode = value;
        let _ = Self::write_to_path(&self.file_path, &guard);
    }

    pub fn default_view_mode(&self) -> ViewMode {
        let guard = self.cache.lock().unwrap_or_else(|e| e.into_inner());
        guard.default_view_mode
    }

    pub fn set_default_view_mode(&self, value: ViewMode) {
        let mut guard = self.cache.lock().unwrap_or_else(|e| e.into_inner());
        guard.default_view_mode = value;
        let _ = Self::write_to_path(&self.file_path, &guard);
    }

    pub fn source_font_size(&self) -> f64 {
        let guard = self.cache.lock().unwrap_or_else(|e| e.into_inner());
        AppPreferencesData::sanitized_font_size(guard.source_font_size)
    }

    pub fn set_source_font_size(&self, value: f64) {
        let sanitized = AppPreferencesData::sanitized_font_size(value);
        let mut guard = self.cache.lock().unwrap_or_else(|e| e.into_inner());
        guard.source_font_size = sanitized;
        let _ = Self::write_to_path(&self.file_path, &guard);
    }

    pub fn auto_wrap_lines(&self) -> bool {
        let guard = self.cache.lock().unwrap_or_else(|e| e.into_inner());
        guard.auto_wrap_lines
    }

    pub fn set_auto_wrap_lines(&self, value: bool) {
        let mut guard = self.cache.lock().unwrap_or_else(|e| e.into_inner());
        guard.auto_wrap_lines = value;
        let _ = Self::write_to_path(&self.file_path, &guard);
    }

    pub fn auto_backup(&self) -> bool {
        let guard = self.cache.lock().unwrap_or_else(|e| e.into_inner());
        guard.auto_backup
    }

    pub fn set_auto_backup(&self, value: bool) {
        let mut guard = self.cache.lock().unwrap_or_else(|e| e.into_inner());
        guard.auto_backup = value;
        let _ = Self::write_to_path(&self.file_path, &guard);
    }

    pub fn window_open_mode(&self) -> WindowOpenMode {
        let guard = self.cache.lock().unwrap_or_else(|e| e.into_inner());
        guard.window_open_mode
    }

    pub fn set_window_open_mode(&self, value: WindowOpenMode) {
        let mut guard = self.cache.lock().unwrap_or_else(|e| e.into_inner());
        guard.window_open_mode = value;
        let _ = Self::write_to_path(&self.file_path, &guard);
    }

    pub fn auto_scan_unknown_html(&self) -> bool {
        let guard = self.cache.lock().unwrap_or_else(|e| e.into_inner());
        guard.auto_scan_unknown_html
    }

    pub fn set_auto_scan_unknown_html(&self, value: bool) {
        let mut guard = self.cache.lock().unwrap_or_else(|e| e.into_inner());
        guard.auto_scan_unknown_html = value;
        let _ = Self::write_to_path(&self.file_path, &guard);
    }

    pub fn show_design_overlay(&self) -> bool {
        let guard = self.cache.lock().unwrap_or_else(|e| e.into_inner());
        guard.show_design_overlay
    }

    pub fn set_show_design_overlay(&self, value: bool) {
        let mut guard = self.cache.lock().unwrap_or_else(|e| e.into_inner());
        guard.show_design_overlay = value;
        let _ = Self::write_to_path(&self.file_path, &guard);
    }

    fn read_from_path(path: &Path) -> AppPreferencesData {
        match std::fs::read_to_string(path) {
            Ok(raw) => AppPreferencesData::from_json_str(&raw),
            Err(_) => AppPreferencesData::default(),
        }
    }

    fn write_to_path(target: &Path, data: &AppPreferencesData) -> std::io::Result<()> {
        if let Some(parent) = target.parent() {
            if !parent.as_os_str().is_empty() {
                std::fs::create_dir_all(parent)?;
            }
        }
        let json = serde_json::to_vec_pretty(data).map_err(std::io::Error::other)?;
        let file_name = target
            .file_name()
            .and_then(|n| n.to_str())
            .unwrap_or("preferences.json");
        let tmp_name = format!(".{file_name}.tmp.{}", Uuid::new_v4());
        let tmp_path = match target.parent() {
            Some(parent) if !parent.as_os_str().is_empty() => parent.join(tmp_name),
            _ => PathBuf::from(tmp_name),
        };
        if let Err(err) = std::fs::write(&tmp_path, &json) {
            let _ = std::fs::remove_file(&tmp_path);
            return Err(err);
        }
        if let Err(err) = std::fs::rename(&tmp_path, target) {
            let _ = std::fs::remove_file(&tmp_path);
            return Err(err);
        }
        Ok(())
    }
}

#[cfg(test)]
mod tests {
    use super::{
        AppPreferencesData, AppPreferencesStore, ImageInsertMode, ViewMode, WindowOpenMode,
    };
    use crate::localization::GLOBAL_L10N_TEST_LOCK;
    use crate::localization::{AppLanguage, FolioL10n};
    use std::path::PathBuf;
    use uuid::Uuid;

    struct DefaultLangResetGuard;

    impl Drop for DefaultLangResetGuard {
        fn drop(&mut self) {
            FolioL10n::set_override_language(None);
            FolioL10n::set_default_language(AppLanguage::System);
        }
    }

    fn temp_prefs_path() -> (PathBuf, PathBuf) {
        let dir = std::env::temp_dir().join(format!("FolioPrefsTest_{}", Uuid::new_v4()));
        let file = dir.join("preferences.json");
        (dir, file)
    }

    #[test]
    fn test_view_mode_default_and_legacy_migration() {
        assert_eq!(ViewMode::from_stored_value(None), ViewMode::Read);
        assert_eq!(ViewMode::from_stored_value(Some("visual")), ViewMode::Edit);
        assert_eq!(ViewMode::from_stored_value(Some("design")), ViewMode::Design);
        assert_eq!(ViewMode::from_stored_value(Some("split")), ViewMode::Split);
        assert_eq!(ViewMode::from_stored_value(Some("source")), ViewMode::Source);
        assert_eq!(
            ViewMode::from_stored_value(Some("unknown_value")),
            ViewMode::Read
        );
    }

    #[test]
    fn test_view_mode_editable_web_view_flag() {
        assert!(!ViewMode::Read.is_editable_web_view());
        assert!(!ViewMode::Source.is_editable_web_view());
        assert!(ViewMode::Edit.is_editable_web_view());
        assert!(ViewMode::Design.is_editable_web_view());
        assert!(ViewMode::Split.is_editable_web_view());
    }

    #[test]
    fn test_window_open_mode_default_persistence_and_corrupt_tolerance() {
        let _lock = GLOBAL_L10N_TEST_LOCK.lock().unwrap_or_else(|e| e.into_inner());
        let _reset = DefaultLangResetGuard;
        let (dir, path) = temp_prefs_path();

        {
            let store = AppPreferencesStore::new(path.clone());
            assert_eq!(store.file_path(), path.as_path());
            assert_eq!(store.window_open_mode(), WindowOpenMode::Hybrid);
            assert_eq!(store.default_view_mode(), ViewMode::Read);
            assert_eq!(store.source_font_size(), 14.0);
            assert!(store.auto_wrap_lines());
            assert!(!store.auto_backup());
            assert!(store.auto_scan_unknown_html());
            assert_eq!(store.image_insert_mode(), ImageInsertMode::Base64);
            assert_eq!(store.app_language(), AppLanguage::System);
            // Unmodified new() should not force disk creation
            assert!(!path.exists());

            store.set_window_open_mode(WindowOpenMode::TabbedSingleWindow);
            assert_eq!(store.window_open_mode(), WindowOpenMode::TabbedSingleWindow);
            let raw_tabbed = std::fs::read_to_string(&path).expect("read written json");
            assert!(raw_tabbed.contains(r#""windowOpenMode": "tabbed""#));

            store.set_window_open_mode(WindowOpenMode::SeparateWindows);
            assert_eq!(store.window_open_mode(), WindowOpenMode::SeparateWindows);
            let raw_separate = std::fs::read_to_string(&path).expect("read written json");
            assert!(raw_separate.contains(r#""windowOpenMode": "separate""#));

            store.set_image_insert_mode(ImageInsertMode::RelativeAssets);
            store.set_auto_wrap_lines(false);
            store.set_auto_backup(true);
            store.set_source_font_size(16.5);
            store.set_auto_scan_unknown_html(false);
            store.set_app_language(AppLanguage::SimplifiedChinese);
            assert_eq!(FolioL10n::default_language(), AppLanguage::SimplifiedChinese);
            assert_eq!(FolioL10n::current_language(), AppLanguage::SimplifiedChinese);
        }

        // Write JSON with unknown windowOpenMode, legacy "visual" defaultViewMode, and invalid fontSize
        let partial_corrupt_json = r#"{
            "appLanguage": "en",
            "imageInsertMode": "relativeAssets",
            "defaultViewMode": "visual",
            "sourceFontSize": -10,
            "autoWrapLines": false,
            "autoBackup": true,
            "windowOpenMode": "non_existent_mode",
            "autoScanUnknownHtml": false
        }"#;
        std::fs::write(&path, partial_corrupt_json).expect("write partial corrupt json");

        let reloaded_store = AppPreferencesStore::new(path.clone());
        let snap = reloaded_store.reload_from_disk();
        assert_eq!(snap.window_open_mode, WindowOpenMode::Hybrid);
        assert_eq!(snap.default_view_mode, ViewMode::Edit);
        assert_eq!(snap.source_font_size, 14.0);
        assert_eq!(snap.image_insert_mode, ImageInsertMode::RelativeAssets);
        assert!(!snap.auto_wrap_lines);
        assert!(snap.auto_backup);
        assert!(!snap.auto_scan_unknown_html);
        assert_eq!(snap.app_language, AppLanguage::English);
        assert_eq!(FolioL10n::default_language(), AppLanguage::English);
        assert_eq!(FolioL10n::current_language(), AppLanguage::English);

        // Zero font size via setter or set_all falls back to 14.0
        reloaded_store.set_source_font_size(0.0);
        assert_eq!(reloaded_store.source_font_size(), 14.0);
        reloaded_store.set_source_font_size(f64::NAN);
        assert_eq!(reloaded_store.source_font_size(), 14.0);

        let mut custom = AppPreferencesData::default();
        custom.app_language = AppLanguage::SimplifiedChinese;
        custom.source_font_size = -1.0;
        custom.default_view_mode = ViewMode::Split;
        reloaded_store.set_all(custom);
        assert_eq!(reloaded_store.snapshot().source_font_size, 14.0);
        assert_eq!(reloaded_store.default_view_mode(), ViewMode::Split);
        assert_eq!(FolioL10n::current_language(), AppLanguage::SimplifiedChinese);

        // Completely corrupt JSON falls back to all defaults
        assert_eq!(
            AppPreferencesData::from_json_str("{not valid json"),
            AppPreferencesData::default()
        );
        assert_eq!(
            AppPreferencesData::from_json_str(r#"{"sourceFontSize": null}"#).source_font_size,
            14.0
        );

        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn test_show_design_overlay_default_and_persistence() {
        let _lock = GLOBAL_L10N_TEST_LOCK.lock().unwrap_or_else(|e| e.into_inner());
        let _reset = DefaultLangResetGuard;
        let (dir, path) = temp_prefs_path();
        {
            let store = AppPreferencesStore::new(path.clone());
            assert!(!store.show_design_overlay());
            assert!(!store.snapshot().show_design_overlay);

            store.set_show_design_overlay(true);
            assert!(store.show_design_overlay());
            assert!(store.snapshot().show_design_overlay);

            let raw = std::fs::read_to_string(&path).expect("read written json");
            assert!(raw.contains(r#""showDesignOverlay": true"#));
        }

        // Disk reload keeps true
        {
            let reloaded = AppPreferencesStore::new(path.clone());
            assert!(reloaded.show_design_overlay());
            assert!(reloaded.snapshot().show_design_overlay);
        }

        // Corrupt non-bool value falls back to false
        let corrupt_json = r#"{
            "showDesignOverlay": "yes"
        }"#;
        std::fs::write(&path, corrupt_json).expect("write corrupt json");
        {
            let reloaded = AppPreferencesStore::new(path.clone());
            let snap = reloaded.reload_from_disk();
            assert!(!snap.show_design_overlay);
            assert!(!reloaded.show_design_overlay());
        }

        // set_all persistence
        {
            let store = AppPreferencesStore::new(path.clone());
            let mut data = store.snapshot();
            data.show_design_overlay = true;
            store.set_all(data);
            assert!(store.show_design_overlay());

            let raw = std::fs::read_to_string(&path).expect("read written json");
            assert!(raw.contains(r#""showDesignOverlay": true"#));

            let disk_snap = store.reload_from_disk();
            assert!(disk_snap.show_design_overlay);
        }

        let _ = std::fs::remove_dir_all(&dir);
    }
}
