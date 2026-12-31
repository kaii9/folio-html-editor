// @ts-ignore -- @types/node is not in frontend devDependencies
import test from "node:test";
// @ts-ignore -- @types/node is not in frontend devDependencies
import assert from "node:assert/strict";
import { computePopoverFallbackPosition } from "./popoverHelper.ts";

test("test_popover_fallback_align_start_and_end", () => {
  const trigger = {
    left: 220,
    top: 20,
    right: 340,
    bottom: 48,
    width: 120,
    height: 28,
  };

  const startPos = computePopoverFallbackPosition(
    trigger,
    280,
    140,
    1200,
    800,
    "start",
    6,
    8,
  );
  assert.deepEqual(startPos, { left: 220, top: 54 });

  const endPos = computePopoverFallbackPosition(
    trigger,
    280,
    140,
    1200,
    800,
    "end",
    6,
    8,
  );
  assert.deepEqual(endPos, { left: 60, top: 54 });
});

test("test_popover_fallback_flips_above_when_bottom_overflows", () => {
  const triggerNearBottom = {
    left: 100,
    top: 700,
    right: 220,
    bottom: 728,
    width: 120,
    height: 28,
  };

  const pos = computePopoverFallbackPosition(
    triggerNearBottom,
    260,
    160,
    1200,
    800,
    "start",
    6,
    8,
  );
  // Flips above: 700 - 6 - 160 = 534
  assert.deepEqual(pos, { left: 100, top: 534 });

  // When bottom overflows, but bottom still has more space than top, keep below and clamp
  const triggerNearTopShortViewport = {
    left: 100,
    top: 30,
    right: 220,
    bottom: 58,
    width: 120,
    height: 28,
  };
  const clampedBelow = computePopoverFallbackPosition(
    triggerNearTopShortViewport,
    260,
    180,
    1200,
    200,
    "start",
    6,
    8,
  );
  // maxTop = Math.max(8, 200 - 180 - 8) = 12
  assert.deepEqual(clampedBelow, { left: 100, top: 12 });
});

test("test_popover_fallback_clamps_within_viewport_and_handles_invalid_numbers", () => {
  // Left & right edge clamping
  const leftEdgeTrigger = {
    left: -20,
    top: 10,
    right: 40,
    bottom: 36,
    width: 60,
    height: 26,
  };
  const leftClamped = computePopoverFallbackPosition(
    leftEdgeTrigger,
    240,
    120,
    1000,
    700,
    "end",
    6,
    8,
  );
  assert.deepEqual(leftClamped, { left: 8, top: 42 });

  const rightEdgeTrigger = {
    left: 900,
    top: 10,
    right: 995,
    bottom: 36,
    width: 95,
    height: 26,
  };
  const rightClamped = computePopoverFallbackPosition(
    rightEdgeTrigger,
    240,
    120,
    1000,
    700,
    "start",
    6,
    8,
  );
  // maxLeft = 1000 - 240 - 8 = 752
  assert.deepEqual(rightClamped, { left: 752, top: 42 });

  // NaN / Infinity safety across all numeric inputs
  const invalidTrigger = {
    left: Number.NaN,
    top: Number.POSITIVE_INFINITY,
    right: Number.NEGATIVE_INFINITY,
    bottom: Number.NaN,
    width: Number.NaN,
    height: Number.NEGATIVE_INFINITY,
  };
  const safePos = computePopoverFallbackPosition(
    invalidTrigger,
    Number.NaN,
    Number.POSITIVE_INFINITY,
    Number.NaN,
    Number.NEGATIVE_INFINITY,
    "start",
    Number.NaN,
    Number.NaN,
  );
  assert.ok(Number.isFinite(safePos.left));
  assert.ok(Number.isFinite(safePos.top));
  assert.deepEqual(safePos, { left: 8, top: 8 });
});
