import { useEffect, useId, useRef, useState } from "react";
import {
  Columns2,
  FileCode2,
  Layers,
  ShieldCheck,
  X,
} from "lucide-react";
import { t } from "../l10n.ts";
import { getCoreStatus, getQuickGuideInfo } from "../tauriApi.ts";
import type { CoreStatus, QuickGuideDto } from "../types.ts";
import { useModalDialog } from "../utils/modalDialog.ts";

export interface AboutModalProps {
  open: boolean;
  language: string;
  onClose: () => void;
}

const DEFAULT_CORE: CoreStatus = {
  ready: true,
  engine: "folio-core",
  version: "1.3.0",
};

const DEFAULT_GUIDE: QuickGuideDto = {
  title: "Folio HTML Summary Editor",
  body: "",
  version: "1.3.0",
  appName: "Folio",
};

export function AboutModal(props: AboutModalProps) {
  const { open, language, onClose } = props;

  const dialogRef = useRef<HTMLDialogElement | null>(null);
  const titleId = useId();
  const [coreStatus, setCoreStatus] = useState<CoreStatus>(DEFAULT_CORE);
  const [guideInfo, setGuideInfo] = useState<QuickGuideDto>(DEFAULT_GUIDE);

  useModalDialog(dialogRef, open, true, onClose);

  useEffect(() => {
    if (!open) {
      return;
    }
    let cancelled = false;

    void Promise.all([getCoreStatus(), getQuickGuideInfo()])
      .then(([core, guide]) => {
        if (cancelled) {
          return;
        }
        setCoreStatus(core);
        setGuideInfo(guide);
      })
      .catch(() => {
        // Retain fallback metadata
      });

    return () => {
      cancelled = true;
    };
  }, [open]);

  const version = guideInfo.version || coreStatus.version;
  const appName = guideInfo.appName || "Folio";

  return (
    <dialog
      ref={dialogRef}
      className="folio-dialog folio-dialog--about"
      aria-labelledby={titleId}
      {...({ closedby: "any" } as Record<string, string>)}
    >
      <div className="folio-dialog-header">
        <h1 id={titleId} className="folio-dialog-title">
          {t("关于 Folio", "About Folio", language)}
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

      <div className="folio-dialog-body folio-scroller">
        <div className="folio-about-hero">
          <span className="folio-icon-badge folio-about-badge" aria-hidden="true">
            <FileCode2 size={22} />
          </span>
          <div className="folio-about-title-group">
            <div className="folio-about-app-name">{appName}</div>
            <div className="folio-about-subtitle">{guideInfo.title}</div>
            <div className="folio-about-pills">
              <span className="folio-about-version">v{version}</span>
              <span
                className={`folio-about-core-pill${coreStatus.ready ? " is-ready" : ""}`}
              >
                <span className="folio-about-core-dot" aria-hidden="true" />
                <span>
                  {coreStatus.engine} ·{" "}
                  {coreStatus.ready
                    ? t("内核就绪", "Core Ready", language)
                    : t("初始化中", "Initializing", language)}
                </span>
              </span>
            </div>
          </div>
        </div>

        <div className="folio-about-features">
          <div className="folio-about-feature">
            <span className="folio-about-feature-icon" aria-hidden="true">
              <Columns2 size={16} />
            </span>
            <div className="folio-about-feature-text">
              <div className="folio-about-feature-title">
                {t("无损双 WebView 架构", "Lossless Dual-WebView Architecture", language)}
              </div>
              <div className="folio-about-feature-desc">
                {t(
                  "源码编辑器与文档画布独立运行并双向同步，完整保留原始 HTML 结构与样式。",
                  "Source editor and document canvas run independently with bidirectional sync, preserving full HTML structure and styles.",
                  language,
                )}
              </div>
            </div>
          </div>

          <div className="folio-about-feature">
            <span className="folio-about-feature-icon" aria-hidden="true">
              <Layers size={16} />
            </span>
            <div className="folio-about-feature-text">
              <div className="folio-about-feature-title">
                {t("三段式工作区布局", "Three-Pane Workspace Layout", language)}
              </div>
              <div className="folio-about-feature-desc">
                {t(
                  "支持源码、分屏与纯净阅读模式，集成大纲、批注、版本对比与实时 CSS 检查器。",
                  "Supports Source, Split, and clean Read modes with integrated outline, annotations, diff history, and live CSS inspector.",
                  language,
                )}
              </div>
            </div>
          </div>

          <div className="folio-about-feature">
            <span className="folio-about-feature-icon" aria-hidden="true">
              <ShieldCheck size={16} />
            </span>
            <div className="folio-about-feature-text">
              <div className="folio-about-feature-title">
                {t("本地优先与安全沙箱", "Local-First & Security Sandbox", language)}
              </div>
              <div className="folio-about-feature-desc">
                {t(
                  "自动扫描陌生 HTML 风险，支持安全隔离、本地脚本放行与独立原生桥保护。",
                  "Automatically scans unfamiliar HTML for risks with Isolated, Scripts-Only, and sandboxed native bridge protection.",
                  language,
                )}
              </div>
            </div>
          </div>
        </div>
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

export default AboutModal;
