import AppKit
import FolioCore

public final class FolioSourceTextView: NSTextView {

    public var onCommandClickOffset: ((Int) -> Void)?
    public var onContextLocatePreview: ((Int) -> Void)?

    private var contextClickOffset: Int?

    public override init(frame frameRect: NSRect, textContainer container: NSTextContainer?) {
        super.init(frame: frameRect, textContainer: container)
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
    }

    public override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.command) && event.clickCount == 1 {
            let pt = convert(event.locationInWindow, from: nil)
            let idx = characterIndexForInsertion(at: pt)
            onCommandClickOffset?(idx)
            return
        }
        super.mouseDown(with: event)
    }

    public override func menu(for event: NSEvent) -> NSMenu? {
        let baseMenu = super.menu(for: event) ?? NSMenu()
        let pt = convert(event.locationInWindow, from: nil)
        let clickIdx = characterIndexForInsertion(at: pt)
        let selectedRange = selectedRange()
        let effectiveOffset: Int
        if selectedRange.length > 0 && selectedRange.location <= clickIdx && clickIdx < selectedRange.location + selectedRange.length {
            effectiveOffset = selectedRange.location
        } else {
            effectiveOffset = clickIdx
        }
        self.contextClickOffset = effectiveOffset

        let item = NSMenuItem(title: FolioL10n.text("在预览中定位", "Locate in Preview"), action: #selector(locateInPreviewAction(_:)), keyEquivalent: "")
        item.target = self

        baseMenu.insertItem(item, at: 0)
        baseMenu.insertItem(NSMenuItem.separator(), at: 1)
        return baseMenu
    }

    @objc private func locateInPreviewAction(_ sender: Any?) {
        let offset = contextClickOffset ?? selectedRange().location
        onContextLocatePreview?(offset)
    }
}

public final class SourceEditorViewController: NSViewController, NSTextViewDelegate {

    public let scrollView: NSScrollView
    public let textView: NSTextView
    private let sourceTextView: FolioSourceTextView
    private var rulerView: LineNumberRulerView!
    public let syntaxHighlighter = HTMLSyntaxHighlighter()

    private var debounceTimer: Timer?
    private var scrollThrottleTimer: Timer?
    private var pendingHighlightWorkItem: DispatchWorkItem?
    public var onTextDidChange: ((String) -> Void)?
    public var onStatsChanged: ((Int, Int) -> Void)?
    public var onLocateInPreview: ((SourceElementHint) -> Void)?

    private var pendingText: String?
    private var lastLayoutWidth: CGFloat = 0
    public private(set) var hasUserEditedSinceLastSync: Bool = false
    public private(set) var cachedCharCount: Int = 0

    public override init(nibName nibNameOrNil: NSNib.Name?, bundle nibBundleOrNil: Bundle?) {
        let sv = NSScrollView(frame: NSRect(x: 0, y: 0, width: 600, height: 600))
        let textStorage = NSTextStorage()
        let layoutManager = NSLayoutManager()
        layoutManager.allowsNonContiguousLayout = true
        textStorage.addLayoutManager(layoutManager)
        let textContainer = NSTextContainer(containerSize: NSSize(width: 572, height: CGFloat.greatestFiniteMagnitude))
        textContainer.widthTracksTextView = true
        layoutManager.addTextContainer(textContainer)
        let tv = FolioSourceTextView(frame: NSRect(x: 0, y: 0, width: 600, height: 600), textContainer: textContainer)
        sv.documentView = tv
        self.scrollView = sv
        self.sourceTextView = tv
        self.textView = tv
        super.init(nibName: nibNameOrNil, bundle: nibBundleOrNil)
        setupSourceTextViewCallbacks()
    }

