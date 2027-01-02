// @ts-ignore -- @types/node is not in frontend devDependencies
import test from "node:test";
// @ts-ignore -- @types/node is not in frontend devDependencies
import assert from "node:assert/strict";
import {
  FileRenameHelper,
  SplitLayoutMath,
  WindowChromeMetrics,
  ZoomMath,
  computeBreadcrumbScrollLeft,
  normalizeColorToHex,
  parseNumericPx,
} from "./layoutMath.ts";
import {
  SHORTCUTS,
  diffStatsSummary,
  layoutModeTitle,
  resolveIsChinese,
  securityPolicyTitle,
  shortcutHint,
  snapshotKindTitle,
  t,
} from "../l10n.ts";
import {
  TAURI_EVENTS,
  computeHtmlDiff,
  getCoreStatus,
  getFullSource,
  getPreferences,
  getQuickGuideInfo,
  getRecentPaths,
  getWorkspaceSnapshot,
  isTauriRuntime,
  listOpenWindows,
  listTemplates,
  listVersionSnapshots,
  onHostShortcut,
  onHtmlDragHover,
  onLocateSource,
  onMenuAction,
  onSourceSync,
  onToast,
  onWindowFocused,
  onWorkspaceSnapshot,
  setLayoutMode,
  trustedDocumentsCount,
  zoomIn,
} from "../tauriApi.ts";

test("test_split_layout_math_defaults_and_clamping", () => {
  assert.equal(SplitLayoutMath.DEFAULT_RATIO, 0.46);
  assert.equal(SplitLayoutMath.MIN_PANE_WIDTH, 260);

  // Wide screen clamping to [260 / W, 1 - 260 / W]
  const width = 1000;
  assert.equal(SplitLayoutMath.clampRatio(0.1, width), 0.26);
  assert.equal(SplitLayoutMath.clampRatio(0.9, width), 0.74);
  assert.equal(SplitLayoutMath.clampRatio(0.5, width), 0.5);

  // Narrow screen (< 520px) fallback clamping to [0.25, 0.75]
  assert.equal(SplitLayoutMath.clampRatio(0.1, 400), 0.25);
  assert.equal(SplitLayoutMath.clampRatio(0.95, 400), 0.75);
  assert.equal(SplitLayoutMath.clampRatio(0.5, 400), 0.5);

  // Non-finite or non-positive widths & non-finite ratios
  assert.equal(SplitLayoutMath.clampRatio(0.5, 0), 0.46);
  assert.equal(SplitLayoutMath.clampRatio(0.5, -100), 0.46);
  assert.equal(SplitLayoutMath.clampRatio(0.5, Number.NaN), 0.46);
  assert.equal(SplitLayoutMath.clampRatio(Number.NaN, 1000), 0.46);
  assert.equal(SplitLayoutMath.clampRatio(Number.POSITIVE_INFINITY, 1000), 0.46);

  // Drag computation
  assert.ok(
    Math.abs(SplitLayoutMath.ratioFromDrag(0.46, 100, 1000) - 0.56) < 1e-12,
  );
  assert.equal(SplitLayoutMath.ratioFromDrag(0.46, -500, 1000), 0.26);
  assert.equal(SplitLayoutMath.ratioFromDrag(0.46, 500, 1000), 0.74);
  assert.equal(SplitLayoutMath.ratioFromDrag(0.46, Number.NaN, 1000), 0.46);
  assert.equal(SplitLayoutMath.ratioFromDrag(0.46, 100, 0), 0.46);
});

