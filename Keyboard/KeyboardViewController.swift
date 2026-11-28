import UIKit
import SwiftUI

final class KeyboardViewController: UIInputViewController {
    let model = KeyboardModel()
    private let grid = KeyGridView()
    private var topHost: UIHostingController<TopBarView>!
    private var overlayHost: UIHostingController<OverlayView>!
    private var topHeight: NSLayoutConstraint!
    private var totalHeight: NSLayoutConstraint!
    private var gridHeightC: NSLayoutConstraint!
    private var emojiView: EmojiKeyboardView?
    /// Key rows height: follows Settings > Key size (Large by default).
    private(set) var gridHeight: CGFloat = KeySize.large.gridHeight

    static let toolbarHeight: CGFloat = 54
    static let promptHeight: CGFloat = 46
    /// Compact undo / Fixed chip.
    static let stripCompact: CGFloat = 52
    /// Menu, previews, voice transcript, settings — above the keys, not a full-screen panel.
    static let stripContent: CGFloat = 136

    static func stripHeight(panel: KBPanel, promptFocused: Bool, undoVisible: Bool) -> CGFloat {
        if promptFocused { return 0 }
        if panel != .none { return stripContent }
        return undoVisible ? stripCompact : 0
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        model.controller = self
        model.grid = grid
        grid.delegate = model
        model.warmUp()                   // word lists, spell engines, regexes: loaded off the main thread now

        topHost = UIHostingController(rootView: TopBarView(model: model, ui: model.ui, dict: model.dict))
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
        gridHeight = SharedStore.shared.keySize.gridHeight
        totalHeight = view.heightAnchor.constraint(equalToConstant: Self.toolbarHeight + gridHeight)
        gridHeightC = grid.heightAnchor.constraint(equalToConstant: gridHeight)
        totalHeight.priority = UILayoutPriority(999)
        NSLayoutConstraint.activate([
            topHost.view.topAnchor.constraint(equalTo: view.topAnchor),
            topHost.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            topHost.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            topHeight,
            grid.topAnchor.constraint(equalTo: topHost.view.bottomAnchor),
            grid.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            grid.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            gridHeightC,
            overlayHost.view.topAnchor.constraint(equalTo: topHost.view.bottomAnchor),
            overlayHost.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            overlayHost.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            overlayHost.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            totalHeight,
        ])
        grid.apply(theme: KeyTheme(dark: false))
    }

    /// Only called when panels / prompt / the action strip change, never per keystroke.
    /// Keys always stay visible: AI, menu, voice and undo live in a modest strip above the grid.
    func layoutForState() {
        let ui = model.ui
        let strip = Self.stripHeight(panel: ui.panel, promptFocused: ui.promptFocused, undoVisible: ui.undoVisible)
        let top = Self.toolbarHeight + (ui.promptFocused ? Self.promptHeight : 0) + strip
        let total = top + gridHeight
        if topHeight.constant != top || totalHeight.constant != total {
            topHeight.constant = top
            totalHeight.constant = total
            UIView.animate(withDuration: 0.22, delay: 0, options: [.curveEaseInOut, .allowUserInteraction, .beginFromCurrentState]) {
                self.view.superview?.layoutIfNeeded()
                self.view.layoutIfNeeded()
            }
        }
        // Never cover the keys with the old full-height overlay.
        if let ov = overlayHost.view, !ov.isHidden {
            ov.isHidden = true
            ov.alpha = 1
        }
    }

    /// Normal 224 / Large 240 / Extra large 260 pt of keys (+ the 54 pt suggestion bar).
    func setGridHeight(_ h: CGFloat) {
        guard isViewLoaded, gridHeightC != nil, h != gridHeight else { return }
        gridHeight = h
        gridHeightC.constant = h
        layoutForState()
        grid.setNeedsLayout()
    }

    /// Emoji panel sits over the letter keys (same frame), under the AI panels.
    func showEmoji(_ on: Bool) {
        if on {
            let v: EmojiKeyboardView
            if let e = emojiView {
                v = e
            } else {
                v = EmojiKeyboardView()
                v.delegate = model
                v.translatesAutoresizingMaskIntoConstraints = false
                view.insertSubview(v, belowSubview: overlayHost.view)
                NSLayoutConstraint.activate([
                    v.topAnchor.constraint(equalTo: grid.topAnchor),
                    v.bottomAnchor.constraint(equalTo: grid.bottomAnchor),
                    v.leadingAnchor.constraint(equalTo: view.leadingAnchor),
                    v.trailingAnchor.constraint(equalTo: view.trailingAnchor),
                ])
                emojiView = v
                view.layoutIfNeeded()
            }
            v.reload(theme: KeyTheme(dark: model.ui.isDark))
            v.isHidden = false
        } else {
            emojiView?.isHidden = true
        }
    }

    override func viewWillTransition(to size: CGSize, with coordinator: UIViewControllerTransitionCoordinator) {
        super.viewWillTransition(to: size, with: coordinator)
        coordinator.animate(alongsideTransition: { _ in self.layoutForState() })
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        model.willAppear()
        model.checkPendingDictation()
        layoutForState()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // iOS's screen-edge gestures hold back touches near the edges (q, a, p, l, shift, delete,
        // bottom row) for a moment; keys must land on touch-down, so don't let them delay touches.
        var v: UIView? = view
        while let cur = v {
            cur.gestureRecognizers?.forEach { $0.delaysTouchesBegan = false }
            v = cur.superview
        }
        view.window?.gestureRecognizers?.forEach { $0.delaysTouchesBegan = false }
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
