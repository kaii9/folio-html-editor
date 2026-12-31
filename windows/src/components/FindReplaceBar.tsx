import { useEffect, useRef, type KeyboardEvent } from "react";
import {
  ChevronDown,
  ChevronRight,
  ChevronUp,
  Pencil,
  Search,
  X,
} from "lucide-react";
import { SHORTCUTS, t } from "../l10n.ts";

export interface FindReplaceBarProps {
  visible: boolean;
  isReplaceVisible: boolean;
  canReplace: boolean;
  query: string;
  replaceText: string;
  currentMatch: number;
  totalMatches: number;
  focusTrigger: number;
  language: string;
  onQueryChange: (q: string) => void;
  onReplaceTextChange: (r: string) => void;
  onToggleReplace: () => void;
  onFindNext: () => void;
  onFindPrev: () => void;
  onReplaceCurrent: () => void;
  onReplaceAll: () => void;
  onClose: () => void;
}

export function FindReplaceBar(props: FindReplaceBarProps) {
  const {
    visible,
    isReplaceVisible,
    canReplace,
    query,
    replaceText,
    currentMatch,
    totalMatches,
    focusTrigger,
    language,
    onQueryChange,
    onReplaceTextChange,
    onToggleReplace,
    onFindNext,
    onFindPrev,
    onReplaceCurrent,
    onReplaceAll,
    onClose,
  } = props;

  const findInputRef = useRef<HTMLInputElement | null>(null);

  useEffect(() => {
    if (!visible) {
      return;
    }
    const rafId = window.requestAnimationFrame(() => {
      findInputRef.current?.focus();
      findInputRef.current?.select();
    });
    return () => {
      window.cancelAnimationFrame(rafId);
    };
  }, [visible, focusTrigger]);

  if (!visible) {
    return null;
  }

  const handleContainerKeyDown = (event: KeyboardEvent<HTMLDivElement>) => {
    if (event.key === "Escape") {
      event.preventDefault();
      event.stopPropagation();
      onClose();
    }
  };

  const handleFindInputKeyDown = (event: KeyboardEvent<HTMLInputElement>) => {
    if (event.key === "Enter") {
      event.preventDefault();
      if (event.shiftKey) {
        onFindPrev();
      } else {
        onFindNext();
      }
    }
  };

  const handleReplaceInputKeyDown = (event: KeyboardEvent<HTMLInputElement>) => {
    if (event.key === "Enter") {
      event.preventDefault();
      if (event.shiftKey) {
        onFindPrev();
      } else {
        onReplaceCurrent();
      }
    }
  };

  const matchLabel =
    totalMatches > 0
      ? `${currentMatch}/${totalMatches}`
      : t("无匹配", "No matches", language);

  return (
    <div
      role="search"
      aria-label={t("查找与替换", "Find and Replace", language)}
      className="folio-find-bar"
      onKeyDown={handleContainerKeyDown}
    >
      <div className="folio-find-row">
        {canReplace && (
          <button
            type="button"
            className="folio-icon-btn folio-find-toggle-btn"
            aria-expanded={isReplaceVisible}
            aria-label={t("展开/折叠替换栏", "Expand/Collapse Replace Bar", language)}
            title={
              isReplaceVisible
                ? t("折叠替换栏", "Collapse Replace Bar", language)
                : t(
                    `展开替换栏 (${SHORTCUTS.replace})`,
                    `Expand Replace Bar (${SHORTCUTS.replace})`,
                    language,
                  )
            }
            onClick={onToggleReplace}
          >
            {isReplaceVisible ? (
              <ChevronDown size={13} aria-hidden="true" />
            ) : (
              <ChevronRight size={13} aria-hidden="true" />
            )}
          </button>
        )}

        <div className="folio-find-field">
          <Search size={12} className="folio-find-field-icon" aria-hidden="true" />
          <input
            ref={findInputRef}
            type="text"
            className="folio-find-input"
            value={query}
            onChange={(e) => onQueryChange(e.target.value)}
            onKeyDown={handleFindInputKeyDown}
            placeholder={t("在文档中查找...", "Find in document...", language)}
            aria-label={t("查找文本", "Find text", language)}
          />
          {query !== "" && (
            <span className="folio-find-count" aria-live="polite">
              {matchLabel}
            </span>
          )}
        </div>

        <div className="folio-find-nav">
          <button
            type="button"
            className="folio-icon-btn folio-find-nav-btn"
            aria-label={t("上一处匹配", "Previous Match", language)}
            title={t(
              `上一处匹配 (${SHORTCUTS.findPrev} / Shift+Enter)`,
              `Previous Match (${SHORTCUTS.findPrev} / Shift+Enter)`,
              language,
            )}
            onClick={onFindPrev}
          >
            <ChevronUp size={13} aria-hidden="true" />
          </button>

          <button
            type="button"
            className="folio-icon-btn folio-find-nav-btn"
            aria-label={t("下一处匹配", "Next Match", language)}
            title={t(
              `下一处匹配 (${SHORTCUTS.findNext} / Enter)`,
              `Next Match (${SHORTCUTS.findNext} / Enter)`,
              language,
            )}
            onClick={onFindNext}
          >
            <ChevronDown size={13} aria-hidden="true" />
          </button>
        </div>

        <button
          type="button"
          className="folio-icon-btn folio-find-close-btn"
          aria-label={t("关闭查找", "Close Find", language)}
          title={t("关闭查找 (Esc)", "Close Find (Esc)", language)}
          onClick={onClose}
        >
          <X size={13} aria-hidden="true" />
        </button>
      </div>

      {canReplace && isReplaceVisible && (
        <div className="folio-replace-row">
          <span className="folio-replace-spacer" aria-hidden="true" />

          <div className="folio-find-field">
            <Pencil size={12} className="folio-find-field-icon" aria-hidden="true" />
            <input
              type="text"
              className="folio-find-input"
              value={replaceText}
              onChange={(e) => onReplaceTextChange(e.target.value)}
              onKeyDown={handleReplaceInputKeyDown}
              placeholder={t("替换为...", "Replace with...", language)}
              aria-label={t("替换为", "Replace with", language)}
            />
          </div>

          <div className="folio-replace-actions">
            <button
              type="button"
              className="folio-btn folio-replace-btn"
              title={t("替换当前匹配", "Replace current match", language)}
              onClick={onReplaceCurrent}
            >
              {t("替换", "Replace", language)}
            </button>
            <button
              type="button"
              className="folio-btn folio-replace-btn"
              title={t("全部替换", "Replace all", language)}
              onClick={onReplaceAll}
            >
              {t("全部", "All", language)}
            </button>
          </div>
        </div>
      )}
    </div>
  );
}

export default FindReplaceBar;
