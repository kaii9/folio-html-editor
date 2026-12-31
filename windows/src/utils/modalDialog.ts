import { useEffect, useRef, type RefObject } from "react";
import { resolveIsChinese, t } from "../l10n.ts";
import type { SummaryTemplate } from "../types.ts";

const PREVIEW_CSP_META =
  '<meta http-equiv="Content-Security-Policy" content="script-src \'none\'; object-src \'none\';">';

export interface DialogRect {
  left: number;
  right: number;
  top: number;
  bottom: number;
}

export function injectPreviewCsp(html: string): string {
  const headOpenMatch = /<head\b[^>]*>/i.exec(html);
  if (headOpenMatch) {
    const insertAt = headOpenMatch.index + headOpenMatch[0].length;
    return `${html.slice(0, insertAt)}${PREVIEW_CSP_META}${html.slice(insertAt)}`;
  }

  const headCloseMatch = /<\/head\s*>/i.exec(html);
  if (headCloseMatch) {
    const insertAt = headCloseMatch.index;
    return `${html.slice(0, insertAt)}${PREVIEW_CSP_META}${html.slice(insertAt)}`;
  }

  const htmlOpenMatch = /<html\b[^>]*>/i.exec(html);
  if (htmlOpenMatch) {
    const insertAt = htmlOpenMatch.index + htmlOpenMatch[0].length;
    return `${html.slice(0, insertAt)}<head>${PREVIEW_CSP_META}</head>${html.slice(insertAt)}`;
  }

  return `<head>${PREVIEW_CSP_META}</head>${html}`;
}

export function isPointerClickOutsideRect(
  downX: number,
  downY: number,
  upX: number,
  upY: number,
  rect: DialogRect,
): boolean {
  if (
    !Number.isFinite(downX) ||
    !Number.isFinite(downY) ||
    !Number.isFinite(upX) ||
    !Number.isFinite(upY) ||
    !Number.isFinite(rect.left) ||
    !Number.isFinite(rect.right) ||
    !Number.isFinite(rect.top) ||
    !Number.isFinite(rect.bottom)
  ) {
    return false;
  }

  if (rect.right <= rect.left || rect.bottom <= rect.top) {
    return false;
  }

  const isOutside = (x: number, y: number): boolean =>
    x < rect.left || x > rect.right || y < rect.top || y > rect.bottom;

  return isOutside(downX, downY) && isOutside(upX, upY);
}

export function formatExternalDomainsSummary(
  domains: readonly string[],
  language?: string,
): string {
  if (domains.length === 0) {
    return "";
  }
  if (domains.length <= 8) {
    return domains.join(", ");
  }
  const displayed = domains.slice(0, 8).join(", ");
  if (resolveIsChinese(language)) {
    return `${displayed} 等共 ${domains.length} 个域名`;
  }
  return `${displayed} and ${domains.length - 8} more (${domains.length} total)`;
}

export function localizedTemplateInfo(
  template: Pick<SummaryTemplate, "id" | "name" | "description">,
  language?: string,
): { name: string; description: string } {
  switch (template.id) {
    case "blank":
      return {
        name: t("现代空白总结", "Modern Blank Summary", language),
        description: t(
          "轻量自适应排版，适合自由书写与快速记录",
          "Lightweight adaptive layout for freeform writing and quick notes",
          language,
        ),
      };
    case "tech-summary":
      return {
        name: t("技术与读书深度总结", "Tech & Reading Deep Dive", language),
        description: t(
          "包含核心结论、架构对比、实现细节与待办清单的高质量总结模板",
          "Structured summary template with key takeaways, architecture comparison, details, and action items",
          language,
        ),
      };
    case "meeting-minutes":
      return {
        name: t("高效会议纪要", "Focused Meeting Minutes", language),
        description: t(
          "包含参会人、讨论议题、核心决议与待办责任人的规范纪要",
          "Structured notes with attendees, agenda, decisions, and action item owners",
          language,
        ),
      };
    default:
      return {
        name: template.name,
        description: template.description,
      };
  }
}

export function parseQuickGuideLines(body: string): {
  heading: string | null;
  items: string[];
} {
  const lines = body
    .split(/\r?\n/)
    .map((line) => line.trim())
    .filter((line) => line.length > 0);

  if (lines.length === 0) {
    return { heading: null, items: [] };
  }

  const firstIsBullet = /^[•\-]/.test(lines[0]);
  const heading = firstIsBullet ? null : lines[0];
  const rawItems = firstIsBullet ? lines : lines.slice(1);
  const items = rawItems
    .map((line) => line.replace(/^[•\-]+\s*/, "").trim())
    .filter((line) => line.length > 0);

  return { heading, items };
}

export function useModalDialog(
  dialogRef: RefObject<HTMLDialogElement | null>,
  open: boolean,
  lightDismiss: boolean,
  onClose: () => void,
): void {
  const onCloseRef = useRef(onClose);
  onCloseRef.current = onClose;

  const openRef = useRef(open);
  openRef.current = open;

  const pointerDownRef = useRef<{ x: number; y: number } | null>(null);

  useEffect(() => {
    const el = dialogRef.current;
    if (!el) {
      return;
    }

    const handleClose = () => {
      el.returnValue = "";
      if (!el.open && openRef.current) {
        onCloseRef.current();
      }
    };

    el.addEventListener("close", handleClose);
    return () => {
      el.removeEventListener("close", handleClose);
    };
  }, [dialogRef]);

  useEffect(() => {
    const el = dialogRef.current;
    if (!el) {
      return;
    }

    if (open && !el.open) {
      el.returnValue = "";
      el.showModal();
      const autoFocusTarget = el.querySelector<HTMLElement>("[data-autofocus]");
      autoFocusTarget?.focus();
    } else if (!open && el.open) {
      el.close();
    }
  }, [dialogRef, open]);

  useEffect(() => {
    pointerDownRef.current = null;
    const el = dialogRef.current;
    if (!el || !open || !lightDismiss) {
      return;
    }

    const supportsClosedBy =
      typeof HTMLDialogElement !== "undefined" &&
      "closedBy" in HTMLDialogElement.prototype;
    if (supportsClosedBy) {
      return;
    }

    const handlePointerDown = (event: PointerEvent) => {
      if (event.button === 0) {
        pointerDownRef.current = { x: event.clientX, y: event.clientY };
      } else {
        pointerDownRef.current = null;
      }
    };

    const handlePointerUp = (event: PointerEvent) => {
      const down = pointerDownRef.current;
      pointerDownRef.current = null;
      if (!down || event.button !== 0 || !el.open) {
        return;
      }
      const rect = el.getBoundingClientRect();
      if (
        isPointerClickOutsideRect(
          down.x,
          down.y,
          event.clientX,
          event.clientY,
          rect,
        )
      ) {
        el.close();
      }
    };

    const handlePointerCancel = () => {
      pointerDownRef.current = null;
    };

    el.addEventListener("pointerdown", handlePointerDown);
    el.addEventListener("pointerup", handlePointerUp);
    el.addEventListener("pointercancel", handlePointerCancel);

    return () => {
      pointerDownRef.current = null;
      el.removeEventListener("pointerdown", handlePointerDown);
      el.removeEventListener("pointerup", handlePointerUp);
      el.removeEventListener("pointercancel", handlePointerCancel);
    };
  }, [dialogRef, open, lightDismiss]);
}