test("test_zoom_math_stepping_and_formatting", () => {
  assert.equal(ZoomMath.DEFAULT_ZOOM, 1.0);
  assert.equal(ZoomMath.MIN_ZOOM, 0.5);
  assert.equal(ZoomMath.MAX_ZOOM, 2.0);
  assert.equal(ZoomMath.STEP, 0.1);

  // No IEEE-754 floating-point drift across repeated steps
  let z = 0.5;
  z = ZoomMath.stepUp(z);
  assert.equal(z, 0.6);
  z = ZoomMath.stepUp(z);
  assert.equal(z, 0.7);
  z = ZoomMath.stepUp(z);
  assert.equal(z, 0.8);
  z = ZoomMath.stepUp(0.1);
  assert.equal(z, 0.5); // clamped to MIN_ZOOM 0.5

  assert.equal(ZoomMath.stepUp(1.0), 1.1);
  assert.equal(ZoomMath.stepUp(1.1), 1.2);
  assert.equal(ZoomMath.stepUp(1.9), 2.0);
  assert.equal(ZoomMath.stepUp(2.0), 2.0);

  assert.equal(ZoomMath.stepDown(1.0), 0.9);
  assert.equal(ZoomMath.stepDown(0.6), 0.5);
  assert.equal(ZoomMath.stepDown(0.5), 0.5);

  assert.equal(ZoomMath.stepUp(Number.NaN), 1.0);
  assert.equal(ZoomMath.stepDown(Number.POSITIVE_INFINITY), 1.0);

  assert.equal(ZoomMath.percentageString(1.0), "100%");
  assert.equal(ZoomMath.percentageString(1.1), "110%");
  assert.equal(ZoomMath.percentageString(0.5), "50%");
  assert.equal(ZoomMath.percentageString(Number.NaN), "100%");
});

test("test_file_rename_stem", () => {
  assert.equal(FileRenameHelper.stem("document.html"), "document");
  assert.equal(FileRenameHelper.stem("document.htm"), "document");
  assert.equal(FileRenameHelper.stem("report.v2.HTML"), "report.v2");
  assert.equal(FileRenameHelper.stem("LEGACY.HTM"), "LEGACY");
  assert.equal(FileRenameHelper.stem("archive.html.bak"), "archive.html.bak");
  assert.equal(FileRenameHelper.stem("readme.txt"), "readme.txt");
  assert.equal(FileRenameHelper.stem("noextension"), "noextension");
  assert.equal(FileRenameHelper.stem("演示.HTML"), "演示");
  assert.equal(FileRenameHelper.stem(""), "");
});

test("test_inspector_numeric_and_color_helpers", () => {
  assert.equal(parseNumericPx("16px"), 16);
  assert.equal(parseNumericPx("0"), 0);
  assert.equal(parseNumericPx("-4.5px"), -4.5);
  assert.equal(parseNumericPx("  24.25 px "), 24.25);
  assert.equal(parseNumericPx(".5px"), 0.5);
  assert.equal(parseNumericPx(""), null);
  assert.equal(parseNumericPx("   "), null);
  assert.equal(parseNumericPx(null), null);
  assert.equal(parseNumericPx(undefined), null);
  assert.equal(parseNumericPx("auto"), null);
  assert.equal(parseNumericPx("px"), null);

  assert.equal(normalizeColorToHex("#f0a"), "#ff00aa");
  assert.equal(normalizeColorToHex("#F0A8"), "#ff00aa");
  assert.equal(normalizeColorToHex("#1D1D1F"), "#1d1d1f");
  assert.equal(normalizeColorToHex("#0071E380"), "#0071e3");
  assert.equal(normalizeColorToHex("rgb(0, 113, 227)"), "#0071e3");
  assert.equal(normalizeColorToHex("rgba(250, 204, 21, 0.35)"), "#facc15");
  assert.equal(normalizeColorToHex("rgb(10 20 30 / 50%)"), "#0a141e");
  assert.equal(normalizeColorToHex("rgb(300, -10, 128)"), "#ff0080");
  assert.equal(normalizeColorToHex("var(--accent)"), null);
  assert.equal(normalizeColorToHex("#12345"), null);
  assert.equal(normalizeColorToHex("rgba(1, 2, 3, invalid)"), null);
  assert.equal(normalizeColorToHex(""), null);
  assert.equal(normalizeColorToHex(null), null);
  assert.equal(normalizeColorToHex(undefined), null);
});

