import {
  forwardRef,
  useEffect,
  useImperativeHandle,
  useLayoutEffect,
  useRef,
  useState,
  type KeyboardEvent as ReactKeyboardEvent,
} from "react";
import {
  Compartment,
  EditorState,
  Prec,
  RangeSetBuilder,
  StateEffect,
  StateField,
  Transaction,
} from "@codemirror/state";
import {
  Decoration,
  type DecorationSet,
  EditorView,
  ViewPlugin,
  type ViewUpdate,
  drawSelection,
  dropCursor,
  highlightActiveLine,
  highlightActiveLineGutter,
  highlightSpecialChars,
  keymap,
  lineNumbers,
} from "@codemirror/view";
import {
  HighlightStyle,
  bracketMatching,
  foldGutter,
  foldKeymap,
  indentOnInput,
  syntaxHighlighting,
} from "@codemirror/language";
import { tags } from "@lezer/highlight";
import { html } from "@codemirror/lang-html";
import {
  defaultKeymap,
  history,
  historyKeymap,
  indentLess,
  indentMore,
  redo,
  selectAll,
  toggleComment,
  undo,
} from "@codemirror/commands";
import {
  SearchQuery,
  findNext,
  findPrevious,
  getSearchQuery,
  highlightSelectionMatches,
  replaceAll,
  replaceNext,
  search,
  setSearchQuery as setSearchQueryEffect,
} from "@codemirror/search";
import { t } from "../l10n.ts";
import type { FindMatchCounts, SourceRange } from "../types.ts";
import {
  clampMenuPosition,
  clampSourceRange,
  countSearchMatches,
  isMultiLineSelection,
} from "./sourceEditorUtils.ts";

export interface SourceEditorHandle {
  setExternalContent(
    fullHtml: string,
    newVersion: number,
    preserveScroll?: boolean,
  ): void;
  applyFormattedHtml(formattedHtml: string): void;
  getText(): string;
  focus(): void;
  undo(): boolean;
  redo(): boolean;
  toggleComment(): boolean;
  pastePlainText(text: string): void;
  scrollToRange(range: SourceRange, selectRange: boolean): void;
  setSearchQuery(query: string): FindMatchCounts;
  findNextMatch(): FindMatchCounts;
  findPrevMatch(): FindMatchCounts;
  replaceCurrentMatch(replacement: string): FindMatchCounts;
  replaceAllMatches(replacement: string): FindMatchCounts;
  clearSearch(): void;
}

export interface SourceEditorProps {
  initialHtml?: string;
  contentVersion: number;
  sourceFontSize: number;
  autoWrapLines: boolean;
  language: string;
  visible: boolean;
  onSyncSource: (source: string, baseVersion: number) => void;
  onStatsChange: (wordCount: number, charCount: number) => void;
  onLocateInPreview: (utf16Offset: number) => void;
  onFormatSource: () => void;
  onDirtyLocalEdit?: () => void;
}

interface ContextMenuState {
  clickX: number;
  clickY: number;
  left: number;
  top: number;
  effectiveOffset: number;
  hasSelection: boolean;
}

const DEFAULT_MENU_WIDTH = 208;
const DEFAULT_MENU_HEIGHT = 264;
const MAX_VISIBLE_SEARCH_HIGHLIGHTS = 2000;

const setFlashEffect = StateEffect.define<{ from: number; to: number }>();
const clearFlashEffect = StateEffect.define<void>();

const flashMark = Decoration.mark({ class: "cm-folio-flash-highlight" });
const searchMatchMark = Decoration.mark({ class: "cm-searchMatch" });
const searchMatchSelectedMark = Decoration.mark({
  class: "cm-searchMatch cm-searchMatch-selected",
});

