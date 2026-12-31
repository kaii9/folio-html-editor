import { resolveIsChinese } from "../l10n.ts";
import type { HTMLDiffHunk, VersionSnapshot } from "../types.ts";

export async function computeSha256Hex(text: string): Promise<string> {
  const subtle = globalThis.crypto?.subtle;
  if (!subtle) {
    return "";
  }
  try {
    const encoded = new TextEncoder().encode(text);
    const digest = await subtle.digest("SHA-256", encoded);
    const bytes = new Uint8Array(digest);
    let hex = "";
    for (let i = 0; i < bytes.length; i += 1) {
      hex += bytes[i].toString(16).padStart(2, "0");
    }
    return hex;
  } catch {
    return "";
  }
}

export function selectTargetSnapshotId(
  snapshots: readonly Pick<VersionSnapshot, "id" | "contentSHA256">[],
  preferredId: string | null,
  currentSha256: string | null,
): string | null {
  if (snapshots.length === 0) {
    return null;
  }
  if (preferredId && snapshots.some((snapshot) => snapshot.id === preferredId)) {
    return preferredId;
  }
  if (currentSha256) {
    const firstDifferent = snapshots.find(
      (snapshot) => snapshot.contentSHA256 !== currentSha256,
    );
    if (firstDifferent) {
      return firstDifferent.id;
    }
  }
  return snapshots[0]?.id ?? null;
}

export function nextSelectedSnapshotAfterDelete(
  snapshots: readonly Pick<VersionSnapshot, "id">[],
  deletedId: string,
  currentSelectedId: string | null,
): string | null {
  const idx = snapshots.findIndex((snapshot) => snapshot.id === deletedId);
  if (idx === -1) {
    if (
      currentSelectedId &&
      snapshots.some((snapshot) => snapshot.id === currentSelectedId)
    ) {
      return currentSelectedId;
    }
    return snapshots[0]?.id ?? null;
  }
  if (currentSelectedId === deletedId) {
    return snapshots[idx + 1]?.id ?? snapshots[idx - 1]?.id ?? null;
  }
  return currentSelectedId;
}

export function formatRelativeTime(
  timestampSeconds: number,
  nowSeconds: number,
  language?: string,
): string {
  const isZh = resolveIsChinese(language);
  if (!Number.isFinite(timestampSeconds) || !Number.isFinite(nowSeconds)) {
    return isZh ? "刚刚" : "Just now";
  }

  const diff = Math.floor(nowSeconds - timestampSeconds);
  if (diff < 60) {
    return isZh ? "刚刚" : "Just now";
  }
  if (diff < 3600) {
    const mins = Math.max(1, Math.floor(diff / 60));
    return isZh
      ? `${mins} 分钟前`
      : mins === 1
        ? "1 min ago"
        : `${mins} mins ago`;
  }
  if (diff < 86400) {
    const hrs = Math.floor(diff / 3600);
    return isZh ? `${hrs} 小时前` : hrs === 1 ? "1 hr ago" : `${hrs} hrs ago`;
  }
  const days = Math.floor(diff / 86400);
  return isZh ? `${days} 天前` : days === 1 ? "1 day ago" : `${days} days ago`;
}

export function formatSnapshotDateTime(timestampSeconds: number): string {
  if (!Number.isFinite(timestampSeconds)) {
    return "-- --:--:--";
  }
  const date = new Date(timestampSeconds * 1000);
  if (Number.isNaN(date.getTime())) {
    return "-- --:--:--";
  }
  const pad2 = (value: number): string => String(value).padStart(2, "0");
  const month = pad2(date.getMonth() + 1);
  const day = pad2(date.getDate());
  const hours = pad2(date.getHours());
  const minutes = pad2(date.getMinutes());
  const seconds = pad2(date.getSeconds());
  return `${month}-${day} ${hours}:${minutes}:${seconds}`;
}

export function formatSnapshotBytes(byteCount: number): string {
  if (!Number.isFinite(byteCount) || byteCount <= 0) {
    return "0 B";
  }
  if (byteCount < 1024) {
    return `${Math.round(byteCount)} B`;
  }
  if (byteCount < 1024 * 1024) {
    return `${(byteCount / 1024).toFixed(1)} KB`;
  }
  return `${(byteCount / (1024 * 1024)).toFixed(2)} MB`;
}

export function formatHunkHeader(
  hunk: Pick<
    HTMLDiffHunk,
    "oldStartLine" | "oldLineCount" | "newStartLine" | "newLineCount"
  >,
): string {
  return `@@ -${hunk.oldStartLine},${hunk.oldLineCount} +${hunk.newStartLine},${hunk.newLineCount} @@`;
}

export function computeProportionalScrollTarget(
  scrollTop: number,
  scrollHeight: number,
  clientHeight: number,
  targetScrollHeight: number,
  targetClientHeight: number,
): number {
  if (
    !Number.isFinite(scrollTop) ||
    !Number.isFinite(scrollHeight) ||
    !Number.isFinite(clientHeight) ||
    !Number.isFinite(targetScrollHeight) ||
    !Number.isFinite(targetClientHeight)
  ) {
    return 0;
  }

  const maxSource = Math.max(0, scrollHeight - clientHeight);
  const ratio =
    maxSource > 0 ? Math.min(1, Math.max(0, scrollTop / maxSource)) : 0;
  const maxTarget = Math.max(0, targetScrollHeight - targetClientHeight);
  const result = Math.round(maxTarget * ratio);
  return result === 0 ? 0 : result;
}
