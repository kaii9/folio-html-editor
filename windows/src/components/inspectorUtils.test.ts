// @ts-ignore -- @types/node is not in frontend devDependencies
import test from "node:test";
// @ts-ignore -- @types/node is not in frontend devDependencies
import assert from "node:assert/strict";
import {
  THEME_PRESETS,
  buildElementStylePatch,
  buildRangeCssVars,
  computePresetVariableUpdates,
  deriveElementInspectorState,
  normalizeColorHex,
  parsePixelValue,
} from "./inspectorUtils.ts";
import type { CSSVariable, InspectorElementDto } from "../types.ts";

test("test_parse_pixel_value_boundaries", () => {
  assert.equal(parsePixelValue("16px"), 16);
  assert.equal(parsePixelValue(" 8.5 px"), 8.5);
  assert.equal(parsePixelValue("-4.5 px"), -4.5);
  assert.equal(parsePixelValue("-4px"), -4);
  assert.equal(parsePixelValue("-4"), -4);
  assert.equal(parsePixelValue("0"), 0);
  assert.equal(parsePixelValue(""), null);
  assert.equal(parsePixelValue("   "), null);
  assert.equal(parsePixelValue("auto"), null);
  assert.equal(parsePixelValue(undefined), null);
});

test("test_derive_element_inspector_state_defaults_and_explicit", () => {
  const emptyElement: InspectorElementDto = {
    tag: "",
    id: "",
    classes: [],
    styles: {},
    textSnippet: null,
  };

  const defaults = deriveElementInspectorState(emptyElement);
  assert.equal(defaults.selectedTag, "p");
  assert.equal(defaults.elementId, "");
  assert.deepEqual(defaults.classList, []);
  assert.equal(defaults.selectedClassForScope, "");
  assert.equal(defaults.textAlign, "left");
  assert.equal(defaults.hasExplicitTextAlign, false);
  assert.equal(defaults.marginTop, 8);
  assert.equal(defaults.hasExplicitMarginTop, false);
  assert.equal(defaults.marginBottom, 8);
  assert.equal(defaults.hasExplicitMarginBottom, false);
  assert.equal(defaults.paddingValue, 0);
  assert.equal(defaults.hasExplicitPadding, false);
  assert.equal(defaults.borderRadiusValue, 0);
  assert.equal(defaults.hasExplicitBorderRadius, false);

  const explicitElement: InspectorElementDto = {
    tag: "div",
    id: "hero-card",
    classes: ["card", "featured"],
    styles: {
      "text-align": "center",
      "margin-top": "12px",
      "margin-bottom": "24px",
      padding: "16px",
      "border-radius": "8px",
    },
    textSnippet: "Hello",
  };

  const derived = deriveElementInspectorState(explicitElement);
  assert.equal(derived.selectedTag, "div");
  assert.equal(derived.elementId, "hero-card");
  assert.deepEqual(derived.classList, ["card", "featured"]);
  assert.equal(derived.selectedClassForScope, "card");
  assert.equal(derived.textAlign, "center");
  assert.equal(derived.hasExplicitTextAlign, true);
  assert.equal(derived.marginTop, 12);
  assert.equal(derived.hasExplicitMarginTop, true);
  assert.equal(derived.marginBottom, 24);
  assert.equal(derived.hasExplicitMarginBottom, true);
  assert.equal(derived.paddingValue, 16);
  assert.equal(derived.hasExplicitPadding, true);
  assert.equal(derived.borderRadiusValue, 8);
  assert.equal(derived.hasExplicitBorderRadius, true);

  // Mutating derived classList does not mutate source DTO
  derived.classList.push("mutated");
  assert.deepEqual(explicitElement.classes, ["card", "featured"]);
});

