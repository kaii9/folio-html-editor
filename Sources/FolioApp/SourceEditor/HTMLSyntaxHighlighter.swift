import AppKit

public final class HTMLSyntaxHighlighter {

    public var isDarkMode: Bool = false
    public var fontSize: CGFloat = 14
    public var lineSpacing: CGFloat = 5

    private var cachedTextLength: Int = -1
    private var cachedStyleRanges: [NSRange] = []
    private var cachedScriptRanges: [NSRange] = []
    private var cachedCommentRanges: [NSRange] = []
    private var isCacheValid: Bool = false

    private var textVersion: UInt64 = 0
    private var lastHighlightedTextVersion: UInt64 = .max
    private var lastHighlightedDarkMode: Bool? = nil
    private var lastHighlightedRange: NSRange = NSRange(location: NSNotFound, length: 0)
    private var hasItalicCommentsInLastRange: Bool = false

    public func invalidateCache() {
        isCacheValid = false
        textVersion &+= 1
        lastHighlightedRange = NSRange(location: NSNotFound, length: 0)
        lastHighlightedDarkMode = nil
    }

    // Precompiled regular expressions per Section 3.2
    private static let commentRegex = try! NSRegularExpression(pattern: "<!--[\\s\\S]*?-->")
    private static let tagNameRegex = try! NSRegularExpression(pattern: "<\\/?([a-zA-Z0-9_-]+)")
    private static let attributeRegex = try! NSRegularExpression(pattern: "\\s+([a-zA-Z0-9_-]+)=")
    private static let attributeValueRegex = try! NSRegularExpression(pattern: "\"[^\"]*\"|'[^']*'")
    private static let keywordRegex = try! NSRegularExpression(
        pattern: "\\b(var|let|const|function|return|if|else|for|while|class|import|export|from|style|color|background|display|flex|margin|padding|border|width|height|font|text-align)\\b"
    )
    private static let styleBlockRegex = try! NSRegularExpression(pattern: "<style\\b[^>]*>([\\s\\S]*?)</style>", options: [.caseInsensitive])
    private static let scriptBlockRegex = try! NSRegularExpression(pattern: "<script\\b[^>]*>([\\s\\S]*?)</script>", options: [.caseInsensitive])

    public init(isDarkMode: Bool = false, fontSize: CGFloat = 14, lineSpacing: CGFloat = 5) {
        self.isDarkMode = isDarkMode
        self.fontSize = fontSize
        self.lineSpacing = lineSpacing
    }

    // Colors matching Section 4.1 B
    private var tagColor: NSColor {
        isDarkMode ? NSColor(red: 0.47, green: 0.75, blue: 1.0, alpha: 1.0) : NSColor(red: 0.02, green: 0.31, blue: 0.68, alpha: 1.0)
    }

    private var attrNameColor: NSColor {
        isDarkMode ? NSColor(red: 1.0, green: 0.65, blue: 0.34, alpha: 1.0) : NSColor(red: 0.58, green: 0.22, blue: 0.0, alpha: 1.0)
    }

    private var attrValueColor: NSColor {
        isDarkMode ? NSColor(red: 0.49, green: 0.91, blue: 0.53, alpha: 1.0) : NSColor(red: 0.04, green: 0.48, blue: 0.24, alpha: 1.0)
    }

    private var commentColor: NSColor {
        isDarkMode ? NSColor(red: 0.55, green: 0.58, blue: 0.62, alpha: 1.0) : NSColor(red: 0.43, green: 0.47, blue: 0.51, alpha: 1.0)
    }

    private var keywordColor: NSColor {
        isDarkMode ? NSColor(red: 0.82, green: 0.66, blue: 1.0, alpha: 1.0) : NSColor(red: 0.51, green: 0.31, blue: 0.87, alpha: 1.0)
    }

    private var defaultColor: NSColor {
        isDarkMode ? NSColor(red: 0.96, green: 0.96, blue: 0.97, alpha: 1.0) : NSColor(red: 0.11, green: 0.11, blue: 0.12, alpha: 1.0)
    }

