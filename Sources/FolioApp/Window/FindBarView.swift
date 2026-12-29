import AppKit

public final class FindBarView: NSView, NSSearchFieldDelegate {

    public var onQueryChanged: ((String) -> Void)?
    public var onFindNext: (() -> Void)?
    public var onFindPrevious: (() -> Void)?
    public var onClose: (() -> Void)?

    public let searchField = NSSearchField()
    public let countLabel = NSTextField(labelWithString: "")
    public let previousButton = NSButton()
    public let nextButton = NSButton()
    public let closeButton = NSButton()

    public var query: String {
        return searchField.stringValue
    }

    public override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setupUI()
    }

    public required init?(coder: NSCoder) {
        super.init(coder: coder)
        setupUI()
    }

    public override var wantsUpdateLayer: Bool {
        return true
    }

    public override func updateLayer() {
        layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
    }

    private func setupUI() {
        wantsLayer = true

        // Search Field
        searchField.translatesAutoresizingMaskIntoConstraints = false
        searchField.controlSize = .small
        searchField.placeholderString = "在页面中查找..."
        searchField.sendsSearchStringImmediately = true
        searchField.sendsWholeSearchString = false
        searchField.delegate = self
        searchField.target = self
        searchField.action = #selector(searchFieldAction(_:))
        addSubview(searchField)

        // Match count label
        countLabel.translatesAutoresizingMaskIntoConstraints = false
        countLabel.font = NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)
        countLabel.textColor = NSColor.secondaryLabelColor
        countLabel.alignment = .right
        addSubview(countLabel)

        // Previous button
        previousButton.translatesAutoresizingMaskIntoConstraints = false
        previousButton.bezelStyle = .recessed
        previousButton.isBordered = false
        previousButton.image = NSImage(systemSymbolName: "chevron.up", accessibilityDescription: "上一处")
        previousButton.toolTip = "上一处 (⇧⌘G)"
        previousButton.target = self
        previousButton.action = #selector(previousButtonClicked(_:))
        addSubview(previousButton)

        // Next button
        nextButton.translatesAutoresizingMaskIntoConstraints = false
        nextButton.bezelStyle = .recessed
        nextButton.isBordered = false
        nextButton.image = NSImage(systemSymbolName: "chevron.down", accessibilityDescription: "下一处")
        nextButton.toolTip = "下一处 (⌘G)"
        nextButton.target = self
        nextButton.action = #selector(nextButtonClicked(_:))
        addSubview(nextButton)

        // Close button
        closeButton.translatesAutoresizingMaskIntoConstraints = false
        closeButton.bezelStyle = .recessed
        closeButton.isBordered = false
        closeButton.image = NSImage(systemSymbolName: "xmark", accessibilityDescription: "关闭")
        closeButton.toolTip = "关闭 (Esc)"
        closeButton.target = self
        closeButton.action = #selector(closeButtonClicked(_:))
        addSubview(closeButton)

        // Bottom 1px separator
        let bottomBorder = NSBox()
        bottomBorder.boxType = .separator
        bottomBorder.translatesAutoresizingMaskIntoConstraints = false
        addSubview(bottomBorder)

        NSLayoutConstraint.activate([
            searchField.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            searchField.centerYAnchor.constraint(equalTo: centerYAnchor),
            searchField.widthAnchor.constraint(greaterThanOrEqualToConstant: 220),

            countLabel.leadingAnchor.constraint(equalTo: searchField.trailingAnchor, constant: 8),
            countLabel.centerYAnchor.constraint(equalTo: centerYAnchor),
            countLabel.widthAnchor.constraint(greaterThanOrEqualToConstant: 54),

            previousButton.leadingAnchor.constraint(equalTo: countLabel.trailingAnchor, constant: 8),
            previousButton.centerYAnchor.constraint(equalTo: centerYAnchor),
            previousButton.widthAnchor.constraint(equalToConstant: 22),
            previousButton.heightAnchor.constraint(equalToConstant: 22),

            nextButton.leadingAnchor.constraint(equalTo: previousButton.trailingAnchor, constant: 2),
            nextButton.centerYAnchor.constraint(equalTo: centerYAnchor),
            nextButton.widthAnchor.constraint(equalToConstant: 22),
            nextButton.heightAnchor.constraint(equalToConstant: 22),

            closeButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            closeButton.centerYAnchor.constraint(equalTo: centerYAnchor),
            closeButton.widthAnchor.constraint(equalToConstant: 22),
            closeButton.heightAnchor.constraint(equalToConstant: 22),

            bottomBorder.leadingAnchor.constraint(equalTo: leadingAnchor),
            bottomBorder.trailingAnchor.constraint(equalTo: trailingAnchor),
            bottomBorder.bottomAnchor.constraint(equalTo: bottomAnchor),
            bottomBorder.heightAnchor.constraint(equalToConstant: 1)
        ])
    }

    @objc private func searchFieldAction(_ sender: Any?) {
        onQueryChanged?(searchField.stringValue)
    }

    @objc private func previousButtonClicked(_ sender: Any?) {
        onFindPrevious?()
    }

    @objc private func nextButtonClicked(_ sender: Any?) {
        onFindNext?()
    }

    @objc private func closeButtonClicked(_ sender: Any?) {
        onClose?()
    }

    // MARK: - NSSearchFieldDelegate / NSControlTextEditingDelegate

    public func controlTextDidChange(_ obj: Notification) {
        guard let field = obj.object as? NSSearchField, field == searchField else { return }
        onQueryChanged?(field.stringValue)
    }

    public func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            if NSEvent.modifierFlags.contains(.shift) {
                onFindPrevious?()
            } else {
                onFindNext?()
            }
            return true
        } else if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            onClose?()
            return true
        }
        return false
    }

    // MARK: - Public API

    public func focusSearchField() {
        if let win = window {
            win.makeFirstResponder(searchField)
        }
        searchField.selectText(nil)
    }

    public func updateMatchCount(current: Int, total: Int) {
        if query.isEmpty {
            countLabel.stringValue = ""
        } else if total == 0 {
            countLabel.stringValue = "无匹配"
        } else {
            countLabel.stringValue = "\(current) / \(total)"
        }
    }
}
