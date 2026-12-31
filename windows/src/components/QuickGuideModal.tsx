import { useEffect, useId, useRef, useState } from "react";
import { BookOpen, X } from "lucide-react";
import { t } from "../l10n.ts";
import { getQuickGuideInfo } from "../tauriApi.ts";
import type { QuickGuideDto } from "../types.ts";
import { parseQuickGuideLines, useModalDialog } from "../utils/modalDialog.ts";

export interface QuickGuideModalProps {
  open: boolean;
  language: string;
  onClose: () => void;
}

const DEFAULT_GUIDE: QuickGuideDto = {
  title: "Folio HTML Summary Editor",
  body: "Ctrl+1 / Ctrl+2 / Ctrl+3: Source / Split / Read Mode",
  version: "1.2.0",
  appName: "Folio",
};

export function QuickGuideModal(props: QuickGuideModalProps) {
  const { open, language, onClose } = props;

  const dialogRef = useRef<HTMLDialogElement | null>(null);
  const titleId = useId();
  const [info, setInfo] = useState<QuickGuideDto>(DEFAULT_GUIDE);

  useModalDialog(dialogRef, open, true, onClose);

  useEffect(() => {
    if (!open) {
      return;
    }
    let cancelled = false;

    void getQuickGuideInfo()
      .then((dto) => {
        if (!cancelled) {
          setInfo(dto);
        }
      })
      .catch(() => {
        // Retain fallback quick guide info
      });

    return () => {
      cancelled = true;
    };
  }, [open]);

  const { heading, items } = parseQuickGuideLines(info.body);

  return (
    <dialog
      ref={dialogRef}
      className="folio-dialog folio-dialog--guide"
      aria-labelledby={titleId}
      {...({ closedby: "any" } as Record<string, string>)}
    >
      <div className="folio-dialog-header">
        <div className="folio-guide-header-main">
          <span className="folio-guide-icon" aria-hidden="true">
            <BookOpen size={16} />
          </span>
          <h1 id={titleId} className="folio-dialog-title">
            {info.title}
          </h1>
          <span className="folio-guide-version">v{info.version}</span>
        </div>
        <button
          type="button"
          className="folio-icon-btn folio-dialog-close"
          aria-label={t("关闭", "Close", language)}
          onClick={onClose}
        >
          <X size={15} aria-hidden="true" />
        </button>
      </div>

      <div className="folio-dialog-body folio-scroller">
        {heading && <h2 className="folio-guide-heading">{heading}</h2>}
        {items.length > 0 && (
          <ul className="folio-guide-list">
            {items.map((item, index) => (
              <li key={index} className="folio-guide-item">
                {item}
              </li>
            ))}
          </ul>
        )}
      </div>

      <div className="folio-dialog-footer">
        <button
          type="button"
          className="folio-btn folio-btn--primary"
          autoFocus
          data-autofocus="true"
          onClick={onClose}
        >
          {t("完成", "Done", language)}
        </button>
      </div>
    </dialog>
  );
}

export default QuickGuideModal;