test("test_l10n_and_shortcuts", () => {
  assert.equal(resolveIsChinese("zh-Hans"), true);
  assert.equal(resolveIsChinese("zh-CN"), true);
  assert.equal(resolveIsChinese("en"), false);
  assert.equal(resolveIsChinese("en-US"), false);

  assert.equal(t("中文", "English", "zh-Hans"), "中文");
  assert.equal(t("中文", "English", "en"), "English");

  assert.equal(shortcutHint("source"), "Ctrl+1");
  assert.equal(shortcutHint("split"), "Ctrl+2");
  assert.equal(shortcutHint("read"), "Ctrl+3");

  assert.equal(layoutModeTitle("source", "zh-Hans"), "源码");
  assert.equal(layoutModeTitle("split", "zh-Hans"), "分屏");
  assert.equal(layoutModeTitle("read", "zh-Hans"), "阅读");
  assert.equal(layoutModeTitle("source", "en"), "Source");
  assert.equal(layoutModeTitle("split", "en"), "Split");
  assert.equal(layoutModeTitle("read", "en"), "Read");

  assert.equal(securityPolicyTitle("isolated", "zh-Hans"), "安全隔离");
  assert.equal(securityPolicyTitle("scriptsOnly", "zh-Hans"), "仅放行本地脚本");
  assert.equal(securityPolicyTitle("trusted", "zh-Hans"), "信任此文件");
  assert.equal(securityPolicyTitle("isolated", "en"), "Isolated");
  assert.equal(securityPolicyTitle("scriptsOnly", "en"), "Scripts Only");
  assert.equal(securityPolicyTitle("trusted", "en"), "Trust Document");

  assert.equal(snapshotKindTitle("initial", "zh-Hans"), "初始基准");
  assert.equal(snapshotKindTitle("autoSave", "zh-Hans"), "自动保存");
  assert.equal(snapshotKindTitle("manual", "zh-Hans"), "手动快照");
  assert.equal(snapshotKindTitle("preRestore", "zh-Hans"), "回滚前备份");
  assert.equal(snapshotKindTitle("initial", "en"), "Baseline");
  assert.equal(snapshotKindTitle("autoSave", "en"), "Auto-Save");
  assert.equal(snapshotKindTitle("manual", "en"), "Manual Snapshot");
  assert.equal(snapshotKindTitle("preRestore", "en"), "Pre-Restore Backup");

  assert.equal(
    diffStatsSummary(
      { addedLines: 0, removedLines: 0, unchangedLines: 5, hunkCount: 0 },
      "zh-Hans",
    ),
    "内容完全一致",
  );
  assert.equal(
    diffStatsSummary(
      { addedLines: 0, removedLines: 0, unchangedLines: 5, hunkCount: 0 },
      "en",
    ),
    "No changes",
  );
  assert.equal(
    diffStatsSummary(
      { addedLines: 2, removedLines: 1, unchangedLines: 3, hunkCount: 1 },
      "zh-Hans",
    ),
    "+2 -1（1 处变更）",
  );
  assert.equal(
    diffStatsSummary(
      { addedLines: 2, removedLines: 1, unchangedLines: 3, hunkCount: 1 },
      "en",
    ),
    "+2 -1 (1 change)",
  );
  assert.equal(
    diffStatsSummary(
      { addedLines: 5, removedLines: 3, unchangedLines: 10, hunkCount: 2 },
      "en",
    ),
    "+5 -3 (2 changes)",
  );

  assert.equal(SHORTCUTS.source, "Ctrl+1");
  assert.equal(SHORTCUTS.split, "Ctrl+2");
  assert.equal(SHORTCUTS.read, "Ctrl+3");
  assert.equal(SHORTCUTS.toggleEdit, "Ctrl+E");
  assert.equal(SHORTCUTS.find, "Ctrl+F");
  assert.equal(SHORTCUTS.replace, "Ctrl+H");
  assert.equal(SHORTCUTS.sidebar, "Ctrl+Shift+B");
  assert.equal(SHORTCUTS.inspector, "Ctrl+Shift+I");
  assert.equal(SHORTCUTS.designOverlay, "Ctrl+Alt+B");
  assert.equal(SHORTCUTS.versionHistory, "Ctrl+Alt+H");
  assert.equal(SHORTCUTS.quickGuide, "F1");
});

