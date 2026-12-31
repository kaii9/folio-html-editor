// @ts-ignore -- @types/node is not in frontend devDependencies
import test from "node:test";
// @ts-ignore -- @types/node is not in frontend devDependencies
import assert from "node:assert/strict";
import { EditorState, Text } from "@codemirror/state";
import { html } from "@codemirror/lang-html";
import { toggleComment } from "@codemirror/commands";
import {
  clampMenuPosition,
  clampSourceRange,
  countSearchMatches,
  isMultiLineSelection,
} from "./sourceEditorUtils.ts";

test("test_clamp_source_range_bounds_and_invalid", () => {
  const docLen = 42;

  assert.deepEqual(clampSourceRange({ location: 5, length: 10 }, docLen), {
    from: 5,
    to: 15,
  });

  // Negative location & negative length
  assert.deepEqual(clampSourceRange({ location: -10, length: 8 }, docLen), {
    from: 0,
    to: 8,
  });
  assert.deepEqual(clampSourceRange({ location: 12, length: -5 }, docLen), {
    from: 12,
    to: 12,
  });

  // NaN / Infinity
  assert.deepEqual(
    clampSourceRange({ location: Number.NaN, length: 6 }, docLen),
    { from: 0, to: 6 },
  );
  assert.deepEqual(
    clampSourceRange({ location: 10, length: Number.NaN }, docLen),
    { from: 10, to: 10 },
  );
  assert.deepEqual(
    clampSourceRange({ location: Number.POSITIVE_INFINITY, length: 10 }, docLen),
    { from: 42, to: 42 },
  );
  assert.deepEqual(
    clampSourceRange({ location: Number.NEGATIVE_INFINITY, length: 5 }, docLen),
    { from: 0, to: 5 },
  );

  // Exceeding docLength
  assert.deepEqual(clampSourceRange({ location: 35, length: 20 }, docLen), {
    from: 35,
    to: 42,
  });
  assert.deepEqual(clampSourceRange({ location: 100, length: 10 }, docLen), {
    from: 42,
    to: 42,
  });

  // Empty or negative docLength
  assert.deepEqual(clampSourceRange({ location: 5, length: 5 }, 0), {
    from: 0,
    to: 0,
  });
  assert.deepEqual(clampSourceRange({ location: 5, length: 5 }, -3), {
    from: 0,
    to: 0,
  });
});

test("test_count_search_matches_case_insensitive_and_active_index", () => {
  const doc = Text.of([
    "<div class='Card'>Hello</div>",
    "<DIV class='card'>World</DIV>",
    "<span class='card'>Card Item</span>",
  ]);
  const full = doc.toString();

  // Empty query -> zeros
  assert.deepEqual(countSearchMatches(doc, "", 0, 0), {
    total: 0,
    current: 0,
    replaced: 0,
  });

  // No match -> zeros
  assert.deepEqual(countSearchMatches(doc, "nonexistent", 0, 0), {
    total: 0,
    current: 0,
    replaced: 0,
  });

  // Case-insensitive literal search for "card" (4 matches: line1, line2, line3 attr, line3 text)
  const firstIdx = full.toLowerCase().indexOf("card");
  const secondIdx = full.toLowerCase().indexOf("card", firstIdx + 1);
  const thirdIdx = full.toLowerCase().indexOf("card", secondIdx + 1);
  const fourthIdx = full.toLowerCase().indexOf("card", thirdIdx + 1);

  assert.deepEqual(
    countSearchMatches(doc, "CARD", thirdIdx, thirdIdx + 4),
    { total: 4, current: 3, replaced: 0 },
  );

  // Selection before second match points to 2nd match
  assert.deepEqual(
    countSearchMatches(doc, "card", firstIdx + 2, firstIdx + 2),
    { total: 4, current: 2, replaced: 0 },
  );

  // Selection past last match wraps current to 1
  assert.deepEqual(
    countSearchMatches(doc, "card", fourthIdx + 4, fourthIdx + 4),
    { total: 4, current: 1, replaced: 0 },
  );

  // Literal matching with HTML/regex metacharacters
  assert.deepEqual(countSearchMatches(doc, "<div", 0, 0), {
    total: 2,
    current: 1,
    replaced: 0,
  });
});

test("test_clamp_menu_position_stays_inside_source_pane", () => {
  const paneRect = { left: 200, top: 60, right: 640, bottom: 720 };
  const menuW = 200;
  const menuH = 260;
  const margin = 6;

  // Bottom-right click near split divider (right = 640) and bottom (720)
  const bottomRight = clampMenuPosition(635, 710, menuW, menuH, paneRect, margin);
  assert.equal(bottomRight.left, 640 - 200 - 6);
  assert.equal(bottomRight.top, 720 - 260 - 6);
  assert.ok(bottomRight.left + menuW <= paneRect.right);
  assert.ok(bottomRight.top + menuH <= paneRect.bottom);

  // Top-left click outside or right on edge
  const topLeft = clampMenuPosition(190, 50, menuW, menuH, paneRect, margin);
  assert.equal(topLeft.left, 200 + 6);
  assert.equal(topLeft.top, 60 + 6);

  // Centered click stays at click coordinates
  const center = clampMenuPosition(320, 240, menuW, menuH, paneRect, margin);
  assert.deepEqual(center, { left: 320, top: 240 });

  // Narrow pane (< menuW) & invalid coords never produce NaN
  const narrowRect = { left: 100, top: 40, right: 220, bottom: 180 };
  const narrow = clampMenuPosition(215, 175, menuW, menuH, narrowRect, margin);
  assert.equal(Number.isFinite(narrow.left), true);
  assert.equal(Number.isFinite(narrow.top), true);
  assert.equal(narrow.left, 106);
  assert.equal(narrow.top, 46);

  const nanPos = clampMenuPosition(
    Number.NaN,
    Number.POSITIVE_INFINITY,
    menuW,
    menuH,
    paneRect,
    margin,
  );
  assert.equal(Number.isFinite(nanPos.left), true);
  assert.equal(Number.isFinite(nanPos.top), true);
});

test("test_html_language_comment_tokens_and_multiline_detection", () => {
  const original = "<div>\n  <p>Hello</p>\n  <p>World</p>\n</div>";
  const pStart = original.indexOf("<p>Hello</p>");
  const pEnd = original.indexOf("</p>", pStart) + 4;
  const multiEnd = original.indexOf("World</p>") + "World</p>".length;

  const doc = Text.of(original.split("\n"));
  assert.equal(isMultiLineSelection(doc, pStart, pStart), false);
  assert.equal(isMultiLineSelection(doc, pStart, pEnd), false);
  assert.equal(isMultiLineSelection(doc, pEnd, pStart), false);
  assert.equal(isMultiLineSelection(doc, pStart, multiEnd), true);

  let state = EditorState.create({
    doc: original,
    selection: { anchor: pStart, head: multiEnd },
    extensions: [html()],
  });

  const commented = toggleComment({
    state,
    dispatch(tr) {
      state = tr.state;
    },
  });
  assert.equal(commented, true);
  assert.ok(state.doc.toString().includes("<!--"));
  assert.ok(state.doc.toString().includes("-->"));

  const uncommented = toggleComment({
    state,
    dispatch(tr) {
      state = tr.state;
    },
  });
  assert.equal(uncommented, true);
  assert.equal(state.doc.toString(), original);
});
