/**
 * folio-keyboard-ime.js - IME Protection, Enter/Shift-Enter Boundary Rules, Undo Interception & Image Paste
 */
(function() {
  "use strict";

  window.__folioInternal = window.__folioInternal || {};

  let isComposing = false;

  function isEditableEventTarget(e) {
    if (!e || !e.target) return false;
    let el = e.target.nodeType === Node.TEXT_NODE ? e.target.parentElement : e.target;
    if (!el || el.nodeType !== Node.ELEMENT_NODE) return false;

    const tag = el.tagName ? el.tagName.toUpperCase() : "";
    if (tag === "INPUT" || tag === "TEXTAREA" || tag === "SELECT") {
      return false;
    }
    if (el.closest && el.closest("input, textarea, select")) {
      return false;
    }

    if (!el.isContentEditable) {
      return false;
    }

    if (el.closest && el.closest("[data-folio-chrome-id]")) {
      return false;
    }

    return true;
  }

  function initKeyboardAndIME() {
    const utils = window.__folioInternal.utils;

    // 1. IME Tracking
    document.addEventListener("compositionstart", (e) => {
      if (!isEditableEventTarget(e)) return;
      isComposing = true;
    });

    document.addEventListener("compositionend", (e) => {
      isComposing = false;
      if (!isEditableEventTarget(e)) return;
      utils.postToSwift({
        type: "contentChanged",
        bodyHTML: utils.getCleanBodyHTML(),
        wordCount: utils.calculateWordCount(document.body.innerText),
        isCheckpoint: true
      });
    });

    // 2. Keyboard Interceptions
    document.addEventListener("keydown", handleKeyDown);

    // 3. Image Paste Handling
    document.addEventListener("paste", handlePaste);

    // 4. Image Drag & Drop Handling
    document.addEventListener("dragover", (e) => {
      if (utils.isEditMode()) e.preventDefault();
    });
    document.addEventListener("drop", handleDrop);
  }

  function handleKeyDown(e) {
    if (!window.__folioInternal.utils.isEditMode()) return;
    if (!isEditableEventTarget(e)) return;

    // Intercept ⌘Z / ⇧⌘Z for native macOS UndoManager
    if ((e.metaKey || e.ctrlKey) && e.key.toLowerCase() === "z") {
      e.preventDefault();
      return;
    }

    if (isComposing) return;

    // Tab / Shift+Tab navigation in table cells
    if (e.key === "Tab") {
      handleTableTabKey(e);
    }

    // Enter & Shift-Enter Boundary Rules (Section 4.3 3)
    if (e.key === "Enter") {
      handleEnterKey(e);
    }
  }

  function handleTableTabKey(e) {
    const sel = window.getSelection();
    if (!sel || !sel.anchorNode) return;

    let node = sel.anchorNode;
    if (node.nodeType === Node.TEXT_NODE) node = node.parentElement;

    const cell = node ? node.closest("td, th") : null;
    const table = cell ? cell.closest("table") : null;
    if (!table || !cell) return;

    e.preventDefault();
    const cells = Array.from(table.querySelectorAll("th, td"));
    const idx = cells.indexOf(cell);

    if (!e.shiftKey) {
      if (idx >= 0 && idx < cells.length - 1) {
        moveCaretToCell(cells[idx + 1]);
      } else if (idx === cells.length - 1) {
        // Last cell of table: automatically append new row per Section 4.3 3
        const tbody = table.querySelector("tbody") || table;
        const sampleRow = table.querySelector("tr");
        const colCount = sampleRow ? sampleRow.children.length : 3;

        const tr = document.createElement("tr");
        for (let i = 0; i < colCount; i++) {
          const td = document.createElement("td");
          td.style.border = "1px solid rgba(128, 128, 128, 0.25)";
          td.style.padding = "8px";
          td.innerHTML = "<br>";
          tr.appendChild(td);
        }
        tbody.appendChild(tr);

        if (tr.firstElementChild) {
          moveCaretToCell(tr.firstElementChild);
        }

        const utils = window.__folioInternal.utils;
        utils.postToSwift({
          type: "contentChanged",
          bodyHTML: utils.getCleanBodyHTML(),
          wordCount: utils.calculateWordCount(document.body.innerText),
          isCheckpoint: true
        });
      }
    } else {
      if (idx > 0) {
        moveCaretToCell(cells[idx - 1]);
      }
    }
  }

  function moveCaretToCell(cell) {
    cell.focus();
    const range = document.createRange();
    range.selectNodeContents(cell);
    range.collapse(false);
    const sel = window.getSelection();
    sel.removeAllRanges();
    sel.addRange(range);
  }

  function handleEnterKey(e) {
    const sel = window.getSelection();
    if (!sel || !sel.anchorNode) return;

    let node = sel.anchorNode;
    if (node.nodeType === Node.TEXT_NODE) node = node.parentElement;

    // Rule A: Code block <pre><code>
    const pre = node.closest("pre");
    if (pre) {
      if (e.metaKey || e.ctrlKey) {
        // ⌘+Enter: break out of code block and create <p> below
        e.preventDefault();
        const p = document.createElement("p");
        p.innerHTML = "<br>";
        pre.parentNode.insertBefore(p, pre.nextElementSibling);
        sel.selectAllChildren(p);
        sel.collapseToEnd();
      } else {
        // Pure \n insert inside code block, never split into <div> or <p>
        e.preventDefault();
        document.execCommand("insertText", false, "\n");
      }
      return;
    }

    // Rule B: Table cell <td> / <th>
    const cell = node.closest("td, th");
    if (cell) {
      e.preventDefault();
      document.execCommand("insertLineBreak");
      return;
    }

    // Rule C: Heading <h1-h6>
    const heading = node.closest("h1, h2, h3, h4, h5, h6");
    if (heading) {
      if (e.shiftKey) {
        // Shift+Enter inserts <br> inside heading
        e.preventDefault();
        document.execCommand("insertLineBreak");
        return;
      }

      // If at end of heading, create new <p> below
      if (isCaretAtEndOfNode(heading)) {
        e.preventDefault();
        const p = document.createElement("p");
        p.innerHTML = "<br>";
        heading.parentNode.insertBefore(p, heading.nextElementSibling);
        sel.selectAllChildren(p);
        sel.collapseToStart();
        return;
      }
    }

    // Rule D: Task list / Todo list item <ul class="task-list"><li>
    const li = node.closest("li");
    if (li) {
      const taskList = li.closest("ul.task-list");
      if (taskList && !e.shiftKey) {
        // If empty task item, exit list
        const textContent = (li.innerText || "").trim();
        if (textContent === "") {
          e.preventDefault();
          const p = document.createElement("p");
          p.innerHTML = "<br>";
          taskList.parentNode.insertBefore(p, taskList.nextElementSibling);
          li.remove();
          sel.selectAllChildren(p);
          sel.collapseToStart();
          return;
        }

        // Create new task item with unchecked checkbox
        e.preventDefault();
        const newLi = document.createElement("li");
        newLi.innerHTML = '<input type="checkbox"> ';
        li.parentNode.insertBefore(newLi, li.nextElementSibling);

        // Move caret into newLi
        const range = document.createRange();
        range.selectNodeContents(newLi);
        range.collapse(false);
        sel.removeAllRanges();
        sel.addRange(range);
        return;
      }
    }
  }

  function isCaretAtEndOfNode(element) {
    const sel = window.getSelection();
    if (!sel || !sel.anchorNode) return false;

    const range = sel.getRangeAt(0);
    const testRange = range.cloneRange();
    testRange.selectNodeContents(element);
    testRange.setStart(range.endContainer, range.endOffset);
    return testRange.toString().length === 0;
  }

  // MARK: - Paste & Drop Image Handling
  function handlePaste(e) {
    const utils = window.__folioInternal.utils;
    if (!utils || !utils.isEditMode()) return;
    if (!isEditableEventTarget(e)) return;
    const items = (e.clipboardData || {}).items || [];

    for (let i = 0; i < items.length; i++) {
      const item = items[i];
      if (item.type.indexOf("image") !== -1) {
        e.preventDefault();
        const file = item.getAsFile();
        if (file) readAndSendImage(file);
        return;
      }
    }

    const plain = e.clipboardData ? e.clipboardData.getData("text/plain") : "";
    const htmlData = e.clipboardData ? e.clipboardData.getData("text/html") : "";

    if (plain && plain.trim().length > 0) {
      const trimmed = plain.trim();
      const isNotHtml = !trimmed.startsWith("<");
      const hasMarkdownSyntax = /^(#{1,6}\s|```|[-*+]\s|\d+\.\s|>\s)/m.test(plain) ||
        /(\*\*[^*]+\*\*|`[^`]+`|\[[^\]]+\]\([^)]+\))/.test(plain);

      if (isNotHtml && (!htmlData || hasMarkdownSyntax)) {
        e.preventDefault();
        utils.postToSwift({ type: "requestSmartPaste", plainText: plain });
      }
    }
  }

  function handleDrop(e) {
    if (!window.__folioInternal.utils.isEditMode()) return;
    const files = (e.dataTransfer || {}).files || [];

    for (let i = 0; i < files.length; i++) {
      const file = files[i];
      if (file.type.indexOf("image") !== -1) {
        e.preventDefault();
        readAndSendImage(file);
        return;
      }
    }
  }

  function readAndSendImage(file) {
    const reader = new FileReader();
    reader.onload = function(event) {
      const result = event.target.result || "";
      // Strip "data:image/png;base64," prefix
      const commaIdx = result.indexOf(",");
      const base64Data = commaIdx >= 0 ? result.substring(commaIdx + 1) : result;

      window.__folioInternal.utils.postToSwift({
        type: "requestImagePaste",
        mimeType: file.type || "image/png",
        base64Data: base64Data,
        suggestedName: file.name || "pasted-image.png"
      });
    };
    reader.readAsDataURL(file);
  }

  window.__folioInternal.keyboard = {
    init: initKeyboardAndIME,
    isComposing: function() { return isComposing; }
  };
})();
