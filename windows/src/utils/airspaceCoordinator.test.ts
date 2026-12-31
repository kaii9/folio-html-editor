// @ts-ignore -- @types/node is not in frontend devDependencies
import test from "node:test";
// @ts-ignore -- @types/node is not in frontend devDependencies
import assert from "node:assert/strict";
import {
  areDocBoundsEqual,
  computeEffectiveDocVisible,
  computeOverlayTransition,
  isEditableDomTarget,
  normalizeCanvasBounds,
  resolveUiShortcutFromKeyEvent,
  type KeyEventLike,
} from "./airspaceCoordinator.ts";
import {
  readingAppearanceSubtitle,
  readingAppearanceTitle,
  securityPolicyDescription,
  securitySeverityTitle,
  securitySummaryTitle,
} from "../l10n.ts";

function makeKey(
  key: string,
  opts: Partial<Omit<KeyEventLike, "key">> = {},
): KeyEventLike {
  return {
    key,
    code: opts.code,
    ctrlKey: opts.ctrlKey ?? false,
    metaKey: opts.metaKey ?? false,
    shiftKey: opts.shiftKey ?? false,
    altKey: opts.altKey ?? false,
  };
}

test("computeOverlayTransition_refCountingMultipleOverlays", () => {
  const empty = new Set<string>();

  // Opening first overlay ("rename") hides doc
  const step1 = computeOverlayTransition(empty, "rename", true);
  assert.equal(step1.requestedDocVisible, false);
  assert.equal(step1.visibilityChanged, true);
  assert.deepEqual([...step1.nextOverlays], ["rename"]);

  // Idempotent open of same key does not report visibilityChanged
  const step1Dup = computeOverlayTransition(step1.nextOverlays, "rename", true);
  assert.equal(step1Dup.requestedDocVisible, false);
  assert.equal(step1Dup.visibilityChanged, false);
  assert.equal(step1Dup.nextOverlays.size, 1);

  // Opening second overlay ("security") keeps doc hidden without redundant change
  const step2 = computeOverlayTransition(step1.nextOverlays, "security", true);
  assert.equal(step2.requestedDocVisible, false);
  assert.equal(step2.visibilityChanged, false);
  assert.equal(step2.nextOverlays.has("rename"), true);
  assert.equal(step2.nextOverlays.has("security"), true);

  // Closing "rename" while "security" remains open keeps doc hidden
  const step3 = computeOverlayTransition(step2.nextOverlays, "rename", false);
  assert.equal(step3.requestedDocVisible, false);
  assert.equal(step3.visibilityChanged, false);
  assert.deepEqual([...step3.nextOverlays], ["security"]);

  // Closing non-existent key is a safe no-op
  const step3Noop = computeOverlayTransition(step3.nextOverlays, "unknown", false);
  assert.equal(step3Noop.requestedDocVisible, false);
  assert.equal(step3Noop.visibilityChanged, false);

  // Closing last overlay ("security") restores doc visibility
  const step4 = computeOverlayTransition(step3.nextOverlays, "security", false);
  assert.equal(step4.requestedDocVisible, true);
  assert.equal(step4.visibilityChanged, true);
  assert.equal(step4.nextOverlays.size, 0);

  // Original set was not mutated
  assert.equal(empty.size, 0);
});

test("computeEffectiveDocVisible_sourceModeAlwaysHidden", () => {
  assert.equal(computeEffectiveDocVisible(0, "source"), false);
  assert.equal(computeEffectiveDocVisible(1, "source"), false);
  assert.equal(computeEffectiveDocVisible(3, "source"), false);

  assert.equal(computeEffectiveDocVisible(0, "split"), true);
  assert.equal(computeEffectiveDocVisible(1, "split"), false);

  assert.equal(computeEffectiveDocVisible(0, "read"), true);
  assert.equal(computeEffectiveDocVisible(2, "read"), false);
});

