/**
 * folio-selection-bar.js - Floating Selection Toolbar, Color Palettes & Link Popover
 */
(function() {
  "use strict";

  window.__folioInternal = window.__folioInternal || {};

  function t(zh, en) {
    return window.__folioL10n ? window.__folioL10n.t(zh, en) : en;
  }

  const TEXT_COLORS = [
    { zh: "默认", en: "Default", color: "" },
    { zh: "石墨", en: "Graphite", color: "#52525b" },
    { zh: "绯红", en: "Crimson", color: "#dc2626" },
    { zh: "暖橙", en: "Orange", color: "#ea580c" },
    { zh: "琥珀", en: "Amber", color: "#ca8a04" },
    { zh: "翠绿", en: "Green", color: "#16a34a" },
    { zh: "蔚蓝", en: "Blue", color: "#2563eb" },
    { zh: "靛紫", en: "Purple", color: "#9333ea" }
  ];

  const HIGHLIGHT_COLORS = [
    { zh: "无高亮", en: "No Highlight", color: "" },
    { zh: "暖黄", en: "Warm Yellow", color: "rgba(250, 204, 21, 0.35)" },
    { zh: "青绿", en: "Mint Green", color: "rgba(74, 222, 128, 0.28)" },
    { zh: "晴蓝", en: "Sky Blue", color: "rgba(96, 165, 250, 0.28)" },
    { zh: "粉红", en: "Rose Pink", color: "rgba(244, 114, 182, 0.28)" },
    { zh: "浅紫", en: "Lavender", color: "rgba(192, 132, 252, 0.28)" },
    { zh: "浅灰", en: "Light Gray", color: "rgba(148, 163, 184, 0.28)" }
  ];

  let toolbarEl = null;
  let linkPopoverEl = null;
  let colorPaletteEl = null;
  let activePaletteType = null;

  function initSelectionBar(shadow) {
    const ICONS = window.__folioInternal.ICONS;
    const utils = window.__folioInternal.utils;

    // 1. Create Floating Toolbar
    toolbarEl = document.createElement("div");
    toolbarEl.className = "folio-floating-toolbar folio-animated-pop";
    toolbarEl.style.display = "none";

    toolbarEl.innerHTML = `
      <button class="folio-btn" data-action="bold" title="${t("加粗 (⌘B)", "Bold (⌘B)")}">${ICONS.bold}</button>
      <button class="folio-btn" data-action="italic" title="${t("斜体 (⌘I)", "Italic (⌘I)")}">${ICONS.italic}</button>
      <button class="folio-btn" data-action="underline" title="${t("下划线 (⌘U)", "Underline (⌘U)")}">${ICONS.underline}</button>
      <button class="folio-btn" data-action="strikeThrough" title="${t("删除线 (⇧⌘X)", "Strikethrough (⇧⌘X)")}">${ICONS.strikethrough}</button>
      <button class="folio-btn" data-action="code" title="${t("行内代码 (⌘`)", "Inline Code (⌘`)")}">${ICONS.code}</button>
      <div class="folio-divider"></div>
      <button class="folio-btn" data-action="highlight" title="${t("荧光高亮", "Highlight")}">${ICONS.highlight}</button>
      <button class="folio-btn" data-action="color" title="${t("文字颜色", "Text Color")}">${ICONS.color}</button>
      <div class="folio-divider"></div>
      <button class="folio-btn" data-action="link" title="${t("超链接 (⌘K)", "Link (⌘K)")}">${ICONS.link}</button>
      <button class="folio-btn" data-action="removeFormat" title="${t("清除格式 (⌘\\)", "Clear Formatting (⌘\\)")}">${ICONS.clear}</button>
    `;

    // Prevent focus loss on button mousedown
    toolbarEl.addEventListener("mousedown", (e) => {
      e.preventDefault();
    });

    toolbarEl.addEventListener("click", (e) => {
      const btn = e.target.closest(".folio-btn");
      if (!btn) return;
      const action = btn.getAttribute("data-action");

      if (action === "link") {
        showLinkPopover();
      } else if (action === "highlight") {
        if (activePaletteType === "highlight" && colorPaletteEl && colorPaletteEl.style.display !== "none") {
          hidePalette();
        } else {
          showPalette(btn, "highlight");
        }
      } else if (action === "color") {
        if (activePaletteType === "color" && colorPaletteEl && colorPaletteEl.style.display !== "none") {
          hidePalette();
        } else {
          showPalette(btn, "color");
        }
      } else if (action === "code") {
        toggleInlineCode();
      } else {
        document.execCommand(action, false, null);
        updateActiveStates();
        utils.postToSwift({ type: "contentChanged", bodyHTML: utils.getCleanBodyHTML(), wordCount: utils.calculateWordCount(document.body.innerText), isCheckpoint: true });
      }
    });

    shadow.appendChild(toolbarEl);

    // 2. Create Link Popover
    linkPopoverEl = document.createElement("div");
    linkPopoverEl.className = "folio-link-popover folio-animated-pop";
    linkPopoverEl.style.display = "none";
    linkPopoverEl.innerHTML = `
      <input type="text" class="folio-link-input" placeholder="${t("粘贴或输入链接，回车确认", "Paste or enter link, press Enter to confirm")}">
      <button class="folio-btn" data-link-action="confirm" title="${t("确认", "Confirm")}">${ICONS.check}</button>
      <button class="folio-btn" data-link-action="preview" title="${t("新窗口打开", "Open in New Window")}">${ICONS.externalLink}</button>
      <button class="folio-btn folio-btn-danger" data-link-action="remove" title="${t("移除链接", "Remove Link")}">${ICONS.trash}</button>
    `;

    linkPopoverEl.addEventListener("mousedown", (e) => {
      e.stopPropagation();
    });

    linkPopoverEl.addEventListener("click", (e) => {
      const btn = e.target.closest(".folio-btn");
      if (!btn) return;
      const act = btn.getAttribute("data-link-action");
      handleLinkAction(act);
    });

    const linkInput = linkPopoverEl.querySelector(".folio-link-input");
    linkInput.addEventListener("keydown", (e) => {
      if (e.key === "Enter") {
        e.preventDefault();
        handleLinkAction("confirm");
      } else if (e.key === "Escape") {
        hideLinkPopover();
      }
    });

    shadow.appendChild(linkPopoverEl);

    // 3. Create Color Palette Popover
    colorPaletteEl = document.createElement("div");
    colorPaletteEl.className = "folio-palette-popover folio-animated-pop";
    colorPaletteEl.style.display = "none";
    shadow.appendChild(colorPaletteEl);

    // Selection change listener to position / hide bar
    document.addEventListener("selectionchange", handleSelectionChange);
    window.addEventListener("scroll", () => {
      hideLinkPopover();
      hidePalette();
      hideToolbar();
    }, { passive: true });

    document.addEventListener("mousedown", (e) => {
      const path = e.composedPath ? e.composedPath() : [];
      if (colorPaletteEl && colorPaletteEl.style.display !== "none") {
        if (!path.includes(colorPaletteEl) && (!toolbarEl || !path.includes(toolbarEl))) {
          hidePalette();
        }
      }
      if (linkPopoverEl && linkPopoverEl.style.display !== "none") {
        if (!path.includes(linkPopoverEl)) {
          hideLinkPopover();
        }
      }
    });

    document.addEventListener("keydown", (e) => {
      if (e.key === "Escape") {
        hidePalette();
        hideLinkPopover();
      }
    });
  }

  let selDebounce = null;
  function handleSelectionChange() {
    if (selDebounce) clearTimeout(selDebounce);
    selDebounce = setTimeout(() => {
      const sel = window.getSelection();
      if (!sel || sel.isCollapsed || !sel.toString().trim() || !window.__folioInternal.utils.isEditMode()) {
        hideToolbar();
        return;
      }
      positionToolbar();
      updateActiveStates();
    }, 60);
  }

  function positionToolbar() {
    const sel = window.getSelection();
    if (!sel || sel.rangeCount === 0) return;

    const range = sel.getRangeAt(0);
    const rect = range.getBoundingClientRect();
    if (rect.width === 0 && rect.height === 0) return;

    toolbarEl.style.display = "flex";
    const barWidth = toolbarEl.offsetWidth || 290;
    const barHeight = toolbarEl.offsetHeight || 34;

    // Center horizontally, clamped to [8, innerWidth - barWidth - 8]
    let left = rect.left + (rect.width / 2) - (barWidth / 2);
    left = Math.max(8, Math.min(left, window.innerWidth - barWidth - 8));

    // Vertical positioning with flip rule (Section 4.5)
    let top = rect.top - barHeight - 8;
    if (rect.top < 52) {
      top = rect.bottom + 8; // Flip to below selection
    }

    toolbarEl.style.left = `${left}px`;
    toolbarEl.style.top = `${top}px`;
  }

  function updateActiveStates() {
    if (!toolbarEl) return;
    const actions = ["bold", "italic", "underline", "strikeThrough"];
    actions.forEach((act) => {
      const btn = toolbarEl.querySelector(`[data-action="${act}"]`);
      if (btn) {
        if (document.queryCommandState(act)) {
          btn.classList.add("active");
        } else {
          btn.classList.remove("active");
        }
      }
    });

    // Code active state
    const codeBtn = toolbarEl.querySelector('[data-action="code"]');
    if (codeBtn) {
      const sel = window.getSelection();
      let inCode = false;
      if (sel && sel.anchorNode) {
        let n = sel.anchorNode.nodeType === Node.TEXT_NODE ? sel.anchorNode.parentElement : sel.anchorNode;
        while (n && n !== document.body) {
          if (n.tagName === "CODE") { inCode = true; break; }
          n = n.parentElement;
        }
      }
      if (inCode) codeBtn.classList.add("active");
      else codeBtn.classList.remove("active");
    }
  }

  function hideToolbar() {
    if (toolbarEl) toolbarEl.style.display = "none";
  }

  // MARK: - Inline Code Toggle
  function toggleInlineCode() {
    const sel = window.getSelection();
    if (!sel || sel.isCollapsed) return;

    const range = sel.getRangeAt(0);
    let parentCode = range.commonAncestorContainer;
    if (parentCode.nodeType === Node.TEXT_NODE) parentCode = parentCode.parentElement;
    while (parentCode && parentCode !== document.body && parentCode.tagName !== "CODE") {
      parentCode = parentCode.parentElement;
    }

    if (parentCode && parentCode.tagName === "CODE") {
      // Unwrap code
      const text = document.createTextNode(parentCode.textContent);
      parentCode.parentNode.replaceChild(text, parentCode);
    } else {
      // Wrap in <code>
      const codeEl = document.createElement("code");
      codeEl.appendChild(range.extractContents());
      range.insertNode(codeEl);
      sel.selectAllChildren(codeEl);
    }

    updateActiveStates();
    const utils = window.__folioInternal.utils;
    utils.postToSwift({ type: "contentChanged", bodyHTML: utils.getCleanBodyHTML(), wordCount: utils.calculateWordCount(document.body.innerText), isCheckpoint: true });
  }

  // MARK: - Color Palette
  function showPalette(anchorBtn, type) {
    activePaletteType = type;
    const rect = anchorBtn.getBoundingClientRect();
    colorPaletteEl.innerHTML = "";

    const items = type === "color" ? TEXT_COLORS : HIGHLIGHT_COLORS;
    items.forEach((item) => {
      const dot = document.createElement("div");
      dot.className = "folio-color-swatch";
      dot.title = t(item.zh, item.en);
      if (item.color) {
        dot.style.backgroundColor = item.color;
      } else {
        dot.style.backgroundColor = "#ffffff";
        dot.innerHTML = '<span style="font-size: 11px; color: #ff3b30;">✕</span>';
      }

      dot.addEventListener("click", () => {
        if (type === "color") {
          document.execCommand("foreColor", false, item.color || "inherit");
        } else {
          document.execCommand("hiliteColor", false, item.color || "transparent");
        }
        hidePalette();
        const utils = window.__folioInternal.utils;
        utils.postToSwift({ type: "contentChanged", bodyHTML: utils.getCleanBodyHTML(), wordCount: utils.calculateWordCount(document.body.innerText), isCheckpoint: true });
      });

      colorPaletteEl.appendChild(dot);
    });

    colorPaletteEl.style.display = "grid";
    colorPaletteEl.style.left = `${Math.min(rect.left, window.innerWidth - 120)}px`;
    colorPaletteEl.style.top = `${rect.bottom + 6}px`;
  }

  function hidePalette() {
    if (colorPaletteEl) colorPaletteEl.style.display = "none";
    activePaletteType = null;
  }

  // MARK: - Link Popover
  let savedLinkRange = null;
  function showLinkPopover() {
    const sel = window.getSelection();
    if (!sel || sel.rangeCount === 0) return;

    savedLinkRange = sel.getRangeAt(0).cloneRange();
    hideToolbar();

    let existingHref = "";
    let node = sel.anchorNode;
    if (node && node.nodeType === Node.TEXT_NODE) node = node.parentElement;
    while (node && node !== document.body) {
      if (node.tagName === "A") {
        existingHref = node.getAttribute("href") || "";
        break;
      }
      node = node.parentElement;
    }

    const input = linkPopoverEl.querySelector(".folio-link-input");
    input.value = existingHref;

    const rect = savedLinkRange.getBoundingClientRect();
    linkPopoverEl.style.display = "flex";
    const popWidth = 304;
    let left = Math.max(8, Math.min(rect.left, window.innerWidth - popWidth - 8));
    let top = rect.top < 52 ? rect.bottom + 8 : rect.top - 46;

    linkPopoverEl.style.left = `${left}px`;
    linkPopoverEl.style.top = `${top}px`;

    setTimeout(() => {
      input.focus();
      if (existingHref) input.select();
    }, 50);
  }

  function hideLinkPopover() {
    if (linkPopoverEl) linkPopoverEl.style.display = "none";
  }

  function handleLinkAction(action) {
    const input = linkPopoverEl.querySelector(".folio-link-input");
    let url = (input.value || "").trim();

    if (action === "confirm") {
      if (url) {
        // Auto-complete protocol per Section 4.2 B 2
        if (!url.startsWith("http://") && !url.startsWith("https://") && !url.startsWith("mailto:") && !url.startsWith("#") && !url.startsWith("/") && !url.startsWith("./")) {
          url = "https://" + url;
        }
        if (savedLinkRange) {
          const sel = window.getSelection();
          sel.removeAllRanges();
          sel.addRange(savedLinkRange);
          document.execCommand("createLink", false, url);
        }
      }
      hideLinkPopover();
    } else if (action === "remove") {
      if (savedLinkRange) {
        const sel = window.getSelection();
        sel.removeAllRanges();
        sel.addRange(savedLinkRange);
        document.execCommand("unlink", false, null);
      }
      hideLinkPopover();
    } else if (action === "preview") {
      if (url) {
        window.__folioInternal.utils.postToSwift({ type: "linkClicked", href: url, isExternal: true });
      }
    }

    const utils = window.__folioInternal.utils;
    utils.postToSwift({ type: "contentChanged", bodyHTML: utils.getCleanBodyHTML(), wordCount: utils.calculateWordCount(document.body.innerText), isCheckpoint: true });
  }

  function updateL10n() {
    if (toolbarEl) {
      const boldBtn = toolbarEl.querySelector('[data-action="bold"]');
      if (boldBtn) boldBtn.title = t("加粗 (⌘B)", "Bold (⌘B)");
      const italicBtn = toolbarEl.querySelector('[data-action="italic"]');
      if (italicBtn) italicBtn.title = t("斜体 (⌘I)", "Italic (⌘I)");
      const underlineBtn = toolbarEl.querySelector('[data-action="underline"]');
      if (underlineBtn) underlineBtn.title = t("下划线 (⌘U)", "Underline (⌘U)");
      const strikeBtn = toolbarEl.querySelector('[data-action="strikeThrough"]');
      if (strikeBtn) strikeBtn.title = t("删除线 (⇧⌘X)", "Strikethrough (⇧⌘X)");
      const codeBtn = toolbarEl.querySelector('[data-action="code"]');
      if (codeBtn) codeBtn.title = t("行内代码 (⌘`)", "Inline Code (⌘`)");
      const highlightBtn = toolbarEl.querySelector('[data-action="highlight"]');
      if (highlightBtn) highlightBtn.title = t("荧光高亮", "Highlight");
      const colorBtn = toolbarEl.querySelector('[data-action="color"]');
      if (colorBtn) colorBtn.title = t("文字颜色", "Text Color");
      const linkBtn = toolbarEl.querySelector('[data-action="link"]');
      if (linkBtn) linkBtn.title = t("超链接 (⌘K)", "Link (⌘K)");
      const removeFormatBtn = toolbarEl.querySelector('[data-action="removeFormat"]');
      if (removeFormatBtn) removeFormatBtn.title = t("清除格式 (⌘\\)", "Clear Formatting (⌘\\)");
    }
    if (linkPopoverEl) {
      const linkInput = linkPopoverEl.querySelector(".folio-link-input");
      if (linkInput) linkInput.placeholder = t("粘贴或输入链接，回车确认", "Paste or enter link, press Enter to confirm");
      const confirmBtn = linkPopoverEl.querySelector('[data-link-action="confirm"]');
      if (confirmBtn) confirmBtn.title = t("确认", "Confirm");
      const previewBtn = linkPopoverEl.querySelector('[data-link-action="preview"]');
      if (previewBtn) previewBtn.title = t("新窗口打开", "Open in New Window");
      const removeBtn = linkPopoverEl.querySelector('[data-link-action="remove"]');
      if (removeBtn) removeBtn.title = t("移除链接", "Remove Link");
    }
  }

  if (window.__folioL10n && typeof window.__folioL10n.onChange === "function") {
    window.__folioL10n.onChange(updateL10n);
  }

  window.__folioInternal.selectionBar = {
    init: initSelectionBar,
    showLinkPopover: showLinkPopover,
    hideToolbar: hideToolbar,
    toggleInlineCode: toggleInlineCode
  };
})();
