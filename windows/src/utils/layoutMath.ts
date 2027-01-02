export const SplitLayoutMath = {
  DEFAULT_RATIO: 0.46,
  MIN_PANE_WIDTH: 260,

  clampRatio(ratio: number, availableWidth: number): number {
    if (!Number.isFinite(availableWidth) || availableWidth <= 0) {
      return SplitLayoutMath.DEFAULT_RATIO;
    }
    const safeRatio = Number.isFinite(ratio)
      ? ratio
      : SplitLayoutMath.DEFAULT_RATIO;
    const doubleMinPane = SplitLayoutMath.MIN_PANE_WIDTH * 2;
    if (availableWidth >= doubleMinPane) {
      const minRatio = SplitLayoutMath.MIN_PANE_WIDTH / availableWidth;
      const maxRatio = 1.0 - minRatio;
      return Math.min(Math.max(safeRatio, minRatio), maxRatio);
    }
    return Math.min(Math.max(safeRatio, 0.25), 0.75);
  },

  ratioFromDrag(
    startRatio: number,
    deltaX: number,
    availableWidth: number,
  ): number {
    if (!Number.isFinite(availableWidth) || availableWidth <= 0) {
      return SplitLayoutMath.clampRatio(startRatio, availableWidth);
    }
    const deltaRatio = Number.isFinite(deltaX) ? deltaX / availableWidth : 0;
    return SplitLayoutMath.clampRatio(startRatio + deltaRatio, availableWidth);
  },
} as const;

export const ZoomMath = {
  DEFAULT_ZOOM: 1.0,
  MIN_ZOOM: 0.5,
  MAX_ZOOM: 2.0,
  STEP: 0.1,

  stepUp(zoom: number): number {
    if (!Number.isFinite(zoom)) {
      return ZoomMath.DEFAULT_ZOOM;
    }
    const rounded = Math.round(zoom * 10);
    const next = (rounded + 1) / 10;
    return Math.min(Math.max(next, ZoomMath.MIN_ZOOM), ZoomMath.MAX_ZOOM);
  },

  stepDown(zoom: number): number {
    if (!Number.isFinite(zoom)) {
      return ZoomMath.DEFAULT_ZOOM;
    }
    const rounded = Math.round(zoom * 10);
    const prev = (rounded - 1) / 10;
    return Math.min(Math.max(prev, ZoomMath.MIN_ZOOM), ZoomMath.MAX_ZOOM);
  },

  percentageString(zoom: number): string {
    if (!Number.isFinite(zoom)) {
      return `${Math.round(ZoomMath.DEFAULT_ZOOM * 100)}%`;
    }
    return `${Math.round(zoom * 100)}%`;
  },
} as const;

export const FileRenameHelper = {
  stem(filename: string): string {
    if (/\.html$/i.test(filename)) {
      return filename.slice(0, -5);
    }
    if (/\.htm$/i.test(filename)) {
      return filename.slice(0, -4);
    }
    return filename;
  },
} as const;

export function parseNumericPx(raw: string | undefined | null): number | null {
  if (!raw) {
    return null;
  }
  const trimmed = raw.trim();
  if (!trimmed) {
    return null;
  }
  const match = trimmed.match(/^([+-]?(?:\d+(?:\.\d+)?|\.\d+))/);
  if (!match) {
    return null;
  }
  const parsed = Number(match[1]);
  return Number.isFinite(parsed) ? parsed : null;
}

function toHex2(channel: number): string {
  const clamped = Math.min(255, Math.max(0, Math.round(channel)));
  return clamped.toString(16).padStart(2, "0");
}

function parseRgbChannel(token: string): number | null {
  const trimmed = token.trim();
  if (!trimmed) {
    return null;
  }
  if (trimmed.endsWith("%")) {
    const numStr = trimmed.slice(0, -1).trim();
    if (!/^[+-]?(?:\d+(?:\.\d+)?|\.\d+)$/.test(numStr)) {
      return null;
    }
    const pct = Number(numStr);
    if (!Number.isFinite(pct)) {
      return null;
    }
    return Math.min(255, Math.max(0, Math.round((pct / 100) * 255)));
  }
  if (!/^[+-]?(?:\d+(?:\.\d+)?|\.\d+)$/.test(trimmed)) {
    return null;
  }
  const num = Number(trimmed);
  if (!Number.isFinite(num)) {
    return null;
  }
  return Math.min(255, Math.max(0, Math.round(num)));
}

function isValidAlphaToken(token: string): boolean {
  const trimmed = token.trim();
  if (!trimmed) {
    return false;
  }
  const body = trimmed.endsWith("%") ? trimmed.slice(0, -1).trim() : trimmed;
  if (!/^[+-]?(?:\d+(?:\.\d+)?|\.\d+)$/.test(body)) {
    return false;
  }
  return Number.isFinite(Number(body));
}

