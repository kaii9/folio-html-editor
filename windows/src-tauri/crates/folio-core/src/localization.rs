use serde::{Deserialize, Serialize};
use std::cell::RefCell;
use std::sync::Mutex;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum AppLanguage {
    #[serde(rename = "system")]
    System,
    #[serde(rename = "en")]
    English,
    #[serde(rename = "zh-Hans")]
    SimplifiedChinese,
}

impl AppLanguage {
    pub fn id(&self) -> &'static str {
        match self {
            Self::System => "system",
            Self::English => "en",
            Self::SimplifiedChinese => "zh-Hans",
        }
    }

    pub fn all_cases() -> [AppLanguage; 3] {
        [Self::System, Self::English, Self::SimplifiedChinese]
    }

    /// 根据系统偏好语言列表解析出实际界面语言：
    /// 首个匹配 `zh*` 返回 `SimplifiedChinese`，首个匹配 `en*` 返回 `English`，其余兜底返回 `English`
    pub fn resolve_system_language(preferred_languages: &[&str]) -> AppLanguage {
        for raw in preferred_languages {
            let lower = raw.trim().to_ascii_lowercase();
            if lower.starts_with("zh") {
                return Self::SimplifiedChinese;
            }
            if lower.starts_with("en") {
                return Self::English;
            }
        }
        Self::English
    }

    /// 读取环境变量 `LC_ALL`/`LC_MESSAGES`/`LANG`（Windows 下若无则兜底返回 `vec!["en-US".into()]`）
    pub fn system_preferred_languages() -> Vec<String> {
        let mut langs = Vec::new();
        for key in ["LC_ALL", "LC_MESSAGES", "LANG"] {
            if let Ok(val) = std::env::var(key) {
                let trimmed = val.trim();
                if !trimmed.is_empty() {
                    langs.push(trimmed.to_string());
                }
            }
        }
        if langs.is_empty() {
            vec!["en-US".to_string()]
        } else {
            langs
        }
    }

    pub fn resolved(&self, preferred_languages: &[&str]) -> AppLanguage {
        match self {
            Self::System => Self::resolve_system_language(preferred_languages),
            Self::English | Self::SimplifiedChinese => *self,
        }
    }

    pub fn resolved_default(&self) -> AppLanguage {
        match self {
            Self::System => {
                let preferred = Self::system_preferred_languages();
                let refs: Vec<&str> = preferred.iter().map(String::as_str).collect();
                Self::resolve_system_language(&refs)
            }
            Self::English | Self::SimplifiedChinese => *self,
        }
    }

    pub fn display_name(&self) -> String {
        match self {
            Self::System => FolioL10n::text("跟随系统", "Follow System"),
            Self::English => "English".to_string(),
            Self::SimplifiedChinese => "简体中文".to_string(),
        }
    }
}

thread_local! {
    static SCOPED_LANGUAGES: RefCell<Vec<AppLanguage>> = const { RefCell::new(Vec::new()) };
}

static OVERRIDE_LANGUAGE: Mutex<Option<AppLanguage>> = Mutex::new(None);
static DEFAULT_LANGUAGE: Mutex<AppLanguage> = Mutex::new(AppLanguage::System);

struct ScopedLanguageGuard;

impl Drop for ScopedLanguageGuard {
    fn drop(&mut self) {
        SCOPED_LANGUAGES.with(|stack| {
            stack.borrow_mut().pop();
        });
    }
}

pub struct FolioL10n;

impl FolioL10n {
    /// 供单元测试或预览隔离语言环境使用（传入 `Some(AppLanguage::System)` 等同 `None`）
    pub fn set_override_language(lang: Option<AppLanguage>) {
        let normalized = match lang {
            Some(AppLanguage::System) | None => None,
            Some(other) => Some(other),
        };
        let mut guard = OVERRIDE_LANGUAGE.lock().unwrap_or_else(|e| e.into_inner());
        *guard = normalized;
    }

    pub fn override_language() -> Option<AppLanguage> {
        *OVERRIDE_LANGUAGE.lock().unwrap_or_else(|e| e.into_inner())
    }

    pub fn set_default_language(lang: AppLanguage) {
        let mut guard = DEFAULT_LANGUAGE.lock().unwrap_or_else(|e| e.into_inner());
        *guard = lang;
    }

    pub fn default_language() -> AppLanguage {
        *DEFAULT_LANGUAGE.lock().unwrap_or_else(|e| e.into_inner())
    }

    pub fn current_language() -> AppLanguage {
        if let Some(scoped) = SCOPED_LANGUAGES.with(|stack| stack.borrow().last().copied()) {
            return scoped;
        }
        if let Some(override_lang) = Self::override_language() {
            return override_lang;
        }
        Self::default_language().resolved_default()
    }

    pub fn is_chinese() -> bool {
        Self::current_language() == AppLanguage::SimplifiedChinese
    }

