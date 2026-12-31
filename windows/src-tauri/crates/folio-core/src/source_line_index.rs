use serde::{Deserialize, Serialize};
use std::ops::RangeInclusive;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SourceRange {
    pub location: usize,
    pub length: usize,
}

impl SourceRange {
    pub const fn new(location: usize, length: usize) -> Self {
        Self { location, length }
    }

    pub const fn end(&self) -> usize {
        self.location.saturating_add(self.length)
    }
}

/// Precomputed UTF-16 line-start index for O(log N) line number lookup in large source files.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SourceLineIndex {
    pub line_starts: Vec<usize>,
    pub utf16_length: usize,
}

impl SourceLineIndex {
    pub fn new(text: &str) -> Self {
        let utf16: Vec<u16> = text.encode_utf16().collect();
        let count = utf16.len();

        let mut starts = Vec::with_capacity((count / 48).max(16));
        starts.push(0);

        let mut index = 0usize;
        while index < count {
            let unit = utf16[index];
            if unit == 0x000A {
                // LF '\n'
                starts.push(index + 1);
                index += 1;
            } else if unit == 0x000D {
                // CR '\r'
                if index + 1 < count && utf16[index + 1] == 0x000A {
                    // CRLF "\r\n"
                    starts.push(index + 2);
                    index += 2;
                } else {
                    starts.push(index + 1);
                    index += 1;
                }
            } else {
                index += 1;
            }
        }

        Self {
            line_starts: starts,
            utf16_length: count,
        }
    }

    /// Returns 1-based line number containing the given UTF-16 character offset.
    pub fn line_number_for_utf16_offset(&self, offset: usize) -> usize {
        if self.line_starts.is_empty() {
            return 1;
        }
        let clamped = offset.min(self.utf16_length);
        let mut lo = 0usize;
        let mut hi = self.line_starts.len() - 1;
        while lo < hi {
            let mid = (lo + hi + 1) >> 1;
            if self.line_starts[mid] <= clamped {
                lo = mid;
            } else {
                hi = mid - 1;
            }
        }
        lo + 1
    }

    /// Returns 0-based indices into `line_starts` covering all lines intersecting `range`.
    pub fn line_index_range(&self, range: SourceRange) -> RangeInclusive<usize> {
        if self.line_starts.is_empty() {
            return 0..=0;
        }
        let start_line = self
            .line_number_for_utf16_offset(range.location)
            .saturating_sub(1);
        let end_offset = if range.length > 0 {
            range.location.saturating_add(range.length).saturating_sub(1)
        } else {
            range.location
        };
        let end_line = self
            .line_number_for_utf16_offset(end_offset)
            .saturating_sub(1);
        let max_idx = self.line_starts.len() - 1;
        let lo = start_line.min(max_idx);
        let hi = end_line.min(max_idx).max(lo);
        lo..=hi
    }

    /// Converts a UTF-16 code unit offset into a UTF-8 byte index.
    /// If `utf16_offset` lands inside a surrogate pair, safely falls back to that character's start byte.
    /// If beyond the end of `text`, returns `text.len()`.
    pub fn utf16_offset_to_byte_index(text: &str, utf16_offset: usize) -> usize {
        let mut current_utf16 = 0usize;
        for (byte_idx, ch) in text.char_indices() {
            if current_utf16 >= utf16_offset {
                return byte_idx;
            }
            let next_utf16 = current_utf16 + ch.len_utf16();
            if next_utf16 > utf16_offset {
                // Fell in the middle of a surrogate pair; fall back to this character's start byte.
                return byte_idx;
            }
            current_utf16 = next_utf16;
        }
        text.len()
    }

    /// Converts a UTF-8 byte index (floored to a valid char boundary) into a UTF-16 code unit offset.
    pub fn byte_index_to_utf16_offset(text: &str, byte_idx: usize) -> usize {
        let mut aligned = byte_idx.min(text.len());
        while aligned > 0 && !text.is_char_boundary(aligned) {
            aligned -= 1;
        }
        text[..aligned].encode_utf16().count()
    }

