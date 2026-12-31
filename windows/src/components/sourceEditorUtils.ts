import type { Text } from "@codemirror/state";
import { SearchCursor } from "@codemirror/search";
import type { FindMatchCounts, SourceRange } from "../types.ts";

export interface PaneRect {
  left: number;
  top: number;
  right: number;
  bottom: number;
}

export const MAX_SEARCH_MATCH_COUNT = 2000;

export function clampSourceRange(
  range: SourceRange,
  docLength: number,
): { from: number; to: number } {
  const safeDocLen =
    Number.isFinite(docLength) && docLength > 0 ? Math.floor(docLength) : 0;

  const rawLocation = range?.location;
  let from = 0;
  if (typeof rawLocation === "number" && !Number.isNaN(rawLocation)) {
    if (rawLocation === Number.POSITIVE_INFINITY) {
      from = safeDocLen;
    } else if (rawLocation === Number.NEGATIVE_INFINITY) {
      from = 0;
    } else {
      from = Math.max(0, Math.min(safeDocLen, Math.floor(rawLocation)));
    }
  }

  const rawLength = range?.length;
  let len = 0;
  if (
    typeof rawLength === "number" &&
    !Number.isNaN(rawLength) &&
    rawLength > 0
  ) {
    if (rawLength === Number.POSITIVE_INFINITY) {
      len = safeDocLen;
    } else {
      len = Math.floor(rawLength);
    }
  }

  const to = Math.max(from, Math.min(safeDocLen, from + len));
  return { from, to };
}

export function countSearchMatches(
  doc: Text,
  queryText: string,
  selectionFrom: number,
  selectionTo: number,
): FindMatchCounts {
  if (!queryText) {
    return { total: 0, current: 0, replaced: 0 };
  }

  const matches: Array<{ from: number; to: number }> = [];
  const cursor = new SearchCursor(
    doc,
    queryText,
    0,
    doc.length,
    (s) => s.toLowerCase(),
  );

  while (!cursor.next().done) {
    matches.push({ from: cursor.value.from, to: cursor.value.to });
    if (matches.length >= MAX_SEARCH_MATCH_COUNT) {
      break;
    }
  }

  const total = matches.length;
  if (total === 0) {
    return { total: 0, current: 0, replaced: 0 };
  }

  const rawFrom = Number.isFinite(selectionFrom) ? selectionFrom : 0;
  const rawTo = Number.isFinite(selectionTo) ? selectionTo : rawFrom;
  const selFrom = Math.min(rawFrom, rawTo);
  const selTo = Math.max(rawFrom, rawTo);

  const exactIndex = matches.findIndex(
    (m) => m.from === selFrom && m.to === selTo,
  );
  if (exactIndex >= 0) {
    return { total, current: exactIndex + 1, replaced: 0 };
  }

  const nextIndex = matches.findIndex((m) => m.from >= selFrom);
  if (nextIndex >= 0) {
    return { total, current: nextIndex + 1, replaced: 0 };
  }

  return { total, current: 1, replaced: 0 };
}

export function clampMenuPosition(
  clickX: number,
  clickY: number,
  menuW: number,
  menuH: number,
  paneRect: PaneRect,
  margin = 6,
): { left: number; top: number } {
  const safeMargin = Number.isFinite(margin) && margin >= 0 ? margin : 6;
  const rectLeft = Number.isFinite(paneRect.left) ? paneRect.left : 0;
  const rectTop = Number.isFinite(paneRect.top) ? paneRect.top : 0;
  const rectRight = Number.isFinite(paneRect.right)
    ? Math.max(rectLeft, paneRect.right)
    : rectLeft;
  const rectBottom = Number.isFinite(paneRect.bottom)
    ? Math.max(rectTop, paneRect.bottom)
    : rectTop;

  const safeW = Number.isFinite(menuW) && menuW > 0 ? menuW : 0;
  const safeH = Number.isFinite(menuH) && menuH > 0 ? menuH : 0;
  const safeX = Number.isFinite(clickX) ? clickX : rectLeft;
  const safeY = Number.isFinite(clickY) ? clickY : rectTop;

  const minX = rectLeft + safeMargin;
  const maxX = rectRight - safeW - safeMargin;
  const left =
    maxX < minX ? minX : Math.min(Math.max(safeX, minX), maxX);

  const minY = rectTop + safeMargin;
  const maxY = rectBottom - safeH - safeMargin;
  const top =
    maxY < minY ? minY : Math.min(Math.max(safeY, minY), maxY);

  return { left, top };
}

export function isMultiLineSelection(
  doc: Text,
  from: number,
  to: number,
): boolean {
  if (!Number.isFinite(from) || !Number.isFinite(to) || to <= from) {
    return false;
  }
  const safeFrom = Math.max(0, Math.min(doc.length, Math.floor(from)));
  const safeTo = Math.max(safeFrom, Math.min(doc.length, Math.floor(to)));
  if (safeTo <= safeFrom) {
    return false;
  }
  return doc.sliceString(safeFrom, safeTo).includes("\n");
}