    public func highlight(textStorage: NSTextStorage, in range: NSRange? = nil, resetFont: Bool = false) {
        let string = textStorage.string as NSString
        let fullRange = range ?? NSRange(location: 0, length: string.length)
        guard fullRange.length > 0, fullRange.location + fullRange.length <= string.length else { return }

        ensureBlockCache(for: textStorage.string)

        // Check whether any comments overlap this range before touching .font at all.
        var overlappingComments: [NSRange] = []
        for commentRange in cachedCommentRanges {
            let activeRange = NSIntersectionRange(commentRange, fullRange)
            if activeRange.length > 0 {
                overlappingComments.append(activeRange)
            }
        }

        let needsFontReset = resetFont || hasItalicCommentsInLastRange
        let needsItalicFont = !overlappingComments.isEmpty

        textStorage.beginEditing()
        defer { textStorage.endEditing() }

        // Color-only edits avoid NSLayoutManager glyph/line-fragment invalidation completely!
        // Base .font and .paragraphStyle are already established on setText / applyPreferences.
        textStorage.addAttribute(.foregroundColor, value: defaultColor, range: fullRange)

        if needsFontReset {
            let font = NSFont.monospacedSystemFont(ofSize: fontSize, weight: .regular)
            textStorage.addAttribute(.font, value: font, range: fullRange)
        }

        // 1. Highlight HTML Tag Names: <tag, </tag
        applyRegex(Self.tagNameRegex, to: textStorage, in: fullRange) { matchRange in
            textStorage.addAttribute(.foregroundColor, value: self.tagColor, range: matchRange)
        }

        // 2. Highlight Attributes: attr=
        applyRegex(Self.attributeRegex, to: textStorage, in: fullRange) { matchRange in
            if matchRange.length > 1 {
                let nameRange = NSRange(location: matchRange.location + 1, length: matchRange.length - 2)
                textStorage.addAttribute(.foregroundColor, value: self.attrNameColor, range: nameRange)
            }
        }

        // 3. Highlight Quoted Attribute Values: "..." or '...'
        applyRegex(Self.attributeValueRegex, to: textStorage, in: fullRange) { matchRange in
            textStorage.addAttribute(.foregroundColor, value: self.attrValueColor, range: matchRange)
        }

        // 4. Highlight CSS/JS Keywords only inside <style>...</style> and <script>...</script>
        for blockRange in (cachedStyleRanges + cachedScriptRanges) {
            let activeRange = NSIntersectionRange(blockRange, fullRange)
            guard activeRange.length > 0 else { continue }
            let kwMatches = Self.keywordRegex.matches(in: textStorage.string, range: activeRange)
            for kw in kwMatches {
                textStorage.addAttribute(.foregroundColor, value: self.keywordColor, range: kw.range)
            }
        }

        // 5. Highlight HTML Comments: <!-- ... --> (last to override tags, attributes, keywords)
        if needsItalicFont {
            let font = NSFont.monospacedSystemFont(ofSize: fontSize, weight: .regular)
            let italicFont = NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask)
            for activeRange in overlappingComments {
                textStorage.addAttribute(.foregroundColor, value: self.commentColor, range: activeRange)
                textStorage.addAttribute(.font, value: italicFont, range: activeRange)
            }
        }
        hasItalicCommentsInLastRange = needsItalicFont
    }

    private func ensureBlockCache(for string: String) {
        let len = (string as NSString).length
        guard !isCacheValid || cachedTextLength != len else { return }

        let entireRange = NSRange(location: 0, length: len)

        var styleRanges: [NSRange] = []
        let styleMatches = Self.styleBlockRegex.matches(in: string, range: entireRange)
        for m in styleMatches {
            guard m.numberOfRanges > 1 else { continue }
            let r = m.range(at: 1)
            if r.location != NSNotFound && r.length > 0 {
                styleRanges.append(r)
            }
        }

        var scriptRanges: [NSRange] = []
        let scriptMatches = Self.scriptBlockRegex.matches(in: string, range: entireRange)
        for m in scriptMatches {
            guard m.numberOfRanges > 1 else { continue }
            let r = m.range(at: 1)
            if r.location != NSNotFound && r.length > 0 {
                scriptRanges.append(r)
            }
        }

        var commentRanges: [NSRange] = []
        let commentMatches = Self.commentRegex.matches(in: string, range: entireRange)
        for m in commentMatches {
            if m.range.location != NSNotFound && m.range.length > 0 {
                commentRanges.append(m.range)
            }
        }

        cachedStyleRanges = styleRanges
        cachedScriptRanges = scriptRanges
        cachedCommentRanges = commentRanges
        cachedTextLength = len
        isCacheValid = true
    }

    public func highlightVisibleRange(in textView: NSTextView, scrollView: NSScrollView, resetFont: Bool = false) {
        guard let storage = textView.textStorage,
              let layoutManager = textView.layoutManager,
              let textContainer = textView.textContainer else { return }

        let totalLength = (storage.string as NSString).length
        guard totalLength > 0 else { return }

        let visibleRect = scrollView.contentView.bounds
        // 安全保护：不可见或零宽时仅高亮前 4000 字符，不触发 glyphRange 计算避免全量 layout 卡死
        if visibleRect.width < 100 || visibleRect.height < 40 {
            let fallbackRange = NSRange(location: 0, length: min(totalLength, 4000))
            if !resetFont && isRangeAlreadyHighlighted(fallbackRange) { return }
            highlight(textStorage: storage, in: fallbackRange, resetFont: resetFont)
            recordHighlightedRange(fallbackRange)
            return
        }

        // 当文档总长 <= 8000 字符时直接高亮全文
        if totalLength <= 8000 {
            let allRange = NSRange(location: 0, length: totalLength)
            if !resetFont && isRangeAlreadyHighlighted(allRange) { return }
            highlight(textStorage: storage, in: allRange, resetFont: resetFont)
            recordHighlightedRange(allRange)
            return
        }

        let textOrigin = textView.textContainerOrigin
        let convertedRect = textView.convert(visibleRect, from: scrollView.contentView)
        let containerRect = convertedRect.offsetBy(dx: -textOrigin.x, dy: -textOrigin.y)
        let glyphRange = layoutManager.glyphRange(forBoundingRect: containerRect, in: textContainer)
        let charRange = layoutManager.characterRange(forGlyphRange: glyphRange, actualGlyphRange: nil)

        let baseStart = charRange.location == NSNotFound ? 0 : charRange.location
        let baseLength = charRange.location == NSNotFound ? min(totalLength, 5000) : charRange.length

        // Hysteresis check: skip redundant regex & attribute passes when visible viewport (+ 400-char guard band)
        // is already covered by the last highlighted buffer for the same text version and theme.
        let requiredStart = max(0, baseStart - 400)
        let requiredEnd = min(totalLength, baseStart + baseLength + 400)
        let requiredRange = NSRange(location: requiredStart, length: max(0, requiredEnd - requiredStart))
        if !resetFont && isRangeAlreadyHighlighted(requiredRange) {
            return
        }

        // 上下各扩展 2500 字符缓冲区并对齐行边界
        let buffer = 2500
        let rawStart = max(0, baseStart - buffer)
        let rawEnd = min(totalLength, baseStart + baseLength + buffer)
        guard rawEnd > rawStart else { return }

        let nsString = storage.string as NSString
        let expandedRange = NSRange(location: rawStart, length: rawEnd - rawStart)
        let alignedRange = nsString.lineRange(for: expandedRange)

        highlight(textStorage: storage, in: alignedRange, resetFont: resetFont)
        recordHighlightedRange(alignedRange)
    }

    private func isRangeAlreadyHighlighted(_ range: NSRange) -> Bool {
        guard lastHighlightedTextVersion == textVersion,
              lastHighlightedDarkMode == isDarkMode,
              lastHighlightedRange.location != NSNotFound else {
            return false
        }
        return range.location >= lastHighlightedRange.location &&
               NSMaxRange(range) <= NSMaxRange(lastHighlightedRange)
    }

    private func recordHighlightedRange(_ range: NSRange) {
        lastHighlightedRange = range
        lastHighlightedDarkMode = isDarkMode
        lastHighlightedTextVersion = textVersion
    }

    private func applyRegex(_ regex: NSRegularExpression, to textStorage: NSTextStorage, in range: NSRange, handler: (NSRange) -> Void) {
        let matches = regex.matches(in: textStorage.string, range: range)
        for match in matches {
            handler(match.range)
        }
    }
}