export function normalizeColorToHex(
  raw: string | undefined | null,
): string | null {
  if (!raw) {
    return null;
  }
  const trimmed = raw.trim().toLowerCase();
  if (!trimmed) {
    return null;
  }

  if (trimmed.startsWith("#")) {
    const hex = trimmed.slice(1);
    if (!/^[0-9a-f]+$/.test(hex)) {
      return null;
    }
    if (hex.length === 3 || hex.length === 4) {
      return `#${hex[0]}${hex[0]}${hex[1]}${hex[1]}${hex[2]}${hex[2]}`;
    }
    if (hex.length === 6) {
      return `#${hex}`;
    }
    if (hex.length === 8) {
      return `#${hex.slice(0, 6)}`;
    }
    return null;
  }

  const rgbMatch = trimmed.match(/^rgba?\(\s*([^)]+)\s*\)$/);
  if (!rgbMatch) {
    return null;
  }

  const inner = rgbMatch[1].trim();
  let channelTokens: string[];
  let alphaToken: string | undefined;

  if (inner.includes(",")) {
    const parts = inner.split(",").map((part) => part.trim());
    if (parts.length !== 3 && parts.length !== 4) {
      return null;
    }
    channelTokens = parts.slice(0, 3);
    alphaToken = parts[3];
  } else {
    const slashParts = inner.split("/");
    if (slashParts.length > 2) {
      return null;
    }
    channelTokens = slashParts[0].trim().split(/\s+/);
    if (channelTokens.length !== 3) {
      return null;
    }
    if (slashParts.length === 2) {
      alphaToken = slashParts[1].trim();
    }
  }

  if (alphaToken !== undefined && !isValidAlphaToken(alphaToken)) {
    return null;
  }

  const r = parseRgbChannel(channelTokens[0]);
  const g = parseRgbChannel(channelTokens[1]);
  const b = parseRgbChannel(channelTokens[2]);
  if (r === null || g === null || b === null) {
    return null;
  }

  return `#${toHex2(r)}${toHex2(g)}${toHex2(b)}`;
}

export function computeBreadcrumbScrollLeft(
  containerWidth: number,
  scrollWidth: number,
  currentScrollLeft: number,
  activeItemLeft: number,
  activeItemWidth: number,
  isTrailing: boolean,
  paddingPx = 8,
): number {
  if (
    !Number.isFinite(containerWidth) ||
    !Number.isFinite(scrollWidth) ||
    containerWidth <= 0 ||
    scrollWidth <= containerWidth
  ) {
    return 0;
  }

  const maxScroll = Math.max(0, scrollWidth - containerWidth);
  if (isTrailing === true) {
    return maxScroll;
  }

  const safePad = Number.isFinite(paddingPx)
    ? Math.max(0, Math.min(paddingPx, containerWidth / 3))
    : 8;
  const safeCurrent = Math.min(
    Math.max(0, Number.isFinite(currentScrollLeft) ? currentScrollLeft : 0),
    maxScroll,
  );
  const safeLeft = Number.isFinite(activeItemLeft) ? Math.max(0, activeItemLeft) : 0;
  const safeWidth = Number.isFinite(activeItemWidth) ? Math.max(0, activeItemWidth) : 0;
  const safeRight = safeLeft + safeWidth;

  if (safeWidth + safePad * 2 >= containerWidth) {
    return Math.min(maxScroll, safeLeft);
  } else if (safeLeft < safeCurrent + safePad) {
    return Math.max(0, safeLeft - safePad);
  } else if (safeRight > safeCurrent + containerWidth - safePad) {
    return Math.min(maxScroll, safeRight - containerWidth + safePad);
  } else {
    return safeCurrent;
  }
}

export interface WindowChromeLayout {
  topChromeInset: number;
  toolbarLeadingInset: number;
  showsNativeWindowTitle: boolean;
}

export const WindowChromeMetrics = {
  COMPACT_TOOLBAR_HEIGHT: 36,
  COMPACT_PANE_HEADER_HEIGHT: 32,
  COMPACT_STATUS_BAR_HEIGHT: 26,
  STANDARD_TITLEBAR_SAFE_TOP: 28,
  MULTI_TAB_FALLBACK_SAFE_TOP: 56,
  TRAFFIC_LIGHT_LEADING_INSET: 78,
  STANDARD_LEADING_INSET: 14,

  layout(
    isTabBarVisible: boolean,
    isFullScreen: boolean,
    reportedSafeAreaTop: number,
  ): WindowChromeLayout {
    if (isFullScreen) {
      return {
        topChromeInset: 0,
        toolbarLeadingInset: WindowChromeMetrics.STANDARD_LEADING_INSET,
        showsNativeWindowTitle: false,
      };
    }
    if (isTabBarVisible) {
      const safeTop =
        Number.isFinite(reportedSafeAreaTop) && reportedSafeAreaTop > 32
          ? reportedSafeAreaTop
          : WindowChromeMetrics.MULTI_TAB_FALLBACK_SAFE_TOP;
      return {
        topChromeInset: safeTop,
        toolbarLeadingInset: WindowChromeMetrics.STANDARD_LEADING_INSET,
        showsNativeWindowTitle: true,
      };
    }
    return {
      topChromeInset: 0,
      toolbarLeadingInset: WindowChromeMetrics.TRAFFIC_LIGHT_LEADING_INSET,
      showsNativeWindowTitle: false,
    };
  },
} as const;
