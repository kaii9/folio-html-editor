import { invoke } from "@tauri-apps/api/core";
import { getCurrentWebview } from "@tauri-apps/api/webview";
import type {
  AppPreferencesData,
  CoreStatus,
  DocumentSecurityPolicy,
  FindMatchCounts,
  GetFullSourceResponse,
  HostShortcutPayload,
  HTMLDiffResult,
  HtmlDragHoverPayload,
  LocateSourcePayload,
  MenuActionPayload,
  OpenWindowDto,
  QuickGuideDto,
  ReadingAppearance,
  SourceSyncPayload,
  SummaryTemplate,
  SyncSourceResponse,
  ToastPayload,
  VersionSnapshot,
  VersionSnapshotSaveOutcome,
  WindowFocusedPayload,
  WorkspaceLayoutMode,
  WorkspaceSnapshotDto,
} from "./types.ts";

export type UnlistenFn = () => void;

export const TAURI_EVENTS = {
  SNAPSHOT: "workspace://snapshot",
  SOURCE_SYNC: "workspace://source-sync",
  LOCATE_SOURCE: "workspace://locate-source",
  TOAST: "workspace://toast",
  HTML_DRAG_HOVER: "workspace://html-drag-hover",
  HOST_SHORTCUT: "workspace://host-shortcut",
  WINDOW_FOCUSED: "workspace://focused",
  MENU_ACTION: "workspace://menu-action",
} as const;

export function isTauriRuntime(): boolean {
  return typeof window !== "undefined" && "__TAURI_INTERNALS__" in window;
}

const PREVIEW_HTML = [
  "<!DOCTYPE html>",
  "<html>",
  "<head>",
  '  <meta charset="utf-8">',
  "  <title>Untitled</title>",
  "</head>",
  "<body>",
  "  <p></p>",
  "</body>",
  "</html>",
].join("\n");

function fallbackCoreStatus(): CoreStatus {
  return {
    ready: true,
    engine: "folio-core",
    version: "1.2.0",
  };
}

