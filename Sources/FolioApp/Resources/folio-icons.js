/**
 * folio-icons.js - Crisp 16x16 Line SVG Icons
 * Internal registry on window.__folioInternal.ICONS
 */
(function() {
  "use strict";

  window.__folioInternal = window.__folioInternal || {};

  function svg(content) {
    return `<svg width="16" height="16" viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round">${content}</svg>`;
  }

  window.__folioInternal.ICONS = {
    // Format Icons
    bold: svg('<path d="M4 2.5h4.5a2.5 2.5 0 0 1 0 5H4V2.5zm0 5h5a2.5 2.5 0 0 1 0 5H4v-5z"/>'),
    italic: svg('<line x1="10" y1="2.5" x2="6" y2="13.5"/><line x1="8" y1="2.5" x2="12" y2="2.5"/><line x1="4" y1="13.5" x2="8" y2="13.5"/>'),
    underline: svg('<path d="M4 3v5a4 4 0 0 0 8 0V3"/><line x1="3" y1="14" x2="13" y2="14"/>'),
    strikethrough: svg('<path d="M12 4.5A2.5 2.5 0 0 0 9.5 2h-3A2.5 2.5 0 0 0 4 4.5c0 2 2 2.5 4 2.5m4 2c0 2-2 2.5-4 2.5h-1A2.5 2.5 0 0 1 4 9M2 8h12"/>'),
    code: svg('<polyline points="5.5 5 2.5 8 5.5 11"/><polyline points="10.5 5 13.5 8 10.5 11"/>'),
    highlight: svg('<path d="M10.5 2.5l3 3-7 7-3.5.5.5-3.5 7-7z"/><line x1="2" y1="14" x2="14" y2="14"/>'),
    color: svg('<circle cx="8" cy="8" r="5"/><path d="M8 3a5 5 0 0 1 0 10V3z" fill="currentColor"/>'),
    link: svg('<path d="M7 9a3 3 0 0 0 4.2 0l2-2a3 3 0 0 0-4.2-4.2l-1 1"/><path d="M9 7a3 3 0 0 0-4.2 0l-2 2a3 3 0 0 0 4.2 4.2l1-1"/>'),
    clear: svg('<line x1="3" y1="3" x2="13" y2="13"/><path d="M5 13H13M11 3l-6 10"/>'),

    // Block Handles & Actions
    plus: svg('<line x1="8" y1="3" x2="8" y2="13"/><line x1="3" y1="8" x2="13" y2="8"/>'),
    drag: svg('<circle cx="5.5" cy="4.5" r="1" fill="currentColor"/><circle cx="10.5" cy="4.5" r="1" fill="currentColor"/><circle cx="5.5" cy="8" r="1" fill="currentColor"/><circle cx="10.5" cy="8" r="1" fill="currentColor"/><circle cx="5.5" cy="11.5" r="1" fill="currentColor"/><circle cx="10.5" cy="11.5" r="1" fill="currentColor"/>'),
    trash: svg('<polyline points="2.5 4 13.5 4"/><path d="M5.5 4V2.5h5V4M12.5 4v9.5a1 1 0 0 1-1 1h-7a1 1 0 0 1-1-1V4"/>'),
    moveUp: svg('<polyline points="4 9 8 5 12 9"/><line x1="8" y1="5" x2="8" y2="13"/>'),
    moveDown: svg('<polyline points="4 7 8 11 12 7"/><line x1="8" y1="3" x2="8" y2="11"/>'),
    copy: svg('<rect x="5.5" y="5.5" width="8" height="8" rx="1.5"/><path d="M3.5 10.5h-1a1 1 0 0 1-1-1v-7a1 1 0 0 1 1-1h7a1 1 0 0 1 1 1v1"/>'),

    // Block Types / Slash Menu
    h1: svg('<path d="M3 3.5v9M8 3.5v9M3 8h5M11.5 5.5l1.5-1.5v8"/>'),
    h2: svg('<path d="M2.5 3.5v9M7.5 3.5v9M2.5 8h5M10.5 6a2 2 0 0 1 3 1.5c0 1.5-2.5 3-2.5 4.5h3"/>'),
    h3: svg('<path d="M2.5 3.5v9M7.5 3.5v9M2.5 8h5M10.5 5h2.5a1.5 1.5 0 0 1 0 3 1.5 1.5 0 0 1 0 3h-2.5"/>'),
    p: svg('<path d="M5 3.5h5a3 3 0 0 1 0 6H7v3M7 3.5v6"/>'),
    quote: svg('<path d="M3.5 8.5A2.5 2.5 0 0 1 6 6v3a2.5 2.5 0 0 1-2.5 2.5M10 8.5A2.5 2.5 0 0 1 12.5 6v3A2.5 2.5 0 0 1 10 11.5"/>'),
    hr: svg('<line x1="2" y1="8" x2="14" y2="8"/>'),
    ul: svg('<line x1="6.5" y1="4.5" x2="13.5" y2="4.5"/><line x1="6.5" y1="8" x2="13.5" y2="8"/><line x1="6.5" y1="11.5" x2="13.5" y2="11.5"/><circle cx="3" cy="4.5" r="1" fill="currentColor"/><circle cx="3" cy="8" r="1" fill="currentColor"/><circle cx="3" cy="11.5" r="1" fill="currentColor"/>'),
    ol: svg('<line x1="6.5" y1="4.5" x2="13.5" y2="4.5"/><line x1="6.5" y1="8" x2="13.5" y2="8"/><line x1="6.5" y1="11.5" x2="13.5" y2="11.5"/><text x="2" y="6" font-size="5" fill="currentColor" stroke="none">1</text><text x="2" y="9.5" font-size="5" fill="currentColor" stroke="none">2</text><text x="2" y="13" font-size="5" fill="currentColor" stroke="none">3</text>'),
    todo: svg('<rect x="2.5" y="3.5" width="9" height="9" rx="2"/><polyline points="5 8 7 10 12.5 4.5"/>'),
    callout: svg('<circle cx="8" cy="8" r="5.5"/><line x1="8" y1="7" x2="8" y2="11"/><circle cx="8" cy="5" r="0.75" fill="currentColor"/>'),
    warn: svg('<path d="M8 2.5l5.5 10H2.5L8 2.5z"/><line x1="8" y1="6.5" x2="8" y2="9.5"/><circle cx="8" cy="11" r="0.75" fill="currentColor"/>'),
    table: svg('<rect x="2.5" y="2.5" width="11" height="11" rx="1.5"/><line x1="2.5" y1="6.5" x2="13.5" y2="6.5"/><line x1="2.5" y1="10" x2="13.5" y2="10"/><line x1="6.5" y1="2.5" x2="6.5" y2="13.5"/><line x1="10" y1="2.5" x2="10" y2="13.5"/>'),
    details: svg('<polygon points="5 4 11 8 5 12" fill="currentColor"/>'),
    image: svg('<rect x="2.5" y="2.5" width="11" height="11" rx="1.5"/><circle cx="5.5" cy="5.5" r="1"/><path d="M13.5 10l-3.5-3.5-5 5"/>'),

    // Table Actions
    addRowAbove: svg('<rect x="2.5" y="6.5" width="11" height="7" rx="1"/><line x1="8" y1="1.5" x2="8" y2="5"/><polyline points="6 3.5 8 1.5 10 3.5"/>'),
    addRowBelow: svg('<rect x="2.5" y="2.5" width="11" height="7" rx="1"/><line x1="8" y1="11" x2="8" y2="14.5"/><polyline points="6 12.5 8 14.5 10 12.5"/>'),
    deleteRow: svg('<rect x="2.5" y="4" width="11" height="8" rx="1"/><line x1="5" y1="8" x2="11" y2="8"/>'),
    addColLeft: svg('<rect x="6.5" y="2.5" width="7" height="11" rx="1"/><line x1="1.5" y1="8" x2="5" y2="8"/><polyline points="3.5 6 1.5 8 3.5 10"/>'),
    addColRight: svg('<rect x="2.5" y="2.5" width="7" height="11" rx="1"/><line x1="11" y1="8" x2="14.5" y2="8"/><polyline points="12.5 6 14.5 8 12.5 10"/>'),
    deleteCol: svg('<rect x="4" y="2.5" width="8" height="11" rx="1"/><line x1="8" y1="5" x2="8" y2="11"/>'),
    toggleHeader: svg('<rect x="2.5" y="2.5" width="11" height="11" rx="1"/><line x1="2.5" y1="6" x2="13.5" y2="6"/><rect x="2.5" y="2.5" width="11" height="3.5" fill="currentColor" opacity="0.3"/>'),

    // Utilities
    check: svg('<polyline points="3.5 8.5 6.5 11.5 12.5 4.5"/>'),
    close: svg('<line x1="3.5" y1="3.5" x2="12.5" y2="12.5"/><line x1="12.5" y1="3.5" x2="3.5" y2="12.5"/>'),
    externalLink: svg('<path d="M10 3h3v3"/><line x1="7" y1="9" x2="13" y2="3"/><path d="M11 8v5a1 1 0 0 1-1 1H4a1 1 0 0 1-1-1V6a1 1 0 0 1 1-1h5"/>')
  };
})();
