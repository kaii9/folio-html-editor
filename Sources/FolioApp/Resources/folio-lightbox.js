/**
 * folio-lightbox.js - Native macOS Liquid Glass In-App Image Lightbox
 * Codex-styled isolated Shadow DOM image previewer with smooth zoom, pan, gallery pager & GIF support.
 */
(function() {
  "use strict";

  window.__folioInternal = window.__folioInternal || {};

  function t(zh, en) {
    return window.__folioL10n ? window.__folioL10n.t(zh, en) : en;
  }

  let isInitialized = false;
  let shadowRoot = null;
  let backdropEl = null;
  let stageEl = null;
  let imgEl = null;
  let pagerEl = null;
  let pagerTextEl = null;
  let zoomModeBtn = null;
  let captionEl = null;

  let imageList = [];
  let currentIndex = -1;

  // Zoom & Pan state
  let isFitMode = true;
  let currentScale = 1.0; // scale factor relative to fit size
  let panX = 0;
  let panY = 0;
  let isDragging = false;
  let didDrag = false;
  let dragStartX = 0;
  let dragStartY = 0;
  let startPanX = 0;
  let startPanY = 0;

  const ICONS = {
    image: `<svg width="16" height="16" viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><rect x="2.5" y="2.5" width="11" height="11" rx="1.5"/><circle cx="5.5" cy="5.5" r="1"/><path d="M13.5 10l-3.5-3.5-5 5"/></svg>`,
    externalLink: `<svg width="14" height="14" viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><path d="M10 3h3v3"/><line x1="7" y1="9" x2="13" y2="3"/><path d="M11 8v5a1 1 0 0 1-1 1H4a1 1 0 0 1-1-1V6a1 1 0 0 1 1-1h5"/></svg>`,
    download: `<svg width="15" height="15" viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><path d="M8 2.5v8.5M4.5 7.5l3.5 3.5 3.5-3.5"/><line x1="3" y1="13.5" x2="13" y2="13.5"/></svg>`,
    close: `<svg width="14" height="14" viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><line x1="3.5" y1="3.5" x2="12.5" y2="12.5"/><line x1="12.5" y1="3.5" x2="3.5" y2="12.5"/></svg>`
  };

  function getOrCreateShadowRoot() {
    if (shadowRoot) return shadowRoot;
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
    return shadowRoot;
  }

  function isImageURLString(raw) {
    if (!raw || typeof raw !== "string") return false;
    const trimmed = raw.trim();
    if (!trimmed) return false;
    const lower = trimmed.toLowerCase();
    if (lower.startsWith("data:image/")) return true;
    const clean = trimmed.split("?")[0].split("#")[0];
    const last = clean.split("/").pop() || "";
    const dotIdx = last.lastIndexOf(".");
    if (dotIdx === -1) return false;
    const ext = last.substring(dotIdx + 1).toLowerCase();
    const valid = ["png", "jpg", "jpeg", "gif", "webp", "svg", "avif", "bmp"];
    return valid.includes(ext);
  }

  function initLightbox(shadow) {
    if (isInitialized) return;
    shadowRoot = shadow || getOrCreateShadowRoot();
    if (!shadowRoot) return;
    isInitialized = true;

    const utils = window.__folioInternal.utils;

    // 1. Inject Styles into Shadow DOM
    const styleEl = document.createElement("style");
    styleEl.textContent = `
      .folio-lightbox-backdrop {
        position: fixed;
        inset: 0;
        z-index: 2147483000;
        display: none;
        flex-direction: column;
        pointer-events: auto;
        background: rgba(242, 243, 246, 0.80);
        backdrop-filter: blur(28px) saturate(185%);
        -webkit-backdrop-filter: blur(28px) saturate(185%);
        opacity: 0;
        transition: opacity 180ms ease-out;
        box-sizing: border-box;
      }

      :host([data-folio-theme="dark"]) .folio-lightbox-backdrop {
        background: rgba(18, 18, 22, 0.82);
      }

      .folio-lightbox-backdrop.is-open {
        display: flex;
        opacity: 1;
      }

      @media (prefers-reduced-motion: reduce) {
        .folio-lightbox-backdrop,
        .folio-lightbox-img {
          transition: none !important;
        }
      }

      .folio-lightbox-header {
        height: 56px;
        padding: 0 16px;
        display: flex;
        align-items: center;
        justify-content: space-between;
        flex-shrink: 0;
        z-index: 10;
        user-select: none;
        -webkit-user-select: none;
      }

      .folio-lightbox-header-left,
      .folio-lightbox-header-right {
        display: flex;
        align-items: center;
        gap: 8px;
      }

      .folio-lightbox-capsule {
        display: inline-flex;
        align-items: center;
        gap: 6px;
        height: 32px;
        padding: 0 12px;
        background: rgba(255, 255, 255, 0.84);
        -webkit-backdrop-filter: blur(20px);
        backdrop-filter: blur(20px);
        border: 1px solid rgba(0, 0, 0, 0.08);
        box-shadow: 0 4px 16px rgba(0, 0, 0, 0.06), inset 0 0.5px 0 rgba(255, 255, 255, 0.9);
        border-radius: 9999px;
        font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", "PingFang SC", sans-serif;
        font-size: 12px;
        font-weight: 500;
        color: #1d1d1f;
        transition: background-color 120ms ease-out, transform 90ms ease-out;
      }

      :host([data-folio-theme="dark"]) .folio-lightbox-capsule,
      :host([data-folio-theme="dark"]) .folio-lightbox-circle-btn {
        background: rgba(44, 44, 48, 0.82);
        border-color: rgba(255, 255, 255, 0.12);
        box-shadow: 0 4px 16px rgba(0, 0, 0, 0.25), inset 0 0.5px 0 rgba(255, 255, 255, 0.12);
        color: #f5f5f7;
      }

      .folio-lightbox-btn {
        display: inline-flex;
        align-items: center;
        justify-content: center;
        border: none;
        background: transparent;
        padding: 0 5px;
        height: 24px;
        cursor: pointer;
        color: inherit;
        font-family: inherit;
        font-size: 12px;
        font-weight: 500;
        border-radius: 4px;
        transition: background-color 100ms ease-out;
      }

      .folio-lightbox-btn:hover {
        background: rgba(0, 0, 0, 0.06);
      }

      :host([data-folio-theme="dark"]) .folio-lightbox-btn:hover {
        background: rgba(255, 255, 255, 0.12);
      }

      .folio-lightbox-btn:active {
        transform: scale(0.97);
      }

      .folio-lightbox-btn-mode {
        min-width: 60px;
        font-variant-numeric: tabular-nums;
      }

      .folio-lightbox-action-btn {
        cursor: pointer;
        border: 1px solid rgba(0, 0, 0, 0.08);
      }

      .folio-lightbox-circle-btn {
        display: inline-flex;
        align-items: center;
        justify-content: center;
        width: 32px;
        height: 32px;
        border-radius: 50%;
        border: 1px solid rgba(0, 0, 0, 0.08);
        background: rgba(255, 255, 255, 0.84);
        -webkit-backdrop-filter: blur(20px);
        backdrop-filter: blur(20px);
        box-shadow: 0 4px 16px rgba(0, 0, 0, 0.06), inset 0 0.5px 0 rgba(255, 255, 255, 0.9);
        cursor: pointer;
        color: #1d1d1f;
        transition: background-color 120ms ease-out, transform 90ms ease-out;
      }

      .folio-lightbox-circle-btn:hover,
      .folio-lightbox-action-btn:hover {
        background: rgba(255, 255, 255, 0.96);
      }

      :host([data-folio-theme="dark"]) .folio-lightbox-circle-btn:hover,
      :host([data-folio-theme="dark"]) .folio-lightbox-action-btn:hover {
        background: rgba(58, 58, 64, 0.90);
      }

      .folio-lightbox-circle-btn:active,
      .folio-lightbox-action-btn:active {
        transform: scale(0.97);
      }

      .folio-lightbox-pager {
        display: inline-flex;
        align-items: center;
        gap: 2px;
        padding: 0 6px;
      }

      .folio-lightbox-pager-btn {
        display: inline-flex;
        align-items: center;
        justify-content: center;
        width: 20px;
        height: 20px;
        border: none;
        background: transparent;
        cursor: pointer;
        color: inherit;
        font-size: 14px;
        font-weight: 600;
        border-radius: 4px;
        line-height: 1;
      }

      .folio-lightbox-pager-btn:hover {
        background: rgba(0, 0, 0, 0.06);
      }

      :host([data-folio-theme="dark"]) .folio-lightbox-pager-btn:hover {
        background: rgba(255, 255, 255, 0.12);
      }

      .folio-lightbox-pager-text {
        font-variant-numeric: tabular-nums;
        font-size: 11px;
        color: #6e6e73;
        padding: 0 4px;
        min-width: 44px;
        text-align: center;
      }

      :host([data-folio-theme="dark"]) .folio-lightbox-pager-text {
        color: #98989d;
      }

      .folio-lightbox-stage {
        flex: 1;
        display: flex;
        align-items: center;
        justify-content: center;
        position: relative;
        overflow: hidden;
        user-select: none;
        -webkit-user-select: none;
      }

      .folio-lightbox-img {
        border-radius: 12px;
        box-shadow: 0 20px 56px rgba(0, 0, 0, 0.16);
        display: block;
        max-width: calc(100vw - 88px);
        max-height: calc(100vh - 152px);
        object-fit: contain;
        transform-origin: center center;
        transition: transform 180ms ease-out;
        transform: scale(0.96);
        pointer-events: auto;
      }

      .folio-lightbox-backdrop.is-open .folio-lightbox-img {
        transform: scale(1);
      }

      .folio-lightbox-caption {
        position: absolute;
        bottom: 20px;
        left: 50%;
        transform: translateX(-50%);
        padding: 6px 14px;
        border-radius: 9999px;
        background: rgba(255, 255, 255, 0.84);
        -webkit-backdrop-filter: blur(20px);
        backdrop-filter: blur(20px);
        border: 1px solid rgba(0, 0, 0, 0.08);
        box-shadow: 0 4px 16px rgba(0, 0, 0, 0.08);
        font-family: -apple-system, BlinkMacSystemFont, "SF Pro Text", "PingFang SC", sans-serif;
        font-size: 12px;
        font-weight: 500;
        color: #1d1d1f;
        white-space: nowrap;
        pointer-events: none;
        z-index: 10;
        display: none;
      }

      :host([data-folio-theme="dark"]) .folio-lightbox-caption {
        background: rgba(44, 44, 48, 0.82);
        border-color: rgba(255, 255, 255, 0.12);
        color: #f5f5f7;
      }
    `;
    shadowRoot.appendChild(styleEl);

    // 2. Build Lightbox UI Structure inside Shadow DOM
    backdropEl = document.createElement("div");
    backdropEl.className = "folio-lightbox-backdrop";

    backdropEl.innerHTML = `
      <div class="folio-lightbox-header">
        <div class="folio-lightbox-header-left">
          <div class="folio-lightbox-capsule">
            ${ICONS.image}
            <span>${t("图像", "Image")}</span>
          </div>
          <div class="folio-lightbox-capsule folio-lightbox-pager" style="display: none;">
            <button class="folio-lightbox-pager-btn" data-action="prev" title="${t("上一张 (←)", "Previous (←)")}">‹</button>
            <span class="folio-lightbox-pager-text">1 / 1</span>
            <button class="folio-lightbox-pager-btn" data-action="next" title="${t("下一张 (→)", "Next (→)")}">›</button>
          </div>
        </div>
        <div class="folio-lightbox-header-right">
          <div class="folio-lightbox-capsule">
            <button class="folio-lightbox-btn" data-action="zoom-out" title="${t("缩小 (−)", "Zoom Out (−)")}">−</button>
            <button class="folio-lightbox-btn folio-lightbox-btn-mode" data-action="zoom-toggle" title="${t("适应窗口 / 100%", "Fit Window / 100%")}">${t("适应窗口", "Fit")}</button>
            <button class="folio-lightbox-btn" data-action="zoom-in" title="${t("放大 (+)", "Zoom In (+)")}">+</button>
          </div>
          <button class="folio-lightbox-capsule folio-lightbox-action-btn" data-action="open-external" title="${t("在外部或系统浏览器中打开", "Open in External Browser")}">
            ${ICONS.externalLink}
            <span>${t("打开", "Open")}</span>
          </button>
          <button class="folio-lightbox-circle-btn" data-action="download" title="${t("保存图片...", "Save Image...")}">
            ${ICONS.download}
          </button>
          <button class="folio-lightbox-circle-btn" data-action="close" title="${t("关闭 (Esc)", "Close (Esc)")}">
            ${ICONS.close}
          </button>
        </div>
      </div>
      <div class="folio-lightbox-stage">
        <img class="folio-lightbox-img" referrerpolicy="no-referrer" draggable="false">
      </div>
      <div class="folio-lightbox-caption"></div>
    `;

    shadowRoot.appendChild(backdropEl);

    stageEl = backdropEl.querySelector(".folio-lightbox-stage");
    imgEl = backdropEl.querySelector(".folio-lightbox-img");
    pagerEl = backdropEl.querySelector(".folio-lightbox-pager");
    pagerTextEl = backdropEl.querySelector(".folio-lightbox-pager-text");
    zoomModeBtn = backdropEl.querySelector('[data-action="zoom-toggle"]');
    captionEl = backdropEl.querySelector(".folio-lightbox-caption");

    // 3. Attach UI Event Listeners
    setupLightboxEvents();

    // 4. Read Mode Cursor & Click Interception
    if (!utils || !utils.isEditMode()) {
      if (document.head && !document.getElementById("__folio_lightbox_cursor__")) {
        const cursorStyle = document.createElement("style");
        cursorStyle.id = "__folio_lightbox_cursor__";
        cursorStyle.textContent = "body img { cursor: zoom-in; }";
        document.head.appendChild(cursorStyle);
      }
    }

    document.addEventListener("click", handleDocumentClick);
    document.addEventListener("keydown", handleKeyDown, true);
  }

  function setupLightboxEvents() {
    // Header actions
    backdropEl.addEventListener("click", (e) => {
      const btn = e.target.closest("[data-action]");
      if (!btn) {
        if ((e.target === backdropEl || e.target === stageEl) && !didDrag) {
          closeLightbox();
        }
        return;
      }

      e.stopPropagation();
      const action = btn.getAttribute("data-action");
      switch (action) {
        case "prev":
          prevImage();
          break;
        case "next":
          nextImage();
          break;
        case "zoom-out":
          zoomOut();
          break;
        case "zoom-in":
          zoomIn();
          break;
        case "zoom-toggle":
          toggleZoomMode();
          break;
        case "open-external":
          openExternal();
          break;
        case "download":
          downloadImage();
          break;
        case "close":
          closeLightbox();
          break;
      }
    });

    // Double click on image toggles fit <-> 100%
    imgEl.addEventListener("dblclick", (e) => {
      e.stopPropagation();
      toggleZoomMode();
    });

    // Mouse wheel zoom over stage
    stageEl.addEventListener("wheel", (e) => {
      e.preventDefault();
      const factor = e.deltaY < 0 ? 1.15 : 0.87;
      applyRelativeZoom(factor);
    }, { passive: false });

    // Drag to pan when zoomed
    stageEl.addEventListener("mousedown", (e) => {
      if (e.button !== 0) return;
      if (e.target.closest("button") || e.target.closest(".folio-lightbox-header")) return;

      didDrag = false;
      isDragging = true;
      dragStartX = e.clientX;
      dragStartY = e.clientY;
      startPanX = panX;
      startPanY = panY;
      imgEl.style.transition = "none";
    });

    window.addEventListener("mousemove", (e) => {
      if (!isDragging) return;
      const dx = e.clientX - dragStartX;
      const dy = e.clientY - dragStartY;
      if (Math.hypot(dx, dy) > 4) {
        didDrag = true;
      }
      if (!isFitMode) {
        panX = startPanX + dx;
        panY = startPanY + dy;
        imgEl.style.cursor = "grabbing";
        applyTransform();
      }
    });

    window.addEventListener("mouseup", () => {
      if (isDragging) {
        isDragging = false;
        if (!isFitMode) {
          imgEl.style.cursor = "grab";
        }
      }
    });
  }

  function handleDocumentClick(e) {
    const utils = window.__folioInternal.utils;
    if (utils && utils.isEditMode()) return;
    if (e.metaKey || e.ctrlKey || e.altKey) return;

    // Ignore clicks inside Shadow DOM UI
    if (e.target && (e.target.id === "__folio_ui_root__" || (e.target.closest && e.target.closest("#__folio_ui_root__")))) {
      return;
    }
    const path = e.composedPath ? e.composedPath() : [];
    if (path.some((n) => n && n.id === "__folio_ui_root__")) {
      return;
    }

    const target = e.target;
    if (!target || target.tagName !== "IMG" || !document.body || !document.body.contains(target)) {
      return;
    }

    // Ignore tiny icons (< 24px)
    const rect = target.getBoundingClientRect();
    const natW = target.naturalWidth || 0;
    const natH = target.naturalHeight || 0;
    const w = Math.max(rect.width, natW);
    const h = Math.max(rect.height, natH);
    if (w < 24 || h < 24) return;

    // Check parent <a> link wrapper: only intercept if href is an image or matches img.src
    const anchor = target.closest("a[href]");
    if (anchor) {
      const href = anchor.getAttribute("href") || "";
      const imgSrc = target.getAttribute("src") || target.src || "";
      const isImgHref = isImageURLString(href) || href === imgSrc || href.startsWith("data:image/");
      if (!isImgHref) {
        return;
      }
    }

    e.preventDefault();
    e.stopPropagation();
    openLightbox(target);
  }

  function handleKeyDown(e) {
    if (!isOpen()) return;

    if (e.key === "Escape") {
      e.preventDefault();
      e.stopPropagation();
      closeLightbox();
    } else if (e.key === "ArrowLeft") {
      e.preventDefault();
      e.stopPropagation();
      prevImage();
    } else if (e.key === "ArrowRight") {
      e.preventDefault();
      e.stopPropagation();
      nextImage();
    } else if (e.key === "0") {
      e.preventDefault();
      e.stopPropagation();
      resetToFit();
    } else if (e.key === "+" || e.key === "=") {
      e.preventDefault();
      e.stopPropagation();
      zoomIn();
    } else if (e.key === "-") {
      e.preventDefault();
      e.stopPropagation();
      zoomOut();
    }
  }

  function collectImages() {
    if (!document.body) return [];
    const imgs = Array.from(document.body.querySelectorAll("img"));
    return imgs.filter((img) => {
      const src = img.getAttribute("src") || img.src;
      if (!src || !src.trim()) return false;
      const rect = img.getBoundingClientRect();
      const natW = img.naturalWidth || 0;
      const natH = img.naturalHeight || 0;
      const w = Math.max(rect.width, natW);
      const h = Math.max(rect.height, natH);
      return w >= 24 && h >= 24;
    });
  }

  function openLightbox(imgElOrSrc) {
    initLightbox();
    if (!backdropEl) return;

    imageList = collectImages();
    if (typeof imgElOrSrc === "string") {
      const idx = imageList.findIndex((el) => (el.getAttribute("src") || el.src) === imgElOrSrc);
      currentIndex = idx >= 0 ? idx : 0;
    } else if (imgElOrSrc && imgElOrSrc.tagName === "IMG") {
      const idx = imageList.indexOf(imgElOrSrc);
      if (idx >= 0) {
        currentIndex = idx;
      } else {
        imageList.unshift(imgElOrSrc);
        currentIndex = 0;
      }
    } else {
      currentIndex = 0;
    }

    backdropEl.style.display = "flex";
    // Trigger layout before adding class for smooth transition
    void backdropEl.offsetWidth;
    backdropEl.classList.add("is-open");

    renderCurrentImage();
  }

  function closeLightbox() {
    if (!backdropEl) return;
    backdropEl.classList.remove("is-open");

    const onEnd = () => {
      backdropEl.removeEventListener("transitionend", onEnd);
      if (backdropEl.classList.contains("is-open")) return;
      backdropEl.style.display = "none";
      if (imgEl) imgEl.src = "";
    };
    backdropEl.addEventListener("transitionend", onEnd);
    setTimeout(onEnd, 200);
  }

  function isOpen() {
    return !!(backdropEl && backdropEl.classList.contains("is-open") && backdropEl.style.display !== "none");
  }

  function renderCurrentImage() {
    if (!imgEl) return;
    if (currentIndex < 0 || currentIndex >= imageList.length) {
      if (imageList.length > 0) {
        currentIndex = 0;
      } else {
        return;
      }
    }

    const currentSourceImg = imageList[currentIndex];
    const src = currentSourceImg.getAttribute("src") || currentSourceImg.src;

    // Reset zoom and pan
    isFitMode = true;
    currentScale = 1.0;
    panX = 0;
    panY = 0;
    imgEl.style.transition = "transform 180ms ease-out";
    imgEl.style.cursor = "zoom-in";
    updateZoomButton();

    imgEl.src = src;

    // Update pager
    if (pagerEl && pagerTextEl) {
      if (imageList.length > 1) {
        pagerEl.style.display = "inline-flex";
        pagerTextEl.textContent = `${currentIndex + 1} / ${imageList.length}`;
      } else {
        pagerEl.style.display = "none";
      }
    }

    // Update caption
    updateCaption(currentSourceImg);

    imgEl.onload = () => {
      updateCaption(currentSourceImg);
    };

    applyTransform();
  }

  function updateCaption(sourceImg) {
    if (!captionEl) return;

    let text = "";
    const figure = sourceImg.closest("figure");
    if (figure) {
      const figcaption = figure.querySelector("figcaption");
      if (figcaption) {
        text = figcaption.textContent.trim();
      }
    }
    if (!text) {
      text = (sourceImg.getAttribute("alt") || "").trim();
    }

    const nw = imgEl.naturalWidth || sourceImg.naturalWidth;
    const nh = imgEl.naturalHeight || sourceImg.naturalHeight;
    const dimText = nw && nh ? `${nw} × ${nh}` : "";

    let finalCaption = "";
    if (text && dimText) {
      finalCaption = `${text} · ${dimText}`;
    } else if (text) {
      finalCaption = text;
    } else if (dimText) {
      finalCaption = dimText;
    }

    if (finalCaption) {
      captionEl.textContent = finalCaption;
      captionEl.style.display = "block";
    } else {
      captionEl.style.display = "none";
    }
  }

  function nextImage() {
    if (imageList.length <= 1) return;
    currentIndex = (currentIndex + 1) % imageList.length;
    renderCurrentImage();
  }

  function prevImage() {
    if (imageList.length <= 1) return;
    currentIndex = (currentIndex - 1 + imageList.length) % imageList.length;
    renderCurrentImage();
  }

  function resetToFit() {
    isFitMode = true;
    currentScale = 1.0;
    panX = 0;
    panY = 0;
    imgEl.style.transition = "transform 180ms ease-out";
    imgEl.style.cursor = "zoom-in";
    applyTransform();
    updateZoomButton();
  }

  function toggleZoomMode() {
    if (isFitMode) {
      // Calculate 100% scale factor using layout offsetWidth (unaffected by CSS transform)
      const baseWidth = imgEl.offsetWidth || imgEl.getBoundingClientRect().width;
      const nw = imgEl.naturalWidth || baseWidth;
      let targetRatio = baseWidth > 0 ? nw / baseWidth : 1.5;
      if (targetRatio <= 1.05) {
        targetRatio = 1.6;
      }
      currentScale = Math.max(0.25, Math.min(5.0, targetRatio));
      isFitMode = false;
      panX = 0;
      panY = 0;
      imgEl.style.transition = "transform 180ms ease-out";
      imgEl.style.cursor = "grab";
    } else {
      resetToFit();
      return;
    }
    applyTransform();
    updateZoomButton();
  }

  function zoomIn() {
    applyRelativeZoom(1.25);
  }

  function zoomOut() {
    applyRelativeZoom(0.8);
  }

  function applyRelativeZoom(factor) {
    if (isFitMode) {
      isFitMode = false;
      currentScale = 1.0;
    }
    const newScale = Math.max(0.25, Math.min(5.0, currentScale * factor));
    currentScale = newScale;
    imgEl.style.transition = "none";
    imgEl.style.cursor = "grab";
    applyTransform();
    updateZoomButton();
  }

  function applyTransform() {
    if (!imgEl) return;
    if (isFitMode) {
      imgEl.style.transform = "scale(1)";
    } else {
      imgEl.style.transform = `translate(${panX}px, ${panY}px) scale(${currentScale})`;
    }
  }

  function updateZoomButton() {
    if (!zoomModeBtn) return;
    if (isFitMode) {
      zoomModeBtn.textContent = t("适应窗口", "Fit");
    } else {
      const baseWidth = (imgEl && imgEl.offsetWidth) ? imgEl.offsetWidth : 1;
      const nw = (imgEl && imgEl.naturalWidth) ? imgEl.naturalWidth : baseWidth;
      const pct = Math.max(1, Math.round((baseWidth * currentScale / nw) * 100));
      zoomModeBtn.textContent = `${pct}%`;
    }
  }

  function updateL10n() {
    if (!backdropEl) return;
    const imgBadge = backdropEl.querySelector(".folio-lightbox-header-left .folio-lightbox-capsule span");
    if (imgBadge && !imgBadge.classList.contains("folio-lightbox-pager-text")) {
      imgBadge.textContent = t("图像", "Image");
    }
    const prevBtn = backdropEl.querySelector('[data-action="prev"]');
    if (prevBtn) prevBtn.title = t("上一张 (←)", "Previous (←)");
    const nextBtn = backdropEl.querySelector('[data-action="next"]');
    if (nextBtn) nextBtn.title = t("下一张 (→)", "Next (→)");
    const zoomOutBtn = backdropEl.querySelector('[data-action="zoom-out"]');
    if (zoomOutBtn) zoomOutBtn.title = t("缩小 (−)", "Zoom Out (−)");
    if (zoomModeBtn) {
      zoomModeBtn.title = t("适应窗口 / 100%", "Fit Window / 100%");
      if (isFitMode) {
        zoomModeBtn.textContent = t("适应窗口", "Fit");
      }
    }
    const zoomInBtn = backdropEl.querySelector('[data-action="zoom-in"]');
    if (zoomInBtn) zoomInBtn.title = t("放大 (+)", "Zoom In (+)");
    const openExtBtn = backdropEl.querySelector('[data-action="open-external"]');
    if (openExtBtn) {
      openExtBtn.title = t("在外部或系统浏览器中打开", "Open in External Browser");
      const span = openExtBtn.querySelector("span");
      if (span) span.textContent = t("打开", "Open");
    }
    const downloadBtn = backdropEl.querySelector('[data-action="download"]');
    if (downloadBtn) downloadBtn.title = t("保存图片...", "Save Image...");
    const closeBtn = backdropEl.querySelector('[data-action="close"]');
    if (closeBtn) closeBtn.title = t("关闭 (Esc)", "Close (Esc)");
  }

  if (window.__folioL10n && typeof window.__folioL10n.onChange === "function") {
    window.__folioL10n.onChange(updateL10n);
  }

  function openExternal() {
    if (currentIndex < 0 || currentIndex >= imageList.length) return;
    const currentImg = imageList[currentIndex];
    const src = currentImg ? (currentImg.getAttribute("src") || currentImg.src) : "";
    const utils = window.__folioInternal.utils;
    if (src && utils && utils.postToSwift) {
      utils.postToSwift({ type: "openImageExternal", src: src });
    }
  }

  function downloadImage() {
    if (currentIndex < 0 || currentIndex >= imageList.length) return;
    const currentImg = imageList[currentIndex];
    const src = currentImg ? (currentImg.getAttribute("src") || currentImg.src) : "";
    const alt = currentImg ? (currentImg.getAttribute("alt") || "") : "";
    const utils = window.__folioInternal.utils;
    if (src && utils && utils.postToSwift) {
      utils.postToSwift({ type: "downloadImage", src: src, suggestedName: alt });
    }
  }

  window.__folioInternal.lightbox = {
    init: initLightbox,
    open: openLightbox,
    close: closeLightbox,
    isOpen: isOpen
  };

  // Auto initialize when DOM is ready
  if (document.readyState === "loading") {
    document.addEventListener("DOMContentLoaded", () => {
      initLightbox(getOrCreateShadowRoot());
    });
  } else {
    setTimeout(() => {
      initLightbox(getOrCreateShadowRoot());
    }, 0);
  }
})();
