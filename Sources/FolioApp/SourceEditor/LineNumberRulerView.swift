import AppKit

public final class LineNumberRulerView: NSRulerView {

    private var lineNumberAttributes: [NSAttributedString.Key: Any] = [:]

    public init(textView: NSTextView) {
        super.init(scrollView: textView.enclosingScrollView!, orientation: .verticalRuler)
        self.clientView = textView
        self.ruleThickness = 44
        self.clipsToBounds = true
        updateFontAttributes()
    }

    required init(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func updateFontAttributes() {
        let font = NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)
        let color = NSColor(red: 0.56, green: 0.56, blue: 0.58, alpha: 1.0)
        let style = NSMutableParagraphStyle()
        style.alignment = .right

        lineNumberAttributes = [
            .font: font,
            .foregroundColor: color,
            .paragraphStyle: style
        ]
    }

    public override func drawHashMarksAndLabels(in rect: NSRect) {
        let clipRect = bounds.intersection(rect)
        guard !clipRect.isEmpty else { return }

        guard let textView = clientView as? NSTextView,
              let layoutManager = textView.layoutManager,
              let textContainer = textView.textContainer else {
            return
        }

        let isDark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let bgColor = isDark ? NSColor(red: 0.14, green: 0.14, blue: 0.15, alpha: 1.0) : NSColor(red: 0.97, green: 0.97, blue: 0.98, alpha: 1.0)
        bgColor.setFill()
        clipRect.fill()

        // Right separator border
        let borderColor = isDark ? NSColor(red: 0.22, green: 0.22, blue: 0.24, alpha: 1.0) : NSColor(red: 0.90, green: 0.90, blue: 0.92, alpha: 1.0)
        borderColor.setStroke()
        let path = NSBezierPath()
        path.move(to: NSPoint(x: bounds.maxX - 0.5, y: bounds.minY))
        path.line(to: NSPoint(x: bounds.maxX - 0.5, y: bounds.maxY))
        path.stroke()

        let visibleRect = scrollView?.contentView.bounds ?? .zero
        let text = textView.string as NSString
        let numberOfGlyphs = layoutManager.numberOfGlyphs

        // Handle empty document
        if numberOfGlyphs == 0 || text.length == 0 {
            let yPos = textView.textContainerOrigin.y - visibleRect.origin.y + 1
            let drawRect = NSRect(x: 4, y: yPos, width: self.ruleThickness - 12, height: 18)
            ("1" as NSString).draw(in: drawRect, withAttributes: self.lineNumberAttributes)
            return
        }

        let visibleGlyphRange = layoutManager.glyphRange(forBoundingRect: visibleRect, in: textContainer)
        let visibleCharRange = layoutManager.characterRange(forGlyphRange: visibleGlyphRange, actualGlyphRange: nil)

        var lineNumber = 1

        // Count lines up to visible range start
        text.enumerateSubstrings(in: NSRange(location: 0, length: visibleCharRange.location), options: [.byLines, .substringNotRequired]) { _, _, _, _ in
            lineNumber += 1
        }

        // Enumerate visible lines
        text.enumerateSubstrings(in: visibleCharRange, options: [.byLines, .substringNotRequired]) { _, lineRange, _, _ in
            let glyphRange = layoutManager.glyphRange(forCharacterRange: lineRange, actualCharacterRange: nil)
            guard glyphRange.location != NSNotFound, glyphRange.location < numberOfGlyphs else { return }
            let lineRect = layoutManager.lineFragmentRect(forGlyphAt: glyphRange.location, effectiveRange: nil)

            // Convert coordinate to ruler
            let textOrigin = textView.textContainerOrigin
            let yPos = lineRect.origin.y + textOrigin.y - visibleRect.origin.y

            let labelString = "\(lineNumber)" as NSString
            let drawRect = NSRect(x: 4, y: yPos + 1, width: self.ruleThickness - 12, height: lineRect.height)
            labelString.draw(in: drawRect, withAttributes: self.lineNumberAttributes)

            lineNumber += 1
        }

        // If document ends with a newline, render line number for the trailing empty line
        if (text as String).hasSuffix("\n") && layoutManager.extraLineFragmentRect.height > 0 {
            let extraRect = layoutManager.extraLineFragmentRect
            let textOrigin = textView.textContainerOrigin
            let yPos = extraRect.origin.y + textOrigin.y - visibleRect.origin.y
            let labelString = "\(lineNumber)" as NSString
            let drawRect = NSRect(x: 4, y: yPos + 1, width: self.ruleThickness - 12, height: extraRect.height)
            labelString.draw(in: drawRect, withAttributes: self.lineNumberAttributes)
        }
    }
}