test("normalizeCanvasBounds_and_areDocBoundsEqual", () => {
  assert.deepEqual(
    normalizeCanvasBounds({
      left: 240.4,
      top: 98.6,
      width: 799.9,
      height: 600.7,
    }),
    { x: 240, y: 99, width: 799, height: 600 },
  );

  // Negative left/top clamped to 0
  assert.deepEqual(
    normalizeCanvasBounds({
      left: -12.3,
      top: -0.6,
      width: 300.2,
      height: 200.9,
    }),
    { x: 0, y: 0, width: 300, height: 200 },
  );

  // Width or height < 1 returns null
  assert.equal(
    normalizeCanvasBounds({ left: 10, top: 20, width: 0.99, height: 200 }),
    null,
  );
  assert.equal(
    normalizeCanvasBounds({ left: 10, top: 20, width: 200, height: 0 }),
    null,
  );
  assert.equal(
    normalizeCanvasBounds({ left: 10, top: 20, width: -5, height: 100 }),
    null,
  );

  // Non-finite inputs return null
  assert.equal(
    normalizeCanvasBounds({
      left: Number.NaN,
      top: 20,
      width: 200,
      height: 200,
    }),
    null,
  );
  assert.equal(
    normalizeCanvasBounds({
      left: 10,
      top: Number.POSITIVE_INFINITY,
      width: 200,
      height: 200,
    }),
    null,
  );
  assert.equal(
    normalizeCanvasBounds({
      left: 10,
      top: 20,
      width: Number.POSITIVE_INFINITY,
      height: 200,
    }),
    null,
  );

  // Equality checks
  assert.equal(areDocBoundsEqual(null, null), true);
  assert.equal(
    areDocBoundsEqual(null, { x: 0, y: 0, width: 100, height: 100 }),
    false,
  );
  assert.equal(
    areDocBoundsEqual(
      { x: 10, y: 20, width: 300, height: 400 },
      { x: 10, y: 20, width: 300, height: 400 },
    ),
    true,
  );
  assert.equal(
    areDocBoundsEqual(
      { x: 10, y: 20, width: 300, height: 400 },
      { x: 11, y: 20, width: 300, height: 400 },
    ),
    false,
  );
});

test("isEditableDomTarget_safelyDetectsInputsAndCodeMirror", () => {
  assert.equal(isEditableDomTarget({ tagName: "INPUT" }), true);
  assert.equal(isEditableDomTarget({ tagName: "textarea" }), true);
  assert.equal(isEditableDomTarget({ tagName: "SELECT" }), true);
  assert.equal(
    isEditableDomTarget({ tagName: "DIV", isContentEditable: true }),
    true,
  );
  assert.equal(
    isEditableDomTarget({
      tagName: "DIV",
      getAttribute: (name) => (name === "contenteditable" ? "true" : null),
    }),
    true,
  );
  assert.equal(
    isEditableDomTarget({
      tagName: "SPAN",
      closest: (selector) =>
        selector.includes(".cm-editor") ? { className: "cm-editor" } : null,
    }),
    true,
  );

  assert.equal(isEditableDomTarget({ tagName: "BUTTON" }), false);
  assert.equal(
    isEditableDomTarget({
      tagName: "DIV",
      isContentEditable: false,
      closest: () => null,
    }),
    false,
  );
  assert.equal(isEditableDomTarget(null), false);
  assert.equal(isEditableDomTarget(undefined), false);
  assert.equal(isEditableDomTarget({}), false);
});

