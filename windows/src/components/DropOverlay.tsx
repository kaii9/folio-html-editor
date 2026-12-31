import { FilePlus2 } from "lucide-react";
import { t } from "../l10n.ts";

export interface DropOverlayProps {
  visible: boolean;
  language: string;
}

export function DropOverlay(props: DropOverlayProps) {
  const { visible, language } = props;

  if (!visible) {
    return null;
  }

  return (
    <div className="folio-drop-overlay" aria-hidden="true">
      <div className="folio-drop-frame" />
      <div className="folio-drop-pill">
        <FilePlus2 size={15} className="folio-drop-pill-icon" aria-hidden="true" />
        <span>
          {t("松开以打开 HTML 文件", "Release to open HTML file", language)}
        </span>
      </div>
    </div>
  );
}

export default DropOverlay;