const flashHighlightField = StateField.define<DecorationSet>({
  create() {
    return Decoration.none;
  },
  update(deco, tr) {
    let next = deco.map(tr.changes);
    for (const effect of tr.effects) {
      if (effect.is(clearFlashEffect)) {
        next = Decoration.none;
      } else if (effect.is(setFlashEffect)) {
        const { from, to } = effect.value;
        if (to > from && to <= tr.state.doc.length) {
          next = Decoration.set([flashMark.range(from, to)]);
        } else {
          next = Decoration.none;
        }
      }
    }
    return next;
  },
  provide: (field) => EditorView.decorations.from(field),
});

function buildSearchDecorations(view: EditorView): DecorationSet {
  const query = getSearchQuery(view.state);
  if (!query.valid) {
    return Decoration.none;
  }

  const builder = new RangeSetBuilder<Decoration>();
  const mainSel = view.state.selection.main;
  const docLength = view.state.doc.length;
  let lastEnd = 0;
  let count = 0;

  for (const range of view.visibleRanges) {
    const startFrom = Math.max(range.from, lastEnd);
    if (startFrom >= range.to) {
      continue;
    }

    const cursor = query.getCursor(view.state, startFrom, range.to);
    while (count < MAX_VISIBLE_SEARCH_HIGHLIGHTS) {
      const step = cursor.next();
      if (step.done) {
        break;
      }
      const { from, to } = step.value;
      if (from < lastEnd || to <= from || to > docLength) {
        continue;
      }
      const isSelected = from === mainSel.from && to === mainSel.to;
      builder.add(
        from,
        to,
        isSelected ? searchMatchSelectedMark : searchMatchMark,
      );
      lastEnd = to;
      count += 1;
    }

    if (count >= MAX_VISIBLE_SEARCH_HIGHLIGHTS) {
      break;
    }
  }

  return builder.finish();
}

const sourceFindHighlightPlugin = ViewPlugin.fromClass(
  class {
    decorations: DecorationSet;

    constructor(view: EditorView) {
      this.decorations = buildSearchDecorations(view);
    }

    update(update: ViewUpdate) {
      const queryChanged = update.transactions.some((tr) =>
        tr.effects.some((effect) => effect.is(setSearchQueryEffect)),
      );
      if (
        update.docChanged ||
        update.viewportChanged ||
        update.selectionSet ||
        queryChanged
      ) {
        this.decorations = buildSearchDecorations(update.view);
      }
    }
  },
  {
    decorations: (plugin) => plugin.decorations,
  },
);

const folioHighlightStyle = HighlightStyle.define([
  { tag: [tags.tagName, tags.angleBracket], color: "var(--folio-syntax-tag)" },
  { tag: tags.attributeName, color: "var(--folio-syntax-attr)" },
  { tag: [tags.attributeValue, tags.string], color: "var(--folio-syntax-str)" },
  {
    tag: [tags.comment, tags.lineComment, tags.blockComment, tags.docComment],
    color: "var(--folio-syntax-comment)",
    fontStyle: "italic",
  },
  {
    tag: [
      tags.keyword,
      tags.controlKeyword,
      tags.definitionKeyword,
      tags.moduleKeyword,
      tags.operatorKeyword,
      tags.propertyName,
      tags.atom,
    ],
    color: "var(--folio-syntax-keyword)",
  },
  {
    tag: [tags.number, tags.integer, tags.float, tags.unit],
    color: "var(--folio-syntax-number)",
  },
  {
    tag: [tags.variableName, tags.content, tags.punctuation],
    color: "var(--folio-syntax-fg)",
  },
  { tag: tags.meta, color: "var(--folio-syntax-comment)" },
]);

