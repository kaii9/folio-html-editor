import {
  useEffect,
  useId,
  useRef,
  useState,
  type CSSProperties,
} from "react";
import {
  AlignCenter,
  AlignJustify,
  AlignLeft,
  AlignRight,
  Braces,
  Check,
  Palette,
  Plus,
  X,
} from "lucide-react";
import { t } from "../l10n.ts";
import type {
  CSSVariable,
  InspectorElementDto,
  StyleBlock,
} from "../types.ts";
import {
  THEME_PRESETS,
  buildElementStylePatch,
  buildRangeCssVars,
  computePresetVariableUpdates,
  deriveElementInspectorState,
  normalizeColorHex,
  type ElementInspectorState,
} from "./inspectorUtils.ts";

export interface InspectorPanelProps {
  isOpen: boolean;
  element: InspectorElementDto;
  rootVariables: CSSVariable[];
  styleBlocks: StyleBlock[];
  language: string;
  onUpdateElement: (
    elementId: string,
    classes: string[],
    inlineStyle: Record<string, string>,
  ) => void;
  onUpsertClassRule: (
    className: string,
    declarations: Record<string, string>,
  ) => void;
  onUpdateRootVariable: (name: string, value: string) => void;
  onInsertBaseTheme: () => void;
  onUpdateCssBlock: (blockIndex: number, css: string) => void;
  onAppendCssBlock: () => void;
}

type InspectorTab = 0 | 1 | 2;
type AlignMode = "left" | "center" | "right" | "justify";

const ALIGN_OPTIONS: ReadonlyArray<{
  mode: AlignMode;
  zhTip: string;
  enTip: string;
}> = [
  { mode: "left", zhTip: "左对齐", enTip: "Align Left" },
  { mode: "center", zhTip: "居中对齐", enTip: "Align Center" },
  { mode: "right", zhTip: "右对齐", enTip: "Align Right" },
  { mode: "justify", zhTip: "两端对齐", enTip: "Justify" },
];

function renderAlignIcon(mode: AlignMode) {
  switch (mode) {
    case "left":
      return <AlignLeft size={14} aria-hidden="true" />;
    case "center":
      return <AlignCenter size={14} aria-hidden="true" />;
    case "right":
      return <AlignRight size={14} aria-hidden="true" />;
    case "justify":
      return <AlignJustify size={14} aria-hidden="true" />;
  }
}

