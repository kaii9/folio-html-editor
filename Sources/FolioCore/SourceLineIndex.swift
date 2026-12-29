import Foundation

/// Precomputed UTF-16 line-start index for O(log N) line number lookup in large source files.
public struct SourceLineIndex: Equatable, Sendable {
    public let lineStarts: [Int]
    public let utf16Length: Int

    public init(text: String) {
        let utf16 = text.utf16
        let count = utf16.count
        self.utf16Length = count

        var starts: [Int] = [0]
        starts.reserveCapacity(max(16, count / 48))

        var index = 0
        var iterator = utf16.makeIterator()
        var current = iterator.next()
        while let unit = current {
            let nextUnit = iterator.next()
            if unit == 0x000A { // LF '\n'
                starts.append(index + 1)
                index += 1
                current = nextUnit
            } else if unit == 0x000D { // CR '\r'
                if nextUnit == 0x000A { // CRLF "\r\n"
                    starts.append(index + 2)
                    index += 2
                    current = iterator.next()
                } else {
                    starts.append(index + 1)
                    index += 1
                    current = nextUnit
                }
            } else {
                index += 1
                current = nextUnit
            }
        }
        self.lineStarts = starts
    }

    /// Returns 1-based line number containing the given UTF-16 character offset.
    public func lineNumber(forUTF16Offset offset: Int) -> Int {
        guard !lineStarts.isEmpty else { return 1 }
        let clamped = max(0, min(offset, utf16Length))
        var lo = 0
        var hi = lineStarts.count - 1
        while lo < hi {
            let mid = (lo + hi + 1) >> 1
            if lineStarts[mid] <= clamped {
                lo = mid
            } else {
                hi = mid - 1
            }
        }
        return lo + 1
    }

    /// Returns 0-based indices into `lineStarts` covering all lines intersecting `utf16Range`.
    public func lineIndexRange(for utf16Range: NSRange) -> ClosedRange<Int> {
        guard !lineStarts.isEmpty else { return 0...0 }
        let startLine = lineNumber(forUTF16Offset: utf16Range.location) - 1
        let endOffset = utf16Range.length > 0 ? (utf16Range.location + utf16Range.length - 1) : utf16Range.location
        let endLine = lineNumber(forUTF16Offset: endOffset) - 1
        let lo = max(0, min(startLine, lineStarts.count - 1))
        let hi = max(lo, min(endLine, lineStarts.count - 1))
        return lo...hi
    }
}
