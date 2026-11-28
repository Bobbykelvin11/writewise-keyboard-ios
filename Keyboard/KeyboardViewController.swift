import UIKit
import SwiftUI

final class KeyboardViewController: UIInputViewController {
    let model = KeyboardModel()
    private let grid = KeyGridView()
    private var topHost: UIHostingController<TopBarView>!
    private var overlayHost: UIHostingController<OverlayView>!
    private var topHeight: NSLayoutConstraint!
    private var totalHeight: NSLayoutConstraint!

    static let gridHeight: CGFloat = 224   // 4 × 55 pt rows (44 pt keys, 11 pt gaps) + 4 pt
    static let toolbarHeight: CGFloat = 40
    static let promptHeight: CGFloat = 46

    override func viewDidLoad() {
        super.viewDidLoad()
        model.controller = self
        model.grid = grid
        grid.delegate = model

        topHost = UIHostingController(rootView: TopBarView(model: model, ui: model.ui))
        overlayHost = UIHostingController(rootView: OverlayView(model: model, ui: model.ui, dict: model.dict))
        for h in [topHost.view!, overlayHost.view!] {
            h.backgroundColor = .clear
            h.translatesAutoresizingMaskIntoConstraints = false
        }
        if #available(iOS 16.4, *) {
            topHost.safeAreaRegions = []
            overlayHost.safeAreaRegions = []
        }
        grid.translatesAutoresizingMaskIntoConstraints = false

        addChild(topHost)
        view.addSubview(topHost.view)
        topHost.didMove(toParent: self)
        view.addSubview(grid)            // above the toolbar so key pop-ups can overlap it
        addChild(overlayHost)
        view.addSubview(overlayHost.view)
        overlayHost.didMove(toParent: self)
        overlayHost.view.isHidden = true

        topHeight = topHost.view.heightAnchor.constraint(equalToConstant: Self.toolbarHeight)
        totalHeight = view.heightAnchor.constraint(equalToConstant: Self.toolbarHeight + Self.gridHeight)
        totalHeight.priority = UILayoutPriority(999)
        NSLayoutConstraint.activate([
            topHost.view.topAnchor.constraint(equalTo: view.topAnchor),
            topHost.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            topHost.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            topHeight,
            grid.topAnchor.constraint(equalTo: topHost.view.bottomAnchor),
            grid.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            grid.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            grid.heightAnchor.constraint(equalToConstant: Self.gridHeight),
            overlayHost.view.topAnchor.constraint(equalTo: grid.topAnchor),
            overlayHost.view.bottomAnchor.constraint(equalTo: grid.bottomAnchor),
            overlayHost.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            overlayHost.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            totalHeight,
        ])
        grid.apply(theme: KeyTheme(dark: false))
    }

    /// Only called when panels / prompt change, never per keystroke.
    func layoutForState() {
        let ui = model.ui
        let top = Self.toolbarHeight + (ui.promptFocused ? Self.promptHeight : 0)
        if topHeight.constant != top {
            topHeight.constant = top
            totalHeight.constant = top + Self.gridHeight
        }
        let showOverlay = ui.panel != .none && !ui.promptFocused
        guard let ov = overlayHost.view, ov.isHidden == showOverlay else { return }
        if showOverlay {
            ov.alpha = 0
            ov.transform = CGAffineTransform(translationX: 0, y: 14)
            ov.isHidden = false
            UIView.animate(withDuration: 0.38, delay: 0, usingSpringWithDamping: 0.86, initialSpringVelocity: 0.4, options: [.allowUserInteraction]) {
                ov.alpha = 1
                ov.transform = .identity
            }
        } else {
            UIView.animate(withDuration: 0.16, animations: { ov.alpha = 0 }) { _ in
                ov.isHidden = true
                ov.alpha = 1
            }
        }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        model.willAppear()
        model.checkPendingDictation()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        if model.ui.panel == .dictation { model.cancelDictation() }
        model.releaseAudio()
        model.saveLatencyStats()
    }

    override func textDidChange(_ textInput: UITextInput?) {
        super.textDidChange(textInput)
        model.hostTextChanged()          // ignores the echo of our own keystrokes
    }

    override func selectionDidChange(_ textInput: UITextInput?) {
        super.selectionDidChange(textInput)
        model.hostTextChanged()
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        model.refreshEnvironment()
    }

    /// Opens the container app (only used by the hidden fallback in the mic error message).
    @discardableResult
    func openContainer(_ url: URL) -> Bool {
        let sel = NSSelectorFromString("openURL:options:completionHandler:")
        var responder: UIResponder? = self
        while let r = responder {
            if r is UIApplication, r.responds(to: sel) {
                typealias OpenFn = @convention(c) (AnyObject, Selector, NSURL, NSDictionary, AnyObject?) -> Void
                let fn = unsafeBitCast(r.method(for: sel), to: OpenFn.self)
                fn(r, sel, url as NSURL, NSDictionary(), nil)
                return true
            }
            responder = r.next
        }
        extensionContext?.open(url, completionHandler: nil)
        return false
    }
}
