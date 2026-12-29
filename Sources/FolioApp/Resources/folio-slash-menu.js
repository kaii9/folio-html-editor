/**
 * folio-slash-menu.js - Slash (/) Command Palette, Filtering & Template Insertion
 */
(function() {
  "use strict";

  window.__folioInternal = window.__folioInternal || {};

  const COMMANDS = [
    // 基础块
    { id: "h1", group: "基础块", title: "一级标题", desc: "h1 / title", icon: "h1", html: "<h1>一级标题</h1>" },
    { id: "h2", group: "基础块", title: "二级标题", desc: "h2 / section", icon: "h2", html: "<h2>二级标题</h2>" },
    { id: "h3", group: "基础块", title: "三级标题", desc: "h3 / sub", icon: "h3", html: "<h3>三级标题</h3>" },
    { id: "p", group: "基础块", title: "正文段落", desc: "p / text", icon: "p", html: "<p>输入正文内容...</p>" },
    { id: "quote", group: "基础块", title: "引用文字", desc: "quote / bq", icon: "quote", html: "<blockquote>在此记录引述文字或关键备忘...</blockquote>" },
    { id: "hr", group: "基础块", title: "水平分割线", desc: "hr / line", icon: "hr", html: "<hr>" },

    // 列表
    { id: "todo", group: "列表", title: "待办清单", desc: "todo / task", icon: "todo", html: '<ul class="task-list"><li><input type="checkbox"> 新增待办事项</li></ul>' },
    { id: "ul", group: "列表", title: "无序列表", desc: "ul / list", icon: "ul", html: "<ul><li>列表项 1</li><li>列表项 2</li></ul>" },
    { id: "ol", group: "列表", title: "有序列表", desc: "ol / number", icon: "ol", html: "<ol><li>第一步</li><li>第二步</li></ol>" },

    // 总结组件 (含 Section 4.3 6 内联轻量兜底样式)
    {
      id: "callout",
      group: "总结组件",
      title: "提示框 Info",
      desc: "callout / tip",
      icon: "callout",
      html: '<div class="callout" style="border-left: 3px solid #2563eb; background: rgba(37,99,235,0.08); padding: 12px 14px; border-radius: 6px; margin: 12px 0;"><strong>📌 核心提示</strong>：在此输入总结要点。</div>'
    },
    {
      id: "warn",
      group: "总结组件",
      title: "警示框 Warning",
      desc: "warn / alert",
      icon: "warn",
      html: '<div class="callout callout-warn" style="border-left: 3px solid #f59e0b; background: rgba(245,158,11,0.08); padding: 12px 14px; border-radius: 6px; margin: 12px 0;"><strong>⚠️ 避坑警示</strong>：请注意相关边界条件。</div>'
    },
    {
      id: "code",
      group: "总结组件",
      title: "代码块",
      desc: "code / pre",
      icon: "code",
      html: '<pre style="background: rgba(128,128,128,0.08); padding: 12px; border-radius: 6px; overflow-x: auto;"><code>// 在此粘贴或编写代码\n</code></pre>'
    },
    {
      id: "table",
      group: "总结组件",
      title: "表格 (3×3)",
      desc: "table / grid",
      icon: "table",
      html: '<table style="width: 100%; border-collapse: collapse; margin: 12px 0;"><thead><tr><th style="border: 1px solid rgba(128,128,128,0.25); padding: 8px;">表头 1</th><th style="border: 1px solid rgba(128,128,128,0.25); padding: 8px;">表头 2</th><th style="border: 1px solid rgba(128,128,128,0.25); padding: 8px;">表头 3</th></tr></thead><tbody><tr><td style="border: 1px solid rgba(128,128,128,0.25); padding: 8px;">内容 A</td><td style="border: 1px solid rgba(128,128,128,0.25); padding: 8px;">内容 B</td><td style="border: 1px solid rgba(128,128,128,0.25); padding: 8px;">内容 C</td></tr></tbody></table>'
    },
    {
      id: "details",
      group: "总结组件",
      title: "折叠块 Details",
      desc: "details / toggle",
      icon: "details",
      html: '<details style="border: 1px solid rgba(128,128,128,0.2); border-radius: 6px; padding: 10px 12px; margin: 10px 0;"><summary style="font-weight: 600; cursor: pointer;">点击展开查看更多细节</summary><p style="margin-top: 8px;">在此放置折叠的正文内容...</p></details>'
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
      return cmd.title.toLowerCase().includes(query) ||
             cmd.desc.toLowerCase().includes(query) ||
             cmd.id.toLowerCase().includes(query);
    });

    if (filtered.length === 0) {
      slashMenuEl.innerHTML = '<div style="padding: 12px; text-align: center; color: var(--folio-fg-muted); font-size: 12px;">无匹配命令</div>';
      return;
    }

    activeIndex = Math.max(0, Math.min(activeIndex, filtered.length - 1));

    let html = "";
    let lastGroup = "";

    filtered.forEach((cmd, idx) => {
      if (cmd.group !== lastGroup) {
        lastGroup = cmd.group;
        html += `<div class="folio-menu-group-header">${cmd.group}</div>`;
      }

      const isSelected = idx === activeIndex ? " selected" : "";
      const iconSVG = ICONS[cmd.icon] || ICONS.p;

      html += `
        <div class="folio-menu-item${isSelected}" data-id="${cmd.id}" data-index="${idx}">
          <div class="folio-menu-icon">${iconSVG}</div>
          <div class="folio-menu-title">${cmd.title}</div>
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
