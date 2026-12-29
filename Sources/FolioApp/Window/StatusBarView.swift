import AppKit

public final class StatusBarView: NSView {

    private let breadcrumbLabel = NSTextField(labelWithString: "body")
    private let wordCountLabel = NSTextField(labelWithString: "0 字")
    private let zoomLabel = NSTextField(labelWithString: "100%")

    public var onZoomIn: (() -> Void)?
    public var onZoomOut: (() -> Void)?
    public var onZoomReset: (() -> Void)?

    public override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setupViews()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setupViews()
    }

    private func setupViews() {
        wantsLayer = true
        layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor

        breadcrumbLabel.font = NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)
        breadcrumbLabel.textColor = NSColor.secondaryLabelColor
        breadcrumbLabel.lineBreakMode = .byTruncatingTail

        wordCountLabel.font = NSFont.systemFont(ofSize: 11, weight: .regular)
        wordCountLabel.textColor = NSColor.secondaryLabelColor
        wordCountLabel.alignment = .center

        zoomLabel.font = NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)
        zoomLabel.textColor = NSColor.secondaryLabelColor
        zoomLabel.alignment = .right

        let stack = NSStackView(views: [breadcrumbLabel, wordCountLabel, zoomLabel])
        stack.orientation = .horizontal
        stack.distribution = .fillProportionally
        stack.spacing = 16
        stack.translatesAutoresizingMaskIntoConstraints = false

        addSubview(stack)

        // Top border separator line
        let border = NSBox()
        border.boxType = .separator
        border.translatesAutoresizingMaskIntoConstraints = false
        addSubview(border)

        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 24),

            border.topAnchor.constraint(equalTo: topAnchor),
            border.leadingAnchor.constraint(equalTo: leadingAnchor),
            border.trailingAnchor.constraint(equalTo: trailingAnchor),
            border.heightAnchor.constraint(equalToConstant: 1),

            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
    }

    public func update(breadcrumb: [String], wordCount: Int, zoomLevel: Double) {
        if !breadcrumb.isEmpty {
            breadcrumbLabel.stringValue = breadcrumb.joined(separator: " > ")
        }
        if wordCount >= 0 {
            wordCountLabel.stringValue = "\(wordCount) 字"
        }
        if zoomLevel > 0 {
            zoomLabel.stringValue = "\(Int(zoomLevel * 100))%"
        }
    }
}
