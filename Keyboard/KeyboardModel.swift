import UIKit
import SwiftUI

enum KBPanel: Equatable { case none, issues, assistant, dictation }
enum AssistantTab: Hashable { case rewrite, ai }

/// State the SwiftUI toolbar / panels observe. Typing does NOT touch this
/// (only debounced check results do), so keystrokes never re-render SwiftUI.
final class UIState: ObservableObject {
    @Published var issues: [WritingIssue] = []
    @Published var predictions: [String] = ["I", "The", "Thanks"]
    /// Index in `predictions` holding the correction that will be applied on space.
    @Published var correctionIndex: Int?
    @Published var tone: ToneResult?
    @Published var panel: KBPanel = .none
    @Published var tab: AssistantTab = .rewrite
    @Published var prompt = ""
    @Published var promptFocused = false
    @Published var result: String?
    @Published var resultEngine = ""
    @Published var busy = false
    @Published var errorText: String?
    @Published var lastAction: WriteAction?
    @Published var isDark = false
    @Published var fullAccess = false
    @Published var toast: String?
}

final class DictationState: ObservableObject {
    enum Phase: Equatable { case starting, listening, finishing, error(DictationError) }
    @Published var phase: Phase = .starting
    @Published var transcript = ""
    @Published var level: CGFloat = 0
    @Published var levels: [CGFloat] = Array(repeating: 0.05, count: 28)
    @Published var polish = SharedStore.shared.polishDictation { didSet { SharedStore.shared.polishDictation = polish } }
    @Published var onDevice = false

    func reset() {
        phase = .starting
        transcript = ""
        level = 0
        levels = Array(repeating: 0.05, count: levels.count)
    }

    func push(_ l: CGFloat) {
        level = l
        var a = levels
        a.removeFirst()
        a.append(max(0.05, l))
        levels = a
    }
}

/// Small thread-safe counter used to drop stale background checks.
final class Generation {
    private let lock = NSLock()
    private var value = 0
    func next() -> Int { lock.lock(); defer { lock.unlock() }; value += 1; return value }
    func isCurrent(_ v: Int) -> Bool { lock.lock(); defer { lock.unlock() }; return v == value }
}

final class KeyboardModel: KeyGridDelegate {
    weak var controller: KeyboardViewController?
    weak var grid: KeyGridView?
    let ui = UIState()
    let dict = DictationState()
    let store = SharedStore.shared
    private let mainEngine = GrammarEngine.shared          // main thread (autocorrect)
    private let bgEngine = GrammarEngine()                  // background queue only (checks)
    private let bgQueue = DispatchQueue(label: "writewise.checks", qos: .userInitiated)
    private let gen = Generation()
    private var pendingCheck: DispatchWorkItem?
    private let haptic = UIImpactFeedbackGenerator(style: .light)

    private var shift: ShiftState = .on
    private var page: KBPage = .letters
    private var lastShiftTap: CFTimeInterval = 0
    private var lastSpaceTap: CFTimeInterval = 0
    private var lastAutocorrect: (original: String, corrected: String)?
    private var rejectedCorrections = Set<String>()   // words the user reverted this session
    private var contextSnapshot = ""
    private var dictation: KeyboardDictation?
    private var webCapture: WebAudioCapture?
    private var toastWork: DispatchWorkItem?
    // cached settings (read once per appearance, not per keystroke)
    private var sHaptics = true, sSound = false, sAutocorrect = true, sAutoCap = true, sDoubleSpace = true, sLive = true, sTone = true
    private var sTheme: AppTheme = .light
    private var sBold = true
    /// Correction computed off the main thread for the word being typed (nil fix = leave it).
    private var cachedCorrection: (word: String, fix: String?)?

    private var proxy: UITextDocumentProxy? { controller?.textDocumentProxy }

    // MARK: Lifecycle

