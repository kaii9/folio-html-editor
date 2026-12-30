/**
 * editor-runtime.js - Folio Editor Master Runtime Assembler
 * Mounts Shadow DOM, Injects Overlay CSS, Initializes Modules & Exposes __folioAPI
 */
(function() {
  "use strict";

  if (window.__folioMasterInitialized) return;
  window.__folioMasterInitialized = true;

  const internal = window.__folioInternal || {};
  const utils = internal.utils;

  function t(zh, en) {
    return window.__folioL10n ? window.__folioL10n.t(zh, en) : en;
  }

  let shadowRoot = null;
  let activeEditableRoot = null;
  let manualBreadcrumbPinned = false;
  let pinnedSelectionKey = null;

  function getCurrentSelectionKey() {
    const sel = window.getSelection();
    if (!sel || !sel.anchorNode) return null;
    return {
      anchorNode: sel.anchorNode,
      anchorOffset: sel.anchorOffset,
      focusNode: sel.focusNode,
      focusOffset: sel.focusOffset
    };
  }

  function isSameSelectionKey(a, b) {
    if (!a && !b) return true;
    if (!a || !b) return false;
    return a.anchorNode === b.anchorNode &&
      a.anchorOffset === b.anchorOffset &&
      a.focusNode === b.focusNode &&
      a.focusOffset === b.focusOffset;
  }

  function applyEditableRoot() {
    if (!utils.isEditMode() || !document.body) return;

    const mainEl = document.querySelector("main");
    const hasChromeOutsideMain = !!(mainEl && Array.from(document.querySelectorAll("[data-folio-chrome-id], aside, nav, header")).some((el) => !mainEl.contains(el) && !el.contains(mainEl)));

    if (mainEl && hasChromeOutsideMain) {
      document.body.removeAttribute("contenteditable");
      document.body.removeAttribute("data-folio-ce");

      mainEl.contentEditable = "true";
      mainEl.setAttribute("data-folio-ce", "true");

      const controls = mainEl.querySelectorAll("button, input, select, textarea, summary");
      controls.forEach((ctrl) => {
        ctrl.contentEditable = "false";
        ctrl.setAttribute("data-folio-noneditable", "true");
      });

      activeEditableRoot = mainEl;
    } else {
      document.body.contentEditable = "true";
      document.body.setAttribute("data-folio-ce", "true");

      const controls = document.querySelectorAll("button, input, select, textarea, summary, aside, nav, [data-folio-chrome-id]");
      controls.forEach((ctrl) => {
        ctrl.contentEditable = "false";
        ctrl.setAttribute("data-folio-noneditable", "true");
      });

      activeEditableRoot = document.body;
    }
  }

  function setupScrollPerformanceHints() {
    if (!document.getElementById("__folio_perf_style__")) {
      const styleEl = document.createElement("style");
      styleEl.id = "__folio_perf_style__";
      styleEl.textContent = "figure, .video-embed {\n  content-visibility: auto;\n  contain-intrinsic-size: auto 360px;\n}\n";
      const target = document.head || document.documentElement;
      if (target) {
        target.appendChild(styleEl);
      }
    }
    if (!utils.isEditMode() && document.body) {
      const images = document.body.querySelectorAll("img");
      for (let i = 0; i < images.length; i++) {
        const img = images[i];
        if (!img.getAttribute("decoding")) {
          img.decoding = "async";
        }
      }
    }
  }

  function initFolio() {
    const isEdit = utils.isEditMode();
    setupScrollPerformanceHints();

    // 1. Mount isolated Shadow DOM container on documentElement (NEVER inside body)
    let host = document.getElementById("__folio_ui_root__");
    if (!host) {
      host = document.createElement("div");
      host.id = "__folio_ui_root__";
      host.style.cssText = "position: absolute; top: 0; left: 0; width: 0; height: 0; z-index: 2147483647; pointer-events: none;";
      document.documentElement.appendChild(host);
    }

    try {
      shadowRoot = host.attachShadow({ mode: "open" });
    } catch (e) {
      shadowRoot = host.shadowRoot;
    }

    // 2. Inject editor-overlay.css into Shadow DOM
    if (window.__FOLIO_OVERLAY_CSS__) {
      const styleEl = document.createElement("style");
      styleEl.textContent = window.__FOLIO_OVERLAY_CSS__;
      shadowRoot.appendChild(styleEl);
    }

    // Synchronize system theme into Shadow host attribute
    if (window.__FOLIO_THEME__) {
      host.setAttribute("data-folio-theme", window.__FOLIO_THEME__);
    }

    // Initialize in-page finder (active in both Read and Edit modes)
    if (internal.finder) internal.finder.init(shadowRoot);

    // Initialize lightbox module (available in both Read and Edit modes)
    if (internal.lightbox) internal.lightbox.init(shadowRoot);

    // Initialize design canvas overlay (available in both Read and Edit modes)
    if (internal.designOverlay && typeof internal.designOverlay.init === "function") {
      internal.designOverlay.init(shadowRoot, flashTargetElement);
    }

    // Initialize reader capsule bar if in Read mode
    if (!isEdit && internal.reader) {
      internal.reader.init(shadowRoot);
    }

    // Initialize reading progress bar & double-click to edit if in Read mode
    if (!isEdit) {
      setupReadingProgress(shadowRoot);
      setupDoubleClickToEdit();
    }

    // 3. Configure body for editing if in Edit Mode
    if (isEdit && document.body) {
      applyEditableRoot();

      // Initialize UI Modules inside Shadow DOM
      if (internal.selectionBar) internal.selectionBar.init(shadowRoot);
      if (internal.blockHandles) internal.blockHandles.init(shadowRoot);
      if (internal.slashMenu) internal.slashMenu.init(shadowRoot);
      if (internal.tableEditor) internal.tableEditor.init(shadowRoot);
      if (internal.imageEditor) internal.imageEditor.init(shadowRoot);
      if (internal.keyboard) internal.keyboard.init();
    }

    // 4. Input & Selection Listeners
    setupInspectSourceHandler();
    setupInputAndSelectionListeners();
    setupLinkClickHandler();
    setupOutlineScrollSpy();

    // Read-mode click handler for element selection & split-screen source syncing
    document.addEventListener("click", (e) => {
      if (utils.isEditMode()) return;
      if (e.target && e.target.id === "__folio_ui_root__") return;
      if (e.composedPath && e.composedPath().some((n) => n && n.id === "__folio_ui_root__")) return;

      const link = e.target && e.target.closest ? e.target.closest("a[href]") : null;
      if (link) return;

      let node = e.target;
      if (node && node.nodeType === Node.TEXT_NODE) node = node.parentElement;
      if (!node || node === document.body || !document.body || !document.body.contains(node)) return;

      manualBreadcrumbPinned = false;
      pinnedSelectionKey = null;

      let breadcrumb = utils.extractBreadcrumb(node);
      let activeBreadcrumbIndex = Math.max(0, breadcrumb.length - 1);
      if (internal.designOverlay && typeof internal.designOverlay.selectNode === "function") {
        const selInfo = internal.designOverlay.selectNode(node);
        if (selInfo && Array.isArray(selInfo.labels)) {
          breadcrumb = selInfo.labels;
          activeBreadcrumbIndex = typeof selInfo.activeIndex === "number"
            ? selInfo.activeIndex
            : Math.max(0, breadcrumb.length - 1);
        }
      }

      const inlineStyle = {};
      if (node.style) {
        for (let i = 0; i < node.style.length; i++) {
          const prop = node.style[i];
          inlineStyle[prop] = node.style.getPropertyValue(prop);
        }
      }

      utils.postToSwift({
        type: "elementSelected",
        tag: node.tagName ? node.tagName.toLowerCase() : "p",
        elementId: node.id || "",
        classes: Array.from(node.classList || []),
        inlineStyle: inlineStyle,
        breadcrumb: breadcrumb,
        activeBreadcrumbIndex: activeBreadcrumbIndex,
        textSnippet: (node.innerText || node.textContent || "").trim().slice(0, 32)
      });
    });

    // 5. Initial Outline and Stats report (non-mutating, avoids falsely marking document dirty on open)
    reportOutline();
    const initialWords = document.body ? utils.calculateWordCount(document.body.innerText) : 0;
    utils.postToSwift({
      type: "initialStats",
      wordCount: initialWords
    });

    if (window.__FOLIO_READING_APPEARANCE__) {
      window.__folioAPI.setReadingAppearance(window.__FOLIO_READING_APPEARANCE__);
    }

    // 6. Notify Swift that editor is ready
    utils.postToSwift({ type: "ready" });
  }

  // MARK: - Input & Selection Listeners
  let inputDebounceTimer = null;
  function setupInputAndSelectionListeners() {
    // 350ms Debounced input reporting (isCheckpoint: true ensures UndoManager records checkpoints)
    document.addEventListener("input", (e) => {
      if (!utils.isEditMode()) return;
      if (utils.isNonEditableTarget && utils.isNonEditableTarget(e.target)) return;
      if (internal.keyboard && internal.keyboard.isComposing()) return;

      if (inputDebounceTimer) clearTimeout(inputDebounceTimer);
      inputDebounceTimer = setTimeout(() => {
        reportContentAndStats(true);
        reportOutline();
      }, 350);
    });

    // Selection & Element reporting
    document.addEventListener("selectionchange", reportSelectionAndElement);
    document.addEventListener("click", (e) => {
      if (e.target && e.target.id === "__folio_ui_root__") return;
      if (e.composedPath && e.composedPath().some((n) => n && n.id === "__folio_ui_root__")) return;
      if (isSplitMode && utils.isPrimaryModifier(e)) return;
      manualBreadcrumbPinned = false;
      pinnedSelectionKey = null;
      reportSelectionAndElement();
    });
  }

  // MARK: - Link Click Handling
  function setupLinkClickHandler() {
    let downX = 0;
    let downY = 0;

    function scrollToAnchor(rawHref) {
      try {
        const id = decodeURIComponent(rawHref.slice(1));
        const target = document.getElementById(id) || (document.getElementsByName && document.getElementsByName(id)[0]);
        if (target) {
          target.scrollIntoView({ behavior: "smooth", block: "start" });
        }
      } catch (err) {
        const rawId = rawHref.slice(1);
        const target = document.getElementById(rawId) || (document.getElementsByName && document.getElementsByName(rawId)[0]);
        if (target) {
          target.scrollIntoView({ behavior: "smooth", block: "start" });
        }
      }
    }

    document.addEventListener("mousedown", (e) => {
      downX = e.clientX;
      downY = e.clientY;
    }, true);

    document.addEventListener("click", (e) => {
      // 1. 若事件来源于 #__folio_ui_root__，直接返回
      if (e.target && e.target.id === "__folio_ui_root__") return;
      if (e.composedPath && e.composedPath().some((n) => n && n.id === "__folio_ui_root__")) return;

      // 2. 查找最近超链接
      const link = e.target && e.target.closest ? e.target.closest("a[href]") : null;
      if (!link) return;
      const rawHref = link.getAttribute("href");
      if (!rawHref || !rawHref.trim()) return;

      // 图片包裹链接拦截（解决阅读与编辑模式点击 <a><img/></a> 强跳浏览器）
      const img = (e.target && e.target.tagName === "IMG") ? e.target : (e.target && e.target.closest ? e.target.closest("img") : null);
      if (img) {
        if (utils.isEditMode()) {
          e.preventDefault();
          return;
        } else {
          const isImageLink = /\.(png|jpe?g|gif|webp|svg|avif|bmp)(\?|#|$)/i.test(rawHref) ||
            rawHref.startsWith("data:image/") ||
            rawHref.trim() === (img.getAttribute("src") || "").trim() ||
            (link.href && img.src && link.href === img.src);

          if (isImageLink) {
            e.preventDefault();
            e.stopPropagation();
            if (internal.lightbox && internal.lightbox.open) {
              internal.lightbox.open(img);
            }
            return;
          }
        }
      }

      // 页面内目录锚点链接（rawHref.startsWith("#")）
      if (rawHref.startsWith("#")) {
        const isChromeLink = !!(link.closest && link.closest("[data-folio-chrome-id], aside, nav"));
        if (isChromeLink) {
          pushNavHistory();
          e.preventDefault();
          scrollToAnchor(rawHref);
          return;
        }
      }

      // 3. 仅在 Visual 编辑模式（utils.isEditMode() 为 true）时应用编辑保护
      if (utils.isEditMode()) {
        if (e.altKey) return;
        if (Math.hypot(e.clientX - downX, e.clientY - downY) >= 4) return;
        const sel = window.getSelection();
        if (sel && !sel.isCollapsed) return;
      }

      // 4. 其余情况（Visual 模式下普通单击，或 Preview 模式下任意单击）
      e.preventDefault();
      e.stopPropagation();

      if (rawHref.startsWith("#")) {
        pushNavHistory();
        scrollToAnchor(rawHref);
      } else {
        utils.postToSwift({ type: "linkClicked", href: rawHref, isExternal: true });
      }
    }, true);
  }

  // MARK: - Navigation History Stack
  const NAV_STACK_LIMIT = 50;
  const navBackStack = [];
  const navForwardStack = [];

  function pushNavHistory() {
    const currentY = Math.round(window.scrollY);
    if (navBackStack.length > 0) {
      const topY = navBackStack[navBackStack.length - 1];
      if (Math.abs(currentY - topY) < 20) {
        return;
      }
    }
    navBackStack.push(currentY);
    if (navBackStack.length > NAV_STACK_LIMIT) {
      navBackStack.shift();
    }
    navForwardStack.length = 0;
  }

  // MARK: - Outline Scroll Spy
  let lastActiveHeadingId = null;
  let scrollSpyDebounceTimer = null;
  let outlineObserver = null;
  const visibleHeadings = new Set();

  function updateActiveHeadingFromVisible() {
    const headings = document.querySelectorAll("h1, h2, h3, h4");
    if (!headings || headings.length === 0) return;

    let activeHeading = null;
    for (let i = 0; i < headings.length; i++) {
      if (visibleHeadings.has(headings[i])) {
        activeHeading = headings[i];
        break;
      }
    }

    if (!activeHeading && visibleHeadings.size === 0 && window.scrollY <= 100 && headings.length > 0) {
      activeHeading = headings[0];
    }

    if (activeHeading) {
      const id = activeHeading.getAttribute("id") || activeHeading.id;
      if (id && id !== lastActiveHeadingId) {
        lastActiveHeadingId = id;
        utils.postToSwift({ type: "activeHeadingChanged", id: id });
      }
    }
  }

  function refreshOutlineScrollSpy() {
    if (typeof IntersectionObserver === "undefined") {
      return;
    }

    if (!outlineObserver) {
      outlineObserver = new IntersectionObserver((entries) => {
        entries.forEach((entry) => {
          if (entry.isIntersecting) {
            visibleHeadings.add(entry.target);
          } else {
            visibleHeadings.delete(entry.target);
          }
        });
        updateActiveHeadingFromVisible();
      }, {
        rootMargin: "-10% 0px -75% 0px",
        threshold: 0
      });
    } else {
      outlineObserver.disconnect();
      visibleHeadings.clear();
    }

    const headings = document.querySelectorAll("h1, h2, h3, h4");
    headings.forEach((h) => {
      outlineObserver.observe(h);
    });
  }

  function setupOutlineScrollSpy() {
    if (typeof IntersectionObserver !== "undefined") {
      refreshOutlineScrollSpy();
      return;
    }

    function checkActiveHeading() {
      const headings = document.querySelectorAll("h1, h2, h3, h4");
      if (!headings || headings.length === 0) return;

      let activeHeading = null;
      for (let i = 0; i < headings.length; i++) {
        const h = headings[i];
        const rect = h.getBoundingClientRect();
        if (rect.top <= 120) {
          activeHeading = h;
        }
      }

      // 若都在 120px 下方则选第一个
      if (!activeHeading && headings.length > 0) {
        activeHeading = headings[0];
      }

      if (activeHeading) {
        let id = activeHeading.getAttribute("id") || activeHeading.id;
        if (id && id !== lastActiveHeadingId) {
          lastActiveHeadingId = id;
          utils.postToSwift({ type: "activeHeadingChanged", id: id });
        }
      }
    }

    window.addEventListener("scroll", () => {
      if (scrollSpyDebounceTimer) clearTimeout(scrollSpyDebounceTimer);
      scrollSpyDebounceTimer = setTimeout(checkActiveHeading, 120);
    }, { passive: true });

    // 初始加载后执行一次
    setTimeout(checkActiveHeading, 60);
  }

  let selReportTimer = null;
  function reportSelectionAndElement() {
    if (!utils.isEditMode()) return;
    if (internal.keyboard && internal.keyboard.isComposing()) return;

    const currentKeyBeforeTimer = getCurrentSelectionKey();
    if (manualBreadcrumbPinned) {
      if (isSameSelectionKey(currentKeyBeforeTimer, pinnedSelectionKey)) {
        return;
      }
      manualBreadcrumbPinned = false;
      pinnedSelectionKey = null;
    }

    if (selReportTimer) clearTimeout(selReportTimer);
    selReportTimer = setTimeout(() => {
      selReportTimer = null;
      const currentKey = getCurrentSelectionKey();
      if (manualBreadcrumbPinned) {
        if (isSameSelectionKey(currentKey, pinnedSelectionKey)) {
          return;
        }
        manualBreadcrumbPinned = false;
        pinnedSelectionKey = null;
      }

      const sel = window.getSelection();
      if (!sel || !sel.anchorNode) return;

      let node = sel.anchorNode;
      if (node.nodeType === Node.TEXT_NODE) node = node.parentElement;
      if (!node) return;

      let breadcrumb = utils.extractBreadcrumb(node);
      let activeBreadcrumbIndex = Math.max(0, breadcrumb.length - 1);
      if (internal.designOverlay && typeof internal.designOverlay.selectNode === "function") {
        const selInfo = internal.designOverlay.selectNode(node);
        if (selInfo && Array.isArray(selInfo.labels)) {
          breadcrumb = selInfo.labels;
          activeBreadcrumbIndex = typeof selInfo.activeIndex === "number"
            ? selInfo.activeIndex
            : Math.max(0, breadcrumb.length - 1);
        }
      }

      const formats = [];
      if (document.queryCommandState("bold")) formats.push("bold");
      if (document.queryCommandState("italic")) formats.push("italic");
      if (document.queryCommandState("underline")) formats.push("underline");
      if (document.queryCommandState("strikeThrough")) formats.push("strikeThrough");

      let inTable = false;
      let linkHref = null;
      let curr = node;
      while (curr && curr !== document.body) {
        if (curr.tagName === "TABLE" || curr.tagName === "TD" || curr.tagName === "TH") inTable = true;
        if (curr.tagName === "A" && !linkHref) linkHref = curr.getAttribute("href");
        curr = curr.parentElement;
      }

      utils.postToSwift({
        type: "selectionChanged",
        formats: formats,
        inTable: inTable,
        breadcrumb: breadcrumb,
        activeBreadcrumbIndex: activeBreadcrumbIndex,
        linkHref: linkHref
      });

      if (node && node !== document.body) {
        const inlineStyle = {};
        if (node.style) {
          for (let i = 0; i < node.style.length; i++) {
            const prop = node.style[i];
            inlineStyle[prop] = node.style.getPropertyValue(prop);
          }
        }
        utils.postToSwift({
          type: "elementSelected",
          tag: node.tagName ? node.tagName.toLowerCase() : "p",
          elementId: node.id || "",
          classes: Array.from(node.classList || []),
          inlineStyle: inlineStyle,
          breadcrumb: breadcrumb,
          activeBreadcrumbIndex: activeBreadcrumbIndex,
          textSnippet: (node.innerText || node.textContent || "").trim().slice(0, 32)
        });
      }
    }, 50);
  }

  // Outline extraction & reporting
  let lastOutlineJson = "";
  function reportOutline() {
    const headings = document.querySelectorAll("h1, h2, h3, h4");
    const items = [];
    let idx = 0;

    headings.forEach((h) => {
      const level = parseInt(h.tagName.substring(1), 10) || 1;
      let id = h.getAttribute("id");
      if (!id) {
        id = "folio-h-" + idx;
        h.setAttribute("id", id);
      }
      items.push({
        id: id,
        level: level,
        text: (h.innerText || "").trim()
      });
      idx++;
    });

    const json = JSON.stringify(items);
    if (json !== lastOutlineJson) {
      lastOutlineJson = json;
      utils.postToSwift({
        type: "outlineChanged",
        items: items
      });
      refreshOutlineScrollSpy();
    }
  }

  function reportContentAndStats(isCheckpoint) {
    if (!document.body) return;
    const wordCount = utils.calculateWordCount(document.body.innerText);
    utils.postToSwift({
      type: "contentChanged",
      bodyHTML: utils.getCleanBodyHTML(),
      wordCount: wordCount,
      isCheckpoint: isCheckpoint
    });
  }

  // MARK: - Split Mode Cmd+Click Source Inspection
  let isSplitMode = false;
  let isMetaKeyPressed = false;
  let lastHoveredPoint = null;
  let inspectBoxEl = null;
  let inspectBadgeEl = null;

  function ensureInspectElements() {
    if (!shadowRoot) return;
    if (!inspectBoxEl) {
      inspectBoxEl = document.createElement("div");
      inspectBoxEl.className = "folio-inspect-box";
      inspectBoxEl.style.display = "none";
      shadowRoot.appendChild(inspectBoxEl);
    }
    if (!inspectBadgeEl) {
      inspectBadgeEl = document.createElement("div");
      inspectBadgeEl.className = "folio-inspect-badge";
      inspectBadgeEl.style.display = "none";
      shadowRoot.appendChild(inspectBadgeEl);
    }
  }

  function hideInspectOverlay() {
    if (inspectBoxEl) inspectBoxEl.style.display = "none";
    if (inspectBadgeEl) inspectBadgeEl.style.display = "none";
  }

  function updateInspectOverlay(node) {
    if (!node || !node.getBoundingClientRect) {
      hideInspectOverlay();
      return;
    }
    ensureInspectElements();
    if (!inspectBoxEl || !inspectBadgeEl) return;

    const rect = node.getBoundingClientRect();
    if (rect.width === 0 && rect.height === 0) {
      hideInspectOverlay();
      return;
    }

    inspectBoxEl.style.display = "block";
    inspectBoxEl.style.left = Math.max(0, rect.left - 2) + "px";
    inspectBoxEl.style.top = Math.max(0, rect.top - 2) + "px";
    inspectBoxEl.style.width = (rect.width + 4) + "px";
    inspectBoxEl.style.height = (rect.height + 4) + "px";
    inspectBoxEl.style.opacity = "1";

    const tag = node.tagName ? node.tagName.toLowerCase() : "element";
    let label = t("⌘ 定位 <", "⌘ Inspect <") + tag;
    if (node.id) {
      label += "#" + node.id;
    } else if (node.classList && node.classList.length > 0) {
      const firstFewClasses = Array.from(node.classList).slice(0, 2).join(".");
      if (firstFewClasses) {
        label += "." + firstFewClasses;
      }
    }
    label += ">";

    inspectBadgeEl.textContent = label;
    inspectBadgeEl.style.display = "block";

    let badgeTop = rect.top - 24;
    if (badgeTop < 4) {
      badgeTop = rect.bottom + 4;
    }
    inspectBadgeEl.style.left = Math.max(4, rect.left) + "px";
    inspectBadgeEl.style.top = badgeTop + "px";
  }

  function flashInspectBox(node) {
    updateInspectOverlay(node);
    if (inspectBoxEl) {
      inspectBoxEl.style.background = "rgba(0, 122, 255, 0.35)";
      setTimeout(() => {
        if (inspectBoxEl) {
          inspectBoxEl.style.background = "rgba(0, 122, 255, 0.10)";
          if (!isMetaKeyPressed) {
            hideInspectOverlay();
          }
        }
      }, 240);
    }
  }

  function resolveInspectTarget(rawTarget) {
    if (!rawTarget) return null;
    let el = rawTarget;
    if (el.nodeType === Node.TEXT_NODE) {
      el = el.parentElement;
    }
    if (!el || el.nodeType !== Node.ELEMENT_NODE) return null;

    if (el.id === "__folio_ui_root__") return null;
    if (el.closest && el.closest("#__folio_ui_root__")) return null;

    if (el === document.body || el === document.documentElement) return null;
    if (document.body && !document.body.contains(el)) return null;

    if (el.closest) {
      const parentInteractive = el.closest("a, button, summary");
      if (parentInteractive && parentInteractive !== document.body) {
        return parentInteractive;
      }
    }

    return el;
  }

  function buildInspectPayload(node) {
    if (!node) return null;
    const tag = node.tagName ? node.tagName.toLowerCase() : "p";
    const elementId = node.id || "";
    const classes = Array.from(node.classList || []);
    const href = node.getAttribute ? (node.getAttribute("href") || "") : "";

    const inlineStyle = {};
    if (node.style) {
      for (let i = 0; i < node.style.length; i++) {
        const prop = node.style[i];
        inlineStyle[prop] = node.style.getPropertyValue(prop);
      }
    }

    const textSnippet = (node.innerText || node.textContent || "").trim().slice(0, 40);

    let outerHTMLSnippet = "";
    const rawOuter = node.outerHTML || "";
    if (rawOuter.length > 0 && rawOuter.length <= 600) {
      try {
        const clone = node.cloneNode(true);
        const allElements = [clone, ...Array.from(clone.querySelectorAll("*"))];
        allElements.forEach((el) => {
          el.removeAttribute("contenteditable");
          const attrsToRemove = [];
          for (let j = 0; j < el.attributes.length; j++) {
            const attrName = el.attributes[j].name;
            if (attrName.startsWith("data-folio-") || attrName.startsWith("__folio-")) {
              attrsToRemove.push(attrName);
            }
          }
          attrsToRemove.forEach((a) => el.removeAttribute(a));
        });
        const strayUI = clone.querySelector("#__folio_ui_root__");
        if (strayUI) strayUI.remove();
        outerHTMLSnippet = clone.outerHTML || "";
      } catch (err) {
        outerHTMLSnippet = "";
      }
    }

    return {
      tag: tag,
      elementId: elementId,
      classes: classes,
      href: href,
      inlineStyle: inlineStyle,
      textSnippet: textSnippet,
      outerHTMLSnippet: outerHTMLSnippet
    };
  }

  function syncMetaInspectState(nextPressed) {
    isMetaKeyPressed = !!nextPressed;
    if (internal.designOverlay && typeof internal.designOverlay.setMetaInspecting === "function") {
      internal.designOverlay.setMetaInspecting(isSplitMode && isMetaKeyPressed);
    }
  }

  function setupInspectSourceHandler() {
    const primaryModifierKey = utils.isMacPlatform() ? "Meta" : "Control";

    window.addEventListener("mousedown", (e) => {
      if (!isSplitMode) return;
      if (!utils.isPrimaryModifier(e) || e.button !== 0) return;
      if (e.target && e.target.id === "__folio_ui_root__") return;
      if (e.composedPath && e.composedPath().some((n) => n && n.id === "__folio_ui_root__")) return;

      e.preventDefault();
      e.stopPropagation();
      e.stopImmediatePropagation();
    }, true);

    window.addEventListener("click", (e) => {
      if (!isSplitMode) return;
      if (!utils.isPrimaryModifier(e) || e.button !== 0) return;
      if (e.target && e.target.id === "__folio_ui_root__") return;
      if (e.composedPath && e.composedPath().some((n) => n && n.id === "__folio_ui_root__")) return;

      e.preventDefault();
      e.stopPropagation();
      e.stopImmediatePropagation();

      const node = resolveInspectTarget(e.target);
      if (!node) return;

      flashInspectBox(node);
      const payload = buildInspectPayload(node);
      if (payload) {
        utils.postToSwift(Object.assign({ type: "inspectSource" }, payload));
      }
    }, true);

    window.addEventListener("mousemove", (e) => {
      lastHoveredPoint = { x: e.clientX, y: e.clientY };
      const primaryPressed = utils.isPrimaryModifier(e);
      if (isSplitMode) {
        if (primaryPressed !== isMetaKeyPressed) {
          syncMetaInspectState(primaryPressed);
        }
      }
      if (isSplitMode && (primaryPressed || isMetaKeyPressed)) {
        const node = resolveInspectTarget(e.target);
        if (node) {
          updateInspectOverlay(node);
        } else {
          hideInspectOverlay();
        }
      } else {
        hideInspectOverlay();
      }
    }, true);

    window.addEventListener("keydown", (e) => {
      if (e.key === primaryModifierKey) {
        syncMetaInspectState(true);
        if (isSplitMode && lastHoveredPoint) {
          const hoveredEl = document.elementFromPoint(lastHoveredPoint.x, lastHoveredPoint.y);
          const node = resolveInspectTarget(hoveredEl);
          if (node) {
            updateInspectOverlay(node);
          } else {
            hideInspectOverlay();
          }
        }
      }
    }, true);

    window.addEventListener("keyup", (e) => {
      if (e.key === primaryModifierKey) {
        syncMetaInspectState(false);
        hideInspectOverlay();
      }
    }, true);

    window.addEventListener("blur", () => {
      syncMetaInspectState(false);
      hideInspectOverlay();
    }, true);

    window.addEventListener("scroll", () => {
      if (isMetaKeyPressed || (inspectBoxEl && inspectBoxEl.style.display !== "none")) {
        syncMetaInspectState(false);
        hideInspectOverlay();
      }
    }, true);
  }

  // MARK: - Reading Progress Bar & Throttled Reporting
  let readingProgressBar = null;
  let cachedMaxScroll = 0;
  let lastReportedPercent = -1;
  let lastProgressReportTime = 0;
  let idleReportTimer = null;

  function refreshCachedMaxScroll() {
    const docElem = document.documentElement;
    const body = document.body;
    const scrollHeight = Math.max(
      docElem ? docElem.scrollHeight : 0,
      body ? body.scrollHeight : 0,
      docElem ? docElem.offsetHeight : 0,
      body ? body.offsetHeight : 0,
      docElem ? docElem.clientHeight : 0
    );
    const clientHeight = window.innerHeight || (docElem ? docElem.clientHeight : 0) || 0;
    cachedMaxScroll = Math.max(0, scrollHeight - clientHeight);
    return cachedMaxScroll;
  }

  function calculateReadingProgress() {
    const scrollTop = window.scrollY || 0;
    let max = cachedMaxScroll;
    if (max <= 0) {
      max = refreshCachedMaxScroll();
    }
    return {
      scrollTop: scrollTop,
      progress: max > 0 ? Math.min(1, Math.max(0, scrollTop / max)) : 0
    };
  }

  function setupReadingProgress(root) {
    if (utils.isEditMode() || !root) return;

    readingProgressBar = document.createElement("div");
    readingProgressBar.className = "folio-reading-progress-bar";
    root.appendChild(readingProgressBar);

    refreshCachedMaxScroll();

    window.addEventListener("resize", () => {
      refreshCachedMaxScroll();
      updateProgressBar(false);
    }, { passive: true });

    window.addEventListener("load", () => {
      refreshCachedMaxScroll();
      updateProgressBar(false);
    }, { passive: true });

    if (typeof ResizeObserver !== "undefined" && document.body) {
      let resizeThrottleTimer = null;
      const ro = new ResizeObserver(() => {
        if (!resizeThrottleTimer) {
          resizeThrottleTimer = setTimeout(() => {
            resizeThrottleTimer = null;
            refreshCachedMaxScroll();
          }, 200);
        }
      });
      ro.observe(document.body);
    }

    let rafPending = false;

    function updateProgressBar(shouldReport) {
      rafPending = false;
      if (!readingProgressBar) return;
      const scrollTop = window.scrollY || 0;
      let max = cachedMaxScroll;
      if (max <= 0) {
        max = refreshCachedMaxScroll();
      }
      const progress = max > 0 ? Math.min(1, Math.max(0, scrollTop / max)) : 0;
      readingProgressBar.style.transform = "scaleX(" + progress + ")";
      readingProgressBar.style.opacity = scrollTop > 10 ? "0.85" : "0";
      if (shouldReport) {
        scheduleReadingProgressReport(scrollTop, progress);
      }
    }

    function onScroll() {
      if (rafPending) return;
      rafPending = true;
      requestAnimationFrame(() => updateProgressBar(true));
    }

    window.addEventListener("scroll", onScroll, { passive: true });
    requestAnimationFrame(() => updateProgressBar(false));
  }

  function scheduleReadingProgressReport(scrollY, progress) {
    const currentPercent = Math.round(progress * 100);
    const now = Date.now();

    if (now - lastProgressReportTime >= 800 && currentPercent !== lastReportedPercent) {
      lastProgressReportTime = now;
      lastReportedPercent = currentPercent;
      utils.postToSwift({
        type: "readingProgress",
        scrollY: Math.round(scrollY),
        progress: Number(progress.toFixed(4))
      });
    }

    if (idleReportTimer) {
      clearTimeout(idleReportTimer);
    }
    idleReportTimer = setTimeout(() => {
      idleReportTimer = null;
      lastProgressReportTime = Date.now();
      lastReportedPercent = Math.round(progress * 100);
      utils.postToSwift({
        type: "readingProgress",
        scrollY: Math.round(scrollY),
        progress: Number(progress.toFixed(4))
      });
    }, 350);
  }

  // MARK: - Restored Progress Toast
  let activeProgressToast = null;
  let progressToastTimer = null;

  if (window.__folioL10n && typeof window.__folioL10n.onChange === "function") {
    window.__folioL10n.onChange(() => {
      if (activeProgressToast) {
        const text = activeProgressToast.querySelector("span");
        const topBtn = activeProgressToast.querySelector(".folio-toast-btn");
        if (text && text.dataset.percent) {
          text.textContent = t("已恢复上次阅读进度 ", "Restored reading progress ") + text.dataset.percent + "%";
        }
        if (topBtn) {
          topBtn.textContent = t("回到顶部", "Back to Top");
        }
      }
      if (activeDesignOverlayToast) {
        const spans = activeDesignOverlayToast.querySelectorAll("span");
        const labelSpan = spans.length > 1 ? spans[1] : null;
        if (labelSpan) {
          const isOn = activeDesignOverlayToast.dataset.enabled === "1";
          labelSpan.textContent = isOn
            ? t("已开启元素线框与盒模型（悬停查看边框，点击看盒模型）", "Element Wireframe & Box Model On (Hover outline, click box model)")
            : t("已关闭元素线框与盒模型", "Element Wireframe & Box Model Off");
        }
      }
    });
  }

  function showRestoredProgressToast(percent) {
    if (!shadowRoot) return;
    if (activeProgressToast) {
      activeProgressToast.remove();
      activeProgressToast = null;
    }
    if (progressToastTimer) {
      clearTimeout(progressToastTimer);
      progressToastTimer = null;
    }

    const toast = document.createElement("div");
    toast.className = "folio-progress-toast";

    const text = document.createElement("span");
    const roundedPercent = Math.round(percent);
    text.dataset.percent = String(roundedPercent);
    text.textContent = t("已恢复上次阅读进度 ", "Restored reading progress ") + roundedPercent + "%";
    toast.appendChild(text);

    const topBtn = document.createElement("button");
    topBtn.className = "folio-toast-btn";
    topBtn.textContent = t("回到顶部", "Back to Top");
    topBtn.addEventListener("click", (e) => {
      e.stopPropagation();
      window.scrollTo({ top: 0, behavior: "smooth" });
      dismissToast(toast);
    });
    toast.appendChild(topBtn);

    shadowRoot.appendChild(toast);
    activeProgressToast = toast;

    requestAnimationFrame(() => {
      toast.classList.add("visible");
    });

    function dismissToast(el) {
      if (!el) return;
      el.classList.remove("visible");
      setTimeout(() => {
        if (el && el.parentNode) el.remove();
        if (activeProgressToast === el) activeProgressToast = null;
      }, 260);
    }

    progressToastTimer = setTimeout(() => {
      dismissToast(toast);
      progressToastTimer = null;
    }, 2800);
  }

  // MARK: - Design Overlay Toggle Toast
  let activeDesignOverlayToast = null;
  let designOverlayToastTimer = null;

  function showDesignOverlayToast(enabled) {
    if (!shadowRoot) return;
    if (activeDesignOverlayToast) {
      activeDesignOverlayToast.remove();
      activeDesignOverlayToast = null;
    }
    if (designOverlayToastTimer) {
      clearTimeout(designOverlayToastTimer);
      designOverlayToastTimer = null;
    }

    const toast = document.createElement("div");
    toast.className = "folio-progress-toast";
    toast.style.pointerEvents = "none";
    toast.style.gap = "8px";
    toast.dataset.enabled = enabled ? "1" : "0";

    const dot = document.createElement("span");
    dot.style.cssText = "width: 7px; height: 7px; border-radius: 50%; flex-shrink: 0; background: " + (enabled ? "#34c759" : "#8e8e93") + ";";
    toast.appendChild(dot);

    const text = document.createElement("span");
    text.textContent = enabled
      ? t("已开启元素线框与盒模型（悬停查看边框，点击看盒模型）", "Element Wireframe & Box Model On (Hover outline, click box model)")
      : t("已关闭元素线框与盒模型", "Element Wireframe & Box Model Off");
    toast.appendChild(text);

    shadowRoot.appendChild(toast);
    activeDesignOverlayToast = toast;

    requestAnimationFrame(() => {
      toast.classList.add("visible");
    });

    designOverlayToastTimer = setTimeout(() => {
      designOverlayToastTimer = null;
      toast.classList.remove("visible");
      setTimeout(() => {
        if (toast.parentNode) toast.remove();
        if (activeDesignOverlayToast === toast) activeDesignOverlayToast = null;
      }, 260);
    }, 1600);
  }

  // MARK: - Double Click to Edit
  function setupDoubleClickToEdit() {
    if (utils.isEditMode()) return;

    document.addEventListener("dblclick", (e) => {
      if (utils.isEditMode()) return;
      if (e.metaKey || e.ctrlKey || e.altKey) return;
      if (e.target && e.target.id === "__folio_ui_root__") return;
      if (e.composedPath && e.composedPath().some((n) => n && n.id === "__folio_ui_root__")) return;

      const interactive = e.target && e.target.closest ? e.target.closest("a, button, summary, input, textarea, select, label") : null;
      if (interactive) return;

      let node = e.target;
      if (node && node.nodeType === Node.TEXT_NODE) node = node.parentElement;
      if (!node || !document.body || !document.body.contains(node)) return;

      utils.postToSwift({
        type: "requestEditAtPoint",
        scrollY: Math.round(window.scrollY),
        clientX: Math.round(e.clientX),
        clientY: Math.round(e.clientY)
      });
    });
  }

  function flashTargetElement(target) {
    if (!shadowRoot || !target) return;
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

  // MARK: - Public __folioAPI
  window.__folioAPI = {
    restoreScrollY: function(y, toastPercent) {
      const targetY = Number(y);
      if (!Number.isFinite(targetY) || targetY < 0) return;
      const apply = () => {
        try {
          window.scrollTo({ top: targetY, left: 0, behavior: "instant" });
        } catch (e) {
          window.scrollTo(0, targetY);
        }
      };
      apply();
      requestAnimationFrame(apply);
      setTimeout(() => {
        if (Math.abs(window.scrollY - targetY) > 16) {
          apply();
        }
      }, 60);

      const percent = Number(toastPercent);
      if (Number.isFinite(percent) && percent >= 1) {
        setTimeout(() => {
          showRestoredProgressToast(percent);
        }, 80);
      }
    },
    setLanguage: function(lang) {
      if (window.__folioL10n && typeof window.__folioL10n.notifyChange === "function") {
        window.__folioL10n.notifyChange(lang);
      } else {
        window.__FOLIO_LANG__ = lang || "en";
      }
    },
    setReadingAppearance: function(mode) {
      let styleEl = document.getElementById("__folio_reading_theme__");
      if (!mode || mode === "original") {
        if (styleEl) styleEl.remove();
        return;
      }

      if (!styleEl) {
        styleEl = document.createElement("style");
        styleEl.id = "__folio_reading_theme__";
        const parent = document.head || document.documentElement;
        parent.appendChild(styleEl);
      }

      if (mode === "sepia") {
        styleEl.textContent = "html { filter: sepia(0.22) contrast(0.96) brightness(0.98) !important; background-color: #f6f0e4 !important; }";
      } else if (mode === "dark") {
        styleEl.textContent = "html { filter: invert(0.92) hue-rotate(180deg) !important; background-color: #141416 !important; } img, video, picture, svg, canvas, iframe { filter: invert(1) hue-rotate(180deg) !important; }";
      } else {
        styleEl.remove();
      }
    },
    placeCaretAtPoint: function(x, y) {
      const root = activeEditableRoot || document.body;
      if (!root) return;
      root.focus();

      const cx = Number(x);
      const cy = Number(y);
      if (!Number.isFinite(cx) || !Number.isFinite(cy)) return;

      let range = null;
      if (document.caretRangeFromPoint) {
        range = document.caretRangeFromPoint(cx, cy);
      } else if (document.caretPositionFromPoint) {
        const pos = document.caretPositionFromPoint(cx, cy);
        if (pos && pos.offsetNode) {
          range = document.createRange();
          range.setStart(pos.offsetNode, pos.offset);
          range.collapse(true);
        }
      }

      if (range) {
        const sel = window.getSelection();
        if (sel) {
          sel.removeAllRanges();
          sel.addRange(range);
        }
      }
    },
    setSplitMode: function(enabled) {
      isSplitMode = !!enabled;
      if (!isSplitMode) {
        syncMetaInspectState(false);
        hideInspectOverlay();
      } else {
        syncMetaInspectState(isMetaKeyPressed);
      }
    },
    setDesignOverlayEnabled: function(enabled, announce) {
      const next = !!enabled;
      if (internal.designOverlay && typeof internal.designOverlay.setInspectorOpen === "function") {
        internal.designOverlay.setInspectorOpen(next);
      }
      if (announce === true) {
        showDesignOverlayToast(next);
      }
    },
    setInspectorOpen: function(enabled, announce) {
      if (window.__folioAPI && typeof window.__folioAPI.setDesignOverlayEnabled === "function") {
        window.__folioAPI.setDesignOverlayEnabled(enabled, announce);
      }
    },
    selectBreadcrumbIndex: function(index) {
      if (selReportTimer) {
        clearTimeout(selReportTimer);
        selReportTimer = null;
      }
      if (!internal.designOverlay || typeof internal.designOverlay.selectBreadcrumbIndex !== "function") {
        return null;
      }
      const info = internal.designOverlay.selectBreadcrumbIndex(index);
      if (info) {
        manualBreadcrumbPinned = true;
        pinnedSelectionKey = getCurrentSelectionKey();
        utils.postToSwift(Object.assign({ type: "elementSelected" }, info));
      }
      return info;
    },
    getSelectedBlockHTML: function() {
      const sel = window.getSelection();
      if (!sel || sel.rangeCount === 0 || !sel.anchorNode) return "";
      const block = utils.findClosestBlock(sel.anchorNode);
      if (!block) return "";

      const clone = block.cloneNode(true);
      const allElements = [clone, ...Array.from(clone.querySelectorAll("*"))];
      allElements.forEach((el) => {
        el.removeAttribute("contenteditable");
        const attrsToRemove = [];
        for (let j = 0; j < el.attributes.length; j++) {
          const attrName = el.attributes[j].name;
          if (attrName.startsWith("data-folio-") || attrName.startsWith("__folio-")) {
            attrsToRemove.push(attrName);
          }
        }
        attrsToRemove.forEach((a) => el.removeAttribute(a));
      });
      const strayUI = clone.querySelector("#__folio_ui_root__");
      if (strayUI) strayUI.remove();

      return clone.outerHTML || "";
    },

    requestCleanBody: function() {
      return utils.getCleanBodyHTML();
    },

    applyBodySnapshot: function(bodyHTML) {
      if (!document.body) return;

      // Section 4.3 5: Record scroll and selection path before replacement
      const savedSelection = utils.serializeSelection();

      document.body.innerHTML = bodyHTML;

      if (utils.isEditMode()) {
        applyEditableRoot();
      }

      // Restore scroll and caret
      utils.restoreSelection(savedSelection);
      reportOutline();
      if (internal.designOverlay && typeof internal.designOverlay.refresh === "function") {
        internal.designOverlay.refresh();
      }
    },

    applyFormat: function(command, value) {
      if (command === "code") {
        if (internal.selectionBar && internal.selectionBar.toggleInlineCode) {
          internal.selectionBar.toggleInlineCode();
        }
        return;
      }

      if (command === "hiliteColor") {
        const colorVal = value || "rgba(250, 204, 21, 0.35)";
        document.execCommand("hiliteColor", false, colorVal);
        reportContentAndStats(true);
        return;
      }

      document.execCommand(command, false, value || null);
      reportContentAndStats(true);
    },

    openLinkPopover: function() {
      if (internal.selectionBar && internal.selectionBar.showLinkPopover) {
        internal.selectionBar.showLinkPopover();
      }
    },

    insertBlock: function(kind, payload) {
      let htmlToInsert = "";
      if (kind === "image" && payload) {
        htmlToInsert = `<img src="${payload}" alt="${t("图片", "Image")}" style="max-width: 100%; border-radius: 6px;">`;
      } else if (internal.slashMenu && internal.slashMenu.getHTMLForKind(kind)) {
        htmlToInsert = internal.slashMenu.getHTMLForKind(kind);
      } else {
        htmlToInsert = payload || `<p>${t("新内容...", "New content...")}</p>`;
      }

      document.execCommand("insertHTML", false, htmlToInsert);
      reportContentAndStats(true);
      reportOutline();
    },

    scrollToHeading: function(id) {
      pushNavHistory();
      const target = document.getElementById(id);
      if (!target) return;

      target.scrollIntoView({ behavior: "smooth", block: "center" });
      flashTargetElement(target);
    },

    scrollToAnnotation: function(index) {
      const marks = document.querySelectorAll("mark");
      const idx = typeof index === "number" ? index : parseInt(index, 10);
      if (isNaN(idx) || idx < 0 || idx >= marks.length) return;
      const target = marks[idx];
      if (!target) return;

      pushNavHistory();
      target.scrollIntoView({ behavior: "smooth", block: "center" });
      flashTargetElement(target);
    },

    replaceActiveImage: function(src) {
      if (internal.imageEditor && typeof internal.imageEditor.replaceActiveImage === "function") {
        internal.imageEditor.replaceActiveImage(src);
      }
    },

    locateElementInPreview: function(hint) {
      if (!hint || !document.body) return;

      let target = null;

      // 步骤 1（ID 精确命中）
      if (hint.elementID && typeof hint.elementID === "string" && hint.elementID.trim().length > 0) {
        const byId = document.getElementById(hint.elementID.trim());
        if (byId && document.body.contains(byId)) {
          target = byId;
        }
      }

      // 步骤 2（标签 + 属性 + 文本打分消歧）
      if (!target) {
        let tag = (hint.tag || "*").toLowerCase();
        let candidates = [];
        try {
          candidates = Array.from(document.body.querySelectorAll(tag));
        } catch (e) {
          try {
            candidates = Array.from(document.body.querySelectorAll("*"));
          } catch (e2) {
            candidates = [];
          }
        }

        const validCandidates = candidates.filter((el) => {
          if (!el) return false;
          if (el.id === "__folio_ui_root__") return false;
          if (el.closest && el.closest("#__folio_ui_root__")) return false;
          return true;
        });

        if (validCandidates.length === 1 && !hint.href && (!hint.classes || hint.classes.length === 0) && !hint.textSnippet) {
          target = validCandidates[0];
        } else if (validCandidates.length > 0) {
          let bestEl = null;
          let bestScore = -1;

          const targetClasses = Array.isArray(hint.classes) ? hint.classes.filter((c) => typeof c === "string" && c.trim().length > 0) : [];
          const targetSnippet = hint.textSnippet && typeof hint.textSnippet === "string" ? hint.textSnippet.trim() : null;

          for (const el of validCandidates) {
            let score = 0;

            if (hint.href) {
              const elHref = el.getAttribute("href") || "";
              if (elHref === hint.href) {
                score += 50;
              }
            }

            for (const cls of targetClasses) {
              if (el.classList && el.classList.contains(cls)) {
                score += 15;
              }
            }

            const elText = (el.innerText || el.textContent || "").replace(/\s+/g, " ").trim();
            if (targetSnippet) {
              if (elText === targetSnippet) {
                score += 40;
              } else if (elText.includes(targetSnippet)) {
                score += 20;
              }
              score -= Math.min(10, Math.floor(elText.length / 80));
            }

            if (score > bestScore) {
              bestScore = score;
              bestEl = el;
            }
          }

          if (bestScore > 0 || validCandidates.length === 1) {
            target = bestEl || validCandidates[0];
          }
        }
      }

      if (target) {
        pushNavHistory();
        target.scrollIntoView({ behavior: "smooth", block: "center" });
        flashTargetElement(target);
      }
    },

    updateStyleBlocks: function(cssList) {
      const styleTags = document.querySelectorAll("head style");
      for (let i = 0; i < styleTags.length && i < cssList.length; i++) {
        styleTags[i].textContent = cssList[i];
      }
      if (internal.designOverlay && typeof internal.designOverlay.refresh === "function") {
        requestAnimationFrame(() => {
          internal.designOverlay.refresh();
        });
      }
    },

    updateSelectedElement: function(patch) {
      if (!patch || typeof patch !== "object") return;

      let node = (internal.designOverlay && typeof internal.designOverlay.getTargetElement === "function")
        ? internal.designOverlay.getTargetElement()
        : null;

      if (!node) {
        const sel = window.getSelection();
        if (!sel || !sel.anchorNode) return;
        node = sel.anchorNode;
        if (node.nodeType === Node.TEXT_NODE) node = node.parentElement;
      }

      if (!node || node === document.documentElement) return;
      if (node.id === "__folio_ui_root__" || (node.closest && node.closest("#__folio_ui_root__"))) return;
      if (document.body && node !== document.body && !document.body.contains(node)) return;

      const isBody = (node === document.body);
      const prevSegment = utils.formatBreadcrumbSegment ? utils.formatBreadcrumbSegment(node) : "";

      if (!isBody && patch.elementId !== undefined) {
        if (patch.elementId) node.setAttribute("id", patch.elementId);
        else node.removeAttribute("id");
      }

      if (patch.classes !== undefined && Array.isArray(patch.classes)) {
        if (patch.classes.length > 0) {
          node.className = patch.classes.join(" ");
        } else {
          node.removeAttribute("class");
        }
      }

      if (patch.inlineStyle && typeof patch.inlineStyle === "object") {
        for (const [k, v] of Object.entries(patch.inlineStyle)) {
          if (v) node.style.setProperty(k, v);
          else node.style.removeProperty(k);
        }
      }

      if (internal.designOverlay && typeof internal.designOverlay.refreshLabelsAndOverlay === "function") {
        internal.designOverlay.refreshLabelsAndOverlay();
      }

      utils.postToSwift({
        type: "contentChanged",
        bodyHTML: utils.getCleanBodyHTML(),
        wordCount: document.body ? utils.calculateWordCount(document.body.innerText) : 0,
        isCheckpoint: true
      });

      const nextSegment = utils.formatBreadcrumbSegment ? utils.formatBreadcrumbSegment(node) : "";
      if (nextSegment !== prevSegment) {
        const inlineStyle = {};
        if (node.style) {
          for (let i = 0; i < node.style.length; i++) {
            const prop = node.style[i];
            inlineStyle[prop] = node.style.getPropertyValue(prop);
          }
        }
        let breadcrumb = utils.extractBreadcrumb(node);
        let activeBreadcrumbIndex = Math.max(0, breadcrumb.length - 1);
        if (internal.designOverlay && typeof internal.designOverlay.getChainState === "function") {
          const state = internal.designOverlay.getChainState();
          if (state && Array.isArray(state.labels) && state.labels.length > 0) {
            breadcrumb = state.labels;
            activeBreadcrumbIndex = state.activeIndex;
          }
        }
        utils.postToSwift({
          type: "elementSelected",
          tag: node.tagName ? node.tagName.toLowerCase() : "p",
          elementId: node.id || "",
          classes: Array.from(node.classList || []),
          inlineStyle: inlineStyle,
          breadcrumb: breadcrumb,
          activeBreadcrumbIndex: activeBreadcrumbIndex,
          textSnippet: (node.innerText || node.textContent || "").trim().slice(0, 32)
        });
      }
    },

    insertHTMLAtCursor: function(html) {
      document.execCommand("insertHTML", false, html);
      reportContentAndStats(true);
      reportOutline();
    },

    insertPlainTextAtCursor: function(text) {
      document.execCommand("insertText", false, text);
      reportContentAndStats(true);
    },

    findInPage: function(query) {
      return internal.finder ? internal.finder.find(query) : { total: 0, current: 0 };
    },

    findNext: function() {
      return internal.finder ? internal.finder.findNext() : { total: 0, current: 0 };
    },

    findPrev: function() {
      return internal.finder ? internal.finder.findPrev() : { total: 0, current: 0 };
    },

    replaceCurrent: function(replacement) {
      return internal.finder ? internal.finder.replaceCurrent(replacement) : { total: 0, current: 0 };
    },

    replaceAll: function(replacement) {
      return internal.finder ? internal.finder.replaceAll(replacement) : { total: 0, current: 0, replaced: 0 };
    },

    clearFind: function() {
      if (internal.finder) internal.finder.clear();
    },

    navigateBack: function() {
      if (navBackStack.length === 0) return false;
      const currentY = Math.round(window.scrollY);
      navForwardStack.push(currentY);
      if (navForwardStack.length > NAV_STACK_LIMIT) {
        navForwardStack.shift();
      }
      const targetY = navBackStack.pop();
      window.scrollTo({ top: targetY, behavior: "smooth" });
      return true;
    },

    navigateForward: function() {
      if (navForwardStack.length === 0) return false;
      const currentY = Math.round(window.scrollY);
      navBackStack.push(currentY);
      if (navBackStack.length > NAV_STACK_LIMIT) {
        navBackStack.shift();
      }
      const targetY = navForwardStack.pop();
      window.scrollTo({ top: targetY, behavior: "smooth" });
      return true;
    }
  };

  // Start on ready
  if (document.readyState === "loading") {
    document.addEventListener("DOMContentLoaded", initFolio);
  } else {
    initFolio();
  }
})();