test("test_tauri_api_non_tauri_safety", async () => {
  assert.equal(isTauriRuntime(), false);

  const core = await getCoreStatus();
  assert.equal(core.ready, true);
  assert.equal(core.engine, "folio-core");
  assert.equal(core.version, "1.3.0");

  const snap = await getWorkspaceSnapshot();
  assert.equal(snap.winLabel, "win-1");
  assert.equal(snap.zoomLevel, 1.0);
  assert.ok(Array.isArray(snap.outline));

  const src = await getFullSource();
  assert.equal(src.contentVersion, 0);
  assert.ok(src.fullHtml.includes("<!DOCTYPE html>"));

  const templates = await listTemplates();
  assert.ok(Array.isArray(templates));

  const prefs = await getPreferences();
  assert.equal(prefs.appLanguage, "system");
  assert.equal(prefs.sourceFontSize, 14);
  assert.equal(prefs.showDesignOverlay, false);

  const guide = await getQuickGuideInfo();
  assert.equal(guide.appName, "Folio");
  assert.equal(guide.version, "1.3.0");

  const snapshots = await listVersionSnapshots();
  assert.deepEqual(snapshots, []);

  const windows = await listOpenWindows();
  assert.deepEqual(windows, []);

  const recents = await getRecentPaths();
  assert.deepEqual(recents, []);

  const trustCount = await trustedDocumentsCount();
  assert.equal(trustCount, 0);

  const diff = await computeHtmlDiff("<p>a</p>", "<p>b</p>");
  assert.equal(diff.stats.hunkCount, 0);

  // Write / action commands are safe noops
  assert.equal(await setLayoutMode("split"), undefined);
  assert.equal(await zoomIn(), 1.0);

  // Event subscriptions return callable unlisten functions without throwing
  assert.equal(TAURI_EVENTS.SNAPSHOT, "workspace://snapshot");
  const unlisteners = await Promise.all([
    onWorkspaceSnapshot(() => {}),
    onSourceSync(() => {}),
    onLocateSource(() => {}),
    onToast(() => {}),
    onHtmlDragHover(() => {}),
    onHostShortcut(() => {}),
    onWindowFocused(() => {}),
    onMenuAction(() => {}),
  ]);
  assert.equal(unlisteners.length, 8);
  for (const unlisten of unlisteners) {
    assert.equal(typeof unlisten, "function");
    unlisten();
  }
});

