import UIKit
import SwiftUI
import AudioToolbox

final class KeyboardViewController: UIInputViewController {
    let model = KeyboardModel()
    private var host: UIHostingController<KeyboardRootView>?
    private var heightConstraint: NSLayoutConstraint?

    override func viewDidLoad() {
        super.viewDidLoad()
        model.controller = self
        let h = UIHostingController(rootView: KeyboardRootView(model: model))
        h.view.backgroundColor = .clear
        h.view.translatesAutoresizingMaskIntoConstraints = false
        if #available(iOS 16.4, *) { h.safeAreaRegions = [] }
        addChild(h)
        view.addSubview(h.view)
        NSLayoutConstraint.activate([
            h.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            h.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            h.view.topAnchor.constraint(equalTo: view.topAnchor),
            h.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        h.didMove(toParent: self)
        host = h

        let hc = view.heightAnchor.constraint(equalToConstant: model.desiredHeight)
        hc.priority = UILayoutPriority(999)
        hc.isActive = true
        heightConstraint = hc

        model.crashGuardCheck()
    }

    func updateHeight() {
        heightConstraint?.constant = model.desiredHeight
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        model.refreshEnvironment()
        model.checkPendingDictation()
        model.scheduleRefresh()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        model.checkPendingDictation()
    }

    override func textDidChange(_ textInput: UITextInput?) {
        super.textDidChange(textInput)
        model.refreshEnvironment()
        model.scheduleRefresh()
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        model.refreshEnvironment()
    }

    func playClick() {
        AudioServicesPlaySystemSound(1104)
    }

    /// Opens the container app. Keyboards can't use extensionContext.open, so walk the
    /// responder chain to the UIApplication object and call open(_:options:completionHandler:).
    @discardableResult
    func openContainer(_ url: URL) -> Bool {
        let sel = NSSelectorFromString("openURL:options:completionHandler:")
        var responder: UIResponder? = self
        while let r = responder {
            if r is UIApplication, r.responds(to: sel) {
                typealias OpenFn = @convention(c) (AnyObject, Selector, NSURL, NSDictionary, AnyObject?) -> Void
                let imp = r.method(for: sel)
                let fn = unsafeBitCast(imp, to: OpenFn.self)
                fn(r, sel, url as NSURL, NSDictionary(), nil)
                return true
            }
            responder = r.next
        }
        extensionContext?.open(url, completionHandler: nil)
        return false
    }
}