    /// Converts a UTF-8 byte range into a UTF-16 `SourceRange`.
    pub fn byte_range_to_utf16(text: &str, byte_start: usize, byte_end: usize) -> SourceRange {
        let clamped_start = byte_start.min(text.len());
        let clamped_end = byte_end.max(clamped_start).min(text.len());
        let start_u16 = Self::byte_index_to_utf16_offset(text, clamped_start);
        let end_u16 = Self::byte_index_to_utf16_offset(text, clamped_end);
        SourceRange {
            location: start_u16,
            length: end_u16.saturating_sub(start_u16),
        }
    }

    /// Splits `text` into line byte spans `(line_start, contents_end, line_end)`,
    /// supporting `\r\n`, `\n`, and standalone `\r`.
    pub fn split_lines_with_terminators(text: &str) -> Vec<(usize, usize, usize)> {
        if text.is_empty() {
            return Vec::new();
        }
        let bytes = text.as_bytes();
        let len = bytes.len();
        let mut lines = Vec::new();
        let mut line_start = 0usize;
        let mut i = 0usize;

        while i < len {
            if bytes[i] == b'\n' {
                lines.push((line_start, i, i + 1));
                i += 1;
                line_start = i;
            } else if bytes[i] == b'\r' {
                if i + 1 < len && bytes[i + 1] == b'\n' {
                    lines.push((line_start, i, i + 2));
                    i += 2;
                } else {
                    lines.push((line_start, i, i + 1));
                    i += 1;
                }
                line_start = i;
            } else {
                i += 1;
            }
        }

        if line_start < len {
            lines.push((line_start, len, len));
        }

        lines
    }

    /// Returns the UTF-8 byte span `(byte_start, byte_end)` covering all lines intersected by `range`
    /// (including the trailing line terminator of the last intersected line), matching `NSString.lineRange(for:)`.
    pub fn utf16_line_range(text: &str, range: SourceRange) -> (usize, usize) {
        if text.is_empty() {
            return (0, 0);
        }
        let utf16_len = text.encode_utf16().count();
        let u16_start = range.location.min(utf16_len);
        let u16_end = range.location.saturating_add(range.length).min(utf16_len);

        let b_start = Self::utf16_offset_to_byte_index(text, u16_start);
        let b_end = Self::utf16_offset_to_byte_index(text, u16_end);

        let lines = Self::split_lines_with_terminators(text);
        if lines.is_empty() {
            return (0, 0);
        }

        if b_start == b_end {
            if b_start >= text.len() {
                let &(ls, ce, le) = lines.last().expect("non-empty lines");
                if ce == le {
                    return (ls, le);
                } else {
                    return (text.len(), text.len());
                }
            }
            for &(ls, _ce, le) in &lines {
                if ls <= b_start && b_start < le {
                    return (ls, le);
                }
            }
            return (text.len(), text.len());
        }

        let start_line_start = lines
            .iter()
            .find(|&&(ls, _ce, le)| ls <= b_start && b_start < le)
            .map(|&(ls, _, _)| ls)
            .unwrap_or(0);

        let last_byte = b_end.saturating_sub(1);
        let end_line_end = lines
            .iter()
            .find(|&&(ls, _ce, le)| ls <= last_byte && last_byte < le)
            .map(|&(_, _, le)| le)
            .unwrap_or(text.len());

        (start_line_start, end_line_end)
    }
}

#[cfg(test)]
mod tests {
    use super::{SourceLineIndex, SourceRange};

    #[test]
    fn test_empty_and_single_line() {
        let empty = SourceLineIndex::new("");
        assert_eq!(empty.line_starts, vec![0]);
        assert_eq!(empty.line_number_for_utf16_offset(0), 1);
        assert_eq!(empty.line_index_range(SourceRange::new(0, 0)), 0..=0);

        let single = SourceLineIndex::new("<p>Hello</p>");
        assert_eq!(single.line_starts, vec![0]);
        assert_eq!(single.line_number_for_utf16_offset(0), 1);
        assert_eq!(single.line_number_for_utf16_offset(11), 1);
        assert_eq!(single.line_number_for_utf16_offset(999), 1);
    }