test("resolveUiShortcutFromKeyEvent_tauriDoesNotDoubleFireMenuShortcuts", () => {
  const baseCtx = {
    isTauri: true,
    layoutMode: "split" as const,
    isEditableTarget: false,
    isInSourceEditor: false,
    isFindBarVisible: false,
    hasModalOpen: false,
  };

  // Win32 menu shortcuts MUST return null in Tauri runtime
  assert.equal(
    resolveUiShortcutFromKeyEvent(makeKey("e", { ctrlKey: true }), baseCtx),
    null,
  );
  assert.equal(
    resolveUiShortcutFromKeyEvent(makeKey("1", { ctrlKey: true }), baseCtx),
    null,
  );
  assert.equal(
    resolveUiShortcutFromKeyEvent(makeKey("f", { ctrlKey: true }), baseCtx),
    null,
  );
  assert.equal(
    resolveUiShortcutFromKeyEvent(
      makeKey("B", { ctrlKey: true, shiftKey: true }),
      baseCtx,
    ),
    null,
  );
  assert.equal(
    resolveUiShortcutFromKeyEvent(
      makeKey("I", { ctrlKey: true, shiftKey: true }),
      baseCtx,
    ),
    null,
  );
  assert.equal(
    resolveUiShortcutFromKeyEvent(
      makeKey("b", { ctrlKey: true, altKey: true }),
      baseCtx,
    ),
    null,
  );
  assert.equal(resolveUiShortcutFromKeyEvent(makeKey("F1"), baseCtx), null);

  // Unbound shortcuts in menu.rs DO resolve in Tauri runtime
  assert.deepEqual(
    resolveUiShortcutFromKeyEvent(makeKey("Tab", { ctrlKey: true }), baseCtx),
    { type: "cycleWindow", backward: false },
  );
  assert.deepEqual(
    resolveUiShortcutFromKeyEvent(
      makeKey("Tab", { ctrlKey: true, shiftKey: true }),
      baseCtx,
    ),
    { type: "cycleWindow", backward: true },
  );

  // Ctrl+/ outside .cm-editor and outside read mode
  assert.deepEqual(
    resolveUiShortcutFromKeyEvent(
      makeKey("/", { ctrlKey: true, code: "Slash" }),
      baseCtx,
    ),
    { type: "toggleComment" },
  );
  assert.equal(
    resolveUiShortcutFromKeyEvent(
      makeKey("/", { ctrlKey: true, code: "Slash" }),
      { ...baseCtx, isInSourceEditor: true },
    ),
    null,
  );
  assert.equal(
    resolveUiShortcutFromKeyEvent(
      makeKey("/", { ctrlKey: true, code: "Slash" }),
      { ...baseCtx, layoutMode: "read" },
    ),
    null,
  );

  // Ctrl+Z / Ctrl+Shift+Z / Ctrl+Y in non-source, non-editable mode
  assert.deepEqual(
    resolveUiShortcutFromKeyEvent(makeKey("z", { ctrlKey: true }), baseCtx),
    { type: "undoDoc" },
  );
  assert.deepEqual(
    resolveUiShortcutFromKeyEvent(
      makeKey("Z", { ctrlKey: true, shiftKey: true }),
      baseCtx,
    ),
    { type: "redoDoc" },
  );
  assert.deepEqual(
    resolveUiShortcutFromKeyEvent(makeKey("y", { ctrlKey: true }), baseCtx),
    { type: "redoDoc" },
  );

  // Escape closes find bar only when find bar is visible and no modal is open
  assert.equal(
    resolveUiShortcutFromKeyEvent(makeKey("Escape"), baseCtx),
    null,
  );
  assert.deepEqual(
    resolveUiShortcutFromKeyEvent(makeKey("Escape"), {
      ...baseCtx,
      isFindBarVisible: true,
    }),
    { type: "closeFind" },
  );
  assert.equal(
    resolveUiShortcutFromKeyEvent(makeKey("Escape"), {
      ...baseCtx,
      isFindBarVisible: true,
      hasModalOpen: true,
    }),
    null,
  );
});

test("resolveUiShortcutFromKeyEvent_nonEditableUndoAndBrowserFallback", () => {
  // Never hijack undo/redo inside editable inputs or CodeMirror
  assert.equal(
    resolveUiShortcutFromKeyEvent(makeKey("z", { ctrlKey: true }), {
      isTauri: true,
      layoutMode: "split",
      isEditableTarget: true,
      isInSourceEditor: true,
      isFindBarVisible: false,
      hasModalOpen: false,
    }),
    null,
  );
  assert.equal(
    resolveUiShortcutFromKeyEvent(makeKey("y", { ctrlKey: true }), {
      isTauri: false,
      layoutMode: "split",
      isEditableTarget: true,
      isFindBarVisible: false,
      hasModalOpen: false,
    }),
    null,
  );
  assert.equal(
    resolveUiShortcutFromKeyEvent(makeKey("z", { ctrlKey: true }), {
      isTauri: true,
      layoutMode: "source",
      isEditableTarget: false,
      isFindBarVisible: false,
      hasModalOpen: false,
    }),
    null,
  );

  // Browser preview fallback (isTauri: false)
  const webCtx = {
    isTauri: false,
    layoutMode: "split" as const,
    isEditableTarget: false,
    isFindBarVisible: false,
    hasModalOpen: false,
  };

  assert.deepEqual(
    resolveUiShortcutFromKeyEvent(makeKey("1", { ctrlKey: true }), webCtx),
    { type: "layoutMode", mode: "source" },
  );
  assert.deepEqual(
    resolveUiShortcutFromKeyEvent(makeKey("2", { ctrlKey: true }), webCtx),
    { type: "layoutMode", mode: "split" },
  );
  assert.deepEqual(
    resolveUiShortcutFromKeyEvent(makeKey("3", { ctrlKey: true }), webCtx),
    { type: "layoutMode", mode: "read" },
  );
  assert.deepEqual(
    resolveUiShortcutFromKeyEvent(makeKey("e", { ctrlKey: true }), webCtx),
    { type: "toggleEdit" },
  );
  assert.deepEqual(
    resolveUiShortcutFromKeyEvent(makeKey("f", { ctrlKey: true }), webCtx),
    { type: "openFind", replace: false },
  );
  assert.deepEqual(
    resolveUiShortcutFromKeyEvent(makeKey("h", { ctrlKey: true }), webCtx),
    { type: "openFind", replace: true },
  );
  assert.deepEqual(
    resolveUiShortcutFromKeyEvent(makeKey("g", { ctrlKey: true }), webCtx),
    { type: "findNext" },
  );
  assert.deepEqual(
    resolveUiShortcutFromKeyEvent(
      makeKey("G", { ctrlKey: true, shiftKey: true }),
      webCtx,
    ),
    { type: "findPrev" },
  );
  assert.deepEqual(
    resolveUiShortcutFromKeyEvent(
      makeKey("B", { ctrlKey: true, shiftKey: true }),
      webCtx,
    ),
    { type: "toggleSidebar" },
  );
  assert.deepEqual(
    resolveUiShortcutFromKeyEvent(
      makeKey("I", { ctrlKey: true, shiftKey: true }),
      webCtx,
    ),
    { type: "toggleInspector" },
  );
  assert.deepEqual(
    resolveUiShortcutFromKeyEvent(
      makeKey("b", { ctrlKey: true, altKey: true }),
      webCtx,
    ),
    { type: "toggleDesignOverlay" },
  );
  assert.deepEqual(
    resolveUiShortcutFromKeyEvent(
      makeKey("h", { ctrlKey: true, altKey: true }),
      webCtx,
    ),
    { type: "openVersionHistory" },
  );
  assert.deepEqual(
    resolveUiShortcutFromKeyEvent(
      makeKey("s", { ctrlKey: true, altKey: true }),
      webCtx,
    ),
    { type: "createSnapshot" },
  );
  assert.deepEqual(
    resolveUiShortcutFromKeyEvent(makeKey("=", { ctrlKey: true }), webCtx),
    { type: "zoom", delta: 1 },
  );
  assert.deepEqual(
    resolveUiShortcutFromKeyEvent(makeKey("-", { ctrlKey: true }), webCtx),
    { type: "zoom", delta: -1 },
  );
  assert.deepEqual(
    resolveUiShortcutFromKeyEvent(makeKey("0", { ctrlKey: true }), webCtx),
    { type: "zoom", delta: 0 },
  );
  assert.deepEqual(
    resolveUiShortcutFromKeyEvent(makeKey(",", { ctrlKey: true }), webCtx),
    { type: "openSettings" },
  );
  assert.deepEqual(resolveUiShortcutFromKeyEvent(makeKey("F1"), webCtx), {
    type: "openQuickGuide",
  });
});

