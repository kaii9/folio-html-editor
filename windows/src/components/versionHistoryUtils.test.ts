// @ts-ignore -- @types/node is not in frontend devDependencies
import test from "node:test";
// @ts-ignore -- @types/node is not in frontend devDependencies
import assert from "node:assert/strict";
import {
  computeProportionalScrollTarget,
  computeSha256Hex,
  formatHunkHeader,
  formatRelativeTime,
  formatSnapshotBytes,
  formatSnapshotDateTime,
  nextSelectedSnapshotAfterDelete,
  selectTargetSnapshotId,
} from "./versionHistoryUtils.ts";

test("test_select_target_snapshot_id_priority_rules", () => {
  const snapshots = [
    { id: "snap-1", contentSHA256: "sha-current" },
    { id: "snap-2", contentSHA256: "sha-old-a" },
    { id: "snap-3", contentSHA256: "sha-old-b" },
  ];

  // preferredId takes priority when present in snapshots
  assert.equal(
    selectTargetSnapshotId(snapshots, "snap-3", "sha-current"),
    "snap-3",
  );

  // missing preferredId falls back to first snapshot differing from currentSha256
  assert.equal(
    selectTargetSnapshotId(snapshots, "snap-missing", "sha-current"),
    "snap-2",
  );
  assert.equal(
    selectTargetSnapshotId(snapshots, null, "sha-current"),
    "snap-2",
  );

  // when all snapshots match currentSha256, fall back to first snapshot
  const identicalSnapshots = [
    { id: "snap-a", contentSHA256: "sha-same" },
    { id: "snap-b", contentSHA256: "sha-same" },
  ];
  assert.equal(
    selectTargetSnapshotId(identicalSnapshots, null, "sha-same"),
    "snap-a",
  );

  // when currentSha256 is null or empty, fall back to first snapshot
  assert.equal(selectTargetSnapshotId(snapshots, null, null), "snap-1");
  assert.equal(selectTargetSnapshotId(snapshots, null, ""), "snap-1");

  // empty array returns null
  assert.equal(selectTargetSnapshotId([], "snap-1", "sha-current"), null);
});

test("test_compute_sha256_hex_known_vectors", async () => {
  const emptyDigest = await computeSha256Hex("");
  assert.equal(
    emptyDigest,
    "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855",
  );

  const zhInput = "<h1>版本历史快照</h1>";
  const zhDigest1 = await computeSha256Hex(zhInput);
  const zhDigest2 = await computeSha256Hex(zhInput);
  assert.equal(zhDigest1, zhDigest2);
  assert.match(zhDigest1, /^[0-9a-f]{64}$/);
  assert.notEqual(zhDigest1, emptyDigest);
});

test("test_next_selected_snapshot_after_delete", () => {
  const list = [{ id: "s1" }, { id: "s2" }, { id: "s3" }];

  // deleting selected middle item selects next item
  assert.equal(nextSelectedSnapshotAfterDelete(list, "s2", "s2"), "s3");
  // deleting selected first item selects next item
  assert.equal(nextSelectedSnapshotAfterDelete(list, "s1", "s1"), "s2");
  // deleting selected last item selects previous item
  assert.equal(nextSelectedSnapshotAfterDelete(list, "s3", "s3"), "s2");
  // deleting the sole item returns null
  assert.equal(nextSelectedSnapshotAfterDelete([{ id: "only" }], "only", "only"), null);
  // deleting a non-selected item preserves currentSelectedId
  assert.equal(nextSelectedSnapshotAfterDelete(list, "s1", "s3"), "s3");
  assert.equal(nextSelectedSnapshotAfterDelete(list, "s3", "s1"), "s1");
  // deleting an unknown id preserves currentSelectedId if valid, else first
  assert.equal(nextSelectedSnapshotAfterDelete(list, "missing", "s2"), "s2");
  assert.equal(nextSelectedSnapshotAfterDelete(list, "missing", "gone"), "s1");
  assert.equal(nextSelectedSnapshotAfterDelete([], "missing", null), null);
});

