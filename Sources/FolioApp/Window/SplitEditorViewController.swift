import AppKit
import FolioCore

public final class SplitEditorViewController: NSViewController, NSSplitViewDelegate {

    public let splitView = NSSplitView()
    public let sourceVC: SourceEditorViewController
    public let webEditorVC: WebEditorViewController
    public unowned var document: HTMLDocument

    public init(document: HTMLDocument, webEditorVC: WebEditorViewController, sourceVC: SourceEditorViewController) {
        self.document = document
        self.webEditorVC = webEditorVC
        self.sourceVC = sourceVC
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    public override func loadView() {
        splitView.isVertical = true
        splitView.dividerStyle = .thin
        splitView.delegate = self
        splitView.translatesAutoresizingMaskIntoConstraints = false

        addChild(sourceVC)
        splitView.addSubview(sourceVC.view)

        addChild(webEditorVC)
        splitView.addSubview(webEditorVC.view)

        self.view = splitView
    }

    public override func viewDidLoad() {
        super.viewDidLoad()
    }

    public override func viewDidAppear() {
        super.viewDidAppear()
        remountSubviews()
    }

    public func remountSubviews() {
        if sourceVC.view.superview != splitView {
            sourceVC.view.removeFromSuperview()
            splitView.addSubview(sourceVC.view)
        }
        if webEditorVC.view.superview != splitView {
            webEditorVC.view.removeFromSuperview()
            splitView.addSubview(webEditorVC.view)
        }
        if splitView.bounds.width > 100 {
            splitView.setPosition(splitView.bounds.width * 0.5, ofDividerAt: 0)
        }
    }
}
