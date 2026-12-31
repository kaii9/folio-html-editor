// @ts-ignore -- @types/node is not in frontend devDependencies
import test from "node:test";
// @ts-ignore -- @types/node is not in frontend devDependencies
import assert from "node:assert/strict";
import {
  formatExternalDomainsSummary,
  injectPreviewCsp,
  isPointerClickOutsideRect,
  localizedTemplateInfo,
  parseQuickGuideLines,
} from "./modalDialog.ts";

const EXPECTED_CSP =
  '<meta http-equiv="Content-Security-Policy" content="script-src \'none\'; object-src \'none\';">';

test("test_inject_preview_csp_inserts_into_head_variants", () => {
  const plainHead = "<!DOCTYPE html><html><head><title>A</title></head><body><p>Hi</p></body></html>";
  const resPlain = injectPreviewCsp(plainHead);
  assert.equal(
    resPlain,
    `<!DOCTYPE html><html><head>${EXPECTED_CSP}<title>A</title></head><body><p>Hi</p></body></html>`,
  );

  const attrHead = '<!DOCTYPE html><html><HEAD lang="en"><meta charset="utf-8"></HEAD><body><header>Top</header></body></html>';
  const resAttr = injectPreviewCsp(attrHead);
  assert.equal(
    resAttr,
    `<!DOCTYPE html><html><HEAD lang="en">${EXPECTED_CSP}<meta charset="utf-8"></HEAD><body><header>Top</header></body></html>`,
  );

  const htmlOnly = '<!DOCTYPE html><html lang="zh-Hans"><body><header>Banner</header><p>Body</p></body></html>';
  const resHtmlOnly = injectPreviewCsp(htmlOnly);
  assert.equal(
    resHtmlOnly,
    `<!DOCTYPE html><html lang="zh-Hans"><head>${EXPECTED_CSP}</head><body><header>Banner</header><p>Body</p></body></html>`,
  );

  const fragment = "<section><h1>Summary</h1><p>Content</p></section>";
  const resFragment = injectPreviewCsp(fragment);
  assert.equal(
    resFragment,
    `<head>${EXPECTED_CSP}</head><section><h1>Summary</h1><p>Content</p></section>`,
  );

  const closingHeadOnly = "<title>Orphan</title></head><body>OK</body>";
  const resClosingHead = injectPreviewCsp(closingHeadOnly);
  assert.equal(
    resClosingHead,
    `<title>Orphan</title>${EXPECTED_CSP}</head><body>OK</body>`,
  );
});

test("test_is_pointer_click_outside_rect_prevents_drag_dismiss", () => {
  const rect = { left: 100, right: 500, top: 80, bottom: 420 };

  // Both pointerdown and pointerup outside rect -> true
  assert.equal(isPointerClickOutsideRect(50, 50, 60, 60, rect), true);
  assert.equal(isPointerClickOutsideRect(550, 200, 540, 210, rect), true);
  assert.equal(isPointerClickOutsideRect(250, 20, 260, 450, rect), true);

  // Dragging text from inside dialog and releasing outside -> false
  assert.equal(isPointerClickOutsideRect(200, 200, 600, 300, rect), false);
  // Pointerdown outside, released inside -> false
  assert.equal(isPointerClickOutsideRect(40, 40, 250, 250, rect), false);
  // Both inside -> false
  assert.equal(isPointerClickOutsideRect(200, 150, 300, 350, rect), false);
  // On boundary -> not strictly outside -> false
  assert.equal(isPointerClickOutsideRect(100, 200, 50, 200, rect), false);

  // Zero-area or inverted rect -> false
  assert.equal(
    isPointerClickOutsideRect(10, 10, 10, 10, {
      left: 100,
      right: 100,
      top: 50,
      bottom: 200,
    }),
    false,
  );
  assert.equal(
    isPointerClickOutsideRect(10, 10, 10, 10, {
      left: 100,
      right: 300,
      top: 200,
      bottom: 200,
    }),
    false,
  );
  assert.equal(
    isPointerClickOutsideRect(10, 10, 10, 10, {
      left: 300,
      right: 100,
      top: 50,
      bottom: 200,
    }),
    false,
  );

  // NaN / Infinity -> false
  assert.equal(
    isPointerClickOutsideRect(Number.NaN, 10, 10, 10, rect),
    false,
  );
  assert.equal(
    isPointerClickOutsideRect(10, 10, Number.POSITIVE_INFINITY, 10, rect),
    false,
  );
  assert.equal(
    isPointerClickOutsideRect(10, 10, 10, 10, {
      left: Number.NaN,
      right: 500,
      top: 80,
      bottom: 420,
    }),
    false,
  );
});

