import {
  useEffect,
  useRef,
  useState,
  type FormEvent,
} from "react";
import {
  BookOpen,
  Check,
  Code2,
  Columns2,
  Copy,
  History,
  PanelLeft,
  PanelRight,
  Pencil,
} from "lucide-react";
import {
  SHORTCUTS,
  layoutModeTitle,
  resolveIsChinese,
  shortcutHint,
  t,
} from "../l10n.ts";
import type { WorkspaceLayoutMode } from "../types.ts";
import { FileRenameHelper } from "../utils/layoutMath.ts";
import {
  applyPopoverFallbackPosition,
  supportsNativeAnchorPositioning,
} from "../utils/popoverHelper.ts";

export interface TopToolbarProps {
  title: string;
  dirty: boolean;
  layoutMode: WorkspaceLayoutMode;
  isSidebarOpen: boolean;
  isInspectorOpen: boolean;
  language: string;
  onToggleSidebar: () => void;
  onToggleInspector: () => void;
  onSelectLayoutMode: (mode: WorkspaceLayoutMode) => void;
  onRenameDocument: (newName: string) => Promise<string | null>;
  onCopySource: () => Promise<void> | void;
  onOpenVersionHistory: () => void;
  onOverlayChange: (key: string, open: boolean) => void;
}

const LAYOUT_MODES: readonly WorkspaceLayoutMode[] = ["source", "split", "read"];

function modeIcon(mode: WorkspaceLayoutMode) {
  switch (mode) {
    case "source":
      return <Code2 size={12} aria-hidden="true" />;
    case "split":
      return <Columns2 size={12} aria-hidden="true" />;
    case "read":
      return <BookOpen size={12} aria-hidden="true" />;
  }
}

