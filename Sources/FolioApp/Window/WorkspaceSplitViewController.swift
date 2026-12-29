import AppKit
import SwiftUI
import FolioCore

public final class WorkspaceSplitViewController: NSSplitViewController {

    public let sidebarViewModel = SidebarViewModel()
    public let inspectorViewModel = InspectorViewModel()

    public var sidebarHostingController: NSHostingController<SidebarView>!
    public var inspectorHostingController: NSHostingController<InspectorView>!

    public let editorContainer = NSViewController()
    public let statusBar = StatusBarView()

    public private(set) var sidebarItem: NSSplitViewItem!
    public private(set) var editorItem: NSSplitViewItem!
    public private(set) var inspectorItem: NSSplitViewItem!

    public override func viewDidLoad() {
        super.viewDidLoad()
        setupPanels()
    }

    private func setupPanels() {
        splitView.isVertical = true
        splitView.dividerStyle = .thin

        // Left Sidebar
        let sidebarView = SidebarView(viewModel: sidebarViewModel)
        sidebarHostingController = NSHostingController(rootView: sidebarView)
        sidebarItem = NSSplitViewItem(sidebarWithViewController: sidebarHostingController)
        sidebarItem.minimumThickness = 180
        sidebarItem.maximumThickness = 340
        sidebarItem.preferredThicknessFraction = 0.22
        sidebarItem.canCollapse = true
        sidebarItem.isCollapsed = false
        addSplitViewItem(sidebarItem)

        // Center Editor with Status Bar at Bottom
        setupEditorContainer()
        editorItem = NSSplitViewItem(viewController: editorContainer)
        editorItem.minimumThickness = 380
        addSplitViewItem(editorItem)

        // Right Inspector
        let inspectorView = InspectorView(viewModel: inspectorViewModel)
        inspectorHostingController = NSHostingController(rootView: inspectorView)
        inspectorItem = NSSplitViewItem(inspectorWithViewController: inspectorHostingController)
        inspectorItem.minimumThickness = 200
        inspectorItem.maximumThickness = 380
        inspectorItem.preferredThicknessFraction = 0.24
        inspectorItem.canCollapse = true
        inspectorItem.isCollapsed = false
        addSplitViewItem(inspectorItem)
    }

    private func setupEditorContainer() {
        let containerView = NSView()
        containerView.translatesAutoresizingMaskIntoConstraints = false
        editorContainer.view = containerView

        setupBanner()
        setupFindBar()

        statusBar.translatesAutoresizingMaskIntoConstraints = false
        containerView.addSubview(statusBar)
        containerView.addSubview(bannerView)
        containerView.addSubview(findBarView)

        NSLayoutConstraint.activate([
            bannerView.topAnchor.constraint(equalTo: containerView.topAnchor),
            bannerView.leadingAnchor.constraint(equalTo: containerView.leadingAnchor),
            bannerView.trailingAnchor.constraint(equalTo: containerView.trailingAnchor),
            bannerHeightConstraint,

            findBarView.topAnchor.constraint(equalTo: bannerView.bottomAnchor),
            findBarView.leadingAnchor.constraint(equalTo: containerView.leadingAnchor),
            findBarView.trailingAnchor.constraint(equalTo: containerView.trailingAnchor),
            findBarHeightConstraint,

            statusBar.leadingAnchor.constraint(equalTo: containerView.leadingAnchor),
            statusBar.trailingAnchor.constraint(equalTo: containerView.trailingAnchor),
            statusBar.bottomAnchor.constraint(equalTo: containerView.bottomAnchor),
            statusBar.heightAnchor.constraint(equalToConstant: 24)
        ])
    }

    public let findBarView = FindBarView()
    private var findBarHeightConstraint: NSLayoutConstraint!

    private func setupFindBar() {
        findBarView.translatesAutoresizingMaskIntoConstraints = false
        findBarHeightConstraint = findBarView.heightAnchor.constraint(equalToConstant: 0)
        findBarView.isHidden = true
    }

    public func showFindBar() {
        findBarHeightConstraint.constant = 34
        findBarView.isHidden = false
        findBarView.focusSearchField()
    }

    public func hideFindBar() {
        findBarHeightConstraint.constant = 0
        findBarView.isHidden = true
    }

    public let bannerView = NSView()
    private var bannerHeightConstraint: NSLayoutConstraint!
    private var onBannerReload: (() -> Void)?
    private var onBannerIgnore: (() -> Void)?

