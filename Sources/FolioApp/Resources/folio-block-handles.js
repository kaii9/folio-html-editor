/**
 * folio-block-handles.js - Block Hover Handles (+ and ::), Block Menu, and Drag-and-Drop Reordering
 */
(function() {
  "use strict";

  window.__folioInternal = window.__folioInternal || {};

  function t(zh, en) {
    return window.__folioL10n ? window.__folioL10n.t(zh, en) : en;
  }

  let handleEl = null;
  let blockMenuEl = null;
  let dragIndicatorEl = null;
  let currentHoveredBlock = null;
  let hideHandleTimer = null;

  function initBlockHandles(shadow) {
    const ICONS = window.__folioInternal.ICONS;
    const utils = window.__folioInternal.utils;

    // 1. Block Handles (+ and ::)
    handleEl = document.createElement("div");
    handleEl.className = "folio-block-handle";
    handleEl.style.display = "none";
    handleEl.innerHTML = `
      <button class="folio-handle-btn folio-plus-btn" title="${t("在下方插入块 (+)", "Insert block below (+)")}">${ICONS.plus}</button>
      <button class="folio-handle-btn folio-drag-btn" title="${t("拖拽排序 / 点击管理块", "Drag to move / Click for options")}">${ICONS.drag}</button>
    `;

    handleEl.addEventListener("mouseenter", () => {
      if (hideHandleTimer) clearTimeout(hideHandleTimer);
    });

    handleEl.addEventListener("mouseleave", () => {
      scheduleHideHandle();
    });

    // Plus button: Open slash menu below block
    const plusBtn = handleEl.querySelector(".folio-plus-btn");
    plusBtn.addEventListener("click", (e) => {
      e.stopPropagation();
      if (!currentHoveredBlock) return;
      if (window.__folioInternal.slashMenu) {
        window.__folioInternal.slashMenu.openAtBlock(currentHoveredBlock);
      }
    });

    // Drag button: click to open block menu, drag to reorder
    const dragBtn = handleEl.querySelector(".folio-drag-btn");
    dragBtn.addEventListener("click", (e) => {
      e.stopPropagation();
      if (didDrag) {
        didDrag = false;
        return;
      }
      toggleBlockMenu();
    });

    setupBlockDrag(dragBtn);
    shadow.appendChild(handleEl);

    // Keyboard Shortcuts for Block Actions: ⌥↑ / ⌥↓ / ⌘D / ⇧⌘⌫
    document.addEventListener("keydown", (e) => {
      if (e.key === "Escape" && blockMenuEl && blockMenuEl.style.display !== "none") {
        e.preventDefault();
        hideBlockMenu();
        return;
      }

      if (!window.__folioInternal.utils.isEditMode()) return;
      const sel = window.getSelection();
      if (!sel || !sel.anchorNode) return;
      const block = window.__folioInternal.utils.findClosestBlock(sel.anchorNode);
      if (!block) return;

      if (e.altKey && !e.metaKey && !e.ctrlKey) {
        if (e.key === "ArrowUp") {
          e.preventDefault();
          currentHoveredBlock = block;
          handleBlockAction("moveUp");
        } else if (e.key === "ArrowDown") {
          e.preventDefault();
          currentHoveredBlock = block;
          handleBlockAction("moveDown");
        }
      } else if ((e.metaKey || e.ctrlKey) && !e.altKey) {
        if (!e.shiftKey && e.key.toLowerCase() === "d") {
          e.preventDefault();
          currentHoveredBlock = block;
          handleBlockAction("duplicate");
        } else if (e.shiftKey && e.key === "Backspace") {
          e.preventDefault();
          currentHoveredBlock = block;
          handleBlockAction("delete");
        }
      }
    });

    // 2. Block Action Context Menu
    blockMenuEl = document.createElement("div");
    blockMenuEl.className = "folio-block-menu folio-animated-pop";
    blockMenuEl.style.display = "none";
    blockMenuEl.innerHTML = `
      <div class="folio-block-menu-quick-row">
        <button class="folio-quick-btn" data-tag="H1">H1</button>
        <button class="folio-quick-btn" data-tag="H2">H2</button>
        <button class="folio-quick-btn" data-tag="H3">H3</button>
        <button class="folio-quick-btn" data-tag="P">P</button>
        <button class="folio-quick-btn" data-tag="BLOCKQUOTE">❝</button>
      </div>
      <div class="folio-block-menu-item" data-action="moveUp">
        <span>${t("上移块", "Move Up")}</span><span class="folio-block-shortcut">⌥↑</span>
      </div>
      <div class="folio-block-menu-item" data-action="moveDown">
        <span>${t("下移块", "Move Down")}</span><span class="folio-block-shortcut">⌥↓</span>
      </div>
      <div class="folio-block-menu-item" data-action="duplicate">
        <span>${t("复制块", "Duplicate")}</span><span class="folio-block-shortcut">⌘D</span>
      </div>
      <div class="folio-divider" style="width: 100%; height: 1px; margin: 4px 0;"></div>
      <div class="folio-block-menu-item danger" data-action="delete">
        <span>${t("删除块", "Delete")}</span><span class="folio-block-shortcut">⇧⌘⌫</span>
      </div>
    `;

    blockMenuEl.addEventListener("click", (e) => {
      e.stopPropagation();
      const quickBtn = e.target.closest(".folio-quick-btn");
      if (quickBtn) {
        convertCurrentBlock(quickBtn.getAttribute("data-tag"));
        hideBlockMenu();
        return;
      }

      const item = e.target.closest(".folio-block-menu-item");
      if (!item) return;
      const action = item.getAttribute("data-action");
      handleBlockAction(action);
      hideBlockMenu();
    });

    shadow.appendChild(blockMenuEl);

    // 3. Drag Indicator Blue Line
    dragIndicatorEl = document.createElement("div");
    dragIndicatorEl.className = "folio-drag-indicator";
    dragIndicatorEl.style.display = "none";
    shadow.appendChild(dragIndicatorEl);

    // Mousemove listener over document body
    document.addEventListener("mousemove", handleDocumentMouseMove);
    document.addEventListener("click", (e) => {
      if (!e.target.closest || !e.target.closest(".folio-block-menu")) {
        hideBlockMenu();
      }
    });

    window.addEventListener("scroll", () => {
      hideBlockMenu();
      updateHandlePosition();
    }, { passive: true });
  }

  function updateL10n() {
    if (handleEl) {
      const plusBtn = handleEl.querySelector(".folio-plus-btn");
      if (plusBtn) plusBtn.title = t("在下方插入块 (+)", "Insert block below (+)");
      const dragBtn = handleEl.querySelector(".folio-drag-btn");
      if (dragBtn) dragBtn.title = t("拖拽排序 / 点击管理块", "Drag to move / Click for options");
    }
    if (blockMenuEl) {
      const moveUpSpan = blockMenuEl.querySelector('[data-action="moveUp"] span:first-child');
      if (moveUpSpan) moveUpSpan.textContent = t("上移块", "Move Up");
      const moveDownSpan = blockMenuEl.querySelector('[data-action="moveDown"] span:first-child');
      if (moveDownSpan) moveDownSpan.textContent = t("下移块", "Move Down");
      const dupSpan = blockMenuEl.querySelector('[data-action="duplicate"] span:first-child');
      if (dupSpan) dupSpan.textContent = t("复制块", "Duplicate");
      const delSpan = blockMenuEl.querySelector('[data-action="delete"] span:first-child');
      if (delSpan) delSpan.textContent = t("删除块", "Delete");
    }
  }

  if (window.__folioL10n && typeof window.__folioL10n.onChange === "function") {
    window.__folioL10n.onChange(updateL10n);
  }

  function handleDocumentMouseMove(e) {
    if (!window.__folioInternal.utils.isEditMode()) return;

    const block = window.__folioInternal.utils.findClosestBlock(e.target);
    if (block) {
      if (hideHandleTimer) clearTimeout(hideHandleTimer);
      currentHoveredBlock = block;
      updateHandlePosition();
      handleEl.style.display = "flex";
      handleEl.classList.add("visible");
    } else {
      scheduleHideHandle();
    }
  }

  function scheduleHideHandle() {
    if (hideHandleTimer) clearTimeout(hideHandleTimer);
    hideHandleTimer = setTimeout(() => {
      if (handleEl) {
        handleEl.classList.remove("visible");
        handleEl.style.display = "none";
      }
    }, 180); // 180ms hover bridge delay per Section 4.3 2
  }

  function updateHandlePosition() {
    if (!currentHoveredBlock || !handleEl) return;

    const rect = currentHoveredBlock.getBoundingClientRect();
    if (rect.width === 0 && rect.height === 0) return;

    let left = rect.left - 44;
    let top = rect.top + Math.min(4, Math.max(0, (rect.height - 22) / 2));

    // Flip rule: if rect.left < 48px, position above top-left of block
    if (rect.left < 48) {
      left = Math.max(6, rect.left + 4);
      top = Math.max(6, rect.top - 26);
    }

    handleEl.style.left = `${left}px`;
    handleEl.style.top = `${top}px`;
  }

  function toggleBlockMenu() {
    if (!currentHoveredBlock || !blockMenuEl) return;
    if (blockMenuEl.style.display === "block") {
      hideBlockMenu();
      return;
    }

    const rect = currentHoveredBlock.getBoundingClientRect();
    blockMenuEl.style.display = "block";
    const menuWidth = 196;
    let left = Math.max(8, Math.min(rect.left - 10, window.innerWidth - menuWidth - 8));
    let top = rect.top < 60 ? rect.bottom + 6 : rect.top + 24;

    blockMenuEl.style.left = `${left}px`;
    blockMenuEl.style.top = `${top}px`;
  }

  function hideBlockMenu() {
    if (blockMenuEl) blockMenuEl.style.display = "none";
  }

  function handleBlockAction(action) {
    if (!currentHoveredBlock) return;
    const parent = currentHoveredBlock.parentElement;
    if (!parent) return;

    const utils = window.__folioInternal.utils;

    switch (action) {
      case "moveUp":
        if (currentHoveredBlock.previousElementSibling) {
          parent.insertBefore(currentHoveredBlock, currentHoveredBlock.previousElementSibling);
          currentHoveredBlock.scrollIntoView({ behavior: "smooth", block: "nearest" });
        }
        break;
      case "moveDown":
        if (currentHoveredBlock.nextElementSibling) {
          parent.insertBefore(currentHoveredBlock.nextElementSibling, currentHoveredBlock);
          currentHoveredBlock.scrollIntoView({ behavior: "smooth", block: "nearest" });
        }
        break;
      case "duplicate":
        const clone = currentHoveredBlock.cloneNode(true);
        parent.insertBefore(clone, currentHoveredBlock.nextElementSibling);
        clone.scrollIntoView({ behavior: "smooth", block: "nearest" });
        break;
      case "delete":
        currentHoveredBlock.remove();
        currentHoveredBlock = null;
        if (handleEl) handleEl.style.display = "none";
        break;
    }

    utils.postToSwift({
      type: "contentChanged",
      bodyHTML: utils.getCleanBodyHTML(),
      wordCount: utils.calculateWordCount(document.body.innerText),
      isCheckpoint: true
    });
  }

  function convertCurrentBlock(newTag) {
    if (!currentHoveredBlock) return;
    const newEl = document.createElement(newTag);
    newEl.innerHTML = currentHoveredBlock.innerHTML;

    // Preserve original classes and ID if any
    if (currentHoveredBlock.className) newEl.className = currentHoveredBlock.className;
    if (currentHoveredBlock.id) newEl.id = currentHoveredBlock.id;

    currentHoveredBlock.parentNode.replaceChild(newEl, currentHoveredBlock);
    currentHoveredBlock = newEl;

    const utils = window.__folioInternal.utils;
    utils.postToSwift({
      type: "contentChanged",
      bodyHTML: utils.getCleanBodyHTML(),
      wordCount: utils.calculateWordCount(document.body.innerText),
      isCheckpoint: true
    });
  }

  // MARK: - Drag and Drop Block Reordering
  let didDrag = false;
  function setupBlockDrag(dragBtn) {
    let isDragging = false;
    let draggedBlock = null;
    let targetDropSibling = null;
    let dropPosition = "before"; // 'before' or 'after'
    let startX = 0, startY = 0;

    dragBtn.addEventListener("mousedown", (e) => {
      if (!currentHoveredBlock) return;
      isDragging = true;
      didDrag = false;
      startX = e.clientX;
      startY = e.clientY;
      draggedBlock = currentHoveredBlock;
      document.body.style.userSelect = "none";
    });

    document.addEventListener("mousemove", (e) => {
      if (!isDragging || !draggedBlock) return;

      if (Math.hypot(e.clientX - startX, e.clientY - startY) > 3) {
        didDrag = true;
      }

      const overEl = document.elementFromPoint(e.clientX, e.clientY);
      const targetBlock = window.__folioInternal.utils.findClosestBlock(overEl);

      if (targetBlock && targetBlock !== draggedBlock && !draggedBlock.contains(targetBlock)) {
        targetDropSibling = targetBlock;
        const rect = targetBlock.getBoundingClientRect();
        const midY = rect.top + rect.height / 2;

        dragIndicatorEl.style.display = "block";
        dragIndicatorEl.style.width = `${rect.width}px`;
        dragIndicatorEl.style.left = `${rect.left}px`;

        if (e.clientY < midY) {
          dropPosition = "before";
          dragIndicatorEl.style.top = `${rect.top}px`;
        } else {
          dropPosition = "after";
          dragIndicatorEl.style.top = `${rect.bottom}px`;
        }
      }
    });

    document.addEventListener("mouseup", () => {
      if (!isDragging) return;
      isDragging = false;
      document.body.style.userSelect = "";
      dragIndicatorEl.style.display = "none";

      if (draggedBlock && targetDropSibling && targetDropSibling.parentElement) {
        if (dropPosition === "before") {
          targetDropSibling.parentElement.insertBefore(draggedBlock, targetDropSibling);
        } else {
          targetDropSibling.parentElement.insertBefore(draggedBlock, targetDropSibling.nextElementSibling);
        }

        const utils = window.__folioInternal.utils;
        utils.postToSwift({
          type: "contentChanged",
          bodyHTML: utils.getCleanBodyHTML(),
          wordCount: utils.calculateWordCount(document.body.innerText),
          isCheckpoint: true
        });
      }

      draggedBlock = null;
      targetDropSibling = null;
    });
  }

  window.__folioInternal.blockHandles = {
    init: initBlockHandles,
    getCurrentBlock: function() { return currentHoveredBlock; }
  };
})();