export function InspectorPanel(props: InspectorPanelProps) {
  const {
    isOpen,
    element,
    rootVariables,
    styleBlocks,
    language,
    onUpdateElement,
    onUpsertClassRule,
    onUpdateRootVariable,
    onInsertBaseTheme,
    onUpdateCssBlock,
    onAppendCssBlock,
  } = props;

  const baseId = useId();
  const [selectedTab, setSelectedTab] = useState<InspectorTab>(0);

  // Element tab state
  const [elementState, setElementState] = useState<ElementInspectorState>(() =>
    deriveElementInspectorState(element),
  );
  const [elementIdDraft, setElementIdDraft] = useState<string>(
    () => element.id ?? "",
  );
  const [newClassInput, setNewClassInput] = useState<string>("");
  const [applyToClassScope, setApplyToClassScope] = useState<boolean>(false);

  const isIdFocusedRef = useRef<boolean>(false);
  const lastCommittedIdRef = useRef<string>(element.id ?? "");

  // Theme tab state
  const [varDrafts, setVarDrafts] = useState<Record<string, string>>(() => {
    const next: Record<string, string> = {};
    for (const v of rootVariables) {
      next[v.name] = v.value;
    }
    return next;
  });
  const focusedVarNameRef = useRef<string | null>(null);
  const lastCommittedVarsRef = useRef<Record<string, string>>({});

  // CSS tab state
  const [cssDrafts, setCssDrafts] = useState<string[]>(() =>
    styleBlocks.map((b) => b.css),
  );
  const focusedCssIndexRef = useRef<number | null>(null);
  const cssTimersRef = useRef<Map<number, number>>(new Map());
  const lastCommittedCssRef = useRef<string[]>(styleBlocks.map((b) => b.css));
  const onUpdateCssBlockRef = useRef(onUpdateCssBlock);
  onUpdateCssBlockRef.current = onUpdateCssBlock;

  // Sync element state from backend snapshot without clobbering focused ID input
  useEffect(() => {
    const derived = deriveElementInspectorState(element);
    setElementState((prev) => {
      const preservedScope =
        prev.selectedClassForScope &&
        derived.classList.includes(prev.selectedClassForScope)
          ? prev.selectedClassForScope
          : derived.selectedClassForScope;
      return {
        ...derived,
        selectedClassForScope: preservedScope,
      };
    });

    if (derived.classList.length === 0) {
      setApplyToClassScope(false);
    }

    if (!isIdFocusedRef.current) {
      setElementIdDraft(derived.elementId);
      lastCommittedIdRef.current = derived.elementId;
    }
  }, [element]);

  // Sync root variable drafts without clobbering active variable text input
  useEffect(() => {
    setVarDrafts((prev) => {
      const next: Record<string, string> = {};
      for (const variable of rootVariables) {
        if (
          focusedVarNameRef.current === variable.name &&
          Object.prototype.hasOwnProperty.call(prev, variable.name)
        ) {
          next[variable.name] = prev[variable.name];
        } else {
          next[variable.name] = variable.value;
          lastCommittedVarsRef.current[variable.name] = variable.value;
        }
      }
      return next;
    });
  }, [rootVariables]);

  // Sync CSS block drafts without clobbering active or pending debounced edits
  useEffect(() => {
    for (const [idx, timerId] of cssTimersRef.current.entries()) {
      if (idx >= styleBlocks.length) {
        window.clearTimeout(timerId);
        cssTimersRef.current.delete(idx);
      }
    }

    setCssDrafts((prev) =>
      styleBlocks.map((block, idx) => {
        const isFocusedOrPending =
          focusedCssIndexRef.current === idx || cssTimersRef.current.has(idx);
        if (isFocusedOrPending && idx < prev.length) {
          return prev[idx];
        }
        lastCommittedCssRef.current[idx] = block.css;
        return block.css;
      }),
    );
  }, [styleBlocks]);

  // Clear pending CSS debounce timers on unmount
  useEffect(() => {
    const timers = cssTimersRef.current;
    return () => {
      for (const timerId of timers.values()) {
        window.clearTimeout(timerId);
      }
      timers.clear();
    };
  }, []);

  if (!isOpen) {
    return null;
  }

  const commitElementStyles = (nextState: ElementInspectorState) => {
    const patch = buildElementStylePatch(nextState);
    if (applyToClassScope && nextState.selectedClassForScope) {
      if (Object.keys(patch).length > 0) {
        onUpsertClassRule(nextState.selectedClassForScope, patch);
      }
    } else {
      onUpdateElement(elementIdDraft, nextState.classList, patch);
    }
  };

  const commitIdIfChanged = (forceOnEnter: boolean) => {
    if (forceOnEnter || elementIdDraft !== lastCommittedIdRef.current) {
      if (elementIdDraft !== lastCommittedIdRef.current || forceOnEnter) {
        lastCommittedIdRef.current = elementIdDraft;
        onUpdateElement(elementIdDraft, elementState.classList, {});
      }
    }
  };

  const handleAddClass = () => {
    const trimmed = newClassInput.trim();
    if (!trimmed) {
      return;
    }
    if (!elementState.classList.includes(trimmed)) {
      const nextClasses = [...elementState.classList, trimmed];
      const nextScope = elementState.selectedClassForScope || trimmed;
      setElementState((prev) => ({
        ...prev,
        classList: nextClasses,
        selectedClassForScope: nextScope,
      }));
      onUpdateElement(elementIdDraft, nextClasses, {});
    }
    setNewClassInput("");
  };

  const handleRemoveClass = (cls: string) => {
    const nextClasses = elementState.classList.filter((item) => item !== cls);
    const nextScope =
      elementState.selectedClassForScope === cls
        ? (nextClasses[0] ?? "")
        : elementState.selectedClassForScope;

    if (nextClasses.length === 0) {
      setApplyToClassScope(false);
    }

    setElementState((prev) => ({
      ...prev,
      classList: nextClasses,
      selectedClassForScope: nextScope,
    }));
    onUpdateElement(elementIdDraft, nextClasses, {});
  };

  const handleSelectAlign = (mode: AlignMode) => {
    const nextState: ElementInspectorState = {
      ...elementState,
      textAlign: mode,
      hasExplicitTextAlign: true,
    };
    setElementState(nextState);
    commitElementStyles(nextState);
  };

  const handleSliderChange = (
    field: "marginTop" | "marginBottom" | "paddingValue" | "borderRadiusValue",
    value: number,
  ) => {
    const nextState: ElementInspectorState = {
      ...elementState,
      [field]: value,
      hasExplicitMarginTop:
        field === "marginTop" ? true : elementState.hasExplicitMarginTop,
      hasExplicitMarginBottom:
        field === "marginBottom" ? true : elementState.hasExplicitMarginBottom,
      hasExplicitPadding:
        field === "paddingValue" ? true : elementState.hasExplicitPadding,
      hasExplicitBorderRadius:
        field === "borderRadiusValue"
          ? true
          : elementState.hasExplicitBorderRadius,
    };
    setElementState(nextState);
    commitElementStyles(nextState);
  };

  const commitRootVariable = (name: string, force: boolean) => {
    const draft = varDrafts[name];
    if (draft === undefined) {
      return;
    }
    if (force || draft !== lastCommittedVarsRef.current[name]) {
      lastCommittedVarsRef.current[name] = draft;
      onUpdateRootVariable(name, draft);
    }
  };

  const handleApplyPreset = (preset: (typeof THEME_PRESETS)[number]) => {
    const updates = computePresetVariableUpdates(rootVariables, preset);
    if (updates.length === 0) {
      return;
    }
    setVarDrafts((prev) => {
      const next = { ...prev };
      for (const upd of updates) {
        next[upd.name] = upd.value;
        lastCommittedVarsRef.current[upd.name] = upd.value;
      }
      return next;
    });
    for (const upd of updates) {
      onUpdateRootVariable(upd.name, upd.value);
    }
  };

  const handleCssChange = (index: number, nextCss: string) => {
    setCssDrafts((prev) => {
      const next = [...prev];
      next[index] = nextCss;
      return next;
    });

    const existingTimer = cssTimersRef.current.get(index);
    if (existingTimer !== undefined) {
      window.clearTimeout(existingTimer);
    }

    const timerId = window.setTimeout(() => {
      cssTimersRef.current.delete(index);
      if (lastCommittedCssRef.current[index] !== nextCss) {
        lastCommittedCssRef.current[index] = nextCss;
        onUpdateCssBlockRef.current(index, nextCss);
      }
    }, 180);

    cssTimersRef.current.set(index, timerId);
  };

  const flushCssBlock = (index: number) => {
    const existingTimer = cssTimersRef.current.get(index);
    if (existingTimer !== undefined) {
      window.clearTimeout(existingTimer);
      cssTimersRef.current.delete(index);
    }
    const draft = cssDrafts[index];
    if (draft !== undefined && draft !== lastCommittedCssRef.current[index]) {
      lastCommittedCssRef.current[index] = draft;
      onUpdateCssBlockRef.current(index, draft);
    }
  };

  const idInputId = `${baseId}-element-id`;
  const addClassInputId = `${baseId}-add-class`;
  const marginTopId = `${baseId}-margin-top`;
  const marginBottomId = `${baseId}-margin-bottom`;
  const paddingId = `${baseId}-padding`;
  const radiusId = `${baseId}-border-radius`;

  const marginTopVal = Math.round(elementState.marginTop);
  const marginBottomVal = Math.round(elementState.marginBottom);
  const paddingVal = Math.round(elementState.paddingValue);
  const radiusVal = Math.round(elementState.borderRadiusValue);

  const sliderItems: ReadonlyArray<{
    id: string;
    field: "marginTop" | "marginBottom" | "paddingValue" | "borderRadiusValue";
    label: string;
    value: number;
    min: number;
    max: number;
  }> = [
    {
      id: marginTopId,
      field: "marginTop",
      label: t("上边距", "Margin Top", language),
      value: marginTopVal,
      min: 0,
      max: 48,
    },
    {
      id: marginBottomId,
      field: "marginBottom",
      label: t("下边距", "Margin Bottom", language),
      value: marginBottomVal,
      min: 0,
      max: 48,
    },
    {
      id: paddingId,
      field: "paddingValue",
      label: t("内边距", "Padding", language),
      value: paddingVal,
      min: 0,
      max: 36,
    },
    {
      id: radiusId,
      field: "borderRadiusValue",
      label: t("圆角", "Border Radius", language),
      value: radiusVal,
      min: 0,
      max: 24,
    },
  ];

  return (
    <aside
      className="folio-inspector"
      aria-label={t("属性检查器", "Inspector", language)}
    >
      <div className="folio-pane-header folio-inspector-header">
        <div
          role="tablist"
          aria-label={t("检查器标签页", "Inspector Tabs", language)}
          className="folio-inspector-tabs"
        >
          <button
            type="button"
            role="tab"
            aria-selected={selectedTab === 0}
            className={`folio-inspector-tab${selectedTab === 0 ? " is-active" : ""}`}
            title={t("元素属性检查器", "Element Inspector", language)}
            onClick={() => setSelectedTab(0)}
          >
            {t("元素", "Element", language)}
          </button>

          <button
            type="button"
            role="tab"
            aria-selected={selectedTab === 1}
            className={`folio-inspector-tab${selectedTab === 1 ? " is-active" : ""}`}
            title={t(
              "主题变量与可视化调色",
              "Theme Variables & Color Palette",
              language,
            )}
            onClick={() => setSelectedTab(1)}
          >
            {t("主题", "Theme", language)}
          </button>

          <button
            type="button"
            role="tab"
            aria-selected={selectedTab === 2}
            className={`folio-inspector-tab${selectedTab === 2 ? " is-active" : ""}`}
            title={t(
              "文档样式块检查器",
              "Document Style Block Inspector",
              language,
            )}
            onClick={() => setSelectedTab(2)}
          >
            CSS
          </button>
        </div>
      </div>

      <div role="tabpanel" className="folio-inspector-body folio-scroller">
        {selectedTab === 0 && (
          <div className="folio-inspector-content">
            <section className="folio-inspector-section">
              <div className="folio-inspector-section-title">
                {t("标签与标识符", "Tag & Identifier", language)}
              </div>

              <div className="folio-inspector-field-row">
                <span className="folio-inspector-field-label">
                  {t("标签", "Tag", language)}
                </span>
                <span className="folio-inspector-tag-badge">
                  &lt;{elementState.selectedTag}&gt;
                </span>
              </div>

              <div className="folio-inspector-field-row">
                <label
                  htmlFor={idInputId}
                  className="folio-inspector-field-label"
                >
                  ID
                </label>
                <input
                  id={idInputId}
                  type="text"
                  className="folio-input folio-inspector-input folio-inspector-mono-input"
                  value={elementIdDraft}
                  placeholder="element-id"
                  onFocus={() => {
                    isIdFocusedRef.current = true;
                  }}
                  onChange={(e) => setElementIdDraft(e.target.value)}
                  onKeyDown={(e) => {
                    if (e.key === "Enter") {
                      e.preventDefault();
                      commitIdIfChanged(true);
                    }
                  }}
                  onBlur={() => {
                    isIdFocusedRef.current = false;
                    commitIdIfChanged(false);
                  }}
                />
              </div>
            </section>

            <div className="folio-hairline-h" />

            <section className="folio-inspector-section">
              <div className="folio-inspector-section-title">
                {t("CLASS 类名", "Class Names", language)}
              </div>

              {elementState.classList.length === 0 ? (
                <div className="folio-inspector-muted">
                  {t("无类名", "No classes", language)}
                </div>
              ) : (
                <div className="folio-inspector-chips">
                  {elementState.classList.map((cls) => {
                    const isSelected =
                      elementState.selectedClassForScope === cls;
                    return (
                      <div
                        key={cls}
                        className={`folio-inspector-chip${isSelected ? " is-selected" : ""}`}
                      >
                        <button
                          type="button"
                          className="folio-inspector-chip-select"
                          aria-pressed={isSelected}
                          aria-label={t(
                            `选择 .${cls} 作为样式同步作用域`,
                            `Select .${cls} as style sync scope`,
                            language,
                          )}
                          title={t(
                            `选择 .${cls} 作为样式同步作用域`,
                            `Select .${cls} as style sync scope`,
                            language,
                          )}
                          onClick={() =>
                            setElementState((prev) => ({
                              ...prev,
                              selectedClassForScope: cls,
                            }))
                          }
                        >
                          {isSelected && (
                            <Check
                              size={10}
                              className="folio-inspector-chip-check"
                              aria-hidden="true"
                            />
                          )}
                          <span>{cls}</span>
                        </button>

                        <button
                          type="button"
                          className="folio-inspector-chip-remove"
                          aria-label={t(
                            `移除类名 ${cls}`,
                            `Remove class ${cls}`,
                            language,
                          )}
                          title={t(
                            `移除类名 ${cls}`,
                            `Remove class ${cls}`,
                            language,
                          )}
                          onClick={() => handleRemoveClass(cls)}
                        >
                          <X size={10} aria-hidden="true" />
                        </button>
                      </div>
                    );
                  })}
                </div>
              )}

              <div className="folio-inspector-add-row">
                <input
                  id={addClassInputId}
                  type="text"
                  className="folio-input folio-inspector-input folio-inspector-mono-input"
                  value={newClassInput}
                  placeholder={t("添加类名...", "Add class...", language)}
                  aria-label={t("添加类名", "Add class", language)}
                  onChange={(e) => setNewClassInput(e.target.value)}
                  onKeyDown={(e) => {
                    if (e.key === "Enter") {
                      e.preventDefault();
                      handleAddClass();
                    }
                  }}
                />
                <button
                  type="button"
                  className="folio-btn folio-inspector-add-btn"
                  aria-label={t("添加类名", "Add Class", language)}
                  title={t("添加类名", "Add Class", language)}
                  onClick={handleAddClass}
                >
                  <Plus size={12} aria-hidden="true" />
                </button>
              </div>
            </section>

            <div className="folio-hairline-h" />

            <section className="folio-inspector-section">
              <div className="folio-inspector-section-head">
                <div className="folio-inspector-section-title">
                  {t("快捷排版与样式", "Quick Typography & Styles", language)}
                </div>

                {elementState.classList.length > 0 &&
                  elementState.selectedClassForScope && (
                    <div
                      className="folio-inspector-scope"
                      role="group"
                      aria-label={t("样式作用域", "Style Scope", language)}
                    >
                      <button
                        type="button"
                        className={`folio-inspector-scope-btn${!applyToClassScope ? " is-active" : ""}`}
                        aria-pressed={!applyToClassScope}
                        title={t(
                          "仅修改当前选中元素的内联样式",
                          "Modify inline styles for this element only",
                          language,
                        )}
                        onClick={() => setApplyToClassScope(false)}
                      >
                        {t("仅此元素", "This Element", language)}
                      </button>
                      <button
                        type="button"
                        className={`folio-inspector-scope-btn${applyToClassScope ? " is-active" : ""}`}
                        aria-pressed={applyToClassScope}
                        title={t(
                          `同步修改 .${elementState.selectedClassForScope} 规则到样式表`,
                          `Sync changes to .${elementState.selectedClassForScope} in stylesheet`,
                          language,
                        )}
                        onClick={() => setApplyToClassScope(true)}
                      >
                        <span>{t("同步", "Sync", language)}</span>
                        <span className="folio-inspector-scope-class">
                          .{elementState.selectedClassForScope}
                        </span>
                      </button>
                    </div>
                  )}
              </div>

              <div className="folio-inspector-align-row">
                <span className="folio-inspector-field-label">
                  {t("对齐", "Align", language)}
                </span>
                <div
                  className="folio-inspector-align-group"
                  role="group"
                  aria-label={t("文本对齐", "Text Alignment", language)}
                >
                  {ALIGN_OPTIONS.map((opt) => {
                    const tip = t(opt.zhTip, opt.enTip, language);
                    const isActive = elementState.textAlign === opt.mode;
                    return (
                      <button
                        key={opt.mode}
                        type="button"
                        className={`folio-icon-btn folio-inspector-align-btn${isActive ? " is-active" : ""}`}
                        aria-pressed={isActive}
                        aria-label={tip}
                        title={tip}
                        onClick={() => handleSelectAlign(opt.mode)}
                      >
                        {renderAlignIcon(opt.mode)}
                      </button>
                    );
                  })}
                </div>
              </div>

              {sliderItems.map((item) => (
                <div key={item.id} className="folio-inspector-slider-row">
                  <div className="folio-inspector-slider-head">
                    <label
                      htmlFor={item.id}
                      className="folio-inspector-slider-label"
                    >
                      {item.label}
                    </label>
                    <span className="folio-inspector-slider-value">
                      {item.value} px
                    </span>
                  </div>
                  <input
                    id={item.id}
                    type="range"
                    className="folio-range"
                    min={item.min}
                    max={item.max}
                    step={2}
                    value={item.value}
                    aria-valuetext={`${item.value} px`}
                    style={
                      buildRangeCssVars(
                        item.value,
                        item.min,
                        item.max,
                      ) as CSSProperties
                    }
                    onChange={(e) =>
                      handleSliderChange(item.field, Number(e.target.value))
                    }
                  />
                </div>
              ))}
            </section>
          </div>
        )}

        {selectedTab === 1 && (
          <div className="folio-inspector-content">
            {rootVariables.length === 0 ? (
              <div className="folio-inspector-empty">
                <Palette
                  size={26}
                  className="folio-inspector-empty-icon"
                  aria-hidden="true"
                />
                <div className="folio-inspector-empty-title">
                  {t(
                    "当前文档未定义 :root CSS 变量",
                    "No :root CSS variables defined in document",
                    language,
                  )}
                </div>
                <button
                  type="button"
                  className="folio-btn"
                  title={t(
                    "向样式表中插入基础主题变量",
                    "Insert base theme variables into stylesheet",
                    language,
                  )}
                  onClick={onInsertBaseTheme}
                >
                  <Plus size={12} aria-hidden="true" />
                  <span>
                    {t(
                      "插入基础主题变量",
                      "Insert Base Theme Variables",
                      language,
                    )}
                  </span>
                </button>
              </div>
            ) : (
              <>
                <section className="folio-inspector-section">
                  <div className="folio-inspector-section-title">
                    {t("CSS 变量", "CSS Variables", language)}
                  </div>

                  <div className="folio-inspector-var-list">
                    {rootVariables.map((variable) => {
                      const draftValue =
                        varDrafts[variable.name] ?? variable.value;
                      return (
                        <div
                          key={variable.name}
                          className="folio-inspector-var-row"
                        >
                          <span
                            className="folio-inspector-var-name"
                            title={variable.name}
                          >
                            {variable.name}
                          </span>

                          {variable.isColor ? (
                            <div className="folio-inspector-var-controls">
                              <input
                                type="color"
                                className="folio-inspector-color"
                                value={normalizeColorHex(draftValue)}
                                aria-label={t(
                                  `${variable.name} 颜色选择器`,
                                  `${variable.name} color picker`,
                                  language,
                                )}
                                onChange={(e) => {
                                  const next = e.target.value;
                                  setVarDrafts((prev) => ({
                                    ...prev,
                                    [variable.name]: next,
                                  }));
                                  lastCommittedVarsRef.current[variable.name] =
                                    next;
                                  onUpdateRootVariable(variable.name, next);
                                }}
                              />
                              <input
                                type="text"
                                className="folio-input folio-inspector-var-input folio-inspector-var-input--hex folio-inspector-mono-input"
                                value={draftValue}
                                placeholder="#000000"
                                aria-label={t(
                                  `${variable.name} 色值`,
                                  `${variable.name} color value`,
                                  language,
                                )}
                                onFocus={() => {
                                  focusedVarNameRef.current = variable.name;
                                }}
                                onChange={(e) => {
                                  const next = e.target.value;
                                  setVarDrafts((prev) => ({
                                    ...prev,
                                    [variable.name]: next,
                                  }));
                                }}
                                onKeyDown={(e) => {
                                  if (e.key === "Enter") {
                                    e.preventDefault();
                                    commitRootVariable(variable.name, true);
                                  }
                                }}
                                onBlur={() => {
                                  focusedVarNameRef.current = null;
                                  commitRootVariable(variable.name, false);
                                }}
                              />
                            </div>
                          ) : (
                            <input
                              type="text"
                              className="folio-input folio-inspector-var-input folio-inspector-mono-input"
                              value={draftValue}
                              placeholder={t("值", "Value", language)}
                              aria-label={t(
                                `${variable.name} 变量值`,
                                `${variable.name} value`,
                                language,
                              )}
                              onFocus={() => {
                                focusedVarNameRef.current = variable.name;
                              }}
                              onChange={(e) => {
                                const next = e.target.value;
                                setVarDrafts((prev) => ({
                                  ...prev,
                                  [variable.name]: next,
                                }));
                              }}
                              onKeyDown={(e) => {
                                if (e.key === "Enter") {
                                  e.preventDefault();
                                  commitRootVariable(variable.name, true);
                                }
                              }}
                              onBlur={() => {
                                focusedVarNameRef.current = null;
                                commitRootVariable(variable.name, false);
                              }}
                            />
                          )}
                        </div>
                      );
                    })}
                  </div>
                </section>

                <div className="folio-hairline-h" />

                <section className="folio-inspector-section">
                  <div className="folio-inspector-section-title">
                    {t("主题预设", "Theme Presets", language)}
                  </div>

                  <div className="folio-inspector-presets">
                    {THEME_PRESETS.map((preset) => {
                      const label = t(preset.zhName, preset.enName, language);
                      return (
                        <button
                          key={preset.id}
                          type="button"
                          className="folio-btn folio-inspector-preset-btn"
                          title={t(
                            `应用 ${label} 预设`,
                            `Apply ${label} preset`,
                            language,
                          )}
                          onClick={() => handleApplyPreset(preset)}
                        >
                          <span
                            className="folio-inspector-preset-dots"
                            aria-hidden="true"
                          >
                            <span
                              className="folio-inspector-preset-dot"
                              style={{ backgroundColor: preset.bg }}
                            />
                            <span
                              className="folio-inspector-preset-dot"
                              style={{ backgroundColor: preset.text }}
                            />
                            <span
                              className="folio-inspector-preset-dot"
                              style={{ backgroundColor: preset.accent }}
                            />
                          </span>
                          <span className="folio-inspector-preset-name">
                            {label}
                          </span>
                        </button>
                      );
                    })}
                  </div>
                </section>
              </>
            )}
          </div>
        )}

        {selectedTab === 2 && (
          <div className="folio-inspector-content">
            {styleBlocks.length === 0 ? (
              <div className="folio-inspector-empty">
                <Braces
                  size={26}
                  className="folio-inspector-empty-icon"
                  aria-hidden="true"
                />
                <div className="folio-inspector-empty-title">
                  {t(
                    "当前文档没有 <style> 样式块",
                    "No <style> blocks in current document",
                    language,
                  )}
                </div>
                <button
                  type="button"
                  className="folio-btn"
                  title={t("添加新的 style 标签", "Add new style tag", language)}
                  onClick={onAppendCssBlock}
                >
                  <Plus size={12} aria-hidden="true" />
                  <span>{t("新建 <style>", "New <style>", language)}</span>
                </button>
              </div>
            ) : (
              styleBlocks.map((block, index) => {
                const editorId = `${baseId}-css-block-${index}`;
                const value = cssDrafts[index] ?? block.css;
                return (
                  <section
                    key={`${index}-${block.id}`}
                    className="folio-inspector-section folio-inspector-css-section"
                  >
                    <label
                      htmlFor={editorId}
                      className="folio-inspector-css-label"
                    >
                      <span>
                        {t(
                          `样式块 #${index + 1}`,
                          `Style Block #${index + 1}`,
                          language,
                        )}
                      </span>
                      {block.id && (
                        <span className="folio-inspector-block-id">
                          ({block.id})
                        </span>
                      )}
                    </label>
                    <textarea
                      id={editorId}
                      className="folio-textarea folio-inspector-css-editor"
                      value={value}
                      spellCheck={false}
                      onFocus={() => {
                        focusedCssIndexRef.current = index;
                      }}
                      onChange={(e) => handleCssChange(index, e.target.value)}
                      onBlur={() => {
                        if (focusedCssIndexRef.current === index) {
                          focusedCssIndexRef.current = null;
                        }
                        flushCssBlock(index);
                      }}
                    />
                  </section>
                );
              })
            )}
          </div>
        )}
      </div>
    </aside>
  );
}

export default InspectorPanel;