    private func setupBanner() {
        bannerView.translatesAutoresizingMaskIntoConstraints = false
        bannerView.wantsLayer = true
        bannerView.layer?.backgroundColor = NSColor(red: 1.0, green: 0.62, blue: 0.04, alpha: 0.16).cgColor
        bannerHeightConstraint = bannerView.heightAnchor.constraint(equalToConstant: 0)
        bannerView.isHidden = true

        let icon = NSImageView(image: NSImage(systemSymbolName: "exclamationmark.triangle.fill", accessibilityDescription: "警告")!)
        icon.contentTintColor = NSColor(red: 1.0, green: 0.58, blue: 0.0, alpha: 1.0)
        icon.translatesAutoresizingMaskIntoConstraints = false

        let label = NSTextField(labelWithString: "文件已在外部被修改，是否重新加载？")
        label.font = NSFont.systemFont(ofSize: 12, weight: .medium)
        label.textColor = NSColor.labelColor
        label.translatesAutoresizingMaskIntoConstraints = false

        let reloadBtn = NSButton(title: "重新加载", target: self, action: #selector(bannerReloadClicked))
        reloadBtn.bezelStyle = .rounded
        reloadBtn.controlSize = .small
        reloadBtn.translatesAutoresizingMaskIntoConstraints = false

        let ignoreBtn = NSButton(title: "忽略", target: self, action: #selector(bannerIgnoreClicked))
        ignoreBtn.bezelStyle = .rounded
        ignoreBtn.controlSize = .small
        ignoreBtn.translatesAutoresizingMaskIntoConstraints = false

        let bottomBorder = NSBox()
        bottomBorder.boxType = .separator
        bottomBorder.translatesAutoresizingMaskIntoConstraints = false

        bannerView.addSubview(icon)
        bannerView.addSubview(label)
        bannerView.addSubview(reloadBtn)
        bannerView.addSubview(ignoreBtn)
        bannerView.addSubview(bottomBorder)

        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: bannerView.leadingAnchor, constant: 12),
            icon.centerYAnchor.constraint(equalTo: bannerView.centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 16),
            icon.heightAnchor.constraint(equalToConstant: 16),

            label.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 8),
            label.centerYAnchor.constraint(equalTo: bannerView.centerYAnchor),

            ignoreBtn.trailingAnchor.constraint(equalTo: bannerView.trailingAnchor, constant: -12),
            ignoreBtn.centerYAnchor.constraint(equalTo: bannerView.centerYAnchor),

            reloadBtn.trailingAnchor.constraint(equalTo: ignoreBtn.leadingAnchor, constant: -6),
            reloadBtn.centerYAnchor.constraint(equalTo: bannerView.centerYAnchor),

            bottomBorder.leadingAnchor.constraint(equalTo: bannerView.leadingAnchor),
            bottomBorder.trailingAnchor.constraint(equalTo: bannerView.trailingAnchor),
            bottomBorder.bottomAnchor.constraint(equalTo: bannerView.bottomAnchor),
            bottomBorder.heightAnchor.constraint(equalToConstant: 1)
        ])
    }

    public func showBanner(onReload: @escaping () -> Void, onIgnore: @escaping () -> Void) {
        self.onBannerReload = onReload
        self.onBannerIgnore = onIgnore
        bannerHeightConstraint.constant = 36
        bannerView.isHidden = false
    }

    public func hideBanner() {
        bannerHeightConstraint.constant = 0
        bannerView.isHidden = true
    }

    @objc private func bannerReloadClicked() {
        hideBanner()
        onBannerReload?()
    }

    @objc private func bannerIgnoreClicked() {
        hideBanner()
        onBannerIgnore?()
    }

    /// Sets the active editor view (e.g. WebEditor, SplitEditor, or SourceEditor) in the center pane.
    public func setActiveEditorViewController(_ vc: NSViewController) {
        // Remove existing child view controllers
        for child in editorContainer.children {
            child.view.removeFromSuperview()
            child.removeFromParent()
        }

        editorContainer.addChild(vc)
        vc.view.translatesAutoresizingMaskIntoConstraints = false
        editorContainer.view.addSubview(vc.view, positioned: .below, relativeTo: findBarView)

        NSLayoutConstraint.activate([
            vc.view.topAnchor.constraint(equalTo: findBarView.bottomAnchor),
            vc.view.leadingAnchor.constraint(equalTo: editorContainer.view.leadingAnchor),
            vc.view.trailingAnchor.constraint(equalTo: editorContainer.view.trailingAnchor),
            vc.view.bottomAnchor.constraint(equalTo: statusBar.topAnchor)
        ])
    }

    public func toggleSidebar() {
        sidebarItem.animator().isCollapsed.toggle()
    }

    public func toggleInspector() {
        inspectorItem.animator().isCollapsed.toggle()
    }
}
