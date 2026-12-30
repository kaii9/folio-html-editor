/**
 * folio-slash-menu.js - Slash (/) Command Palette, Filtering & Template Insertion
 */
(function() {
  "use strict";

  window.__folioInternal = window.__folioInternal || {};

  function t(zh, en) {
    return window.__folioL10n ? window.__folioL10n.t(zh, en) : en;
  }

  const COMMANDS = [
    // 基础块
    {
      id: "h1",
      groupZh: "基础块",
      groupEn: "Basic",
      titleZh: "一级标题",
      titleEn: "Heading 1",
      desc: "h1 / title",
      icon: "h1",
      get html() {
        return `<h1>${t("一级标题", "Heading 1")}</h1>`;
      }
    },
    {
      id: "h2",
      groupZh: "基础块",
      groupEn: "Basic",
      titleZh: "二级标题",
      titleEn: "Heading 2",
      desc: "h2 / section",
      icon: "h2",
      get html() {
        return `<h2>${t("二级标题", "Heading 2")}</h2>`;
      }
    },
    {
      id: "h3",
      groupZh: "基础块",
      groupEn: "Basic",
      titleZh: "三级标题",
      titleEn: "Heading 3",
      desc: "h3 / sub",
      icon: "h3",
      get html() {
        return `<h3>${t("三级标题", "Heading 3")}</h3>`;
      }
    },
    {
      id: "p",
      groupZh: "基础块",
      groupEn: "Basic",
      titleZh: "正文段落",
      titleEn: "Text Paragraph",
      desc: "p / text",
      icon: "p",
      get html() {
        return `<p>${t("输入正文内容...", "Type text content...")}</p>`;
      }
    },
    {
      id: "quote",
      groupZh: "基础块",
      groupEn: "Basic",
      titleZh: "引用文字",
      titleEn: "Quote",
      desc: "quote / bq",
      icon: "quote",
      get html() {
        return `<blockquote>${t("在此记录引述文字或关键备忘...", "Quote or key takeaway here...")}</blockquote>`;
      }
    },
    {
      id: "hr",
      groupZh: "基础块",
      groupEn: "Basic",
      titleZh: "水平分割线",
      titleEn: "Divider",
      desc: "hr / line",
      icon: "hr",
      html: "<hr>"
    },

    // 列表
    {
      id: "todo",
      groupZh: "列表",
      groupEn: "Lists",
      titleZh: "待办清单",
      titleEn: "To-do List",
      desc: "todo / task",
      icon: "todo",
      get html() {
        return `<ul class="task-list"><li><input type="checkbox"> ${t("新增待办事项", "New to-do item")}</li></ul>`;
      }
    },
    {
      id: "ul",
      groupZh: "列表",
      groupEn: "Lists",
      titleZh: "无序列表",
      titleEn: "Bulleted List",
      desc: "ul / list",
      icon: "ul",
      get html() {
        return `<ul><li>${t("列表项 1", "List item 1")}</li><li>${t("列表项 2", "List item 2")}</li></ul>`;
      }
    },
    {
      id: "ol",
      groupZh: "列表",
      groupEn: "Lists",
      titleZh: "有序列表",
      titleEn: "Numbered List",
      desc: "ol / number",
      icon: "ol",
      get html() {
        return `<ol><li>${t("第一步", "Step 1")}</li><li>${t("第二步", "Step 2")}</li></ol>`;
      }
    },

    // 总结组件 (含 Section 4.3 6 内联轻量兜底样式)
    {
      id: "callout",
      groupZh: "总结组件",
      groupEn: "Components",
      titleZh: "提示框 Info",
      titleEn: "Info Callout",
      desc: "callout / tip",
      icon: "callout",
      get html() {
        return `<div class="callout" style="border-left: 3px solid #2563eb; background: rgba(37,99,235,0.08); padding: 12px 14px; border-radius: 6px; margin: 12px 0;"><strong>📌 ${t("核心提示", "Key Takeaway")}</strong>：${t("在此输入总结要点。", "Enter key points here.")}</div>`;
      }
    },
    {
      id: "warn",
      groupZh: "总结组件",
      groupEn: "Components",
      titleZh: "警示框 Warning",
      titleEn: "Warning Callout",
      desc: "warn / alert",
      icon: "warn",
      get html() {
        return `<div class="callout callout-warn" style="border-left: 3px solid #f59e0b; background: rgba(245,158,11,0.08); padding: 12px 14px; border-radius: 6px; margin: 12px 0;"><strong>⚠️ ${t("避坑警示", "Warning")}</strong>：${t("请注意相关边界条件。", "Pay attention to edge cases.")}</div>`;
      }
    },
    {
      id: "code",
      groupZh: "总结组件",
      groupEn: "Components",
      titleZh: "代码块",
      titleEn: "Code Block",
      desc: "code / pre",
      icon: "code",
      get html() {
        return `<pre style="background: rgba(128,128,128,0.08); padding: 12px; border-radius: 6px; overflow-x: auto;"><code>// ${t("在此粘贴或编写代码", "Paste or write code here")}\n</code></pre>`;
      }
    },
    {
      id: "table",
      groupZh: "总结组件",
      groupEn: "Components",
      titleZh: "表格 (3×3)",
      titleEn: "Table (3×3)",
      desc: "table / grid",
      icon: "table",
      get html() {
        const h1 = t("表头 1", "Header 1");
        const h2 = t("表头 2", "Header 2");
        const h3 = t("表头 3", "Header 3");
        const cA = t("内容 A", "Cell A");
        const cB = t("内容 B", "Cell B");
        const cC = t("内容 C", "Cell C");
        return `<table style="width: 100%; border-collapse: collapse; margin: 12px 0;"><thead><tr><th style="border: 1px solid rgba(128,128,128,0.25); padding: 8px;">${h1}</th><th style="border: 1px solid rgba(128,128,128,0.25); padding: 8px;">${h2}</th><th style="border: 1px solid rgba(128,128,128,0.25); padding: 8px;">${h3}</th></tr></thead><tbody><tr><td style="border: 1px solid rgba(128,128,128,0.25); padding: 8px;">${cA}</td><td style="border: 1px solid rgba(128,128,128,0.25); padding: 8px;">${cB}</td><td style="border: 1px solid rgba(128,128,128,0.25); padding: 8px;">${cC}</td></tr></tbody></table>`;
      }
    },
    {
      id: "details",
      groupZh: "总结组件",
      groupEn: "Components",
      titleZh: "折叠块 Details",
      titleEn: "Collapsible Details",
      desc: "details / toggle",
      icon: "details",
      get html() {
        const summary = t("点击展开查看更多细节", "Click to expand details");
        const content = t("在此放置折叠的正文内容...", "Foldable content goes here...");
        return `<details style="border: 1px solid rgba(128,128,128,0.2); border-radius: 6px; padding: 10px 12px; margin: 10px 0;"><summary style="font-weight: 600; cursor: pointer;">${summary}</summary><p style="margin-top: 8px;">${content}</p></details>`;
      }
    }
  ];

  let slashMenuEl = null;
  let activeIndex = 0;
  let filterText = "";
  let targetInsertPoint = null; // node or block after which to insert

  function initSlashMenu(shadow) {
    slashMenuEl = document.createElement("div");
    slashMenuEl.className = "folio-slash-menu folio-animated-pop";
    slashMenuEl.style.display = "none";

    slashMenuEl.addEventListener("mousedown", (e) => {
      e.preventDefault();
    });

    slashMenuEl.addEventListener("click", (e) => {
      const item = e.target.closest(".folio-menu-item");
      if (!item) return;
      const id = item.getAttribute("data-id");
      executeCommand(id);
    });

    shadow.appendChild(slashMenuEl);

    // Document keydown for slash trigger and arrow navigation
    document.addEventListener("keydown", handleKeyDown);
    document.addEventListener("click", (e) => {
      if (!e.target.closest || !e.target.closest(".folio-slash-menu")) {
        hideSlashMenu();
      }
    });
  }

  function handleKeyDown(e) {
    if (!window.__folioInternal.utils.isEditMode()) return;

    if (e && e.target) {
      let el = e.target.nodeType === Node.TEXT_NODE ? e.target.parentElement : e.target;
      if (el && el.nodeType === Node.ELEMENT_NODE) {
        const tag = el.tagName ? el.tagName.toUpperCase() : "";
        if (tag === "INPUT" || tag === "TEXTAREA" || tag === "SELECT") return;
        if (el.closest && el.closest("input, textarea, select")) return;
        if (!el.isContentEditable) return;
        if (el.closest && el.closest("[data-folio-chrome-id]")) return;
      }
    }

    // If slash menu is open, handle arrows / Enter / Esc
    if (slashMenuEl && slashMenuEl.style.display !== "none") {
      if (e.key === "ArrowDown") {
        e.preventDefault();
        navigateItems(1);
        return;
      } else if (e.key === "ArrowUp") {
        e.preventDefault();
        navigateItems(-1);
        return;
      } else if (e.key === "Enter") {
        e.preventDefault();
        executeCurrentActive();
        return;
      } else if (e.key === "Escape") {
        e.preventDefault();
        hideSlashMenu();
        return;
      } else if (e.key === "Backspace") {
        if (filterText.length > 0) {
          filterText = filterText.slice(0, -1);
          renderMenu();
        } else {
          hideSlashMenu();
        }
        return;
      } else if (e.key === " ") {
        hideSlashMenu();
        return;
      } else if (e.key.length === 1 && !e.metaKey && !e.ctrlKey && !e.altKey) {
        filterText += e.key.toLowerCase();
        renderMenu();
        return;
      }
    }

    // Trigger slash menu when typing "/" at the start of a block or after space
    if (e.key === "/" && !e.metaKey && !e.ctrlKey && !e.altKey) {
      const sel = window.getSelection();
      if (!sel || !sel.isCollapsed || !sel.anchorNode) return;

      const anchorNode = sel.anchorNode;
      const el = anchorNode.nodeType === Node.TEXT_NODE ? anchorNode.parentElement : anchorNode;
      if (el && el.closest("pre, code")) return;

      let allow = false;
      if (anchorNode.nodeType === Node.TEXT_NODE) {
        const beforeText = anchorNode.textContent.slice(0, sel.anchorOffset);
        if (beforeText === "" || /\s$/.test(beforeText)) {
          allow = true;
        }
      } else {
        const text = (anchorNode.textContent || "").trim();
        if (text === "" || sel.anchorOffset === 0) {
          allow = true;
        }
      }

      if (!allow) return;

      setTimeout(() => {
        const currentSel = window.getSelection();
        if (currentSel && currentSel.anchorNode) {
          const block = window.__folioInternal.utils.findClosestBlock(currentSel.anchorNode);
          if (block) {
            targetInsertPoint = block;
            filterText = "";
            openAtSelection();
          }
        }
      }, 20);
    }
  }

  function openAtBlock(block) {
    targetInsertPoint = block;
    filterText = "";
    renderMenu();

    const rect = block.getBoundingClientRect();
    slashMenuEl.style.display = "block";
    const menuWidth = 248;
    const left = Math.max(8, Math.min(rect.left, window.innerWidth - menuWidth - 8));

    // Vertical flipping per Section 4.5
    const spaceBelow = window.innerHeight - rect.bottom;
    let top = rect.bottom + 6;
    if (spaceBelow < 220 && rect.top > 240) {
      top = rect.top - 280; // Flip above
    }

    slashMenuEl.style.left = `${left}px`;
    slashMenuEl.style.top = `${top}px`;
  }

  function openAtSelection() {
    const sel = window.getSelection();
    if (!sel || sel.rangeCount === 0) return;

    renderMenu();
    const range = sel.getRangeAt(0);
    const rect = range.getBoundingClientRect();

    slashMenuEl.style.display = "block";
    const menuWidth = 248;
    const left = Math.max(8, Math.min(rect.left, window.innerWidth - menuWidth - 8));
    let top = rect.bottom + 6;
    if (window.innerHeight - rect.bottom < 220 && rect.top > 240) {
      top = rect.top - 280;
    }

    slashMenuEl.style.left = `${left}px`;
    slashMenuEl.style.top = `${top}px`;
  }

  function renderMenu() {
    const ICONS = window.__folioInternal.ICONS;
    const filtered = COMMANDS.filter((cmd) => {
      if (!filterText) return true;
      const query = filterText.toLowerCase();
      const currentTitle = t(cmd.titleZh, cmd.titleEn).toLowerCase();
      const currentGroup = t(cmd.groupZh, cmd.groupEn).toLowerCase();
      return currentTitle.includes(query) ||
             currentGroup.includes(query) ||
             cmd.titleZh.toLowerCase().includes(query) ||
             cmd.titleEn.toLowerCase().includes(query) ||
             cmd.desc.toLowerCase().includes(query) ||
             cmd.id.toLowerCase().includes(query);
    });

    if (filtered.length === 0) {
      slashMenuEl.innerHTML = `<div style="padding: 12px; text-align: center; color: var(--folio-fg-muted); font-size: 12px;">${t("无匹配命令", "No matching commands")}</div>`;
      return;
    }

    activeIndex = Math.max(0, Math.min(activeIndex, filtered.length - 1));

    let html = "";
    let lastGroup = "";

    filtered.forEach((cmd, idx) => {
      const groupName = t(cmd.groupZh, cmd.groupEn);
      if (groupName !== lastGroup) {
        lastGroup = groupName;
        html += `<div class="folio-menu-group-header">${groupName}</div>`;
      }

      const isSelected = idx === activeIndex ? " selected" : "";
      const iconSVG = ICONS[cmd.icon] || ICONS.p;
      const titleName = t(cmd.titleZh, cmd.titleEn);

      html += `
        <div class="folio-menu-item${isSelected}" data-id="${cmd.id}" data-index="${idx}">
          <div class="folio-menu-icon">${iconSVG}</div>
          <div class="folio-menu-title">${titleName}</div>
          <div class="folio-menu-desc">${cmd.desc}</div>
        </div>
      `;
    });

    slashMenuEl.innerHTML = html;
  }

  function navigateItems(delta) {
    const items = slashMenuEl.querySelectorAll(".folio-menu-item");
    if (items.length === 0) return;

    activeIndex = (activeIndex + delta + items.length) % items.length;
    items.forEach((it, idx) => {
      if (idx === activeIndex) {
        it.classList.add("selected");
        it.scrollIntoView({ block: "nearest" });
      } else {
        it.classList.remove("selected");
      }
    });
  }

  function executeCurrentActive() {
    const activeEl = slashMenuEl.querySelector(".folio-menu-item.selected");
    if (activeEl) {
      executeCommand(activeEl.getAttribute("data-id"));
    }
  }

  function executeCommand(commandId) {
    const cmd = COMMANDS.find((c) => c.id === commandId);
    if (!cmd) return;

    hideSlashMenu();

    // If slash was typed into an empty block, remove the slash text first
    const sel = window.getSelection();
    if (sel && sel.anchorNode) {
      let node = sel.anchorNode;
      if (node.nodeType === Node.TEXT_NODE && node.textContent.includes("/")) {
        node.textContent = node.textContent.replace(/(^|\s)\/[^\s\/]*$/, "$1");
      }
    }

    // Insert template HTML
    if (targetInsertPoint && targetInsertPoint.parentElement) {
      const tempDiv = document.createElement("div");
      tempDiv.innerHTML = cmd.html;
      const newElement = tempDiv.firstElementChild || tempDiv;

      targetInsertPoint.parentElement.insertBefore(newElement, targetInsertPoint.nextElementSibling);
      newElement.scrollIntoView({ behavior: "smooth", block: "nearest" });

      // Focus first editable child or the element itself
      newElement.focus();
    } else {
      document.execCommand("insertHTML", false, cmd.html);
    }

    const utils = window.__folioInternal.utils;
    utils.postToSwift({
      type: "contentChanged",
      bodyHTML: utils.getCleanBodyHTML(),
      wordCount: utils.calculateWordCount(document.body.innerText),
      isCheckpoint: true
    });
  }

  function hideSlashMenu() {
    if (slashMenuEl) slashMenuEl.style.display = "none";
    filterText = "";
  }

  if (window.__folioL10n && typeof window.__folioL10n.onChange === "function") {
    window.__folioL10n.onChange(() => {
      if (slashMenuEl && slashMenuEl.style.display !== "none") {
        renderMenu();
      }
    });
  }

  window.__folioInternal.slashMenu = {
    init: initSlashMenu,
    openAtBlock: openAtBlock,
    hide: hideSlashMenu,
    getHTMLForKind: function(kind) {
      const match = COMMANDS.find((c) => c.id === kind);
      return match ? match.html : null;
    }
  };
})();
