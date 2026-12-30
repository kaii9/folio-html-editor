/**
 * folio-design-overlay.js - Shadow DOM Design Canvas Box Model & Selection Overlay
 * Renders hover outline, margin/padding box-model bands, selection border, and dimension badges
 * inside #__folio_ui_root__ Shadow DOM with zero mutation to user <body>.
 */
(function() {
  "use strict";

  window.__folioInternal = window.__folioInternal || {};

  function getUtils() {
    return window.__folioInternal && window.__folioInternal.utils ? window.__folioInternal.utils : null;
  }

  function toNonNegativeNumber(value) {
    const num = Number(value);
    return Number.isFinite(num) && num > 0 ? num : 0;
  }

  /**
   * Pure box-model geometry calculator.
   * Returns 4 non-overlapping margin bands [top, bottom, left, right] and
   * 4 non-overlapping padding bands [top, bottom, left, right].
   * Safely clamps dimensions >= 0 when padding/border exceeds box size.
   */
  function computeBoxModelGeometry(rect, styleMetrics) {
    const r = rect || {};
    const m = styleMetrics || {};

    const rectLeft = Number.isFinite(Number(r.left)) ? Number(r.left) : 0;
    const rectTop = Number.isFinite(Number(r.top)) ? Number(r.top) : 0;
    const rectWidth = toNonNegativeNumber(r.width);
    const rectHeight = toNonNegativeNumber(r.height);

    const mt = toNonNegativeNumber(m.marginTop);
    const mr = toNonNegativeNumber(m.marginRight);
    const mb = toNonNegativeNumber(m.marginBottom);
    const ml = toNonNegativeNumber(m.marginLeft);

    const bt = toNonNegativeNumber(m.borderTop !== undefined ? m.borderTop : m.borderTopWidth);
    const br = toNonNegativeNumber(m.borderRight !== undefined ? m.borderRight : m.borderRightWidth);
    const bb = toNonNegativeNumber(m.borderBottom !== undefined ? m.borderBottom : m.borderBottomWidth);
    const bl = toNonNegativeNumber(m.borderLeft !== undefined ? m.borderLeft : m.borderLeftWidth);

    const rawPt = toNonNegativeNumber(m.paddingTop);
    const rawPr = toNonNegativeNumber(m.paddingRight);
    const rawPb = toNonNegativeNumber(m.paddingBottom);
    const rawPl = toNonNegativeNumber(m.paddingLeft);

    // Margins: 4 non-overlapping bands outside border-box
    const mTopRect = {
      left: rectLeft - ml,
      top: rectTop - mt,
      width: rectWidth + ml + mr,
      height: mt
    };
    const mBottomRect = {
      left: rectLeft - ml,
      top: rectTop + rectHeight,
      width: rectWidth + ml + mr,
      height: mb
    };
    const mLeftRect = {
      left: rectLeft - ml,
      top: rectTop,
      width: ml,
      height: rectHeight
    };
    const mRightRect = {
      left: rectLeft + rectWidth,
      top: rectTop,
      width: mr,
      height: rectHeight
    };

    // Inner padding-box (border-box minus borders, clamped >= 0)
    const clampedBl = Math.min(bl, rectWidth);
    const clampedBr = Math.min(br, Math.max(0, rectWidth - clampedBl));
    const clampedBt = Math.min(bt, rectHeight);
    const clampedBb = Math.min(bb, Math.max(0, rectHeight - clampedBt));

    const innerLeft = rectLeft + clampedBl;
    const innerTop = rectTop + clampedBt;
    const innerWidth = Math.max(0, rectWidth - clampedBl - clampedBr);
    const innerHeight = Math.max(0, rectHeight - clampedBt - clampedBb);

    // Clamp paddings so opposite bands never overlap or produce negative middle dimensions
    let pt = rawPt;
    let pb = rawPb;
    if (pt + pb > innerHeight) {
      if (innerHeight <= 0) {
        pt = 0;
        pb = 0;
      } else {
        const scaleY = innerHeight / (pt + pb);
        pt = pt * scaleY;
        pb = Math.max(0, innerHeight - pt);
      }
    }

    let pl = rawPl;
    let pr = rawPr;
    if (pl + pr > innerWidth) {
      if (innerWidth <= 0) {
        pl = 0;
        pr = 0;
      } else {
        const scaleX = innerWidth / (pl + pr);
        pl = pl * scaleX;
        pr = Math.max(0, innerWidth - pl);
      }
    }

    const middleHeight = Math.max(0, innerHeight - pt - pb);

    const pTopRect = {
      left: innerLeft,
      top: innerTop,
      width: innerWidth,
      height: pt
    };
    const pBottomRect = {
      left: innerLeft,
      top: innerTop + innerHeight - pb,
      width: innerWidth,
      height: pb
    };
    const pLeftRect = {
      left: innerLeft,
      top: innerTop + pt,
      width: pl,
      height: middleHeight
    };
    const pRightRect = {
      left: innerLeft + innerWidth - pr,
      top: innerTop + pt,
      width: pr,
      height: middleHeight
    };

    return {
      margins: [mTopRect, mBottomRect, mLeftRect, mRightRect],
      paddings: [pTopRect, pBottomRect, pLeftRect, pRightRect]
    };
  }

  let shadowRoot = null;
  let flashCallback = null;
  let listenersBound = false;

  let inspectorOpen = false;
  let metaInspecting = false;

  let chainElements = [];
  let chainLabels = [];
  let activeIndex = -1;
  let selectedNode = null;
  let hoveredNode = null;

  let hoverBoxEl = null;
  let hoverBadgeEl = null;
  let marginBandEls = null;
  let paddingBandEls = null;
  let selectBoxEl = null;
  let selectBadgeEl = null;

  let redrawRafId = null;

  function createOverlayDiv(className) {
    const el = document.createElement("div");
    el.className = className;
    el.style.display = "none";
    el.style.pointerEvents = "none";
    return el;
  }

  function ensureHoverElements() {
    if (!shadowRoot) return false;
    if (!hoverBoxEl) {
      hoverBoxEl = createOverlayDiv("folio-design-hover-box");
    }
    if (!hoverBadgeEl) {
      hoverBadgeEl = createOverlayDiv("folio-design-hover-badge");
    }
    if (hoverBoxEl.parentNode !== shadowRoot) shadowRoot.appendChild(hoverBoxEl);
    if (hoverBadgeEl.parentNode !== shadowRoot) shadowRoot.appendChild(hoverBadgeEl);
    return true;
  }

  function ensureSelectionElements() {
    if (!shadowRoot) return false;
    if (!marginBandEls) {
      marginBandEls = [
        createOverlayDiv("folio-design-margin-band"),
        createOverlayDiv("folio-design-margin-band"),
        createOverlayDiv("folio-design-margin-band"),
        createOverlayDiv("folio-design-margin-band")
      ];
    }
    if (!paddingBandEls) {
      paddingBandEls = [
        createOverlayDiv("folio-design-padding-band"),
        createOverlayDiv("folio-design-padding-band"),
        createOverlayDiv("folio-design-padding-band"),
        createOverlayDiv("folio-design-padding-band")
      ];
    }
    if (!selectBoxEl) {
      selectBoxEl = createOverlayDiv("folio-design-select-box");
    }
    if (!selectBadgeEl) {
      selectBadgeEl = createOverlayDiv("folio-design-select-badge");
    }

    for (let i = 0; i < 4; i++) {
      if (marginBandEls[i].parentNode !== shadowRoot) shadowRoot.appendChild(marginBandEls[i]);
      if (paddingBandEls[i].parentNode !== shadowRoot) shadowRoot.appendChild(paddingBandEls[i]);
    }
    if (selectBoxEl.parentNode !== shadowRoot) shadowRoot.appendChild(selectBoxEl);
    if (selectBadgeEl.parentNode !== shadowRoot) shadowRoot.appendChild(selectBadgeEl);
    return true;
  }

  function hideHover() {
    hoveredNode = null;
    if (hoverBoxEl) hoverBoxEl.style.display = "none";
    if (hoverBadgeEl) hoverBadgeEl.style.display = "none";
  }

  function hideSelectionOverlay() {
    if (marginBandEls) {
      for (let i = 0; i < marginBandEls.length; i++) {
        marginBandEls[i].style.display = "none";
      }
    }
    if (paddingBandEls) {
      for (let i = 0; i < paddingBandEls.length; i++) {
        paddingBandEls[i].style.display = "none";
      }
    }
    if (selectBoxEl) selectBoxEl.style.display = "none";
    if (selectBadgeEl) selectBadgeEl.style.display = "none";
  }

  function readStyleMetrics(el) {
    if (!el || typeof window.getComputedStyle !== "function") {
      return {
        marginTop: 0, marginRight: 0, marginBottom: 0, marginLeft: 0,
        paddingTop: 0, paddingRight: 0, paddingBottom: 0, paddingLeft: 0,
        borderTop: 0, borderRight: 0, borderBottom: 0, borderLeft: 0
      };
    }
    const cs = window.getComputedStyle(el);
    const parsePx = (v) => {
      const n = parseFloat(v);
      return Number.isFinite(n) && n > 0 ? n : 0;
    };
    return {
      marginTop: parsePx(cs.marginTop),
      marginRight: parsePx(cs.marginRight),
      marginBottom: parsePx(cs.marginBottom),
      marginLeft: parsePx(cs.marginLeft),
      paddingTop: parsePx(cs.paddingTop),
      paddingRight: parsePx(cs.paddingRight),
      paddingBottom: parsePx(cs.paddingBottom),
      paddingLeft: parsePx(cs.paddingLeft),
      borderTop: parsePx(cs.borderTopWidth),
      borderRight: parsePx(cs.borderRightWidth),
      borderBottom: parsePx(cs.borderBottomWidth),
      borderLeft: parsePx(cs.borderLeftWidth)
    };
  }

  function formatBadgeLabel(el, rect) {
    const tag = el && el.tagName ? el.tagName.toLowerCase() : "element";
    let label = tag;
    if (el && el.id && typeof el.id === "string" && !el.id.startsWith("folio-h-")) {
      label += "#" + el.id;
    }
    if (el && el.classList && el.classList.length > 0) {
      const visibleClasses = [];
      for (let i = 0; i < el.classList.length && visibleClasses.length < 2; i++) {
        const cls = el.classList[i];
        if (cls && !cls.startsWith("folio-") && !cls.startsWith("__folio")) {
          visibleClasses.push(cls);
        }
      }
      if (visibleClasses.length > 0) {
        label += "." + visibleClasses.join(".");
      }
    }
    const w = Math.round(rect.width || 0);
    const h = Math.round(rect.height || 0);
    return label + " · " + w + " × " + h;
  }

  function positionBadge(badgeEl, rect, marginBottom) {
    if (!badgeEl) return;
    badgeEl.style.display = "block";

    const vw = window.innerWidth || (document.documentElement ? document.documentElement.clientWidth : 0) || 0;
    const vh = window.innerHeight || (document.documentElement ? document.documentElement.clientHeight : 0) || 0;
    const badgeWidth = badgeEl.offsetWidth || 0;
    const badgeHeight = badgeEl.offsetHeight || 18;

    let badgeTop = rect.top - 22;
    if (badgeTop < 4) {
      const belowTop = rect.bottom + Math.min(toNonNegativeNumber(marginBottom), 14) + 4;
      const maxTop = vh > 0 ? Math.max(4, vh - badgeHeight - 4) : belowTop;
      if (belowTop <= maxTop) {
        badgeTop = belowTop;
      } else {
        badgeTop = Math.max(4, Math.min(rect.top + 4, maxTop));
      }
    }

    let badgeLeft = rect.left;
    if (vw > 0) {
      badgeLeft = Math.min(badgeLeft, Math.max(4, vw - badgeWidth - 4));
    }
    badgeLeft = Math.max(4, badgeLeft);

    badgeEl.style.left = badgeLeft + "px";
    badgeEl.style.top = badgeTop + "px";
  }

  function applyBandRect(el, bandRect) {
    if (!el) return;
    if (!bandRect || bandRect.width <= 0 || bandRect.height <= 0) {
      el.style.display = "none";
      return;
    }
    el.style.display = "block";
    el.style.left = bandRect.left + "px";
    el.style.top = bandRect.top + "px";
    el.style.width = bandRect.width + "px";
    el.style.height = bandRect.height + "px";
  }

  function renderHoverOverlay(target) {
    if (!inspectorOpen || metaInspecting || !target || target.isConnected === false) {
      hideHover();
      return;
    }
    if (!ensureHoverElements()) return;

    const rect = target.getBoundingClientRect();
    if (!rect || (rect.width <= 0 && rect.height <= 0)) {
      hideHover();
      return;
    }

    hoverBoxEl.style.display = "block";
    hoverBoxEl.style.left = rect.left + "px";
    hoverBoxEl.style.top = rect.top + "px";
    hoverBoxEl.style.width = rect.width + "px";
    hoverBoxEl.style.height = rect.height + "px";

    hoverBadgeEl.textContent = formatBadgeLabel(target, rect);
    const metrics = readStyleMetrics(target);
    positionBadge(hoverBadgeEl, rect, metrics.marginBottom);
  }

  function renderSelectionOverlay() {
    if (!inspectorOpen || metaInspecting || !selectedNode || selectedNode.isConnected === false) {
      hideSelectionOverlay();
      return;
    }
    if (!ensureSelectionElements()) return;

    const rect = selectedNode.getBoundingClientRect();
    if (!rect || (rect.width <= 0 && rect.height <= 0)) {
      hideSelectionOverlay();
      return;
    }

    const metrics = readStyleMetrics(selectedNode);
    const geom = computeBoxModelGeometry(rect, metrics);

    for (let i = 0; i < 4; i++) {
      applyBandRect(marginBandEls[i], geom.margins[i]);
      applyBandRect(paddingBandEls[i], geom.paddings[i]);
    }

    selectBoxEl.style.display = "block";
    selectBoxEl.style.left = rect.left + "px";
    selectBoxEl.style.top = rect.top + "px";
    selectBoxEl.style.width = rect.width + "px";
    selectBoxEl.style.height = rect.height + "px";

    selectBadgeEl.textContent = formatBadgeLabel(selectedNode, rect);
    positionBadge(selectBadgeEl, rect, metrics.marginBottom);
  }

  function scheduleRedraw() {
    if (redrawRafId !== null) return;
    redrawRafId = requestAnimationFrame(function() {
      redrawRafId = null;
      if (inspectorOpen && !metaInspecting) {
        renderSelectionOverlay();
        if (hoveredNode && hoveredNode !== selectedNode && hoveredNode.isConnected !== false) {
          renderHoverOverlay(hoveredNode);
        } else {
          hideHover();
        }
      } else {
        hideHover();
        hideSelectionOverlay();
      }
    });
  }

  function resolveHoverTarget(e) {
    if (!e) return null;
    if (e.target && e.target.id === "__folio_ui_root__") return null;
    if (e.composedPath && e.composedPath().some((n) => n && n.id === "__folio_ui_root__")) return null;

    let el = e.target;
    if (el && el.nodeType === 3) {
      el = el.parentElement;
    }
    if (!el || el.nodeType !== 1) return null;
    if (el.id === "__folio_ui_root__" || (el.closest && el.closest("#__folio_ui_root__"))) return null;
    if (el === document.body || el === document.documentElement) return null;
    if (document.body && !document.body.contains(el)) return null;
    if (selectedNode && el === selectedNode) return null;
    return el;
  }

  function handleMouseMove(e) {
    if (!inspectorOpen || metaInspecting) {
      if (hoveredNode) hideHover();
      return;
    }
    const target = resolveHoverTarget(e);
    if (!target) {
      hideHover();
      return;
    }
    hoveredNode = target;
    renderHoverOverlay(target);
  }

  function handleMouseLeave() {
    hideHover();
  }

  function handleWindowBlur() {
    hideHover();
  }

  function handleScroll() {
    hideHover();
    if (inspectorOpen && !metaInspecting && selectedNode) {
      scheduleRedraw();
    }
  }

  function handleResize() {
    if (inspectorOpen && !metaInspecting && selectedNode) {
      scheduleRedraw();
    }
  }

  function init(shadowRootRef, flashFn) {
    shadowRoot = shadowRootRef || null;
    flashCallback = typeof flashFn === "function" ? flashFn : null;

    if (!listenersBound && typeof document !== "undefined" && typeof window !== "undefined") {
      listenersBound = true;
      document.addEventListener("mousemove", handleMouseMove, { passive: true });
      document.addEventListener("mouseleave", handleMouseLeave, { passive: true });
      window.addEventListener("blur", handleWindowBlur, { passive: true });
      window.addEventListener("scroll", handleScroll, { capture: true, passive: true });
      window.addEventListener("resize", handleResize, { passive: true });
    }
  }

  function setInspectorOpen(enabled) {
    inspectorOpen = !!enabled;
    if (inspectorOpen) {
      if (!metaInspecting && selectedNode && selectedNode.isConnected !== false) {
        renderSelectionOverlay();
      }
    } else {
      hideHover();
      hideSelectionOverlay();
    }
  }

  function setMetaInspecting(active) {
    metaInspecting = !!active;
    if (metaInspecting) {
      hideHover();
      hideSelectionOverlay();
    } else if (inspectorOpen && selectedNode && selectedNode.isConnected !== false) {
      renderSelectionOverlay();
    }
  }

  function selectNode(node) {
    const utils = getUtils();
    if (utils && typeof utils.extractElementChain === "function") {
      const chain = utils.extractElementChain(node);
      chainElements = Array.isArray(chain.elements) ? chain.elements : [];
      chainLabels = Array.isArray(chain.labels) ? chain.labels : [];
    } else {
      chainElements = document.body ? [document.body] : [];
      chainLabels = ["body"];
    }

    activeIndex = chainElements.length > 0 ? chainElements.length - 1 : -1;
    selectedNode = activeIndex >= 0 ? chainElements[activeIndex] : null;

    if (hoveredNode && hoveredNode === selectedNode) {
      hideHover();
    }

    if (inspectorOpen && !metaInspecting) {
      renderSelectionOverlay();
    }

    return {
      elements: chainElements.slice(),
      labels: chainLabels.slice(),
      activeIndex: activeIndex,
      node: selectedNode
    };
  }

  function buildElementInfo(node) {
    const inlineStyle = {};
    if (node && node.style) {
      for (let i = 0; i < node.style.length; i++) {
        const prop = node.style[i];
        inlineStyle[prop] = node.style.getPropertyValue(prop);
      }
    }
    return {
      tag: node && node.tagName ? node.tagName.toLowerCase() : "p",
      elementId: (node && node.id) || "",
      classes: Array.from((node && node.classList) || []),
      inlineStyle: inlineStyle,
      breadcrumb: chainLabels.slice(),
      activeBreadcrumbIndex: activeIndex,
      textSnippet: ((node && (node.innerText || node.textContent)) || "").trim().slice(0, 32)
    };
  }

  function selectBreadcrumbIndex(index) {
    if (typeof index !== "number" || !Number.isInteger(index)) return null;
    if (index < 0 || index >= chainElements.length) return null;

    const target = chainElements[index];
    if (!target || target.isConnected === false) return null;

    activeIndex = index;
    selectedNode = target;

    if (hoveredNode && hoveredNode === selectedNode) {
      hideHover();
    }

    if (typeof target.getBoundingClientRect === "function") {
      const rect = target.getBoundingClientRect();
      const vh = window.innerHeight || (document.documentElement ? document.documentElement.clientHeight : 0) || 0;
      const vw = window.innerWidth || (document.documentElement ? document.documentElement.clientWidth : 0) || 0;
      const isOutside = rect.bottom <= 0 || rect.top >= vh || rect.right <= 0 || rect.left >= vw;
      if (isOutside && typeof target.scrollIntoView === "function") {
        target.scrollIntoView({ behavior: "smooth", block: "nearest" });
      }
    }

    if (inspectorOpen) {
      if (!metaInspecting) {
        renderSelectionOverlay();
        scheduleRedraw();
      }
    } else if (typeof flashCallback === "function") {
      flashCallback(selectedNode);
    }

    return buildElementInfo(selectedNode);
  }

  function getTargetElement() {
    if (!selectedNode || selectedNode.isConnected === false) {
      return null;
    }
    return selectedNode;
  }

  function recomputeLabels() {
    const utils = getUtils();
    if (!utils || typeof utils.formatBreadcrumbSegment !== "function") return;
    chainLabels = chainElements.map(function(el) {
      return utils.formatBreadcrumbSegment(el);
    });
  }

  function refresh() {
    recomputeLabels();
    if (selectedNode && selectedNode.isConnected === false) {
      selectedNode = null;
      hideSelectionOverlay();
      return;
    }
    if (inspectorOpen && !metaInspecting) {
      scheduleRedraw();
    }
  }

  function refreshLabelsAndOverlay() {
    refresh();
  }

  function getChainState() {
    return {
      elements: chainElements.slice(),
      labels: chainLabels.slice(),
      activeIndex: activeIndex
    };
  }

  window.__folioInternal.designOverlay = {
    computeBoxModelGeometry: computeBoxModelGeometry,
    init: init,
    setInspectorOpen: setInspectorOpen,
    setMetaInspecting: setMetaInspecting,
    selectNode: selectNode,
    selectBreadcrumbIndex: selectBreadcrumbIndex,
    getTargetElement: getTargetElement,
    refresh: refresh,
    refreshLabelsAndOverlay: refreshLabelsAndOverlay,
    getChainState: getChainState
  };
})();
