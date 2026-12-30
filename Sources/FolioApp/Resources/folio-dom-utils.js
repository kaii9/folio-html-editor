/**
 * folio-dom-utils.js - DOM Identification, Selection Serialization, Clean Body & Stats
 */
(function() {
  "use strict";

  window.__folioInternal = window.__folioInternal || {};

  const languageListeners = [];

  window.__folioL10n = {
    get lang() {
      return window.__FOLIO_LANG__ || "en";
    },
    set lang(value) {
      window.__FOLIO_LANG__ = value || "en";
    },
    get isChinese() {
      return String(window.__FOLIO_LANG__ || "en").toLowerCase().startsWith("zh");
    },
    t: function(zh, en) {
      return this.isChinese ? zh : en;
    },
    onChange: function(fn) {
      if (typeof fn === "function") {
        languageListeners.push(fn);
      }
    },
    notifyChange: function(lang) {
      if (lang) {
        window.__FOLIO_LANG__ = lang;
      }
      for (let i = 0; i < languageListeners.length; i++) {
        try { languageListeners[i](this.lang); } catch (_) {}
      }
    }
  };

  const SEMANTIC_BLOCKS = new Set([
    "H1", "H2", "H3", "H4", "H5", "H6",
    "P", "UL", "OL", "BLOCKQUOTE", "PRE",
    "TABLE", "DETAILS", "HR", "FIGURE"
  ]);

  // Check if running in Edit mode
  function isEditMode() {
    const meta = document.querySelector('meta[name="folio-mode"]');
    return meta && meta.getAttribute("content") === "edit";
  }

  // Check if target is non-editable (chrome, form control, or not contenteditable in edit mode)
  function isNonEditableTarget(node) {
    if (!node) return true;
    let el = node.nodeType === Node.TEXT_NODE ? node.parentElement : node;
    if (!el) return true;

    if ((el.matches && el.matches("[data-folio-chrome-id]")) || (el.closest && el.closest("[data-folio-chrome-id]"))) {
      return true;
    }

    const tag = el.tagName ? el.tagName.toUpperCase() : "";
    if (tag === "INPUT" || tag === "TEXTAREA" || tag === "SELECT" || tag === "BUTTON") {
      return true;
    }
    if (el.closest && el.closest("input, textarea, select, button")) {
      return true;
    }

    if (isEditMode() && !el.isContentEditable) {
      return true;
    }

    return false;
  }

  // Find nearest editable content block per Section 4.3
  function findClosestBlock(node) {
    if (!node) return null;
    let el = node.nodeType === Node.TEXT_NODE ? node.parentElement : node;

    if (isNonEditableTarget(el)) {
      return null;
    }

    while (el && el !== document.body && el !== document.documentElement) {
      const tag = el.tagName ? el.tagName.toUpperCase() : "";

      // Hard protection: Never match root containers
      if (el === document.body || el.id === "__folio_ui_root__") {
        return null;
      }

      // 1. Direct semantic block
      if (SEMANTIC_BLOCKS.has(tag)) {
        return el;
      }

      // 2. Leaf card container (e.g. .callout, .card, .alert)
      if (el.classList && (
        el.classList.contains("callout") ||
        el.classList.contains("card") ||
        el.classList.contains("alert") ||
        el.classList.contains("note")
      )) {
        return el;
      }

      el = el.parentElement;
    }

    return null;
  }

  // Calculate CJK characters + English words
  function calculateWordCount(text) {
    if (!text) return 0;
    const cjk = (text.match(/[\u4e00-\u9fa5\u3040-\u30ff\uac00-\ud7af]/g) || []).length;
    const nonCjk = text.replace(/[\u4e00-\u9fa5\u3040-\u30ff\uac00-\ud7af]/g, " ");
    const words = (nonCjk.match(/[a-zA-Z0-9_-]+/g) || []).length;
    return cjk + words;
  }

  // Format a single element into a concise breadcrumb segment
  function formatBreadcrumbSegment(el) {
    if (!el || !el.tagName) return "";
    if (el === document.body) return "body";

    let seg = el.tagName.toLowerCase();
    if (el.id && typeof el.id === "string" && !el.id.startsWith("folio-h-")) {
      seg += "#" + el.id;
    } else if (el.classList && el.classList.length > 0) {
      for (let i = 0; i < el.classList.length; i++) {
        const cls = typeof el.classList.item === "function" ? el.classList.item(i) : el.classList[i];
        if (cls && !cls.startsWith("folio-") && !cls.startsWith("__folio")) {
          seg += "." + cls;
          break;
        }
      }
    }

    if (seg.length > 28) {
      seg = seg.slice(0, 27) + "…";
    }
    return seg;
  }

  // Extract element chain and breadcrumb labels from body down to target node
  function extractElementChain(node) {
    const fallbackElements = document.body ? [document.body] : [];
    const fallbackLabels = ["body"];
    if (!node) {
      return { elements: fallbackElements, labels: fallbackLabels };
    }

    const isTextNode = (typeof Node !== "undefined" && node.nodeType === Node.TEXT_NODE) || node.nodeType === 3;
    let el = isTextNode ? node.parentElement : node;

    if (el && el.closest && el.closest("#__folio_ui_root__")) {
      return { elements: fallbackElements, labels: fallbackLabels };
    }

    const elements = [];
    const labels = [];

    while (el && el !== document.documentElement) {
      if (el.id === "__folio_ui_root__") {
        elements.length = 0;
        labels.length = 0;
      } else if (el.tagName) {
        elements.unshift(el);
        labels.unshift(formatBreadcrumbSegment(el));
      }
      if (el === document.body) break;
      el = el.parentElement;
    }

    if (elements.length === 0) {
      return { elements: fallbackElements, labels: fallbackLabels };
    }
    if (document.body && elements[0] !== document.body) {
      return { elements: fallbackElements, labels: fallbackLabels };
    }

    return { elements: elements, labels: labels };
  }

  // Extract breadcrumb path from node up to body
  function extractBreadcrumb(node) {
    return extractElementChain(node).labels;
  }

  // Serialize selection into node index paths for robust undo restoration
  function serializeSelection() {
    const sel = window.getSelection();
    if (!sel || !sel.anchorNode || !document.body) return null;

    function getPath(target) {
      const path = [];
      let curr = target;
      while (curr && curr !== document.body) {
        const parent = curr.parentNode;
        if (!parent) break;
        const idx = Array.prototype.indexOf.call(parent.childNodes, curr);
        path.unshift(idx);
        curr = parent;
      }
      return path;
    }

    return {
      anchorPath: getPath(sel.anchorNode),
      anchorOffset: sel.anchorOffset,
      focusPath: getPath(sel.focusNode),
      focusOffset: sel.focusOffset,
      scrollY: window.scrollY
    };
  }

  // Restore selection from serialized path
  function restoreSelection(saved) {
    if (!saved || !document.body) return;

    window.scrollTo(0, saved.scrollY || 0);

    function resolveNode(path) {
      let curr = document.body;
      for (let i = 0; i < path.length; i++) {
        const idx = path[i];
        if (!curr.childNodes || idx < 0 || idx >= curr.childNodes.length) {
          return curr; // Fallback to last valid node
        }
        curr = curr.childNodes[idx];
      }
      return curr;
    }

    try {
      const anchorNode = resolveNode(saved.anchorPath);
      const focusNode = resolveNode(saved.focusPath);
      if (anchorNode && focusNode) {
        const range = document.createRange();
        const aOffset = Math.min(saved.anchorOffset, (anchorNode.textContent || "").length);
        const fOffset = Math.min(saved.focusOffset, (focusNode.textContent || "").length);
        range.setStart(anchorNode, aOffset);
        range.setEnd(focusNode, fOffset);

        const sel = window.getSelection();
        sel.removeAllRanges();
        sel.addRange(range);
      }
    } catch (e) {
      // Safe fallback: never throw unhandled error on selection restore
    }
  }

  // Hydrate pristine chrome map across WKContentWorld via temporary template store
  function hydratePristineChrome() {
    try {
      const store = document.getElementById("__folio_pristine_chrome_store__");
      if (store) {
        const text = store.textContent || "";
        if (text) {
          const entries = JSON.parse(text);
          if (Array.isArray(entries)) {
            window.__folioPristineChrome = new Map(entries);
          }
        }
        store.remove();
      }
    } catch (e) {
      console.warn("[Folio] Failed to hydrate pristine chrome:", e);
    }
  }

  // Lossless Clean Body HTML serialization
  function getCleanBodyHTML() {
    hydratePristineChrome();
    if (!document.body) return "";

    const clone = document.body.cloneNode(true);

    // Restore pristine chrome if captured
    if (window.__folioPristineChrome instanceof Map) {
      const chromeNodes = Array.from(clone.querySelectorAll("[data-folio-chrome-id]")).reverse();
      chromeNodes.forEach((el) => {
        const id = el.getAttribute("data-folio-chrome-id");
        if (id && window.__folioPristineChrome.has(id)) {
          const tpl = document.createElement("template");
          tpl.innerHTML = window.__folioPristineChrome.get(id);
          el.replaceWith(tpl.content);
        }
      });
    }

    // Remove any residual internal scripts
    const internalScripts = clone.querySelectorAll('script[data-folio-internal="true"]');
    internalScripts.forEach((s) => s.remove());

    // 1. Synchronize live checkbox .checked state to the HTML 'checked' attribute
    const origCheckboxes = document.body.querySelectorAll('input[type="checkbox"]');
    const cloneCheckboxes = clone.querySelectorAll('input[type="checkbox"]');
    for (let i = 0; i < origCheckboxes.length && i < cloneCheckboxes.length; i++) {
      if (origCheckboxes[i].checked) {
        cloneCheckboxes[i].setAttribute("checked", "");
      } else {
        cloneCheckboxes[i].removeAttribute("checked");
      }
    }

    // 2. Remove editor-added attributes and temporary classes
    const allElements = [clone, ...Array.from(clone.querySelectorAll("*"))];
    allElements.forEach((el) => {
      el.removeAttribute("contenteditable");

      const attrsToRemove = [];
      for (let j = 0; j < el.attributes.length; j++) {
        const attrName = el.attributes[j].name;
        if ((attrName.startsWith("data-folio-") && attrName !== "data-folio-script-id") || attrName.startsWith("__folio-")) {
          attrsToRemove.push(attrName);
        }
      }
      attrsToRemove.forEach((a) => el.removeAttribute(a));
    });

    // 3. Remove stray UI host if accidentally cloned
    const strayUI = clone.querySelector("#__folio_ui_root__");
    if (strayUI) strayUI.remove();

    return clone.innerHTML;
  }

  function isMacPlatform() {
    if (typeof window.__FOLIO_PLATFORM__ === "string") {
      return window.__FOLIO_PLATFORM__ === "macos";
    }
    return /Mac|iPhone|iPad|iPod/i.test(navigator.platform || "");
  }

  function isPrimaryModifier(e) {
    if (!e) return false;
    return isMacPlatform() ? !!(e.metaKey && !e.ctrlKey) : !!(e.ctrlKey && !e.metaKey);
  }

  function postToHost(payload) {
    try {
      if (typeof window.__FOLIO_POST_HOST__ === "function") {
        window.__FOLIO_POST_HOST__(payload);
      } else if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.folioBridge) {
        window.webkit.messageHandlers.folioBridge.postMessage(payload);
      } else if (window.chrome && window.chrome.webview && typeof window.chrome.webview.postMessage === "function") {
        window.chrome.webview.postMessage(payload);
      }
    } catch (e) {
      console.warn("[Folio] Failed to post message:", e);
    }
  }

  hydratePristineChrome();

  window.__folioInternal.utils = {
    isEditMode: isEditMode,
    isNonEditableTarget: isNonEditableTarget,
    findClosestBlock: findClosestBlock,
    calculateWordCount: calculateWordCount,
    formatBreadcrumbSegment: formatBreadcrumbSegment,
    extractElementChain: extractElementChain,
    extractBreadcrumb: extractBreadcrumb,
    serializeSelection: serializeSelection,
    restoreSelection: restoreSelection,
    getCleanBodyHTML: getCleanBodyHTML,
    hydratePristineChrome: hydratePristineChrome,
    isMacPlatform: isMacPlatform,
    isPrimaryModifier: isPrimaryModifier,
    postToHost: postToHost,
    postToSwift: postToHost
  };
})();
