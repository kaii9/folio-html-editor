import { useCallback, useEffect, useRef, useState } from "react";
import { AboutModal } from "./components/AboutModal.tsx";
import { BottomStatusBar } from "./components/BottomStatusBar.tsx";
import { DropOverlay } from "./components/DropOverlay.tsx";
import { ExternalChangeBanner } from "./components/ExternalChangeBanner.tsx";
import { FindReplaceBar } from "./components/FindReplaceBar.tsx";
import { InspectorPanel } from "./components/InspectorPanel.tsx";
import { QuickGuideModal } from "./components/QuickGuideModal.tsx";
import { SecurityReviewModal } from "./components/SecurityReviewModal.tsx";
import { SettingsModal } from "./components/SettingsModal.tsx";
import { Sidebar } from "./components/Sidebar.tsx";
import { type SourceEditorHandle } from "./components/SourceEditor.tsx";
import { SplitWorkspace } from "./components/SplitWorkspace.tsx";
import { TemplatePickerModal } from "./components/TemplatePickerModal.tsx";
import { ToastHost, type ToastItem } from "./components/ToastHost.tsx";
import { TopToolbar } from "./components/TopToolbar.tsx";
import { VersionHistoryModal } from "./components/VersionHistoryModal.tsx";
import {
  appendCssBlock,
  applySecurityPolicy,
  captureFullSource,
  clearFindInDoc,
  createVersionSnapshot,
  cycleDocumentWindow,
  deleteAnnotation,
  deleteVersionSnapshot,
  findInDoc,
  findNextInDoc,
  findPrevInDoc,
  formatHtmlSource,
  getFullSource,
  getPreferences,
  getWorkspaceSnapshot,
  ignoreExternalChange,
  insertBaseTheme,
  isTauriRuntime,
  listVersionSnapshots,
  loadVersionSnapshot,
  locateInPreview,
  newWindowFromTemplate,
  onHostShortcut,
  onHtmlDragHover,
  onLocateSource,
  onMenuAction,
  onSourceSync,
  onToast,
  onWindowFocused,
  onWorkspaceSnapshot,
  openFilePath,
  openFolderDialog,
  pastePlainTextToDoc,
  redoDocument,
  reloadExternalDocument,
  renameDocument,
  replaceAllInDoc,
  replaceCurrentInDoc,
  restoreVersionSnapshot,
  scrollToAnnotation,
  scrollToHeading,
  selectBreadcrumbIndex,
  setDesignOverlay,
  setDocBounds,
  setDocVisible,
  setInspectorOpen,
  setLayoutMode as setLayoutModeCmd,
  setReadingAppearance,
  setSidebarOpen,
  setSidebarTab,
  syncSourceEdit,
  toggleVisualEditing,
  undoDocument,
  updateCssBlock,
  updateInspectorElement,
  updatePreferences,
  updateRootVariable,
  upsertClassRule,
  zoomIn,
  zoomOut,
  zoomReset,
  type UnlistenFn,
} from "./tauriApi.ts";
import type {
  AppPreferencesData,
  DocumentSecurityPolicy,
  FindMatchCounts,
  ReadingAppearance,
  WorkspaceLayoutMode,
  WorkspaceSnapshotDto,
} from "./types.ts";
import {
  areDocBoundsEqual,
  computeOverlayTransition,
  isEditableDomTarget,
  resolveUiShortcutFromKeyEvent,
  type DocBounds,
} from "./utils/airspaceCoordinator.ts";
import { SplitLayoutMath } from "./utils/layoutMath.ts";

export type ActiveModalState =
  | { kind: "about" }
  | { kind: "settings" }
  | { kind: "templatePicker" }
  | { kind: "versionHistory" }
  | { kind: "quickGuide" }
  | { kind: "security"; isInitialPrompt: boolean };

const INITIAL_SNAPSHOT: WorkspaceSnapshotDto = {
  winLabel: "win-1",
  uiLabel: "ui-1",
  docLabel: "doc-1",
  title: "Untitled",
  filePath: null,
  dirty: false,
  layoutMode: "split",
  isVisualEditing: false,
  isDesignOverlayEnabled: false,
  readingAppearance: "original",
  isSidebarOpen: false,
  isInspectorOpen: false,
  sidebarTab: 0,
  zoomLevel: 1.0,
  wordCount: 0,
  charCount: 0,
  readingProgress: 0,
  statusText: "Split (Live Preview)",
  breadcrumb: [],
  selectedBreadcrumbIndex: null,
  activeHeadingId: "",
  securityPolicy: "isolated",
  securityReport: {
    findings: [],
    externalDomains: [],
    highestSeverity: null,
  },
  shouldPromptSecurityReview: false,
  externalChangePending: false,
  canUndo: false,
  canRedo: false,
  language: "en",
  folderPath: null,
  folderFiles: [],
  outline: [],
  annotations: [],
  styleBlocks: [],
  rootVariables: [],
  inspectorElement: {
    tag: "p",
    id: "",
    classes: [],
    styles: {},
    textSnippet: null,
  },
  reloadSeq: 0,
};

