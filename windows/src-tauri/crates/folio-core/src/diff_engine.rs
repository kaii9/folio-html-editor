use crate::localization::FolioL10n;
use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum DiffLineKind {
    Unchanged,
    Removed,
    Added,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct HTMLDiffLine {
    pub id: usize,
    pub kind: DiffLineKind,
    pub old_line_number: Option<usize>,
    pub new_line_number: Option<usize>,
    pub text: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct HTMLDiffHunk {
    pub id: usize,
    pub old_start_line: usize,
    pub old_line_count: usize,
    pub new_start_line: usize,
    pub new_line_count: usize,
    pub lines: Vec<HTMLDiffLine>,
}

impl HTMLDiffHunk {
    pub fn header_title(&self) -> String {
        format!(
            "@@ -{},{} +{},{} @@",
            self.old_start_line, self.old_line_count, self.new_start_line, self.new_line_count
        )
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct HTMLDiffStats {
    pub added_lines: usize,
    pub removed_lines: usize,
    pub unchanged_lines: usize,
    pub hunk_count: usize,
}

impl HTMLDiffStats {
    pub fn is_identical(&self) -> bool {
        self.added_lines == 0 && self.removed_lines == 0
    }

    pub fn summary_text(&self) -> String {
        if self.is_identical() {
            return FolioL10n::text("内容完全一致", "No changes");
        }
        if FolioL10n::is_chinese() {
            format!(
                "+{} -{}（{} 处变更）",
                self.added_lines, self.removed_lines, self.hunk_count
            )
        } else {
            let unit = if self.hunk_count == 1 {
                "change"
            } else {
                "changes"
            };
            format!(
                "+{} -{} ({} {})",
                self.added_lines, self.removed_lines, self.hunk_count, unit
            )
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct HTMLDiffResult {
    pub all_lines: Vec<HTMLDiffLine>,
    pub hunks: Vec<HTMLDiffHunk>,
    pub stats: HTMLDiffStats,
}

pub struct HTMLDiffEngine;

impl HTMLDiffEngine {
    pub fn split_lines(text: &str) -> Vec<String> {
        if text.is_empty() {
            return Vec::new();
        }
        let normalized = text.replace("\r\n", "\n").replace('\r', "\n");
        normalized.split('\n').map(str::to_string).collect()
    }

    pub fn diff_default(old: &str, new: &str) -> HTMLDiffResult {
        Self::diff(old, new, 3)
    }

    pub fn diff(old: &str, new: &str, context_lines: usize) -> HTMLDiffResult {
        let old_lines = Self::split_lines(old);
        let new_lines = Self::split_lines(new);

        if old_lines.is_empty() && new_lines.is_empty() {
            let stats = HTMLDiffStats {
                added_lines: 0,
                removed_lines: 0,
                unchanged_lines: 0,
                hunk_count: 0,
            };
            return HTMLDiffResult {
                all_lines: Vec::new(),
                hunks: Vec::new(),
                stats,
            };
        }

        let mut prefix_count = 0usize;
        while prefix_count < old_lines.len()
            && prefix_count < new_lines.len()
            && old_lines[prefix_count] == new_lines[prefix_count]
        {
            prefix_count += 1;
        }

        let mut suffix_count = 0usize;
        while suffix_count < (old_lines.len() - prefix_count)
            && suffix_count < (new_lines.len() - prefix_count)
            && old_lines[old_lines.len() - 1 - suffix_count]
                == new_lines[new_lines.len() - 1 - suffix_count]
        {
            suffix_count += 1;
        }

        let old_middle = &old_lines[prefix_count..(old_lines.len() - suffix_count)];
        let new_middle = &new_lines[prefix_count..(new_lines.len() - suffix_count)];

        if old_middle.is_empty() && new_middle.is_empty() {
            let mut all_lines = Vec::with_capacity(old_lines.len());
            for (i, text) in old_lines.iter().enumerate() {
                all_lines.push(HTMLDiffLine {
                    id: i,
                    kind: DiffLineKind::Unchanged,
                    old_line_number: Some(i + 1),
                    new_line_number: Some(i + 1),
                    text: text.clone(),
                });
            }
            let stats = HTMLDiffStats {
                added_lines: 0,
                removed_lines: 0,
                unchanged_lines: old_lines.len(),
                hunk_count: 0,
            };
            return HTMLDiffResult {
                all_lines,
                hunks: Vec::new(),
                stats,
            };
        }

        let mut all_lines = Vec::with_capacity(old_lines.len() + new_lines.len());
        let mut current_id = 0usize;
        let mut current_old_line = 1usize;
        let mut current_new_line = 1usize;

        // 1. Prefix
        for text in &old_lines[..prefix_count] {
            all_lines.push(HTMLDiffLine {
                id: current_id,
                kind: DiffLineKind::Unchanged,
                old_line_number: Some(current_old_line),
                new_line_number: Some(current_new_line),
                text: text.clone(),
            });
            current_id += 1;
            current_old_line += 1;
            current_new_line += 1;
        }

        // 2. Middle
        if old_middle.len() + new_middle.len() > 6000 {
            for text in old_middle {
                all_lines.push(HTMLDiffLine {
                    id: current_id,
                    kind: DiffLineKind::Removed,
                    old_line_number: Some(current_old_line),
                    new_line_number: None,
                    text: text.clone(),
                });
                current_id += 1;
                current_old_line += 1;
            }
            for text in new_middle {
                all_lines.push(HTMLDiffLine {
                    id: current_id,
                    kind: DiffLineKind::Added,
                    old_line_number: None,
                    new_line_number: Some(current_new_line),
                    text: text.clone(),
                });
                current_id += 1;
                current_new_line += 1;
            }
        } else {
            let (removals, insertions) = Self::myers_diff(old_middle, new_middle);
            let mut old_idx = 0usize;
            let mut new_idx = 0usize;

            while old_idx < old_middle.len() || new_idx < new_middle.len() {
                if (old_idx < old_middle.len() && removals[old_idx])
                    || (new_idx < new_middle.len() && insertions[new_idx])
                {
                    while old_idx < old_middle.len() && removals[old_idx] {
                        all_lines.push(HTMLDiffLine {
                            id: current_id,
                            kind: DiffLineKind::Removed,
                            old_line_number: Some(current_old_line),
                            new_line_number: None,
                            text: old_middle[old_idx].clone(),
                        });
                        current_id += 1;
                        current_old_line += 1;
                        old_idx += 1;
                    }
                    while new_idx < new_middle.len() && insertions[new_idx] {
                        all_lines.push(HTMLDiffLine {
                            id: current_id,
                            kind: DiffLineKind::Added,
                            old_line_number: None,
                            new_line_number: Some(current_new_line),
                            text: new_middle[new_idx].clone(),
                        });
                        current_id += 1;
                        current_new_line += 1;
                        new_idx += 1;
                    }
                } else {
                    all_lines.push(HTMLDiffLine {
                        id: current_id,
                        kind: DiffLineKind::Unchanged,
                        old_line_number: Some(current_old_line),
                        new_line_number: Some(current_new_line),
                        text: old_middle[old_idx].clone(),
                    });
                    current_id += 1;
                    current_old_line += 1;
                    current_new_line += 1;
                    old_idx += 1;
                    new_idx += 1;
                }
            }
        }

        // 3. Suffix
        let suffix_start_index = old_lines.len() - suffix_count;
        for text in &old_lines[suffix_start_index..] {
            all_lines.push(HTMLDiffLine {
                id: current_id,
                kind: DiffLineKind::Unchanged,
                old_line_number: Some(current_old_line),
                new_line_number: Some(current_new_line),
                text: text.clone(),
            });
            current_id += 1;
            current_old_line += 1;
            current_new_line += 1;
        }

        // 4. Hunk Grouping
        let mut intervals: Vec<(usize, usize)> = Vec::new();
        for (idx, line) in all_lines.iter().enumerate() {
            if line.kind == DiffLineKind::Unchanged {
                continue;
            }
            let start = idx.saturating_sub(context_lines);
            let end = (idx + context_lines).min(all_lines.len() - 1);
            if let Some(last) = intervals.last_mut() {
                if start <= last.1 + 1 {
                    last.1 = last.1.max(end);
                } else {
                    intervals.push((start, end));
                }
            } else {
                intervals.push((start, end));
            }
        }

        let mut hunks = Vec::with_capacity(intervals.len());
        for (hunk_index, (start, end)) in intervals.into_iter().enumerate() {
            let hunk_lines = all_lines[start..=end].to_vec();
            let old_line_count = hunk_lines
                .iter()
                .filter(|l| l.old_line_number.is_some())
                .count();
            let new_line_count = hunk_lines
                .iter()
                .filter(|l| l.new_line_number.is_some())
                .count();

            let old_start_line = hunk_lines
                .iter()
                .find_map(|l| l.old_line_number)
                .unwrap_or_else(|| {
                    all_lines[..start]
                        .iter()
                        .rev()
                        .find_map(|l| l.old_line_number)
                        .unwrap_or(0)
                });

            let new_start_line = hunk_lines
                .iter()
                .find_map(|l| l.new_line_number)
                .unwrap_or_else(|| {
                    all_lines[..start]
                        .iter()
                        .rev()
                        .find_map(|l| l.new_line_number)
                        .unwrap_or(0)
                });

            hunks.push(HTMLDiffHunk {
                id: hunk_index,
                old_start_line,
                old_line_count,
                new_start_line,
                new_line_count,
                lines: hunk_lines,
            });
        }

        let added_count = all_lines
            .iter()
            .filter(|l| l.kind == DiffLineKind::Added)
            .count();
        let removed_count = all_lines
            .iter()
            .filter(|l| l.kind == DiffLineKind::Removed)
            .count();
        let unchanged_count = all_lines
            .iter()
            .filter(|l| l.kind == DiffLineKind::Unchanged)
            .count();

        let stats = HTMLDiffStats {
            added_lines: added_count,
            removed_lines: removed_count,
            unchanged_lines: unchanged_count,
            hunk_count: hunks.len(),
        };

        HTMLDiffResult {
            all_lines,
            hunks,
            stats,
        }
    }

    /// Myers O((N + M) * D) line-level diff returning `(removals, insertions)` boolean masks.
    fn myers_diff(a: &[String], b: &[String]) -> (Vec<bool>, Vec<bool>) {
        let n = a.len();
        let m = b.len();

        if n == 0 {
            return (Vec::new(), vec![true; m]);
        }
        if m == 0 {
            return (vec![true; n], Vec::new());
        }

        let max = n + m;
        let offset = max as isize;
        let mut v = vec![0i32; 2 * max + 1];
        let mut trace: Vec<Vec<i32>> = Vec::new();
        let mut final_d = 0usize;

        'outer: for d in 0..=max {
            let d_isize = d as isize;
            let mut snapshot = Vec::with_capacity(d + 1);
            let mut k = -d_isize;
            while k <= d_isize {
                let mut x = if d == 0 {
                    0usize
                } else if k == -d_isize
                    || (k != d_isize && v[(k - 1 + offset) as usize] < v[(k + 1 + offset) as usize])
                {
                    v[(k + 1 + offset) as usize] as usize
                } else {
                    (v[(k - 1 + offset) as usize] + 1) as usize
                };

                let mut y = (x as isize - k) as usize;
                while x < n && y < m && a[x] == b[y] {
                    x += 1;
                    y += 1;
                }

                v[(k + offset) as usize] = x as i32;
                snapshot.push(x as i32);

                if x >= n && y >= m {
                    final_d = d;
                    break 'outer;
                }

                k += 2;
            }
            trace.push(snapshot);
        }

        let mut removals = vec![false; n];
        let mut insertions = vec![false; m];
        let mut x = n as i32;
        let mut y = m as i32;

        for d in (1..=final_d).rev() {
            let prev_v = &trace[d - 1];
            let d_isize = d as isize;
            let k = (x - y) as isize;
            let prev_idx = |diag: isize| -> usize { ((diag + (d_isize - 1)) / 2) as usize };

            let prev_k = if k == -d_isize
                || (k != d_isize && prev_v[prev_idx(k - 1)] < prev_v[prev_idx(k + 1)])
            {
                k + 1
            } else {
                k - 1
            };

            let prev_x = prev_v[prev_idx(prev_k)];
            let prev_y = prev_x - prev_k as i32;

            while x > prev_x && y > prev_y {
                x -= 1;
                y -= 1;
            }

            if x > prev_x {
                removals[prev_x as usize] = true;
            } else if y > prev_y {
                insertions[prev_y as usize] = true;
            }

            x = prev_x;
            y = prev_y;
        }

        (removals, insertions)
    }
}

#[cfg(test)]
mod tests {
    use super::{DiffLineKind, HTMLDiffEngine};
    use crate::localization::{AppLanguage, FolioL10n};
    use std::time::Instant;

    #[test]
    fn test_identical_and_empty_documents() {
        FolioL10n::with_language(AppLanguage::SimplifiedChinese, || {
            let empty_result = HTMLDiffEngine::diff_default("", "");
            assert!(empty_result.all_lines.is_empty());
            assert!(empty_result.hunks.is_empty());
            assert!(empty_result.stats.is_identical());
            assert_eq!(empty_result.stats.summary_text(), "内容完全一致");
            assert_eq!(empty_result.stats.added_lines, 0);
            assert_eq!(empty_result.stats.removed_lines, 0);
            assert_eq!(empty_result.stats.unchanged_lines, 0);
            assert_eq!(empty_result.stats.hunk_count, 0);

            let content =
                "<html>\n<head><title>Test</title></head>\n<body>\n<p>Hello World</p>\n</body>\n</html>";
            let identical_result = HTMLDiffEngine::diff_default(content, content);
            assert!(identical_result.stats.is_identical());
            assert_eq!(identical_result.stats.summary_text(), "内容完全一致");
            assert!(identical_result.hunks.is_empty());
            assert_eq!(identical_result.stats.added_lines, 0);
            assert_eq!(identical_result.stats.removed_lines, 0);
            assert_eq!(identical_result.stats.unchanged_lines, 6);
            assert_eq!(identical_result.stats.hunk_count, 0);
            assert_eq!(identical_result.all_lines.len(), 6);

            for (idx, line) in identical_result.all_lines.iter().enumerate() {
                assert_eq!(line.id, idx);
                assert_eq!(line.kind, DiffLineKind::Unchanged);
                assert_eq!(line.old_line_number, Some(idx + 1));
                assert_eq!(line.new_line_number, Some(idx + 1));
            }
        });
    }

    #[test]
    fn test_added_removed_and_modified_lines_maintain_exact_line_numbers_and_reconstruction() {
        FolioL10n::with_language(AppLanguage::SimplifiedChinese, || {
            let old_doc = [
                "line 1: header",
                "line 2: remove me",
                "line 3: keep me",
                "line 4: modify old",
                "line 5: footer",
            ]
            .join("\n");

            let new_doc = [
                "line 0: prepended",
                "line 1: header",
                "line 3: keep me",
                "line 4: modify new",
                "line 5: footer",
                "line 6: appended",
            ]
            .join("\n");

            let result = HTMLDiffEngine::diff(&old_doc, &new_doc, 1);

            let ids: Vec<usize> = result.all_lines.iter().map(|l| l.id).collect();
            assert_eq!(ids, (0..result.all_lines.len()).collect::<Vec<_>>());

            for line in &result.all_lines {
                match line.kind {
                    DiffLineKind::Unchanged => {
                        assert!(line.old_line_number.is_some());
                        assert!(line.new_line_number.is_some());
                    }
                    DiffLineKind::Removed => {
                        assert!(line.old_line_number.is_some());
                        assert!(line.new_line_number.is_none());
                    }
                    DiffLineKind::Added => {
                        assert!(line.old_line_number.is_none());
                        assert!(line.new_line_number.is_some());
                    }
                }
            }

            let old_line_numbers: Vec<usize> = result
                .all_lines
                .iter()
                .filter_map(|l| l.old_line_number)
                .collect();
            assert_eq!(old_line_numbers, (1..=5).collect::<Vec<_>>());

            let new_line_numbers: Vec<usize> = result
                .all_lines
                .iter()
                .filter_map(|l| l.new_line_number)
                .collect();
            assert_eq!(new_line_numbers, (1..=6).collect::<Vec<_>>());

            let reconstructed_old: Vec<String> = result
                .all_lines
                .iter()
                .filter(|l| l.old_line_number.is_some())
                .map(|l| l.text.clone())
                .collect();
            assert_eq!(reconstructed_old, HTMLDiffEngine::split_lines(&old_doc));

            let reconstructed_new: Vec<String> = result
                .all_lines
                .iter()
                .filter(|l| l.new_line_number.is_some())
                .map(|l| l.text.clone())
                .collect();
            assert_eq!(reconstructed_new, HTMLDiffEngine::split_lines(&new_doc));

            assert!(!result.stats.is_identical());
            assert_eq!(result.stats.added_lines, 3);
            assert_eq!(result.stats.removed_lines, 2);
            assert_eq!(result.stats.hunk_count, result.hunks.len());
            assert_eq!(
                result.stats.summary_text(),
                format!(
                    "+{} -{}（{} 处变更）",
                    result.stats.added_lines, result.stats.removed_lines, result.stats.hunk_count
                )
            );
        });
    }

    #[test]
    fn test_hunk_grouping_merges_nearby_changes_and_splits_distant_changes() {
        let lines30: Vec<String> = (1..=30).map(|i| format!("Line {}", i)).collect();
        let base_doc = lines30.join("\n");

        // 1. Distant modifications: line 2 and line 29 -> 2 hunks with context_lines = 2
        let mut distant_lines = lines30.clone();
        distant_lines[1] = "Line 2 MODIFIED".to_string();
        distant_lines[28] = "Line 29 MODIFIED".to_string();
        let distant_doc = distant_lines.join("\n");

        let distant_result = HTMLDiffEngine::diff(&base_doc, &distant_doc, 2);
        assert_eq!(distant_result.hunks.len(), 2);
        assert_eq!(distant_result.stats.hunk_count, 2);

        let hunk0 = &distant_result.hunks[0];
        assert_eq!(hunk0.old_start_line, 1);
        assert!(hunk0.lines.iter().any(|l| l.text == "Line 2 MODIFIED"));
        assert!(hunk0.header_title().starts_with("@@ -"));

        let hunk1 = &distant_result.hunks[1];
        assert!(hunk1.lines.iter().any(|l| l.text == "Line 29 MODIFIED"));
        assert!(hunk1.old_start_line >= 26);

        // 2. Nearby modifications: line 5 and line 8 -> merged into 1 hunk with context_lines = 2
        let mut nearby_lines = lines30;
        nearby_lines[4] = "Line 5 MODIFIED".to_string();
        nearby_lines[7] = "Line 8 MODIFIED".to_string();
        let nearby_doc = nearby_lines.join("\n");

        let nearby_result = HTMLDiffEngine::diff(&base_doc, &nearby_doc, 2);
        assert_eq!(nearby_result.hunks.len(), 1);
        assert_eq!(nearby_result.stats.hunk_count, 1);
        let merged_hunk = &nearby_result.hunks[0];
        assert!(merged_hunk.lines.iter().any(|l| l.text == "Line 5 MODIFIED"));
        assert!(merged_hunk.lines.iter().any(|l| l.text == "Line 8 MODIFIED"));
    }

    #[test]
    fn test_crlf_normalization_and_large_document_performance() {
        let crlf_text = "header\r\n\r\nbody\r\nfooter\r\n";
        let split_crlf = HTMLDiffEngine::split_lines(crlf_text);
        assert_eq!(split_crlf, vec!["header", "", "body", "footer", ""]);

        let cr_text = "header\rbody\rfooter";
        let split_cr = HTMLDiffEngine::split_lines(cr_text);
        assert_eq!(split_cr, vec!["header", "body", "footer"]);

        FolioL10n::with_language(AppLanguage::SimplifiedChinese, || {
            let lf_text = "header\n\nbody\nfooter\n";
            let crlf_diff = HTMLDiffEngine::diff_default(crlf_text, lf_text);
            assert!(crlf_diff.stats.is_identical());
            assert_eq!(crlf_diff.stats.summary_text(), "内容完全一致");
        });

        let large_old: Vec<String> = (1..=3500)
            .map(|i| format!("Content line number {} with standard prose", i))
            .collect();
        let mut large_new = large_old.clone();
        large_new[1749] = "Content line number 1750 MODIFIED".to_string();
        large_new[1750] = "Content line number 1751 MODIFIED".to_string();
        large_new[1751] = "Content line number 1752 MODIFIED".to_string();

        let old_document = large_old.join("\n");
        let new_document = large_new.join("\n");

        let start_time = Instant::now();
        let result = HTMLDiffEngine::diff(&old_document, &new_document, 3);
        let elapsed = start_time.elapsed();

        assert!(
            elapsed.as_secs_f64() < 0.5,
            "diff took too long: {:?}",
            elapsed
        );
        assert_eq!(result.hunks.len(), 1);
        assert_eq!(result.stats.added_lines, 3);
        assert_eq!(result.stats.removed_lines, 3);
        assert_eq!(result.hunks[0].lines.len(), 3 + 3 + 6);

        let reconstructed_old: Vec<String> = result
            .all_lines
            .iter()
            .filter(|l| l.old_line_number.is_some())
            .map(|l| l.text.clone())
            .collect();
        assert_eq!(reconstructed_old, large_old);

        let reconstructed_new: Vec<String> = result
            .all_lines
            .iter()
            .filter(|l| l.new_line_number.is_some())
            .map(|l| l.text.clone())
            .collect();
        assert_eq!(reconstructed_new, large_new);

        // Pure insertion into empty document -> old_start_line == 0
        let pure_insert = HTMLDiffEngine::diff("", "first\nsecond", 3);
        assert_eq!(pure_insert.hunks.len(), 1);
        assert_eq!(pure_insert.hunks[0].old_start_line, 0);
        assert_eq!(pure_insert.hunks[0].old_line_count, 0);
        assert_eq!(pure_insert.hunks[0].new_start_line, 1);
        assert_eq!(pure_insert.hunks[0].new_line_count, 2);
    }
}