    public convenience init() {
        self.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        let sv = NSScrollView(frame: NSRect(x: 0, y: 0, width: 600, height: 600))
        let textStorage = NSTextStorage()
        let layoutManager = NSLayoutManager()
        layoutManager.allowsNonContiguousLayout = true
        textStorage.addLayoutManager(layoutManager)
        let textContainer = NSTextContainer(containerSize: NSSize(width: 572, height: CGFloat.greatestFiniteMagnitude))
        textContainer.widthTracksTextView = true
        layoutManager.addTextContainer(textContainer)
        let tv = FolioSourceTextView(frame: NSRect(x: 0, y: 0, width: 600, height: 600), textContainer: textContainer)
        sv.documentView = tv
        self.scrollView = sv
        self.sourceTextView = tv
        self.textView = tv
        super.init(coder: coder)
        setupSourceTextViewCallbacks()
    }

    private func setupSourceTextViewCallbacks() {
        sourceTextView.onCommandClickOffset = { [weak self] offset in
            self?.handleLocateInPreview(at: offset)
        }
        sourceTextView.onContextLocatePreview = { [weak self] offset in
            self?.handleLocateInPreview(at: offset)
        }
    }

    private func handleLocateInPreview(at offset: Int) {
        guard let hint = SourceLocator.extractElementHint(in: textView.string, atUTF16Offset: offset) else {
            return
        }
        textView.showFindIndicator(for: hint.sourceRange)
        onLocateInPreview?(hint)
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
        scrollThrottleTimer?.invalidate()
        debounceTimer?.invalidate()
        pendingHighlightWorkItem?.cancel()
    }