const INITIAL_PREFERENCES: AppPreferencesData = {
  appLanguage: "system",
  imageInsertMode: "base64",
  defaultViewMode: "read",
  sourceFontSize: 14,
  autoWrapLines: true,
  autoBackup: false,
  windowOpenMode: "hybrid",
  autoScanUnknownHtml: true,
  showDesignOverlay: false,
};

export function App() {
  const [snapshot, setSnapshot] =
    useState<WorkspaceSnapshotDto>(INITIAL_SNAPSHOT);
  const [preferences, setPreferences] =
    useState<AppPreferencesData>(INITIAL_PREFERENCES);
  const [layoutMode, setLayoutMode] = useState<WorkspaceLayoutMode>(
    INITIAL_SNAPSHOT.layoutMode,
  );
  const [splitRatio, setSplitRatio] = useState<number>(
    SplitLayoutMath.DEFAULT_RATIO,
  );
  const [initialSourceHtml, setInitialSourceHtml] = useState<string>("");
  const [contentVersion, setContentVersion] = useState<number>(0);
  const [localDirtyHint, setLocalDirtyHint] = useState<boolean>(false);
  const [localSourceChars, setLocalSourceChars] = useState<number | null>(null);

  const [toasts, setToasts] = useState<ToastItem[]>([]);
  const [isHtmlDragHovering, setIsHtmlDragHovering] = useState<boolean>(false);

  const [isFindBarVisible, setIsFindBarVisible] = useState<boolean>(false);
  const [isReplaceVisible, setIsReplaceVisible] = useState<boolean>(false);
  const [findQuery, setFindQuery] = useState<string>("");
  const [replaceText, setReplaceText] = useState<string>("");
  const [findCurrentMatch, setFindCurrentMatch] = useState<number>(0);
  const [findTotalMatches, setFindTotalMatches] = useState<number>(0);
  const [findFocusTrigger, setFindFocusTrigger] = useState<number>(0);
  const [focusSyncToken, setFocusSyncToken] = useState<number>(0);

  const [activeModal, setActiveModal] = useState<ActiveModalState | null>(null);
  const hasRenderedModal = activeModal !== null;

  const sourceEditorRef = useRef<SourceEditorHandle | null>(null);
  const snapshotRef = useRef<WorkspaceSnapshotDto>(INITIAL_SNAPSHOT);
  const layoutModeRef = useRef<WorkspaceLayoutMode>(INITIAL_SNAPSHOT.layoutMode);
  const hasModalRef = useRef<boolean>(hasRenderedModal);
  const sourceContentVersionRef = useRef<number>(0);
  const lastPromptedSecuritySeqRef = useRef<string | null>(null);
  const lastSentBoundsRef = useRef<DocBounds | null>(null);
  const activeOverlaysRef = useRef<Set<string>>(new Set());
  const toastSeqRef = useRef<number>(0);
  const isFindBarVisibleRef = useRef<boolean>(false);
  const findQueryRef = useRef<string>("");
  const findOpSeqRef = useRef<number>(0);

  snapshotRef.current = snapshot;
  layoutModeRef.current = layoutMode;
  hasModalRef.current = hasRenderedModal;
  isFindBarVisibleRef.current = isFindBarVisible;
  findQueryRef.current = findQuery;

  const language =
    preferences.appLanguage !== "system"
      ? preferences.appLanguage
      : snapshot.language;
  const canReplace = layoutMode === "source" || snapshot.isVisualEditing;

  const pushToast = useCallback((level: string, message: string) => {
    const id = `toast-${++toastSeqRef.current}`;
    setToasts((prev) => [...prev.slice(-4), { id, level, message }]);
  }, []);

  const handleDismissToast = useCallback((id: string) => {
    setToasts((prev) => prev.filter((item) => item.id !== id));
  }, []);

  const openModal = useCallback((modal: ActiveModalState) => {
    setActiveModal(modal);
  }, []);

  const handleOverlayChange = useCallback((key: string, open: boolean) => {
    const { nextOverlays, requestedDocVisible, visibilityChanged } =
      computeOverlayTransition(activeOverlaysRef.current, key, open);
    activeOverlaysRef.current = nextOverlays;

    if (
      isTauriRuntime() &&
      visibilityChanged &&
      layoutModeRef.current !== "source"
    ) {
      void setDocVisible(requestedDocVisible);
    }
  }, []);

  useEffect(() => {
    handleOverlayChange("modal", hasRenderedModal);
  }, [hasRenderedModal, handleOverlayChange]);

  const handleCanvasBoundsChange = useCallback((bounds: DocBounds | null) => {
    if (bounds === null || layoutModeRef.current === "source") {
      lastSentBoundsRef.current = null;
      return;
    }

    if (!areDocBoundsEqual(lastSentBoundsRef.current, bounds)) {
      lastSentBoundsRef.current = bounds;
      if (isTauriRuntime()) {
        void setDocBounds(bounds.x, bounds.y, bounds.width, bounds.height);
      }
    }
  }, []);

  const applyFindCounts = useCallback((counts: FindMatchCounts) => {
    setFindCurrentMatch(counts.current);
    setFindTotalMatches(counts.total);
  }, []);

  const handleSelectLayoutMode = useCallback((mode: WorkspaceLayoutMode) => {
    const prevMode = layoutModeRef.current;
    if (prevMode === mode) {
      return;
    }

    if (mode === "source" && prevMode !== "source") {
      lastSentBoundsRef.current = null;
      void clearFindInDoc();
    } else if (mode !== "source" && prevMode === "source") {
      sourceEditorRef.current?.clearSearch();
    }

    layoutModeRef.current = mode;
    setLayoutMode(mode);
    void setLayoutModeCmd(mode);
  }, []);

  const handleFindQueryChange = useCallback(
    async (query: string) => {
      setFindQuery(query);
      findQueryRef.current = query;
      const seq = ++findOpSeqRef.current;

      if (query === "") {
        sourceEditorRef.current?.clearSearch();
        if (layoutModeRef.current !== "source") {
          await clearFindInDoc();
        }
        if (seq === findOpSeqRef.current) {
          setFindCurrentMatch(0);
          setFindTotalMatches(0);
        }
        return;
      }

      if (layoutModeRef.current === "source") {
        const counts = sourceEditorRef.current?.setSearchQuery(query) ?? {
          total: 0,
          current: 0,
          replaced: 0,
        };
        if (seq === findOpSeqRef.current) {
          applyFindCounts(counts);
        }
      } else {
        const counts = await findInDoc(query);
        if (seq === findOpSeqRef.current && findQueryRef.current === query) {
          applyFindCounts(counts);
        }
      }
    },
    [applyFindCounts],
  );

  const handleFindNext = useCallback(async () => {
    const query = findQueryRef.current;
    if (!query) {
      return;
    }
    if (layoutModeRef.current === "source") {
      const counts = sourceEditorRef.current?.findNextMatch();
      if (counts) {
        applyFindCounts(counts);
      }
    } else {
      const counts = await findNextInDoc();
      applyFindCounts(counts);
    }
  }, [applyFindCounts]);

  const handleFindPrev = useCallback(async () => {
    const query = findQueryRef.current;
    if (!query) {
      return;
    }
    if (layoutModeRef.current === "source") {
      const counts = sourceEditorRef.current?.findPrevMatch();
      if (counts) {
        applyFindCounts(counts);
      }
    } else {
      const counts = await findPrevInDoc();
      applyFindCounts(counts);
    }
  }, [applyFindCounts]);

  const handleReplaceCurrent = useCallback(async () => {
    const query = findQueryRef.current;
    if (!query) {
      return;
    }
    if (layoutModeRef.current === "source") {
      const counts = sourceEditorRef.current?.replaceCurrentMatch(replaceText);
      if (counts) {
        applyFindCounts(counts);
      }
    } else {
      const counts = await replaceCurrentInDoc(replaceText);
      applyFindCounts(counts);
    }
  }, [applyFindCounts, replaceText]);

  const handleReplaceAll = useCallback(async () => {
    const query = findQueryRef.current;
    if (!query) {
      return;
    }
    if (layoutModeRef.current === "source") {
      const counts = sourceEditorRef.current?.replaceAllMatches(replaceText);
      if (counts) {
        applyFindCounts(counts);
      }
    } else {
      const counts = await replaceAllInDoc(replaceText);
      applyFindCounts(counts);
    }
  }, [applyFindCounts, replaceText]);

  const handleCloseFind = useCallback(() => {
    setIsFindBarVisible(false);
    isFindBarVisibleRef.current = false;
    sourceEditorRef.current?.clearSearch();
    if (layoutModeRef.current !== "source") {
      void clearFindInDoc();
    }
    setFindCurrentMatch(0);
    setFindTotalMatches(0);
  }, []);

  const openFindBar = useCallback((withReplace: boolean) => {
    const allowReplace =
      layoutModeRef.current === "source" || snapshotRef.current.isVisualEditing;
    setIsFindBarVisible(true);
    isFindBarVisibleRef.current = true;
    setIsReplaceVisible(withReplace && allowReplace);
    setFindFocusTrigger((n) => n + 1);
  }, []);

  useEffect(() => {
    if (!canReplace && isReplaceVisible) {
      setIsReplaceVisible(false);
    }
  }, [canReplace, isReplaceVisible]);

  const handleSyncSource = useCallback(
    async (source: string, baseVersion: number) => {
      const effectiveBase = Math.max(
        baseVersion,
        sourceContentVersionRef.current,
      );
      try {
        const res = await syncSourceEdit(source, effectiveBase);
        if (res.accepted) {
          sourceContentVersionRef.current = res.contentVersion;
          setContentVersion(res.contentVersion);
          setLocalDirtyHint(res.dirty);
        }
      } catch {
        // Backend snapshot or toast will report sync errors if any
      }
    },
    [],
  );

  const handleFormatSource = useCallback(async () => {
    const src = sourceEditorRef.current?.getText() ?? "";
    try {
      const formatted = await formatHtmlSource(src);
      sourceEditorRef.current?.applyFormattedHtml(formatted);
    } catch {
      // Ignore formatting errors
    }
  }, []);

  const handleCopySource = useCallback(async () => {
    try {
      const html =
        layoutModeRef.current === "source"
          ? (sourceEditorRef.current?.getText() ?? "")
          : (await captureFullSource()).fullHtml;
      await navigator.clipboard?.writeText(html);
    } catch {
      // Clipboard may be unavailable in non-secure contexts
    }
  }, []);

  const captureLatestHtmlForHistory = useCallback(async (): Promise<string> => {
    if (layoutModeRef.current === "source") {
      const text = sourceEditorRef.current?.getText();
      if (typeof text === "string") {
        return text;
      }
      return (await getFullSource()).fullHtml;
    }
    return (await captureFullSource()).fullHtml;
  }, []);

  const handleCreateManualSnapshotForHistory = useCallback(
    async (label: string | null) => {
      if (layoutModeRef.current === "source") {
        const text = sourceEditorRef.current?.getText();
        if (typeof text === "string") {
          await handleSyncSource(text, sourceContentVersionRef.current);
        }
      }
      return createVersionSnapshot(label);
    },
    [handleSyncSource],
  );

  const handleRestoreVersionSnapshot = useCallback(
    async (id: string): Promise<boolean> => {
      if (layoutModeRef.current === "source") {
        const text = sourceEditorRef.current?.getText();
        if (typeof text === "string") {
          await handleSyncSource(text, sourceContentVersionRef.current);
        }
      }
      return restoreVersionSnapshot(id);
    },
    [handleSyncSource],
  );

  const handleStatsChange = useCallback(
    (_wordCount: number, charCount: number) => {
      if (layoutModeRef.current === "source") {
        setLocalSourceChars(charCount);
      }
    },
    [],
  );

  const handleRenameDocument = useCallback(
    async (newName: string): Promise<string | null> => {
      try {
        await renameDocument(newName);
        return null;
      } catch (err) {
        return err instanceof Error ? err.message : String(err);
      }
    },
    [],
  );

  const handleSelectSecurityPolicy = useCallback(
    (policy: DocumentSecurityPolicy, remember: boolean) => {
      void applySecurityPolicy(policy, remember);
    },
    [],
  );

  const handleSelectReadingAppearance = useCallback(
    (appearance: ReadingAppearance) => {
      void setReadingAppearance(appearance);
    },
    [],
  );

  const handleSetDesignOverlay = useCallback(
    (enabled: boolean, announce: boolean) => {
      void setDesignOverlay(enabled, announce);
    },
    [],
  );

  const handleUpdatePreferences = useCallback(
    async (next: AppPreferencesData) => {
      setPreferences(next);
      try {
        const saved = await updatePreferences(next);
        setPreferences(saved);
      } catch {
        // Ignore transient persistence errors
      }
    },
    [],
  );

  // Initial bootstrap + 8 Tauri event listeners
  useEffect(() => {
    let active = true;
    const unlisteners: UnlistenFn[] = [];

    const applySnapshot = (snap: WorkspaceSnapshotDto) => {
      const prevMode = layoutModeRef.current;
      snapshotRef.current = snap;
      setSnapshot(snap);
      layoutModeRef.current = snap.layoutMode;
      setLayoutMode(snap.layoutMode);
      setLocalDirtyHint(false);
      setLocalSourceChars(null);

      if (snap.layoutMode === "source" && prevMode !== "source") {
        lastSentBoundsRef.current = null;
        void clearFindInDoc();
      }

      setPreferences((prev) =>
        prev.showDesignOverlay === snap.isDesignOverlayEnabled
          ? prev
          : { ...prev, showDesignOverlay: snap.isDesignOverlayEnabled },
      );

      if (snap.shouldPromptSecurityReview) {
        const promptKey = `${snap.winLabel}:${snap.reloadSeq}`;
        if (lastPromptedSecuritySeqRef.current !== promptKey) {
          lastPromptedSecuritySeqRef.current = promptKey;
          openModal({ kind: "security", isInitialPrompt: true });
        }
      }
    };

    void Promise.all([
      getWorkspaceSnapshot(),
      getFullSource(),
      getPreferences(),
    ])
      .then(([snap, fullSource, prefs]) => {
        if (!active) {
          return;
        }
        setPreferences(prefs);
        sourceContentVersionRef.current = fullSource.contentVersion;
        setInitialSourceHtml(fullSource.fullHtml);
        setContentVersion(fullSource.contentVersion);
        sourceEditorRef.current?.setExternalContent(
          fullSource.fullHtml,
          fullSource.contentVersion,
          false,
        );
        applySnapshot(snap);
      })
      .catch(() => {
        // Keep defaults if bootstrap fails in standalone shell
      });

    void Promise.all([
      onWorkspaceSnapshot((snap) => {
        if (active) {
          applySnapshot(snap);
        }
      }),
      onSourceSync((payload) => {
        if (!active) {
          return;
        }
        sourceContentVersionRef.current = payload.contentVersion;
        setContentVersion(payload.contentVersion);
        sourceEditorRef.current?.setExternalContent(
          payload.fullHtml,
          payload.contentVersion,
          true,
        );
        if (payload.scrollHint?.sourceRange) {
          sourceEditorRef.current?.scrollToRange(
            payload.scrollHint.sourceRange,
            payload.selectRange,
          );
        }
      }),
      onLocateSource((payload) => {
        if (!active) {
          return;
        }
        sourceEditorRef.current?.scrollToRange(
          payload.range,
          payload.selectRange,
        );
      }),
      onToast((payload) => {
        if (active) {
          pushToast(payload.level, payload.message);
        }
      }),
      onHtmlDragHover((payload) => {
        if (active) {
          setIsHtmlDragHovering(payload.hovering);
        }
      }),
      onWindowFocused((payload) => {
        if (!active) {
          return;
        }
        if (!payload.focused) {
          const openPopovers = document.querySelectorAll<HTMLElement>(
            '[popover="auto"]:popover-open',
          );
          openPopovers.forEach((el) => {
            try {
              (el as HTMLElement & { hidePopover?: () => void }).hidePopover?.();
            } catch {
              // Ignore
            }
          });
        } else {
          setFocusSyncToken((n) => n + 1);
        }
      }),
      onMenuAction((payload) => {
        if (!active) {
          return;
        }
        switch (payload.action) {
          case "app_about":
            openModal({ kind: "about" });
            break;
          case "app_settings":
            openModal({ kind: "settings" });
            break;
          case "file_new_template":
            openModal({ kind: "templatePicker" });
            break;
          case "file_version_history":
            openModal({ kind: "versionHistory" });
            break;
          case "help_quick_guide":
            openModal({ kind: "quickGuide" });
            break;
          case "edit_undo":
            sourceEditorRef.current?.undo();
            break;
          case "edit_redo":
            sourceEditorRef.current?.redo();
            break;
          case "edit_toggle_comment":
            sourceEditorRef.current?.toggleComment();
            break;
          case "edit_paste_plain":
            void navigator.clipboard
              ?.readText()
              .then((text) => {
                if (!text) {
                  return;
                }
                const activeInCm =
                  document.activeElement instanceof Element &&
                  document.activeElement.closest(".cm-editor") !== null;
                if (layoutModeRef.current === "source" || activeInCm) {
                  sourceEditorRef.current?.pastePlainText(text);
                } else if (snapshotRef.current.isVisualEditing) {
                  void pastePlainTextToDoc(text);
                }
              })
              .catch(() => {});
            break;
          case "edit_find":
            openFindBar(false);
            break;
          case "edit_find_replace":
            openFindBar(true);
            break;
          case "edit_find_next":
            if (isFindBarVisibleRef.current && findQueryRef.current.length > 0) {
              void handleFindNext();
            } else {
              openFindBar(false);
            }
            break;
          case "edit_find_prev":
            if (isFindBarVisibleRef.current && findQueryRef.current.length > 0) {
              void handleFindPrev();
            } else {
              openFindBar(false);
            }
            break;
        }
      }),
      onHostShortcut((payload) => {
        if (!active) {
          return;
        }
        switch (payload.shortcut) {
          case "find":
            openFindBar(false);
            break;
          case "find_replace":
            openFindBar(true);
            break;
          case "undo":
            if (layoutModeRef.current === "source") {
              sourceEditorRef.current?.undo();
            } else {
              void undoDocument();
            }
            break;
          case "redo":
            if (layoutModeRef.current === "source") {
              sourceEditorRef.current?.redo();
            } else {
              void redoDocument();
            }
            break;
        }
      }),
    ]).then((resolved) => {
      if (!active) {
        for (const unlisten of resolved) {
          unlisten();
        }
        return;
      }
      unlisteners.push(...resolved);
    });

    return () => {
      active = false;
      for (const unlisten of unlisteners) {
        unlisten();
      }
    };
  }, [handleFindNext, handleFindPrev, openFindBar, openModal, pushToast]);

  // Global keydown listener (strictly avoids double-firing Win32 menu shortcuts)
  useEffect(() => {
    const handleKeyDown = (event: KeyboardEvent) => {
      const target = event.target;
      const isEditableTarget = isEditableDomTarget(target);
      const isInSourceEditor =
        target instanceof Element && target.closest(".cm-editor") !== null;

      const action = resolveUiShortcutFromKeyEvent(event, {
        isTauri: isTauriRuntime(),
        layoutMode: layoutModeRef.current,
        isEditableTarget,
        isInSourceEditor,
        isFindBarVisible: isFindBarVisibleRef.current,
        hasModalOpen: hasModalRef.current,
      });

      if (!action) {
        return;
      }

      event.preventDefault();
      switch (action.type) {
        case "cycleWindow":
          void cycleDocumentWindow(action.backward);
          break;
        case "toggleComment":
          sourceEditorRef.current?.toggleComment();
          break;
        case "undoDoc":
          void undoDocument();
          break;
        case "redoDoc":
          void redoDocument();
          break;
        case "closeFind":
          handleCloseFind();
          break;
        case "layoutMode":
          handleSelectLayoutMode(action.mode);
          break;
        case "toggleEdit":
          void toggleVisualEditing();
          break;
        case "openFind":
          openFindBar(action.replace);
          break;
        case "findNext":
          void handleFindNext();
          break;
        case "findPrev":
          void handleFindPrev();
          break;
        case "toggleSidebar":
          void setSidebarOpen(!snapshotRef.current.isSidebarOpen);
          break;
        case "toggleInspector":
          void setInspectorOpen(!snapshotRef.current.isInspectorOpen);
          break;
        case "toggleDesignOverlay":
          void setDesignOverlay(
            !snapshotRef.current.isDesignOverlayEnabled,
            true,
          );
          break;
        case "openVersionHistory":
          openModal({ kind: "versionHistory" });
          break;
        case "createSnapshot":
          void createVersionSnapshot(null);
          break;
        case "zoom":
          if (action.delta > 0) {
            void zoomIn();
          } else if (action.delta < 0) {
            void zoomOut();
          } else {
            void zoomReset();
          }
          break;
        case "openSettings":
          openModal({ kind: "settings" });
          break;
        case "openQuickGuide":
          openModal({ kind: "quickGuide" });
          break;
      }
    };

    window.addEventListener("keydown", handleKeyDown);
    return () => {
      window.removeEventListener("keydown", handleKeyDown);
    };
  }, [
    handleCloseFind,
    handleFindNext,
    handleFindPrev,
    handleSelectLayoutMode,
    openFindBar,
    openModal,
  ]);

  const effectiveWordCount =
    layoutMode === "source" && localSourceChars !== null
      ? 0
      : snapshot.wordCount;
  const effectiveCharCount =
    layoutMode === "source" && localSourceChars !== null
      ? localSourceChars
      : snapshot.charCount;

  return (
    <div
      className="folio-workspace"
      data-pending-modal={activeModal?.kind ?? undefined}
    >
      <TopToolbar
        title={snapshot.title}
        dirty={snapshot.dirty || localDirtyHint}
        layoutMode={layoutMode}
        isSidebarOpen={snapshot.isSidebarOpen}
        isInspectorOpen={snapshot.isInspectorOpen}
        language={language}
        onToggleSidebar={() =>
          void setSidebarOpen(!snapshotRef.current.isSidebarOpen)
        }
        onToggleInspector={() =>
          void setInspectorOpen(!snapshotRef.current.isInspectorOpen)
        }
        onSelectLayoutMode={handleSelectLayoutMode}
        onRenameDocument={handleRenameDocument}
        onCopySource={handleCopySource}
        onOpenVersionHistory={() => openModal({ kind: "versionHistory" })}
        onOverlayChange={handleOverlayChange}
      />

      <div className="folio-workspace-middle">
        <Sidebar
          isOpen={snapshot.isSidebarOpen}
          selectedTab={snapshot.sidebarTab}
          folderPath={snapshot.folderPath}
          folderFiles={snapshot.folderFiles}
          currentFilePath={snapshot.filePath}
          outline={snapshot.outline}
          activeHeadingId={snapshot.activeHeadingId}
          annotations={snapshot.annotations}
          language={language}
          onSelectTab={(tab) => void setSidebarTab(tab)}
          onOpenFolder={() => void openFolderDialog()}
          onOpenFile={(path) => void openFilePath(path)}
          onSelectHeading={(id) => void scrollToHeading(id)}
          onSelectAnnotation={(index) => void scrollToAnnotation(index)}
          onDeleteAnnotation={(index) => void deleteAnnotation(index)}
        />

        <div className="folio-workspace-center">
          <ExternalChangeBanner
            visible={snapshot.externalChangePending}
            language={language}
            onReload={() => void reloadExternalDocument()}
            onIgnore={() => void ignoreExternalChange()}
          />

          <FindReplaceBar
            visible={isFindBarVisible}
            isReplaceVisible={isReplaceVisible}
            canReplace={canReplace}
            query={findQuery}
            replaceText={replaceText}
            currentMatch={findCurrentMatch}
            totalMatches={findTotalMatches}
            focusTrigger={findFocusTrigger}
            language={language}
            onQueryChange={(q) => void handleFindQueryChange(q)}
            onReplaceTextChange={setReplaceText}
            onToggleReplace={() => setIsReplaceVisible((v) => !v)}
            onFindNext={() => void handleFindNext()}
            onFindPrev={() => void handleFindPrev()}
            onReplaceCurrent={() => void handleReplaceCurrent()}
            onReplaceAll={() => void handleReplaceAll()}
            onClose={handleCloseFind}
          />

          <SplitWorkspace
            layoutMode={layoutMode}
            splitRatio={splitRatio}
            onSplitRatioChange={setSplitRatio}
            sourceEditorRef={sourceEditorRef}
            initialSourceHtml={initialSourceHtml}
            contentVersion={contentVersion}
            sourceFontSize={preferences.sourceFontSize}
            autoWrapLines={preferences.autoWrapLines}
            isVisualEditing={snapshot.isVisualEditing}
            isDesignOverlayEnabled={snapshot.isDesignOverlayEnabled}
            readingProgress={snapshot.readingProgress}
            readingAppearance={snapshot.readingAppearance}
            securityPolicy={snapshot.securityPolicy}
            securityReport={snapshot.securityReport}
            hasSavedFilePath={snapshot.filePath !== null}
            zoomLevel={snapshot.zoomLevel}
            language={language}
            layoutSyncTokens={[
              snapshot.isSidebarOpen,
              snapshot.isInspectorOpen,
              snapshot.externalChangePending,
              isFindBarVisible,
              isReplaceVisible,
              focusSyncToken,
            ]}
            onSyncSource={handleSyncSource}
            onStatsChange={handleStatsChange}
            onLocateInPreview={(offset) => void locateInPreview(offset)}
            onFormatSource={handleFormatSource}
            onDirtyLocalEdit={() => setLocalDirtyHint(true)}
            onToggleVisualEditing={() => void toggleVisualEditing()}
            onSelectSecurityPolicy={handleSelectSecurityPolicy}
            onOpenSecurityReport={() =>
              openModal({ kind: "security", isInitialPrompt: false })
            }
            onSelectReadingAppearance={handleSelectReadingAppearance}
            onSetDesignOverlay={handleSetDesignOverlay}
            onZoomOut={() => void zoomOut()}
            onZoomReset={() => void zoomReset()}
            onZoomIn={() => void zoomIn()}
            onOverlayChange={handleOverlayChange}
            onCanvasBoundsChange={handleCanvasBoundsChange}
          />
        </div>

        <InspectorPanel
          isOpen={snapshot.isInspectorOpen}
          element={snapshot.inspectorElement}
          rootVariables={snapshot.rootVariables}
          styleBlocks={snapshot.styleBlocks}
          language={language}
          onUpdateElement={(elementId, classes, inlineStyle) =>
            void updateInspectorElement(elementId, classes, inlineStyle)
          }
          onUpsertClassRule={(className, declarations) =>
            void upsertClassRule(className, declarations)
          }
          onUpdateRootVariable={(name, value) =>
            void updateRootVariable(name, value)
          }
          onInsertBaseTheme={() => void insertBaseTheme()}
          onUpdateCssBlock={(blockIndex, css) =>
            void updateCssBlock(blockIndex, css)
          }
          onAppendCssBlock={() => void appendCssBlock(null, null)}
        />
      </div>

      <BottomStatusBar
        dirty={snapshot.dirty || localDirtyHint}
        statusText={snapshot.statusText}
        layoutMode={layoutMode}
        isVisualEditing={snapshot.isVisualEditing}
        isInspectorOpen={snapshot.isInspectorOpen}
        isDesignOverlayEnabled={snapshot.isDesignOverlayEnabled}
        breadcrumb={snapshot.breadcrumb}
        selectedBreadcrumbIndex={snapshot.selectedBreadcrumbIndex}
        wordCount={effectiveWordCount}
        charCount={effectiveCharCount}
        language={language}
        onSelectBreadcrumb={(index) => void selectBreadcrumbIndex(index)}
      />

      <ToastHost
        toasts={toasts}
        language={language}
        hasModalOpen={hasRenderedModal}
        onDismiss={handleDismissToast}
      />

      <DropOverlay visible={isHtmlDragHovering} language={language} />

      <SecurityReviewModal
        open={activeModal?.kind === "security"}
        documentTitle={snapshot.title}
        hasSavedFilePath={snapshot.filePath !== null}
        report={snapshot.securityReport}
        currentPolicy={snapshot.securityPolicy}
        isInitialPrompt={
          activeModal?.kind === "security" ? activeModal.isInitialPrompt : false
        }
        language={language}
        onChoosePolicy={(policy, remember) => {
          handleSelectSecurityPolicy(policy, remember);
          setActiveModal(null);
        }}
        onClose={() => setActiveModal(null)}
      />

      <SettingsModal
        open={activeModal?.kind === "settings"}
        preferences={preferences}
        language={language}
        onUpdatePreferences={handleUpdatePreferences}
        onClose={() => setActiveModal(null)}
      />

      <TemplatePickerModal
        open={activeModal?.kind === "templatePicker"}
        language={language}
        onSelectTemplate={async (templateId) => {
          try {
            await newWindowFromTemplate(templateId);
          } catch {
            // Ignore transient window creation failures
          }
        }}
        onClose={() => setActiveModal(null)}
      />

      <QuickGuideModal
        open={activeModal?.kind === "quickGuide"}
        language={language}
        onClose={() => setActiveModal(null)}
      />

      <AboutModal
        open={activeModal?.kind === "about"}
        language={language}
        onClose={() => setActiveModal(null)}
      />

      <VersionHistoryModal
        open={activeModal?.kind === "versionHistory"}
        documentTitle={snapshot.title}
        hasSavedFilePath={snapshot.filePath !== null}
        language={language}
        onCaptureCurrentHtml={captureLatestHtmlForHistory}
        onRefreshSnapshots={listVersionSnapshots}
        onLoadSnapshotHtml={loadVersionSnapshot}
        onCreateManualSnapshot={handleCreateManualSnapshotForHistory}
        onDeleteSnapshot={deleteVersionSnapshot}
        onRestoreSnapshot={handleRestoreVersionSnapshot}
        onClose={() => setActiveModal(null)}
      />
    </div>
  );
}

export default App;
