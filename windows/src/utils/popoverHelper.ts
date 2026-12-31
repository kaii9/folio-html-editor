export interface RectLike {
  left: number;
  top: number;
  right: number;
  bottom: number;
  width: number;
  height: number;
}

function sanitizeFinite(value: number, fallback: number): number {
  return Number.isFinite(value) ? value : fallback;
}

function sanitizeNonNegative(value: number, fallback: number): number {
  return Number.isFinite(value) && value >= 0 ? value : fallback;
}

export function computePopoverFallbackPosition(
  triggerRect: RectLike,
  popoverWidth: number,
  popoverHeight: number,
  viewportWidth: number,
  viewportHeight: number,
  align: "start" | "end" = "start",
  gap = 6,
  edgeMargin = 8,
): { left: number; top: number } {
  const safeGap = sanitizeNonNegative(gap, 6);
  const safeEdgeMargin = sanitizeNonNegative(edgeMargin, 8);
  const safePopoverW = sanitizeNonNegative(popoverWidth, 0);
  const safePopoverH = sanitizeNonNegative(popoverHeight, 0);
  const safeViewportW = sanitizeNonNegative(viewportWidth, 0);
  const safeViewportH = sanitizeNonNegative(viewportHeight, 0);

  const safeTriggerW = sanitizeNonNegative(triggerRect?.width ?? 0, 0);
  const safeTriggerH = sanitizeNonNegative(triggerRect?.height ?? 0, 0);
  const safeLeft = sanitizeFinite(triggerRect?.left ?? 0, 0);
  const safeTop = sanitizeFinite(triggerRect?.top ?? 0, 0);
  const safeRight = sanitizeFinite(
    triggerRect?.right ?? safeLeft + safeTriggerW,
    safeLeft + safeTriggerW,
  );
  const safeBottom = sanitizeFinite(
    triggerRect?.bottom ?? safeTop + safeTriggerH,
    safeTop + safeTriggerH,
  );

  const rawLeft =
    align === "end" ? safeRight - safePopoverW : safeLeft;
  const maxLeft = Math.max(
    safeEdgeMargin,
    safeViewportW - safePopoverW - safeEdgeMargin,
  );
  const left = Math.min(Math.max(rawLeft, safeEdgeMargin), maxLeft);

  const belowTop = safeBottom + safeGap;
  const overflowsBottom =
    belowTop + safePopoverH > safeViewportH - safeEdgeMargin;
  const spaceAbove = safeTop - safeEdgeMargin;
  const spaceBelow = safeViewportH - safeEdgeMargin - safeBottom;

  const rawTop =
    overflowsBottom && spaceAbove > spaceBelow
      ? safeTop - safeGap - safePopoverH
      : belowTop;

  const maxTop = Math.max(
    safeEdgeMargin,
    safeViewportH - safePopoverH - safeEdgeMargin,
  );
  const top = Math.min(Math.max(rawTop, safeEdgeMargin), maxTop);

  return { left, top };
}

export function supportsNativeAnchorPositioning(): boolean {
  return (
    typeof CSS !== "undefined" &&
    typeof CSS.supports === "function" &&
    CSS.supports("position-area: block-end")
  );
}

export function applyPopoverFallbackPosition(
  triggerEl: HTMLElement | null,
  popoverEl: HTMLElement | null,
  align: "start" | "end" = "start",
): void {
  if (!popoverEl) {
    return;
  }

  if (supportsNativeAnchorPositioning()) {
    popoverEl.style.left = "";
    popoverEl.style.top = "";
    return;
  }

  if (!triggerEl) {
    return;
  }

  const triggerRect = triggerEl.getBoundingClientRect();
  const popoverRect = popoverEl.getBoundingClientRect();
  const popWidth =
    popoverRect.width > 0 ? popoverRect.width : popoverEl.offsetWidth;
  const popHeight =
    popoverRect.height > 0 ? popoverRect.height : popoverEl.offsetHeight;
  const viewportWidth = typeof window !== "undefined" ? window.innerWidth : 0;
  const viewportHeight = typeof window !== "undefined" ? window.innerHeight : 0;

  const { left, top } = computePopoverFallbackPosition(
    triggerRect,
    popWidth,
    popHeight,
    viewportWidth,
    viewportHeight,
    align,
  );

  popoverEl.style.left = `${left}px`;
  popoverEl.style.top = `${top}px`;
}
