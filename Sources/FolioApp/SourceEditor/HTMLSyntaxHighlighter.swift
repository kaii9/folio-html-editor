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

    public func invalidateCache() {
        isCacheValid = false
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

    public func highlight(textStorage: NSTextStorage, in range: NSRange? = nil) {
        let string = textStorage.string as NSString
        let fullRange = range ?? NSRange(location: 0, length: string.length)
        guard fullRange.length > 0, fullRange.location + fullRange.length <= string.length else { return }

        textStorage.beginEditing()
        defer { textStorage.endEditing() }

        textStorage.removeAttribute(.foregroundColor, range: fullRange)

        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.lineSpacing = lineSpacing

        let font = NSFont.monospacedSystemFont(ofSize: fontSize, weight: .regular)
        let italicFont = NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask)

        textStorage.addAttributes([
            .foregroundColor: defaultColor,
            .font: font,
            .paragraphStyle: paragraphStyle
        ], range: fullRange)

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

        ensureBlockCache(for: textStorage.string)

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
        for commentRange in cachedCommentRanges {
            let activeRange = NSIntersectionRange(commentRange, fullRange)
            guard activeRange.length > 0 else { continue }
            textStorage.addAttribute(.foregroundColor, value: self.commentColor, range: activeRange)
            textStorage.addAttribute(.font, value: italicFont, range: activeRange)
        }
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

    public func highlightVisibleRange(in textView: NSTextView, scrollView: NSScrollView) {
        guard let storage = textView.textStorage,
              let layoutManager = textView.layoutManager,
              let textContainer = textView.textContainer else { return }

        let totalLength = (storage.string as NSString).length
        guard totalLength > 0 else { return }

        // 安全保护：不可见或零宽时仅高亮前 4000 字符，不触发 glyphRange 计算避免全量 layout 卡死
        let visibleRect = scrollView.contentView.bounds
        if visibleRect.width < 100 || visibleRect.height < 40 {
            highlight(textStorage: storage, in: NSRange(location: 0, length: min(totalLength, 4000)))
            return
        }

        // 当文档总长 <= 8000 字符时直接高亮全文
        if totalLength <= 8000 {
            highlight(textStorage: storage, in: NSRange(location: 0, length: totalLength))
            return
        }
        let containerRect = textView.convert(visibleRect, from: scrollView.contentView)
        let glyphRange = layoutManager.glyphRange(forBoundingRect: containerRect, in: textContainer)
        let charRange = layoutManager.characterRange(forGlyphRange: glyphRange, actualGlyphRange: nil)

        let baseStart = charRange.location == NSNotFound ? 0 : charRange.location
        let baseLength = charRange.location == NSNotFound ? min(totalLength, 5000) : charRange.length

        // 上下各扩展 2500 字符缓冲区并对齐行边界
        let buffer = 2500
        let rawStart = max(0, baseStart - buffer)
        let rawEnd = min(totalLength, baseStart + baseLength + buffer)
        guard rawEnd > rawStart else { return }

        let nsString = storage.string as NSString
        let expandedRange = NSRange(location: rawStart, length: rawEnd - rawStart)
        let alignedRange = nsString.lineRange(for: expandedRange)

        highlight(textStorage: storage, in: alignedRange)
    }

    private func applyRegex(_ regex: NSRegularExpression, to textStorage: NSTextStorage, in range: NSRange, handler: (NSRange) -> Void) {
        let matches = regex.matches(in: textStorage.string, range: range)
        for match in matches {
            handler(match.range)
        }
    }
}
