import UIKit
import SwiftUI

enum KBPanel: Equatable { case none, issues, assistant, dictation, reply, settings }
enum PromptTarget: Equatable { case ai, reply }

struct ReplyCard: Identifiable, Equatable {
    let id: String
    let title: String
    let icon: String
    var text: String
}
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
    // AI Reply
    @Published var replies: [ReplyCard] = []
    @Published var replyBusy = false
    @Published var replyEngine = ""
    @Published var replySource = ""
    @Published var replyFrom = ""
    @Published var replyError: String?
    @Published var replyStyles: [String] = ReplyCore.defaultSelection
    @Published var replyInstruction = ""
    @Published var convoCount = 0
    @Published var promptTarget: PromptTarget = .ai
    @Published var emojiOpen = false
    /// Word just corrected while typing (flashes green in the suggestion bar).
    @Published var flashWord: String?
    // in-keyboard settings (a free Apple ID can't share settings with the app)
    @Published var keySize: KeySize = .large
    @Published var upperLabels = true
    @Published var boldKeys = true
    @Published var emojiSuggestions = true
    @Published var autocorrectOn = true
    @Published var theme: AppTheme = .light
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

final class KeyboardModel: KeyGridDelegate, EmojiPanelDelegate {
    weak var controller: KeyboardViewController?
    weak var grid: KeyGridView?
    let ui = UIState()
    let dict = DictationState()
    let store = SharedStore.shared
    private let mainEngine = GrammarEngine.shared          // main thread (autocorrect)
    private let bgEngine = GrammarEngine()                  // background queue only (checks)
    private let bgQueue = DispatchQueue(label: "writewise.checks", qos: .userInitiated)
    /// Suggestion bar / grammar checks: latest-wins, coalesced, computed on bgQueue (no main-thread hop).
    private lazy var checks = Coalescer(work: bgQueue, deliver: .main, delay: 0.05)
    private var warmed = false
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
    private var sTheme: AppTheme = .system
    private var sBold = true
    private var sUpper = true
    private var sEmojiPred = true
    private var sKeySize: KeySize = .large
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
        sUpper = store.uppercaseLabels
        sEmojiPred = store.emojiPredictions
        sKeySize = store.keySize
        applyLook()
        ui.replyStyles = store.replyStyleIDs
        ui.convoCount = store.conversation.count
        haptic.prepare()
        store.reloadPersonalWords()                            // the app may have edited the list
        warmUp()
        if let c = controller { store.recordKeyboardStatus(fullAccess: c.hasFullAccess) }
        syncContext()
        refreshEnvironment()
        scheduleCheck(delay: 0.05)
    }

    /// Loads the word lists and pages in every engine on its own queue before the first key,
    /// so nothing is lazily loaded while you type. Results/behaviour are unchanged.
    func warmUp() {
        guard !warmed else { return }
        warmed = true
        let b = bgEngine, f = fixEngine
        bgQueue.async {
            Lexicon.shared.ensureLoaded()
            _ = Bigrams.shared.next("thank")
            _ = b.check("i has went to the store . ", ignoreTrailingWord: true)
            _ = b.predictions(context: "thank ")
        }
        fixQueue.async { _ = f.autocorrection(for: "teh", sentenceStart: false) }
        liveQueue.async {
            Lexicon.shared.ensureLoaded()
            _ = Lexicon.shared.liveFix("recieve", sentenceStart: false)
        }
        DispatchQueue.global(qos: .utility).async {
            _ = SharedStore.shared.isPersonal("warm")
            _ = EmojiData.categories.count
        }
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
        fieldAutocorrectOK = autocorrectAllowed(c.textDocumentProxy)
        if let a = c.textDocumentProxy.autocapitalizationType { fieldAutocapOff = a == UITextAutocapitalizationType.none } else { fieldAutocapOff = false }
        grid?.configure(showGlobe: c.needsInputModeSwitchKey, returnTitle: title, returnAccent: title != "return")
        updateAutoShift()
    }

    // MARK: Look + in-keyboard settings

    /// Pushes key size / labels / boldness to the grid and the keyboard height.
    func applyLook() {
        grid?.boldKeys = sBold
        grid?.configureLook(letterSize: sKeySize.letterSize, uppercaseLabels: sUpper)
        controller?.setGridHeight(sKeySize.gridHeight)
        ui.keySize = sKeySize
        ui.upperLabels = sUpper
        ui.boldKeys = sBold
        ui.emojiSuggestions = sEmojiPred
        ui.autocorrectOn = sAutocorrect
        ui.theme = sTheme
    }

    func openSettings() {
        gridFeedback()
        if ui.panel == .dictation { cancelDictation() }
        setPanel(ui.panel == .settings ? .none : .settings)
    }

    func setKeySize(_ k: KeySize) { store.keySize = k; sKeySize = k; applyLook() }
    func setUpperLabels(_ on: Bool) { store.uppercaseLabels = on; sUpper = on; applyLook() }
    func setBoldKeys(_ on: Bool) { store.boldKeys = on; sBold = on; applyLook() }
    func setEmojiSuggestions(_ on: Bool) { store.emojiPredictions = on; sEmojiPred = on; applyLook(); scheduleCheck() }
    func setAutocorrect(_ on: Bool) { store.autocorrect = on; sAutocorrect = on; cachedCorrection = nil; applyLook(); scheduleCheck() }
    func setTheme(_ t: AppTheme) { store.theme = t; sTheme = t; applyLook(); refreshEnvironment() }

    // MARK: Emoji panel

    func gridEmoji() {
        if ui.panel != .none && ui.panel != .settings { setPanel(.none) }
        ui.emojiOpen = true
        controller?.showEmoji(true)
    }

    func emojiInsert(_ e: String) {
        store.useEmoji(e)
        if ui.promptFocused { ui.prompt += e; return }
        guard proxy != nil else { return }
        lastAutocorrect = nil
        cachedCorrection = nil
        ins(e)
        resetLiveWord()
        if shift == .on { setShift(.off) }
        scheduleCheck()
    }

    func emojiDelete() { gridDelete() }

    func emojiClose() {
        ui.emojiOpen = false
        controller?.showEmoji(false)
        updateAutoShift()
    }

    func emojiFeedback() { gridFeedback() }

    static func isEmoji(_ s: String) -> Bool {
        guard let f = s.unicodeScalars.first else { return false }
        return !f.isASCII && f.properties.isEmoji && !s.contains(where: { $0.isLetter })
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

    // MARK: Cached context (no textDocumentProxy reads on the key path)

    /// Text before the cursor, kept in sync by our own edits; re-read from the host only when
    /// the host changes it (cursor moved, app edited) or after a typing pause.
    private var ctx = ""
    private var lastOwnEdit: CFTimeInterval = 0
    private var fieldAutocorrectOK = true
    private var fieldAutocapOff = false
    private let fixQueue = DispatchQueue(label: "writewise.latefix", qos: .userInteractive)
    private let fixEngine = GrammarEngine()                 // fixQueue only
    private let fixGen = Generation()

    func syncContext() {
        ctx = String((proxy?.documentContextBeforeInput ?? "").suffix(800))
        resetLiveWord()
    }

    /// Called from textDidChange/selectionDidChange. Ignores the echo of our own keystrokes.
    /// textDidChange + selectionDidChange usually fire together: handled once, on the next turn.
    func hostTextChanged() {
        guard CACurrentMediaTime() - lastOwnEdit > 0.3, !hostChangePending else { return }
        hostChangePending = true
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            self.hostChangePending = false
            guard CACurrentMediaTime() - self.lastOwnEdit > 0.3 else { return }
            self.syncContext()
            self.refreshEnvironment()
            self.scheduleCheck()
        }
    }
    private var hostChangePending = false

    /// After a typing pause, re-anchor ctx to the host once (the old code read the host on every
    /// check, i.e. ~every key). One timer, re-armed lazily: no per-key allocation.
    private var resyncArmed = false
    private func armResync() {
        guard !resyncArmed else { return }
        resyncArmed = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in self?.resyncIfIdle() }
    }
    private func resyncIfIdle() {
        let idle = CACurrentMediaTime() - lastOwnEdit
        if idle < 0.4 {
            DispatchQueue.main.asyncAfter(deadline: .now() + (0.42 - idle)) { [weak self] in self?.resyncIfIdle() }
            return
        }
        resyncArmed = false
        guard let p = proxy, !ui.promptFocused else { return }
        let host = String((p.documentContextBeforeInput ?? "").suffix(800))
        if host != String(ctx.suffix(800)) {
            ctx = host                       // typing paused: re-anchor the cached context to the host
            scheduleCheck(delay: 0)
        }
    }

    private func ins(_ s: String) {
        proxy?.insertText(s)
        ctx += s
        if ctx.utf16.count > 1600 { ctx = String(ctx.suffix(800)) }
        lastOwnEdit = CACurrentMediaTime()
    }

    private func del(_ n: Int = 1) {
        guard n > 0 else { return }
        for _ in 0..<n { proxy?.deleteBackward() }
        for _ in 0..<n where !ctx.isEmpty { ctx.removeLast() }      // no O(n) count per key
        lastOwnEdit = CACurrentMediaTime()
    }

    // MARK: Live autocorrect (fixes the word WHILE you type it)

    /// Letters you actually typed for the current word, and what the document shows for it.
    /// After every key the raw letters are re-decoded off the main thread, so an early guess
    /// is repaired by later letters and real words / prefixes are never broken.
    private var live = LiveWordBuffer()
    private let liveQueue = DispatchQueue(label: "writewise.live", qos: .userInteractive)
    private let liveGen = Generation()
    private var flashWork: DispatchWorkItem?

    private func resetLiveWord() {
        live.reset(to: TextScan.trailingWord(ctx))
        liveGen.next()                                   // cancels any decode in flight
    }

    /// Called after a letter was inserted (already in ctx).
    private func liveTyped(_ s: String) {
        live.typed(s, before: ctx.dropLast(s.count))     // no copy of the context
        scheduleLive()
    }

    private func scheduleLive() {
        guard sAutocorrect, fieldAutocorrectOK, !live.off, !ui.promptFocused, !live.raw.isEmpty else { return }
        let raw = live.raw, shown = live.shown
        let start = sAutoCap && !fieldAutocapOff && TextScan.isSentenceStart(ctx.dropLast(shown.count))
        let rejected = rejectedCorrections
        let g = liveGen
        let token = g.next()
        liveQueue.async { [weak self] in
            guard g.isCurrent(token), !rejected.contains(raw.lowercased()) else { return }
            let fix = Lexicon.shared.liveFix(raw, sentenceStart: start) ?? raw
            guard fix != shown, g.isCurrent(token) else { return }
            DispatchQueue.main.async {
                // still the same letters and the document still ends with them? (else: stale, drop it)
                guard let self = self, g.isCurrent(token) else { return }
                let doc = self.ctx
                guard let edit = self.live.apply(fix: fix, forRaw: raw, shown: shown, documentEndsWith: { doc.hasSuffix($0) }) else { return }
                self.del(edit.delete)
                self.ins(edit.insert)
                self.cachedCorrection = nil
                if fix.lowercased() != raw.lowercased() && fix.lowercased() != shown.lowercased() { self.flashCorrection(fix) }
                self.updateAutoShift()
                self.precomputeCorrection()
            }
        }
    }

    /// One backspace right after a live fix puts back what you typed and stops fixing that word.
    private func undoLiveFix() -> Bool {
        let doc = ctx
        guard let u = live.takeUndo(documentEndsWith: { doc.hasSuffix($0) }) else { return false }
        del(u.delete)
        ins(u.insert)
        rejectedCorrections.insert(u.original.lowercased())
        cachedCorrection = nil
        liveGen.next()
        return true
    }

    /// The corrected word flashes green in the suggestion bar.
    private func flashCorrection(_ w: String) {
        withAnimation(.easeOut(duration: 0.15)) { ui.flashWord = w }
        flashWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            withAnimation(.easeIn(duration: 0.25)) { self?.ui.flashWord = nil }
        }
        flashWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9, execute: work)
    }

    // MARK: Grid delegate (hot path: only text insertion + shift state)

    func gridInsert(_ s: String) {
        if ui.promptFocused {
            ui.prompt += s
            if shift == .on { setShift(.off) }
            return
        }
        guard proxy != nil else { return }
        let isBoundary = s == " " || s == "\n" || (s.count == 1 && ".,!?;:".contains(s))
        var lateWord: String?
        if isBoundary && sAutocorrect && fieldAutocorrectOK {
            lateWord = applyCachedAutocorrect()
        } else if !isBoundary {
            lastAutocorrect = nil
        }
        let prevIsDigit = ctx.last?.isNumber ?? false
        ins(s)
        if shift == .on { setShift(.off) }
        if page != .letters {
            // like iOS: 123/#+= go back to letters after space or sentence punctuation
            if s == " " || s == "'" || s == "!" || s == "?" || s == "\"" || ((s == "." || s == ",") && !prevIsDigit) { setPage(.letters) }
        }
        if isBoundary {
            updateAutoShift()
            live.reset(to: "")
            liveGen.next()
        } else {
            if s.count == 1, let c = s.first, c.isLetter { liveTyped(s) } else { resetLiveWord() }
            precomputeCorrection()
        }
        if let w = lateWord { autocorrectLate(word: w, boundary: s) }
        scheduleCheck()
    }

    func gridReplaceLast(with s: String) {
        if ui.promptFocused {
            if !ui.prompt.isEmpty { ui.prompt.removeLast() }
            ui.prompt += s
            return
        }
        del(1)
        ins(s)
        resetLiveWord()
        if let c = s.first, s.count == 1, c.isASCII, c.isLetter { scheduleLive() }
        precomputeCorrection()
        scheduleCheck()
    }

    func gridSpace() {
        let now = CACurrentMediaTime()
        if !ui.promptFocused, sDoubleSpace, now - lastSpaceTap < 0.45,
           ctx.hasSuffix(" "), let prev = ctx.dropLast().last, prev.isLetter || prev.isNumber {
            del(1)
            ins(". ")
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
    static func pendingCorrection(engine: GrammarEngine, before: String, rejected: Set<String>, capStart: Bool = false) -> (word: String, fix: String)? {
        let word = GrammarEngine.trailingWord(before)
        guard !word.isEmpty, !rejected.contains(word.lowercased()) else { return nil }
        let token = GrammarEngine.trailingToken(before)
        if token != word {
            // "www.site.co", "me@mail", "#tag", "@name", "3pm" -> leave alone
            if token.contains(where: { "@/#.:_\\".contains($0) || $0.isNumber }) { return nil }
        }
        let start = GrammarEngine.isSentenceStart(String(before.dropLast(word.count)))
        guard let fix = engine.autocorrection(for: word, sentenceStart: start), fix != word else {
            // first word of a sentence typed in lowercase -> capital (only real words, never names/handles)
            if capStart, start, let f = word.first, f.isLowercase, word.allSatisfy({ $0.isLetter || $0 == "'" }),
               Lexicon.shared.rank(word.lowercased()) != nil {
                return (word, word.prefix(1).uppercased() + word.dropFirst())
            }
            return nil
        }
        return (word, fix)
    }

    /// Uses the correction already worked out in the background. Never spell-checks here.
    /// Returns the word when no background result exists yet (then autocorrectLate tries briefly).
    private func applyCachedAutocorrect() -> String? {
        let word = GrammarEngine.trailingWord(ctx)
        guard !word.isEmpty else { lastAutocorrect = nil; return nil }
        if let cached = cachedCorrection, cached.word == word {
            cachedCorrection = nil
            if let fix = cached.fix, !rejectedCorrections.contains(word.lowercased()) {
                del(word.count)
                ins(fix)
                lastAutocorrect = (word, fix)
                if ui.correctionIndex != nil { ui.correctionIndex = nil }
            } else {
                lastAutocorrect = nil
            }
            return nil
        }
        lastAutocorrect = nil
        return word
    }

    /// Works out the correction for the word being typed right after each key (off the main
    /// thread), so it's ready the instant space/punctuation is pressed, and shows it in the bar.
    private func precomputeCorrection() {
        guard sAutocorrect, fieldAutocorrectOK, !ui.promptFocused else { return }
        let before = ctx
        let word = GrammarEngine.trailingWord(before)
        guard !word.isEmpty else { return }
        let rejected = rejectedCorrections
        let engine = fixEngine
        let cap = sAutoCap && !fieldAutocapOff
        let g = fixGen
        let token = g.next()
        fixQueue.async { [weak self] in
            guard g.isCurrent(token) else { return }       // a newer key already asked: skip the stale work
            let c = KeyboardModel.pendingCorrection(engine: engine, before: before, rejected: rejected, capStart: cap)
            let fix: String? = (c?.word == word) ? c?.fix : nil
            DispatchQueue.main.async {
                guard let self = self, GrammarEngine.trailingWord(self.ctx) == word else { return }
                self.cachedCorrection = (word, fix)
                if let f = fix {
                    // live mid-word suggestion: the fix sits highlighted in the middle slot
                    let third = self.ui.predictions.count > 2 && self.ui.correctionIndex == nil ? self.ui.predictions[2] : ""
                    let preds = ["“\(word)”", f, third == f ? "" : third]
                    if self.ui.predictions != preds { self.ui.predictions = preds }
                    if self.ui.correctionIndex != 1 { self.ui.correctionIndex = 1 }
                } else if self.ui.correctionIndex != nil {
                    self.ui.correctionIndex = nil
                }
            }
        }
    }

    /// The space is already typed; if the correction arrives within 600 ms swap "word␣" for
    /// "fix␣", re-typing anything typed after it (fast typists never lose a correction).
    private func autocorrectLate(word: String, boundary: String) {
        let started = CACurrentMediaTime()
        let expected = ctx
        let before = String(ctx.dropLast(boundary.count))
        let rejected = rejectedCorrections
        let engine = fixEngine
        let cap = sAutoCap && !fieldAutocapOff
        fixQueue.async { [weak self] in
            guard let c = KeyboardModel.pendingCorrection(engine: engine, before: before, rejected: rejected, capStart: cap), c.word == word else { return }
            DispatchQueue.main.async {
                guard let self = self, CACurrentMediaTime() - started <= 0.6, self.ctx.hasPrefix(expected) else { return }
                let tail = String(self.ctx.dropFirst(expected.count))
                guard tail.count <= 16, !tail.contains("\n") else { return }
                self.del(tail.count + boundary.count + c.word.count)
                self.ins(c.fix + boundary + tail)
                self.lastAutocorrect = tail.isEmpty ? (c.word, c.fix) : nil
            }
        }
    }

    func gridDelete() {
        if ui.promptFocused {
            if !ui.prompt.isEmpty { ui.prompt.removeLast() }
            return
        }
        guard proxy != nil else { return }
        if undoLiveFix() { scheduleCheck(); return }
        if let ac = lastAutocorrect, let last = ctx.last,
           last == " " || last == "\n" || ".,!?;:".contains(last), ctx.dropLast().hasSuffix(ac.corrected) {
            del(ac.corrected.count + 1)
            ins(ac.original)
            rejectedCorrections.insert(ac.original.lowercased())
            lastAutocorrect = nil
            scheduleCheck()
            return
        }
        lastAutocorrect = nil
        del(1)
        resetLiveWord()
        updateAutoShift()
        precomputeCorrection()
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
        guard proxy != nil else { return }
        lastAutocorrect = nil
        if ctx.isEmpty { proxy?.deleteBackward(); lastOwnEdit = CACurrentMediaTime(); return }
        var count = 0
        var chars = Array(ctx.suffix(60))
        while let l = chars.last, l.isWhitespace { chars.removeLast(); count += 1 }
        if let l = chars.last, !(l.isLetter || l.isNumber) {
            count += 1
        } else {
            while let l = chars.last, l.isLetter || l.isNumber || l == "'" || l == "’" { chars.removeLast(); count += 1 }
        }
        del(max(1, count))
        resetLiveWord()
        updateAutoShift()
        scheduleCheck()
    }

    func gridReturn() {
        if ui.promptFocused { submitPrompt(); return }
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
        lastOwnEdit = 0            // cursor moved: the next host/background read refreshes ctx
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
        guard sAutoCap, !fieldAutocapOff else { setShift(.off); return }
        let before = ctx
        if before.isEmpty || before.hasSuffix("\n") { setShift(.on); return }
        // scans back from the end only (was: trimming the whole context on every space)
        if before.hasSuffix(" "), let last = before.last(where: { !($0.isWhitespace && !$0.isNewline) }), ".!?".contains(last) {
            setShift(.on)
        } else {
            setShift(.off)
        }
    }

    // MARK: Background checks (debounced 150 ms, stale work dropped)

    /// Suggestion bar + grammar: latest-wins, ~50 ms debounce, computed from the cached context
    /// on bgQueue; only the newest result is applied (and only fields that changed).
    func scheduleCheck(delay: Double = 0.05) {
        guard proxy != nil else { return }
        let full = ctx                                  // copy-on-write: O(1) here
        let checkLive = sLive, toneOn = sTone
        let correct = sAutocorrect && fieldAutocorrectOK
        let emojiOn = sEmojiPred
        let rejected = rejectedCorrections
        let engine = bgEngine
        armResync()
        checks.submit(after: delay, compute: { () -> CheckResult in
            let before = String(full.suffix(800))
            let issues = checkLive ? engine.check(before, ignoreTrailingWord: true, endPunctuation: before.hasSuffix("\n")) : []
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
                // emoji for the word just typed (love -> ❤️, haha -> 😂) in the last slot
                if emojiOn {
                    let lastWord = before.hasSuffix(" ") ? GrammarEngine.trailingWord(String(before.dropLast())) : partialWord
                    if let e = SpellCore.emojiFor[lastWord.lowercased()] {
                        preds = Array(preds.filter { $0 != e }.prefix(2))
                        while preds.count < 2 { preds.append("") }
                        preds.append(e)
                    }
                }
            }
            while preds.count < 3 { preds.append("") }      // always 3 iOS-style slots
            if preds.count > 3 { preds = Array(preds.prefix(3)) }
            let tone = toneOn ? ToneDetector.detect(before) : nil
            return CheckResult(before: before, issues: issues, preds: preds, corrIndex: corrIndex,
                               partialWord: partialWord, fix: found?.fix, correct: correct, tone: tone)
        }, apply: { [weak self] r in
            guard let self = self else { return }
            self.contextSnapshot = r.before
            if self.ui.issues.map(\.id) != r.issues.map(\.id) {
                withAnimation(.spring(response: 0.32, dampingFraction: 0.82)) { self.ui.issues = r.issues }
            }
            if self.ui.predictions != r.preds { self.ui.predictions = r.preds }
            if self.ui.correctionIndex != r.corrIndex { self.ui.correctionIndex = r.corrIndex }
            if r.correct && !r.partialWord.isEmpty {
                self.cachedCorrection = (r.partialWord, r.fix)
            } else {
                self.cachedCorrection = nil
            }
            if self.ui.tone != r.tone { self.ui.tone = r.tone }
        })
    }

    private struct CheckResult {
        let before: String
        let issues: [WritingIssue]
        let preds: [String]
        let corrIndex: Int?
        let partialWord: String
        let fix: String?
        let correct: Bool
        let tone: ToneResult?
    }

    // MARK: Suggestions

    func apply(_ issue: WritingIssue) {
        gridFeedback()
        guard let p = proxy else { return }
        let current = String((p.documentContextBeforeInput ?? "").suffix(800))
        let ns = contextSnapshot as NSString
        guard current == contextSnapshot, NSMaxRange(issue.range) <= ns.length, ns.substring(with: issue.range) == issue.original else {
            ctx = current                                   // re-anchor to the host, then re-check
            scheduleCheck(delay: 0)
            return
        }
        let tail = ns.substring(from: NSMaxRange(issue.range))
        let deleteCount = ns.substring(from: issue.range.location).count
        for _ in 0..<deleteCount { p.deleteBackward() }
        p.insertText(issue.replacement + tail)
        lastAutocorrect = nil
        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { ui.issues.removeAll { $0.id == issue.id } }
        syncContext()
        scheduleCheck()
    }

    func fixAllIssues() {
        gridFeedback()
        guard let p = proxy else { return }
        let current = String((p.documentContextBeforeInput ?? "").suffix(800))
        guard current == contextSnapshot else { ctx = current; scheduleCheck(delay: 0); return }
        let fixed = mainEngine.applyAll(ui.issues, to: contextSnapshot)
        replaceTail(old: contextSnapshot, new: fixed)
        withAnimation { ui.issues = [] }
        syncContext()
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
            if KeyboardModel.isEmoji(w) { ui.prompt += (ui.prompt.hasSuffix(" ") || ui.prompt.isEmpty ? "" : " ") + w + " "; return }
            let partial = GrammarEngine.trailingWord(ui.prompt)
            ui.prompt = String(ui.prompt.dropLast(partial.count)) + w + " "
            return
        }
        guard let p = proxy else { return }
        if KeyboardModel.isEmoji(w) {
            // "love" + ❤️ -> "love ❤️ "
            let before = p.documentContextBeforeInput ?? ""
            let lead = (before.isEmpty || before.hasSuffix(" ") || before.hasSuffix("\n")) ? "" : " "
            p.insertText(lead + w + " ")
            store.useEmoji(w)
            lastAutocorrect = nil
            syncContext()
            scheduleCheck()
            return
        }
        let partial = GrammarEngine.trailingWord(p.documentContextBeforeInput ?? "")
        for _ in 0..<partial.count { p.deleteBackward() }
        let isPunct = w.count == 1 && (w.first?.isPunctuation ?? false)
        if isPunct, (p.documentContextBeforeInput ?? "").hasSuffix(" ") { p.deleteBackward() }
        p.insertText(w + " ")
        if literal { store.addWord(w); rejectedCorrections.insert(w.lowercased()) }
        lastAutocorrect = nil
        updateAutoShift()
        syncContext()
        scheduleCheck()
    }

    // MARK: Panels

    /// Return / send in the prompt bar: AI Write, or the AI Reply instruction.
    func submitPrompt() {
        let p = ui.prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        if ui.promptTarget == .reply {
            ui.replyInstruction = p
            ui.prompt = ""
            setPromptFocused(false)
            generateReplies()
            return
        }
        setPromptFocused(false)
        if !p.isEmpty { run(.compose) }
    }

    func editReplyInstruction() {
        gridFeedback()
        ui.promptTarget = .reply
        ui.prompt = ui.replyInstruction
        setPromptFocused(true)
    }

    func setPromptFocused(_ on: Bool) {
        if !on && ui.promptTarget == .reply {
            ui.promptTarget = .ai
            ui.prompt = ""
        }
        if on && ui.emojiOpen { emojiClose() }
        ui.promptFocused = on
        controller?.layoutForState()
        refreshEnvironment()
    }

    func setPanel(_ p: KBPanel) {
        if p != .assistant && ui.promptFocused { ui.promptFocused = false; ui.promptTarget = .ai }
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
        syncContext()
        scheduleCheck()
    }

    func insertSmart(_ text: String) {
        guard let p = proxy else { return }
        var s = text
        if let last = (p.documentContextBeforeInput ?? "").last, !last.isWhitespace { s = " " + s }
        p.insertText(s)
        updateAutoShift()
        syncContext()
        scheduleCheck()
    }

    // MARK: AI Reply (your chosen styles, written as you, remembering the conversation)

    private let replyGen = Generation()

    func openReply() {
        gridFeedback()
        if ui.panel == .reply { setPanel(.none); return }
        if ui.panel == .dictation { cancelDictation() }
        if ui.emojiOpen { emojiClose() }
        setPanel(.reply)
        generateReplies()
    }

    private func fieldText() -> String {
        ((proxy?.documentContextBeforeInput ?? "") + (proxy?.documentContextAfterInput ?? ""))
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Keyboards can't read the chat: use the copied message(s) (Full Access), else the text in the field.
    private func replySourceText() -> (text: String, from: String) {
        if controller?.hasFullAccess == true, UIPasteboard.general.hasStrings,
           let s = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty {
            return (s, "copied message")
        }
        let field = fieldText()
        if !field.isEmpty { return (field, "text in this field") }
        if let last = store.conversation.last(where: { $0.who == "them" }) { return (last.text, "conversation so far") }
        return ("", "")
    }

    func generateReplies() {
        let src = replySourceText()
        ui.replySource = src.text
        ui.replyFrom = src.from
        ui.replyStyles = store.replyStyleIDs
        guard !src.text.isEmpty else {
            ui.replies = []
            ui.replyBusy = false
            ui.replyError = controller?.hasFullAccess == true
                ? "Copy the message you want to answer (long-press it > Copy), then tap Reply."
                : "Turn on Allow Full Access so WriteWise can read the message you copy, or type the message here."
            return
        }
        // look-back: everything copied is remembered as "them", so the next reply knows the story
        let draft: String
        if src.from == "copied message" {
            store.remember("them", src.text)
            draft = fieldText()
        } else {
            draft = ""
        }
        let history = store.conversation
        ui.convoCount = history.count
        ui.replyError = nil
        ui.replyBusy = true
        ui.replyEngine = ""
        ui.replies = ui.replyStyles.compactMap { ReplyCore.style($0) }.map { ReplyCard(id: $0.id, title: $0.title, icon: $0.icon, text: "") }
        let g = replyGen.next()
        let gen = replyGen
        let state = ui
        let allow = controller?.hasFullAccess ?? false
        let styles = ui.replyStyles
        let instruction = ui.replyInstruction
        let message = String(src.text.suffix(2000))
        Task {
            await AIService.generateReplies(styles: styles, history: history, latest: message, draft: draft,
                                            instruction: instruction, allowNetwork: allow) { texts, engine in
                guard gen.isCurrent(g) else { return }
                state.replies = state.replies.map { card in
                    var c = card
                    if let t = texts[c.id], !t.isEmpty { c.text = t }
                    return c
                }
                state.replyEngine = engine
            }
            DispatchQueue.main.async { if gen.isCurrent(g) { state.replyBusy = false } }
        }
    }

    func toggleReplyStyle(_ id: String) {
        gridFeedback()
        store.replyStyleIDs = ReplyCore.toggle(id, in: store.replyStyleIDs)
        ui.replyStyles = store.replyStyleIDs
        generateReplies()
    }

    func clearConversation() {
        gridFeedback()
        store.clearConversation()
        ui.convoCount = 0
        ui.replyInstruction = ""
        showToast("Conversation memory cleared")
    }

    func clearReplyInstruction() {
        ui.replyInstruction = ""
        generateReplies()
    }

    func insertReply(_ card: ReplyCard) {
        gridFeedback()
        guard !card.text.isEmpty else { return }
        insertSmart(card.text)
        store.remember("me", card.text)
        ui.convoCount = store.conversation.count
        setPanel(.none)
    }

    // MARK: Typing latency (measured in the key grid, shown in the app's diagnostics)

    func saveLatencyStats() {
        guard let g = grid, g.keyCount > 0 else { return }
        store.keyLatency = String(format: "%.2f ms avg · %.2f ms max over %d keys", g.avgKeyMs, g.maxKeyMs, g.keyCount)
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