    /// 供 WebView / JS 运行时注入的规范化语言标识（`"zh-Hans"` 或 `"en"`）
    pub fn language_code() -> &'static str {
        if Self::is_chinese() {
            "zh-Hans"
        } else {
            "en"
        }
    }

    pub fn text(zh: &str, en: &str) -> String {
        if Self::is_chinese() {
            zh.to_string()
        } else {
            en.to_string()
        }
    }

    pub fn with_language<T>(language: AppLanguage, f: impl FnOnce() -> T) -> T {
        let resolved = language.resolved_default();
        SCOPED_LANGUAGES.with(|stack| {
            stack.borrow_mut().push(resolved);
        });
        let _guard = ScopedLanguageGuard;
        f()
    }
}

#[cfg(test)]
pub(crate) static GLOBAL_L10N_TEST_LOCK: std::sync::Mutex<()> = std::sync::Mutex::new(());

#[cfg(test)]
mod tests {
    use super::{AppLanguage, FolioL10n, GLOBAL_L10N_TEST_LOCK};
    use crate::diff_engine::HTMLDiffStats;
    use crate::file_helpers::FileRenameError;
    use crate::layout_math::WorkspaceLayoutMode;
    use crate::security_scanner::{DocumentSecurityPolicy, SecurityRiskSeverity};
    use crate::stores::VersionSnapshotKind;
    use std::panic::{catch_unwind, AssertUnwindSafe};

    struct OverrideResetGuard;

    impl Drop for OverrideResetGuard {
        fn drop(&mut self) {
            FolioL10n::set_override_language(None);
            FolioL10n::set_default_language(AppLanguage::System);
        }
    }

    #[test]
    fn test_system_language_resolution() {
        assert_eq!(
            AppLanguage::resolve_system_language(&["zh-Hans-CN", "en-US"]),
            AppLanguage::SimplifiedChinese
        );
        assert_eq!(
            AppLanguage::resolve_system_language(&["zh-Hant-TW"]),
            AppLanguage::SimplifiedChinese
        );
        assert_eq!(
            AppLanguage::resolve_system_language(&["en-US", "zh-Hans"]),
            AppLanguage::English
        );
        assert_eq!(
            AppLanguage::resolve_system_language(&["ja-JP", "fr-FR"]),
            AppLanguage::English
        );
        assert_eq!(
            AppLanguage::resolve_system_language(&[]),
            AppLanguage::English
        );
        assert_eq!(AppLanguage::System.id(), "system");
        assert_eq!(AppLanguage::English.id(), "en");
        assert_eq!(AppLanguage::SimplifiedChinese.id(), "zh-Hans");
        assert_eq!(
            AppLanguage::all_cases(),
            [
                AppLanguage::System,
                AppLanguage::English,
                AppLanguage::SimplifiedChinese
            ]
        );
    }

