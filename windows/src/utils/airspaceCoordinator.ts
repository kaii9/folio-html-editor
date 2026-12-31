import type { WorkspaceLayoutMode } from "../types.ts";

export interface DocBounds {
  x: number;
  y: number;
  width: number;
  height: number;
}

export type UiShortcutAction =
  | { type: "cycleWindow"; backward: boolean }
  | { type: "toggleComment" }
  | { type: "undoDoc" }
  | { type: "redoDoc" }
  | { type: "closeFind" }
  | { type: "layoutMode"; mode: WorkspaceLayoutMode }
  | { type: "toggleEdit" }
  | { type: "openFind"; replace: boolean }
  | { type: "findNext" }
  | { type: "findPrev" }
  | { type: "toggleSidebar" }
  | { type: "toggleInspector" }
  | { type: "toggleDesignOverlay" }
  | { type: "openVersionHistory" }
  | { type: "createSnapshot" }
  | { type: "zoom"; delta: 1 | -1 | 0 }
  | { type: "openSettings" }
  | { type: "openQuickGuide" };

export interface KeyEventLike {
  key: string;
  code?: string;
  ctrlKey: boolean;
  metaKey?: boolean;
  shiftKey: boolean;
  altKey: boolean;
}

export interface ElementLike {
  tagName?: string | null;
  isContentEditable?: boolean;
  closest?: (selector: string) => unknown;
  getAttribute?: (name: string) => string | null;
}

export interface ShortcutResolveContext {
  isTauri: boolean;
  layoutMode: WorkspaceLayoutMode;
  isEditableTarget: boolean;
  isInSourceEditor?: boolean;
  isFindBarVisible: boolean;
  hasModalOpen: boolean;
}

export function computeOverlayTransition(
  activeOverlays: ReadonlySet<string>,
  key: string,
  open: boolean,
): {
  nextOverlays: Set<string>;
  requestedDocVisible: boolean;
  visibilityChanged: boolean;
} {
  const nextOverlays = new Set(activeOverlays);
  if (open) {
    nextOverlays.add(key);
  } else {
    nextOverlays.delete(key);
  }

  const wasVisible = activeOverlays.size === 0;
  const nowVisible = nextOverlays.size === 0;

  return {
    nextOverlays,
    requestedDocVisible: nowVisible,
    visibilityChanged: wasVisible !== nowVisible,
  };
}

export function computeEffectiveDocVisible(
  activeOverlayCount: number,
  layoutMode: WorkspaceLayoutMode,
): boolean {
  return activeOverlayCount === 0 && layoutMode !== "source";
}

export function normalizeCanvasBounds(
  rect: Pick<DOMRectReadOnly, "left" | "top" | "width" | "height">,
): DocBounds | null {
  if (
    !rect ||
    !Number.isFinite(rect.left) ||
    !Number.isFinite(rect.top) ||
    !Number.isFinite(rect.width) ||
    !Number.isFinite(rect.height)
  ) {
    return null;
  }

  if (rect.width < 1 || rect.height < 1) {
    return null;
  }

  return {
    x: Math.max(0, Math.round(rect.left)),
    y: Math.max(0, Math.round(rect.top)),
    width: Math.floor(rect.width),
    height: Math.floor(rect.height),
  };
}

export function areDocBoundsEqual(
  a: DocBounds | null,
  b: DocBounds | null,
): boolean {
  if (a === b) {
    return true;
  }
  if (!a || !b) {
    return false;
  }
  return (
    a.x === b.x &&
    a.y === b.y &&
    a.width === b.width &&
    a.height === b.height
  );
}

const EDITABLE_TAGS = new Set(["INPUT", "TEXTAREA", "SELECT"]);