    func willAppear() {
        sHaptics = store.haptics
        sSound = store.sound
        sAutocorrect = store.autocorrect
        sAutoCap = store.autoCapitalize
        sDoubleSpace = store.doubleSpacePeriod
        sLive = store.liveChecks
        sTone = store.showTone
        sTheme = store.theme
        sBold = store.boldKeys
        grid?.boldKeys = sBold
        haptic.prepare()
        bgQueue.async { Lexicon.shared.ensureLoaded() }
        if let c = controller { store.recordKeyboardStatus(fullAccess: c.hasFullAccess) }
        refreshEnvironment()
        scheduleCheck(delay: 0.05)
    }

    func refreshEnvironment() {
        guard let c = controller else { return }
        let dark: Bool
        switch sTheme {
        case .light: dark = false
        case .dark: dark = true
        case .system: dark = c.textDocumentProxy.keyboardAppearance == .dark || c.traitCollection.userInterfaceStyle == .dark
        }
        if ui.isDark != dark { ui.isDark = dark }
        if ui.fullAccess != c.hasFullAccess { ui.fullAccess = c.hasFullAccess }
        grid?.apply(theme: KeyTheme(dark: dark))
        var title = "return"
        switch c.textDocumentProxy.returnKeyType ?? .default {
        case .go: title = "go"
        case .google, .search, .yahoo: title = "search"
        case .join: title = "join"
        case .next: title = "next"
        case .route: title = "route"
        case .send: title = "send"
        case .done: title = "done"
        case .continue: title = "continue"
        default: title = "return"
        }
        if ui.promptFocused { title = "write" }
        grid?.configure(showGlobe: c.needsInputModeSwitchKey, returnTitle: title, returnAccent: title != "return")
        updateAutoShift()
    }

    // MARK: Feedback

    func gridFeedback() {
        if sHaptics {
            haptic.impactOccurred(intensity: 0.65)
            haptic.prepare()
        }
        if sSound { UIDevice.current.playInputClick() }
    }

