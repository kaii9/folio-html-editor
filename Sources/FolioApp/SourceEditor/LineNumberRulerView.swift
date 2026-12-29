import AppKit
import FolioCore

public final class LineNumberRulerView: NSRulerView {

    private var lineNumberAttributes: [NSAttributedString.Key: Any] = [:]
    private var cachedLineIndex: SourceLineIndex?
    private var cachedUTF16Length: Int = -1

    public init(textView: NSTextView) {
        super.init(scrollView: textView.enclosingScrollView!, orientation: .verticalRuler)
        self.clientView = textView
        self.ruleThickness = 44
        self.clipsToBounds = true
        updateFontAttributes()
    }

    public func invalidateLineCache() {
        cachedLineIndex = nil
        cachedUTF16Length = -1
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
        let textString = textView.string
        let utf16Length = (textString as NSString).length
        let textOrigin = textView.textContainerOrigin

        // Handle empty document without forcing layoutManager.numberOfGlyphs
        if utf16Length == 0 {
            let yPos = textOrigin.y - visibleRect.origin.y + 1
            let drawRect = NSRect(x: 4, y: yPos, width: self.ruleThickness - 12, height: 18)
            ("1" as NSString).draw(in: drawRect, withAttributes: self.lineNumberAttributes)
            return
        }

        let lineIndex: SourceLineIndex
        if let existing = cachedLineIndex, cachedUTF16Length == utf16Length {
            lineIndex = existing
        } else {
            let rebuilt = SourceLineIndex(text: textString)
            cachedLineIndex = rebuilt
            cachedUTF16Length = utf16Length
            lineIndex = rebuilt
        }

        let containerRect = visibleRect.offsetBy(dx: -textOrigin.x, dy: -textOrigin.y)
        let visibleGlyphRange = layoutManager.glyphRange(forBoundingRect: containerRect, in: textContainer)
        let visibleCharRange = layoutManager.characterRange(forGlyphRange: visibleGlyphRange, actualGlyphRange: nil)
        guard visibleCharRange.location != NSNotFound else { return }

        let indexRange = lineIndex.lineIndexRange(for: visibleCharRange)

        for lineIdx in indexRange {
            let charStart = lineIndex.lineStarts[lineIdx]
            if charStart < utf16Length {
                let charGlyphRange = layoutManager.glyphRange(
                    forCharacterRange: NSRange(location: charStart, length: 1),
                    actualCharacterRange: nil
                )
                guard charGlyphRange.location != NSNotFound else { continue }
                let lineRect = layoutManager.lineFragmentRect(forGlyphAt: charGlyphRange.location, effectiveRange: nil)
                let yPos = lineRect.origin.y + textOrigin.y - visibleRect.origin.y
                let labelString = "\(lineIdx + 1)" as NSString
                let drawRect = NSRect(x: 4, y: yPos + 1, width: self.ruleThickness - 12, height: lineRect.height)
                labelString.draw(in: drawRect, withAttributes: self.lineNumberAttributes)
            } else if layoutManager.extraLineFragmentRect.height > 0 {
                let extraRect = layoutManager.extraLineFragmentRect
                let yPos = extraRect.origin.y + textOrigin.y - visibleRect.origin.y
                let labelString = "\(lineIdx + 1)" as NSString
                let drawRect = NSRect(x: 4, y: yPos + 1, width: self.ruleThickness - 12, height: extraRect.height)
                labelString.draw(in: drawRect, withAttributes: self.lineNumberAttributes)
            }
        }

        // Handle trailing empty line when the viewport extends to the very end of the document
        if NSMaxRange(visibleCharRange) >= utf16Length,
           let lastStart = lineIndex.lineStarts.last,
           lastStart == utf16Length,
           indexRange.upperBound < lineIndex.lineStarts.count - 1,
           layoutManager.extraLineFragmentRect.height > 0 {
            let extraRect = layoutManager.extraLineFragmentRect
            let yPos = extraRect.origin.y + textOrigin.y - visibleRect.origin.y
            let labelString = "\(lineIndex.lineStarts.count)" as NSString
            let drawRect = NSRect(x: 4, y: yPos + 1, width: self.ruleThickness - 12, height: extraRect.height)
            labelString.draw(in: drawRect, withAttributes: self.lineNumberAttributes)
        }
    }
}