export function isEditableDomTarget(
  target: EventTarget | ElementLike | null | undefined,
): boolean {
  if (!target || typeof target !== "object") {
    return false;
  }

  const el = target as ElementLike;

  if (typeof el.tagName === "string") {
    if (EDITABLE_TAGS.has(el.tagName.toUpperCase())) {
      return true;
    }
  }

  if (el.isContentEditable === true) {
    return true;
  }

  if (typeof el.getAttribute === "function") {
    try {
      const attr = el.getAttribute("contenteditable");
      if (attr === "true" || attr === "") {
        return true;
      }
    } catch {
      // Ignore non-standard element mocks
    }
  }

  if (typeof el.closest === "function") {
    try {
      if (el.closest(".cm-editor, [contenteditable='true']") != null) {
        return true;
      }
    } catch {
      // Ignore selector errors on non-DOM objects
    }
  }

  return false;
}

export function resolveUiShortcutFromKeyEvent(
  event: KeyEventLike,
  ctx: ShortcutResolveContext,
): UiShortcutAction | null {
  const mod = event.ctrlKey || Boolean(event.metaKey);
  const key = event.key;
  const lower = key.toLowerCase();

  if (ctx.hasModalOpen) {
    return null;
  }

  if (
    !mod &&
    !event.altKey &&
    !event.shiftKey &&
    key === "Escape" &&
    ctx.isFindBarVisible
  ) {
    return { type: "closeFind" };
  }

  // Bindings NOT registered on Win32 muda menu (safe in both Tauri and Browser)
  if (mod && !event.altKey && key === "Tab") {
    return { type: "cycleWindow", backward: event.shiftKey };
  }

  if (
    mod &&
    !event.altKey &&
    !event.shiftKey &&
    (key === "/" || event.code === "Slash")
  ) {
    if (
      !ctx.isInSourceEditor &&
      !ctx.isEditableTarget &&
      ctx.layoutMode !== "read"
    ) {
      return { type: "toggleComment" };
    }
    return null;
  }

  if (
    mod &&
    !event.altKey &&
    ctx.layoutMode !== "source" &&
    !ctx.isEditableTarget
  ) {
    if (!event.shiftKey && lower === "z") {
      return { type: "undoDoc" };
    }
    if ((event.shiftKey && lower === "z") || (!event.shiftKey && lower === "y")) {
      return { type: "redoDoc" };
    }
  }

  // In Tauri runtime, all remaining global shortcuts are handled by Win32 menu / doc_webview
  if (ctx.isTauri) {
    return null;
  }

  // Browser preview fallback shortcuts
  if (!mod && !event.altKey && !event.shiftKey && key === "F1") {
    return { type: "openQuickGuide" };
  }

  if (mod && !event.altKey && !event.shiftKey) {
    if (key === "1") {
      return { type: "layoutMode", mode: "source" };
    }
    if (key === "2") {
      return { type: "layoutMode", mode: "split" };
    }
    if (key === "3") {
      return { type: "layoutMode", mode: "read" };
    }
    if (lower === "e") {
      return { type: "toggleEdit" };
    }
    if (lower === "f") {
      return { type: "openFind", replace: false };
    }
    if (lower === "h") {
      return { type: "openFind", replace: true };
    }
    if (lower === "g") {
      return { type: "findNext" };
    }
    if (key === "=" || key === "+") {
      return { type: "zoom", delta: 1 };
    }
    if (key === "-") {
      return { type: "zoom", delta: -1 };
    }
    if (key === "0") {
      return { type: "zoom", delta: 0 };
    }
    if (key === ",") {
      return { type: "openSettings" };
    }
  }

  if (mod && !event.altKey && event.shiftKey) {
    if (lower === "g") {
      return { type: "findPrev" };
    }
    if (lower === "b") {
      return { type: "toggleSidebar" };
    }
    if (lower === "i") {
      return { type: "toggleInspector" };
    }
    if (key === "+" || key === "=") {
      return { type: "zoom", delta: 1 };
    }
  }

  if (mod && event.altKey && !event.shiftKey) {
    if (lower === "b") {
      return { type: "toggleDesignOverlay" };
    }
    if (lower === "h") {
      return { type: "openVersionHistory" };
    }
    if (lower === "s") {
      return { type: "createSnapshot" };
    }
  }

  return null;
}