const folioEditorTheme = EditorView.theme({
  "&": {
    height: "100%",
    backgroundColor: "var(--folio-syntax-bg)",
    color: "var(--folio-syntax-fg)",
    fontFamily: "var(--folio-font-mono)",
  },
  ".cm-scroller": {
    fontFamily: "var(--folio-font-mono)",
    lineHeight: "1.55",
    overflow: "auto",
  },
  ".cm-content": {
    padding: "12px 0",
    caretColor: "var(--folio-fg)",
  },
  ".cm-line": {
    padding: "0 14px",
  },
  ".cm-gutters": {
    backgroundColor: "var(--folio-syntax-gutter-bg)",
    color: "var(--folio-syntax-gutter-fg)",
    borderRight: "1px solid var(--folio-hairline)",
    minWidth: "44px",
  },
  ".cm-activeLine": {
    backgroundColor: "var(--folio-syntax-active-line)",
  },
  ".cm-activeLineGutter": {
    backgroundColor: "var(--folio-syntax-active-line)",
    color: "var(--folio-fg)",
  },
  ".cm-selectionBackground, &.cm-focused .cm-selectionBackground, ::selection":
    {
      backgroundColor: "var(--folio-syntax-selection)",
    },
});

function makeFontSizeTheme(fontSize: number) {
  const safeSize = Number.isFinite(fontSize)
    ? Math.max(10, Math.min(32, fontSize))
    : 14;
  return EditorView.theme({
    "&": { fontSize: `${safeSize}px` },
    ".cm-content, .cm-gutter": { fontSize: `${safeSize}px` },
  });
}

