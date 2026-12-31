import type {
  DocumentSecurityPolicy,
  HTMLDiffStats,
  ReadingAppearance,
  SecurityRiskSeverity,
  VersionSnapshotKind,
  WorkspaceLayoutMode,
} from "./types.ts";

export const SHORTCUTS = {
  source: "Ctrl+1",
  split: "Ctrl+2",
  read: "Ctrl+3",
  toggleEdit: "Ctrl+E",
  find: "Ctrl+F",
  replace: "Ctrl+H",
  findNext: "Ctrl+G",
  findPrev: "Ctrl+Shift+G",
  toggleComment: "Ctrl+/",
  sidebar: "Ctrl+Shift+B",
  inspector: "Ctrl+Shift+I",
  designOverlay: "Ctrl+Alt+B",
  versionHistory: "Ctrl+Alt+H",
  createSnapshot: "Ctrl+Alt+S",
  save: "Ctrl+S",
  saveAs: "Ctrl+Shift+S",
  newWindow: "Ctrl+N",
  newFromTemplate: "Ctrl+Shift+N",
  openFile: "Ctrl+O",
  openFolder: "Ctrl+Shift+O",
  closeWindow: "Ctrl+W",
  print: "Ctrl+P",
  pastePlain: "Ctrl+Shift+V",
  zoomIn: "Ctrl+=",
  zoomOut: "Ctrl+-",
  zoomReset: "Ctrl+0",
  nextWindow: "Ctrl+Tab",
  prevWindow: "Ctrl+Shift+Tab",
  navBack: "Alt+[",
  navForward: "Alt+]",
  settings: "Ctrl+,",
  quickGuide: "F1",
} as const;

export function resolveIsChinese(language?: string): boolean {
  const raw = language?.trim().toLowerCase() ?? "";
  if (raw && raw !== "system") {
    if (raw.startsWith("zh")) {
      return true;
    }
    if (raw.startsWith("en")) {
      return false;
    }
    return false;
  }

  const navLang =
    typeof navigator !== "undefined" && typeof navigator.language === "string"
      ? navigator.language.trim().toLowerCase()
      : "";
  return navLang.startsWith("zh");
}

export function t(zh: string, en: string, language?: string): string {
  return resolveIsChinese(language) ? zh : en;
}

export function shortcutHint(mode: WorkspaceLayoutMode): string {
  switch (mode) {
    case "source":
      return SHORTCUTS.source;
    case "split":
      return SHORTCUTS.split;
    case "read":
      return SHORTCUTS.read;
  }
}

export function layoutModeTitle(
  mode: WorkspaceLayoutMode,
  language?: string,
): string {
  switch (mode) {
    case "source":
      return t("源码", "Source", language);
    case "split":
      return t("分屏", "Split", language);
    case "read":
      return t("阅读", "Read", language);
  }
}

export function securityPolicyTitle(
  policy: DocumentSecurityPolicy,
  language?: string,
): string {
  switch (policy) {
    case "isolated":
      return t("安全隔离", "Isolated", language);
    case "scriptsOnly":
      return t("仅放行本地脚本", "Scripts Only", language);
    case "trusted":
      return t("信任此文件", "Trust Document", language);
  }
}

export function snapshotKindTitle(
  kind: VersionSnapshotKind,
  language?: string,
): string {
  switch (kind) {
    case "initial":
      return t("初始基准", "Baseline", language);
    case "autoSave":
      return t("自动保存", "Auto-Save", language);
    case "manual":
      return t("手动快照", "Manual Snapshot", language);
    case "preRestore":
      return t("回滚前备份", "Pre-Restore Backup", language);
  }
}

export function diffStatsSummary(
  stats: HTMLDiffStats,
  language?: string,
): string {
  if (stats.addedLines === 0 && stats.removedLines === 0) {
    return t("内容完全一致", "No changes", language);
  }
  if (resolveIsChinese(language)) {
    return `+${stats.addedLines} -${stats.removedLines}（${stats.hunkCount} 处变更）`;
  }
  const unit = stats.hunkCount === 1 ? "change" : "changes";
  return `+${stats.addedLines} -${stats.removedLines} (${stats.hunkCount} ${unit})`;
}

export function securitySummaryTitle(
  highestSeverity: SecurityRiskSeverity | null,
  language?: string,
): string {
  switch (highestSeverity) {
    case null:
      return t("未发现安全风险", "No security risks detected", language);
    case "high":
      return t("检测到高风险活动内容", "High-risk active content detected", language);
    case "medium":
      return t(
        "检测到外部联网或嵌入内容",
        "External network or embedded content detected",
        language,
      );
    case "low":
      return t("检测到页面内嵌脚本", "Inline script detected", language);
  }
}

export function securityPolicyDescription(
  policy: DocumentSecurityPolicy,
  language?: string,
): string {
  switch (policy) {
    case "isolated":
      return t(
        "禁用页面脚本与外部联网，仅渲染本地安全内容",
        "Disable page scripts and external networking, only rendering safe local content",
        language,
      );
    case "scriptsOnly":
      return t(
        "允许本地交互脚本（目录/图表），继续禁止所有外网请求",
        "Allow local interactive scripts (TOC/charts) while blocking all external network requests",
        language,
      );
    case "trusted":
      return t(
        "放行页面脚本与外链图片/字体/视频，原生桥仍受隔离保护",
        "Allow page scripts and external images/fonts/media; native bridge remains isolated",
        language,
      );
  }
}

export function securitySeverityTitle(
  severity: SecurityRiskSeverity,
  language?: string,
): string {
  switch (severity) {
    case "high":
      return t("高风险", "High Risk", language);
    case "medium":
      return t("中风险", "Medium Risk", language);
    case "low":
      return t("低风险", "Low Risk", language);
  }
}

export function readingAppearanceTitle(
  appearance: ReadingAppearance,
  language?: string,
): string {
  switch (appearance) {
    case "original":
      return t("原样显示", "Original", language);
    case "sepia":
      return t("暖纸护眼", "Sepia", language);
    case "dark":
      return t("暗夜阅读", "Dark", language);
  }
}

export function readingAppearanceSubtitle(
  appearance: ReadingAppearance,
  language?: string,
): string {
  switch (appearance) {
    case "original":
      return t("保留文档原始配色", "Keep original colors", language);
    case "sepia":
      return t("柔和暖纸底色，减轻刺眼感", "Warm paper tint", language);
    case "dark":
      return t("夜间暗色画布，保留图片原色", "Dark canvas, preserves images", language);
  }
}