    #[test]
    fn test_lf_and_trailing_newline() {
        let index = SourceLineIndex::new("line1\nline2\n");
        assert_eq!(index.line_starts, vec![0, 6, 12]);
        assert_eq!(index.line_number_for_utf16_offset(0), 1);
        assert_eq!(index.line_number_for_utf16_offset(5), 1);
        assert_eq!(index.line_number_for_utf16_offset(6), 2);
        assert_eq!(index.line_number_for_utf16_offset(11), 2);
        assert_eq!(index.line_number_for_utf16_offset(12), 3);
    }

    #[test]
    fn test_crlf_and_standalone_cr() {
        let crlf = SourceLineIndex::new("a\r\nb\r\nc");
        assert_eq!(crlf.line_starts, vec![0, 3, 6]);
        assert_eq!(crlf.line_number_for_utf16_offset(0), 1);
        assert_eq!(crlf.line_number_for_utf16_offset(2), 1);
        assert_eq!(crlf.line_number_for_utf16_offset(3), 2);
        assert_eq!(crlf.line_number_for_utf16_offset(6), 3);

        let cr = SourceLineIndex::new("a\rb\rc");
        assert_eq!(cr.line_starts, vec![0, 2, 4]);
        assert_eq!(cr.line_number_for_utf16_offset(2), 2);
        assert_eq!(cr.line_number_for_utf16_offset(4), 3);
    }

    #[test]
    fn test_utf16_surrogate_emoji_and_cjk_offsets() {
        // "你好" = 2 UTF-16 units, '\n' = 1 -> line 2 starts at 3
        // "🚀" = 2 UTF-16 units (surrogate pair), '\n' = 1 -> line 3 starts at 6
        let text = "你好\n🚀\nend";
        let index = SourceLineIndex::new(text);
        assert_eq!(index.line_starts, vec![0, 3, 6]);
        assert_eq!(index.line_number_for_utf16_offset(0), 1);
        assert_eq!(index.line_number_for_utf16_offset(3), 2);
        assert_eq!(index.line_number_for_utf16_offset(4), 2);
        assert_eq!(index.line_number_for_utf16_offset(6), 3);
        assert_eq!(index.line_index_range(SourceRange::new(3, 4)), 1..=2);

        // Surrogate pair boundary safety: offset 4 is middle of '🚀', should safely floor to byte index of '🚀'
        let rocket_byte = "你好\n".len();
        assert_eq!(
            SourceLineIndex::utf16_offset_to_byte_index(text, 3),
            rocket_byte
        );
        assert_eq!(
            SourceLineIndex::utf16_offset_to_byte_index(text, 4),
            rocket_byte
        );
        assert_eq!(
            SourceLineIndex::utf16_offset_to_byte_index(text, 5),
            rocket_byte + '🚀'.len_utf8()
        );
        assert_eq!(
            SourceLineIndex::utf16_offset_to_byte_index(text, 999),
            text.len()
        );

        // Mid-character byte index safety
        assert_eq!(
            SourceLineIndex::byte_index_to_utf16_offset(text, rocket_byte + 2),
            3
        );
    }

    #[test]
    fn test_large_document_line_lookup() {
        let lines: Vec<String> = (1..=3500).map(|i| format!("<div>line-{}</div>", i)).collect();
        let doc = lines.join("\n");
        let index = SourceLineIndex::new(&doc);
        assert_eq!(index.line_starts.len(), 3500);
        assert_eq!(index.line_number_for_utf16_offset(index.line_starts[0]), 1);
        assert_eq!(
            index.line_number_for_utf16_offset(index.line_starts[1499]),
            1500
        );
        assert_eq!(
            index.line_number_for_utf16_offset(index.line_starts[3499]),
            3500
        );
        assert_eq!(
            index.line_index_range(SourceRange::new(index.line_starts[1499], 60)),
            1499..=1501
        );
        assert_eq!(
            index.line_index_range(SourceRange::new(index.line_starts[1499], 64)),
            1499..=1502
        );
    }
}