test("test_format_relative_time_and_bytes_boundaries", () => {
  const now = 1_700_000_000;

  // < 60s including negative diff
  assert.equal(formatRelativeTime(now + 15, now, "zh-Hans"), "刚刚");
  assert.equal(formatRelativeTime(now - 59, now, "zh-Hans"), "刚刚");
  assert.equal(formatRelativeTime(now + 15, now, "en"), "Just now");
  assert.equal(formatRelativeTime(now - 59, now, "en"), "Just now");

  // minutes (singular / plural)
  assert.equal(formatRelativeTime(now - 60, now, "zh-Hans"), "1 分钟前");
  assert.equal(formatRelativeTime(now - 120, now, "zh-Hans"), "2 分钟前");
  assert.equal(formatRelativeTime(now - 60, now, "en"), "1 min ago");
  assert.equal(formatRelativeTime(now - 180, now, "en"), "3 mins ago");

  // hours (singular / plural)
  assert.equal(formatRelativeTime(now - 3600, now, "zh-Hans"), "1 小时前");
  assert.equal(formatRelativeTime(now - 7200, now, "zh-Hans"), "2 小时前");
  assert.equal(formatRelativeTime(now - 3600, now, "en"), "1 hr ago");
  assert.equal(formatRelativeTime(now - 10800, now, "en"), "3 hrs ago");

  // days (singular / plural)
  assert.equal(formatRelativeTime(now - 86400, now, "zh-Hans"), "1 天前");
  assert.equal(formatRelativeTime(now - 172800, now, "zh-Hans"), "2 天前");
  assert.equal(formatRelativeTime(now - 86400, now, "en"), "1 day ago");
  assert.equal(formatRelativeTime(now - 259200, now, "en"), "3 days ago");

  // bytes formatting boundaries
  assert.equal(formatSnapshotBytes(0), "0 B");
  assert.equal(formatSnapshotBytes(-42), "0 B");
  assert.equal(formatSnapshotBytes(Number.NaN), "0 B");
  assert.equal(formatSnapshotBytes(Number.POSITIVE_INFINITY), "0 B");
  assert.equal(formatSnapshotBytes(512), "512 B");
  assert.equal(formatSnapshotBytes(1023), "1023 B");
  assert.equal(formatSnapshotBytes(1024), "1.0 KB");
  assert.equal(formatSnapshotBytes(1536), "1.5 KB");
  assert.equal(formatSnapshotBytes(1024 * 1024), "1.00 MB");
  assert.equal(formatSnapshotBytes(2.5 * 1024 * 1024), "2.50 MB");
});

test("test_format_hunk_header_and_snapshot_datetime", () => {
  assert.equal(
    formatHunkHeader({
      oldStartLine: 12,
      oldLineCount: 4,
      newStartLine: 15,
      newLineCount: 7,
    }),
    "@@ -12,4 +15,7 @@",
  );
  assert.equal(
    formatHunkHeader({
      oldStartLine: 1,
      oldLineCount: 0,
      newStartLine: 1,
      newLineCount: 3,
    }),
    "@@ -1,0 +1,3 @@",
  );

  // Invalid timestamps fall back safely
  assert.equal(formatSnapshotDateTime(Number.NaN), "-- --:--:--");
  assert.equal(formatSnapshotDateTime(Number.POSITIVE_INFINITY), "-- --:--:--");
  assert.equal(formatSnapshotDateTime(1e20), "-- --:--:--");

  // Valid timestamp formats as local MM-DD HH:mm:ss
  const sampleSec = Math.floor(new Date(2026, 2, 5, 9, 4, 7).getTime() / 1000);
  assert.equal(formatSnapshotDateTime(sampleSec), "03-05 09:04:07");
});

test("test_compute_proportional_scroll_target_boundaries", () => {
  // 0%, 50%, 100% proportional mapping
  assert.equal(computeProportionalScrollTarget(0, 2000, 500, 3000, 600), 0);
  assert.equal(computeProportionalScrollTarget(750, 2000, 500, 3000, 600), 1200);
  assert.equal(computeProportionalScrollTarget(1500, 2000, 500, 3000, 600), 2400);

  // Non-scrollable source (scrollHeight <= clientHeight) returns 0
  assert.equal(computeProportionalScrollTarget(100, 500, 500, 3000, 600), 0);
  assert.equal(computeProportionalScrollTarget(100, 400, 500, 3000, 600), 0);

  // Non-scrollable target returns 0
  assert.equal(computeProportionalScrollTarget(500, 2000, 500, 500, 600), 0);
  assert.equal(computeProportionalScrollTarget(500, 2000, 500, 600, 600), 0);

  // Out-of-bounds scrollTop clamped to [0, maxTarget]
  assert.equal(computeProportionalScrollTarget(-200, 2000, 500, 3000, 600), 0);
  assert.equal(computeProportionalScrollTarget(9999, 2000, 500, 3000, 600), 2400);

  // NaN / Infinity inputs never produce NaN
  assert.equal(
    computeProportionalScrollTarget(Number.NaN, 2000, 500, 3000, 600),
    0,
  );
  assert.equal(
    computeProportionalScrollTarget(500, Number.POSITIVE_INFINITY, 500, 3000, 600),
    0,
  );
  assert.equal(
    computeProportionalScrollTarget(500, 2000, 500, Number.NaN, 600),
    0,
  );
});
