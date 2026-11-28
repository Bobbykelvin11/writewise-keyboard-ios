import UIKit
import SwiftUI

enum KBPage { case letters, numbers, symbols }
enum ShiftState { case off, on, locked }
enum KBPanel { case none, issues, assistant }
enum AssistantTab: Hashable { case rewrite, ai }

final class KeyboardModel: ObservableObject {
    weak var controller: KeyboardViewController?
    let store = SharedStore.shared
    let engine = GrammarEngine.shared

    @Published var page: KBPage = .letters
    @Published var shift: ShiftState = .on
    @Published var issues: [WritingIssue] = []
    @Published var predictions: [String] = []
    @Published var panel: KBPanel = .none { didSet { controller?.updateHeight() } }
    @Published var tab: AssistantTab = .rewrite
    @Published var prompt = ""
    @Published var promptFocused = false { didSet { controller?.updateHeight(); updateAutoShift() } }
    @Published var result: String?
    @Published var resultEngine = ""
    @Published var busy = false
    @Published var errorText: String?
    @Published var lastAction: WriteAction?
    @Published var isDark = false
    @Published var returnLabel = "return"
    @Published var showGlobe = true
    @Published var fullAccess = false
    @Published var listening = false
    @Published var liveTranscript = ""
    @Published var toast: String?
    @Published var pasteChip = false

    private var lastShiftTap = Date.distantPast
    private var lastSpaceTap = Date.distantPast
    private var refreshWork: DispatchWorkItem?
    private var lastAutocorrect: (original: String, corrected: String)?
    private var contextSnapshot = ""
    private var dictation: KeyboardDictation?
    private var toastWork: DispatchWorkItem?

    var desiredHeight: CGFloat {
        (panel == .assistant && promptFocused) ? 322 : 272
    }

    private var proxy: UITextDocumentProxy? { controller?.textDocumentProxy }

    // MARK: Environment

    func refreshEnvironment() {
        guard let c = controller else { return }
        fullAccess = c.hasFullAccess
        showGlobe = c.needsInputModeSwitchKey
        isDark = c.textDocumentProxy.keyboardAppearance == .dark || c.traitCollection.userInterfaceStyle == .dark
        switch c.textDocumentProxy.returnKeyType ?? .default {
        case .go: returnLabel = "go"
        case .google, .search, .yahoo: returnLabel = "search"
        case .join: returnLabel = "join"
        case .next: returnLabel = "next"
        case .route: returnLabel = "route"
        case .send: returnLabel = "send"
        case .done: returnLabel = "done"
        case .continue: returnLabel = "continue"
        default: returnLabel = "return"
        }
        updateAutoShift()
    }

    func crashGuardCheck() {
        if store.micAttemptInProgress {
            store.micAttemptInProgress = false
            store.micCrashed = true
        }
    }

