import {
  useEffect,
  useRef,
  type FocusEvent,
  type MutableRefObject,
} from "react";
import {
  AlertCircle,
  AlertTriangle,
  CheckCircle2,
  Info,
  X,
} from "lucide-react";
import { t } from "../l10n.ts";

export interface ToastItem {
  id: string;
  level: "info" | "success" | "warning" | "error" | string;
  message: string;
}

export interface ToastHostProps {
  toasts: ToastItem[];
  language: string;
  hasModalOpen?: boolean;
  onDismiss: (id: string) => void;
}

function toastDurationMs(level: string): number {
  return level === "warning" || level === "error" ? 4500 : 3200;
}

function toastLevelClass(level: string): string {
  switch (level) {
    case "success":
      return "folio-toast--success";
    case "warning":
      return "folio-toast--warning";
    case "error":
      return "folio-toast--error";
    default:
      return "folio-toast--info";
  }
}

function toastIcon(level: string) {
  switch (level) {
    case "success":
      return <CheckCircle2 size={14} className="folio-toast-icon" aria-hidden="true" />;
    case "warning":
      return <AlertTriangle size={14} className="folio-toast-icon" aria-hidden="true" />;
    case "error":
      return <AlertCircle size={14} className="folio-toast-icon" aria-hidden="true" />;
    default:
      return <Info size={14} className="folio-toast-icon" aria-hidden="true" />;
  }
}

interface ToastEntryProps {
  toast: ToastItem;
  language: string;
  onRequestDismiss: (id: string) => void;
  onAutoExpire: (id: string) => void;
  toastElRefs: MutableRefObject<Map<string, HTMLDivElement>>;
  closeBtnRefs: MutableRefObject<Map<string, HTMLButtonElement>>;
}

