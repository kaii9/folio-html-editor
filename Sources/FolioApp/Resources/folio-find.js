/**
 * folio-find.js - Zero-mutation In-Page Search Engine
 * Highlights matches inside Shadow DOM without polluting <body> DOM.
 */
(function() {
  "use strict";

  window.__folioInternal = window.__folioInternal || {};

  const supportsCSSHighlights = (typeof CSS !== "undefined" && !!CSS.highlights && typeof Highlight !== "undefined");

  let shadowRoot = null;
  let layerEl = null;
  let matches = [];
  let activeIndex = -1;
  let rafId = null;
  let lastQuery = "";

  function shouldSkipNode(node) {
    let parent = node.parentElement;
    while (parent && parent !== document.body) {
      const tag = parent.tagName ? parent.tagName.toUpperCase() : "";
      if (tag === "SCRIPT" || tag === "STYLE" || tag === "TEMPLATE" || tag === "NOSCRIPT" || parent.id === "__folio_ui_root__") {
        return true;
      }
      parent = parent.parentElement;
    }
    return false;
  }

  function ensureHighlightStyle() {
    if (supportsCSSHighlights && document.head && !document.getElementById("__folio_find_highlight_style__")) {
      const styleEl = document.createElement("style");
      styleEl.id = "__folio_find_highlight_style__";
      styleEl.textContent =
        "::highlight(folio-find) {\n" +
        "  background-color: rgba(255, 214, 10, 0.42);\n" +
        "}\n" +
        "::highlight(folio-find-active) {\n" +
        "  background-color: rgba(255, 149, 0, 0.72);\n" +
        "  color: #1d1d1f;\n" +
        "}";
      document.head.appendChild(styleEl);
    }
  }

  function onScrollOrResize() {
    if (matches.length > 0 && activeIndex >= 0) {
      if (rafId) cancelAnimationFrame(rafId);
      rafId = requestAnimationFrame(function() {
        renderHighlights();
        rafId = null;
      });
    }
  }

  function init(root) {
    shadowRoot = root;

    if (supportsCSSHighlights) {
      ensureHighlightStyle();
      return;
    }

    if (!shadowRoot) return;

    if (!layerEl) {
      layerEl = document.createElement("div");
      layerEl.className = "folio-find-layer";
      shadowRoot.appendChild(layerEl);

      window.addEventListener("scroll", onScrollOrResize, { passive: true });
      window.addEventListener("resize", onScrollOrResize, { passive: true });
    } else if (layerEl.parentNode !== shadowRoot) {
      shadowRoot.appendChild(layerEl);
    }
  }

  function updateActiveHighlight() {
    if (supportsCSSHighlights) {
      if (activeIndex >= 0 && activeIndex < matches.length) {
        const activeHL = new Highlight(matches[activeIndex]);
        activeHL.priority = 10;
        CSS.highlights.set("folio-find-active", activeHL);
      } else {
        CSS.highlights.delete("folio-find-active");
      }
    } else {
      renderHighlights();
    }
  }

  function renderHighlights() {
    if (!layerEl) return;
    layerEl.innerHTML = "";
    if (matches.length === 0) return;

    const frag = document.createDocumentFragment();
    const vh = window.innerHeight;

    for (let i = 0; i < matches.length; i++) {
      const isCurrent = (i === activeIndex);
      const rects = matches[i].getClientRects();
      for (let j = 0; j < rects.length; j++) {
        const rect = rects[j];
        if (rect.bottom >= 0 && rect.top <= vh && rect.width > 0 && rect.height > 0) {
          const rectEl = document.createElement("div");
          rectEl.className = isCurrent ? "folio-find-rect active" : "folio-find-rect";
          rectEl.style.left = `${rect.left}px`;
          rectEl.style.top = `${rect.top}px`;
          rectEl.style.width = `${rect.width}px`;
          rectEl.style.height = `${rect.height}px`;
          frag.appendChild(rectEl);
        }
      }
    }
    layerEl.appendChild(frag);
  }

  function scrollToActive() {
    if (activeIndex < 0 || activeIndex >= matches.length) return;
    const rect = matches[activeIndex].getBoundingClientRect();
    if (rect.top < 64 || rect.bottom > (window.innerHeight - 64)) {
      try {
        window.scrollBy({
          top: rect.top - window.innerHeight * 0.4,
          left: 0,
          behavior: "instant"
        });
      } catch (e) {
        window.scrollBy(0, rect.top - window.innerHeight * 0.4);
      }
    }
  }

  function clear() {
    matches = [];
    activeIndex = -1;
    if (rafId) {
      cancelAnimationFrame(rafId);
      rafId = null;
    }
    if (supportsCSSHighlights) {
      CSS.highlights.delete("folio-find");
      CSS.highlights.delete("folio-find-active");
    }
    if (layerEl) {
      layerEl.innerHTML = "";
    }
    return { total: 0, current: 0 };
  }

  function find(query) {
    const q = (query || "").trim();
    lastQuery = q;
    if (!q) {
      return clear();
    }
    if (!document.body) {
      return clear();
    }

    matches = [];
    activeIndex = -1;

    const lowerQ = q.toLowerCase();
    const walker = document.createTreeWalker(
      document.body,
      NodeFilter.SHOW_TEXT,
      {
        acceptNode: function(node) {
          if (shouldSkipNode(node)) {
            return NodeFilter.FILTER_REJECT;
          }
          return NodeFilter.FILTER_ACCEPT;
        }
      }
    );

    let currentNode = walker.nextNode();
    while (currentNode && matches.length < 2000) {
      const text = currentNode.nodeValue || "";
      const lowerText = text.toLowerCase();
      let pos = 0;
      while ((pos = lowerText.indexOf(lowerQ, pos)) !== -1) {
        try {
          const range = document.createRange();
          range.setStart(currentNode, pos);
          range.setEnd(currentNode, pos + lowerQ.length);
          matches.push(range);
        } catch (e) {}
        if (matches.length >= 2000) break;
        pos += lowerQ.length;
      }
      currentNode = walker.nextNode();
    }

    if (matches.length === 0) {
      if (supportsCSSHighlights) {
        CSS.highlights.delete("folio-find");
        CSS.highlights.delete("folio-find-active");
      }
      if (layerEl) layerEl.innerHTML = "";
      return { total: 0, current: 0 };
    }

    activeIndex = 0;
    if (supportsCSSHighlights) {
      ensureHighlightStyle();
      const allHL = new Highlight(...matches);
      allHL.priority = 1;
      CSS.highlights.set("folio-find", allHL);
    }
    scrollToActive();
    updateActiveHighlight();
    return { total: matches.length, current: 1 };
  }

  function findNext() {
    if (matches.length === 0) {
      return { total: 0, current: 0 };
    }
    activeIndex = (activeIndex + 1) % matches.length;
    scrollToActive();
    updateActiveHighlight();
    return { total: matches.length, current: activeIndex + 1 };
  }

  function findPrev() {
    if (matches.length === 0) {
      return { total: 0, current: 0 };
    }
    activeIndex = (activeIndex - 1 + matches.length) % matches.length;
    scrollToActive();
    updateActiveHighlight();
    return { total: matches.length, current: activeIndex + 1 };
  }

  function replaceCurrent(replacement) {
    const utils = window.__folioInternal.utils;
    if (!utils || !utils.isEditMode()) {
      return { total: matches.length, current: activeIndex >= 0 ? activeIndex + 1 : 0 };
    }
    if (activeIndex < 0 || activeIndex >= matches.length) {
      return { total: matches.length, current: 0 };
    }

    try {
      const range = matches[activeIndex];
      const textNode = document.createTextNode(replacement || "");
      range.deleteContents();
      range.insertNode(textNode);
    } catch (e) {}

    utils.postToSwift({
      type: "contentChanged",
      bodyHTML: utils.getCleanBodyHTML(),
      wordCount: utils.calculateWordCount(document.body ? document.body.innerText : ""),
      isCheckpoint: true
    });

    return find(lastQuery);
  }

  function replaceAll(replacement) {
    const utils = window.__folioInternal.utils;
    if (!utils || !utils.isEditMode()) {
      return { total: matches.length, current: 0, replaced: 0 };
    }
    if (matches.length === 0) {
      return { total: 0, current: 0, replaced: 0 };
    }

    let count = 0;
    for (let i = matches.length - 1; i >= 0; i--) {
      try {
        const range = matches[i];
        range.deleteContents();
        range.insertNode(document.createTextNode(replacement || ""));
        count++;
      } catch (e) {}
    }

    utils.postToSwift({
      type: "contentChanged",
      bodyHTML: utils.getCleanBodyHTML(),
      wordCount: utils.calculateWordCount(document.body ? document.body.innerText : ""),
      isCheckpoint: true
    });

    clear();
    return { total: 0, current: 0, replaced: count };
  }

  window.__folioInternal.finder = {
    init: init,
    find: find,
    findNext: findNext,
    findPrev: findPrev,
    replaceCurrent: replaceCurrent,
    replaceAll: replaceAll,
    clear: clear
  };
})();
