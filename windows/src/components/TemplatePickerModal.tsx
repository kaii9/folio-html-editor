import { useEffect, useId, useRef, useState } from "react";
import { CheckCircle2, FileText, Laptop, Users, X } from "lucide-react";
import { t } from "../l10n.ts";
import { listTemplates } from "../tauriApi.ts";
import type { SummaryTemplate } from "../types.ts";
import {
  injectPreviewCsp,
  localizedTemplateInfo,
  useModalDialog,
} from "../utils/modalDialog.ts";

export interface TemplatePickerModalProps {
  open: boolean;
  language: string;
  onSelectTemplate: (templateId: string) => Promise<void> | void;
  onClose: () => void;
}

function renderTemplateIcon(templateId: string) {
  switch (templateId) {
    case "tech-summary":
      return <Laptop size={20} aria-hidden="true" />;
    case "meeting-minutes":
      return <Users size={20} aria-hidden="true" />;
    case "blank":
    default:
      return <FileText size={20} aria-hidden="true" />;
  }
}

export function TemplatePickerModal(props: TemplatePickerModalProps) {
  const { open, language, onSelectTemplate, onClose } = props;

  const dialogRef = useRef<HTMLDialogElement | null>(null);
  const titleId = useId();

  const [templates, setTemplates] = useState<SummaryTemplate[]>([]);
  const [selectedId, setSelectedId] = useState<string>("blank");
  const [isCreating, setIsCreating] = useState<boolean>(false);

  useModalDialog(dialogRef, open, true, onClose);

  useEffect(() => {
    if (!open) {
      return;
    }
    let cancelled = false;
    setIsCreating(false);

    void listTemplates()
      .then((items) => {
        if (cancelled) {
          return;
        }
        setTemplates(items);
        if (items.some((item) => item.id === "blank")) {
          setSelectedId("blank");
        } else if (items.length > 0) {
          setSelectedId(items[0].id);
        }
      })
      .catch(() => {
        // Ignore transient failure
      });

    return () => {
      cancelled = true;
    };
  }, [open]);

  const selectedTemplate =
    templates.find((item) => item.id === selectedId) ?? templates[0] ?? null;
  const selectedInfo = selectedTemplate
    ? localizedTemplateInfo(selectedTemplate, language)
    : null;

  const handleConfirm = async () => {
    if (!selectedTemplate || isCreating) {
      return;
    }
    setIsCreating(true);
    try {
      await onSelectTemplate(selectedTemplate.id);
      onClose();
    } catch {
      setIsCreating(false);
    }
  };

  return (
    <dialog
      ref={dialogRef}
      className="folio-dialog folio-dialog--wide"
      aria-labelledby={titleId}
      {...({ closedby: "any" } as Record<string, string>)}
    >
      <div className="folio-dialog-header">
        <h1 id={titleId} className="folio-dialog-title">
          {t("新建总结文档", "New Summary Document", language)}
        </h1>
        <button
          type="button"
          className="folio-icon-btn folio-dialog-close"
          aria-label={t("关闭", "Close", language)}
          onClick={onClose}
        >
          <X size={15} aria-hidden="true" />
        </button>
      </div>

      <div className="folio-dialog-body folio-template-body">
        <div className="folio-template-grid">
          <div
            className="folio-template-list folio-scroller"
            role="group"
            aria-label={t("选择文档模板", "Choose Document Template", language)}
          >
            {templates.map((template) => {
              const info = localizedTemplateInfo(template, language);
              const isSelected = selectedTemplate?.id === template.id;
              return (
                <button
                  key={template.id}
                  type="button"
                  className={`folio-template-card${isSelected ? " is-selected" : ""}`}
                  aria-pressed={isSelected}
                  onClick={() => setSelectedId(template.id)}
                >
                  <span className="folio-template-card-icon">
                    {renderTemplateIcon(template.id)}
                  </span>
                  <span className="folio-template-card-text">
                    <span className="folio-template-card-head">
                      <span className="folio-template-card-title">
                        {info.name}
                      </span>
                      {isSelected && (
                        <CheckCircle2
                          size={15}
                          className="folio-template-card-check"
                          aria-hidden="true"
                        />
                      )}
                    </span>
                    <span className="folio-template-card-desc">
                      {info.description}
                    </span>
                  </span>
                </button>
              );
            })}
          </div>

          <div className="folio-template-preview">
            <div className="folio-template-preview-head">
              <span className="folio-template-preview-label">
                {t("实时预览", "Live Preview", language)}
              </span>
              {selectedInfo && (
                <span className="folio-template-preview-name">
                  {selectedInfo.name}
                </span>
              )}
            </div>
            {selectedTemplate ? (
              <iframe
                key={selectedTemplate.id}
                className="folio-template-preview-frame"
                sandbox="allow-same-origin"
                title={t(
                  `模板预览：${selectedInfo?.name ?? selectedTemplate.name}`,
                  `Template preview: ${selectedInfo?.name ?? selectedTemplate.name}`,
                  language,
                )}
                srcDoc={injectPreviewCsp(selectedTemplate.html)}
              />
            ) : (
              <div className="folio-template-preview-empty">
                {t("暂无可用模板", "No templates available", language)}
              </div>
            )}
          </div>
        </div>
      </div>

      <div className="folio-dialog-footer folio-dialog-footer--split">
        <button type="button" className="folio-btn" onClick={onClose}>
          {t("取消", "Cancel", language)}
        </button>
        <button
          type="button"
          className="folio-btn folio-btn--primary"
          autoFocus
          data-autofocus="true"
          disabled={!selectedTemplate || isCreating}
          onClick={() => void handleConfirm()}
        >
          {t("创建文档", "Create Document", language)}
        </button>
      </div>
    </dialog>
  );
}

export default TemplatePickerModal;
