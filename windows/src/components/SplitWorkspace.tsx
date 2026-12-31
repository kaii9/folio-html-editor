import {
  useCallback,
  useEffect,
  useLayoutEffect,
  useRef,
  useState,
  type KeyboardEvent as ReactKeyboardEvent,
  type PointerEvent as ReactPointerEvent,
  type RefObject,
} from "react";
import {
  BookOpen,
  Check,
  CheckCircle2,
  ChevronRight,
  Code2,
  Eye,
  Layers,
  Minus,
  Moon,
  PencilLine,
  Plus,
  ShieldAlert,
  ShieldCheck,
  ShieldHalf,
  Sparkles,
  SquareDashed,
  SquarePen,
  Sun,
} from "lucide-react";
import {
  SHORTCUTS,
  readingAppearanceSubtitle,
  readingAppearanceTitle,
  securityPolicyDescription,
  securityPolicyTitle,
  securitySummaryTitle,
  t,
} from "../l10n.ts";
import type {
  DocumentSecurityPolicy,
  HTMLSecurityReport,
  ReadingAppearance,
  WorkspaceLayoutMode,
} from "../types.ts";
import {
  normalizeCanvasBounds,
  type DocBounds,
} from "../utils/airspaceCoordinator.ts";
import { SplitLayoutMath, ZoomMath } from "../utils/layoutMath.ts";
import {
  applyPopoverFallbackPosition,
  supportsNativeAnchorPositioning,
} from "../utils/popoverHelper.ts";
import { SourceEditor, type SourceEditorHandle } from "./SourceEditor.tsx";

export interface SplitWorkspaceProps {
  layoutMode: WorkspaceLayoutMode;
  splitRatio: number;
  onSplitRatioChange: (ratio: number) => void;
  sourceEditorRef: RefObject<SourceEditorHandle | null>;
  initialSourceHtml: string;
  contentVersion: number;
  sourceFontSize: number;
  autoWrapLines: boolean;
  isVisualEditing: boolean;
  isDesignOverlayEnabled: boolean;
  readingProgress: number;
  readingAppearance: ReadingAppearance;
  securityPolicy: DocumentSecurityPolicy;
  securityReport: HTMLSecurityReport;
  hasSavedFilePath: boolean;
  zoomLevel: number;
  language: string;
  layoutSyncTokens: readonly unknown[];
  onSyncSource: (source: string, baseVersion: number) => void;
  onStatsChange: (wordCount: number, charCount: number) => void;
  onLocateInPreview: (utf16Offset: number) => void;
  onFormatSource: () => void;
  onDirtyLocalEdit?: () => void;
  onToggleVisualEditing: () => void;
  onSelectSecurityPolicy: (
    policy: DocumentSecurityPolicy,
    remember: boolean,
  ) => void;
  onOpenSecurityReport: () => void;
  onSelectReadingAppearance: (appearance: ReadingAppearance) => void;
  onSetDesignOverlay: (enabled: boolean, announce: boolean) => void;
  onZoomOut: () => void;
  onZoomReset: () => void;
  onZoomIn: () => void;
  onOverlayChange: (key: string, open: boolean) => void;
  onCanvasBoundsChange: (bounds: DocBounds | null) => void;
}

const SECURITY_POLICIES: readonly DocumentSecurityPolicy[] = [
  "isolated",
  "scriptsOnly",
  "trusted",
];

const READING_APPEARANCES: readonly ReadingAppearance[] = [
  "original",
  "sepia",
  "dark",
];

type PopoverElement = HTMLDivElement & {
  showPopover?: () => void;
  hidePopover?: () => void;
};