test("test_build_element_style_patch_only_explicit_or_positive", () => {
  const base = deriveElementInspectorState({
    tag: "p",
    id: "",
    classes: [],
    styles: {},
    textSnippet: null,
  });

  // No explicit flags and padding/borderRadius == 0 -> empty patch
  assert.deepEqual(buildElementStylePatch(base), {});

  // Positive padding & borderRadius without explicit flags still emit px values
  assert.deepEqual(
    buildElementStylePatch({
      ...base,
      paddingValue: 12.4,
      borderRadiusValue: 5.6,
    }),
    {
      padding: "12px",
      "border-radius": "6px",
    },
  );

  // Explicit flags output rounded px strings and text-align even at 0
  assert.deepEqual(
    buildElementStylePatch({
      ...base,
      textAlign: "justify",
      hasExplicitTextAlign: true,
      marginTop: 15.6,
      hasExplicitMarginTop: true,
      marginBottom: 0,
      hasExplicitMarginBottom: true,
      paddingValue: 0,
      hasExplicitPadding: true,
      borderRadiusValue: 0,
      hasExplicitBorderRadius: true,
    }),
    {
      "text-align": "justify",
      "margin-top": "16px",
      "margin-bottom": "0px",
      padding: "0px",
      "border-radius": "0px",
    },
  );
});

test("test_compute_preset_variable_updates_skips_protected_keywords", () => {
  assert.equal(THEME_PRESETS.length, 4);

  const vars: CSSVariable[] = [
    { name: "--bg", value: "#ffffff", isColor: true },
    { name: "--page-bg", value: "#ffffff", isColor: true },
    { name: "--text", value: "#000000", isColor: true },
    { name: "--foreground", value: "#000000", isColor: true },
    { name: "--accent", value: "#0071e3", isColor: true },
    { name: "--border-color", value: "#cccccc", isColor: true },
    { name: "--card-bg", value: "#f0f0f0", isColor: true },
    { name: "--muted-text", value: "#666666", isColor: true },
    { name: "--badge-bg", value: "#eeeeee", isColor: true },
    { name: "--surface-bg", value: "#fafafa", isColor: true },
    { name: "--hover-accent", value: "#0055aa", isColor: true },
    { name: "--shadow-bg", value: "#000000", isColor: true },
    { name: "--code-bg", value: "#111111", isColor: true },
    { name: "--soft-accent", value: "#99ccff", isColor: true },
    { name: "--subtle-text", value: "#888888", isColor: true },
    { name: "--dim-text", value: "#777777", isColor: true },
    { name: "--tag-bg", value: "#dddddd", isColor: true },
  ];

  const spaceDark = THEME_PRESETS.find((p) => p.id === "space-dark");
  assert.ok(spaceDark);
  if (!spaceDark) {
    throw new Error("Expected space-dark preset to exist");
  }

  const updates = computePresetVariableUpdates(vars, spaceDark);
  assert.deepEqual(updates, [
    { name: "--bg", value: "#161618" },
    { name: "--page-bg", value: "#161618" },
    { name: "--text", value: "#f5f5f7" },
    { name: "--foreground", value: "#f5f5f7" },
    { name: "--accent", value: "#0a84ff" },
  ]);
});

test("test_normalize_color_hex_and_range_css_vars", () => {
  assert.equal(normalizeColorHex("#abc"), "#aabbcc");
  assert.equal(normalizeColorHex(" #ABC "), "#aabbcc");
  assert.equal(normalizeColorHex("#112233"), "#112233");
  assert.equal(normalizeColorHex("#11223344"), "#112233");
  assert.equal(normalizeColorHex("#AABBCCDD"), "#aabbcc");
  assert.equal(normalizeColorHex("red"), "#0071e3");
  assert.equal(normalizeColorHex("rgb(10, 20, 30)"), "#0071e3");
  assert.equal(normalizeColorHex(""), "#0071e3");
  assert.equal(normalizeColorHex("#12"), "#0071e3");
  assert.equal(normalizeColorHex("#gggggg"), "#0071e3");

  assert.deepEqual(buildRangeCssVars(16, 0, 48), {
    "--folio-range-value": "16",
    "--folio-range-min": "0",
    "--folio-range-max": "48",
  });
});
