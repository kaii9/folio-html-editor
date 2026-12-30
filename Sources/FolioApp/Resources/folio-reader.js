/**
 * folio-reader.js - Read Mode Text Highlighting Capsule & Quick Actions
 */
(function() {
  "use strict";

  window.__folioInternal = window.__folioInternal || {};

  function t(zh, en) {
    return window.__folioL10n ? window.__folioL10n.t(zh, en) : en;
  }

  const HIGHLIGHT_COLORS = [
    { zh: "暖黄", en: "Warm Yellow", color: "rgba(250, 204, 21, 0.35)" },
    { zh: "青绿", en: "Mint Green", color: "rgba(74, 222, 128, 0.28)" },
    { zh: "晴蓝", en: "Sky Blue", color: "rgba(96, 165, 250, 0.28)" },
    { zh: "粉红", en: "Rose Pink", color: "rgba(244, 114, 182, 0.28)" }
  ];

  let shadowRoot = null;
  let barEl = null;
  let clearBtn = null;
  let clearDivider = null;
  let noteBtn = null;
  let copyBtn = null;
  let notePopoverEl = null;
  let noteInputEl = null;
  let noteConfirmBtn = null;
  let noteTooltipEl = null;
  let selDebounceTimer = null;
  const colorDots = [];

  let savedTargetMark = null;
  let savedRange = null;
  let savedText = "";
  let savedContextBefore = "";
  let savedContextAfter = "";

  function getSelectedMarkNode(sel) {
    if (!sel || sel.rangeCount === 0) return null;
    let node = sel.anchorNode;
    if (node && node.nodeType === Node.TEXT_NODE) node = node.parentElement;
    while (node && node !== document.body) {
      if (node.tagName === "MARK") return node;
      node = node.parentElement;
    }
    return null;
  }

  function initReader(shadow) {
    shadowRoot = shadow;
    const internal = window.__folioInternal;
    const ICONS = internal.ICONS || {};
    const utils = internal.utils;

    barEl = document.createElement("div");
    barEl.className = "folio-reader-bar folio-animated-pop";
    barEl.style.display = "none";

    // 1. Color dots
    HIGHLIGHT_COLORS.forEach((item) => {
      const dot = document.createElement("button");
      dot.className = "folio-color-dot";
      dot.style.backgroundColor = item.color;
      dot.title = t(`高亮（${item.zh}）`, `Highlight (${item.en})`);
      colorDots.push({ dot: dot, item: item });

      dot.addEventListener("mousedown", (e) => {
        e.preventDefault();
      });

      dot.addEventListener("click", () => {
        const sel = window.getSelection();
        if (!sel || sel.isCollapsed || sel.rangeCount === 0) return;
        const range = sel.getRangeAt(0);
        const selectedText = sel.toString();
        if (!selectedText) return;

        let contextBefore = "";
        let contextAfter = "";

        const startNode = range.startContainer;
        if (startNode && startNode.nodeType === Node.TEXT_NODE) {
          const textBefore = startNode.textContent.slice(0, range.startOffset);
          contextBefore = textBefore.slice(-24);
        }

        const endNode = range.endContainer;
        if (endNode && endNode.nodeType === Node.TEXT_NODE) {
          const textAfter = endNode.textContent.slice(range.endOffset);
          contextAfter = textAfter.slice(0, 24);
        }

        const mark = document.createElement("mark");
        mark.style.cssText = `background: ${item.color}; border-radius: 3px; padding: 0 2px;`;
        try {
          range.surroundContents(mark);
        } catch (e) {
          // Fallback if selection partially crosses tags
        }

        utils.postToSwift({
          type: "readHighlight",
          action: "add",
          text: selectedText,
          contextBefore: contextBefore,
          contextAfter: contextAfter,
          color: item.color
        });

        sel.removeAllRanges();
        barEl.style.display = "none";
        closeNotePopover();
      });

      barEl.appendChild(dot);
    });

    // Divider for clear button
    clearDivider = document.createElement("div");
    clearDivider.className = "folio-divider";
    clearDivider.style.display = "none";
    barEl.appendChild(clearDivider);

    // 2. Clear highlight button
    clearBtn = document.createElement("button");
    clearBtn.className = "folio-btn folio-btn-danger";
    clearBtn.title = t("移除高亮", "Remove Highlight");
    clearBtn.style.display = "none";
    clearBtn.innerHTML = ICONS.clear || '<span style="font-size: 12px;">✕</span>';

    clearBtn.addEventListener("mousedown", (e) => {
      e.preventDefault();
    });

    clearBtn.addEventListener("click", () => {
      const sel = window.getSelection();
      const markNode = getSelectedMarkNode(sel);
      if (!markNode) return;

      const selectedText = markNode.textContent || "";
      let contextBefore = "";
      let contextAfter = "";

      if (markNode.previousSibling && markNode.previousSibling.nodeType === Node.TEXT_NODE) {
        contextBefore = markNode.previousSibling.textContent.slice(-24);
      }
      if (markNode.nextSibling && markNode.nextSibling.nodeType === Node.TEXT_NODE) {
        contextAfter = markNode.nextSibling.textContent.slice(0, 24);
      }

      const parent = markNode.parentNode;
      if (parent) {
        while (markNode.firstChild) {
          parent.insertBefore(markNode.firstChild, markNode);
        }
        parent.removeChild(markNode);
        parent.normalize();
      }

      utils.postToSwift({
        type: "readHighlight",
        action: "remove",
        text: selectedText,
        contextBefore: contextBefore,
        contextAfter: contextAfter,
        color: ""
      });

      if (sel) sel.removeAllRanges();
      barEl.style.display = "none";
      closeNotePopover();
    });

    barEl.appendChild(clearBtn);

    // Note divider
    const noteDivider = document.createElement("div");
    noteDivider.className = "folio-divider";
    barEl.appendChild(noteDivider);

    // 3. Annotation / Note button (after dots and clearBtn, before copyBtn)
    noteBtn = document.createElement("button");
    noteBtn.className = "folio-btn";
    noteBtn.title = t("批注", "Annotate");
    noteBtn.innerHTML = '<svg width="13" height="13" viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><path d="M2.5 3.5h11a1 1 0 0 1 1 1v7a1 1 0 0 1-1 1h-6l-3.5 2.5v-2.5h-1.5a1 1 0 0 1-1-1v-7a1 1 0 0 1 1-1z"/></svg>';

    noteBtn.addEventListener("mousedown", (e) => {
      e.preventDefault();
    });

    noteBtn.addEventListener("click", (e) => {
      e.stopPropagation();
      openNotePopover();
    });

    barEl.appendChild(noteBtn);

    // Main divider before copy
    const mainDivider = document.createElement("div");
    mainDivider.className = "folio-divider";
    barEl.appendChild(mainDivider);

    // 4. Copy button
    copyBtn = document.createElement("button");
    copyBtn.className = "folio-btn";
    copyBtn.title = t("复制", "Copy");
    copyBtn.innerHTML = ICONS.copy || '<span style="font-size: 11px;">CP</span>';

    copyBtn.addEventListener("mousedown", (e) => {
      e.preventDefault();
    });

    copyBtn.addEventListener("click", () => {
      const sel = window.getSelection();
      const text = sel ? sel.toString() : "";
      if (text) {
        if (navigator.clipboard && navigator.clipboard.writeText) {
          navigator.clipboard.writeText(text).catch(() => {});
        } else {
          try {
            document.execCommand("copy");
          } catch (e) {}
        }
      }
      barEl.style.display = "none";
      closeNotePopover();
    });

    barEl.appendChild(copyBtn);

    shadow.appendChild(barEl);

    // Note Popover (Inside Shadow DOM)
    notePopoverEl = document.createElement("div");
    notePopoverEl.className = "folio-note-popover folio-animated-pop";
    notePopoverEl.style.cssText = `
      position: fixed;
      z-index: 10001;
      display: none;
      align-items: center;
      gap: 6px;
      padding: 5px 8px;
      background: var(--folio-surface, rgba(255, 255, 255, 0.88));
      backdrop-filter: var(--folio-blur, blur(24px) saturate(190%));
      -webkit-backdrop-filter: var(--folio-blur, blur(24px) saturate(190%));
      border: 1px solid var(--folio-border, rgba(0, 0, 0, 0.1));
      border-radius: var(--folio-radius-md, 8px);
      box-shadow: var(--folio-shadow-bar, 0 8px 24px rgba(0, 0, 0, 0.12));
      box-sizing: border-box;
    `;

    noteInputEl = document.createElement("input");
    noteInputEl.type = "text";
    noteInputEl.placeholder = t("添加批注笔记...", "Add note...");
    noteInputEl.style.cssText = `
      width: 170px;
      height: 24px;
      padding: 2px 7px;
      font-size: 12px;
      font-family: var(--folio-font-ui, -apple-system, BlinkMacSystemFont, sans-serif);
      color: var(--folio-fg, #1d1d1f);
      background: rgba(0, 0, 0, 0.04);
      border: 1px solid var(--folio-border, rgba(0, 0, 0, 0.12));
      border-radius: var(--folio-radius-sm, 6px);
      outline: none;
      box-sizing: border-box;
    `;

    noteInputEl.addEventListener("keydown", (e) => {
      e.stopPropagation();
      if (e.key === "Enter") {
        e.preventDefault();
        commitNote();
      } else if (e.key === "Escape") {
        e.preventDefault();
        closeNotePopover();
        if (barEl) barEl.style.display = "none";
      }
    });

    noteConfirmBtn = document.createElement("button");
    noteConfirmBtn.className = "folio-btn";
    noteConfirmBtn.style.cssText = `
      height: 24px;
      padding: 0 8px;
      font-size: 11.5px;
      font-weight: 500;
      color: #ffffff;
      background: var(--folio-accent, #007aff);
      border: none;
      border-radius: var(--folio-radius-sm, 6px);
      cursor: pointer;
      display: flex;
      align-items: center;
      justify-content: center;
      white-space: nowrap;
    `;
    noteConfirmBtn.textContent = t("保存", "Save");
    noteConfirmBtn.title = t("保存笔记 (Enter)", "Save Note (Enter)");

    noteConfirmBtn.addEventListener("mousedown", (e) => {
      e.preventDefault();
    });
    noteConfirmBtn.addEventListener("click", (e) => {
      e.stopPropagation();
      commitNote();
    });

    notePopoverEl.appendChild(noteInputEl);
    notePopoverEl.appendChild(noteConfirmBtn);
    notePopoverEl.addEventListener("mousedown", (e) => {
      e.stopPropagation();
    });

    shadow.appendChild(notePopoverEl);

    // Note Tooltip (Inside Shadow DOM)
    noteTooltipEl = document.createElement("div");
    noteTooltipEl.className = "folio-note-tooltip";
    noteTooltipEl.style.cssText = `
      position: fixed;
      z-index: 10002;
      display: none;
      max-width: 280px;
      padding: 6px 10px;
      font-size: 11.5px;
      line-height: 1.45;
      font-family: var(--folio-font-ui, -apple-system, BlinkMacSystemFont, sans-serif);
      color: var(--folio-fg, #1d1d1f);
      background: var(--folio-surface, rgba(255, 255, 255, 0.9));
      backdrop-filter: var(--folio-blur, blur(20px) saturate(180%));
      -webkit-backdrop-filter: var(--folio-blur, blur(20px) saturate(180%));
      border: 1px solid var(--folio-border, rgba(0, 0, 0, 0.1));
      border-radius: var(--folio-radius-sm, 7px);
      box-shadow: var(--folio-shadow-bar, 0 6px 18px rgba(0, 0, 0, 0.12));
      pointer-events: none;
      white-space: pre-wrap;
      word-break: break-word;
    `;
    shadow.appendChild(noteTooltipEl);

    // Hover listener for <mark data-note="...">
    document.addEventListener("mouseover", (e) => {
      if (utils && utils.isEditMode()) {
        hideTooltip();
        return;
      }
      let target = e.target;
      while (target && target !== document.body) {
        if (target.tagName === "MARK" && target.hasAttribute("data-note")) {
          const note = (target.getAttribute("data-note") || "").trim();
          if (note) {
            showTooltip(target, note);
            return;
          }
        }
        target = target.parentElement;
      }
      hideTooltip();
    });

    document.addEventListener("mouseout", (e) => {
      const related = e.relatedTarget;
      if (!related || (related.tagName !== "MARK" && (typeof related.closest !== "function" || !related.closest("mark[data-note]")))) {
        hideTooltip();
      }
    });

    // Listen to selection change with 80ms debounce
    document.addEventListener("selectionchange", () => {
      if (utils.isEditMode()) {
        barEl.style.display = "none";
        closeNotePopover();
        return;
      }

      if (selDebounceTimer) clearTimeout(selDebounceTimer);
      selDebounceTimer = setTimeout(updateCapsulePosition, 80);
    });

    // Hide on scroll
    window.addEventListener("scroll", () => {
      if (barEl) barEl.style.display = "none";
      closeNotePopover();
      hideTooltip();
    }, { passive: true });

    document.addEventListener("mousedown", (e) => {
      const path = e.composedPath ? e.composedPath() : [];
      if (barEl && barEl.style.display !== "none" && !path.includes(barEl) && !path.includes(notePopoverEl)) {
        barEl.style.display = "none";
        closeNotePopover();
      }
    });

    document.addEventListener("keydown", (e) => {
      if (e.key === "Escape") {
        if (barEl && barEl.style.display !== "none") {
          barEl.style.display = "none";
        }
        closeNotePopover();
      }
    });
  }

  function updateL10n() {
    colorDots.forEach(({ dot, item }) => {
      dot.title = t(`高亮（${item.zh}）`, `Highlight (${item.en})`);
    });
    if (clearBtn) clearBtn.title = t("移除高亮", "Remove Highlight");
    if (noteBtn) noteBtn.title = t("批注", "Annotate");
    if (copyBtn) copyBtn.title = t("复制", "Copy");
    if (noteInputEl) noteInputEl.placeholder = t("添加批注笔记...", "Add note...");
    if (noteConfirmBtn) {
      noteConfirmBtn.textContent = t("保存", "Save");
      noteConfirmBtn.title = t("保存笔记 (Enter)", "Save Note (Enter)");
    }
  }

  if (window.__folioL10n && typeof window.__folioL10n.onChange === "function") {
    window.__folioL10n.onChange(updateL10n);
  }

  function openNotePopover() {
    const sel = window.getSelection();
    const markNode = getSelectedMarkNode(sel);

    if (markNode) {
      savedTargetMark = markNode;
      savedRange = null;
      savedText = markNode.textContent || "";
      savedContextBefore = "";
      savedContextAfter = "";
      noteInputEl.value = markNode.getAttribute("data-note") || "";
    } else {
      if (!sel || sel.isCollapsed || sel.rangeCount === 0) return;
      savedTargetMark = null;
      savedRange = sel.getRangeAt(0).cloneRange();
      savedText = sel.toString();
      if (!savedText) return;

      savedContextBefore = "";
      savedContextAfter = "";

      const startNode = savedRange.startContainer;
      if (startNode && startNode.nodeType === Node.TEXT_NODE) {
        const textBefore = startNode.textContent.slice(0, savedRange.startOffset);
        savedContextBefore = textBefore.slice(-24);
      }

      const endNode = savedRange.endContainer;
      if (endNode && endNode.nodeType === Node.TEXT_NODE) {
        const textAfter = endNode.textContent.slice(savedRange.endOffset);
        savedContextAfter = textAfter.slice(0, 24);
      }

      noteInputEl.value = "";
    }

    if (!barEl) return;
    const barRect = barEl.getBoundingClientRect();
    notePopoverEl.style.display = "flex";

    const popoverWidth = notePopoverEl.offsetWidth || 230;
    let left = barRect.left + (barRect.width / 2) - (popoverWidth / 2);
    left = Math.max(8, Math.min(left, window.innerWidth - popoverWidth - 8));

    let top = barRect.bottom + 6;
    if (top + 45 > window.innerHeight && barRect.top > 55) {
      top = barRect.top - 42;
    }

    notePopoverEl.style.left = `${left}px`;
    notePopoverEl.style.top = `${top}px`;

    setTimeout(() => {
      noteInputEl.focus();
      noteInputEl.select();
    }, 20);
  }

  function commitNote() {
    const utils = window.__folioInternal.utils;
    const noteText = noteInputEl ? noteInputEl.value.trim() : "";

    if (savedTargetMark) {
      if (noteText) {
        savedTargetMark.setAttribute("data-note", noteText);
      } else {
        savedTargetMark.removeAttribute("data-note");
      }

      const marks = Array.from(document.querySelectorAll("mark"));
      const markIndex = marks.indexOf(savedTargetMark);
      if (markIndex !== -1 && utils) {
        utils.postToSwift({
          type: "readHighlight",
          action: "updateNote",
          index: markIndex,
          note: noteText
        });
      }
    } else if (savedRange && savedText) {
      const mark = document.createElement("mark");
      mark.style.cssText = "background: rgba(250, 204, 21, 0.35); border-radius: 3px; padding: 0 2px;";
      if (noteText) {
        mark.setAttribute("data-note", noteText);
      }
      try {
        savedRange.surroundContents(mark);
      } catch (e) {
        // Fallback if selection partially crosses tags
      }

      if (utils) {
        utils.postToSwift({
          type: "readHighlight",
          action: "add",
          text: savedText,
          contextBefore: savedContextBefore,
          contextAfter: savedContextAfter,
          color: "rgba(250, 204, 21, 0.35)",
          note: noteText
        });
      }
    }

    closeNotePopover();
    if (barEl) barEl.style.display = "none";
    const sel = window.getSelection();
    if (sel) sel.removeAllRanges();
  }

  function closeNotePopover() {
    if (notePopoverEl) notePopoverEl.style.display = "none";
    savedTargetMark = null;
    savedRange = null;
    savedText = "";
    savedContextBefore = "";
    savedContextAfter = "";
  }

  function showTooltip(markEl, text) {
    if (!noteTooltipEl) return;
    noteTooltipEl.textContent = text;
    noteTooltipEl.style.display = "block";

    const markRect = markEl.getBoundingClientRect();
    const tipWidth = noteTooltipEl.offsetWidth || 160;
    const tipHeight = noteTooltipEl.offsetHeight || 30;

    let left = markRect.left + (markRect.width / 2) - (tipWidth / 2);
    left = Math.max(8, Math.min(left, window.innerWidth - tipWidth - 8));

    let top = markRect.top - tipHeight - 6;
    if (top < 8) {
      top = markRect.bottom + 6;
    }

    noteTooltipEl.style.left = `${left}px`;
    noteTooltipEl.style.top = `${top}px`;
  }

  function hideTooltip() {
    if (noteTooltipEl) noteTooltipEl.style.display = "none";
  }

  function scrollToAnnotation(index) {
    const marks = document.querySelectorAll("mark");
    if (index < 0 || index >= marks.length) return;
    const target = marks[index];
    if (!target) return;

    target.scrollIntoView({ behavior: "smooth", block: "center" });

    if (shadowRoot) {
      const flash = document.createElement("div");
      flash.className = "folio-heading-flash-box";
      flash.style.opacity = "1";
      shadowRoot.appendChild(flash);

      const startTime = performance.now();
      let animId = null;

      function updateFlashPosition() {
        const elapsed = performance.now() - startTime;
        const rect = target.getBoundingClientRect();
        flash.style.left = `${rect.left}px`;
        flash.style.top = `${rect.top}px`;
        flash.style.width = `${rect.width}px`;
        flash.style.height = `${rect.height}px`;

        if (elapsed < 600) {
          animId = requestAnimationFrame(updateFlashPosition);
        }
      }

      updateFlashPosition();

      setTimeout(() => {
        flash.style.opacity = "0";
      }, 550);

      setTimeout(() => {
        if (animId) cancelAnimationFrame(animId);
        flash.remove();
      }, 950);
    }
  }

  function updateCapsulePosition() {
    if (!barEl) return;
    if (notePopoverEl && notePopoverEl.style.display !== "none") {
      return;
    }
    const utils = window.__folioInternal.utils;
    if (utils && utils.isEditMode()) {
      barEl.style.display = "none";
      closeNotePopover();
      return;
    }

    const sel = window.getSelection();
    if (!sel || sel.isCollapsed || sel.rangeCount === 0) {
      barEl.style.display = "none";
      closeNotePopover();
      return;
    }

    // Ensure selection is inside document.body
    if (!document.body || !document.body.contains(sel.anchorNode) || !document.body.contains(sel.focusNode)) {
      barEl.style.display = "none";
      closeNotePopover();
      return;
    }

    const range = sel.getRangeAt(0);
    const rect = range.getBoundingClientRect();
    if (!rect || (rect.width === 0 && rect.height === 0)) {
      barEl.style.display = "none";
      closeNotePopover();
      return;
    }

    // Toggle clear button depending on whether selection is inside <mark>
    const markNode = getSelectedMarkNode(sel);
    if (markNode) {
      clearBtn.style.display = "flex";
      clearDivider.style.display = "block";
    } else {
      clearBtn.style.display = "none";
      clearDivider.style.display = "none";
    }

    barEl.style.display = "flex";
    const barWidth = barEl.offsetWidth || 180;
    const barHeight = barEl.offsetHeight || 32;

    let left = rect.left + (rect.width / 2) - (barWidth / 2);
    left = Math.max(8, Math.min(left, window.innerWidth - barWidth - 8));

    // Vertical positioning with flip rule (identical to selection bar: 8px above or below)
    let top = rect.top - barHeight - 8;
    if (rect.top < 52) {
      top = rect.bottom + 8;
    }

    barEl.style.left = `${left}px`;
    barEl.style.top = `${top}px`;
  }

  window.__folioInternal.reader = {
    init: initReader,
    scrollToAnnotation: scrollToAnnotation
  };
})();