function useAnchoredPopover(
  overlayKey: "security" | "appearance" | "design",
  onOverlayChange: (key: string, open: boolean) => void,
) {
  const triggerRef = useRef<HTMLButtonElement | null>(null);
  const popoverRef = useRef<HTMLDivElement | null>(null);
  const isOpenRef = useRef(false);
  const onOverlayChangeRef = useRef(onOverlayChange);
  onOverlayChangeRef.current = onOverlayChange;

  const [isOpen, setIsOpen] = useState(false);

  useEffect(() => {
    const popoverEl = popoverRef.current;
    if (!popoverEl) {
      return;
    }

    const handleToggle = (event: Event) => {
      const toggleEvent = event as Event & { newState?: string };
      const nextOpen =
        toggleEvent.newState === "open" ||
        (toggleEvent.newState !== "closed" &&
          popoverEl.matches(":popover-open"));

      if (nextOpen) {
        if (!isOpenRef.current) {
          isOpenRef.current = true;
          onOverlayChangeRef.current(overlayKey, true);
        }
        setIsOpen(true);
        applyPopoverFallbackPosition(triggerRef.current, popoverEl, "end");
      } else {
        if (isOpenRef.current) {
          isOpenRef.current = false;
          onOverlayChangeRef.current(overlayKey, false);
        }
        setIsOpen(false);
      }
    };

    const handleResize = () => {
      if (isOpenRef.current && !supportsNativeAnchorPositioning()) {
        applyPopoverFallbackPosition(triggerRef.current, popoverEl, "end");
      }
    };

    popoverEl.addEventListener("toggle", handleToggle);
    window.addEventListener("resize", handleResize);

    return () => {
      popoverEl.removeEventListener("toggle", handleToggle);
      window.removeEventListener("resize", handleResize);
      if (isOpenRef.current) {
        isOpenRef.current = false;
        onOverlayChangeRef.current(overlayKey, false);
      }
    };
  }, [overlayKey]);

  const openPopover = useCallback(() => {
    const popoverEl = popoverRef.current as PopoverElement | null;
    if (!popoverEl) {
      return;
    }
    if (!isOpenRef.current) {
      isOpenRef.current = true;
      onOverlayChangeRef.current(overlayKey, true);
    }
    setIsOpen(true);
    try {
      popoverEl.showPopover?.();
    } catch {
      // Ignore if already open or Popover API unavailable
    }
    applyPopoverFallbackPosition(triggerRef.current, popoverEl, "end");
  }, [overlayKey]);

  const closePopover = useCallback(() => {
    const popoverEl = popoverRef.current as PopoverElement | null;
    if (!popoverEl) {
      return;
    }
    try {
      popoverEl.hidePopover?.();
    } catch {
      // Ignore if already closed
    }
  }, []);

  const togglePopover = useCallback(() => {
    if (isOpenRef.current) {
      closePopover();
    } else {
      openPopover();
    }
  }, [closePopover, openPopover]);

  return {
    triggerRef,
    popoverRef,
    isOpen,
    togglePopover,
    closePopover,
  };
}

function securityShieldIcon(
  policy: DocumentSecurityPolicy,
  isClean: boolean,
  size = 14,
) {
  const colorClass = isClean
    ? "folio-security-shield--clean"
    : `folio-security-shield--${policy}`;

  if (policy === "isolated") {
    return (
      <ShieldAlert
        size={size}
        className={`folio-security-shield ${colorClass}`}
        aria-hidden="true"
      />
    );
  }
  if (policy === "scriptsOnly") {
    return (
      <ShieldHalf
        size={size}
        className={`folio-security-shield ${colorClass}`}
        aria-hidden="true"
      />
    );
  }
  return (
    <ShieldCheck
      size={size}
      className={`folio-security-shield ${colorClass}`}
      aria-hidden="true"
    />
  );
}

function appearanceIcon(appearance: ReadingAppearance, size = 14) {
  switch (appearance) {
    case "original":
      return <Sun size={size} aria-hidden="true" />;
    case "sepia":
      return <BookOpen size={size} aria-hidden="true" />;
    case "dark":
      return <Moon size={size} aria-hidden="true" />;
  }
}