export function TopToolbar(props: TopToolbarProps) {
  const {
    title,
    dirty,
    layoutMode,
    isSidebarOpen,
    isInspectorOpen,
    language,
    onToggleSidebar,
    onToggleInspector,
    onSelectLayoutMode,
    onRenameDocument,
    onCopySource,
    onOpenVersionHistory,
    onOverlayChange,
  } = props;

  const renameAnchorRef = useRef<HTMLDivElement | null>(null);
  const renamePopoverRef = useRef<HTMLDivElement | null>(null);
  const renameInputRef = useRef<HTMLInputElement | null>(null);

  const isRenameOpenRef = useRef(false);
  const onOverlayChangeRef = useRef(onOverlayChange);
  onOverlayChangeRef.current = onOverlayChange;

  const copyTimerRef = useRef<number | null>(null);
  const [copied, setCopied] = useState(false);
  const [renameDraft, setRenameDraft] = useState("");
  const [renameError, setRenameError] = useState<string | null>(null);
  const [isRenaming, setIsRenaming] = useState(false);

  useEffect(() => {
    const popoverEl = renamePopoverRef.current;
    if (!popoverEl) {
      return;
    }

    const handleToggle = (event: Event) => {
      const toggleEvent = event as Event & { newState?: string };
      const isOpen =
        toggleEvent.newState === "open" ||
        (toggleEvent.newState !== "closed" &&
          popoverEl.matches(":popover-open"));

      if (isOpen) {
        if (!isRenameOpenRef.current) {
          isRenameOpenRef.current = true;
          onOverlayChangeRef.current("rename", true);
        }
        applyPopoverFallbackPosition(
          renameAnchorRef.current,
          popoverEl,
          "start",
        );
        window.requestAnimationFrame(() => {
          renameInputRef.current?.focus();
          renameInputRef.current?.select();
        });
      } else {
        if (isRenameOpenRef.current) {
          isRenameOpenRef.current = false;
          onOverlayChangeRef.current("rename", false);
        }
        setRenameError(null);
        setIsRenaming(false);
      }
    };

    const handleResize = () => {
      if (isRenameOpenRef.current && !supportsNativeAnchorPositioning()) {
        applyPopoverFallbackPosition(
          renameAnchorRef.current,
          popoverEl,
          "start",
        );
      }
    };

    popoverEl.addEventListener("toggle", handleToggle);
    window.addEventListener("resize", handleResize);

    return () => {
      popoverEl.removeEventListener("toggle", handleToggle);
      window.removeEventListener("resize", handleResize);
      if (isRenameOpenRef.current) {
        isRenameOpenRef.current = false;
        onOverlayChangeRef.current("rename", false);
      }
    };
  }, []);

  useEffect(() => {
    return () => {
      if (copyTimerRef.current !== null) {
        window.clearTimeout(copyTimerRef.current);
        copyTimerRef.current = null;
      }
    };
  }, []);

  const openRenamePopover = () => {
    setRenameDraft(FileRenameHelper.stem(title));
    setRenameError(null);
    setIsRenaming(false);

    const popoverEl = renamePopoverRef.current as
      | (HTMLDivElement & { showPopover?: () => void })
      | null;
    if (!popoverEl) {
      return;
    }

    if (!isRenameOpenRef.current) {
      isRenameOpenRef.current = true;
      onOverlayChangeRef.current("rename", true);
    }

    try {
      popoverEl.showPopover?.();
    } catch {
      // Ignore if already open
    }

    applyPopoverFallbackPosition(renameAnchorRef.current, popoverEl, "start");
    window.requestAnimationFrame(() => {
      renameInputRef.current?.focus();
      renameInputRef.current?.select();
    });
  };

  const closeRenamePopover = () => {
    const popoverEl = renamePopoverRef.current as
      | (HTMLDivElement & { hidePopover?: () => void })
      | null;
    if (!popoverEl) {
      return;
    }
    try {
      popoverEl.hidePopover?.();
    } catch {
      // Ignore if already closed
    }
  };

  const handleRenameSubmit = async (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    if (isRenaming) {
      return;
    }
    setIsRenaming(true);
    try {
      const error = await onRenameDocument(renameDraft);
      if (error && error.length > 0) {
        setRenameError(error);
      } else {
        setRenameError(null);
        closeRenamePopover();
      }
    } catch (err) {
      setRenameError(
        err instanceof Error
          ? err.message
          : t("重命名失败", "Rename failed", language),
      );
    } finally {
      setIsRenaming(false);
    }
  };

  const handleCopyClick = () => {
    void Promise.resolve(onCopySource()).catch(() => {});
    setCopied(true);
    if (copyTimerRef.current !== null) {
      window.clearTimeout(copyTimerRef.current);
    }
    copyTimerRef.current = window.setTimeout(() => {
      copyTimerRef.current = null;
      setCopied(false);
    }, 1200);
  };

  return (
    <header className="folio-toolbar">
      <div className="folio-toolbar-left">
        <button
          type="button"
          className="folio-icon-btn"
          aria-pressed={isSidebarOpen}
          aria-label={t("切换文稿侧栏", "Toggle Document Sidebar", language)}
          title={t(
            `切换文稿侧栏 (${SHORTCUTS.sidebar})`,
            `Toggle Document Sidebar (${SHORTCUTS.sidebar})`,
            language,
          )}
          onClick={onToggleSidebar}
        >
          <PanelLeft size={14} aria-hidden="true" />
        </button>

        <div
          ref={renameAnchorRef}
          className="folio-toolbar-title-group folio-rename-anchor"
        >
          <span
            className="folio-toolbar-title"
            title={title}
            onDoubleClick={openRenamePopover}
          >
            {title}
          </span>

          {dirty && (
            <span
              className="folio-dirty-dot"
              title={t("有未保存的修改", "Unsaved changes", language)}
              aria-label={t("有未保存的修改", "Unsaved changes", language)}
            />
          )}

          <button
            type="button"
            className="folio-icon-btn folio-rename-trigger"
            aria-label={t("重命名文件", "Rename File", language)}
            title={t("重命名文件", "Rename File", language)}
            onClick={openRenamePopover}
          >
            <Pencil size={11} aria-hidden="true" />
          </button>
        </div>

        <div
          ref={renamePopoverRef}
          className="folio-popover folio-rename-popover"
          {...({ popover: "auto" } as Record<string, string>)}
        >
          <form className="folio-rename-form" onSubmit={handleRenameSubmit}>
            <div className="folio-rename-heading">
              {t("重命名文件", "Rename File", language)}
            </div>
            <input
              ref={renameInputRef}
              type="text"
              className="folio-input"
              value={renameDraft}
              onChange={(e) => setRenameDraft(e.target.value)}
              placeholder={t("输入新文件名", "Enter new file name", language)}
              aria-label={t("新文件名", "New file name", language)}
            />
            {renameError && (
              <div className="folio-rename-error" role="alert">
                {renameError}
              </div>
            )}
            <div className="folio-rename-actions">
              <button
                type="button"
                className="folio-btn"
                onClick={closeRenamePopover}
              >
                {t("取消", "Cancel", language)}
              </button>
              <button
                type="submit"
                className="folio-btn folio-btn--primary"
                disabled={isRenaming}
              >
                {t("重命名", "Rename", language)}
              </button>
            </div>
          </form>
        </div>
      </div>

      <div
        role="group"
        aria-label={t("视图模式", "View Mode", language)}
        className="folio-segmented"
      >
        {LAYOUT_MODES.map((mode) => {
          const label = layoutModeTitle(mode, language);
          const hint = shortcutHint(mode);
          return (
            <button
              key={mode}
              type="button"
              className="folio-segmented-btn"
              aria-pressed={layoutMode === mode}
              title={`${label} (${hint})`}
              onClick={() => onSelectLayoutMode(mode)}
            >
              {modeIcon(mode)}
              <span>{label}</span>
            </button>
          );
        })}
      </div>

      <div className="folio-toolbar-right">
        <button
          type="button"
          className={`folio-btn folio-copy-btn${copied ? " is-copied" : ""}`}
          data-lang={resolveIsChinese(language) ? "zh" : "en"}
          aria-label={t("复制源码", "Copy Source", language)}
          title={t("复制整篇 HTML 源码", "Copy Entire HTML Source", language)}
          onClick={handleCopyClick}
        >
          {copied ? (
            <>
              <Check size={12} aria-hidden="true" />
              <span>{t("已复制", "Copied", language)}</span>
            </>
          ) : (
            <>
              <Copy size={12} aria-hidden="true" />
              <span>{t("复制源码", "Copy Source", language)}</span>
            </>
          )}
        </button>

        <button
          type="button"
          className="folio-icon-btn"
          aria-label={t("历史版本与对比", "Version History & Diff", language)}
          title={t(
            `历史版本与对比 (${SHORTCUTS.versionHistory})`,
            `Version History & Diff (${SHORTCUTS.versionHistory})`,
            language,
          )}
          onClick={onOpenVersionHistory}
        >
          <History size={14} aria-hidden="true" />
        </button>

        <button
          type="button"
          className="folio-icon-btn"
          aria-pressed={isInspectorOpen}
          aria-label={t("切换检查器", "Toggle Inspector", language)}
          title={t(
            `切换样式与 CSS 检查器 (${SHORTCUTS.inspector})`,
            `Toggle Style & CSS Inspector (${SHORTCUTS.inspector})`,
            language,
          )}
          onClick={onToggleInspector}
        >
          <PanelRight size={14} aria-hidden="true" />
        </button>
      </div>
    </header>
  );
}

export default TopToolbar;
