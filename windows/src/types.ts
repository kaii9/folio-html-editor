export type WorkspaceLayoutMode = "source" | "split" | "read";

export type ReadingAppearance = "original" | "sepia" | "dark";

export type AppLanguage = "system" | "en" | "zh-Hans";

export type ImageInsertMode = "base64" | "relativeAssets";

export type WindowOpenMode = "tabbed" | "separate" | "hybrid";

export type ViewMode = "read" | "edit" | "design" | "split" | "source";

export type DocumentSecurityPolicy = "isolated" | "scriptsOnly" | "trusted";

export type SecurityRiskSeverity = "low" | "medium" | "high";

export type SecurityFindingKind =
  | "bridgeAccessAttempt"
  | "externalScript"
  | "networkExfiltrationAPI"
  | "autoRedirectOrPopup"
  | "externalFormSubmission"
  | "externalIframeOrObject"
  | "dynamicCodeExecution"
  | "externalResource"
  | "inlineScriptOrHandler";

export type DiffLineKind = "unchanged" | "removed" | "added";

export type VersionSnapshotKind = "initial" | "autoSave" | "manual" | "preRestore";

export type MenuActionId =
  | "app_about"
  | "app_settings"
  | "app_quit"
  | "file_new"
  | "file_new_template"
  | "file_open"
  | "file_open_folder"
  | "file_clear_recent"
  | "file_close"
  | "file_save"
  | "file_save_as"
  | "file_create_snapshot"
  | "file_version_history"
  | "file_export_pdf"
  | "file_export_png"
  | "file_bundle_html"
  | "file_print"
  | "edit_undo"
  | "edit_redo"
  | "edit_paste_plain"
  | "edit_find"
  | "edit_find_replace"
  | "edit_find_next"
  | "edit_find_prev"
  | "edit_toggle_comment"
  | "format_bold"
  | "format_italic"
  | "format_underline"
  | "format_strikethrough"
  | "format_code"
  | "format_highlight"
  | "format_link"
  | "format_clear"
  | "insert_h1"
  | "insert_h2"
  | "insert_h3"
  | "insert_p"
  | "insert_ul"
  | "insert_ol"
  | "insert_todo"
  | "insert_callout"
  | "insert_code"
  | "insert_table"
  | "insert_details"
  | "insert_hr"
  | "insert_image"
  | "view_source"
  | "view_split"
  | "view_read"
  | "view_toggle_edit"
  | "view_nav_back"
  | "view_nav_forward"
  | "view_toggle_sidebar"
  | "view_toggle_inspector"
  | "view_toggle_design_overlay"
  | "view_zoom_in"
  | "view_zoom_out"
  | "view_zoom_reset"
  | "win_cycle_next"
  | "win_cycle_prev"
  | "help_quick_guide";

export interface CoreStatus {
  ready: boolean;
  engine: string;
  version: string;
}

export interface FolderFileDto {
  name: string;
  path: string;
}

export interface InspectorElementDto {
  tag: string;
  id: string;
  classes: string[];
  styles: Record<string, string>;
  textSnippet: string | null;
}

export interface OutlineItem {
  id: string;
  level: number;
  title: string;
  index: number;
  rawTag: string;
}

export interface ReadingAnnotation {
  id: string;
  index: number;
  text: string;
  note: string | null;
  color: string;
}

export interface StyleBlock {
  id: string;
  index: number;
  openTag: string;
  css: string;
}

export interface CSSVariable {
  name: string;
  value: string;
  isColor: boolean;
}

export interface SecurityFinding {
  id: string;
  kind: SecurityFindingKind;
  severity: SecurityRiskSeverity;
  title: string;
  detail: string;
  count: number;
}

export interface HTMLSecurityReport {
  findings: SecurityFinding[];
  externalDomains: string[];
  highestSeverity: SecurityRiskSeverity | null;
}