test("test_breadcrumb_scroll_left_trailing_and_ancestor_clamping", () => {
  // 1. Container not overflowing (scrollWidth <= containerWidth) returns 0
  assert.equal(computeBreadcrumbScrollLeft(400, 300, 0, 50, 60, false), 0);
  assert.equal(computeBreadcrumbScrollLeft(400, 400, 50, 100, 60, false), 0);
  assert.equal(computeBreadcrumbScrollLeft(400, 400, 50, 100, 60, true), 0);

  // 2. isTrailing === true and overflowing anchors accurately to maxScroll (scrollWidth - containerWidth)
  const maxScroll = 800 - 300; // 500
  assert.equal(
    computeBreadcrumbScrollLeft(300, 800, 100, 750, 50, true),
    maxScroll,
  );
  assert.equal(
    computeBreadcrumbScrollLeft(300, 800, 0, 200, 40, true),
    maxScroll,
  );

  // 3. Obscured parent node on the left scrolls left with paddingPx (clamped >= 0)
  // containerWidth = 300, scrollWidth = 800, maxScroll = 500, padding = 10
  // currentScrollLeft = 100 -> visible window is [110, 390]
  // Active item at left = 50, width = 40 -> safeLeft (50) < safeCurrent (100) + safePad (10)
  // Target: max(0, safeLeft - safePad) = 50 - 10 = 40
  assert.equal(
    computeBreadcrumbScrollLeft(300, 800, 100, 50, 40, false, 10),
    40,
  );
  // Near 0 left edge: left = 5, width = 20 -> max(0, 5 - 10) = 0
  assert.equal(
    computeBreadcrumbScrollLeft(300, 800, 100, 5, 20, false, 10),
    0,
  );

  // 4. Obscured node on the right scrolls right with paddingPx (clamped <= maxScroll)
  // currentScrollLeft = 100 -> visible window is [110, 390]
  // Active item at left = 360, width = 50 -> safeRight = 410 > safeCurrent (100) + containerWidth (300) - safePad (10) = 390
  // Target: min(maxScroll, safeRight - containerWidth + safePad) = 410 - 300 + 10 = 120
  assert.equal(
    computeBreadcrumbScrollLeft(300, 800, 100, 360, 50, false, 10),
    120,
  );
  // Far right edge clamping to maxScroll: left = 780, width = 20 -> safeRight = 800
  // 800 - 300 + 10 = 510 > maxScroll (500) -> clamped to 500
  assert.equal(
    computeBreadcrumbScrollLeft(300, 800, 100, 780, 20, false, 10),
    500,
  );

  // 5. Node already within safe visible range preserves currentScrollLeft
  // currentScrollLeft = 100, visible window [110, 390]
  // Active item at left = 150, width = 60 -> safeLeft = 150 >= 110, safeRight = 210 <= 390
  assert.equal(
    computeBreadcrumbScrollLeft(300, 800, 100, 150, 60, false, 10),
    100,
  );

  // 6. Wide node (activeItemWidth + 2 * padding >= containerWidth) aligns left edge to min(maxScroll, safeLeft)
  // containerWidth = 300, padding = 10, width = 290 (290 + 20 >= 300)
  assert.equal(
    computeBreadcrumbScrollLeft(300, 800, 0, 220, 290, false, 10),
    220,
  );
  assert.equal(
    computeBreadcrumbScrollLeft(300, 800, 0, 600, 290, false, 10),
    maxScroll,
  );

  // 7. Non-finite / non-positive invalid inputs return safe finite values
  assert.equal(computeBreadcrumbScrollLeft(0, 500, 0, 10, 20, false), 0);
  assert.equal(computeBreadcrumbScrollLeft(-300, 500, 0, 10, 20, false), 0);
  assert.equal(computeBreadcrumbScrollLeft(Number.NaN, 500, 0, 10, 20, false), 0);
  assert.equal(computeBreadcrumbScrollLeft(300, Number.NaN, 0, 10, 20, false), 0);
  assert.equal(
    computeBreadcrumbScrollLeft(
      300,
      500,
      Number.NaN,
      Number.NaN,
      Number.NaN,
      false,
    ),
    0,
  );
  assert.equal(
    computeBreadcrumbScrollLeft(
      300,
      500,
      Number.POSITIVE_INFINITY,
      10,
      20,
      false,
    ),
    0,
  );
});

test("test_window_chrome_metrics_single_multi_tab_and_full_screen", () => {
  assert.equal(WindowChromeMetrics.COMPACT_TOOLBAR_HEIGHT, 36);
  assert.equal(WindowChromeMetrics.COMPACT_PANE_HEADER_HEIGHT, 32);
  assert.equal(WindowChromeMetrics.COMPACT_STATUS_BAR_HEIGHT, 26);

  // Single window
  assert.deepEqual(WindowChromeMetrics.layout(false, false, 28), {
    topChromeInset: 0,
    toolbarLeadingInset: 78,
    showsNativeWindowTitle: false,
  });

  // Multi-tab
  assert.deepEqual(WindowChromeMetrics.layout(true, false, 56), {
    topChromeInset: 56,
    toolbarLeadingInset: 14,
    showsNativeWindowTitle: true,
  });

  // Multi-tab fallback for <= 32 or non-finite reportedSafeAreaTop
  const expectedFallback = {
    topChromeInset: 56,
    toolbarLeadingInset: 14,
    showsNativeWindowTitle: true,
  };
  assert.deepEqual(WindowChromeMetrics.layout(true, false, 0), expectedFallback);
  assert.deepEqual(WindowChromeMetrics.layout(true, false, 32), expectedFallback);
  assert.deepEqual(
    WindowChromeMetrics.layout(true, false, Number.NaN),
    expectedFallback,
  );
  assert.deepEqual(
    WindowChromeMetrics.layout(true, false, Number.POSITIVE_INFINITY),
    expectedFallback,
  );

  // Full screen
  assert.deepEqual(WindowChromeMetrics.layout(true, true, 56), {
    topChromeInset: 0,
    toolbarLeadingInset: 14,
    showsNativeWindowTitle: false,
  });
});