function ToastEntry(props: ToastEntryProps) {
  const {
    toast,
    language,
    onRequestDismiss,
    onAutoExpire,
    toastElRefs,
    closeBtnRefs,
  } = props;

  const elRef = useRef<HTMLDivElement | null>(null);
  const timerRef = useRef<number | null>(null);
  const remainingRef = useRef<number>(toastDurationMs(toast.level));
  const startedAtRef = useRef<number>(0);
  const isHoveredRef = useRef(false);
  const isFocusedWithinRef = useRef(false);
  const onAutoExpireRef = useRef(onAutoExpire);
  onAutoExpireRef.current = onAutoExpire;

  const clearTimer = () => {
    if (timerRef.current !== null) {
      window.clearTimeout(timerRef.current);
      timerRef.current = null;
    }
  };

  const startTimer = () => {
    if (
      timerRef.current !== null ||
      isHoveredRef.current ||
      isFocusedWithinRef.current
    ) {
      return;
    }
    if (remainingRef.current <= 0) {
      onAutoExpireRef.current(toast.id);
      return;
    }
    startedAtRef.current = Date.now();
    timerRef.current = window.setTimeout(() => {
      timerRef.current = null;
      remainingRef.current = 0;
      onAutoExpireRef.current(toast.id);
    }, remainingRef.current);
  };

  const pauseTimer = () => {
    if (timerRef.current !== null) {
      window.clearTimeout(timerRef.current);
      timerRef.current = null;
      const elapsed = Date.now() - startedAtRef.current;
      remainingRef.current = Math.max(0, remainingRef.current - elapsed);
    }
  };

  useEffect(() => {
    const el = elRef.current as
      | (HTMLDivElement & {
          showPopover?: () => void;
          hidePopover?: () => void;
        })
      | null;
    if (el) {
      try {
        if (!el.matches(":popover-open")) {
          el.showPopover?.();
        }
      } catch {
        // Ignore in environments without Popover API
      }
    }

    startTimer();

    return () => {
      clearTimer();
      if (el) {
        try {
          if (el.matches(":popover-open")) {
            el.hidePopover?.();
          }
        } catch {
          // Ignore
        }
      }
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [toast.id]);

  const handleMouseEnter = () => {
    isHoveredRef.current = true;
    pauseTimer();
  };

  const handleMouseLeave = () => {
    isHoveredRef.current = false;
    if (!isFocusedWithinRef.current) {
      startTimer();
    }
  };

  const handleFocusCapture = () => {
    isFocusedWithinRef.current = true;
    pauseTimer();
  };

  const handleBlurCapture = (event: FocusEvent<HTMLDivElement>) => {
    const nextTarget = event.relatedTarget as Node | null;
    if (!nextTarget || !elRef.current?.contains(nextTarget)) {
      isFocusedWithinRef.current = false;
      if (!isHoveredRef.current) {
        startTimer();
      }
    }
  };

  return (
    <div
      ref={(node) => {
        elRef.current = node;
        if (node) {
          toastElRefs.current.set(toast.id, node);
        } else {
          toastElRefs.current.delete(toast.id);
        }
      }}
      className={`folio-toast ${toastLevelClass(toast.level)}`}
      {...({ popover: "manual" } as Record<string, string>)}
      onMouseEnter={handleMouseEnter}
      onMouseLeave={handleMouseLeave}
      onFocusCapture={handleFocusCapture}
      onBlurCapture={handleBlurCapture}
    >
      <div className="folio-toast-body">
        {toastIcon(toast.level)}
        <span className="folio-toast-message">{toast.message}</span>
        <button
          ref={(node) => {
            if (node) {
              closeBtnRefs.current.set(toast.id, node);
            } else {
              closeBtnRefs.current.delete(toast.id);
            }
          }}
          type="button"
          className="folio-icon-btn folio-toast-close"
          aria-label={t("关闭通知", "Dismiss notification", language)}
          title={t("关闭", "Dismiss", language)}
          onClick={() => onRequestDismiss(toast.id)}
        >
          <X size={12} aria-hidden="true" />
        </button>
      </div>
    </div>
  );
}

export function ToastHost(props: ToastHostProps) {
  const { toasts, language, hasModalOpen = false, onDismiss } = props;

  const regionRef = useRef<HTMLDivElement | null>(null);
  const previousFocusRef = useRef<HTMLElement | null>(null);
  const toastElRefs = useRef<Map<string, HTMLDivElement>>(new Map());
  const closeBtnRefs = useRef<Map<string, HTMLButtonElement>>(new Map());
  const lastAnnouncedIdRef = useRef<string | null>(null);

  const latestToast = toasts.length > 0 ? toasts[toasts.length - 1] : null;
  const liveText = !hasModalOpen && latestToast ? latestToast.message : "";

  useEffect(() => {
    if (!latestToast) {
      lastAnnouncedIdRef.current = null;
      return;
    }
    if (hasModalOpen || lastAnnouncedIdRef.current === latestToast.id) {
      return;
    }
    lastAnnouncedIdRef.current = latestToast.id;
    const doc = document as Document & {
      ariaNotify?: (message: string) => void;
    };
    doc.ariaNotify?.(latestToast.message);
  }, [hasModalOpen, latestToast]);

  const handleRegionPointerDownCapture = () => {
    const active = document.activeElement;
    if (
      active instanceof HTMLElement &&
      regionRef.current &&
      !regionRef.current.contains(active)
    ) {
      previousFocusRef.current = active;
    }
  };

  const handleRegionFocusCapture = (event: FocusEvent<HTMLDivElement>) => {
    const related = event.relatedTarget;
    if (
      related instanceof HTMLElement &&
      regionRef.current &&
      !regionRef.current.contains(related)
    ) {
      previousFocusRef.current = related;
    }
  };

  const handleRequestDismiss = (id: string) => {
    const toastEl = toastElRefs.current.get(id);
    const active = document.activeElement;
    const focusInsideToast = Boolean(
      toastEl && active instanceof Node && toastEl.contains(active),
    );

    if (focusInsideToast) {
      const idx = toasts.findIndex((item) => item.id === id);
      const nextTarget =
        idx >= 0 ? (toasts[idx + 1] ?? toasts[idx - 1] ?? null) : null;

      if (nextTarget) {
        closeBtnRefs.current.get(nextTarget.id)?.focus();
      } else if (
        previousFocusRef.current &&
        previousFocusRef.current.isConnected
      ) {
        previousFocusRef.current.focus();
        previousFocusRef.current = null;
      }
    }

    onDismiss(id);
  };

  return (
    <div
      ref={regionRef}
      role="region"
      aria-label={t("通知", "Notifications", language)}
      className="folio-toast-region"
      onPointerDownCapture={handleRegionPointerDownCapture}
      onFocusCapture={handleRegionFocusCapture}
    >
      <p className="folio-sr-only">
        {t(
          "工作区状态通知区域，可按关闭按钮移除通知。",
          "Workspace status notifications. Use the dismiss button to close a notification.",
          language,
        )}
      </p>

      <div className="folio-sr-only" aria-live="polite" aria-atomic="true">
        {liveText}
      </div>

      {toasts.map((toast) => (
        <ToastEntry
          key={toast.id}
          toast={toast}
          language={language}
          onRequestDismiss={handleRequestDismiss}
          onAutoExpire={onDismiss}
          toastElRefs={toastElRefs}
          closeBtnRefs={closeBtnRefs}
        />
      ))}
    </div>
  );
}

export default ToastHost;