    #[test]
    fn test_with_language_switches_core_strings_cleanly() {
        let stats_identical = HTMLDiffStats {
            added_lines: 0,
            removed_lines: 0,
            unchanged_lines: 5,
            hunk_count: 0,
        };
        let stats_diff_single = HTMLDiffStats {
            added_lines: 2,
            removed_lines: 1,
            unchanged_lines: 3,
            hunk_count: 1,
        };
        let stats_diff_multi = HTMLDiffStats {
            added_lines: 5,
            removed_lines: 3,
            unchanged_lines: 10,
            hunk_count: 2,
        };

        FolioL10n::with_language(AppLanguage::SimplifiedChinese, || {
            assert_eq!(FolioL10n::current_language(), AppLanguage::SimplifiedChinese);
            assert!(FolioL10n::is_chinese());
            assert_eq!(FolioL10n::language_code(), "zh-Hans");

            assert_eq!(DocumentSecurityPolicy::Isolated.title(), "安全隔离");
            assert_eq!(
                DocumentSecurityPolicy::ScriptsOnly.title(),
                "仅放行本地脚本"
            );
            assert_eq!(DocumentSecurityPolicy::Trusted.title(), "信任此文件");

            assert_eq!(WorkspaceLayoutMode::Source.title(), "源码");
            assert_eq!(WorkspaceLayoutMode::Split.title(), "分屏");
            assert_eq!(WorkspaceLayoutMode::Read.title(), "阅读");

            assert_eq!(VersionSnapshotKind::Initial.display_title(), "初始基准");
            assert_eq!(VersionSnapshotKind::AutoSave.display_title(), "自动保存");
            assert_eq!(VersionSnapshotKind::Manual.display_title(), "手动快照");
            assert_eq!(VersionSnapshotKind::PreRestore.display_title(), "回滚前备份");

            assert_eq!(FileRenameError::EmptyName.display_message(), "文件名不能为空");
            assert_eq!(
                FileRenameError::InvalidCharacters.display_message(),
                "文件名不能包含 /、\\、: 或换行符"
            );
            assert_eq!(
                FileRenameError::SameName.display_message(),
                "新文件名与当前名称相同"
            );
            assert_eq!(
                FileRenameError::AlreadyExists("doc.html".to_string()).display_message(),
                "同目录下已存在同名文件：doc.html"
            );

            assert_eq!(stats_identical.summary_text(), "内容完全一致");
            assert_eq!(stats_diff_single.summary_text(), "+2 -1（1 处变更）");
            assert_eq!(stats_diff_multi.summary_text(), "+5 -3（2 处变更）");

            assert_eq!(SecurityRiskSeverity::Low.display_title(), "低风险");
            assert_eq!(SecurityRiskSeverity::Medium.display_title(), "中风险");
            assert_eq!(SecurityRiskSeverity::High.display_title(), "高风险");

            assert_eq!(AppLanguage::System.display_name(), "跟随系统");
            assert_eq!(AppLanguage::English.display_name(), "English");
            assert_eq!(AppLanguage::SimplifiedChinese.display_name(), "简体中文");
        });

        FolioL10n::with_language(AppLanguage::English, || {
            assert_eq!(FolioL10n::current_language(), AppLanguage::English);
            assert!(!FolioL10n::is_chinese());
            assert_eq!(FolioL10n::language_code(), "en");

            assert_eq!(DocumentSecurityPolicy::Isolated.title(), "Isolated");
            assert_eq!(DocumentSecurityPolicy::ScriptsOnly.title(), "Scripts Only");
            assert_eq!(DocumentSecurityPolicy::Trusted.title(), "Trust Document");

            assert_eq!(WorkspaceLayoutMode::Source.title(), "Source");
            assert_eq!(WorkspaceLayoutMode::Split.title(), "Split");
            assert_eq!(WorkspaceLayoutMode::Read.title(), "Read");

            assert_eq!(VersionSnapshotKind::Initial.display_title(), "Baseline");
            assert_eq!(VersionSnapshotKind::AutoSave.display_title(), "Auto-Save");
            assert_eq!(VersionSnapshotKind::Manual.display_title(), "Manual Snapshot");
            assert_eq!(
                VersionSnapshotKind::PreRestore.display_title(),
                "Pre-Restore Backup"
            );

            assert_eq!(
                FileRenameError::EmptyName.display_message(),
                "Filename cannot be empty"
            );
            assert_eq!(
                FileRenameError::InvalidCharacters.display_message(),
                "Filename cannot contain /, \\, : or newlines"
            );
            assert_eq!(
                FileRenameError::SameName.display_message(),
                "New filename is the same as current name"
            );
            assert_eq!(
                FileRenameError::AlreadyExists("doc.html".to_string()).display_message(),
                "A file with the same name already exists in this folder: doc.html"
            );

            assert_eq!(stats_identical.summary_text(), "No changes");
            assert_eq!(stats_diff_single.summary_text(), "+2 -1 (1 change)");
            assert_eq!(stats_diff_multi.summary_text(), "+5 -3 (2 changes)");

            assert_eq!(SecurityRiskSeverity::Low.display_title(), "Low Risk");
            assert_eq!(SecurityRiskSeverity::Medium.display_title(), "Medium Risk");
            assert_eq!(SecurityRiskSeverity::High.display_title(), "High Risk");

            assert_eq!(AppLanguage::System.display_name(), "Follow System");
            assert_eq!(AppLanguage::English.display_name(), "English");
            assert_eq!(AppLanguage::SimplifiedChinese.display_name(), "简体中文");
        });
    }

    #[test]
    fn test_override_and_nested_with_language() {
        let _lock = GLOBAL_L10N_TEST_LOCK.lock().unwrap_or_else(|e| e.into_inner());
        let _reset = OverrideResetGuard;

        FolioL10n::set_override_language(Some(AppLanguage::System));
        assert_eq!(FolioL10n::override_language(), None);

        FolioL10n::set_override_language(Some(AppLanguage::SimplifiedChinese));
        assert_eq!(
            FolioL10n::override_language(),
            Some(AppLanguage::SimplifiedChinese)
        );
        assert_eq!(FolioL10n::current_language(), AppLanguage::SimplifiedChinese);

        FolioL10n::with_language(AppLanguage::English, || {
            assert_eq!(FolioL10n::current_language(), AppLanguage::English);
            assert_eq!(FolioL10n::text("中", "EN"), "EN");

            FolioL10n::with_language(AppLanguage::SimplifiedChinese, || {
                assert_eq!(FolioL10n::current_language(), AppLanguage::SimplifiedChinese);
                assert_eq!(FolioL10n::text("中", "EN"), "中");
            });

            assert_eq!(FolioL10n::current_language(), AppLanguage::English);

            let panicked = catch_unwind(AssertUnwindSafe(|| {
                FolioL10n::with_language(AppLanguage::SimplifiedChinese, || {
                    assert_eq!(FolioL10n::current_language(), AppLanguage::SimplifiedChinese);
                    panic!("simulated panic inside scoped language");
                });
            }));
            assert!(panicked.is_err());
            assert_eq!(FolioL10n::current_language(), AppLanguage::English);
        });

        assert_eq!(FolioL10n::current_language(), AppLanguage::SimplifiedChinese);

        FolioL10n::set_override_language(None);
        assert_eq!(FolioL10n::override_language(), None);

        FolioL10n::set_default_language(AppLanguage::English);
        assert_eq!(FolioL10n::current_language(), AppLanguage::English);
    }
}