    public override func loadView() {
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 600, height: 600))
        container.clipsToBounds = true

        let wrap = AppPreferences.shared.autoWrapLines
        scrollView.frame = container.bounds
        scrollView.autoresizingMask = [.width, .height]
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = !wrap
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.automaticallyAdjustsContentInsets = false

        // Configure TextView
        textView.frame = NSRect(x: 0, y: 0, width: 600, height: 600)
        textView.minSize = NSSize(width: 0, height: 0)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = !wrap
        textView.autoresizingMask = wrap ? [.width] : [.width, .height]
        textView.textContainer?.containerSize = NSSize(width: wrap ? 572 : CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.textContainer?.widthTracksTextView = wrap
        textView.textContainerInset = NSSize(width: 14, height: 14)
        textView.drawsBackground = true
        textView.backgroundColor = NSColor.textBackgroundColor

        let fontSize = AppPreferences.shared.sourceFontSize
        syntaxHighlighter.fontSize = fontSize
        syntaxHighlighter.lineSpacing = 5

        let font = NSFont.monospacedSystemFont(ofSize: fontSize, weight: .regular)
        textView.font = font

        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.lineSpacing = 5
        textView.defaultParagraphStyle = paragraphStyle
        textView.typingAttributes = [
            .font: font,
            .paragraphStyle: paragraphStyle,
            .foregroundColor: NSColor.textColor
        ]

        textView.allowsUndo = true
        textView.usesFindBar = true
        textView.delegate = self

        // Section 6: CRITICAL - Disable all smart replacements to prevent HTML attribute corruption
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isAutomaticDataDetectionEnabled = false
        textView.isAutomaticLinkDetectionEnabled = false

        scrollView.documentView = textView

        _ = textView.layoutManager

        // Configure Line Number Ruler
        rulerView = LineNumberRulerView(textView: textView)
        scrollView.verticalRulerView = rulerView
        scrollView.hasVerticalRuler = true
        scrollView.rulersVisible = true

        // Listen for scroll bounds changes to perform throttled visible-range rehighlighting
        scrollView.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(contentViewBoundsDidChange(_:)),
            name: NSView.boundsDidChangeNotification,
            object: scrollView.contentView
        )

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(preferencesDidChange(_:)),
            name: .folioPreferencesDidChange,
            object: nil
        )

        container.addSubview(scrollView)

        self.view = container
    }

    public override func viewDidLoad() {
        super.viewDidLoad()
        if let pending = pendingText {
            pendingText = nil
            setText(pending, preserveScroll: false)
        }
        updateThemeColors()
    }

    public override func viewDidLayout() {
        super.viewDidLayout()
        syncTextViewWidthIfNeeded()
    }

    public func forceRefreshLayout() {
        guard isViewLoaded else { return }
        view.layoutSubtreeIfNeeded()
        syncTextViewWidthIfNeeded(force: true)
        textView.needsDisplay = true
        rulerView?.needsDisplay = true
    }

    private func visibleTextAreaWidth() -> CGFloat {
        let rulerW: CGFloat = scrollView.rulersVisible ? (rulerView?.ruleThickness ?? 44) : 0
        let insets = scrollView.contentView.contentInsets
        let clipWidth = scrollView.contentView.bounds.width
        return clipWidth - max(insets.left, rulerW) - insets.right
    }

    private func syncTextViewWidthIfNeeded(force: Bool = false) {
        guard isViewLoaded else { return }
        let visibleWidth = visibleTextAreaWidth()
        // 严禁在 visibleWidth < 120 时把 textView 压窄（直接跳过，避免 0 宽逐字折行死锁！）
        guard visibleWidth >= 120 else { return }

        let widthChanged = abs(visibleWidth - lastLayoutWidth) >= 2 || (AppPreferences.shared.autoWrapLines && abs(textView.frame.size.width - visibleWidth) >= 2)

        if widthChanged {
            lastLayoutWidth = visibleWidth
            let wrap = AppPreferences.shared.autoWrapLines
            scrollView.hasHorizontalScroller = !wrap
            textView.minSize = NSSize(width: visibleWidth, height: scrollView.contentSize.height)
            if wrap {
                textView.frame.size.width = visibleWidth
                let targetContainerWidth = max(visibleWidth - 28, 120)
                if let tc = textView.textContainer, abs(tc.containerSize.width - targetContainerWidth) >= 1 {
                    tc.containerSize = NSSize(
                        width: targetContainerWidth,
                        height: CGFloat.greatestFiniteMagnitude
                    )
                }
            }
            textView.needsDisplay = true
            rulerView?.needsDisplay = true
            scheduleVisibleRehighlight()
        } else if force {
            textView.needsDisplay = true
            rulerView?.needsDisplay = true
        }
    }

    private func scheduleVisibleRehighlight() {
        pendingHighlightWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            self.pendingHighlightWorkItem = nil
            self.rehighlightVisible()
            self.rulerView?.needsDisplay = true
        }
        pendingHighlightWorkItem = item
        DispatchQueue.main.async(execute: item)
    }

    @objc private func contentViewBoundsDidChange(_ notification: Notification) {
        rulerView?.needsDisplay = true
        if scrollThrottleTimer == nil {
            scrollThrottleTimer = Timer.scheduledTimer(withTimeInterval: 0.016, repeats: false) { [weak self] _ in
                guard let self = self else { return }
                self.scrollThrottleTimer = nil
                self.rehighlightVisible()
            }
        }
    }

    @objc private func preferencesDidChange(_ notification: Notification) {
        applyPreferences()
    }

    private func applyPreferences() {
        guard isViewLoaded else { return }
        let fontSize = AppPreferences.shared.sourceFontSize
        syntaxHighlighter.fontSize = fontSize

        let font = NSFont.monospacedSystemFont(ofSize: fontSize, weight: .regular)
        textView.font = font

        let paragraphStyle = NSMutableParagraphStyle()
        paragraphStyle.lineSpacing = 5
        textView.defaultParagraphStyle = paragraphStyle
        textView.typingAttributes = [
            .font: font,
            .paragraphStyle: paragraphStyle,
            .foregroundColor: NSColor.textColor
        ]

        let wrap = AppPreferences.shared.autoWrapLines
        scrollView.hasHorizontalScroller = !wrap
        textView.isHorizontallyResizable = !wrap
        textView.autoresizingMask = wrap ? [.width] : [.width, .height]
        textView.textContainer?.widthTracksTextView = wrap

        let visibleWidth = visibleTextAreaWidth()
        textView.textContainer?.containerSize = NSSize(
            width: wrap ? (visibleWidth >= 120 ? max(visibleWidth - 28, 120) : 572) : CGFloat.greatestFiniteMagnitude,
            height: CGFloat.greatestFiniteMagnitude
        )

        if let storage = textView.textStorage, storage.length > 0 {
            storage.beginEditing()
            storage.addAttribute(.font, value: font, range: NSRange(location: 0, length: storage.length))
            storage.addAttribute(.paragraphStyle, value: paragraphStyle, range: NSRange(location: 0, length: storage.length))
            storage.endEditing()
        }

        syntaxHighlighter.invalidateCache()
        syncTextViewWidthIfNeeded(force: true)
        rehighlightVisible()
        rulerView?.needsDisplay = true
    }

    public func setText(_ text: String, preserveScroll: Bool = true) {
        guard isViewLoaded else {
            pendingText = text
            cachedCharCount = text.count
            hasUserEditedSinceLastSync = false
            return
        }

        guard textView.string != text else {
            hasUserEditedSinceLastSync = false
            return
        }

        syncTextViewWidthIfNeeded()

        syntaxHighlighter.invalidateCache()
        let savedOrigin = scrollView.contentView.bounds.origin
        textView.string = text
        rulerView?.invalidateLineCache()
        hasUserEditedSinceLastSync = false

        // 首次加载全文时批量设好基础等宽字体与默认颜色属性
        if let storage = textView.textStorage, storage.length > 0 {
            let font = NSFont.monospacedSystemFont(ofSize: syntaxHighlighter.fontSize, weight: .regular)
            let paragraphStyle = NSMutableParagraphStyle()
            paragraphStyle.lineSpacing = syntaxHighlighter.lineSpacing
            let isDark = view.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            let defaultColor = isDark ? NSColor(red: 0.96, green: 0.96, blue: 0.97, alpha: 1.0) : NSColor(red: 0.11, green: 0.11, blue: 0.12, alpha: 1.0)

            storage.beginEditing()
            storage.addAttributes([
                .font: font,
                .paragraphStyle: paragraphStyle,
                .foregroundColor: defaultColor
            ], range: NSRange(location: 0, length: storage.length))
            storage.endEditing()
        }

        rehighlightVisible()
        rulerView?.needsDisplay = true
        updateStats()

        if preserveScroll {
            scrollView.contentView.scroll(to: savedOrigin)
            scrollView.reflectScrolledClipView(scrollView.contentView)
        }
    }

    public func textDidChange(_ notification: Notification) {
        syntaxHighlighter.invalidateCache()
        rulerView?.invalidateLineCache()
        hasUserEditedSinceLastSync = true
        rehighlightVisible(resetFont: true)
        rulerView?.needsDisplay = true
        updateStats()

        debounceTimer?.invalidate()
        debounceTimer = Timer.scheduledTimer(withTimeInterval: 0.18, repeats: false) { [weak self] _ in
            guard let self = self else { return }
            self.onTextDidChange?(self.textView.string)
        }
    }

    public func markSynced() {
        hasUserEditedSinceLastSync = false
    }

    public func rehighlightVisible(resetFont: Bool = false) {
        guard textView.textStorage != nil else { return }
        guard view.window != nil, visibleTextAreaWidth() >= 120 else { return }
        syntaxHighlighter.isDarkMode = view.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        syntaxHighlighter.highlightVisibleRange(in: textView, scrollView: scrollView, resetFont: resetFont)
    }

    public func rehighlight() {
        rehighlightVisible()
    }

    private func updateStats() {
        let charCount = textView.textStorage?.length ?? 0
        cachedCharCount = charCount
        onStatsChanged?(0, charCount)
    }

    private func updateThemeColors() {
        let isDark = view.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        textView.backgroundColor = isDark ? NSColor(red: 0.11, green: 0.11, blue: 0.12, alpha: 1.0) : NSColor.textBackgroundColor
        textView.textColor = isDark ? NSColor(red: 0.96, green: 0.96, blue: 0.97, alpha: 1.0) : NSColor.textColor
        rehighlightVisible()
    }

    public func formatHTML() {
        let formatted = HTMLFormatter.format(textView.string)
        setText(formatted, preserveScroll: true)
        onTextDidChange?(formatted)
    }

    @objc private func formatHTMLAction(_ sender: Any?) {
        formatHTML()
    }

    // MARK: - Key Commands & Coding Ergonomics (Tab, Shift-Tab, Toggle Comment)

    public func textView(_ textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.insertTab(_:)) {
            let selectedRange = textView.selectedRange()
            let selectedString = (textView.string as NSString).substring(with: selectedRange)
            if selectedString.contains("\n") {
                // 跨多行选区：执行批量缩进
                let result = SourceLocator.indentLines(in: textView.string, selectedRange: selectedRange, unindent: false)
                applyFullTextChange(newText: result.newText, newSelection: result.newSelection)
                return true
            } else {
                // 单光标 / 单行选区：直接插入 2 空格
                textView.insertText("  ", replacementRange: selectedRange)
                return true
            }
        } else if commandSelector == #selector(NSResponder.insertBacktab(_:)) {
            // 反缩进（Shift-Tab）
            let selectedRange = textView.selectedRange()
            let result = SourceLocator.indentLines(in: textView.string, selectedRange: selectedRange, unindent: true)
            applyFullTextChange(newText: result.newText, newSelection: result.newSelection)
            return true
        }
        return false
    }

    public func toggleComment() {
        let selectedRange = textView.selectedRange()
        let result = SourceLocator.toggleHTMLComment(in: textView.string, selectedRange: selectedRange)
        applyFullTextChange(newText: result.newText, newSelection: result.newSelection)
    }

    @objc public func toggleCommentAction(_ sender: Any?) {
        toggleComment()
    }

    private func applyFullTextChange(newText: String, newSelection: NSRange) {
        guard newText != textView.string else {
            textView.setSelectedRange(newSelection)
            return
        }

        let fullRange = NSRange(location: 0, length: (textView.string as NSString).length)
        if textView.shouldChangeText(in: fullRange, replacementString: newText) {
            textView.textStorage?.replaceCharacters(in: fullRange, with: newText)
            textView.didChangeText()
            textView.setSelectedRange(newSelection)
        }
    }

    // MARK: - Split View Click-to-Source Navigation

    public func scrollToElement(
        tag: String,
        elementID: String? = nil,
        classes: [String] = [],
        href: String? = nil,
        textSnippet: String? = nil,
        outerHTMLSnippet: String? = nil,
        selectRange: Bool = false
    ) {
        guard let range = SourceLocator.findRange(
            in: textView.string,
            tag: tag,
            elementID: elementID,
            classes: classes,
            href: href,
            textSnippet: textSnippet,
            outerHTMLSnippet: outerHTMLSnippet
        ) else { return }

        if let lm = textView.layoutManager, let tc = textView.textContainer {
            let glyphRange = lm.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
            let glyphRect = lm.boundingRect(forGlyphRange: glyphRange, in: tc)
            let targetY = max(0, glyphRect.midY + textView.textContainerOrigin.y - scrollView.contentView.bounds.height * 0.4)
            scrollView.contentView.scroll(to: NSPoint(x: -scrollView.contentView.contentInsets.left, y: targetY))
            scrollView.reflectScrolledClipView(scrollView.contentView)
        }
        textView.scrollRangeToVisible(range)

        rehighlightVisible()
        rulerView?.needsDisplay = true

        if selectRange {
            textView.setSelectedRange(range)
        }

        textView.showFindIndicator(for: range)
    }
}
