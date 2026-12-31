import {
  useEffect,
  useId,
  useRef,
  useState,
  type CSSProperties,
} from "react";
import { X } from "lucide-react";
import { t } from "../l10n.ts";
import {
  clearTrustedDocuments,
  getPreferences,
  trustedDocumentsCount,
} from "../tauriApi.ts";
import type {
  AppLanguage,
  AppPreferencesData,
  ImageInsertMode,
  ViewMode,
  WindowOpenMode,
} from "../types.ts";
import { useModalDialog } from "../utils/modalDialog.ts";
import { buildRangeCssVars } from "./inspectorUtils.ts";

export interface SettingsModalProps {
  open: boolean;
  preferences: AppPreferencesData;
  language: string;
  onUpdatePreferences: (next: AppPreferencesData) => Promise<void> | void;
  onClose: () => void;
}

export function SettingsModal(props: SettingsModalProps) {
  const {
    open,
    preferences,
    language,
    onUpdatePreferences,
    onClose,
  } = props;

  const dialogRef = useRef<HTMLDialogElement | null>(null);
  const titleId = useId();
  const baseId = useId();

  const [draftPrefs, setDraftPrefs] = useState<AppPreferencesData>(preferences);
  const [trustedCount, setTrustedCount] = useState<number>(0);
  const [isClearingTrust, setIsClearingTrust] = useState<boolean>(false);

  useModalDialog(dialogRef, open, true, onClose);

  useEffect(() => {
    setDraftPrefs(preferences);
  }, [preferences]);

  useEffect(() => {
    if (!open) {
      return;
    }
    let cancelled = false;
    void Promise.all([getPreferences(), trustedDocumentsCount()])
      .then(([latestPrefs, count]) => {
        if (cancelled) {
          return;
        }
        setDraftPrefs(latestPrefs);
        setTrustedCount(count);
      })
      .catch(() => {
        // Keep current draft state on transient failure
      });

    return () => {
      cancelled = true;
    };
  }, [open]);

  const commitPatch = (patch: Partial<AppPreferencesData>) => {
    const next: AppPreferencesData = { ...draftPrefs, ...patch };
    setDraftPrefs(next);
    void onUpdatePreferences(next);
  };

  const handleClearTrusted = async () => {
    if (isClearingTrust || trustedCount === 0) {
      return;
    }
    setIsClearingTrust(true);
    try {
      const remaining = await clearTrustedDocuments();
      setTrustedCount(remaining);
    } catch {
      // Ignore transient errors
    } finally {
      setIsClearingTrust(false);
    }
  };

  const fontSize = Math.round(draftPrefs.sourceFontSize);

  return (
    <dialog
      ref={dialogRef}
      className="folio-dialog folio-dialog--settings"
      aria-labelledby={titleId}
      {...({ closedby: "any" } as Record<string, string>)}
    >
      <div className="folio-dialog-header">
        <h1 id={titleId} className="folio-dialog-title">
          {t("设置", "Settings", language)}
        </h1>
        <button
          type="button"
          className="folio-icon-btn folio-dialog-close"
          aria-label={t("关闭", "Close", language)}
          onClick={onClose}
        >
          <X size={15} aria-hidden="true" />
        </button>
      </div>

      <div className="folio-dialog-body folio-scroller">
        {/* 1. General & View */}
        <section className="folio-settings-group">
          <h2 className="folio-settings-group-title">
            {t("通用与视图", "General & View", language)}
          </h2>
          <div className="folio-settings-card">
            <div className="folio-settings-row">
              <div className="folio-settings-label-col">
                <label
                  htmlFor={`${baseId}-lang`}
                  className="folio-settings-label"
                >
                  {t("界面语言", "Language", language)}
                </label>
                <div className="folio-settings-hint">
                  {t(
                    "选择后将实时切换界面与菜单语言",
                    "Applies immediately to interface and menus",
                    language,
                  )}
                </div>
              </div>
              <select
                id={`${baseId}-lang`}
                className="folio-select folio-settings-select"
                value={draftPrefs.appLanguage}
                onChange={(event) =>
                  commitPatch({
                    appLanguage: event.target.value as AppLanguage,
                  })
                }
              >
                <option value="system">
                  {t("跟随系统", "System Default", language)}
                </option>
                <option value="zh-Hans">简体中文</option>
                <option value="en">English</option>
              </select>
            </div>

            <div className="folio-settings-divider" aria-hidden="true" />

            <div className="folio-settings-row">
              <div className="folio-settings-label-col">
                <label
                  htmlFor={`${baseId}-winmode`}
                  className="folio-settings-label"
                >
                  {t("多文档窗口模式", "Multi-Document Window Mode", language)}
                </label>
              </div>
              <select
                id={`${baseId}-winmode`}
                className="folio-select folio-settings-select"
                value={draftPrefs.windowOpenMode}
                onChange={(event) =>
                  commitPatch({
                    windowOpenMode: event.target.value as WindowOpenMode,
                  })
                }
              >
                <option value="hybrid">
                  {t(
                    "混合模式（默认，同时支持标签页与独立窗口）",
                    "Hybrid Mode (Default, supports tabs and separate windows)",
                    language,
                  )}
                </option>
                <option value="tabbed">
                  {t(
                    "单窗口多标签页（所有文件在同一窗口打开）",
                    "Tabbed Single Window (All files open in one window)",
                    language,
                  )}
                </option>
                <option value="separate">
                  {t(
                    "每文件独立窗口（每个文件专属独立窗口）",
                    "Separate Windows per File (Each file has its own window)",
                    language,
                  )}
                </option>
              </select>
            </div>

            <div className="folio-settings-divider" aria-hidden="true" />

            <div className="folio-settings-row">
              <div className="folio-settings-label-col">
                <label
                  htmlFor={`${baseId}-viewmode`}
                  className="folio-settings-label"
                >
                  {t("默认视图模式", "Default View Mode", language)}
                </label>
              </div>
              <select
                id={`${baseId}-viewmode`}
                className="folio-select folio-settings-select"
                value={draftPrefs.defaultViewMode}
                onChange={(event) =>
                  commitPatch({
                    defaultViewMode: event.target.value as ViewMode,
                  })
                }
              >
                <option value="read">
                  {t(
                    "Read 阅读模式（推荐，像浏览器一样阅读）",
                    "Read Mode (Recommended, read like a browser)",
                    language,
                  )}
                </option>
                <option value="edit">
                  {t(
                    "Edit 内容编辑（像 Word 一样编辑）",
                    "Edit Content (Edit like Word)",
                    language,
                  )}
                </option>
                <option value="design">
                  {t("Design 样式设计", "Design Styles", language)}
                </option>
                <option value="split">
                  {t("Split 分屏联动", "Split View", language)}
                </option>
                <option value="source">
                  {t("Code 源码模式", "Code Source", language)}
                </option>
              </select>
            </div>

            <div className="folio-settings-divider" aria-hidden="true" />

            <div className="folio-settings-row folio-settings-row--stack">
              <label className="folio-settings-switch-row">
                <span className="folio-settings-label">
                  {t(
                    "显示画布元素悬停线框与盒模型",
                    "Show Canvas Element Wireframe & Box Model",
                    language,
                  )}
                </span>
                <input
                  type="checkbox"
                  role="switch"
                  {...({ switch: "" } as Record<string, string>)}
                  className="folio-switch"
                  checked={draftPrefs.showDesignOverlay}
                  onChange={(event) =>
                    commitPatch({ showDesignOverlay: event.target.checked })
                  }
                />
              </label>
              <div className="folio-settings-hint">
                {t(
                  "默认关闭以保持纯净阅读。开启后（或点击画布顶栏线框按钮），鼠标悬停将显示元素边框，点击可查看 Padding / Margin 盒模型与尺寸。",
                  "Off by default for distraction-free reading. When enabled (or toggled from the canvas bar), hovering outlines elements and clicking displays Padding/Margin box model & dimensions.",
                  language,
                )}
              </div>
            </div>
          </div>
        </section>

        {/* 2. Image Insertion Strategy */}
        <section className="folio-settings-group">
          <h2 className="folio-settings-group-title">
            {t("图片插入策略", "Image Insertion Strategy", language)}
          </h2>
          <div className="folio-settings-card">
            <div className="folio-settings-row">
              <div className="folio-settings-label-col">
                <label
                  htmlFor={`${baseId}-imgmode`}
                  className="folio-settings-label"
                >
                  {t("粘贴/拖入图片存储", "Paste / Drop Image Storage", language)}
                </label>
              </div>
              <select
                id={`${baseId}-imgmode`}
                className="folio-select folio-settings-select"
                value={draftPrefs.imageInsertMode}
                onChange={(event) =>
                  commitPatch({
                    imageInsertMode: event.target.value as ImageInsertMode,
                  })
                }
              >
                <option value="base64">
                  {t(
                    "Base64 内嵌（推荐，单文件随处分享不丢图）",
                    "Base64 Inline (Recommended, single-file shareable without missing images)",
                    language,
                  )}
                </option>
                <option value="relativeAssets">
                  {t(
                    "保存至同级 assets/ 相对目录",
                    "Save to sibling assets/ directory",
                    language,
                  )}
                </option>
              </select>
            </div>
          </div>
        </section>

        {/* 3. Source Editor */}
        <section className="folio-settings-group">
          <h2 className="folio-settings-group-title">
            {t("源码编辑器", "Source Editor", language)}
          </h2>
          <div className="folio-settings-card">
            <div className="folio-settings-row folio-settings-row--stack">
              <div className="folio-settings-slider-head">
                <label
                  htmlFor={`${baseId}-fontsize`}
                  className="folio-settings-label"
                >
                  {t(
                    `源码字号 (${fontSize} pt)`,
                    `Source Font Size (${fontSize} pt)`,
                    language,
                  )}
                </label>
                <span className="folio-settings-slider-val">
                  {fontSize} pt
                </span>
              </div>
              <input
                id={`${baseId}-fontsize`}
                type="range"
                className="folio-range"
                min={11}
                max={20}
                step={1}
                value={fontSize}
                style={
                  buildRangeCssVars(fontSize, 11, 20) as CSSProperties
                }
                aria-valuetext={`${fontSize} pt`}
                onChange={(event) =>
                  commitPatch({ sourceFontSize: Number(event.target.value) })
                }
              />
            </div>

            <div className="folio-settings-divider" aria-hidden="true" />

            <label className="folio-settings-switch-row">
              <span className="folio-settings-label">
                {t("自动换行 (Soft Wrap)", "Soft Wrap", language)}
              </span>
              <input
                type="checkbox"
                role="switch"
                {...({ switch: "" } as Record<string, string>)}
                className="folio-switch"
                checked={draftPrefs.autoWrapLines}
                onChange={(event) =>
                  commitPatch({ autoWrapLines: event.target.checked })
                }
              />
            </label>
          </div>
        </section>

        {/* 4. File & Backup */}
        <section className="folio-settings-group">
          <h2 className="folio-settings-group-title">
            {t("文件与备份", "File & Backup", language)}
          </h2>
          <div className="folio-settings-card">
            <label className="folio-settings-switch-row">
              <span className="folio-settings-label">
                {t(
                  "保存前自动创建 .bak 备份副本",
                  "Auto-create .bak backup before saving",
                  language,
                )}
              </span>
              <input
                type="checkbox"
                role="switch"
                {...({ switch: "" } as Record<string, string>)}
                className="folio-switch"
                checked={draftPrefs.autoBackup}
                onChange={(event) =>
                  commitPatch({ autoBackup: event.target.checked })
                }
              />
            </label>
          </div>
        </section>

        {/* 5. Security & Isolation */}
        <section className="folio-settings-group">
          <h2 className="folio-settings-group-title">
            {t("安全与隔离", "Security & Isolation", language)}
          </h2>
          <div className="folio-settings-card">
            <div className="folio-settings-row folio-settings-row--stack">
              <label className="folio-settings-switch-row">
                <span className="folio-settings-label">
                  {t(
                    "打开陌生 HTML 时自动安全检查并在发现风险时弹窗",
                    "Automatically scan unfamiliar HTML and alert on security risks",
                    language,
                  )}
                </span>
                <input
                  type="checkbox"
                  role="switch"
                  {...({ switch: "" } as Record<string, string>)}
                  className="folio-switch"
                  checked={draftPrefs.autoScanUnknownHtml}
                  onChange={(event) =>
                    commitPatch({
                      autoScanUnknownHtml: event.target.checked,
                    })
                  }
                />
              </label>
              <div className="folio-settings-hint">
                {t(
                  "关闭后将以信任模式打开文件；原生应用桥接始终受独立沙箱保护。",
                  "When disabled, files open in trusted mode. Native application bridge is always sandboxed.",
                  language,
                )}
              </div>
            </div>

            <div className="folio-settings-divider" aria-hidden="true" />

            <div className="folio-settings-row">
              <span className="folio-settings-label">
                {t(
                  `已记住的文件安全决策：${trustedCount} 条`,
                  `Remembered file security decisions: ${trustedCount}`,
                  language,
                )}
              </span>
              <button
                type="button"
                className="folio-btn"
                disabled={trustedCount === 0 || isClearingTrust}
                onClick={() => void handleClearTrusted()}
              >
                {t("清除记录", "Clear Records", language)}
              </button>
            </div>
          </div>
        </section>
      </div>

      <div className="folio-dialog-footer">
        <button
          type="button"
          className="folio-btn folio-btn--primary"
          autoFocus
          data-autofocus="true"
          onClick={onClose}
        >
          {t("完成", "Done", language)}
        </button>
      </div>
    </dialog>
  );
}

export default SettingsModal;
