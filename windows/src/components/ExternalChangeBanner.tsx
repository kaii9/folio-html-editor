import { AlertTriangle } from "lucide-react";
import { t } from "../l10n.ts";

export interface ExternalChangeBannerProps {
  visible: boolean;
  language: string;
  onReload: () => void;
  onIgnore: () => void;
}

export function ExternalChangeBanner(props: ExternalChangeBannerProps) {
  const { visible, language, onReload, onIgnore } = props;

  if (!visible) {
    return null;
  }

  return (
    <div
      role="region"
      aria-label={t("外部文件变更提示", "External File Change Notice", language)}
      className="folio-external-banner"
    >
      <div className="folio-external-banner-main">
        <AlertTriangle
          size={13}
          className="folio-external-banner-icon"
          aria-hidden="true"
        />
        <span className="folio-external-banner-text">
          {t(
            "检测到文件已被外部程序修改，是否重新加载？",
            "The file has been modified externally. Reload it?",
            language,
          )}
        </span>
      </div>

      <div className="folio-external-banner-actions">
        <button
          type="button"
          className="folio-btn folio-external-reload-btn"
          onClick={onReload}
        >
          {t("重新加载", "Reload", language)}
        </button>
        <button
          type="button"
          className="folio-btn folio-external-ignore-btn"
          onClick={onIgnore}
        >
          {t("忽略", "Ignore", language)}
        </button>
      </div>
    </div>
  );
}

export default ExternalChangeBanner;
