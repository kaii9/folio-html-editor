import { useEffect, useId, useRef, useState } from "react";
import { Lock, Shield, ShieldAlert, ShieldCheck, X } from "lucide-react";
import {
  securityPolicyTitle,
  securitySeverityTitle,
  securitySummaryTitle,
  t,
} from "../l10n.ts";
import type {
  DocumentSecurityPolicy,
  HTMLSecurityReport,
  SecurityRiskSeverity,
} from "../types.ts";
import {
  formatExternalDomainsSummary,
  useModalDialog,
} from "../utils/modalDialog.ts";

export interface SecurityReviewModalProps {
  open: boolean;
  documentTitle: string;
  hasSavedFilePath: boolean;
  report: HTMLSecurityReport;
  currentPolicy: DocumentSecurityPolicy;
  isInitialPrompt: boolean;
  language: string;
  onChoosePolicy: (
    policy: DocumentSecurityPolicy,
    rememberForFile: boolean,
  ) => void;
  onClose: () => void;
}

function renderShieldIcon(highestSeverity: SecurityRiskSeverity | null) {
  switch (highestSeverity) {
    case "high":
      return (
        <ShieldAlert
          size={30}
          className="folio-security-icon folio-security-icon--high"
          aria-hidden="true"
        />
      );
    case "medium":
      return (
        <Lock
          size={30}
          className="folio-security-icon folio-security-icon--medium"
          aria-hidden="true"
        />
      );
    case "low":
      return (
        <Shield
          size={30}
          className="folio-security-icon folio-security-icon--low"
          aria-hidden="true"
        />
      );
    default:
      return (
        <ShieldCheck
          size={30}
          className="folio-security-icon folio-security-icon--clean"
          aria-hidden="true"
        />
      );
  }
}

export function SecurityReviewModal(props: SecurityReviewModalProps) {
  const {
    open,
    documentTitle,
    hasSavedFilePath,
    report,
    currentPolicy,
    isInitialPrompt,
    language,
    onChoosePolicy,
    onClose,
  } = props;

  const dialogRef = useRef<HTMLDialogElement | null>(null);
  const titleId = useId();
  const [rememberForFile, setRememberForFile] = useState(true);

  const lightDismiss = !isInitialPrompt;
  useModalDialog(dialogRef, open, lightDismiss, onClose);

  useEffect(() => {
    if (open) {
      setRememberForFile(true);
    }
  }, [open]);

  const showCleanDoneOnly = !isInitialPrompt && report.findings.length === 0;
  const domainSummary = formatExternalDomainsSummary(
    report.externalDomains,
    language,
  );
  const policyTitle = securityPolicyTitle(currentPolicy, language);

  return (
    <dialog
      ref={dialogRef}
      className="folio-dialog folio-dialog--security"
      aria-labelledby={titleId}
      {...({
        closedby: lightDismiss ? "any" : "closerequest",
      } as Record<string, string>)}
    >
      <div className="folio-dialog-header folio-security-header">
        <div className="folio-security-hero">
          <div className="folio-security-shield-wrap">
            {renderShieldIcon(report.highestSeverity)}
          </div>
          <div className="folio-security-heading">
            <h1 id={titleId} className="folio-dialog-title">
              {securitySummaryTitle(report.highestSeverity, language)}
            </h1>
            <div className="folio-security-doc-title" title={documentTitle}>
              {documentTitle}
            </div>
          </div>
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
        <p className="folio-security-desc">
          {isInitialPrompt
            ? t(
                "已自动在「安全隔离」状态下打开该文档，尚未执行任何页面脚本或外网请求。请确认后选择放行级别：",
                "Document opened in Isolated mode automatically without executing page scripts or external network requests. Please choose a security level:",
                language,
              )
            : t(
                `当前安全策略：${policyTitle}（原生应用桥接始终受独立沙箱保护）`,
                `Current security policy: ${policyTitle} (Native bridge is always protected by sandbox)`,
                language,
              )}
        </p>

        {report.findings.length > 0 && (
          <section className="folio-security-section">
            <h2 className="folio-security-section-title">
              {t(
                `检测发现项（${report.findings.length}）`,
                `Security Findings (${report.findings.length})`,
                language,
              )}
            </h2>
            <div className="folio-security-findings folio-scroller">
              {report.findings.map((finding) => (
                <div key={finding.id} className="folio-security-finding">
                  <span
                    className={`folio-security-badge folio-security-badge--${finding.severity}`}
                  >
                    {securitySeverityTitle(finding.severity, language)}
                  </span>
                  <div className="folio-security-finding-body">
                    <div className="folio-security-finding-head">
                      <span className="folio-security-finding-title">
                        {finding.title}
                      </span>
                      <span className="folio-security-finding-count">
                        ×{finding.count}
                      </span>
                    </div>
                    <div className="folio-security-finding-detail">
                      {finding.detail}
                    </div>
                  </div>
                </div>
              ))}
            </div>
          </section>
        )}

        {report.externalDomains.length > 0 && (
          <section className="folio-security-section">
            <h2 className="folio-security-section-title">
              {t(
                `涉及外部域名（${report.externalDomains.length}）`,
                `External Domains (${report.externalDomains.length})`,
                language,
              )}
            </h2>
            <div className="folio-security-domains">{domainSummary}</div>
          </section>
        )}

        {hasSavedFilePath && (
          <label className="folio-security-remember">
            <input
              type="checkbox"
              checked={rememberForFile}
              onChange={(event) => setRememberForFile(event.target.checked)}
            />
            <span>
              {t(
                "记住对此文件的选择（文件内容变动后将重新检查）",
                "Remember choice for this file (will re-check if content changes)",
                language,
              )}
            </span>
          </label>
        )}
      </div>

      <div
        className={`folio-dialog-footer${showCleanDoneOnly ? "" : " folio-dialog-footer--split"}`}
      >
        {showCleanDoneOnly ? (
          <button
            type="button"
            className="folio-btn folio-btn--primary"
            autoFocus
            data-autofocus="true"
            onClick={onClose}
          >
            {t("完成", "Done", language)}
          </button>
        ) : (
          <>
            <button
              type="button"
              className="folio-btn"
              autoFocus
              data-autofocus="true"
              onClick={() => {
                onChoosePolicy("isolated", rememberForFile);
                onClose();
              }}
            >
              {t("保持安全隔离", "Keep Isolated", language)}
            </button>

            <div className="folio-dialog-footer-actions">
              <button
                type="button"
                className="folio-btn"
                onClick={() => {
                  onChoosePolicy("scriptsOnly", rememberForFile);
                  onClose();
                }}
              >
                {t("仅放行本地脚本", "Allow Local Scripts Only", language)}
              </button>
              <button
                type="button"
                className="folio-btn folio-btn--primary"
                onClick={() => {
                  onChoosePolicy("trusted", rememberForFile);
                  onClose();
                }}
              >
                {t("信任此文件", "Trust This Document", language)}
              </button>
            </div>
          </>
        )}
      </div>
    </dialog>
  );
}

export default SecurityReviewModal;