test("test_format_external_domains_summary_truncates_over_eight", () => {
  assert.equal(formatExternalDomainsSummary([], "en"), "");
  assert.equal(formatExternalDomainsSummary([], "zh-Hans"), "");

  const three = ["a.com", "b.org", "c.net"];
  assert.equal(
    formatExternalDomainsSummary(three, "en"),
    "a.com, b.org, c.net",
  );
  assert.equal(
    formatExternalDomainsSummary(three, "zh-Hans"),
    "a.com, b.org, c.net",
  );

  const eight = ["d1.com", "d2.com", "d3.com", "d4.com", "d5.com", "d6.com", "d7.com", "d8.com"];
  assert.equal(
    formatExternalDomainsSummary(eight, "en"),
    "d1.com, d2.com, d3.com, d4.com, d5.com, d6.com, d7.com, d8.com",
  );
  assert.equal(
    formatExternalDomainsSummary(eight, "zh-Hans"),
    "d1.com, d2.com, d3.com, d4.com, d5.com, d6.com, d7.com, d8.com",
  );

  const ten = [...eight, "d9.com", "d10.com"];
  assert.equal(
    formatExternalDomainsSummary(ten, "zh-Hans"),
    "d1.com, d2.com, d3.com, d4.com, d5.com, d6.com, d7.com, d8.com 等共 10 个域名",
  );
  assert.equal(
    formatExternalDomainsSummary(ten, "en"),
    "d1.com, d2.com, d3.com, d4.com, d5.com, d6.com, d7.com, d8.com and 2 more (10 total)",
  );
});

test("test_localized_template_info_and_fallback", () => {
  const blankZh = localizedTemplateInfo(
    { id: "blank", name: "Raw", description: "Raw desc" },
    "zh-Hans",
  );
  assert.equal(blankZh.name, "现代空白总结");
  assert.equal(blankZh.description, "轻量自适应排版，适合自由书写与快速记录");

  const blankEn = localizedTemplateInfo(
    { id: "blank", name: "Raw", description: "Raw desc" },
    "en",
  );
  assert.equal(blankEn.name, "Modern Blank Summary");
  assert.equal(
    blankEn.description,
    "Lightweight adaptive layout for freeform writing and quick notes",
  );

  const techZh = localizedTemplateInfo(
    { id: "tech-summary", name: "Raw", description: "Raw desc" },
    "zh-Hans",
  );
  assert.equal(techZh.name, "技术与读书深度总结");
  assert.equal(
    techZh.description,
    "包含核心结论、架构对比、实现细节与待办清单的高质量总结模板",
  );

  const techEn = localizedTemplateInfo(
    { id: "tech-summary", name: "Raw", description: "Raw desc" },
    "en",
  );
  assert.equal(techEn.name, "Tech & Reading Deep Dive");
  assert.equal(
    techEn.description,
    "Structured summary template with key takeaways, architecture comparison, details, and action items",
  );

  const meetingZh = localizedTemplateInfo(
    { id: "meeting-minutes", name: "Raw", description: "Raw desc" },
    "zh-Hans",
  );
  assert.equal(meetingZh.name, "高效会议纪要");
  assert.equal(
    meetingZh.description,
    "包含参会人、讨论议题、核心决议与待办责任人的规范纪要",
  );

  const meetingEn = localizedTemplateInfo(
    { id: "meeting-minutes", name: "Raw", description: "Raw desc" },
    "en",
  );
  assert.equal(meetingEn.name, "Focused Meeting Minutes");
  assert.equal(
    meetingEn.description,
    "Structured notes with attendees, agenda, decisions, and action item owners",
  );

  const custom = localizedTemplateInfo(
    { id: "custom-report", name: "Custom Report", description: "My custom template" },
    "zh-Hans",
  );
  assert.deepEqual(custom, {
    name: "Custom Report",
    description: "My custom template",
  });
});

test("test_parse_quick_guide_lines_extracts_heading_and_bullets", () => {
  const input = [
    "快捷键与交互速查：",
    "",
    "  • Ctrl+1 / Ctrl+2 / Ctrl+3：源码模式 / 分屏模式 / 阅读模式",
    "  • Ctrl+E：切换可视化编辑模式",
    "",
    "  - F1：打开快速指南",
  ].join("\r\n");

  const parsed = parseQuickGuideLines(input);
  assert.equal(parsed.heading, "快捷键与交互速查：");
  assert.deepEqual(parsed.items, [
    "Ctrl+1 / Ctrl+2 / Ctrl+3：源码模式 / 分屏模式 / 阅读模式",
    "Ctrl+E：切换可视化编辑模式",
    "F1：打开快速指南",
  ]);

  const bulletsOnly = parseQuickGuideLines("• Item A\r\n- Item B\n");
  assert.equal(bulletsOnly.heading, null);
  assert.deepEqual(bulletsOnly.items, ["Item A", "Item B"]);

  const empty = parseQuickGuideLines("   \r\n  \n ");
  assert.deepEqual(empty, { heading: null, items: [] });
});
