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
    /// Slim line above the keys: tool preview + Apply, Undo / Fixed chip, voice error.
    static let stripSlim: CGFloat = 56
    /// Settings and writing issues (opened by long-press / explicitly), still above visible keys.
    static let stripContent: CGFloat = 136

    /// Pure function: how tall the strip between the bar and the keys is. 0 for normal typing.
    static func stripHeight(panel: KBPanel, promptFocused: Bool, undoVisible: Bool, dictationError: Bool) -> CGFloat {
        if promptFocused { return 0 }
        switch panel {
        case .settings, .issues: return stripContent
        case .assistant, .reply, .summary: return stripSlim
        case .dictation: return dictationError ? stripSlim : 0
        case .menu, .none: return 0      // Undo / Fixed show in the bar, so height never jumps
        }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        model.controller = self
        model.grid = grid
        grid.delegate = model
        model.warmUp()                   // word lists, spell engines, regexes: loaded off the main thread now
        // Back from WriteWise Voice while the keyboard stayed alive: pick up the dictated text.
        NotificationCenter.default.addObserver(forName: .NSExtensionHostDidBecomeActive, object: nil, queue: .main) { [weak self] _ in
            self?.model.checkPendingDictation()
        }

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
            overlayHost.view.topAnchor.constraint(equalTo: grid.topAnchor),
            overlayHost.view.bottomAnchor.constraint(equalTo: grid.bottomAnchor),
            overlayHost.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            overlayHost.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            totalHeight,
        ])
        grid.apply(theme: KeyTheme(dark: false))
    }

    /// Only called when panels / prompt / the strip change, never per keystroke.
    /// 1.11.1 startup path: set the constants, no animated superview layout (that ran during
    /// viewWillAppear in 1.11.2 and forced the system keyboard host to lay out before it was ready).
    func layoutForState() {
        guard isViewLoaded, topHeight != nil, totalHeight != nil else { return }
        let ui = model.ui
        var dictErr = false
        if case .error = model.dict.phase { dictErr = true }
        let strip = Self.stripHeight(panel: ui.panel, promptFocused: ui.promptFocused, undoVisible: ui.undoVisible, dictationError: dictErr)
        let top = Self.toolbarHeight + (ui.promptFocused ? Self.promptHeight : 0) + strip
        if topHeight.constant != top {
            topHeight.constant = top
            totalHeight.constant = top + gridHeight
        }
        if let ov = overlayHost?.view, !ov.isHidden { ov.isHidden = true }
    }

    /// Normal 224 / Large 240 / Extra large 260 pt of keys (+ the 54 pt suggestion bar).
    func setGridHeight(_ h: CGFloat) {
        guard isViewLoaded, gridHeightC != nil, h != gridHeight else { return }
        gridHeight = h
        gridHeightC.constant = h
        totalHeight.constant = topHeight.constant + h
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

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        model.willAppear()
        model.checkPendingDictation()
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