export interface WorkspaceSnapshotDto {
  winLabel: string;
  uiLabel: string;
  docLabel: string;
  title: string;
  filePath: string | null;
  dirty: boolean;
  layoutMode: WorkspaceLayoutMode;
  isVisualEditing: boolean;
  isDesignOverlayEnabled: boolean;
  readingAppearance: ReadingAppearance;
  isSidebarOpen: boolean;
  isInspectorOpen: boolean;
  sidebarTab: number;
  zoomLevel: number;
  wordCount: number;
  charCount: number;
  readingProgress: number;
  statusText: string;
  breadcrumb: string[];
  selectedBreadcrumbIndex: number | null;
  activeHeadingId: string;
  securityPolicy: DocumentSecurityPolicy;
  securityReport: HTMLSecurityReport;
  shouldPromptSecurityReview: boolean;
  externalChangePending: boolean;
  canUndo: boolean;
  canRedo: boolean;
  language: string;
  folderPath: string | null;
  folderFiles: FolderFileDto[];
  outline: OutlineItem[];
  annotations: ReadingAnnotation[];
  styleBlocks: StyleBlock[];
  rootVariables: CSSVariable[];
  inspectorElement: InspectorElementDto;
  reloadSeq: number;
}

export interface GetFullSourceResponse {
  fullHtml: string;
  contentVersion: number;
}

export interface SyncSourceResponse {
  accepted: boolean;
  contentVersion: number;
  headChanged: boolean;
  needsDocReload: boolean;
  dirty: boolean;
}

export interface FindMatchCounts {
  total: number;
  current: number;
  replaced: number;
}

export interface OpenWindowDto {
  winLabel: string;
  title: string;
  dirty: boolean;
  focused: boolean;
}

export interface SummaryTemplate {
  id: string;
  name: string;
  description: string;
  html: string;
}

export interface SourceRange {
  location: number;
  length: number;
}

export interface SourceElementHint {
  tag: string;
  elementId: string | null;
  classes: string[];
  href: string | null;
  textSnippet: string | null;
  sourceRange: SourceRange;
}

export interface SourceSyncPayload {
  winLabel: string;
  fullHtml: string;
  contentVersion: number;
  scrollHint: SourceElementHint | null;
  selectRange: boolean;
}

export interface LocateSourcePayload {
  winLabel: string;
  range: SourceRange;
  selectRange: boolean;
}

export interface ToastPayload {
  level: "info" | "success" | "warning" | "error" | string;
  message: string;
}

export interface HtmlDragHoverPayload {
  winLabel: string;
  hovering: boolean;
}

export interface HostShortcutPayload {
  winLabel: string;
  shortcut: string;
}

export interface WindowFocusedPayload {
  winLabel: string;
  focused: boolean;
}

export interface MenuActionPayload {
  winLabel: string;
  action: MenuActionId | string;
}

export interface VersionSnapshot {
  id: string;
  timestamp: number;
  label: string;
  kind: VersionSnapshotKind;
  contentSHA256: string;
  byteCount: number;
  charCount: number;
  lineCount: number;
  fileName: string;
}

export interface VersionSnapshotSaveOutcome {
  outcome: "created" | "deduplicated";
  snapshot: VersionSnapshot;
}

export interface HTMLDiffLine {
  id: number;
  kind: DiffLineKind;
  oldLineNumber: number | null;
  newLineNumber: number | null;
  text: string;
}

export interface HTMLDiffHunk {
  id: number;
  oldStartLine: number;
  oldLineCount: number;
  newStartLine: number;
  newLineCount: number;
  lines: HTMLDiffLine[];
}

export interface HTMLDiffStats {
  addedLines: number;
  removedLines: number;
  unchangedLines: number;
  hunkCount: number;
}

export interface HTMLDiffResult {
  allLines: HTMLDiffLine[];
  hunks: HTMLDiffHunk[];
  stats: HTMLDiffStats;
}

export interface AppPreferencesData {
  appLanguage: AppLanguage;
  imageInsertMode: ImageInsertMode;
  defaultViewMode: ViewMode;
  sourceFontSize: number;
  autoWrapLines: boolean;
  autoBackup: boolean;
  windowOpenMode: WindowOpenMode;
  autoScanUnknownHtml: boolean;
  showDesignOverlay: boolean;
}

export interface QuickGuideDto {
  title: string;
  body: string;
  version: string;
  appName: string;
}
