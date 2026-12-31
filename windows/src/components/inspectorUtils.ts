import type { CSSVariable, InspectorElementDto } from "../types.ts";

export interface ThemePreset {
  id: string;
  zhName: string;
  enName: string;
  bg: string;
  text: string;
  accent: string;
}

export interface ElementInspectorState {
  selectedTag: string;
  elementId: string;
  classList: string[];
  selectedClassForScope: string;
  textAlign: string;
  hasExplicitTextAlign: boolean;
  marginTop: number;
  hasExplicitMarginTop: boolean;
  marginBottom: number;
  hasExplicitMarginBottom: boolean;
  paddingValue: number;
  hasExplicitPadding: boolean;
  borderRadiusValue: number;
  hasExplicitBorderRadius: boolean;
}

export const THEME_PRESETS: readonly ThemePreset[] = [
  {
    id: "minimal-white",
    zhName: "极简白",
    enName: "Minimal White",
    bg: "#ffffff",
    text: "#1d1d1f",
    accent: "#0071e3",
  },
  {
    id: "warm-sand",
    zhName: "暖沙护眼",
    enName: "Warm Sand",
    bg: "#f8f4ec",
    text: "#2c261f",
    accent: "#b45309",
  },
  {
    id: "space-dark",
    zhName: "深空暗黑",
    enName: "Space Dark",
    bg: "#161618",
    text: "#f5f5f7",
    accent: "#0a84ff",
  },
  {
    id: "forest-green",
    zhName: "森林墨绿",
    enName: "Forest Green",
    bg: "#f5f8f6",
    text: "#1b2a22",
    accent: "#15803d",
  },
] as const;

const PRESET_SKIP_KEYWORDS = [
  "border",
  "shadow",
  "soft",
  "muted",
  "code",
  "hover",
  "card",
  "surface",
  "subtle",
  "dim",
  "badge",
  "tag",
] as const;

export function parsePixelValue(raw: string | undefined): number | null {
  if (typeof raw !== "string") {
    return null;
  }
  const trimmed = raw.trim();
  if (!trimmed) {
    return null;
  }
  const match = trimmed.match(/^[+-]?(?:\d+(?:\.\d+)?|\.\d+)/);
  if (!match) {
    return null;
  }
  const parsed = Number(match[0]);
  return Number.isFinite(parsed) ? parsed : null;
}

export function deriveElementInspectorState(
  element: InspectorElementDto,
): ElementInspectorState {
  const styles = element.styles ?? {};
  const classes = Array.isArray(element.classes) ? [...element.classes] : [];
  const rawAlign = styles["text-align"];
  const parsedMarginTop = parsePixelValue(styles["margin-top"]);
  const parsedMarginBottom = parsePixelValue(styles["margin-bottom"]);
  const parsedPadding = parsePixelValue(styles["padding"]);
  const parsedBorderRadius = parsePixelValue(styles["border-radius"]);

  return {
    selectedTag: element.tag || "p",
    elementId: element.id ?? "",
    classList: classes,
    selectedClassForScope: classes[0] ?? "",
    textAlign: rawAlign ?? "left",
    hasExplicitTextAlign: rawAlign !== undefined,
    marginTop: parsedMarginTop ?? 8,
    hasExplicitMarginTop: parsedMarginTop !== null,
    marginBottom: parsedMarginBottom ?? 8,
    hasExplicitMarginBottom: parsedMarginBottom !== null,
    paddingValue: parsedPadding ?? 0,
    hasExplicitPadding: parsedPadding !== null,
    borderRadiusValue: parsedBorderRadius ?? 0,
    hasExplicitBorderRadius: parsedBorderRadius !== null,
  };
}

export function buildElementStylePatch(
  state: ElementInspectorState,
): Record<string, string> {
  const patch: Record<string, string> = {};
  if (state.hasExplicitTextAlign) {
    patch["text-align"] = state.textAlign;
  }
  if (state.hasExplicitMarginTop) {
    patch["margin-top"] = `${Math.round(state.marginTop)}px`;
  }
  if (state.hasExplicitMarginBottom) {
    patch["margin-bottom"] = `${Math.round(state.marginBottom)}px`;
  }
  if (state.hasExplicitPadding || state.paddingValue > 0) {
    patch["padding"] = `${Math.round(state.paddingValue)}px`;
  }
  if (state.hasExplicitBorderRadius || state.borderRadiusValue > 0) {
    patch["border-radius"] = `${Math.round(state.borderRadiusValue)}px`;
  }
  return patch;
}

export function computePresetVariableUpdates(
  rootVariables: readonly CSSVariable[],
  preset: Pick<ThemePreset, "bg" | "text" | "accent">,
): Array<{ name: string; value: string }> {
  const updates: Array<{ name: string; value: string }> = [];

  for (const variable of rootVariables) {
    const lower = variable.name.toLowerCase();
    if (PRESET_SKIP_KEYWORDS.some((keyword) => lower.includes(keyword))) {
      continue;
    }

    if (
      lower === "--bg" ||
      lower === "--background" ||
      lower === "--page-bg" ||
      lower.endsWith("-bg") ||
      lower.endsWith("-background")
    ) {
      updates.push({ name: variable.name, value: preset.bg });
    } else if (
      lower === "--text" ||
      lower === "--fg" ||
      lower === "--ink" ||
      lower === "--text-color" ||
      lower === "--foreground"
    ) {
      updates.push({ name: variable.name, value: preset.text });
    } else if (
      lower === "--accent" ||
      lower === "--primary" ||
      lower === "--brand" ||
      lower === "--link" ||
      lower === "--accent-color"
    ) {
      updates.push({ name: variable.name, value: preset.accent });
    }
  }

  return updates;
}

export function normalizeColorHex(raw: string): string {
  if (typeof raw !== "string") {
    return "#0071e3";
  }
  const trimmed = raw.trim().toLowerCase();
  if (!trimmed.startsWith("#")) {
    return "#0071e3";
  }
  const hex = trimmed.slice(1);
  if (!/^[0-9a-f]+$/.test(hex)) {
    return "#0071e3";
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
  return "#0071e3";
}

export function buildRangeCssVars(
  value: number,
  min: number,
  max: number,
): Record<string, string> {
  return {
    "--folio-range-value": String(value),
    "--folio-range-min": String(min),
    "--folio-range-max": String(max),
  };
}