export function SplitWorkspace(props: SplitWorkspaceProps) {
  const {
    layoutMode,
    splitRatio,
    onSplitRatioChange,
    sourceEditorRef,
    initialSourceHtml,
    contentVersion,
    sourceFontSize,
    autoWrapLines,
    isVisualEditing,
    isDesignOverlayEnabled,
    readingProgress,
    readingAppearance,
    securityPolicy,
    securityReport,
    hasSavedFilePath,
    zoomLevel,
    language,
    layoutSyncTokens,
    onSyncSource,
    onStatsChange,
    onLocateInPreview,
    onFormatSource,
    onDirtyLocalEdit,
    onToggleVisualEditing,
    onSelectSecurityPolicy,
    onOpenSecurityReport,
    onSelectReadingAppearance,
    onSetDesignOverlay,
    onZoomOut,
    onZoomReset,
    onZoomIn,
    onOverlayChange,
    onCanvasBoundsChange,
  } = props;

  const workspaceRef = useRef<HTMLDivElement | null>(null);
  const canvasHostRef = useRef<HTMLDivElement | null>(null);

  const layoutModeRef = useRef(layoutMode);
  layoutModeRef.current = layoutMode;

  const onCanvasBoundsChangeRef = useRef(onCanvasBoundsChange);
  onCanvasBoundsChangeRef.current = onCanvasBoundsChange;

  const dragStateRef = useRef<{
    pointerId: number;
    startX: number;
    startRatio: number;
    availableWidth: number;
  } | null>(null);
  const [isDraggingDivider, setIsDraggingDivider] = useState(false);

  const securityPopover = useAnchoredPopover("security", onOverlayChange);
  const appearancePopover = useAnchoredPopover("appearance", onOverlayChange);
  const designPopover = useAnchoredPopover("design", onOverlayChange);

  const showSource = layoutMode !== "read";
  const showCanvas = layoutMode !== "source";
  const isSplit = layoutMode === "split";
  const isSecurityClean = securityReport.findings.length === 0;

  const syncCanvasBounds = useCallback(() => {
    if (layoutModeRef.current === "source" || !canvasHostRef.current) {
      onCanvasBoundsChangeRef.current(null);
      return;
    }
    const rect = canvasHostRef.current.getBoundingClientRect();
    onCanvasBoundsChangeRef.current(normalizeCanvasBounds(rect));
  }, []);

  useEffect(() => {
    const hostEl = canvasHostRef.current;
    const workspaceEl = workspaceRef.current;
    let observer: ResizeObserver | null = null;

    if (typeof ResizeObserver !== "undefined") {
      observer = new ResizeObserver(() => {
        syncCanvasBounds();
      });
      if (hostEl) {
        observer.observe(hostEl);
      }
      if (workspaceEl) {
        observer.observe(workspaceEl);
      }
    }

    window.addEventListener("resize", syncCanvasBounds);
    return () => {
      observer?.disconnect();
      window.removeEventListener("resize", syncCanvasBounds);
    };
  }, [syncCanvasBounds]);

  useLayoutEffect(() => {
    syncCanvasBounds();
    const rafId = window.requestAnimationFrame(() => {
      syncCanvasBounds();
    });
    return () => {
      window.cancelAnimationFrame(rafId);
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [layoutMode, splitRatio, syncCanvasBounds, ...layoutSyncTokens]);

  const handleDividerKeyDown = (
    event: ReactKeyboardEvent<HTMLDivElement>,
  ) => {
    const availableWidth =
      workspaceRef.current?.getBoundingClientRect().width ?? 0;

    if (event.key === "ArrowLeft") {
      event.preventDefault();
      onSplitRatioChange(
        SplitLayoutMath.ratioFromDrag(splitRatio, -24, availableWidth),
      );
    } else if (event.key === "ArrowRight") {
      event.preventDefault();
      onSplitRatioChange(
        SplitLayoutMath.ratioFromDrag(splitRatio, 24, availableWidth),
      );
    } else if (event.key === "Home") {
      event.preventDefault();
      onSplitRatioChange(SplitLayoutMath.DEFAULT_RATIO);
    }
  };

  const handleDividerPointerDown = (
    event: ReactPointerEvent<HTMLDivElement>,
  ) => {
    if (event.button !== 0) {
      return;
    }
    event.preventDefault();
    const availableWidth =
      workspaceRef.current?.getBoundingClientRect().width ?? 0;
    dragStateRef.current = {
      pointerId: event.pointerId,
      startX: event.clientX,
      startRatio: splitRatio,
      availableWidth,
    };
    setIsDraggingDivider(true);
    try {
      event.currentTarget.setPointerCapture(event.pointerId);
    } catch {
      // Ignore if pointer capture is unavailable
    }
  };

  const handleDividerPointerMove = (
    event: ReactPointerEvent<HTMLDivElement>,
  ) => {
    const drag = dragStateRef.current;
    if (!drag || drag.pointerId !== event.pointerId) {
      return;
    }
    const deltaX = event.clientX - drag.startX;
    onSplitRatioChange(
      SplitLayoutMath.ratioFromDrag(
        drag.startRatio,
        deltaX,
        drag.availableWidth,
      ),
    );
  };

  const finishDividerDrag = (event: ReactPointerEvent<HTMLDivElement>) => {
    const drag = dragStateRef.current;
    if (!drag || drag.pointerId !== event.pointerId) {
      return;
    }
    dragStateRef.current = null;
    setIsDraggingDivider(false);
    try {
      if (event.currentTarget.hasPointerCapture(event.pointerId)) {
        event.currentTarget.releasePointerCapture(event.pointerId);
      }
    } catch {
      // Ignore
    }
  };

  const sourcePaneStyle = !showSource
    ? { display: "none" }
    : isSplit
      ? {
          width: `calc(${(splitRatio * 100).toFixed(4)}% - 0.5px)`,
          flex: "0 0 auto",
        }
      : {
          flex: "1 1 100%",
          width: "100%",
        };

  const domainCount = securityReport.externalDomains.length;
  const securityHeaderSub =
    domainCount > 0
      ? t(
          `涉及 ${domainCount} 个外部域名`,
          `${domainCount} external domain${domainCount === 1 ? "" : "s"}`,
          language,
        )
      : isSecurityClean
        ? t("纯静态安全内容", "Pure static safe content", language)
        : "";

  return (
    <div ref={workspaceRef} className="folio-split-workspace">
      {/* Source Pane (always kept mounted to preserve CM6 undo stack & scroll) */}
      <section
        className="folio-source-pane"
        aria-label={t("源码编辑器", "Source Editor", language)}
        aria-hidden={!showSource}
        style={sourcePaneStyle}
      >
        <div className="folio-pane-header">
          <div className="folio-pane-header-left">
            <Code2
              size={13}
              className="folio-pane-header-icon"
              aria-hidden="true"
            />
            <span className="folio-pane-header-label">HTML</span>
          </div>

          <div className="folio-pane-header-right">
            <button
              type="button"
              className="folio-btn folio-pane-format-btn"
              title={t(
                "格式化 HTML (对齐缩进)",
                "Format HTML (Indent & Align)",
                language,
              )}
              aria-label={t("格式化 HTML", "Format HTML", language)}
              onClick={onFormatSource}
            >
              {t("格式化", "Format", language)}
            </button>
            <span className="folio-pane-header-meta">
              {t("源码", "Source", language)}
            </span>
          </div>
        </div>

        <SourceEditor
          ref={sourceEditorRef as RefObject<SourceEditorHandle>}
          initialHtml={initialSourceHtml}
          contentVersion={contentVersion}
          sourceFontSize={sourceFontSize}
          autoWrapLines={autoWrapLines}
          language={language}
          visible={showSource}
          onSyncSource={onSyncSource}
          onStatsChange={onStatsChange}
          onLocateInPreview={onLocateInPreview}
          onFormatSource={onFormatSource}
          onDirtyLocalEdit={onDirtyLocalEdit}
        />
      </section>

      {/* Split Divider */}
      {isSplit && (
        <div
          role="separator"
          aria-orientation="vertical"
          tabIndex={0}
          aria-label={t("调整分屏比例", "Resize split panes", language)}
          aria-valuemin={20}
          aria-valuemax={80}
          aria-valuenow={Math.round(splitRatio * 100)}
          className={`folio-split-divider${isDraggingDivider ? " is-dragging" : ""}`}
          onKeyDown={handleDividerKeyDown}
        >
          <div className="folio-split-divider-line" aria-hidden="true" />
          <div className="folio-split-divider-grip" aria-hidden="true" />
          <div
            className="folio-split-divider-hit"
            onPointerDown={handleDividerPointerDown}
            onPointerMove={handleDividerPointerMove}
            onPointerUp={finishDividerDrag}
            onPointerCancel={finishDividerDrag}
            onDoubleClick={() =>
              onSplitRatioChange(SplitLayoutMath.DEFAULT_RATIO)
            }
          />
        </div>
      )}

      {/* Canvas Pane */}
      <section
        className="folio-canvas-pane"
        aria-label={t("文档画布", "Document Canvas", language)}
        aria-hidden={!showCanvas}
        style={showCanvas ? undefined : { display: "none" }}
      >
        <div className="folio-pane-header">
          <div className="folio-pane-header-left">
            <span
              className={`folio-canvas-status${isVisualEditing ? " is-editing" : ""}`}
            >
              {isVisualEditing ? (
                <PencilLine size={13} aria-hidden="true" />
              ) : (
                <Eye size={13} aria-hidden="true" />
              )}
              <span>
                {isVisualEditing
                  ? t("编辑中", "Editing", language)
                  : t("只读预览", "Preview", language)}
              </span>
            </span>

            {!isVisualEditing && readingProgress >= 0.01 && (
              <span className="folio-canvas-progress">
                · {Math.round(readingProgress * 100)}%
              </span>
            )}
          </div>

          <div className="folio-pane-header-right">
            <button
              type="button"
              className={`folio-canvas-edit-cta${isVisualEditing ? " is-editing" : ""}`}
              aria-pressed={isVisualEditing}
              aria-label={
                isVisualEditing
                  ? t("完成编辑", "Done Editing", language)
                  : t("编辑正文", "Edit Body", language)
              }
              title={
                isVisualEditing
                  ? t(
                      `退出可视化编辑回到只读阅读 (${SHORTCUTS.toggleEdit})`,
                      `Exit visual editing and return to read-only (${SHORTCUTS.toggleEdit})`,
                      language,
                    )
                  : t(
                      `进入可视化编辑修改正文 (${SHORTCUTS.toggleEdit})`,
                      `Enter visual editing to modify body (${SHORTCUTS.toggleEdit})`,
                      language,
                    )
              }
              onClick={onToggleVisualEditing}
            >
              {isVisualEditing ? (
                <CheckCircle2 size={13} aria-hidden="true" />
              ) : (
                <SquarePen size={13} aria-hidden="true" />
              )}
              <span>
                {isVisualEditing
                  ? t("完成编辑", "Done", language)
                  : t("编辑正文", "Edit", language)}
              </span>
              <span className="folio-canvas-edit-kbd">
                {SHORTCUTS.toggleEdit}
              </span>
            </button>

            <span className="folio-pane-header-sep" aria-hidden="true" />

            <div className="folio-canvas-popover-group">
              {/* 1. Security Status Popover */}
              <button
                ref={securityPopover.triggerRef}
                type="button"
                className={`folio-icon-btn folio-canvas-tool-btn folio-security-anchor${securityPopover.isOpen ? " is-active" : ""}`}
                aria-expanded={securityPopover.isOpen}
                aria-label={t("安全模式", "Security Mode", language)}
                title={t(
                  `安全模式：${securityPolicyTitle(securityPolicy, language)}（点击切换或查看扫描报告）`,
                  `Security Mode: ${securityPolicyTitle(securityPolicy, language)} (Click to switch or view report)`,
                  language,
                )}
                onClick={securityPopover.togglePopover}
              >
                {securityShieldIcon(securityPolicy, isSecurityClean, 14)}
              </button>

              <div
                ref={securityPopover.popoverRef}
                className="folio-popover folio-popover--align-end folio-security-popover"
                {...({ popover: "auto" } as Record<string, string>)}
              >
                <div className="folio-popover-header">
                  <span className="folio-popover-header-icon">
                    {securityShieldIcon(securityPolicy, isSecurityClean, 16)}
                  </span>
                  <div className="folio-popover-header-text">
                    <div className="folio-popover-title">
                      {securitySummaryTitle(
                        securityReport.highestSeverity,
                        language,
                      )}
                    </div>
                    {securityHeaderSub && (
                      <div className="folio-popover-subtitle">
                        {securityHeaderSub}
                      </div>
                    )}
                  </div>
                </div>

                <hr aria-hidden="true" className="folio-popover-sep" />

                <div className="folio-popover-options">
                  {SECURITY_POLICIES.map((policy) => {
                    const isSelected = policy === securityPolicy;
                    return (
                      <button
                        key={policy}
                        type="button"
                        className={`folio-popover-option${isSelected ? " is-selected" : ""}`}
                        onClick={() => {
                          securityPopover.closePopover();
                          onSelectSecurityPolicy(policy, hasSavedFilePath);
                        }}
                      >
                        <span className="folio-popover-option-icon">
                          {securityShieldIcon(policy, false, 14)}
                        </span>
                        <span className="folio-popover-option-body">
                          <span className="folio-popover-option-head">
                            <span className="folio-popover-option-title">
                              {securityPolicyTitle(policy, language)}
                            </span>
                            {isSelected && (
                              <Check
                                size={13}
                                className="folio-popover-check"
                                aria-hidden="true"
                              />
                            )}
                          </span>
                          <span className="folio-popover-option-desc">
                            {securityPolicyDescription(policy, language)}
                          </span>
                        </span>
                      </button>
                    );
                  })}
                </div>

                <hr aria-hidden="true" className="folio-popover-sep" />

                <button
                  type="button"
                  className="folio-popover-footer-btn"
                  onClick={() => {
                    securityPopover.closePopover();
                    onOpenSecurityReport();
                  }}
                >
                  <span>
                    {t(
                      "查看详细扫描报告…",
                      "View Detailed Report…",
                      language,
                    )}
                  </span>
                  <ChevronRight size={13} aria-hidden="true" />
                </button>
              </div>

              {/* 2. Reading Appearance Popover */}
              <button
                ref={appearancePopover.triggerRef}
                type="button"
                className={`folio-icon-btn folio-canvas-tool-btn folio-appearance-anchor${appearancePopover.isOpen || readingAppearance !== "original" ? " is-active" : ""}`}
                data-appearance={readingAppearance}
                aria-expanded={appearancePopover.isOpen}
                aria-label={t("阅读护眼主题", "Reading Theme", language)}
                title={t(
                  `阅读护眼主题：${readingAppearanceTitle(readingAppearance, language)}（纯视图，不修改源码）`,
                  `Reading Theme: ${readingAppearanceTitle(readingAppearance, language)} (View only, does not modify source)`,
                  language,
                )}
                onClick={appearancePopover.togglePopover}
              >
                {appearanceIcon(readingAppearance, 14)}
              </button>

              <div
                ref={appearancePopover.popoverRef}
                className="folio-popover folio-popover--align-end folio-appearance-popover"
                {...({ popover: "auto" } as Record<string, string>)}
              >
                <div className="folio-popover-header">
                  <span className="folio-popover-header-icon folio-popover-header-icon--accent">
                    <Sparkles size={15} aria-hidden="true" />
                  </span>
                  <div className="folio-popover-header-text">
                    <div className="folio-popover-title">
                      {t("阅读显示模式", "Reading Appearance", language)}
                    </div>
                    <div className="folio-popover-subtitle">
                      {t(
                        "仅改变视图显示，不修改源码",
                        "View only, source untouched",
                        language,
                      )}
                    </div>
                  </div>
                </div>

                <hr aria-hidden="true" className="folio-popover-sep" />

                <div className="folio-popover-options">
                  {READING_APPEARANCES.map((appearance) => {
                    const isSelected = appearance === readingAppearance;
                    return (
                      <button
                        key={appearance}
                        type="button"
                        className={`folio-popover-option folio-appearance-option${isSelected ? " is-selected" : ""}`}
                        onClick={() => {
                          appearancePopover.closePopover();
                          onSelectReadingAppearance(appearance);
                        }}
                      >
                        <span
                          className={`folio-appearance-swatch folio-appearance-swatch--${appearance}${isSelected ? " is-selected" : ""}`}
                          aria-hidden="true"
                        >
                          {appearanceIcon(appearance, 14)}
                        </span>
                        <span className="folio-popover-option-body">
                          <span className="folio-popover-option-head">
                            <span className="folio-popover-option-title">
                              {readingAppearanceTitle(appearance, language)}
                            </span>
                            {isSelected && (
                              <Check
                                size={13}
                                className="folio-popover-check"
                                aria-hidden="true"
                              />
                            )}
                          </span>
                          <span className="folio-popover-option-desc">
                            {readingAppearanceSubtitle(appearance, language)}
                          </span>
                        </span>
                      </button>
                    );
                  })}
                </div>
              </div>

              {/* 3. Design Overlay / Box Model Popover */}
              <button
                ref={designPopover.triggerRef}
                type="button"
                className={`folio-icon-btn folio-canvas-tool-btn folio-design-anchor${designPopover.isOpen || isDesignOverlayEnabled ? " is-active" : ""}`}
                aria-expanded={designPopover.isOpen}
                aria-label={t(
                  "元素线框与盒模型",
                  "Element Wireframe & Box Model",
                  language,
                )}
                title={t(
                  `元素线框与盒模型：${isDesignOverlayEnabled ? "已开启" : "已关闭"}（点击打开设置与说明 · ${SHORTCUTS.designOverlay}）`,
                  `Element Wireframe & Box Model: ${isDesignOverlayEnabled ? "On" : "Off"} (Click for settings & guide · ${SHORTCUTS.designOverlay})`,
                  language,
                )}
                onClick={designPopover.togglePopover}
              >
                <SquareDashed size={14} aria-hidden="true" />
              </button>

              <div
                ref={designPopover.popoverRef}
                className="folio-popover folio-popover--align-end folio-design-popover"
                {...({ popover: "auto" } as Record<string, string>)}
              >
                <div className="folio-popover-header">
                  <span
                    className={`folio-popover-header-icon${isDesignOverlayEnabled ? " folio-popover-header-icon--accent" : ""}`}
                  >
                    <SquareDashed size={15} aria-hidden="true" />
                  </span>
                  <div className="folio-popover-header-text">
                    <div className="folio-popover-title">
                      {t(
                        "元素线框与盒模型",
                        "Element Wireframe & Box Model",
                        language,
                      )}
                    </div>
                    <div className="folio-popover-subtitle">
                      {SHORTCUTS.designOverlay}
                    </div>
                  </div>
                  <span
                    className={`folio-design-pill${isDesignOverlayEnabled ? " is-on" : ""}`}
                  >
                    <span className="folio-design-dot" aria-hidden="true" />
                    <span>
                      {isDesignOverlayEnabled
                        ? t("已开启", "On", language)
                        : t("已关闭", "Off", language)}
                    </span>
                  </span>
                </div>

                <hr aria-hidden="true" className="folio-popover-sep" />

                <label className="folio-design-switch-row">
                  <span className="folio-design-switch-text">
                    <span className="folio-popover-option-title">
                      {t(
                        "开启画布元素检查",
                        "Enable Element Inspection",
                        language,
                      )}
                    </span>
                    <span className="folio-popover-option-desc">
                      {t(
                        "阅读、编辑与分屏预览均适用",
                        "Works in Read, Edit & Split views",
                        language,
                      )}
                    </span>
                  </span>
                  <input
                    type="checkbox"
                    role="switch"
                    {...({ switch: "" } as Record<string, string>)}
                    className="folio-switch"
                    checked={isDesignOverlayEnabled}
                    onChange={(event) =>
                      onSetDesignOverlay(event.target.checked, true)
                    }
                  />
                </label>

                <hr aria-hidden="true" className="folio-popover-sep" />

                <div className="folio-design-legend">
                  <div className="folio-design-legend-item">
                    <span
                      className="folio-design-swatch folio-design-swatch--hover"
                      aria-hidden="true"
                    />
                    <div className="folio-design-legend-text">
                      <div className="folio-popover-option-title">
                        {t("悬停轮廓", "Hover Outline", language)}
                      </div>
                      <div className="folio-popover-option-desc">
                        {t(
                          "移动鼠标即可实时显示元素边界与标签类名",
                          "Hover anywhere to inspect element bounds and tag/class",
                          language,
                        )}
                      </div>
                    </div>
                  </div>

                  <div className="folio-design-legend-item">
                    <span
                      className="folio-design-swatch folio-design-swatch--box"
                      aria-hidden="true"
                    >
                      <span className="folio-design-swatch--box-inner" />
                    </span>
                    <div className="folio-design-legend-text">
                      <div className="folio-popover-option-title">
                        {t(
                          "Padding / Margin 盒模型",
                          "Padding / Margin Box Model",
                          language,
                        )}
                      </div>
                      <div className="folio-popover-option-desc">
                        {t(
                          "点击元素展示四边内外边距色带与像素宽高",
                          "Click an element to visualize padding/margin bands & pixel dimensions",
                          language,
                        )}
                      </div>
                    </div>
                  </div>

                  <div className="folio-design-legend-item">
                    <span
                      className="folio-design-swatch folio-design-swatch--breadcrumb"
                      aria-hidden="true"
                    >
                      <Layers size={12} />
                    </span>
                    <div className="folio-design-legend-text">
                      <div className="folio-popover-option-title">
                        {t(
                          "面包屑点选父容器",
                          "Breadcrumb Parent Selector",
                          language,
                        )}
                      </div>
                      <div className="folio-popover-option-desc">
                        {t(
                          `点击底栏面包屑可向上锁定父卡片，配合右侧检查器（${SHORTCUTS.inspector}）精确调参`,
                          "Click bottom breadcrumbs to lock parent containers and inspect styles",
                          language,
                        )}
                      </div>
                    </div>
                  </div>
                </div>

                <hr aria-hidden="true" className="folio-popover-sep" />

                <div className="folio-design-note">
                  {t(
                    "默认关闭以保持纯净阅读；分屏模式下按住 Ctrl 定位源码时会自动暂隐。",
                    "Off by default for distraction-free reading. Automatically yields to Ctrl-inspect in Split view.",
                    language,
                  )}
                </div>
              </div>
            </div>

            <span className="folio-pane-header-sep" aria-hidden="true" />

            {/* Zoom Controls */}
            <div className="folio-canvas-zoom-group">
              <button
                type="button"
                className="folio-icon-btn folio-canvas-zoom-icon-btn"
                aria-label={t("缩小", "Zoom Out", language)}
                title={t(
                  `缩小 (${SHORTCUTS.zoomOut})`,
                  `Zoom Out (${SHORTCUTS.zoomOut})`,
                  language,
                )}
                onClick={onZoomOut}
              >
                <Minus size={12} aria-hidden="true" />
              </button>

              <button
                type="button"
                className="folio-canvas-zoom-btn"
                aria-label={t("恢复 100% 缩放", "Reset Zoom to 100%", language)}
                title={t(
                  `恢复 100% (${SHORTCUTS.zoomReset})`,
                  `Reset to 100% (${SHORTCUTS.zoomReset})`,
                  language,
                )}
                onClick={onZoomReset}
              >
                {ZoomMath.percentageString(zoomLevel)}
              </button>

              <button
                type="button"
                className="folio-icon-btn folio-canvas-zoom-icon-btn"
                aria-label={t("放大", "Zoom In", language)}
                title={t(
                  `放大 (${SHORTCUTS.zoomIn})`,
                  `Zoom In (${SHORTCUTS.zoomIn})`,
                  language,
                )}
                onClick={onZoomIn}
              >
                <Plus size={12} aria-hidden="true" />
              </button>
            </div>
          </div>
        </div>

        <div ref={canvasHostRef} className="folio-canvas-host" />
      </section>
    </div>
  );
}

export default SplitWorkspace;
