import { useCallback, useEffect, useId, useRef, useState } from "react";
import {
  Bookmark,
  CheckCircle2,
  ChevronDown,
  ChevronUp,
  Clock,
  Code2,
  Columns2,
  FileSearch,
  Flag,
  History,
  Link2,
  Plus,
  RotateCcw,
  Trash2,
  Unlink2,
  X,
} from "lucide-react";
import { resolveIsChinese, snapshotKindTitle, t } from "../l10n.ts";
import { computeHtmlDiff } from "../tauriApi.ts";
import type {
  HTMLDiffResult,
  VersionSnapshot,
  VersionSnapshotKind,
  VersionSnapshotSaveOutcome,
} from "../types.ts";
import { injectPreviewCsp, useModalDialog } from "../utils/modalDialog.ts";
import {
  computeProportionalScrollTarget,
  computeSha256Hex,
  formatHunkHeader,
  formatRelativeTime,
  formatSnapshotBytes,
  formatSnapshotDateTime,
  nextSelectedSnapshotAfterDelete,
  selectTargetSnapshotId,
} from "./versionHistoryUtils.ts";

export type VersionCompareTab = "sourceDiff" | "visualDiff";
export type SourceDiffScope = "hunksOnly" | "fullSource";

export interface VersionHistoryModalProps {
  open: boolean;
  documentTitle: string;
  hasSavedFilePath: boolean;
  language: string;
  onCaptureCurrentHtml: () => Promise<string>;
  onRefreshSnapshots: () => Promise<VersionSnapshot[]>;
  onLoadSnapshotHtml: (id: string) => Promise<string | null>;
  onCreateManualSnapshot: (
    label: string | null,
  ) => Promise<VersionSnapshotSaveOutcome | null>;
  onDeleteSnapshot: (id: string) => Promise<void>;
  onRestoreSnapshot: (id: string) => Promise<boolean>;
  onClose: () => void;
}

const EMPTY_DIFF_RESULT: HTMLDiffResult = {
  allLines: [],
  hunks: [],
  stats: {
    addedLines: 0,
    removedLines: 0,
    unchangedLines: 0,
    hunkCount: 0,
  },
};

function renderKindIcon(kind: VersionSnapshotKind) {
  switch (kind) {
    case "initial":
      return <Flag size={10} aria-hidden="true" />;
    case "autoSave":
      return <Clock size={10} aria-hidden="true" />;
    case "manual":
      return <Bookmark size={10} aria-hidden="true" />;
    case "preRestore":
      return <RotateCcw size={10} aria-hidden="true" />;
  }
}