    func showToast(_ t: String, seconds: Double = 2.5) {
        ui.toast = t
        toastWork?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.ui.toast = nil }
        toastWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: w)
    }

    // MARK: Grid delegate (hot path, keep it cheap)

    func gridInsert(_ s: String) {
        if ui.promptFocused {
            ui.prompt += s
            if shift == .on { setShift(.off) }
            return
        }
        guard let p = proxy else { return }
        let isBoundary = s == " " || s == "\n" || (s.count == 1 && ".,!?;:".contains(s))
        if isBoundary && sAutocorrect {
            applyAutocorrectBeforeBoundary(p)
        } else if !isBoundary {
            lastAutocorrect = nil
        }
        p.insertText(s)
        if shift == .on { setShift(.off) }
        if page != .letters {
            // like iOS: 123/#+= go back to letters after space or sentence punctuation
            let prevIsDigit = (p.documentContextBeforeInput?.dropLast().last?.isNumber) ?? false
            if s == " " || s == "'" || s == "!" || s == "?" || s == "\"" || ((s == "." || s == ",") && !prevIsDigit) { setPage(.letters) }
        }
        if isBoundary { updateAutoShift() }
        scheduleCheck()
    }

    func gridReplaceLast(with s: String) {
        if ui.promptFocused {
            if !ui.prompt.isEmpty { ui.prompt.removeLast() }
            ui.prompt += s
            return
        }
        proxy?.deleteBackward()
        proxy?.insertText(s)
        scheduleCheck()
    }

    func gridSpace() {
        let now = CACurrentMediaTime()
        if !ui.promptFocused, sDoubleSpace, now - lastSpaceTap < 0.45, let p = proxy,
           let before = p.documentContextBeforeInput, before.hasSuffix(" "), before.count >= 2,
           let prev = before.dropLast().last, prev.isLetter || prev.isNumber {
            p.deleteBackward()
            p.insertText(". ")
            lastSpaceTap = 0
            lastAutocorrect = nil
            updateAutoShift()
            scheduleCheck()
            return
        }
        lastSpaceTap = now
        gridInsert(" ")
    }

    /// Fields where correcting would be harmful (URLs, emails, passwords, code fields).
    private func autocorrectAllowed(_ p: UITextDocumentProxy) -> Bool {
        if let t = p.autocorrectionType, t == .no { return false }
        if p.isSecureTextEntry == true { return false }
        switch p.keyboardType ?? .default {
        case .URL, .emailAddress, .webSearch, .twitter, .numberPad, .phonePad, .decimalPad, .asciiCapableNumberPad, .namePhonePad: return false
        default: break
        }
        if let ct: UITextContentType = (p.textContentType ?? nil), [UITextContentType.URL, .emailAddress, .username, .password, .oneTimeCode].contains(ct) { return false }
        return true
    }

    /// Correction for the word right before the cursor, applying all the "never touch" rules.
    static func pendingCorrection(engine: GrammarEngine, before: String, rejected: Set<String>) -> (word: String, fix: String)? {
        let word = GrammarEngine.trailingWord(before)
        guard !word.isEmpty, !rejected.contains(word.lowercased()) else { return nil }
        let token = GrammarEngine.trailingToken(before)
        if token != word {
            // "www.site.co", "me@mail", "#tag", "@name", "3pm" -> leave alone
            if token.contains(where: { "@/#.:_\\".contains($0) || $0.isNumber }) { return nil }
        }
        let start = GrammarEngine.isSentenceStart(String(before.dropLast(word.count)))
        guard let fix = engine.autocorrection(for: word, sentenceStart: start), fix != word else { return nil }
        return (word, fix)
    }

    private func applyAutocorrectBeforeBoundary(_ p: UITextDocumentProxy) {
        guard autocorrectAllowed(p), let before = p.documentContextBeforeInput else { lastAutocorrect = nil; return }
        let word = GrammarEngine.trailingWord(before)
        let c: (word: String, fix: String)?
        if let cached = cachedCorrection, cached.word == word {
            // already worked out in the background: no spell-check work on the main thread
            c = cached.fix.map { (word, $0) }
        } else {
            c = KeyboardModel.pendingCorrection(engine: mainEngine, before: before, rejected: rejectedCorrections)
        }
        cachedCorrection = nil
        guard let c = c, !rejectedCorrections.contains(c.word.lowercased()) else {
            lastAutocorrect = nil
            return
        }
        for _ in 0..<c.word.count { p.deleteBackward() }
        p.insertText(c.fix)
        lastAutocorrect = (c.word, c.fix)
        if ui.correctionIndex != nil { ui.correctionIndex = nil }
    }

    func gridDelete() {
        if ui.promptFocused {
            if !ui.prompt.isEmpty { ui.prompt.removeLast() }
            return
        }
        guard let p = proxy else { return }
        if let ac = lastAutocorrect, let before = p.documentContextBeforeInput, let last = before.last,
           last == " " || last == "\n" || ".,!?;:".contains(last), before.dropLast().hasSuffix(ac.corrected) {
            for _ in 0..<(ac.corrected.count + 1) { p.deleteBackward() }
            p.insertText(ac.original)
            rejectedCorrections.insert(ac.original.lowercased())
            lastAutocorrect = nil
            scheduleCheck()
            return
        }
        lastAutocorrect = nil
        p.deleteBackward()
        updateAutoShift()
        scheduleCheck()
    }

    func gridDeleteWord() {
        if ui.promptFocused {
            var s = ui.prompt
            while let l = s.last, l.isWhitespace { s.removeLast() }
            while let l = s.last, !l.isWhitespace { s.removeLast() }
            ui.prompt = s
            return
        }
        guard let p = proxy else { return }
        lastAutocorrect = nil
        let before = p.documentContextBeforeInput ?? ""
        if before.isEmpty { p.deleteBackward(); return }
        var count = 0
        var chars = Array(before)
        while let l = chars.last, l.isWhitespace { chars.removeLast(); count += 1 }
        if let l = chars.last, !(l.isLetter || l.isNumber) {
            count += 1
        } else {
            while let l = chars.last, l.isLetter || l.isNumber || l == "'" || l == "’" { chars.removeLast(); count += 1 }
        }
        for _ in 0..<max(1, count) { p.deleteBackward() }
        updateAutoShift()
        scheduleCheck()
    }

    func gridReturn() {
        if ui.promptFocused {
            let p = ui.prompt.trimmingCharacters(in: .whitespacesAndNewlines)
            setPromptFocused(false)
            if !p.isEmpty { run(.compose) }
            return
        }
        gridInsert("\n")
    }

    func gridShift() {
        let now = CACurrentMediaTime()
        if now - lastShiftTap < 0.32 {
            setShift(.locked)
        } else {
            setShift(shift == .off ? .on : .off)
        }
        lastShiftTap = now
    }

    func gridPageToggle() { setPage(page == .letters ? .numbers : .letters) }
    func gridSymbolsToggle() { setPage(page == .symbols ? .numbers : .symbols) }
    func gridGlobe() { controller?.advanceToNextInputMode() }

    func gridMoveCursor(_ offset: Int) {
        guard !ui.promptFocused else { return }
        proxy?.adjustTextPosition(byCharacterOffset: offset)
        lastAutocorrect = nil
        scheduleCheck()
    }

    private func setShift(_ s: ShiftState) {
        shift = s
        grid?.configure(shift: s)
    }

    private func setPage(_ p: KBPage) {
        page = p
        grid?.configure(page: p)
    }

    func updateAutoShift() {
        guard shift != .locked else { return }
        if ui.promptFocused {
            let pr = ui.prompt
            setShift(pr.isEmpty || pr.hasSuffix(". ") || pr.hasSuffix("? ") || pr.hasSuffix("! ") ? .on : .off)
            return
        }
        guard sAutoCap, let p = proxy else { setShift(.off); return }
        if let a = p.autocapitalizationType, a == UITextAutocapitalizationType.none { setShift(.off); return }
        let before = p.documentContextBeforeInput ?? ""
        if before.isEmpty || before.hasSuffix("\n") { setShift(.on); return }
        if before.hasSuffix(" "), let last = before.trimmingCharacters(in: .whitespaces).last, ".!?".contains(last) {
            setShift(.on)
        } else {
            setShift(.off)
        }
    }

    // MARK: Background checks (debounced 150 ms, stale work dropped)

    func scheduleCheck(delay: Double = 0.15) {
        pendingCheck?.cancel()
        let token = gen.next()
        let w = DispatchWorkItem { [weak self] in self?.runCheck(token) }
        pendingCheck = w
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: w)
    }

    private func runCheck(_ token: Int) {
        guard gen.isCurrent(token), let p = proxy else { return }
        let before = String((p.documentContextBeforeInput ?? "").suffix(800))
        let live = sLive, toneOn = sTone
        let correct = sAutocorrect && autocorrectAllowed(p)
        let rejected = rejectedCorrections
        let engine = bgEngine
        let g = gen
        bgQueue.async { [weak self] in
            guard g.isCurrent(token) else { return }
            let issues = live ? engine.check(before, ignoreTrailingWord: true, endPunctuation: before.hasSuffix("\n")) : []
            guard g.isCurrent(token) else { return }
            var preds = engine.predictions(context: before)
            var corrIndex: Int?
            let partialWord = GrammarEngine.trailingWord(before)
            let found = correct ? KeyboardModel.pendingCorrection(engine: engine, before: before, rejected: rejected) : nil
            if let c = found {
                let others = preds.filter { $0 != c.fix && !$0.hasPrefix("“") }
                preds = ["“\(c.word)”", c.fix] + Array(others.prefix(1))
                corrIndex = 1
            } else {
                // without a correction, don't offer one in the bar either
                preds = preds.filter { !$0.isEmpty }
            }
            while preds.count < 3 { preds.append("") }      // always 3 iOS-style slots
            if preds.count > 3 { preds = Array(preds.prefix(3)) }
            let finalPreds = preds, finalIndex = corrIndex
            let tone = toneOn ? ToneDetector.detect(before) : nil
            DispatchQueue.main.async {
                guard let self = self, g.isCurrent(token) else { return }
                self.contextSnapshot = before
                if self.ui.issues.map(\.id) != issues.map(\.id) {
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.82)) { self.ui.issues = issues }
                }
                if self.ui.predictions != finalPreds { self.ui.predictions = finalPreds }
                if self.ui.correctionIndex != finalIndex { self.ui.correctionIndex = finalIndex }
                self.cachedCorrection = (correct && !partialWord.isEmpty) ? (partialWord, found?.fix) : nil
                if self.ui.tone != tone { self.ui.tone = tone }
            }
        }
    }

    // MARK: Suggestions

    func apply(_ issue: WritingIssue) {
        gridFeedback()
        guard let p = proxy else { return }
        let current = String((p.documentContextBeforeInput ?? "").suffix(800))
        let ns = contextSnapshot as NSString
        guard current == contextSnapshot, NSMaxRange(issue.range) <= ns.length, ns.substring(with: issue.range) == issue.original else {
            scheduleCheck(delay: 0)
            return
        }
        let tail = ns.substring(from: NSMaxRange(issue.range))
        let deleteCount = ns.substring(from: issue.range.location).count
        for _ in 0..<deleteCount { p.deleteBackward() }
        p.insertText(issue.replacement + tail)
        lastAutocorrect = nil
        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { ui.issues.removeAll { $0.id == issue.id } }
        scheduleCheck()
    }

    func fixAllIssues() {
        gridFeedback()
        guard let p = proxy else { return }
        let current = String((p.documentContextBeforeInput ?? "").suffix(800))
        guard current == contextSnapshot else { scheduleCheck(delay: 0); return }
        let fixed = mainEngine.applyAll(ui.issues, to: contextSnapshot)
        replaceTail(old: contextSnapshot, new: fixed)
        withAnimation { ui.issues = [] }
        scheduleCheck()
    }

    func addToDictionary(_ issue: WritingIssue) {
        store.addWord(issue.original)
        withAnimation { ui.issues.removeAll { $0.id == issue.id } }
        showToast("Added “\(issue.original)” to your dictionary")
        scheduleCheck()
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
        gridFeedback()
        guard !raw.isEmpty else { return }
        var w = raw
        var literal = false
        if w.hasPrefix("“") && w.hasSuffix("”") { w = String(w.dropFirst().dropLast()); literal = true }
        if ui.promptFocused {
            let partial = GrammarEngine.trailingWord(ui.prompt)
            ui.prompt = String(ui.prompt.dropLast(partial.count)) + w + " "
            return
        }
        guard let p = proxy else { return }
        let partial = GrammarEngine.trailingWord(p.documentContextBeforeInput ?? "")
        for _ in 0..<partial.count { p.deleteBackward() }
        let isPunct = w.count == 1 && (w.first?.isPunctuation ?? false)
        if isPunct, (p.documentContextBeforeInput ?? "").hasSuffix(" ") { p.deleteBackward() }
        p.insertText(w + " ")
        if literal { store.addWord(w); rejectedCorrections.insert(w.lowercased()) }
        lastAutocorrect = nil
        updateAutoShift()
        scheduleCheck()
    }

    // MARK: Panels

    func setPromptFocused(_ on: Bool) {
        ui.promptFocused = on
        controller?.layoutForState()
        refreshEnvironment()
    }

    func setPanel(_ p: KBPanel) {
        if p != .assistant && ui.promptFocused { ui.promptFocused = false }
        ui.panel = p
        controller?.layoutForState()
        refreshEnvironment()
    }

    func toggleIssues() {
        gridFeedback()
        scheduleCheck(delay: 0)
        setPanel(ui.panel == .issues ? .none : .issues)
    }

    func openAssistant(_ t: AssistantTab) {
        gridFeedback()
        if ui.panel == .assistant && ui.tab == t { setPanel(.none); return }
        if ui.panel == .dictation { cancelDictation() }
        ui.tab = t
        ui.errorText = nil
        setPanel(.assistant)
    }

    func closePanel() {
        if ui.panel == .dictation { cancelDictation(); return }
        setPanel(.none)
        scheduleCheck()
    }

    // MARK: AI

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
        gridFeedback()
        if ui.panel != .assistant { ui.tab = WriteAction.toneSet.contains(action) ? .rewrite : .ai; setPanel(.assistant) }
        ui.lastAction = action
        let text = targetText(for: action).trimmingCharacters(in: .whitespacesAndNewlines)
        if action.needsText && text.isEmpty {
            ui.errorText = action == .reply
                ? "Copy the message you got (or type it), then tap Write a reply."
                : "Type or select some text first."
            return
        }
        if action == .compose && ui.prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            ui.errorText = "Type what you want written in the prompt box."
            setPromptFocused(true)
            return
        }
        ui.busy = true
        ui.errorText = nil
        ui.result = nil
        if ui.promptFocused { setPromptFocused(false) }
        let promptText = ui.prompt
        let allow = controller?.hasFullAccess ?? false
        let state = ui
        Task {
            do {
                let out = try await AIService.run(action, text: text, prompt: promptText, allowNetwork: allow)
                await MainActor.run {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                        state.result = out.text
                        state.resultEngine = out.engine
                        state.busy = false
                    }
                }
            } catch {
                let msg = error.localizedDescription
                await MainActor.run {
                    state.errorText = msg
                    state.busy = false
                }
            }
        }
    }

    func retry() { if let a = ui.lastAction { run(a) } }

    func insertResult() {
        gridFeedback()
        guard let r = ui.result else { return }
        insertSmart(r)
        ui.result = nil
        setPanel(.none)
    }

    func replaceWithResult() {
        gridFeedback()
        guard let r = ui.result, let p = proxy else { return }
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
        ui.result = nil
        setPanel(.none)
        scheduleCheck()
    }

    func insertSmart(_ text: String) {
        guard let p = proxy else { return }
        var s = text
        if let last = (p.documentContextBeforeInput ?? "").last, !last.isWhitespace { s = " " + s }
        p.insertText(s)
        updateAutoShift()
        scheduleCheck()
    }

    // MARK: Voice typing (inside the keyboard)

    func micTapped() {
        gridFeedback()
        if ui.panel == .dictation {
            if case .error = dict.phase { closePanel() } else { finishDictation() }
            return
        }
        startDictation()
    }

    func startDictation() {
        dictation?.cancel()
        dict.reset()
        setPanel(.dictation)
        guard let c = controller else { return }
        store.recordKeyboardStatus(fullAccess: c.hasFullAccess)
        guard c.hasFullAccess else {
            store.keyboardMicLog = "Step 1 Full Access: NO (hasFullAccess = false)"
            dict.phase = .error(.needsFullAccess)
            return
        }
        let cap: WebAudioCapture
        if let existing = webCapture { cap = existing } else { cap = WebAudioCapture(); webCapture = cap }
        let d = KeyboardDictation(capture: cap, host: c.view)
        dictation = d
        let state = dict
        d.onStarted = { onDevice in
            state.onDevice = onDevice
            withAnimation(.easeOut(duration: 0.2)) { state.phase = .listening }
        }
        d.onText = { t in state.transcript = t }
        d.onLevel = { l in state.push(l) }
        d.onError = { [weak self] e in
            state.phase = .error(e)
            self?.dictation = nil
        }
        d.onAutoFinish { [weak self] text in self?.dictationFinished(text) }
        d.start()
    }

    func finishDictation() {
        guard let d = dictation else { closePanel(); return }
        dict.phase = .finishing
        d.stop { [weak self] text in self?.dictationFinished(text) }
    }

    private func dictationFinished(_ text: String) {
        dictation = nil
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !clean.isEmpty {
            insertSmart(dict.polish ? RewriteEngine.polishDictation(clean) : clean)
        }
        setPanel(.none)
    }

    /// Frees the hidden web view (and its memory) when the keyboard goes away.
    func releaseAudio() {
        webCapture?.tearDown()
        webCapture = nil
    }

    func copyDictationDetails(_ e: DictationError) {
        UIPasteboard.general.string = e.message + "\n\n" + e.detail
        showToast("Mic details copied")
    }

    func cancelDictation() {
        dictation?.cancel()
        dictation = nil
        dict.reset()
        setPanel(.none)
    }

    /// Hidden fallback: only offered inside the mic error message.
    func openApp(_ path: String) {
        if let url = URL(string: "writewise://\(path)") { controller?.openContainer(url) }
    }

    func checkPendingDictation() {
        if let t = store.takePendingDictation() {
            insertSmart(t)
            showToast("Inserted text from WriteWise")
        }
    }
}