test("l10n_securityAndReadingAppearanceHelpers", () => {
  assert.equal(securitySummaryTitle(null, "zh-Hans"), "未发现安全风险");
  assert.equal(securitySummaryTitle(null, "en"), "No security risks detected");
  assert.equal(securitySummaryTitle("high", "zh-Hans"), "检测到高风险活动内容");
  assert.equal(
    securitySummaryTitle("high", "en"),
    "High-risk active content detected",
  );
  assert.equal(
    securitySummaryTitle("medium", "zh-Hans"),
    "检测到外部联网或嵌入内容",
  );
  assert.equal(
    securitySummaryTitle("medium", "en"),
    "External network or embedded content detected",
  );
  assert.equal(securitySummaryTitle("low", "zh-Hans"), "检测到页面内嵌脚本");
  assert.equal(securitySummaryTitle("low", "en"), "Inline script detected");

  assert.equal(
    securityPolicyDescription("isolated", "zh-Hans"),
    "禁用页面脚本与外部联网，仅渲染本地安全内容",
  );
  assert.equal(
    securityPolicyDescription("scriptsOnly", "en"),
    "Allow local interactive scripts (TOC/charts) while blocking all external network requests",
  );
  assert.equal(
    securityPolicyDescription("trusted", "en"),
    "Allow page scripts and external images/fonts/media; native bridge remains isolated",
  );

  assert.equal(securitySeverityTitle("high", "zh-Hans"), "高风险");
  assert.equal(securitySeverityTitle("medium", "en"), "Medium Risk");
  assert.equal(securitySeverityTitle("low", "en"), "Low Risk");

  assert.equal(readingAppearanceTitle("original", "zh-Hans"), "原样显示");
  assert.equal(readingAppearanceTitle("sepia", "en"), "Sepia");
  assert.equal(readingAppearanceTitle("dark", "zh-Hans"), "暗夜阅读");

  assert.equal(
    readingAppearanceSubtitle("original", "en"),
    "Keep original colors",
  );
  assert.equal(
    readingAppearanceSubtitle("sepia", "zh-Hans"),
    "柔和暖纸底色，减轻刺眼感",
  );
  assert.equal(
    readingAppearanceSubtitle("dark", "en"),
    "Dark canvas, preserves images",
  );
});
