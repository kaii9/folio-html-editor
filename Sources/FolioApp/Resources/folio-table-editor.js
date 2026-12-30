/**
 * folio-table-editor.js - In-Place Table Editing, Toolbar Strip & Tab Navigation
 */
(function() {
  "use strict";

  window.__folioInternal = window.__folioInternal || {};

  function t(zh, en) {
    return window.__folioL10n ? window.__folioL10n.t(zh, en) : en;
  }

  let tableToolbarEl = null;
  let activeTable = null;
  let activeCell = null;

  function initTableEditor(shadow) {
    const ICONS = window.__folioInternal.ICONS;

    tableToolbarEl = document.createElement("div");
    tableToolbarEl.className = "folio-table-toolbar folio-animated-pop";
    tableToolbarEl.style.display = "none";

    tableToolbarEl.innerHTML = `
      <button class="folio-table-btn" data-action="addRowAbove" title="${t("在上方插入行", "Insert Row Above")}">${ICONS.addRowAbove} ${t("上行", "Row Above")}</button>
      <button class="folio-table-btn" data-action="addRowBelow" title="${t("在下方插入行", "Insert Row Below")}">${ICONS.addRowBelow} ${t("下行", "Row Below")}</button>
      <button class="folio-table-btn" data-action="deleteRow" title="${t("删除当前行", "Delete Current Row")}">${ICONS.deleteRow} ${t("删行", "Delete Row")}</button>
      <div class="folio-divider"></div>
      <button class="folio-table-btn" data-action="addColLeft" title="${t("在左侧插入列", "Insert Column Left")}">${ICONS.addColLeft} ${t("左列", "Col Left")}</button>
      <button class="folio-table-btn" data-action="addColRight" title="${t("在右侧插入列", "Insert Column Right")}">${ICONS.addColRight} ${t("右列", "Col Right")}</button>
      <button class="folio-table-btn" data-action="deleteCol" title="${t("删除当前列", "Delete Current Column")}">${ICONS.deleteCol} ${t("删列", "Delete Col")}</button>
      <div class="folio-divider"></div>
      <button class="folio-table-btn" data-action="toggleHeader" title="${t("切换第一行为表头", "Toggle Header Row")}">${ICONS.toggleHeader} ${t("表头", "Header")}</button>
    `;

    tableToolbarEl.addEventListener("mousedown", (e) => {
      e.preventDefault();
    });

    tableToolbarEl.addEventListener("click", (e) => {
      const btn = e.target.closest(".folio-table-btn");
      if (!btn || btn.disabled) return;
      const action = btn.getAttribute("data-action");
      performTableAction(action);
    });

    shadow.appendChild(tableToolbarEl);

    // Track active table cell
    document.addEventListener("selectionchange", inspectTableSelection);
    document.addEventListener("click", inspectTableSelection);
    window.addEventListener("scroll", updateTableToolbarPosition, { passive: true });
  }

  function inspectTableSelection() {
    if (!window.__folioInternal.utils.isEditMode()) {
      hideTableToolbar();
      return;
    }

    const sel = window.getSelection();
    if (!sel || !sel.anchorNode) {
      hideTableToolbar();
      return;
    }

    let node = sel.anchorNode;
    if (node.nodeType === Node.TEXT_NODE) node = node.parentElement;

    const cell = node ? node.closest("td, th") : null;
    const table = cell ? cell.closest("table") : null;

    if (table && cell) {
      activeTable = table;
      activeCell = cell;
      updateTableToolbarPosition();
      updateTableButtonStates();
      tableToolbarEl.style.display = "flex";
    } else {
      hideTableToolbar();
    }
  }

  function updateTableToolbarPosition() {
    if (!activeTable || !tableToolbarEl || tableToolbarEl.style.display === "none") return;

    const rect = activeTable.getBoundingClientRect();
    if (rect.width === 0 && rect.height === 0) return;

    const left = Math.max(8, rect.left);
    const top = Math.max(8, rect.top - 36);

    tableToolbarEl.style.left = `${left}px`;
    tableToolbarEl.style.top = `${top}px`;
  }

  function updateTableButtonStates() {
    if (!activeTable) return;
    const rows = activeTable.querySelectorAll("tr");
    const sampleRow = activeTable.querySelector("tr");
    const cols = sampleRow ? sampleRow.children.length : 1;

    const delRowBtn = tableToolbarEl.querySelector('[data-action="deleteRow"]');
    const delColBtn = tableToolbarEl.querySelector('[data-action="deleteCol"]');

    if (delRowBtn) delRowBtn.disabled = rows.length <= 1;
    if (delColBtn) delColBtn.disabled = cols <= 1;
  }

  function hideTableToolbar() {
    if (tableToolbarEl) tableToolbarEl.style.display = "none";
    activeTable = null;
    activeCell = null;
  }

  // MARK: - Table Actions Implementation
  function copyCellStyle(sourceCell, targetCell) {
    if (!sourceCell || !targetCell) return;
    if (sourceCell.style && sourceCell.style.cssText) {
      targetCell.style.cssText = sourceCell.style.cssText;
    }
    if (sourceCell.className) {
      targetCell.className = sourceCell.className;
    }
  }

  function performTableAction(action) {
    if (!activeTable || !activeCell) return;

    const currentRow = activeCell.closest("tr");
    if (!currentRow) return;

    const tbody = activeTable.querySelector("tbody") || activeTable;
    const cellIndex = Array.from(currentRow.children).indexOf(activeCell);
    const rowIndex = Array.from(activeTable.querySelectorAll("tr")).indexOf(currentRow);
    const colCount = currentRow.children.length;

    switch (action) {
      case "addRowAbove": {
        const newRow = document.createElement("tr");
        for (let i = 0; i < colCount; i++) {
          const td = document.createElement("td");
          td.innerHTML = "<br>";
          const source = (currentRow.children && currentRow.children[i]) || activeCell;
          copyCellStyle(source, td);
          newRow.appendChild(td);
        }
        currentRow.parentNode.insertBefore(newRow, currentRow);
        break;
      }

      case "addRowBelow": {
        const newRow = document.createElement("tr");
        for (let i = 0; i < colCount; i++) {
          const td = document.createElement("td");
          td.innerHTML = "<br>";
          const source = (currentRow.children && currentRow.children[i]) || activeCell;
          copyCellStyle(source, td);
          newRow.appendChild(td);
        }
        currentRow.parentNode.insertBefore(newRow, currentRow.nextElementSibling);
        break;
      }

      case "deleteRow": {
        const rows = activeTable.querySelectorAll("tr");
        if (rows.length > 1) {
          currentRow.remove();
        }
        break;
      }

      case "addColLeft": {
        activeTable.querySelectorAll("tr").forEach((row) => {
          const isHeader = row.parentElement.tagName === "THEAD" || row.querySelector("th");
          const newCell = document.createElement(isHeader ? "th" : "td");
          newCell.innerHTML = "<br>";
          const target = row.children[cellIndex];
          if (target) {
            copyCellStyle(target, newCell);
            row.insertBefore(newCell, target);
          }
        });
        break;
      }

      case "addColRight": {
        activeTable.querySelectorAll("tr").forEach((row) => {
          const isHeader = row.parentElement.tagName === "THEAD" || row.querySelector("th");
          const newCell = document.createElement(isHeader ? "th" : "td");
          newCell.innerHTML = "<br>";
          const target = row.children[cellIndex];
          if (target) {
            copyCellStyle(target, newCell);
            row.insertBefore(newCell, target.nextElementSibling);
          }
        });
        break;
      }

      case "deleteCol": {
        if (colCount > 1) {
          activeTable.querySelectorAll("tr").forEach((row) => {
            const target = row.children[cellIndex];
            if (target) target.remove();
          });
        }
        break;
      }

      case "toggleHeader": {
        const firstRow = activeTable.querySelector("tr");
        if (firstRow) {
          const isTh = firstRow.querySelector("th");
          const newCells = Array.from(firstRow.children).map((c) => {
            const replacement = document.createElement(isTh ? "td" : "th");
            replacement.innerHTML = c.innerHTML;
            copyCellStyle(c, replacement);
            return replacement;
          });
          firstRow.innerHTML = "";
          newCells.forEach((c) => firstRow.appendChild(c));
        }
        break;
      }
    }

    updateTableToolbarPosition();
    updateTableButtonStates();

    const utils = window.__folioInternal.utils;
    utils.postToSwift({
      type: "contentChanged",
      bodyHTML: utils.getCleanBodyHTML(),
      wordCount: utils.calculateWordCount(document.body.innerText),
      isCheckpoint: true
    });
  }

  function updateL10n() {
    if (!tableToolbarEl) return;
    const ICONS = window.__folioInternal.ICONS || {};
    const addRowAboveBtn = tableToolbarEl.querySelector('[data-action="addRowAbove"]');
    if (addRowAboveBtn) {
      addRowAboveBtn.title = t("在上方插入行", "Insert Row Above");
      addRowAboveBtn.innerHTML = `${ICONS.addRowAbove} ${t("上行", "Row Above")}`;
    }
    const addRowBelowBtn = tableToolbarEl.querySelector('[data-action="addRowBelow"]');
    if (addRowBelowBtn) {
      addRowBelowBtn.title = t("在下方插入行", "Insert Row Below");
      addRowBelowBtn.innerHTML = `${ICONS.addRowBelow} ${t("下行", "Row Below")}`;
    }
    const deleteRowBtn = tableToolbarEl.querySelector('[data-action="deleteRow"]');
    if (deleteRowBtn) {
      deleteRowBtn.title = t("删除当前行", "Delete Current Row");
      deleteRowBtn.innerHTML = `${ICONS.deleteRow} ${t("删行", "Delete Row")}`;
    }
    const addColLeftBtn = tableToolbarEl.querySelector('[data-action="addColLeft"]');
    if (addColLeftBtn) {
      addColLeftBtn.title = t("在左侧插入列", "Insert Column Left");
      addColLeftBtn.innerHTML = `${ICONS.addColLeft} ${t("左列", "Col Left")}`;
    }
    const addColRightBtn = tableToolbarEl.querySelector('[data-action="addColRight"]');
    if (addColRightBtn) {
      addColRightBtn.title = t("在右侧插入列", "Insert Column Right");
      addColRightBtn.innerHTML = `${ICONS.addColRight} ${t("右列", "Col Right")}`;
    }
    const deleteColBtn = tableToolbarEl.querySelector('[data-action="deleteCol"]');
    if (deleteColBtn) {
      deleteColBtn.title = t("删除当前列", "Delete Current Column");
      deleteColBtn.innerHTML = `${ICONS.deleteCol} ${t("删列", "Delete Col")}`;
    }
    const toggleHeaderBtn = tableToolbarEl.querySelector('[data-action="toggleHeader"]');
    if (toggleHeaderBtn) {
      toggleHeaderBtn.title = t("切换第一行为表头", "Toggle Header Row");
      toggleHeaderBtn.innerHTML = `${ICONS.toggleHeader} ${t("表头", "Header")}`;
    }
  }

  if (window.__folioL10n && typeof window.__folioL10n.onChange === "function") {
    window.__folioL10n.onChange(updateL10n);
  }

  window.__folioInternal.tableEditor = {
    init: initTableEditor,
    performAction: performTableAction
  };
})();
