/**
 * folio-image-editor.js - In-Place Image Selection, Replacement, Resizing, Alt Text & Removal
 */
(function() {
  "use strict";

  window.__folioInternal = window.__folioInternal || {};

  function t(zh, en) {
    return window.__folioL10n ? window.__folioL10n.t(zh, en) : en;
  }

  let toolbarEl = null;
  let altPopoverEl = null;
  let outlineEl = null;
  let activeImg = null;
  let isInitialized = false;

  function initImageEditor(shadow) {
    if (isInitialized) return;
    isInitialized = true;

    const ICONS = window.__folioInternal.ICONS || {};
    const imgIcon = ICONS.image ? ICONS.image + " " : "";
    const trashIcon = ICONS.trash ? ICONS.trash + " " : "";
    const checkIcon = ICONS.check || "✓";

    // 1. Inject internal styles for image editor into Shadow DOM
    const styleEl = document.createElement("style");
    styleEl.textContent = `
      .folio-image-toolbar {
        position: fixed;
        display: flex;
        align-items: center;
        gap: 4px;
        height: 40px;
        padding: 5px 10px;
        background: var(--folio-surface, rgba(255, 255, 255, 0.84));
        -webkit-backdrop-filter: var(--folio-blur, blur(24px) saturate(190%));
        backdrop-filter: var(--folio-blur, blur(24px) saturate(190%));
        border: 1px solid var(--folio-border, rgba(0, 0, 0, 0.08));
        box-shadow: var(--folio-shadow-bar, 0 8px 24px rgba(0, 0, 0, 0.08)), inset 0 0.5px 0 var(--folio-highlight-edge, rgba(255, 255, 255, 0.85));
        border-radius: 11px;
        z-index: 10000;
        pointer-events: auto;
        user-select: none;
        white-space: nowrap;
      }

      .folio-image-toolbar .folio-divider {
        margin: 0 4px;
        height: 18px;
        flex-shrink: 0;
      }

      .folio-image-btn {
        display: inline-flex;
        align-items: center;
        justify-content: center;
        gap: 5px;
        width: auto;
        min-width: 34px;
        height: 28px;
        padding: 0 10px;
        flex-shrink: 0;
        border: none;
        background: transparent;
        border-radius: 7px;
        cursor: pointer;
        color: var(--folio-fg, #1d1d1f);
        font-family: var(--folio-font-ui, -apple-system, BlinkMacSystemFont, "SF Pro Text", "PingFang SC", sans-serif);
        font-size: 12px;
        font-weight: 500;
        white-space: nowrap;
        transition: background-color 120ms ease-out, color 120ms ease-out, transform 90ms ease-out;
      }

      .folio-image-btn:hover {
        background: var(--folio-hover, rgba(0, 0, 0, 0.06));
      }

      .folio-image-btn:active {
        transform: scale(0.97);
      }

      .folio-image-btn.active {
        background: var(--folio-active-bg, rgba(0, 122, 255, 0.14));
        color: var(--folio-accent, #007aff);
      }

      .folio-image-btn.folio-btn-danger:hover {
        color: var(--folio-danger, #ff3b30);
        background: rgba(255, 59, 48, 0.12);
      }

      .folio-image-outline {
        position: fixed;
        border: 2px solid var(--folio-accent, #007aff);
        border-radius: 2px;
        pointer-events: none;
        box-sizing: border-box;
        z-index: 9999;
        transition: all 80ms ease-out;
      }

      .folio-image-alt-popover {
        position: fixed;
        display: flex;
        align-items: center;
        gap: 6px;
        width: 280px;
        height: 38px;
        padding: 4px 6px;
        background: var(--folio-surface, rgba(255, 255, 255, 0.78));
        -webkit-backdrop-filter: var(--folio-blur, blur(24px) saturate(190%));
        backdrop-filter: var(--folio-blur, blur(24px) saturate(190%));
        border: 1px solid var(--folio-border, rgba(0, 0, 0, 0.08));
        box-shadow: var(--folio-shadow-menu, 0 16px 40px rgba(0, 0, 0, 0.12)), inset 0 0.5px 0 var(--folio-highlight-edge, rgba(255, 255, 255, 0.85));
        border-radius: var(--folio-radius-md, 9px);
        z-index: 10001;
        pointer-events: auto;
      }

      .folio-image-alt-input {
        flex: 1;
        height: 28px;
        padding: 0 8px;
        border: 1px solid var(--folio-border, rgba(0, 0, 0, 0.08));
        border-radius: var(--folio-radius-sm, 6px);
        background: transparent;
        color: var(--folio-fg, #1d1d1f);
        font-family: var(--folio-font-ui, -apple-system, BlinkMacSystemFont, "SF Pro Text", "PingFang SC", sans-serif);
        font-size: 12px;
        outline: none;
      }

      .folio-image-alt-input:focus {
        border-color: var(--folio-accent, #007aff);
        box-shadow: 0 0 0 2px var(--folio-active-bg, rgba(0, 122, 255, 0.14));
      }
    `;
    shadow.appendChild(styleEl);

    // 2. Outline Element (thin blue border wrapping image inside Shadow DOM, zero DOM pollution)
    outlineEl = document.createElement("div");
    outlineEl.className = "folio-image-outline";
    outlineEl.style.display = "none";
    shadow.appendChild(outlineEl);

    // 3. Floating Toolbar Element
    toolbarEl = document.createElement("div");
    toolbarEl.className = "folio-image-toolbar folio-animated-pop";
    toolbarEl.style.display = "none";
    toolbarEl.innerHTML = `
      <button class="folio-image-btn" data-img-action="preview" title="${t("应用内放大预览", "Preview Zoom")}">${t("放大", "Zoom")}</button>
      <div class="folio-divider"></div>
      <button class="folio-image-btn" data-img-action="replace" title="${t("替换图片", "Replace Image")}">${imgIcon}${t("替换", "Replace")}</button>
      <div class="folio-divider"></div>
      <button class="folio-image-btn" data-img-action="w50" title="${t("宽度 50%", "Width 50%")}">50%</button>
      <button class="folio-image-btn" data-img-action="w75" title="${t("宽度 75%", "Width 75%")}">75%</button>
      <button class="folio-image-btn" data-img-action="w100" title="${t("宽度 100%", "Width 100%")}">100%</button>
      <div class="folio-divider"></div>
      <button class="folio-image-btn" data-img-action="alt" title="${t("编辑说明文字 (Alt)", "Edit Alt Text")}">Alt</button>
      <button class="folio-image-btn" data-img-action="exportPNG" title="${t("导出透明 PNG", "Export Transparent PNG")}">${t("导出 PNG", "Export PNG")}</button>
      <div class="folio-divider"></div>
      <button class="folio-image-btn folio-btn-danger" data-img-action="delete" title="${t("删除图片", "Delete Image")}">${trashIcon}${t("删除", "Delete")}</button>
    `;

    toolbarEl.addEventListener("mousedown", (e) => {
      e.preventDefault();
    });

    toolbarEl.addEventListener("click", handleToolbarClick);
    shadow.appendChild(toolbarEl);

    // 4. Inline Alt Popover Element
    altPopoverEl = document.createElement("div");
    altPopoverEl.className = "folio-image-alt-popover folio-animated-pop";
    altPopoverEl.style.display = "none";
    altPopoverEl.innerHTML = `
      <input type="text" class="folio-image-alt-input" placeholder="${t("输入图片描述 (Alt)，回车确认", "Enter image alt text, press Enter to confirm")}">
      <button class="folio-image-btn folio-image-alt-confirm" title="${t("确认", "Confirm")}">${checkIcon}</button>
    `;

    altPopoverEl.addEventListener("mousedown", (e) => {
      e.stopPropagation();
    });

    const altInput = altPopoverEl.querySelector(".folio-image-alt-input");
    const confirmBtn = altPopoverEl.querySelector(".folio-image-alt-confirm");

    if (confirmBtn) {
      confirmBtn.addEventListener("mousedown", (e) => {
        e.preventDefault();
      });
      confirmBtn.addEventListener("click", (e) => {
        e.preventDefault();
        confirmAltText();
      });
    }

    if (altInput) {
      altInput.addEventListener("keydown", (e) => {
        if (e.key === "Enter") {
          e.preventDefault();
          confirmAltText();
        } else if (e.key === "Escape") {
          e.preventDefault();
          altPopoverEl.style.display = "none";
        }
      });
    }

    shadow.appendChild(altPopoverEl);

    // 5. Global Listeners
    document.addEventListener("click", handleDocumentClick);
    window.addEventListener("scroll", handleScroll, { passive: true });
    document.addEventListener("keydown", handleKeyDown);
    window.addEventListener("resize", handleResize, { passive: true });
  }

  function updateL10n() {
    const ICONS = window.__folioInternal.ICONS || {};
    const imgIcon = ICONS.image ? ICONS.image + " " : "";
    const trashIcon = ICONS.trash ? ICONS.trash + " " : "";
    const checkIcon = ICONS.check || "✓";

    if (toolbarEl) {
      const previewBtn = toolbarEl.querySelector('[data-img-action="preview"]');
      if (previewBtn) {
        previewBtn.title = t("应用内放大预览", "Preview Zoom");
        previewBtn.textContent = t("放大", "Zoom");
      }
      const replaceBtn = toolbarEl.querySelector('[data-img-action="replace"]');
      if (replaceBtn) {
        replaceBtn.title = t("替换图片", "Replace Image");
        replaceBtn.innerHTML = `${imgIcon}${t("替换", "Replace")}`;
      }
      const w50Btn = toolbarEl.querySelector('[data-img-action="w50"]');
      if (w50Btn) w50Btn.title = t("宽度 50%", "Width 50%");
      const w75Btn = toolbarEl.querySelector('[data-img-action="w75"]');
      if (w75Btn) w75Btn.title = t("宽度 75%", "Width 75%");
      const w100Btn = toolbarEl.querySelector('[data-img-action="w100"]');
      if (w100Btn) w100Btn.title = t("宽度 100%", "Width 100%");
      const altBtn = toolbarEl.querySelector('[data-img-action="alt"]');
      if (altBtn) altBtn.title = t("编辑说明文字 (Alt)", "Edit Alt Text");
      const exportBtn = toolbarEl.querySelector('[data-img-action="exportPNG"]');
      if (exportBtn) {
        exportBtn.title = t("导出透明 PNG", "Export Transparent PNG");
        exportBtn.textContent = t("导出 PNG", "Export PNG");
      }
      const delBtn = toolbarEl.querySelector('[data-img-action="delete"]');
      if (delBtn) {
        delBtn.title = t("删除图片", "Delete Image");
        delBtn.innerHTML = `${trashIcon}${t("删除", "Delete")}`;
      }
    }
    if (altPopoverEl) {
      const altInput = altPopoverEl.querySelector(".folio-image-alt-input");
      if (altInput) altInput.placeholder = t("输入图片描述 (Alt)，回车确认", "Enter image alt text, press Enter to confirm");
      const confirmBtn = altPopoverEl.querySelector(".folio-image-alt-confirm");
      if (confirmBtn) confirmBtn.title = t("确认", "Confirm");
    }
  }

  if (window.__folioL10n && typeof window.__folioL10n.onChange === "function") {
    window.__folioL10n.onChange(updateL10n);
  }

  function handleToolbarClick(e) {
    const btn = e.target.closest("[data-img-action]");
    if (!btn || !activeImg) return;
    const action = btn.getAttribute("data-img-action");
    const utils = window.__folioInternal.utils;

    switch (action) {
      case "preview":
        if (window.__folioInternal.lightbox && typeof window.__folioInternal.lightbox.open === "function") {
          window.__folioInternal.lightbox.open(activeImg);
          hide();
        }
        break;

      case "replace":
        if (utils && utils.postToSwift) {
          utils.postToSwift({ type: "requestImageReplace" });
        }
        break;

      case "w50":
        activeImg.style.width = "50%";
        activeImg.style.height = "auto";
        updateButtonStates();
        updatePositions();
        reportContentChanged();
        break;

      case "w75":
        activeImg.style.width = "75%";
        activeImg.style.height = "auto";
        updateButtonStates();
        updatePositions();
        reportContentChanged();
        break;

      case "w100":
        activeImg.style.width = "100%";
        activeImg.style.height = "auto";
        updateButtonStates();
        updatePositions();
        reportContentChanged();
        break;

      case "alt":
        toggleAltPopover();
        break;

      case "exportPNG": {
        const rect = activeImg.getBoundingClientRect();
        if (utils && utils.postToSwift) {
          utils.postToSwift({
            type: "exportElementPNG",
            x: rect.left,
            y: rect.top,
            width: rect.width,
            height: rect.height
          });
        }
        break;
      }

      case "delete":
        if (activeImg) {
          const parent = activeImg.parentElement;
          activeImg.remove();
          activeImg = null;
          if (parent && parent.tagName === "A") {
            const hasText = parent.textContent && parent.textContent.trim().length > 0;
            const hasOtherChildren = parent.children.length > 0;
            if (!hasText && !hasOtherChildren) {
              parent.remove();
            }
          }
          hide();
          reportContentChanged();
        }
        break;
    }
  }

  function handleDocumentClick(e) {
    const utils = window.__folioInternal.utils;
    if (!utils || !utils.isEditMode()) {
      hide();
      return;
    }

    // Ignore clicks originated from inside the Shadow UI root
    if (e.target && (e.target.id === "__folio_ui_root__" || (e.target.closest && e.target.closest("#__folio_ui_root__")))) {
      return;
    }

    const path = e.composedPath ? e.composedPath() : [];
    for (let i = 0; i < path.length; i++) {
      const node = path[i];
      if (node === toolbarEl || node === altPopoverEl || node === outlineEl || (node && node.id === "__folio_ui_root__")) {
        return;
      }
    }

    const target = e.target;
    if (target && target.tagName === "IMG" && document.body && document.body.contains(target)) {
      e.preventDefault();
      selectImage(target);
    } else {
      hide();
    }
  }

  function handleScroll() {
    hide();
  }

  function handleKeyDown(e) {
    if (e.key === "Escape" || e.keyCode === 27) {
      if (activeImg || (toolbarEl && toolbarEl.style.display !== "none")) {
        hide();
      }
    }
  }

  function handleResize() {
    if (activeImg && toolbarEl && toolbarEl.style.display !== "none") {
      updatePositions();
    }
  }

  function selectImage(img) {
    activeImg = img;
    updateButtonStates();
    updatePositions();
  }

  function updateButtonStates() {
    if (!toolbarEl || !activeImg) return;
    const w = activeImg.style.width;

    const w50Btn = toolbarEl.querySelector('[data-img-action="w50"]');
    const w75Btn = toolbarEl.querySelector('[data-img-action="w75"]');
    const w100Btn = toolbarEl.querySelector('[data-img-action="w100"]');

    if (w50Btn) w50Btn.classList.toggle("active", w === "50%");
    if (w75Btn) w75Btn.classList.toggle("active", w === "75%");
    if (w100Btn) w100Btn.classList.toggle("active", w === "100%");
  }

  function updatePositions() {
    if (!activeImg || !toolbarEl) return;

    const rect = activeImg.getBoundingClientRect();
    if (rect.width === 0 && rect.height === 0) {
      hide();
      return;
    }

    // Update outline element
    if (outlineEl) {
      outlineEl.style.left = `${rect.left}px`;
      outlineEl.style.top = `${rect.top}px`;
      outlineEl.style.width = `${rect.width}px`;
      outlineEl.style.height = `${rect.height}px`;
      outlineEl.style.display = "block";
    }

    // Show and position toolbar
    toolbarEl.style.display = "flex";

    const tbHeight = toolbarEl.offsetHeight || 40;
    let top = rect.top - tbHeight - 10;
    if (rect.top < 54) {
      top = rect.bottom + 10;
    }

    const tbWidth = toolbarEl.offsetWidth || 460;
    let left = rect.left + (rect.width - tbWidth) / 2;
    left = Math.max(8, Math.min(left, window.innerWidth - tbWidth - 8));

    toolbarEl.style.left = `${left}px`;
    toolbarEl.style.top = `${top}px`;

    if (altPopoverEl && altPopoverEl.style.display !== "none") {
      positionAltPopover();
    }
  }

  function toggleAltPopover() {
    if (!altPopoverEl || !activeImg) return;

    if (altPopoverEl.style.display !== "none") {
      altPopoverEl.style.display = "none";
      return;
    }

    const altInput = altPopoverEl.querySelector(".folio-image-alt-input");
    if (altInput) {
      altInput.value = activeImg.getAttribute("alt") || "";
    }

    altPopoverEl.style.display = "flex";
    positionAltPopover();

    if (altInput) {
      setTimeout(() => {
        altInput.focus();
        altInput.select();
      }, 10);
    }
  }

  function positionAltPopover() {
    if (!altPopoverEl || !toolbarEl) return;
    const tbRect = toolbarEl.getBoundingClientRect();
    const popWidth = altPopoverEl.offsetWidth || 280;

    let left = tbRect.left + (tbRect.width - popWidth) / 2;
    left = Math.max(8, Math.min(left, window.innerWidth - popWidth - 8));

    let top = tbRect.bottom + 6;
    if (top + (altPopoverEl.offsetHeight || 38) > window.innerHeight - 8) {
      top = Math.max(8, tbRect.top - (altPopoverEl.offsetHeight || 38) - 6);
    }

    altPopoverEl.style.left = `${left}px`;
    altPopoverEl.style.top = `${top}px`;
  }

  function confirmAltText() {
    if (!activeImg || !altPopoverEl) return;
    const altInput = altPopoverEl.querySelector(".folio-image-alt-input");
    const val = altInput ? altInput.value.trim() : "";

    if (val.length > 0) {
      activeImg.setAttribute("alt", val);
    } else {
      activeImg.removeAttribute("alt");
    }

    altPopoverEl.style.display = "none";
    reportContentChanged();
  }

  function reportContentChanged(isCheckpoint) {
    const utils = window.__folioInternal.utils;
    if (!utils || !utils.postToSwift) return;

    utils.postToSwift({
      type: "contentChanged",
      bodyHTML: typeof utils.getCleanBodyHTML === "function" ? utils.getCleanBodyHTML() : (document.body ? document.body.innerHTML : ""),
      wordCount: typeof utils.calculateWordCount === "function" ? utils.calculateWordCount(document.body ? document.body.innerText : "") : 0,
      isCheckpoint: isCheckpoint !== undefined ? !!isCheckpoint : true
    });
  }

  function hide() {
    activeImg = null;
    if (toolbarEl) toolbarEl.style.display = "none";
    if (altPopoverEl) altPopoverEl.style.display = "none";
    if (outlineEl) outlineEl.style.display = "none";
    if (toolbarEl) {
      const btns = toolbarEl.querySelectorAll(".folio-image-btn");
      btns.forEach((b) => b.classList.remove("active"));
    }
  }

  function isImageLink(url) {
    if (!url || typeof url !== "string") return false;
    const trimmed = url.trim().toLowerCase();
    if (trimmed.startsWith("data:image/")) return true;
    const clean = trimmed.split("?")[0].split("#")[0];
    const last = clean.split("/").pop() || "";
    const dotIdx = last.lastIndexOf(".");
    if (dotIdx === -1) return false;
    const ext = last.substring(dotIdx + 1);
    const valid = ["png", "jpg", "jpeg", "gif", "webp", "svg", "avif", "bmp"];
    return valid.includes(ext);
  }

  function replaceActiveImage(newSrc) {
    if (activeImg && newSrc && typeof newSrc === "string" && newSrc.trim().length > 0) {
      const trimmedNewSrc = newSrc.trim();
      const oldSrc = activeImg.getAttribute("src") || activeImg.src || "";
      const parent = activeImg.parentElement;

      activeImg.setAttribute("src", trimmedNewSrc);

      if (parent && parent.tagName === "A") {
        const href = parent.getAttribute("href") || "";
        if (href === oldSrc || isImageLink(href)) {
          parent.setAttribute("href", trimmedNewSrc);
        }
      }

      hide();
      reportContentChanged(true);
    }
  }

  window.__folioInternal.imageEditor = {
    init: initImageEditor,
    replaceActiveImage: replaceActiveImage,
    hide: hide
  };
})();