    func feedback() {
        if store.haptics { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
        if store.sound { controller?.playClick() }
    }

    func showToast(_ t: String, seconds: Double = 2.5) {
        toast = t
        toastWork?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.toast = nil }
        toastWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: w)
    }

    // MARK: Typing

    func type(_ s: String) {
        if promptFocused {
            prompt += s
            if shift == .on { shift = .off }
            updateAutoShift()
            return
        }
        guard let p = proxy else { return }
        let isBoundary = s == " " || s == "\n" || ".,!?;:".contains(s)
        if isBoundary && store.autocorrect {
            applyAutocorrectBeforeBoundary()
        } else if !isBoundary {
            lastAutocorrect = nil
        }
        p.insertText(s)
        if shift == .on { shift = .off }
        if page != .letters && (s == " " || s == "'") { page = .letters }
        updateAutoShift()
        scheduleRefresh()
    }

    func tapKey(_ s: String) {
        feedback()
        type(s)
    }

    func space() {
        feedback()
        let now = Date()
        if !promptFocused, store.doubleSpacePeriod, now.timeIntervalSince(lastSpaceTap) < 0.45,
           let p = proxy, let before = p.documentContextBeforeInput, before.hasSuffix(" "), before.count >= 2,
           let prev = before.dropLast().last, prev.isLetter || prev.isNumber {
            p.deleteBackward()
            p.insertText(". ")
            lastSpaceTap = .distantPast
            lastAutocorrect = nil
            updateAutoShift()
            scheduleRefresh()
            return
        }
        lastSpaceTap = now
        type(" ")
    }

    private func applyAutocorrectBeforeBoundary() {
        guard let p = proxy, let before = p.documentContextBeforeInput else { return }
        let word = GrammarEngine.trailingWord(before)
        guard !word.isEmpty else { return }
        if let fix = engine.autocorrection(for: word), fix != word {
            for _ in 0..<word.count { p.deleteBackward() }
            p.insertText(fix)
            lastAutocorrect = (word, fix)
        } else {
            lastAutocorrect = nil
        }
    }

    func backspace() {
        if promptFocused {
            if !prompt.isEmpty { prompt.removeLast() }
            updateAutoShift()
            return
        }
        guard let p = proxy else { return }
        if let ac = lastAutocorrect, let before = p.documentContextBeforeInput, let last = before.last,
           last == " " || last == "\n" || ".,!?;:".contains(last), before.dropLast().hasSuffix(ac.corrected) {
            for _ in 0..<(ac.corrected.count + 1) { p.deleteBackward() }
            p.insertText(ac.original)
            lastAutocorrect = nil
            scheduleRefresh()
            return
        }
        lastAutocorrect = nil
        p.deleteBackward()
        updateAutoShift()
        scheduleRefresh()
    }

    func tapShift() {
        feedback()
        let now = Date()
        if now.timeIntervalSince(lastShiftTap) < 0.35 {
            shift = .locked
        } else {
            shift = shift == .off ? .on : .off
        }
        lastShiftTap = now
    }

    func togglePage() {
        feedback()
        page = page == .letters ? .numbers : .letters
    }

    func toggleSymbols() {
        feedback()
        page = page == .symbols ? .numbers : .symbols
    }

    func returnKey() {
        feedback()
        if promptFocused {
            let p = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
            promptFocused = false
            if !p.isEmpty { run(.compose) }
            return
        }
        type("\n")
    }

    func nextKeyboard() {
        controller?.advanceToNextInputMode()
    }

    func updateAutoShift() {
        guard shift != .locked else { return }
        if promptFocused {
            shift = prompt.isEmpty || prompt.hasSuffix(". ") || prompt.hasSuffix("? ") || prompt.hasSuffix("! ") ? .on : .off
            return
        }
        guard store.autoCapitalize, let p = proxy else { shift = .off; return }
        if let a = p.autocapitalizationType, a == UITextAutocapitalizationType.none { shift = .off; return }
        let before = p.documentContextBeforeInput ?? ""
        if before.isEmpty || before.hasSuffix("\n") { shift = .on; return }
        let trimmed = before.trimmingCharacters(in: .whitespaces)
        if before.hasSuffix(" "), let last = trimmed.last, ".!?".contains(last) { shift = .on } else { shift = .off }
    }

    // MARK: Checking

    func scheduleRefresh() {
        refreshWork?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.refresh() }
        refreshWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18, execute: w)
    }

    func refresh() {
        guard let p = proxy else { return }
        let before = String((p.documentContextBeforeInput ?? "").suffix(800))
        contextSnapshot = before
        if store.liveChecks {
            issues = engine.check(before, ignoreTrailingWord: true, endPunctuation: before.hasSuffix("\n"))
        } else {
            issues = []
        }
        predictions = engine.predictions(context: before)
        if issues.isEmpty && panel == .issues { /* keep panel open to show "all good" */ }
        updateAutoShift()
    }

    func apply(_ issue: WritingIssue) {
        feedback()
        guard let p = proxy else { return }
        let current = String((p.documentContextBeforeInput ?? "").suffix(800))
        let ns = contextSnapshot as NSString
        guard current == contextSnapshot, NSMaxRange(issue.range) <= ns.length, ns.substring(with: issue.range) == issue.original else {
            refresh()
            return
        }
        let tail = ns.substring(from: NSMaxRange(issue.range))
        let deleteCount = ns.substring(from: issue.range.location).count
        for _ in 0..<deleteCount { p.deleteBackward() }
        p.insertText(issue.replacement + tail)
        lastAutocorrect = nil
        scheduleRefresh()
    }

    func fixAllIssues() {
        feedback()
        guard proxy != nil else { return }
        let fixed = engine.applyAll(issues, to: contextSnapshot)
        replaceTail(old: contextSnapshot, new: fixed)
        scheduleRefresh()
    }

    private func replaceTail(old: String, new: String) {
        guard let p = proxy else { return }
        let o = Array(old), n = Array(new)
        var i = 0
        while i < o.count && i < n.count && o[i] == n[i] { i += 1 }
        for _ in 0..<(o.count - i) { p.deleteBackward() }
        if i < n.count { p.insertText(String(n[i...])) }
    }

    func choosePrediction(_ raw: String) {
        feedback()
        var w = raw
        if w.hasPrefix("“") && w.hasSuffix("”") { w = String(w.dropFirst().dropLast()) }
        if promptFocused {
            let partial = GrammarEngine.trailingWord(prompt)
            prompt = String(prompt.dropLast(partial.count)) + w + " "
            return
        }
        guard let p = proxy else { return }
        let partial = GrammarEngine.trailingWord(p.documentContextBeforeInput ?? "")
        for _ in 0..<partial.count { p.deleteBackward() }
        let isPunct = w.count == 1 && (w.first?.isPunctuation ?? false)
        if isPunct, (p.documentContextBeforeInput ?? "").hasSuffix(" ") { p.deleteBackward() }
        p.insertText(w + " ")
        lastAutocorrect = nil
        updateAutoShift()
        scheduleRefresh()
    }

    func learnTrailingWord() {
        guard let p = proxy else { return }
        let w = GrammarEngine.trailingWord((p.documentContextBeforeInput ?? "").trimmingCharacters(in: .whitespaces))
        guard !w.isEmpty else { return }
        store.addWord(w)
        showToast("Added “\(w)” to your dictionary")
        scheduleRefresh()
    }

    // MARK: Panels / AI

    func toggleIssues() {
        feedback()
        refresh()
        panel = panel == .issues ? .none : .issues
        promptFocused = false
    }

    func openAssistant(_ t: AssistantTab) {
        feedback()
        if panel == .assistant && tab == t {
            closePanel()
            return
        }
        tab = t
        errorText = nil
        panel = .assistant
    }

    func closePanel() {
        promptFocused = false
        panel = .none
        scheduleRefresh()
    }

    func targetText(for action: WriteAction) -> String {
        guard let p = proxy else { return "" }
        if let sel = p.selectedText, !sel.isEmpty { return sel }
        let all = (p.documentContextBeforeInput ?? "") + (p.documentContextAfterInput ?? "")
        if action == .reply && all.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           controller?.hasFullAccess == true, UIPasteboard.general.hasStrings {
            return UIPasteboard.general.string ?? ""
        }
        return all
    }

    func run(_ action: WriteAction) {
        feedback()
        lastAction = action
        let text = targetText(for: action).trimmingCharacters(in: .whitespacesAndNewlines)
        if action.needsText && text.isEmpty {
            errorText = action == .reply
                ? "Copy the message you got (or type it), then tap Write a reply."
                : "Type or select some text first."
            return
        }
        if action == .compose && prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            errorText = "Type what you want written in the prompt box."
            promptFocused = true
            return
        }
        busy = true
        errorText = nil
        result = nil
        promptFocused = false
        let promptText = prompt
        let allow = controller?.hasFullAccess ?? false
        Task { [weak self] in
            do {
                let out = try await AIService.run(action, text: text, prompt: promptText, allowNetwork: allow)
                await MainActor.run {
                    self?.result = out.text
                    self?.resultEngine = out.engine
                    self?.busy = false
                }
            } catch {
                let msg = error.localizedDescription
                await MainActor.run {
                    self?.errorText = msg
                    self?.busy = false
                }
            }
        }
    }

    func retry() {
        if let a = lastAction { run(a) }
    }

    func insertResult() {
        feedback()
        guard let r = result, let p = proxy else { return }
        var s = r
        if let last = (p.documentContextBeforeInput ?? "").last, !last.isWhitespace { s = " " + s }
        p.insertText(s)
        result = nil
        closePanel()
    }

    func replaceWithResult() {
        feedback()
        guard let r = result, let p = proxy else { return }
        if let sel = p.selectedText, !sel.isEmpty {
            p.insertText(r)
        } else {
            let before = p.documentContextBeforeInput ?? ""
            let after = p.documentContextAfterInput ?? ""
            let total = before.count + after.count
            if !after.isEmpty { p.adjustTextPosition(byCharacterOffset: after.count) }
            for _ in 0..<total { p.deleteBackward() }
            p.insertText(r)
        }
        result = nil
        closePanel()
    }

    // MARK: Voice

    func micTapped() {
        feedback()
        if listening {
            dictation?.stop()
            return
        }
        let full = controller?.hasFullAccess ?? false
        if full && store.inKeyboardMic && !store.micCrashed {
            let d = KeyboardDictation()
            dictation = d
            liveTranscript = ""
            listening = true
            d.onPartial = { [weak self] t in self?.liveTranscript = t }
            d.onFinish = { [weak self] t in
                guard let self = self else { return }
                self.listening = false
                self.dictation = nil
                let clean = t.trimmingCharacters(in: .whitespacesAndNewlines)
                if clean.isEmpty {
                    self.showToast("Didn't hear anything. Opening WriteWise to dictate…")
                    self.openAppForDictation()
                } else {
                    self.insertSmart(clean)
                }
            }
            d.onFail = { [weak self] _ in
                guard let self = self else { return }
                self.listening = false
                self.dictation = nil
                self.openAppForDictation()
            }
            d.start()
        } else {
            openAppForDictation()
        }
    }

    func openAppForDictation() {
        store.awaitingDictationAt = Date()
        if let url = URL(string: "writewise://dictate") { controller?.openContainer(url) }
        showToast("Opening WriteWise… if nothing happens, open the app and tap Dictate.", seconds: 4)
        if !store.isShared { pasteChip = true }
    }

    func insertSmart(_ text: String) {
        guard let p = proxy else { return }
        var s = text
        if let last = (p.documentContextBeforeInput ?? "").last, !last.isWhitespace { s = " " + s }
        p.insertText(s)
        scheduleRefresh()
    }

    func checkPendingDictation() {
        if let t = store.takePendingDictation() {
            insertSmart(t)
            store.awaitingDictationAt = nil
            pasteChip = false
            showToast("Dictation inserted")
            return
        }
        if let since = store.awaitingDictationAt, Date().timeIntervalSince(since) < 900, !store.isShared {
            pasteChip = true
        }
    }

    func pasteDictation() {
        feedback()
        pasteChip = false
        store.awaitingDictationAt = nil
        guard controller?.hasFullAccess == true else {
            showToast("Long-press the text box and tap Paste (or turn on Full Access).", seconds: 4)
            return
        }
        if let s = UIPasteboard.general.string, !s.isEmpty { insertSmart(s) } else { showToast("Clipboard is empty") }
    }
}
