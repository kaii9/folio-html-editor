import { Fragment, useLayoutEffect, useRef } from "react";
import { ChevronRight, FileText } from "lucide-react";
import { t } from "../l10n.ts";
import type { WorkspaceLayoutMode } from "../types.ts";
import { computeBreadcrumbScrollLeft } from "../utils/layoutMath.ts";

export interface BottomStatusBarProps {
  dirty: boolean;
  statusText: string;
  layoutMode: WorkspaceLayoutMode;
  isVisualEditing: boolean;
  isInspectorOpen: boolean;
  isDesignOverlayEnabled: boolean;
  breadcrumb: string[];
  selectedBreadcrumbIndex: number | null;
  wordCount: number;
  charCount: number;
  language: string;
  onSelectBreadcrumb: (index: number) => void;
}

function formatCountText(
  wordCount: number,
  charCount: number,
  language: string,
): string {
  const safeWords =
    Number.isFinite(wordCount) && wordCount > 0 ? Math.floor(wordCount) : 0;
  const safeChars =
    Number.isFinite(charCount) && charCount > 0 ? Math.floor(charCount) : 0;

  if (safeWords > 0 && safeChars > 0) {
    return t(
      `${safeWords} 字`,
      safeWords === 1 ? "1 word" : `${safeWords} words`,
      language,
    );
  }
  if (safeChars > 0) {
    return t(
      `${safeChars} 字符`,
      safeChars === 1 ? "1 char" : `${safeChars} chars`,
      language,
    );
  }
  return t(
    `${safeWords} 字`,
    safeWords === 1 ? "1 word" : `${safeWords} words`,
    language,
  );
}

export function BottomStatusBar(props: BottomStatusBarProps) {
  const {
    dirty,
    statusText,
    layoutMode,
    isVisualEditing,
    isInspectorOpen,
    isDesignOverlayEnabled,
    breadcrumb,
    selectedBreadcrumbIndex,
    wordCount,
    charCount,
    language,
    onSelectBreadcrumb,
  } = props;

  const showBreadcrumb =
    (isVisualEditing || isInspectorOpen || isDesignOverlayEnabled) &&
    layoutMode !== "source" &&
    breadcrumb.length > 0;

  const activeBreadcrumbIndex =
    selectedBreadcrumbIndex !== null &&
    selectedBreadcrumbIndex >= 0 &&
    selectedBreadcrumbIndex < breadcrumb.length
      ? selectedBreadcrumbIndex
      : breadcrumb.length - 1;

  const countText = formatCountText(wordCount, charCount, language);

  const navRef = useRef<HTMLElement | null>(null);
  const activeBtnRef = useRef<HTMLButtonElement | null>(null);

  useLayoutEffect(() => {
    const nav = navRef.current;
    const activeBtn = activeBtnRef.current;
    if (!nav || !activeBtn || !showBreadcrumb) return;
    const navRect = nav.getBoundingClientRect();
    const btnRect = activeBtn.getBoundingClientRect();
    const activeRelativeLeft = nav.scrollLeft + (btnRect.left - navRect.left);
    const nextScrollLeft = computeBreadcrumbScrollLeft(
      nav.clientWidth,
      nav.scrollWidth,
      nav.scrollLeft,
      activeRelativeLeft,
      btnRect.width,
      activeBreadcrumbIndex >= breadcrumb.length - 1,
    );
    if (Math.abs(nav.scrollLeft - nextScrollLeft) > 0.5) {
      nav.scrollLeft = nextScrollLeft;
    }
  }, [showBreadcrumb, breadcrumb.join("\u0000"), activeBreadcrumbIndex]);

  return (
    <footer className="folio-status-bar">
      <div className="folio-status-left">
        {dirty ? (
          <span
            className="folio-status-dot"
            aria-label={t("未保存", "Unsaved", language)}
            title={t("未保存", "Unsaved", language)}
          />
        ) : (
          <FileText
            size={12}
            className="folio-status-saved-icon"
            aria-label={t("已保存", "Saved", language)}
          />
        )}

        <span className="folio-status-text">{statusText}</span>

        {showBreadcrumb && (
          <>
            <span className="folio-status-sep" aria-hidden="true">
              ·
            </span>
            <nav
              ref={navRef}
              aria-label={t("元素路径", "Element Breadcrumb", language)}
              className="folio-breadcrumb"
            >
              {breadcrumb.map((label, index) => {
                const isActive = index === activeBreadcrumbIndex;
                const isDescendant = index > activeBreadcrumbIndex;
                return (
                  <Fragment key={`${index}-${label}`}>
                    {index > 0 && (
                      <ChevronRight
                        size={10}
                        className="folio-breadcrumb-chevron"
                        aria-hidden="true"
                      />
                    )}
                    <button
                      ref={isActive ? activeBtnRef : undefined}
                      type="button"
                      className={`folio-breadcrumb-btn${isActive ? " is-active" : ""}${isDescendant ? " is-descendant" : ""}`}
                      aria-current={isActive ? "location" : undefined}
                      aria-label={t(
                        `选中元素 ${label}`,
                        `Select element ${label}`,
                        language,
                      )}
                      title={t(
                        `点击选中 <${label}>`,
                        `Click to select <${label}>`,
                        language,
                      )}
                      onClick={() => onSelectBreadcrumb(index)}
                    >
                      {label}
                    </button>
                  </Fragment>
                );
              })}
            </nav>
          </>
        )}
      </div>

      <div className="folio-status-right">
        <span className="folio-status-count">{countText}</span>
        <span>HTML</span>
        <span>UTF-8</span>
      </div>
    </footer>
  );
}

export default BottomStatusBar;
