import { useMemo, useState } from "react";
import {
  FileText,
  Folder,
  FolderPlus,
  Highlighter,
  ListTree,
  Search,
  Trash2,
  X,
} from "lucide-react";
import { SHORTCUTS, resolveIsChinese, t } from "../l10n.ts";
import type {
  FolderFileDto,
  OutlineItem,
  ReadingAnnotation,
} from "../types.ts";
import { normalizeColorToHex } from "../utils/layoutMath.ts";

export interface SidebarProps {
  isOpen: boolean;
  selectedTab: number;
  folderPath: string | null;
  folderFiles: FolderFileDto[];
  currentFilePath: string | null;
  outline: OutlineItem[];
  activeHeadingId: string;
  annotations: ReadingAnnotation[];
  language: string;
  onSelectTab: (tab: number) => void;
  onOpenFolder: () => void;
  onOpenFile: (path: string) => void;
  onSelectHeading: (id: string) => void;
  onSelectAnnotation: (index: number) => void;
  onDeleteAnnotation: (index: number) => void;
}

export function normalizePathCase(path: string): string {
  return path.trim().replace(/\//g, "\\").toLowerCase();
}

export function Sidebar(props: SidebarProps) {
  const {
    isOpen,
    selectedTab,
    folderPath,
    folderFiles,
    currentFilePath,
    outline,
    activeHeadingId,
    annotations,
    language,
    onSelectTab,
    onOpenFolder,
    onOpenFile,
    onSelectHeading,
    onSelectAnnotation,
    onDeleteAnnotation,
  } = props;

  const [fileSearchQuery, setFileSearchQuery] = useState("");

  const filteredFiles = useMemo(() => {
    const q = fileSearchQuery.trim().toLowerCase();
    if (!q) {
      return folderFiles;
    }
    return folderFiles.filter((file) => file.name.toLowerCase().includes(q));
  }, [fileSearchQuery, folderFiles]);

  const normalizedCurrentPath = currentFilePath
    ? normalizePathCase(currentFilePath)
    : null;

  const activeTab = selectedTab === 1 || selectedTab === 2 ? selectedTab : 0;

  return (
    <aside
      className="folio-sidebar"
      aria-label={t("文档侧栏", "Document Sidebar", language)}
      aria-hidden={!isOpen}
      style={isOpen ? undefined : { display: "none" }}
    >
      <div className="folio-pane-header folio-sidebar-header">
        <div
          role="tablist"
          aria-label={t("侧栏视图", "Sidebar Views", language)}
          className="folio-sidebar-tabs"
          data-lang={resolveIsChinese(language) ? "zh" : "en"}
        >
          <button
            type="button"
            role="tab"
            aria-selected={activeTab === 1}
            className={`folio-sidebar-tab${activeTab === 1 ? " is-active" : ""}`}
            title={t("文稿文件列表", "Document Files", language)}
            onClick={() => onSelectTab(1)}
          >
            {t("文稿", "Docs", language)}
          </button>

          <button
            type="button"
            role="tab"
            aria-selected={activeTab === 0}
            className={`folio-sidebar-tab${activeTab === 0 ? " is-active" : ""}`}
            title={t("文档结构大纲", "Document Outline", language)}
            onClick={() => onSelectTab(0)}
          >
            {t("大纲", "Outline", language)}
          </button>

          <button
            type="button"
            role="tab"
            aria-selected={activeTab === 2}
            className={`folio-sidebar-tab${activeTab === 2 ? " is-active" : ""}`}
            title={t(
              "文档批注与高亮列表",
              "Document Annotations and Highlights",
              language,
            )}
            onClick={() => onSelectTab(2)}
          >
            <span>{t("批注", "Notes", language)}</span>
            {annotations.length > 0 && (
              <span className="folio-sidebar-badge">{annotations.length}</span>
            )}
          </button>
        </div>

        <button
          type="button"
          className="folio-icon-btn folio-sidebar-folder-btn"
          aria-label={t("打开文件夹", "Open Folder", language)}
          title={t(
            `打开文件夹 (${SHORTCUTS.openFolder})`,
            `Open Folder (${SHORTCUTS.openFolder})`,
            language,
          )}
          onClick={onOpenFolder}
        >
          <FolderPlus size={13} aria-hidden="true" />
        </button>
      </div>

      <div role="tabpanel" className="folio-sidebar-body folio-scroller">
        {activeTab === 1 && (
          <div className="folio-sidebar-files">
            {folderPath ? (
              <>
                <div className="folio-sidebar-search">
                  <Search size={12} className="folio-sidebar-search-icon" aria-hidden="true" />
                  <input
                    type="text"
                    className="folio-sidebar-search-input"
                    value={fileSearchQuery}
                    onChange={(e) => setFileSearchQuery(e.target.value)}
                    placeholder={t("搜索文件...", "Search files...", language)}
                    aria-label={t("搜索文件", "Search files", language)}
                  />
                  {fileSearchQuery && (
                    <button
                      type="button"
                      className="folio-sidebar-search-clear"
                      aria-label={t("清除搜索", "Clear Search", language)}
                      onClick={() => setFileSearchQuery("")}
                    >
                      <X size={12} aria-hidden="true" />
                    </button>
                  )}
                </div>

                {filteredFiles.length === 0 ? (
                  <div className="folio-sidebar-empty">
                    <div className="folio-sidebar-empty-title">
                      {t("未找到匹配文件", "No matching files", language)}
                    </div>
                    {fileSearchQuery && (
                      <button
                        type="button"
                        className="folio-link-btn"
                        onClick={() => setFileSearchQuery("")}
                      >
                        {t("清除搜索", "Clear Search", language)}
                      </button>
                    )}
                  </div>
                ) : (
                  <ul className="folio-sidebar-list">
                    {filteredFiles.map((file) => {
                      const isCurrent =
                        normalizedCurrentPath !== null &&
                        normalizePathCase(file.path) === normalizedCurrentPath;
                      return (
                        <li key={file.path}>
                          <button
                            type="button"
                            className={`folio-sidebar-row${isCurrent ? " is-active" : ""}`}
                            aria-current={isCurrent ? "page" : undefined}
                            title={file.path}
                            onClick={() => onOpenFile(file.path)}
                          >
                            <FileText size={13} aria-hidden="true" />
                            <span className="folio-sidebar-row-text">
                              {file.name}
                            </span>
                          </button>
                        </li>
                      );
                    })}
                  </ul>
                )}
              </>
            ) : (
              <div className="folio-sidebar-empty">
                <Folder size={26} className="folio-sidebar-empty-icon" aria-hidden="true" />
                <div className="folio-sidebar-empty-title">
                  {t("未打开文件夹", "No Folder Opened", language)}
                </div>
                <div className="folio-sidebar-empty-desc">
                  {t(
                    "打开文件夹浏览同级 HTML 文件",
                    "Open a folder to browse sibling HTML files",
                    language,
                  )}
                </div>
                <button
                  type="button"
                  className="folio-btn"
                  onClick={onOpenFolder}
                >
                  {t("打开文件夹…", "Open Folder…", language)}
                </button>
              </div>
            )}
          </div>
        )}

        {activeTab === 0 && (
          <div className="folio-sidebar-outline">
            {outline.length === 0 ? (
              <div className="folio-sidebar-empty">
                <ListTree size={26} className="folio-sidebar-empty-icon" aria-hidden="true" />
                <div className="folio-sidebar-empty-title">
                  {t("暂无大纲", "No Outline", language)}
                </div>
                <div className="folio-sidebar-empty-desc">
                  {t(
                    "添加 H1–H6 标题后自动生成",
                    "Automatically generated after adding H1–H6 headings",
                    language,
                  )}
                </div>
              </div>
            ) : (
              <ul className="folio-sidebar-list">
                {outline.map((item) => {
                  const clampedLevel = Math.max(1, Math.min(6, item.level));
                  const isActive = item.id === activeHeadingId;
                  return (
                    <li key={`${item.id}-${item.index}`}>
                      <button
                        type="button"
                        className={`folio-sidebar-row folio-outline-row${isActive ? " is-active" : ""}`}
                        aria-current={isActive ? "location" : undefined}
                        style={{
                          paddingLeft: `${(clampedLevel - 1) * 10 + 8}px`,
                        }}
                        title={item.title}
                        onClick={() => onSelectHeading(item.id)}
                      >
                        <span className="folio-outline-level">
                          H{clampedLevel}
                        </span>
                        <span
                          className={`folio-sidebar-row-text${clampedLevel === 1 ? " is-h1" : ""}`}
                        >
                          {item.title}
                        </span>
                      </button>
                    </li>
                  );
                })}
              </ul>
            )}
          </div>
        )}

        {activeTab === 2 && (
          <div className="folio-sidebar-notes">
            {annotations.length === 0 ? (
              <div className="folio-sidebar-empty">
                <Highlighter size={26} className="folio-sidebar-empty-icon" aria-hidden="true" />
                <div className="folio-sidebar-empty-title">
                  {t("暂无高亮与批注", "No Highlights or Annotations", language)}
                </div>
                <div className="folio-sidebar-empty-desc">
                  {t(
                    "阅读模式下选中文字即可荧光高亮或添加笔记",
                    "Select text in Read mode to highlight or add notes",
                    language,
                  )}
                </div>
              </div>
            ) : (
              <ul className="folio-sidebar-note-list">
                {annotations.map((item) => {
                  const dotColor =
                    normalizeColorToHex(item.color) ?? (item.color || "#facc15");
                  const trimmedNote = item.note?.trim() ?? "";
                  return (
                    <li
                      key={`${item.id}-${item.index}`}
                      className="folio-note-card"
                      onClick={() => onSelectAnnotation(item.index)}
                    >
                      <button
                        type="button"
                        className="folio-note-card-main"
                        onClick={(e) => {
                          e.stopPropagation();
                          onSelectAnnotation(item.index);
                        }}
                      >
                        <span
                          className="folio-note-dot"
                          style={{ backgroundColor: dotColor }}
                          aria-hidden="true"
                        />
                        <span className="folio-note-content">
                          <span className="folio-note-quote">{item.text}</span>
                          {trimmedNote && (
                            <span className="folio-note-comment">
                              <span
                                className="folio-note-comment-bar"
                                aria-hidden="true"
                              />
                              <span className="folio-note-comment-text">
                                {trimmedNote}
                              </span>
                            </span>
                          )}
                        </span>
                      </button>

                      <button
                        type="button"
                        className="folio-icon-btn folio-note-delete"
                        aria-label={t("删除批注", "Delete Annotation", language)}
                        title={t("删除批注", "Delete Annotation", language)}
                        onClick={(e) => {
                          e.stopPropagation();
                          onDeleteAnnotation(item.index);
                        }}
                      >
                        <Trash2 size={12} aria-hidden="true" />
                      </button>
                    </li>
                  );
                })}
              </ul>
            )}
          </div>
        )}
      </div>
    </aside>
  );
}

export default Sidebar;
