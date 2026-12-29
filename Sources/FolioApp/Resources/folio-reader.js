/**
 * folio-reader.js - Read Mode Text Highlighting Capsule & Quick Actions
 */
(function() {
  "use strict";

  window.__folioInternal = window.__folioInternal || {};

  const HIGHLIGHT_COLORS = [
    { label: "暖黄", color: "rgba(250, 204, 21, 0.35)" },
    { label: "青绿", color: "rgba(74, 222, 128, 0.28)" },
    { label: "晴蓝", color: "rgba(96, 165, 250, 0.28)" },
    { label: "粉红", color: "rgba(244, 114, 182, 0.28)" }
  ];

  let barEl = null;
  let clearBtn = null;
  let clearDivider = null;
  let selDebounceTimer = null;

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
      dot.title = `高亮（${item.label}）`;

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
    clearBtn.title = "移除高亮";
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
    });

    barEl.appendChild(clearBtn);

    // Main divider before copy
    const mainDivider = document.createElement("div");
    mainDivider.className = "folio-divider";
    barEl.appendChild(mainDivider);

    // 3. Copy button
    const copyBtn = document.createElement("button");
    copyBtn.className = "folio-btn";
    copyBtn.title = "复制";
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
    });

    barEl.appendChild(copyBtn);

    shadow.appendChild(barEl);

    // Listen to selection change with 80ms debounce
    document.addEventListener("selectionchange", () => {
      if (utils.isEditMode()) {
        barEl.style.display = "none";
        return;
      }

      if (selDebounceTimer) clearTimeout(selDebounceTimer);
      selDebounceTimer = setTimeout(updateCapsulePosition, 80);
    });

    // Hide on scroll
    window.addEventListener("scroll", () => {
      if (barEl) barEl.style.display = "none";
    }, { passive: true });

    document.addEventListener("mousedown", (e) => {
      const path = e.composedPath ? e.composedPath() : [];
      if (barEl && barEl.style.display !== "none" && !path.includes(barEl)) {
        barEl.style.display = "none";
      }
    });

    document.addEventListener("keydown", (e) => {
      if (e.key === "Escape" && barEl && barEl.style.display !== "none") {
        barEl.style.display = "none";
      }
    });
  }

  function updateCapsulePosition() {
    if (!barEl) return;
    const utils = window.__folioInternal.utils;
    if (utils && utils.isEditMode()) {
      barEl.style.display = "none";
      return;
    }

    const sel = window.getSelection();
    if (!sel || sel.isCollapsed || sel.rangeCount === 0) {
      barEl.style.display = "none";
      return;
    }

    // Ensure selection is inside document.body
    if (!document.body || !document.body.contains(sel.anchorNode) || !document.body.contains(sel.focusNode)) {
      barEl.style.display = "none";
      return;
    }

    const range = sel.getRangeAt(0);
    const rect = range.getBoundingClientRect();
    if (!rect || (rect.width === 0 && rect.height === 0)) {
      barEl.style.display = "none";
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
    init: initReader
  };
})();