export const SourceEditor = forwardRef<SourceEditorHandle, SourceEditorProps>(
  function SourceEditor(props, ref) {
    const {
      initialHtml = "",
      contentVersion,
      sourceFontSize,
      autoWrapLines,
      language,
      visible,
      onSyncSource,
      onStatsChange,
      onLocateInPreview,
      onFormatSource,
      onDirtyLocalEdit,
    } = props;

    const hostRef = useRef<HTMLDivElement | null>(null);
    const menuRef = useRef<HTMLDivElement | null>(null);
    const viewRef = useRef<EditorView | null>(null);

    const fontSizeCompartmentRef = useRef(new Compartment());
    const lineWrapCompartmentRef = useRef(new Compartment());

    const isApplyingExternalRef = useRef(false);
    const suppressDebounceRef = useRef(false);
    const lastAcceptedVersionRef = useRef(contentVersion);
    const debounceTimerRef = useRef<number | null>(null);
    const flashTimerRef = useRef<number | null>(null);
    const scrollRafRef = useRef<number | null>(null);

    const onSyncSourceRef = useRef(onSyncSource);
    const onStatsChangeRef = useRef(onStatsChange);
    const onLocateInPreviewRef = useRef(onLocateInPreview);
    const onFormatSourceRef = useRef(onFormatSource);
    const onDirtyLocalEditRef = useRef(onDirtyLocalEdit);

    onSyncSourceRef.current = onSyncSource;
    onStatsChangeRef.current = onStatsChange;
    onLocateInPreviewRef.current = onLocateInPreview;
    onFormatSourceRef.current = onFormatSource;
    onDirtyLocalEditRef.current = onDirtyLocalEdit;

    const [contextMenu, setContextMenu] = useState<ContextMenuState | null>(
      null,
    );

    useEffect(() => {
      if (contentVersion > lastAcceptedVersionRef.current) {
        lastAcceptedVersionRef.current = contentVersion;
      }
    }, [contentVersion]);

    const clearDebounceTimer = () => {
      if (debounceTimerRef.current !== null) {
        window.clearTimeout(debounceTimerRef.current);
        debounceTimerRef.current = null;
      }
    };

    useEffect(() => {
      const host = hostRef.current;
      if (!host) {
        return;
      }

      const fontSizeCompartment = fontSizeCompartmentRef.current;
      const lineWrapCompartment = lineWrapCompartmentRef.current;

      const state = EditorState.create({
        doc: initialHtml,
        extensions: [
          lineNumbers(),
          highlightActiveLineGutter(),
          highlightSpecialChars(),
          history(),
          foldGutter(),
          drawSelection(),
          dropCursor(),
          EditorState.allowMultipleSelections.of(true),
          indentOnInput(),
          syntaxHighlighting(folioHighlightStyle),
          bracketMatching(),
          highlightActiveLine(),
          highlightSelectionMatches(),
          search({ top: true }),
          sourceFindHighlightPlugin,
          flashHighlightField,
          html({
            matchClosingTags: true,
            selfClosingTags: true,
            autoCloseTags: true,
          }),
          folioEditorTheme,
          fontSizeCompartment.of(makeFontSizeTheme(sourceFontSize)),
          lineWrapCompartment.of(
            autoWrapLines ? EditorView.lineWrapping : [],
          ),
          Prec.highest(
            keymap.of([
              {
                key: "Tab",
                run: (view) => {
                  const sel = view.state.selection.main;
                  if (isMultiLineSelection(view.state.doc, sel.from, sel.to)) {
                    return indentMore(view);
                  }
                  view.dispatch(view.state.replaceSelection("  "));
                  return true;
                },
              },
              {
                key: "Shift-Tab",
                run: indentLess,
              },
              {
                key: "Mod-/",
                run: toggleComment,
              },
            ]),
          ),
          keymap.of([...historyKeymap, ...foldKeymap, ...defaultKeymap]),
          EditorView.updateListener.of((update) => {
            if (!update.docChanged) {
              return;
            }
            const docText = update.state.doc.toString();
            onStatsChangeRef.current(0, update.state.doc.length);

            if (isApplyingExternalRef.current || suppressDebounceRef.current) {
              return;
            }

            onDirtyLocalEditRef.current?.();
            clearDebounceTimer();
            debounceTimerRef.current = window.setTimeout(() => {
              debounceTimerRef.current = null;
              onSyncSourceRef.current(
                docText,
                lastAcceptedVersionRef.current,
              );
            }, 180);
          }),
          EditorView.domEventHandlers({
            mousedown(event, view) {
              if (
                (event.ctrlKey || event.metaKey) &&
                event.button === 0 &&
                !event.altKey &&
                !event.shiftKey
              ) {
                const pos = view.posAtCoords({
                  x: event.clientX,
                  y: event.clientY,
                });
                if (pos !== null) {
                  event.preventDefault();
                  onLocateInPreviewRef.current(pos);
                  return true;
                }
              }
              return false;
            },
            contextmenu(event, view) {
              event.preventDefault();
              const container = hostRef.current;
              if (!container) {
                return true;
              }
              const sel = view.state.selection.main;
              const coordsPos = view.posAtCoords({
                x: event.clientX,
                y: event.clientY,
              });
              const clickPos = coordsPos ?? sel.from;
              const effectiveOffset =
                sel.to > sel.from && sel.from <= clickPos && clickPos < sel.to
                  ? sel.from
                  : clickPos;

              const paneRect = container.getBoundingClientRect();
              const initialPos = clampMenuPosition(
                event.clientX,
                event.clientY,
                DEFAULT_MENU_WIDTH,
                DEFAULT_MENU_HEIGHT,
                paneRect,
              );

              setContextMenu({
                clickX: event.clientX,
                clickY: event.clientY,
                left: initialPos.left,
                top: initialPos.top,
                effectiveOffset,
                hasSelection: sel.to > sel.from,
              });
              return true;
            },
          }),
        ],
      });

      const view = new EditorView({
        state,
        parent: host,
      });
      viewRef.current = view;
      onStatsChangeRef.current(0, state.doc.length);

      return () => {
        clearDebounceTimer();
        if (flashTimerRef.current !== null) {
          window.clearTimeout(flashTimerRef.current);
          flashTimerRef.current = null;
        }
        if (scrollRafRef.current !== null) {
          window.cancelAnimationFrame(scrollRafRef.current);
          scrollRafRef.current = null;
        }
        view.destroy();
        viewRef.current = null;
      };
      // EditorView must only mount once; preferences & callbacks sync via Compartments & refs.
      // eslint-disable-next-line react-hooks/exhaustive-deps
    }, []);

    useEffect(() => {
      const view = viewRef.current;
      if (!view) {
        return;
      }
      view.dispatch({
        effects: fontSizeCompartmentRef.current.reconfigure(
          makeFontSizeTheme(sourceFontSize),
        ),
      });
    }, [sourceFontSize]);

    useEffect(() => {
      const view = viewRef.current;
      if (!view) {
        return;
      }
      view.dispatch({
        effects: lineWrapCompartmentRef.current.reconfigure(
          autoWrapLines ? EditorView.lineWrapping : [],
        ),
      });
    }, [autoWrapLines]);

    useEffect(() => {
      if (visible) {
        viewRef.current?.requestMeasure();
      } else {
        setContextMenu(null);
      }
    }, [visible]);

    useLayoutEffect(() => {
      if (!contextMenu || !menuRef.current || !hostRef.current) {
        return;
      }
      const paneRect = hostRef.current.getBoundingClientRect();
      const menuRect = menuRef.current.getBoundingClientRect();
      const clamped = clampMenuPosition(
        contextMenu.clickX,
        contextMenu.clickY,
        menuRect.width,
        menuRect.height,
        paneRect,
      );
      if (
        Math.abs(clamped.left - contextMenu.left) > 0.5 ||
        Math.abs(clamped.top - contextMenu.top) > 0.5
      ) {
        setContextMenu((prev) =>
          prev
            ? { ...prev, left: clamped.left, top: clamped.top }
            : null,
        );
      }
    }, [contextMenu]);

    useEffect(() => {
      if (!contextMenu) {
        return;
      }

      const firstEnabled = menuRef.current?.querySelector<HTMLButtonElement>(
        '[role="menuitem"]:not(:disabled)',
      );
      firstEnabled?.focus();

      const handleOutsidePointerDown = (event: PointerEvent) => {
        if (
          menuRef.current &&
          event.target instanceof Node &&
          !menuRef.current.contains(event.target)
        ) {
          setContextMenu(null);
        }
      };

      const handleWindowBlur = () => {
        setContextMenu(null);
      };

      const scroller = viewRef.current?.scrollDOM;
      const handleScroll = () => {
        setContextMenu(null);
      };

      window.addEventListener("pointerdown", handleOutsidePointerDown, true);
      window.addEventListener("blur", handleWindowBlur);
      scroller?.addEventListener("scroll", handleScroll, { passive: true });

      return () => {
        window.removeEventListener(
          "pointerdown",
          handleOutsidePointerDown,
          true,
        );
        window.removeEventListener("blur", handleWindowBlur);
        scroller?.removeEventListener("scroll", handleScroll);
      };
    }, [contextMenu !== null]);

    useImperativeHandle(
      ref,
      () => ({
        setExternalContent(
          fullHtml: string,
          newVersion: number,
          preserveScroll = true,
        ) {
          lastAcceptedVersionRef.current = newVersion;
          clearDebounceTimer();

          const view = viewRef.current;
          if (!view) {
            return;
          }

          const currentDoc = view.state.doc.toString();
          const prevScrollTop = view.scrollDOM.scrollTop;
          const prevScrollLeft = view.scrollDOM.scrollLeft;

          if (fullHtml !== currentDoc) {
            try {
              isApplyingExternalRef.current = true;
              view.dispatch({
                changes: { from: 0, to: currentDoc.length, insert: fullHtml },
                annotations: Transaction.addToHistory.of(false),
              });
            } finally {
              isApplyingExternalRef.current = false;
            }
          }

          if (scrollRafRef.current !== null) {
            window.cancelAnimationFrame(scrollRafRef.current);
          }
          scrollRafRef.current = window.requestAnimationFrame(() => {
            scrollRafRef.current = null;
            if (preserveScroll) {
              view.scrollDOM.scrollTop = prevScrollTop;
              view.scrollDOM.scrollLeft = prevScrollLeft;
            } else {
              view.scrollDOM.scrollTop = 0;
              view.scrollDOM.scrollLeft = 0;
            }
          });
        },

        applyFormattedHtml(formattedHtml: string) {
          clearDebounceTimer();
          const view = viewRef.current;
          if (!view) {
            return;
          }
          const currentDoc = view.state.doc.toString();
          if (formattedHtml !== currentDoc) {
            try {
              suppressDebounceRef.current = true;
              view.dispatch({
                changes: {
                  from: 0,
                  to: currentDoc.length,
                  insert: formattedHtml,
                },
              });
            } finally {
              suppressDebounceRef.current = false;
            }
          }
          onSyncSourceRef.current(
            formattedHtml,
            lastAcceptedVersionRef.current,
          );
        },

        getText() {
          return viewRef.current?.state.doc.toString() ?? "";
        },

        focus() {
          viewRef.current?.focus();
        },

        undo() {
          const view = viewRef.current;
          return view ? undo(view) : false;
        },

        redo() {
          const view = viewRef.current;
          return view ? redo(view) : false;
        },

        toggleComment() {
          const view = viewRef.current;
          return view ? toggleComment(view) : false;
        },

        pastePlainText(text: string) {
          const view = viewRef.current;
          if (!view) {
            return;
          }
          view.dispatch(view.state.replaceSelection(text));
          view.focus();
        },

        scrollToRange(range: SourceRange, selectRange: boolean) {
          const view = viewRef.current;
          if (!view) {
            return;
          }
          const clamped = clampSourceRange(range, view.state.doc.length);
          const effects: StateEffect<unknown>[] = [
            EditorView.scrollIntoView(clamped.from, { y: "center" }),
          ];
          if (clamped.to > clamped.from) {
            effects.push(setFlashEffect.of(clamped));
          }

          view.dispatch({
            selection: selectRange
              ? { anchor: clamped.from, head: clamped.to }
              : undefined,
            effects,
          });

          if (flashTimerRef.current !== null) {
            window.clearTimeout(flashTimerRef.current);
          }
          flashTimerRef.current = window.setTimeout(() => {
            flashTimerRef.current = null;
            viewRef.current?.dispatch({
              effects: clearFlashEffect.of(undefined),
            });
          }, 900);
        },

        setSearchQuery(query: string): FindMatchCounts {
          const view = viewRef.current;
          if (!view) {
            return { total: 0, current: 0, replaced: 0 };
          }

          view.dispatch({
            effects: setSearchQueryEffect.of(
              new SearchQuery({
                search: query,
                caseSensitive: false,
                literal: true,
              }),
            ),
          });

          if (query !== "") {
            const sel = view.state.selection.main;
            const selText = view.state.doc.sliceString(sel.from, sel.to);
            if (selText.toLowerCase() !== query.toLowerCase()) {
              findNext(view);
            }
          }

          const finalSel = view.state.selection.main;
          return countSearchMatches(
            view.state.doc,
            query,
            finalSel.from,
            finalSel.to,
          );
        },

        findNextMatch(): FindMatchCounts {
          const view = viewRef.current;
          if (!view) {
            return { total: 0, current: 0, replaced: 0 };
          }
          const query = getSearchQuery(view.state);
          if (!query.valid) {
            return { total: 0, current: 0, replaced: 0 };
          }
          findNext(view);
          const sel = view.state.selection.main;
          return countSearchMatches(
            view.state.doc,
            query.search,
            sel.from,
            sel.to,
          );
        },

        findPrevMatch(): FindMatchCounts {
          const view = viewRef.current;
          if (!view) {
            return { total: 0, current: 0, replaced: 0 };
          }
          const query = getSearchQuery(view.state);
          if (!query.valid) {
            return { total: 0, current: 0, replaced: 0 };
          }
          findPrevious(view);
          const sel = view.state.selection.main;
          return countSearchMatches(
            view.state.doc,
            query.search,
            sel.from,
            sel.to,
          );
        },

        replaceCurrentMatch(replacement: string): FindMatchCounts {
          const view = viewRef.current;
          if (!view) {
            return { total: 0, current: 0, replaced: 0 };
          }
          const query = getSearchQuery(view.state);
          if (!query.valid) {
            return { total: 0, current: 0, replaced: 0 };
          }

          view.dispatch({
            effects: setSearchQueryEffect.of(
              new SearchQuery({
                search: query.search,
                replace: replacement,
                caseSensitive: false,
                literal: true,
              }),
            ),
          });

          let sel = view.state.selection.main;
          let selText = view.state.doc.sliceString(sel.from, sel.to);
          if (selText.toLowerCase() !== query.search.toLowerCase()) {
            findNext(view);
            sel = view.state.selection.main;
            selText = view.state.doc.sliceString(sel.from, sel.to);
          }

          let didReplace = false;
          if (
            sel.to > sel.from &&
            selText.toLowerCase() === query.search.toLowerCase()
          ) {
            didReplace = replaceNext(view);
          }

          const afterSel = view.state.selection.main;
          const counts = countSearchMatches(
            view.state.doc,
            query.search,
            afterSel.from,
            afterSel.to,
          );
          return { ...counts, replaced: didReplace ? 1 : 0 };
        },

        replaceAllMatches(replacement: string): FindMatchCounts {
          const view = viewRef.current;
          if (!view) {
            return { total: 0, current: 0, replaced: 0 };
          }
          const query = getSearchQuery(view.state);
          if (!query.valid) {
            return { total: 0, current: 0, replaced: 0 };
          }

          const sel = view.state.selection.main;
          const before = countSearchMatches(
            view.state.doc,
            query.search,
            sel.from,
            sel.to,
          );
          if (before.total === 0) {
            return { total: 0, current: 0, replaced: 0 };
          }

          view.dispatch({
            effects: setSearchQueryEffect.of(
              new SearchQuery({
                search: query.search,
                replace: replacement,
                caseSensitive: false,
                literal: true,
              }),
            ),
          });
          replaceAll(view);

          return { total: 0, current: 0, replaced: before.total };
        },

        clearSearch() {
          const view = viewRef.current;
          if (!view) {
            return;
          }
          view.dispatch({
            effects: setSearchQueryEffect.of(
              new SearchQuery({
                search: "",
                caseSensitive: false,
                literal: true,
              }),
            ),
          });
        },
      }),
      [],
    );

    const closeMenuAndFocusEditor = () => {
      setContextMenu(null);
      viewRef.current?.focus();
    };

    const handleMenuKeyDown = (event: ReactKeyboardEvent<HTMLDivElement>) => {
      const container = menuRef.current;
      if (!container) {
        return;
      }

      if (event.key === "Escape" || event.key === "Tab") {
        event.preventDefault();
        closeMenuAndFocusEditor();
        return;
      }

      const items = Array.from(
        container.querySelectorAll<HTMLButtonElement>(
          '[role="menuitem"]:not(:disabled)',
        ),
      );
      if (items.length === 0) {
        return;
      }

      const currentIndex = items.indexOf(
        document.activeElement as HTMLButtonElement,
      );

      if (event.key === "ArrowDown") {
        event.preventDefault();
        const nextIndex =
          currentIndex >= 0 ? (currentIndex + 1) % items.length : 0;
        items[nextIndex].focus();
      } else if (event.key === "ArrowUp") {
        event.preventDefault();
        const prevIndex =
          currentIndex >= 0
            ? (currentIndex - 1 + items.length) % items.length
            : items.length - 1;
        items[prevIndex].focus();
      } else if (event.key === "Home") {
        event.preventDefault();
        items[0].focus();
      } else if (event.key === "End") {
        event.preventDefault();
        items[items.length - 1].focus();
      }
    };

    const handleContextLocate = () => {
      if (!contextMenu) {
        return;
      }
      const offset = contextMenu.effectiveOffset;
      closeMenuAndFocusEditor();
      onLocateInPreviewRef.current(offset);
    };

    const handleContextCut = () => {
      const view = viewRef.current;
      if (!view) {
        closeMenuAndFocusEditor();
        return;
      }
      const sel = view.state.selection.main;
      if (sel.to > sel.from) {
        const text = view.state.sliceDoc(sel.from, sel.to);
        void navigator.clipboard?.writeText(text).catch(() => {});
        view.dispatch(view.state.replaceSelection(""));
      }
      closeMenuAndFocusEditor();
    };

    const handleContextCopy = () => {
      const view = viewRef.current;
      if (view) {
        const sel = view.state.selection.main;
        if (sel.to > sel.from) {
          const text = view.state.sliceDoc(sel.from, sel.to);
          void navigator.clipboard?.writeText(text).catch(() => {});
        }
      }
      closeMenuAndFocusEditor();
    };

    const handleContextPaste = () => {
      const view = viewRef.current;
      closeMenuAndFocusEditor();
      if (!view) {
        return;
      }
      void navigator.clipboard
        ?.readText()
        .then((text) => {
          if (text && viewRef.current) {
            viewRef.current.dispatch(viewRef.current.state.replaceSelection(text));
            viewRef.current.focus();
          }
        })
        .catch(() => {});
    };

    const handleContextSelectAll = () => {
      const view = viewRef.current;
      if (view) {
        selectAll(view);
      }
      closeMenuAndFocusEditor();
    };

    const handleContextFormat = () => {
      closeMenuAndFocusEditor();
      onFormatSourceRef.current();
    };

    const handleContextToggleComment = () => {
      const view = viewRef.current;
      if (view) {
        toggleComment(view);
      }
      closeMenuAndFocusEditor();
    };

    return (
      <div
        ref={hostRef}
        className="folio-cm-host"
        style={visible ? undefined : { display: "none" }}
      >
        {contextMenu && (
          <div
            ref={menuRef}
            role="menu"
            aria-label={t("源码编辑器上下文菜单", "Source Editor Context Menu", language)}
            className="folio-context-menu"
            style={{
              left: `${contextMenu.left}px`,
              top: `${contextMenu.top}px`,
            }}
            onKeyDown={handleMenuKeyDown}
          >
            <button
              type="button"
              role="menuitem"
              className="folio-context-menu-item"
              onClick={handleContextLocate}
            >
              <span>{t("在预览中定位", "Locate in Preview", language)}</span>
            </button>

            <hr aria-hidden="true" className="folio-context-menu-sep" />

            <button
              type="button"
              role="menuitem"
              className="folio-context-menu-item"
              disabled={!contextMenu.hasSelection}
              onClick={handleContextCut}
            >
              <span>{t("剪切", "Cut", language)}</span>
            </button>
            <button
              type="button"
              role="menuitem"
              className="folio-context-menu-item"
              disabled={!contextMenu.hasSelection}
              onClick={handleContextCopy}
            >
              <span>{t("复制", "Copy", language)}</span>
            </button>
            <button
              type="button"
              role="menuitem"
              className="folio-context-menu-item"
              onClick={handleContextPaste}
            >
              <span>{t("粘贴", "Paste", language)}</span>
            </button>
            <button
              type="button"
              role="menuitem"
              className="folio-context-menu-item"
              onClick={handleContextSelectAll}
            >
              <span>{t("全选", "Select All", language)}</span>
            </button>

            <hr aria-hidden="true" className="folio-context-menu-sep" />

            <button
              type="button"
              role="menuitem"
              className="folio-context-menu-item"
              onClick={handleContextFormat}
            >
              <span>{t("格式化 HTML", "Format HTML", language)}</span>
            </button>
            <button
              type="button"
              role="menuitem"
              className="folio-context-menu-item"
              onClick={handleContextToggleComment}
            >
              <span>{t("切换注释", "Toggle Comment", language)}</span>
            </button>
          </div>
        )}
      </div>
    );
  },
);

export default SourceEditor;