function fallbackPreferences(): AppPreferencesData {
  return {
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
}

function fallbackWorkspaceSnapshot(): WorkspaceSnapshotDto {
  return {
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
}

function fallbackFindCounts(): FindMatchCounts {
  return { total: 0, current: 0, replaced: 0 };
}

async function invokeOrFallback<T>(
  command: string,
  args: Record<string, unknown> | undefined,
  fallback: () => T,
): Promise<T> {
  if (!isTauriRuntime()) {
    return fallback();
  }
  return invoke<T>(command, args);
}

async function invokeVoid(
  command: string,
  args?: Record<string, unknown>,
): Promise<void> {
  if (!isTauriRuntime()) {
    return undefined;
  }
  await invoke<void>(command, args);
}

async function listenWebviewEvent<T>(
  eventName: string,
  handler: (payload: T) => void,
): Promise<UnlistenFn> {
  if (!isTauriRuntime()) {
    return () => {};
  }
  return getCurrentWebview().listen<T>(eventName, (event) => {
    handler(event.payload);
  });
}

// ============================================================================
// Core & Workspace Commands (1 + 23)
// ============================================================================

export function getCoreStatus(): Promise<CoreStatus> {
  return invokeOrFallback("get_core_status", undefined, fallbackCoreStatus);
}

export function getWorkspaceSnapshot(): Promise<WorkspaceSnapshotDto> {
  return invokeOrFallback(
    "get_workspace_snapshot",
    undefined,
    fallbackWorkspaceSnapshot,
  );
}

export function getFullSource(): Promise<GetFullSourceResponse> {
  return invokeOrFallback("get_full_source", undefined, () => ({
    fullHtml: PREVIEW_HTML,
    contentVersion: 0,
  }));
}

export function listTemplates(): Promise<SummaryTemplate[]> {
  return invokeOrFallback("list_templates", undefined, () => [
    {
      id: "blank",
      name: "Blank Document",
      description: "Clean HTML5 summary template",
      html: PREVIEW_HTML,
    },
  ]);
}

export function newBlankWindow(): Promise<string> {
  return invokeOrFallback("new_blank_window", undefined, () => "win-preview");
}

export function newWindowFromTemplate(templateId: string): Promise<string> {
  return invokeOrFallback(
    "new_window_from_template",
    { templateId },
    () => "win-preview",
  );
}

export function openFileDialog(): Promise<string[]> {
  return invokeOrFallback("open_file_dialog", undefined, () => []);
}

export function openFilePath(path: string): Promise<string[]> {
  return invokeOrFallback("open_file_path", { path }, () => []);
}

export function openFolderDialog(): Promise<void> {
  return invokeVoid("open_folder_dialog");
}

export function loadFolder(path: string): Promise<void> {
  return invokeVoid("load_folder", { path });
}

export function getRecentPaths(): Promise<string[]> {
  return invokeOrFallback("get_recent_paths", undefined, () => []);
}

export function clearRecentPaths(): Promise<void> {
  return invokeVoid("clear_recent_paths");
}

export function saveDocument(): Promise<boolean> {
  return invokeOrFallback("save_document", undefined, () => false);
}

export function saveDocumentAs(): Promise<boolean> {
  return invokeOrFallback("save_document_as", undefined, () => false);
}

export function renameDocument(newName: string): Promise<string> {
  return invokeOrFallback("rename_document", { newName }, () => newName);
}

export function reloadExternalDocument(): Promise<void> {
  return invokeVoid("reload_external_document");
}

export function ignoreExternalChange(): Promise<void> {
  return invokeVoid("ignore_external_change");
}

export function closeWindowConfirm(): Promise<boolean> {
  return invokeOrFallback("close_window_confirm", undefined, () => false);
}

export function setDocBounds(
  x: number,
  y: number,
  width: number,
  height: number,
): Promise<void> {
  return invokeVoid("set_doc_bounds", { x, y, width, height });
}

export function setDocVisible(visible: boolean): Promise<void> {
  return invokeVoid("set_doc_visible", { visible });
}

export function focusDocWebview(): Promise<void> {
  return invokeVoid("focus_doc_webview");
}

export function focusDocumentWindow(targetWinLabel: string): Promise<void> {
  return invokeVoid("focus_document_window", { targetWinLabel });
}

export function cycleDocumentWindow(backward: boolean): Promise<void> {
  return invokeVoid("cycle_document_window", { backward });
}

export function listOpenWindows(): Promise<OpenWindowDto[]> {
  return invokeOrFallback("list_open_windows", undefined, () => []);
}

// ============================================================================
// Editor & Navigation Commands (33)
// ============================================================================

export function setLayoutMode(mode: WorkspaceLayoutMode): Promise<void> {
  return invokeVoid("set_layout_mode", { mode });
}

export function toggleVisualEditing(): Promise<void> {
  return invokeVoid("toggle_visual_editing");
}

export function setDesignOverlay(
  enabled: boolean,
  announce: boolean,
): Promise<void> {
  return invokeVoid("set_design_overlay", { enabled, announce });
}

export function setReadingAppearance(
  appearance: ReadingAppearance,
): Promise<void> {
  return invokeVoid("set_reading_appearance", { appearance });
}

export function setSidebarOpen(open: boolean): Promise<void> {
  return invokeVoid("set_sidebar_open", { open });
}

export function setInspectorOpen(open: boolean): Promise<void> {
  return invokeVoid("set_inspector_open", { open });
}

export function setSidebarTab(tab: number): Promise<void> {
  return invokeVoid("set_sidebar_tab", { tab });
}

export function zoomIn(): Promise<number> {
  return invokeOrFallback("zoom_in", undefined, () => 1.0);
}

export function zoomOut(): Promise<number> {
  return invokeOrFallback("zoom_out", undefined, () => 1.0);
}

export function zoomReset(): Promise<number> {
  return invokeOrFallback("zoom_reset", undefined, () => 1.0);
}

export function undoDocument(): Promise<void> {
  return invokeVoid("undo_document");
}

export function redoDocument(): Promise<void> {
  return invokeVoid("redo_document");
}

export function captureFullSource(): Promise<GetFullSourceResponse> {
  return invokeOrFallback("capture_full_source", undefined, () => ({
    fullHtml: PREVIEW_HTML,
    contentVersion: 0,
  }));
}

export function syncSourceEdit(
  source: string,
  baseVersion?: number | null,
): Promise<SyncSourceResponse> {
  return invokeOrFallback(
    "sync_source_edit",
    { source, baseVersion: baseVersion ?? null },
    () => ({
      accepted: true,
      contentVersion: (baseVersion ?? 0) + 1,
      headChanged: false,
      needsDocReload: false,
      dirty: true,
    }),
  );
}

export function formatHtmlSource(source: string): Promise<string> {
  return invokeOrFallback("format_html_source", { source }, () => source);
}

export function formatDocCommand(
  command: string,
  value?: string | null,
): Promise<void> {
  return invokeVoid("format_doc_command", { command, value: value ?? null });
}

export function openDocLinkPopover(): Promise<void> {
  return invokeVoid("open_doc_link_popover");
}

export function insertDocBlock(
  kind: string,
  payload?: string | null,
): Promise<void> {
  return invokeVoid("insert_doc_block", { kind, payload: payload ?? null });
}

export function insertImageDialog(): Promise<void> {
  return invokeVoid("insert_image_dialog");
}

export function pastePlainTextToDoc(plainText: string): Promise<void> {
  return invokeVoid("paste_plain_text_to_doc", { plainText });
}

export function scrollToHeading(id: string): Promise<void> {
  return invokeVoid("scroll_to_heading", { id });
}

export function scrollToAnnotation(index: number): Promise<void> {
  return invokeVoid("scroll_to_annotation", { index });
}

export function deleteAnnotation(index: number): Promise<void> {
  return invokeVoid("delete_annotation", { index });
}

export function locateInPreview(utf16Offset: number): Promise<boolean> {
  return invokeOrFallback(
    "locate_in_preview",
    { utf16Offset },
    () => false,
  );
}

export function selectBreadcrumbIndex(index: number): Promise<void> {
  return invokeVoid("select_breadcrumb_index", { index });
}

export function navDocBack(): Promise<boolean> {
  return invokeOrFallback("nav_doc_back", undefined, () => false);
}

export function navDocForward(): Promise<boolean> {
  return invokeOrFallback("nav_doc_forward", undefined, () => false);
}

export function findInDoc(query: string): Promise<FindMatchCounts> {
  return invokeOrFallback("find_in_doc", { query }, fallbackFindCounts);
}

export function findNextInDoc(): Promise<FindMatchCounts> {
  return invokeOrFallback("find_next_in_doc", undefined, fallbackFindCounts);
}

export function findPrevInDoc(): Promise<FindMatchCounts> {
  return invokeOrFallback("find_prev_in_doc", undefined, fallbackFindCounts);
}

export function replaceCurrentInDoc(
  replacement: string,
): Promise<FindMatchCounts> {
  return invokeOrFallback(
    "replace_current_in_doc",
    { replacement },
    fallbackFindCounts,
  );
}

export function replaceAllInDoc(
  replacement: string,
): Promise<FindMatchCounts> {
  return invokeOrFallback(
    "replace_all_in_doc",
    { replacement },
    fallbackFindCounts,
  );
}

export function clearFindInDoc(): Promise<void> {
  return invokeVoid("clear_find_in_doc");
}

// ============================================================================
// Inspector, History, Security, Preferences & Export Commands (23)
// ============================================================================

export function updateInspectorElement(
  elementId: string,
  classes: string[],
  inlineStyle: Record<string, string>,
): Promise<void> {
  return invokeVoid("update_inspector_element", {
    elementId,
    classes,
    inlineStyle,
  });
}

export function updateCssBlock(
  blockIndex: number,
  css: string,
): Promise<void> {
  return invokeVoid("update_css_block", { blockIndex, css });
}

export function appendCssBlock(
  css?: string | null,
  id?: string | null,
): Promise<void> {
  return invokeVoid("append_css_block", {
    css: css ?? null,
    id: id ?? null,
  });
}

export function updateRootVariable(
  name: string,
  value: string,
): Promise<void> {
  return invokeVoid("update_root_variable", { name, value });
}

export function upsertClassRule(
  className: string,
  declarations: Record<string, string>,
): Promise<void> {
  return invokeVoid("upsert_class_rule", { className, declarations });
}

export function insertBaseTheme(): Promise<void> {
  return invokeVoid("insert_base_theme");
}

export function listVersionSnapshots(): Promise<VersionSnapshot[]> {
  return invokeOrFallback("list_version_snapshots", undefined, () => []);
}

export function loadVersionSnapshot(id: string): Promise<string | null> {
  return invokeOrFallback("load_version_snapshot", { id }, () => null);
}

export function createVersionSnapshot(
  label?: string | null,
): Promise<VersionSnapshotSaveOutcome | null> {
  return invokeOrFallback(
    "create_version_snapshot",
    { label: label ?? null },
    () => null,
  );
}

export function deleteVersionSnapshot(id: string): Promise<void> {
  return invokeVoid("delete_version_snapshot", { id });
}

export function restoreVersionSnapshot(id: string): Promise<boolean> {
  return invokeOrFallback("restore_version_snapshot", { id }, () => false);
}

export function computeHtmlDiff(
  oldHtml: string,
  newHtml: string,
  contextLines?: number | null,
): Promise<HTMLDiffResult> {
  return invokeOrFallback(
    "compute_html_diff",
    {
      oldHtml,
      newHtml,
      contextLines: contextLines ?? null,
    },
    () => ({
      allLines: [],
      hunks: [],
      stats: {
        addedLines: 0,
        removedLines: 0,
        unchangedLines: 0,
        hunkCount: 0,
      },
    }),
  );
}

export function applySecurityPolicy(
  policy: DocumentSecurityPolicy,
  rememberForFile: boolean,
): Promise<void> {
  return invokeVoid("apply_security_policy", { policy, rememberForFile });
}

export function clearTrustedDocuments(): Promise<number> {
  return invokeOrFallback("clear_trusted_documents", undefined, () => 0);
}

export function trustedDocumentsCount(): Promise<number> {
  return invokeOrFallback("trusted_documents_count", undefined, () => 0);
}

export function getPreferences(): Promise<AppPreferencesData> {
  return invokeOrFallback(
    "get_preferences",
    undefined,
    fallbackPreferences,
  );
}

export function updatePreferences(
  prefs: AppPreferencesData,
): Promise<AppPreferencesData> {
  return invokeOrFallback("update_preferences", { prefs }, () => ({ ...prefs }));
}

export function getQuickGuideInfo(): Promise<QuickGuideDto> {
  return invokeOrFallback("get_quick_guide_info", undefined, () => ({
    title: "Folio HTML Summary Editor",
    body: "Ctrl+1 / Ctrl+2 / Ctrl+3: Source / Split / Read Mode",
    version: "1.2.0",
    appName: "Folio",
  }));
}

export function bundleSingleFileHtml(): Promise<void> {
  return invokeVoid("bundle_single_file_html");
}

export function exportPdf(): Promise<void> {
  return invokeVoid("export_pdf");
}

export function exportFullPagePng(): Promise<void> {
  return invokeVoid("export_full_page_png");
}

export function printDocument(): Promise<void> {
  return invokeVoid("print_document");
}

export function revealInExplorer(path: string): Promise<void> {
  return invokeVoid("reveal_in_explorer", { path });
}

// ============================================================================
// Event Subscriptions (8)
// ============================================================================

export function onWorkspaceSnapshot(
  handler: (payload: WorkspaceSnapshotDto) => void,
): Promise<UnlistenFn> {
  return listenWebviewEvent<WorkspaceSnapshotDto>(
    TAURI_EVENTS.SNAPSHOT,
    handler,
  );
}

export function onSourceSync(
  handler: (payload: SourceSyncPayload) => void,
): Promise<UnlistenFn> {
  return listenWebviewEvent<SourceSyncPayload>(
    TAURI_EVENTS.SOURCE_SYNC,
    handler,
  );
}

export function onLocateSource(
  handler: (payload: LocateSourcePayload) => void,
): Promise<UnlistenFn> {
  return listenWebviewEvent<LocateSourcePayload>(
    TAURI_EVENTS.LOCATE_SOURCE,
    handler,
  );
}

export function onToast(
  handler: (payload: ToastPayload) => void,
): Promise<UnlistenFn> {
  return listenWebviewEvent<ToastPayload>(TAURI_EVENTS.TOAST, handler);
}

export function onHtmlDragHover(
  handler: (payload: HtmlDragHoverPayload) => void,
): Promise<UnlistenFn> {
  return listenWebviewEvent<HtmlDragHoverPayload>(
    TAURI_EVENTS.HTML_DRAG_HOVER,
    handler,
  );
}

export function onHostShortcut(
  handler: (payload: HostShortcutPayload) => void,
): Promise<UnlistenFn> {
  return listenWebviewEvent<HostShortcutPayload>(
    TAURI_EVENTS.HOST_SHORTCUT,
    handler,
  );
}

export function onWindowFocused(
  handler: (payload: WindowFocusedPayload) => void,
): Promise<UnlistenFn> {
  return listenWebviewEvent<WindowFocusedPayload>(
    TAURI_EVENTS.WINDOW_FOCUSED,
    handler,
  );
}

export function onMenuAction(
  handler: (payload: MenuActionPayload) => void,
): Promise<UnlistenFn> {
  return listenWebviewEvent<MenuActionPayload>(
    TAURI_EVENTS.MENU_ACTION,
    handler,
  );
}