export function VersionHistoryModal(props: VersionHistoryModalProps) {
  const {
    open,
    documentTitle,
    hasSavedFilePath,
    language,
    onCaptureCurrentHtml,
    onRefreshSnapshots,
    onLoadSnapshotHtml,
    onCreateManualSnapshot,
    onDeleteSnapshot,
    onRestoreSnapshot,
    onClose,
  } = props;

  const dialogRef = useRef<HTMLDialogElement | null>(null);
  const titleId = useId();
  const noteInputRef = useRef<HTMLInputElement | null>(null);
  const cancelRestoreBtnRef = useRef<HTMLButtonElement | null>(null);

  const [snapshots, setSnapshots] = useState<VersionSnapshot[]>([]);
  const [selectedSnapshotId, setSelectedSnapshotId] = useState<string | null>(
    null,
  );
  const [compareTab, setCompareTab] = useState<VersionCompareTab>("sourceDiff");
  const [sourceDiffScope, setSourceDiffScope] =
    useState<SourceDiffScope>("hunksOnly");
  const [currentHtml, setCurrentHtml] = useState<string>("");
  const [currentSha256, setCurrentSha256] = useState<string | null>(null);
  const [selectedSnapshotHtml, setSelectedSnapshotHtml] = useState<string>("");
  const [diffResult, setDiffResult] =
    useState<HTMLDiffResult>(EMPTY_DIFF_RESULT);
  const [isComputingDiff, setIsComputingDiff] = useState<boolean>(false);
  const [activeHunkIndex, setActiveHunkIndex] = useState<number>(0);

  const [isShowingCreateNote, setIsShowingCreateNote] =
    useState<boolean>(false);
  const [snapshotNoteDraft, setSnapshotNoteDraft] = useState<string>("");
  const [isCreatingSnapshot, setIsCreatingSnapshot] = useState<boolean>(false);
  const [feedbackMessage, setFeedbackMessage] = useState<string | null>(null);

  const [isConfirmingRestore, setIsConfirmingRestore] =
    useState<boolean>(false);
  const [isRestoring, setIsRestoring] = useState<boolean>(false);
  const [isVisualScrollSyncEnabled, setIsVisualScrollSyncEnabled] =
    useState<boolean>(true);
  const [nowSeconds, setNowSeconds] = useState<number>(() =>
    Math.floor(Date.now() / 1000),
  );

  const diffGenRef = useRef<number>(0);
  const feedbackTimerRef = useRef<number | null>(null);
  const hunkHeaderRefs = useRef<Map<number, HTMLDivElement>>(new Map());

  const leftFrameRef = useRef<HTMLIFrameElement | null>(null);
  const rightFrameRef = useRef<HTMLIFrameElement | null>(null);
  const scrollCleanupsRef = useRef<{
    left: (() => void) | null;
    right: (() => void) | null;
  }>({ left: null, right: null });
  const suppressUntilRef = useRef<{ left: number; right: number }>({
    left: 0,
    right: 0,
  });
  const rafPendingRef = useRef<{ left: boolean; right: boolean }>({
    left: false,
    right: false,
  });

  const isOpenRef = useRef<boolean>(open);
  isOpenRef.current = open;

  const isVisualScrollSyncEnabledRef = useRef<boolean>(
    isVisualScrollSyncEnabled,
  );
  isVisualScrollSyncEnabledRef.current = isVisualScrollSyncEnabled;

  const callbacksRef = useRef({
    onCaptureCurrentHtml,
    onRefreshSnapshots,
    onLoadSnapshotHtml,
    onCreateManualSnapshot,
    onDeleteSnapshot,
    onRestoreSnapshot,
    onClose,
  });
  callbacksRef.current = {
    onCaptureCurrentHtml,
    onRefreshSnapshots,
    onLoadSnapshotHtml,
    onCreateManualSnapshot,
    onDeleteSnapshot,
    onRestoreSnapshot,
    onClose,
  };

  useModalDialog(dialogRef, open, true, onClose);

  const clearFeedbackTimer = useCallback(() => {
    if (feedbackTimerRef.current !== null) {
      window.clearTimeout(feedbackTimerRef.current);
      feedbackTimerRef.current = null;
    }
  }, []);

  const showFeedback = useCallback(
    (message: string) => {
      clearFeedbackTimer();
      setFeedbackMessage(message);
      feedbackTimerRef.current = window.setTimeout(() => {
        feedbackTimerRef.current = null;
        setFeedbackMessage(null);
      }, 2500);
    },
    [clearFeedbackTimer],
  );

  const cleanupAllScrollListeners = useCallback(() => {
    scrollCleanupsRef.current.left?.();
    scrollCleanupsRef.current.left = null;
    scrollCleanupsRef.current.right?.();
    scrollCleanupsRef.current.right = null;
    rafPendingRef.current.left = false;
    rafPendingRef.current.right = false;
  }, []);

  const recomputeDiff = useCallback(
    async (
      targetId: string | null,
      newHtml: string,
      cancelledCheck?: () => boolean,
    ) => {
      const gen = ++diffGenRef.current;
      const isStale = () =>
        diffGenRef.current !== gen ||
        !isOpenRef.current ||
        (cancelledCheck ? cancelledCheck() : false);

      if (!targetId) {
        setSelectedSnapshotHtml("");
        setDiffResult(EMPTY_DIFF_RESULT);
        setActiveHunkIndex(0);
        setIsComputingDiff(false);
        return;
      }

      setIsComputingDiff(true);
      try {
        const oldHtml = await callbacksRef.current.onLoadSnapshotHtml(targetId);
        if (isStale()) {
          return;
        }
        if (oldHtml === null) {
          setSelectedSnapshotHtml("");
          setDiffResult(EMPTY_DIFF_RESULT);
          setActiveHunkIndex(0);
          setIsComputingDiff(false);
          return;
        }
        const diff = await computeHtmlDiff(oldHtml, newHtml, 3);
        if (isStale()) {
          return;
        }
        setSelectedSnapshotHtml(oldHtml);
        setDiffResult(diff);
        setActiveHunkIndex(0);
        setIsComputingDiff(false);
      } catch {
        if (isStale()) {
          return;
        }
        setSelectedSnapshotHtml("");
        setDiffResult(EMPTY_DIFF_RESULT);
        setActiveHunkIndex(0);
        setIsComputingDiff(false);
      }
    },
    [],
  );

  useEffect(() => {
    if (!open) {
      diffGenRef.current += 1;
      clearFeedbackTimer();
      cleanupAllScrollListeners();
      setIsConfirmingRestore(false);
      setIsShowingCreateNote(false);
      setIsRestoring(false);
      setFeedbackMessage(null);
      return;
    }

    let cancelled = false;
    setCompareTab("sourceDiff");
    setSourceDiffScope("hunksOnly");
    setIsShowingCreateNote(false);
    setSnapshotNoteDraft("");
    setIsConfirmingRestore(false);
    setIsRestoring(false);
    setFeedbackMessage(null);
    setActiveHunkIndex(0);
    setSelectedSnapshotHtml("");
    setDiffResult(EMPTY_DIFF_RESULT);
    setIsComputingDiff(true);
    setNowSeconds(Math.floor(Date.now() / 1000));

    void Promise.all([
      callbacksRef.current.onCaptureCurrentHtml(),
      callbacksRef.current.onRefreshSnapshots(),
    ])
      .then(async ([capturedHtml, freshSnapshots]) => {
        if (cancelled) {
          return;
        }
        const sha = await computeSha256Hex(capturedHtml);
        if (cancelled) {
          return;
        }
        const normalizedSha = sha.length > 0 ? sha : null;
        setCurrentHtml(capturedHtml);
        setCurrentSha256(normalizedSha);
        setSnapshots(freshSnapshots);
        setNowSeconds(Math.floor(Date.now() / 1000));

        const targetId = selectTargetSnapshotId(
          freshSnapshots,
          null,
          normalizedSha,
        );
        setSelectedSnapshotId(targetId);
        await recomputeDiff(targetId, capturedHtml, () => cancelled);
      })
      .catch(() => {
        if (!cancelled) {
          setIsComputingDiff(false);
        }
      });

    return () => {
      cancelled = true;
      diffGenRef.current += 1;
      clearFeedbackTimer();
      cleanupAllScrollListeners();
    };
  }, [open, clearFeedbackTimer, cleanupAllScrollListeners, recomputeDiff]);

  useEffect(() => {
    if (!open || compareTab !== "visualDiff") {
      cleanupAllScrollListeners();
    }
  }, [open, compareTab, cleanupAllScrollListeners]);

  useEffect(() => {
    if (!open || selectedSnapshotId === null) {
      scrollCleanupsRef.current.left?.();
      scrollCleanupsRef.current.left = null;
    }
  }, [open, selectedSnapshotId]);

  useEffect(() => {
    if (isShowingCreateNote) {
      noteInputRef.current?.focus();
    }
  }, [isShowingCreateNote]);

  useEffect(() => {
    if (isConfirmingRestore) {
      cancelRestoreBtnRef.current?.focus();
    }
  }, [isConfirmingRestore]);

  const attachScrollSync = useCallback((pane: "left" | "right") => {
    scrollCleanupsRef.current[pane]?.();
    scrollCleanupsRef.current[pane] = null;

    const frame =
      pane === "left" ? leftFrameRef.current : rightFrameRef.current;
    const win = frame?.contentWindow;
    if (!win) {
      return;
    }

    const handleScroll = () => {
      if (!isVisualScrollSyncEnabledRef.current) {
        return;
      }
      if (Date.now() < suppressUntilRef.current[pane]) {
        return;
      }
      if (rafPendingRef.current[pane]) {
        return;
      }
      rafPendingRef.current[pane] = true;

      window.requestAnimationFrame(() => {
        rafPendingRef.current[pane] = false;
        if (!isVisualScrollSyncEnabledRef.current) {
          return;
        }
        if (Date.now() < suppressUntilRef.current[pane]) {
          return;
        }

        const srcDocEl = win.document.documentElement;
        const srcBody = win.document.body;
        const srcScrollHeight = Math.max(
          srcDocEl?.scrollHeight ?? 0,
          srcBody?.scrollHeight ?? 0,
        );
        const srcClientHeight =
          win.innerHeight || srcDocEl?.clientHeight || 0;
        const srcScrollTop = win.scrollY ?? srcDocEl?.scrollTop ?? 0;

        const targetPane = pane === "left" ? "right" : "left";
        const targetFrame =
          targetPane === "left" ? leftFrameRef.current : rightFrameRef.current;
        const targetWin = targetFrame?.contentWindow;
        if (!targetWin) {
          return;
        }

        const tgtDocEl = targetWin.document.documentElement;
        const tgtBody = targetWin.document.body;
        const tgtScrollHeight = Math.max(
          tgtDocEl?.scrollHeight ?? 0,
          tgtBody?.scrollHeight ?? 0,
        );
        const tgtClientHeight =
          targetWin.innerHeight || tgtDocEl?.clientHeight || 0;

        const targetTop = computeProportionalScrollTarget(
          srcScrollTop,
          srcScrollHeight,
          srcClientHeight,
          tgtScrollHeight,
          tgtClientHeight,
        );

        suppressUntilRef.current[targetPane] = Date.now() + 90;
        targetWin.scrollTo({
          top: targetTop,
          left: 0,
          behavior: "instant" as ScrollBehavior,
        });
      });
    };

    win.addEventListener("scroll", handleScroll, { passive: true });
    scrollCleanupsRef.current[pane] = () => {
      try {
        win.removeEventListener("scroll", handleScroll);
      } catch {
        // Ignore if iframe already detached
      }
    };
  }, []);

  const handleSelectSnapshot = (id: string) => {
    setIsConfirmingRestore(false);
    if (selectedSnapshotId === id) {
      return;
    }
    setSelectedSnapshotId(id);
    void recomputeDiff(id, currentHtml);
  };

  const handleCreateManualSnapshot = async () => {
    if (!hasSavedFilePath || isCreatingSnapshot) {
      return;
    }
    setIsCreatingSnapshot(true);
    const trimmed = snapshotNoteDraft.trim();
    const note = trimmed.length > 0 ? trimmed : null;
    try {
      const outcome = await callbacksRef.current.onCreateManualSnapshot(note);
      if (!isOpenRef.current) {
        return;
      }
      setIsShowingCreateNote(false);
      setSnapshotNoteDraft("");

      if (outcome?.outcome === "created") {
        showFeedback(t("已创建手动快照", "Manual snapshot created", language));
      } else if (outcome?.outcome === "deduplicated") {
        showFeedback(
          t(
            "内容未变化，已是最新快照",
            "No changes, already at latest snapshot",
            language,
          ),
        );
      } else {
        showFeedback(t("保存快照失败", "Failed to save snapshot", language));
        return;
      }

      const freshSnapshots = await callbacksRef.current.onRefreshSnapshots();
      if (!isOpenRef.current) {
        return;
      }
      setSnapshots(freshSnapshots);
      setNowSeconds(Math.floor(Date.now() / 1000));
      const nextId = selectTargetSnapshotId(
        freshSnapshots,
        outcome.snapshot.id,
        currentSha256,
      );
      setSelectedSnapshotId(nextId);
      setIsConfirmingRestore(false);
      await recomputeDiff(nextId, currentHtml);
    } catch {
      if (isOpenRef.current) {
        setIsShowingCreateNote(false);
        setSnapshotNoteDraft("");
        showFeedback(t("保存快照失败", "Failed to save snapshot", language));
      }
    } finally {
      if (isOpenRef.current) {
        setIsCreatingSnapshot(false);
      }
    }
  };

  const handleDeleteSnapshot = async (id: string) => {
    const preferredNext = nextSelectedSnapshotAfterDelete(
      snapshots,
      id,
      selectedSnapshotId,
    );
    try {
      await callbacksRef.current.onDeleteSnapshot(id);
      if (!isOpenRef.current) {
        return;
      }
      const freshSnapshots = await callbacksRef.current.onRefreshSnapshots();
      if (!isOpenRef.current) {
        return;
      }
      setSnapshots(freshSnapshots);
      setNowSeconds(Math.floor(Date.now() / 1000));
      const targetId = selectTargetSnapshotId(
        freshSnapshots,
        preferredNext,
        currentSha256,
      );
      setSelectedSnapshotId(targetId);
      setIsConfirmingRestore(false);
      await recomputeDiff(targetId, currentHtml);
    } catch {
      if (isOpenRef.current) {
        showFeedback(t("删除快照失败", "Failed to delete snapshot", language));
      }
    }
  };

  const handleConfirmRestore = async () => {
    if (!selectedSnapshotId || isRestoring) {
      return;
    }
    setIsRestoring(true);
    try {
      const success =
        await callbacksRef.current.onRestoreSnapshot(selectedSnapshotId);
      if (!isOpenRef.current) {
        return;
      }
      setIsRestoring(false);
      setIsConfirmingRestore(false);
      if (success) {
        callbacksRef.current.onClose();
      } else {
        showFeedback(
          t("恢复历史版本失败", "Failed to restore version", language),
        );
      }
    } catch {
      if (isOpenRef.current) {
        setIsRestoring(false);
        setIsConfirmingRestore(false);
        showFeedback(
          t("恢复历史版本失败", "Failed to restore version", language),
        );
      }
    }
  };

  const handleJumpHunk = (nextIndex: number) => {
    const hunks = diffResult.hunks;
    if (nextIndex < 0 || nextIndex >= hunks.length) {
      return;
    }
    setActiveHunkIndex(nextIndex);
    const hunkId = hunks[nextIndex].id;
    hunkHeaderRefs.current.get(hunkId)?.scrollIntoView({ block: "start" });
  };

  const selectedSnapshot =
    snapshots.find((snapshot) => snapshot.id === selectedSnapshotId) ?? null;
  const isIdentical =
    diffResult.stats.addedLines === 0 && diffResult.stats.removedLines === 0;
  const isZh = resolveIsChinese(language);

  return (
    <dialog
      ref={dialogRef}
      className="folio-dialog folio-dialog--history"
      aria-labelledby={titleId}
      {...({ closedby: "any" } as Record<string, string>)}
    >
      <div className="folio-vh-shell">
        {/* Left Timeline Sidebar (268px) */}
        <aside className="folio-vh-sidebar">
          <div className="folio-vh-sidebar-header">
            <div className="folio-vh-sidebar-title-group">
              <h1 id={titleId} className="folio-dialog-title folio-vh-title">
                {t("历史版本", "Version History", language)}
              </h1>
              <span className="folio-vh-count-pill">{snapshots.length}</span>
            </div>
            <button
              type="button"
              className="folio-icon-btn"
              disabled={!hasSavedFilePath}
              aria-pressed={isShowingCreateNote}
              aria-label={t("保存快照", "Save Snapshot", language)}
              title={
                hasSavedFilePath
                  ? t("保存当前快照", "Save Current Snapshot", language)
                  : t("请先保存文档", "Save document first", language)
              }
              onClick={() => setIsShowingCreateNote((prev) => !prev)}
            >
              <Plus size={14} aria-hidden="true" />
            </button>
          </div>

          {isShowingCreateNote && (
            <form
              className="folio-vh-note-bar"
              onSubmit={(event) => {
                event.preventDefault();
                void handleCreateManualSnapshot();
              }}
            >
              <input
                ref={noteInputRef}
                type="text"
                className="folio-input folio-vh-note-input"
                placeholder={t(
                  "输入快照备注（可选）",
                  "Snapshot note (optional)",
                  language,
                )}
                value={snapshotNoteDraft}
                disabled={isCreatingSnapshot}
                onChange={(event) => setSnapshotNoteDraft(event.target.value)}
              />
              <button
                type="submit"
                className="folio-btn folio-btn--primary folio-vh-note-save"
                disabled={isCreatingSnapshot}
              >
                {t("保存", "Save", language)}
              </button>
            </form>
          )}

          {feedbackMessage && (
            <div className="folio-vh-feedback" role="status" aria-live="polite">
              {feedbackMessage}
            </div>
          )}

          {snapshots.length === 0 ? (
            <div className="folio-vh-empty folio-vh-sidebar-empty">
              <History
                size={28}
                className="folio-vh-empty-icon"
                aria-hidden="true"
              />
              <p className="folio-vh-empty-desc">
                {hasSavedFilePath
                  ? t(
                      "暂无历史版本快照，点击右上角保存当前快照",
                      "No version snapshots yet. Click + to save current snapshot",
                      language,
                    )
                  : t(
                      "保存文档后将自动记录历史版本快照",
                      "Snapshots will be recorded after saving the document",
                      language,
                    )}
              </p>
            </div>
          ) : (
            <div
              className="folio-vh-list folio-scroller"
              role="list"
              aria-label={t("快照时间轴", "Version snapshot timeline", language)}
            >
              {snapshots.map((snapshot) => {
                const isSelected = snapshot.id === selectedSnapshotId;
                return (
                  <div
                    key={snapshot.id}
                    role="listitem"
                    className={`folio-vh-row${isSelected ? " is-selected" : ""}`}
                  >
                    <button
                      type="button"
                      className="folio-vh-row-select"
                      aria-pressed={isSelected}
                      onClick={() => handleSelectSnapshot(snapshot.id)}
                    >
                      <div className="folio-vh-row-top">
                        <span
                          className={`folio-vh-badge folio-vh-badge--${snapshot.kind}`}
                        >
                          {renderKindIcon(snapshot.kind)}
                          <span>
                            {snapshotKindTitle(snapshot.kind, language)}
                          </span>
                        </span>
                        <span
                          className="folio-vh-row-label"
                          title={snapshot.label}
                        >
                          {snapshot.label}
                        </span>
                      </div>
                      <div className="folio-vh-row-meta">
                        <span className="folio-vh-row-time">
                          {formatSnapshotDateTime(snapshot.timestamp)} ·{" "}
                          {formatRelativeTime(
                            snapshot.timestamp,
                            nowSeconds,
                            language,
                          )}
                        </span>
                        <span className="folio-vh-row-size">
                          {isZh
                            ? `${snapshot.lineCount} 行 · ${formatSnapshotBytes(snapshot.byteCount)}`
                            : `${snapshot.lineCount} lines · ${formatSnapshotBytes(snapshot.byteCount)}`}
                        </span>
                      </div>
                    </button>
                    <button
                      type="button"
                      className="folio-icon-btn folio-vh-row-delete"
                      aria-label={t(
                        "删除此快照",
                        "Delete this snapshot",
                        language,
                      )}
                      title={t("删除此快照", "Delete this snapshot", language)}
                      onClick={() => void handleDeleteSnapshot(snapshot.id)}
                    >
                      <Trash2 size={12} aria-hidden="true" />
                    </button>
                  </div>
                );
              })}
            </div>
          )}
        </aside>

        {/* Right Comparison Area */}
        <div className="folio-vh-main">
          {/* Top Control Bar */}
          <div className="folio-vh-topbar">
            <div className="folio-vh-topbar-info">
              {selectedSnapshot ? (
                <>
                  <div
                    className="folio-vh-selected-label"
                    title={`${documentTitle} — ${selectedSnapshot.label}`}
                  >
                    {selectedSnapshot.label}
                  </div>
                  <div className="folio-vh-diff-stats">
                    {isComputingDiff ? (
                      <span className="folio-vh-stat-muted">
                        {t("正在计算差异...", "Computing diff...", language)}
                      </span>
                    ) : isIdentical ? (
                      <span className="folio-vh-stat-identical">
                        {t("内容完全一致", "Identical content", language)}
                      </span>
                    ) : (
                      <span className="folio-vh-stat-counts">
                        <span className="folio-vh-stat-added">
                          +{diffResult.stats.addedLines}
                        </span>{" "}
                        <span className="folio-vh-stat-removed">
                          -{diffResult.stats.removedLines}
                        </span>{" "}
                        <span className="folio-vh-stat-hunks">
                          {isZh
                            ? `· ${diffResult.stats.hunkCount} 处变更`
                            : `· ${diffResult.stats.hunkCount} ${diffResult.stats.hunkCount === 1 ? "change" : "changes"}`}
                        </span>
                      </span>
                    )}
                  </div>
                </>
              ) : (
                <span className="folio-vh-stat-muted">
                  {t("未选择快照", "No snapshot selected", language)}
                </span>
              )}
            </div>

            <div
              className="folio-segmented"
              role="group"
              aria-label={t("对比视图模式", "Comparison view mode", language)}
            >
              <button
                type="button"
                className="folio-segmented-btn"
                aria-pressed={compareTab === "sourceDiff"}
                onClick={() => setCompareTab("sourceDiff")}
              >
                <Code2 size={13} aria-hidden="true" />
                <span>{t("源码对比", "Source Diff", language)}</span>
              </button>
              <button
                type="button"
                className="folio-segmented-btn"
                aria-pressed={compareTab === "visualDiff"}
                onClick={() => setCompareTab("visualDiff")}
              >
                <Columns2 size={13} aria-hidden="true" />
                <span>{t("效果对比", "Visual Diff", language)}</span>
              </button>
            </div>

            <div className="folio-vh-topbar-actions">
              <button
                type="button"
                className="folio-btn folio-btn--primary"
                disabled={
                  !selectedSnapshotId ||
                  isComputingDiff ||
                  isIdentical ||
                  isRestoring
                }
                onClick={() => setIsConfirmingRestore(true)}
              >
                {t("恢复此版本", "Restore This Version", language)}
              </button>
              <button
                type="button"
                className="folio-btn"
                autoFocus
                data-autofocus="true"
                onClick={onClose}
              >
                {t("完成", "Done", language)}
              </button>
              <button
                type="button"
                className="folio-icon-btn folio-dialog-close"
                aria-label={t("关闭", "Close", language)}
                onClick={onClose}
              >
                <X size={15} aria-hidden="true" />
              </button>
            </div>
          </div>

          {/* Two-step Inline Restore Confirmation */}
          {isConfirmingRestore && (
            <div
              className="folio-vh-restore-confirm"
              role="region"
              aria-label={t(
                "确认恢复历史版本",
                "Confirm version restore",
                language,
              )}
            >
              <span className="folio-vh-restore-confirm-text">
                {t(
                  "恢复此历史版本？回滚前会自动将当前内容保存为「回滚前备份」，且支持 Ctrl+Z 撤销。",
                  "Restore this version? A pre-restore backup will be created automatically, and you can undo with Ctrl+Z.",
                  language,
                )}
              </span>
              <div className="folio-vh-restore-confirm-actions">
                <button
                  ref={cancelRestoreBtnRef}
                  type="button"
                  className="folio-btn"
                  autoFocus
                  disabled={isRestoring}
                  onClick={() => setIsConfirmingRestore(false)}
                >
                  {t("取消", "Cancel", language)}
                </button>
                <button
                  type="button"
                  className="folio-btn folio-btn--danger"
                  disabled={isRestoring}
                  onClick={() => void handleConfirmRestore()}
                >
                  {t("确认恢复", "Confirm Restore", language)}
                </button>
              </div>
            </div>
          )}

          {/* Main Tab Content */}
          {compareTab === "sourceDiff" ? (
            <div className="folio-vh-source-diff">
              <div className="folio-vh-diff-toolbar">
                <div
                  className="folio-segmented folio-vh-scope-switch"
                  role="group"
                  aria-label={t("源码对比范围", "Source diff scope", language)}
                >
                  <button
                    type="button"
                    className="folio-segmented-btn"
                    aria-pressed={sourceDiffScope === "hunksOnly"}
                    onClick={() => setSourceDiffScope("hunksOnly")}
                  >
                    {t("仅看变更", "Changes Only", language)}
                  </button>
                  <button
                    type="button"
                    className="folio-segmented-btn"
                    aria-pressed={sourceDiffScope === "fullSource"}
                    onClick={() => setSourceDiffScope("fullSource")}
                  >
                    {t("完整源码", "Full Source", language)}
                  </button>
                </div>

                {sourceDiffScope === "hunksOnly" &&
                  diffResult.hunks.length > 0 && (
                    <div className="folio-vh-hunk-nav">
                      <span className="folio-vh-hunk-counter">
                        {isZh
                          ? `第 ${activeHunkIndex + 1}/${diffResult.hunks.length} 处`
                          : `${activeHunkIndex + 1} of ${diffResult.hunks.length}`}
                      </span>
                      <button
                        type="button"
                        className="folio-icon-btn folio-vh-hunk-btn"
                        disabled={activeHunkIndex <= 0}
                        aria-label={t("上一处变更", "Previous change", language)}
                        onClick={() => handleJumpHunk(activeHunkIndex - 1)}
                      >
                        <ChevronUp size={13} aria-hidden="true" />
                      </button>
                      <button
                        type="button"
                        className="folio-icon-btn folio-vh-hunk-btn"
                        disabled={activeHunkIndex >= diffResult.hunks.length - 1}
                        aria-label={t("下一处变更", "Next change", language)}
                        onClick={() => handleJumpHunk(activeHunkIndex + 1)}
                      >
                        <ChevronDown size={13} aria-hidden="true" />
                      </button>
                    </div>
                  )}
              </div>

              {!selectedSnapshotId ? (
                <div className="folio-vh-empty">
                  <FileSearch
                    size={32}
                    className="folio-vh-empty-icon"
                    aria-hidden="true"
                  />
                  <div className="folio-vh-empty-title">
                    {t(
                      "请先在左侧选择历史快照",
                      "Select a snapshot on the left",
                      language,
                    )}
                  </div>
                  <p className="folio-vh-empty-desc">
                    {t(
                      "在左侧选择任意快照即可查看详细代码差异",
                      "Select any snapshot on the left to inspect detailed code diff",
                      language,
                    )}
                  </p>
                </div>
              ) : isComputingDiff ? (
                <div className="folio-vh-empty">
                  <div className="folio-vh-empty-desc">
                    {t("正在计算差异...", "Computing diff...", language)}
                  </div>
                </div>
              ) : isIdentical && sourceDiffScope === "hunksOnly" ? (
                <div className="folio-vh-empty">
                  <CheckCircle2
                    size={32}
                    className="folio-vh-empty-ok-icon"
                    aria-hidden="true"
                  />
                  <div className="folio-vh-empty-title">
                    {t(
                      "所选快照与当前内容完全一致",
                      "Selected snapshot is identical to current content",
                      language,
                    )}
                  </div>
                  <button
                    type="button"
                    className="folio-btn"
                    onClick={() => setSourceDiffScope("fullSource")}
                  >
                    {t("查看完整源码", "View Full Source", language)}
                  </button>
                </div>
              ) : (
                <div className="folio-vh-diff-scroll folio-scroller">
                  <div className="folio-vh-diff-lines">
                    {sourceDiffScope === "hunksOnly"
                      ? diffResult.hunks.map((hunk) => (
                          <div key={`hunk-${hunk.id}`}>
                            <div
                              ref={(el) => {
                                if (el) {
                                  hunkHeaderRefs.current.set(hunk.id, el);
                                } else {
                                  hunkHeaderRefs.current.delete(hunk.id);
                                }
                              }}
                              className="folio-vh-hunk-header"
                            >
                              {formatHunkHeader(hunk)}
                            </div>
                            {hunk.lines.map((line) => (
                              <div
                                key={`${hunk.id}-${line.id}`}
                                className={`folio-vh-diff-line is-${line.kind}`}
                              >
                                <span className="folio-vh-diff-ln">
                                  {line.oldLineNumber ?? ""}
                                </span>
                                <span className="folio-vh-diff-ln">
                                  {line.newLineNumber ?? ""}
                                </span>
                                <span className="folio-vh-diff-sign">
                                  {line.kind === "added"
                                    ? "+"
                                    : line.kind === "removed"
                                      ? "-"
                                      : " "}
                                </span>
                                <span className="folio-vh-diff-code">
                                  {line.text.length > 0 ? line.text : " "}
                                </span>
                              </div>
                            ))}
                          </div>
                        ))
                      : diffResult.allLines.map((line) => (
                          <div
                            key={line.id}
                            className={`folio-vh-diff-line is-${line.kind}`}
                          >
                            <span className="folio-vh-diff-ln">
                              {line.oldLineNumber ?? ""}
                            </span>
                            <span className="folio-vh-diff-ln">
                              {line.newLineNumber ?? ""}
                            </span>
                            <span className="folio-vh-diff-sign">
                              {line.kind === "added"
                                ? "+"
                                : line.kind === "removed"
                                  ? "-"
                                  : " "}
                            </span>
                            <span className="folio-vh-diff-code">
                              {line.text.length > 0 ? line.text : " "}
                            </span>
                          </div>
                        ))}
                  </div>
                </div>
              )}
            </div>
          ) : (
            <div className="folio-vh-visual-grid">
              <div className="folio-vh-visual-col">
                <div className="folio-vh-visual-header">
                  <span
                    className="folio-vh-visual-dot folio-vh-visual-dot--snapshot"
                    aria-hidden="true"
                  />
                  <span className="folio-vh-visual-title">
                    {isZh
                      ? `快照版本 · ${selectedSnapshot?.label ?? "未选择"}`
                      : `Snapshot · ${selectedSnapshot?.label ?? "None"}`}
                  </span>
                </div>
                {selectedSnapshotId !== null ? (
                  <iframe
                    ref={leftFrameRef}
                    key={`left-${selectedSnapshotId}`}
                    className="folio-vh-visual-frame"
                    sandbox="allow-same-origin"
                    title={t(
                      `快照版本预览：${selectedSnapshot?.label ?? ""}`,
                      `Snapshot preview: ${selectedSnapshot?.label ?? ""}`,
                      language,
                    )}
                    srcDoc={injectPreviewCsp(selectedSnapshotHtml)}
                    onLoad={() => attachScrollSync("left")}
                  />
                ) : (
                  <div className="folio-vh-empty">
                    <FileSearch
                      size={32}
                      className="folio-vh-empty-icon"
                      aria-hidden="true"
                    />
                    <div className="folio-vh-empty-title">
                      {t("未选择历史快照", "No Snapshot Selected", language)}
                    </div>
                    <p className="folio-vh-empty-desc">
                      {t(
                        "在左侧选择任意快照即可并排对比渲染效果",
                        "Select any snapshot on the left to compare visual rendering side by side",
                        language,
                      )}
                    </p>
                  </div>
                )}
              </div>

              <div className="folio-vh-visual-col">
                <div className="folio-vh-visual-header">
                  <div className="folio-vh-visual-title-group">
                    <span
                      className="folio-vh-visual-dot folio-vh-visual-dot--current"
                      aria-hidden="true"
                    />
                    <span className="folio-vh-visual-title">
                      {t("当前版本", "Current Version", language)}
                    </span>
                  </div>
                  <button
                    type="button"
                    className={`folio-btn folio-vh-sync-btn${isVisualScrollSyncEnabled ? " is-active" : ""}`}
                    aria-pressed={isVisualScrollSyncEnabled}
                    title={t(
                      "切换左右渲染视图按比例同步滚动",
                      "Toggle proportional scroll sync between views",
                      language,
                    )}
                    onClick={() =>
                      setIsVisualScrollSyncEnabled((prev) => !prev)
                    }
                  >
                    {isVisualScrollSyncEnabled ? (
                      <Link2 size={12} aria-hidden="true" />
                    ) : (
                      <Unlink2 size={12} aria-hidden="true" />
                    )}
                    <span>{t("同步滚动", "Sync Scroll", language)}</span>
                  </button>
                </div>
                <iframe
                  ref={rightFrameRef}
                  className="folio-vh-visual-frame"
                  sandbox="allow-same-origin"
                  title={t(
                    "当前版本预览",
                    "Current version preview",
                    language,
                  )}
                  srcDoc={injectPreviewCsp(currentHtml)}
                  onLoad={() => attachScrollSync("right")}
                />
              </div>
            </div>
          )}
        </div>
      </div>
    </dialog>
  );
}

export default VersionHistoryModal;
