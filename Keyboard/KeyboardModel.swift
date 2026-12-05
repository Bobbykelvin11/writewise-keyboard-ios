import UIKit
import SwiftUI

enum KBPanel: Equatable { case none, issues, assistant, dictation, reply, settings, menu, summary }

/// What the AI panels will act on, in the host text field first.
enum TextSourceKind: Equatable {
    case selected, draft, copied, empty
    var title: String {
        switch self {
        case .selected: return "Selected"
        case .draft: return "Your draft"
        case .copied: return "Copied message"
        case .empty: return "Your text"
        }
    }
    /// True when the text lives in the host field (Replace should be the primary action).
    var isInField: Bool { self == .selected || self == .draft }
}

enum PromptTarget: Equatable { case ai, reply, ask }
/// Extra chip row under the AI tools (Tone Changer tones, Translate languages).
enum ToolPicker: Equatable { case none, tone, translate }
/// The single straight row that replaces the predictions when the logo is tapped.
enum ToolRow: Equatable { case none, tools, tones, languages, synonyms, replyStyles }
/// One pill in the tool row: the Feature Order tools plus Summarize.
enum MenuItem: Hashable, Identifiable {
    case tool(AITool), summarize, write, expand, shorten
    var id: String {
        switch self {
        case .tool(let t): return t.rawValue
        case .summarize: return "summarize"
        case .write: return "write"
        case .expand: return "expand"
        case .shorten: return "shorten"
        }
    }
    var title: String {
        switch self {
        case .tool(let t): return t.title
        case .summarize: return "Summarize"
        case .write: return "Write"
        case .expand: return "Expand"
        case .shorten: return "Shorten"
        }
    }
    var icon: String {
        switch self {
        case .tool(let t): return t.icon
        case .summarize: return "text.badge.minus"
        case .write: return "square.and.pencil"
        case .expand: return "arrow.up.left.and.arrow.down.right"
        case .shorten: return "arrow.down.right.and.arrow.up.left"
        }
    }
}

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
    // v1.8 toggles + bar extras
    @Published var prefs = PrefValues()
    /// Slot showing the grey-tailed completion of the word being typed, and how many letters are typed.
    @Published var completionIndex: Int?
    @Published var completionTyped = 0
    /// Slot holding a Smart Formatting result (math, units, phone, date).
    @Published var smartIndex: Int?
    @Published var barKind: BarKind = .normal
    // v1.8 AI tools (Feature Order) + Write | Reply with Text Preferences
    @Published var toolOrder: [AITool] = AITool.allCases
    @Published var replyMode = false
    @Published var textPrefs = TextPrefs()
    @Published var showTextPrefs = false
    @Published var toolPicker: ToolPicker = .none
    @Published var translateLanguage = "Spanish"
    @Published var synonymWord = ""
    @Published var synonymResults: [String] = []
    @Published var activeTool: AITool?
    // v1.9: the 7 Feature Order tools inside the AI Reply panel
    @Published var selectedReplyID: String?
    @Published var replyPicker: ToolPicker = .none
    @Published var replyActiveTool: AITool?
    @Published var replyToolError: String?
    @Published var replyToolBusy = false
    @Published var replySynonymWord = ""
    @Published var replySynonymResults: [String] = []
    /// Styles tapped green in the Reply panel (session only). Settings On/Off only controls which chips appear.
    @Published var replyBlendIDs: [String] = []
    /// The single blended reply shown in the panel.
    @Published var replyText = ""
    // v1.11 sparkle: summarize / improve
    @Published var summaryText = ""
    @Published var summaryEngine = ""
    @Published var summaryBusy = false
    @Published var summaryError: String?
    @Published var summaryCanImprove = false
    /// The text the open panel will act on (selection, then the field draft).
    @Published var sourceText = ""
    @Published var sourceKind: TextSourceKind = .empty
    @Published var autoGrammarOn = true
    @Published var voiceMode: VoiceMode = .cleanEnglish
    @Published var hasAPIKey = false
    @Published var voiceViaApp = false
    @Published var voiceReplacesField = true
    @Published var sparkleBusy = false
    /// Shown in the compact strip above the keys after sparkle or Auto Grammar.
    @Published var undoVisible = false
    @Published var undoLabel = "Undo"
    @Published var undoIsFixed = false
    @Published var toolRow: ToolRow = .none
}


/// What the suggestion bar is showing besides normal predictions.
enum BarKind: Equatable { case normal, synonyms, swipe }

final class DictationState: ObservableObject {
    enum Phase: Equatable { case starting, listening, finishing, error(DictationError) }
    @Published var phase: Phase = .starting
    @Published var transcript = ""
    @Published var level: CGFloat = 0
    @Published var levels: [CGFloat] = Array(repeating: 0.05, count: 28)
    @Published var polish = SharedStore.shared.polishDictation { didSet { SharedStore.shared.polishDictation = polish } }
    @Published var voiceMode: VoiceMode = SharedStore.shared.voiceMode {
        didSet { SharedStore.shared.voiceMode = voiceMode }
    }
    @Published var onDevice = false
    /// Recording through the app's warm session (Whisper) instead of inside the keyboard.
    @Published var viaWarm = false
    @Published var startedAt: Date?

    func reset() {
        phase = .starting
        transcript = ""
        level = 0
        viaWarm = false
        startedAt = nil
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
    /// Personalized corrections: words autocorrect leaves alone (learned) and fixes you picked.
    private var personalProtected = Set<String>()
    private var learnedFixes: [String: String] = [:]
    /// rejected ∪ learned, rebuilt only when either changes (never per key).
    private var blocked = Set<String>()
    private let personalQueue = DispatchQueue(label: "writewise.personal", qos: .utility)
    private var prefs = PrefValues()
    private var fbClick = false, fbHaptic = true
    // suggestion-bar extras (synonyms, swipe alternatives, smart formatting)
    private enum BarOverride { case synonyms(word: String, inDoc: Bool), swipe(word: String) }
    private var barOverride: BarOverride?
    private var pendingSmart: SmartSuggestion?
    private var synonymWork: DispatchWorkItem?
    private var suppressChooseUntil: CFTimeInterval = 0
    private var swipeCap: ShiftState = .off
    private let swipeQueue = DispatchQueue(label: "writewise.swipe", qos: .userInteractive)
    private let swipeGen = Generation()
    private var contextSnapshot = ""
    private var dictation: KeyboardDictation?
    private var webCapture: WebAudioCapture?
    private var toastWork: DispatchWorkItem?
    // cached settings (read once per appearance, not per keystroke)
    private var sHaptics = true, sSound = false, sAutocorrect = true, sAutoCap = true, sDoubleSpace = true, sLive = true, sTone = true
    private var sAutoGrammar = true
    private var sVoiceNigerian = false
    /// Characters typed on these keys in this field (cheap counter; tells sparkle "your draft" from pasted text).
    private var typedChars = 0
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
        prefs = store.prefs
        applyPrefs()
        sLive = store.liveChecks
        sTone = store.showTone
        sAutoGrammar = store.autoGrammar
        typedChars = 0
        ui.autoGrammarOn = store.autoGrammar
        let vm = store.voiceMode
        sVoiceNigerian = vm == .nigerian
        if ui.voiceMode != vm { ui.voiceMode = vm }
        if dict.voiceMode != vm { dict.voiceMode = vm }
        if ui.voiceViaApp != store.voiceViaApp { ui.voiceViaApp = store.voiceViaApp }
        if ui.voiceReplacesField != store.voiceReplacesField { ui.voiceReplacesField = store.voiceReplacesField }
        let hasKey = !store.apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if ui.hasAPIKey != hasKey { ui.hasAPIKey = hasKey }
        sTheme = store.theme
        sBold = store.boldKeys
        sKeySize = store.keySize
        applyLook()
        ui.replyStyles = store.replyStyleIDs
        ui.convoCount = store.conversation.count
        ui.toolOrder = store.toolOrder
        ui.textPrefs = store.textPrefs
        ui.translateLanguage = store.translateLanguage
        haptic.prepare()
        store.reloadPersonalWords()                            // the app may have edited the list
        loadPersonalization()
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
        swipeQueue.async { _ = Lexicon.shared.swipeDecoder() }          // swipe typing ready before the first glide
        DispatchQueue.global(qos: .utility).async { Thesaurus.shared.ensureLoaded() }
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
    func setUpperLabels(_ on: Bool) { setPref(.showLowercaseKeys, !on) }
    func setBoldKeys(_ on: Bool) { store.boldKeys = on; sBold = on; applyLook() }
    func setEmojiSuggestions(_ on: Bool) { setPref(.suggestEmojis, on) }
    func setAutocorrect(_ on: Bool) { setPref(.autocorrection, on) }
    func setAutoGrammar(_ on: Bool) {
        store.autoGrammar = on
        sAutoGrammar = on
        ui.autoGrammarOn = on
        if !on { grammarWork?.cancel(); grammarGen.next() }
    }
    func pasteAPIKey() {
        guard controller?.hasFullAccess == true else {
            showToast("Turn on Allow Full Access to paste a key")
            return
        }
        let raw = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !raw.isEmpty else {
            showToast("Copy your Groq key first, then tap Paste")
            return
        }
        setAPIKey(raw)
    }

    func setAPIKey(_ key: String) {
        store.apiKey = key
        if store.provider == .offline { store.provider = .auto }
        ui.hasAPIKey = !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        showToast(key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "AI key cleared" : "AI key saved on this keyboard")
    }


    func setVoiceMode(_ mode: VoiceMode) {
        store.voiceMode = mode
        sVoiceNigerian = mode == .nigerian
        ui.voiceMode = mode
        dict.voiceMode = mode
    }

    // MARK: v1.8 toggles

    /// A toggle changed in the in-keyboard settings (saved for the app too).
    func setPref(_ p: Pref, _ on: Bool) {
        store.setPref(p, on)
        prefs[p] = on
        applyPrefs()
        applyLook()
        if p == .autocorrection { cachedCorrection = nil }
        if p == .personalizedCorrections { loadPersonalization() }
        scheduleCheck()
    }

    /// Pushes the toggles to the cached flags and the key grid (once per change, not per key).
    private func applyPrefs() {
        sAutocorrect = prefs[.autocorrection]
        sAutoCap = prefs[.autoCapitalization]
        sDoubleSpace = prefs[.periodShortcut]
        sUpper = !prefs[.showLowercaseKeys]
        sEmojiPred = prefs[.suggestEmojis]
        let fb = prefs.feedback
        fbClick = fb.click
        fbHaptic = fb.haptic
        sHaptics = fbHaptic
        sSound = fbClick
        grid?.swipeTyping = prefs[.swipeTyping]
        grid?.deleteSwipeByWord = prefs[.deleteSwipeByWord]
        grid?.characterPreview = prefs[.characterPreview]
        grid?.showEmojiKey = prefs[.emojiKey]
        if ui.prefs != prefs { ui.prefs = prefs }
    }

    // MARK: Personalized corrections (on this iPhone only)

    private func loadPersonalization() {
        guard prefs[.personalizedCorrections] else {
            personalProtected = []
            learnedFixes = [:]
            refreshBlocked()
            return
        }
        personalQueue.async { [weak self] in
            Personalizer.shared.reload()
            Lexicon.shared.ensureLoaded()
            let prot = Personalizer.shared.read { $0.protectedWords(known: { Lexicon.shared.rank($0) != nil }) }
            let fixes = Personalizer.shared.read { $0.learnedFixes }
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.personalProtected = prot
                self.learnedFixes = fixes
                self.refreshBlocked()
            }
        }
    }

    private func refreshBlocked() { blocked = rejectedCorrections.union(personalProtected) }

    /// A correction was undone (or a literal word chosen): never correct it again this session,
    /// and remember it for Personalized Corrections.
    private func reject(_ word: String, learn: Bool = true) {
        let w = word.lowercased()
        rejectedCorrections.insert(w)
        blocked.insert(w)
        guard learn, prefs[.personalizedCorrections] else { return }
        personalQueue.async { Personalizer.shared.update { $0.recordRejected(w) } }
    }

    private func learnTyped(_ word: String) {
        guard prefs[.personalizedCorrections], word.count >= 2 else { return }
        personalQueue.async { Personalizer.shared.update { $0.recordTyped(word) } }
    }

    func flushPersonalization() {
        personalQueue.async { Personalizer.shared.flush() }
    }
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
        clearBarOverride()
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
        if fbHaptic {
            haptic.impactOccurred(intensity: 0.65)
            haptic.prepare()
        }
        if fbClick { UIDevice.current.playInputClick() }   // iOS plays it only if Keyboard Clicks are on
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
            self.armVoiceEditWatch()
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
        let rejected = blocked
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
        reject(u.original)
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
        dismissUndoIfTyping()
        armVoiceEditWatch()
        typedChars &+= s.count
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
        clearBarOverride()
        if isBoundary {
            updateAutoShift()
            live.reset(to: "")
            liveGen.next()
            if prefs[.personalizedCorrections] { learnTyped(TextScan.trailingWord(ctx.dropLast(s.count))) }
        } else {
            if s.count == 1, let c = s.first, c.isLetter { liveTyped(s) } else { resetLiveWord() }
            precomputeCorrection()
        }
        if let w = lateWord { autocorrectLate(word: w, boundary: s) }
        scheduleCheck()
        scheduleAutoGrammar(after: s)
    }

    func gridReplaceLast(with s: String) {
        if ui.promptFocused {
            if !ui.prompt.isEmpty { ui.prompt.removeLast() }
            ui.prompt += s
            return
        }
        del(1)
        ins(s)
        clearBarOverride()
        resetLiveWord()
        if let c = s.first, s.count == 1, c.isASCII, c.isLetter { scheduleLive() }
        precomputeCorrection()
        scheduleCheck()
    }

    // MARK: Swipe typing

    /// The glide started: take back the letter typed on touch-down (and remember its case).
    func gridSwipeBegan() {
        if ui.promptFocused {
            if let l = ui.prompt.last { swipeCap = l.isUppercase ? .on : .off; ui.prompt.removeLast() }
            return
        }
        guard proxy != nil else { return }
        swipeCap = shift == .locked ? .locked : ((ctx.last?.isUppercase ?? false) ? .on : .off)
        del(1)
        resetLiveWord()
        fixGen.next()
        cachedCorrection = nil
    }

    /// The glide ended: decode it off the main thread, then type the best word (with a space before
    /// it when needed) and offer the next best ones in the bar.
    func gridSwipeEnded(_ path: [CGPoint], keys: [Character: CGPoint], keyWidth: CGFloat) {
        let pts = path.map { SwipePoint(Double($0.x), Double($0.y)) }
        var centres: [Character: SwipePoint] = [:]
        for (k, v) in keys { centres[k] = SwipePoint(Double(v.x), Double(v.y)) }
        let kw = Double(keyWidth)
        let cap = swipeCap
        let g = swipeGen
        let token = g.next()
        swipeQueue.async { [weak self] in
            let words = Lexicon.shared.swipeDecoder()?.decode(pts, keys: centres, keyWidth: kw, limit: 4) ?? []
            DispatchQueue.main.async {
                guard let self = self, g.isCurrent(token), let best = words.first else { return }
                let styled = words.map { (w: String) -> String in
                    if cap == .locked { return w.uppercased() }
                    if cap == .on || w == "i" || w.hasPrefix("i'") { return w.prefix(1).uppercased() + w.dropFirst() }
                    return w
                }
                self.typeSwiped(styled.first ?? best, alternatives: Array(styled.dropFirst()))
            }
        }
    }

    private static let noSpaceAfter: Set<Character> = [" ", "\n", "(", "\"", "“", "-", "/", "@", "#"]

    private func typeSwiped(_ word: String, alternatives: [String]) {
        if ui.promptFocused {
            let lead = (ui.prompt.isEmpty || ui.prompt.hasSuffix(" ")) ? "" : " "
            ui.prompt += lead + word
            if shift == .on { setShift(.off) }
            return
        }
        guard proxy != nil else { return }
        var lead = ""
        if let l = ctx.last, !KeyboardModel.noSpaceAfter.contains(l) { lead = " " }
        ins(lead + word)
        lastAutocorrect = nil
        if shift == .on { setShift(.off) }
        live.reset(to: TextScan.trailingWord(ctx))
        liveGen.next()
        cachedCorrection = (word, nil)               // a swiped word is a real word: space never "fixes" it
        guard prefs[.completionsBar], !alternatives.isEmpty else { scheduleCheck(); return }
        var alts = Array(alternatives.prefix(3))
        while alts.count < 3 { alts.append("") }
        barOverride = .swipe(word: word)
        pendingSmart = nil
        ui.barKind = .swipe
        ui.predictions = alts
        ui.correctionIndex = nil
        ui.completionIndex = nil
        ui.smartIndex = nil
    }

    // MARK: Suggestion-bar extras

    private func clearBarOverride() {
        synonymWork?.cancel()
        synonymWork = nil
        guard barOverride != nil else { return }
        barOverride = nil
        ui.barKind = .normal
    }

    /// Long-press on a word in the bar: its synonyms replace the suggestions.
    func showSynonyms(for chip: String) {
        guard prefs[.synonyms], !ui.promptFocused else { return }
        var w = chip
        if w.hasPrefix("“") && w.hasSuffix("”") { w = String(w.dropFirst().dropLast()) }
        guard w.count > 1, w.allSatisfy({ $0.isLetter || $0 == "'" }) else { return }
        suppressChooseUntil = CACurrentMediaTime() + 2.5
        // the word already in the text ("word␣") is replaced in place; a suggestion is typed instead
        let inDoc = ctx.hasSuffix(w + " ") && TextScan.trailingWord(ctx).isEmpty
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let syns = Thesaurus.shared.synonyms(for: w, limit: 3)
            DispatchQueue.main.async {
                guard let self = self else { return }
                if syns.isEmpty { self.showToast("No synonyms for “\(w)”", seconds: 1.5); return }
                self.presentSynonyms(syns, for: w, inDoc: inDoc)
            }
        }
    }

    private func presentSynonyms(_ syns: [String], for word: String, inDoc: Bool) {
        var s = Array(syns.prefix(3))
        while s.count < 3 { s.append("") }
        barOverride = .synonyms(word: word, inDoc: inDoc)
        pendingSmart = nil
        ui.barKind = .synonyms
        ui.predictions = s
        ui.correctionIndex = nil
        ui.completionIndex = nil
        ui.smartIndex = nil
        gridFeedback()
    }

    /// A bar tap while it shows synonyms / swipe alternatives / a smart result. true = handled.
    private func chooseOverride(_ w: String) -> Bool {
        if let sm = pendingSmart, ui.smartIndex != nil, w == sm.display {
            guard ctx.count >= sm.delete || sm.delete == 0 else { return false }
            del(sm.delete)
            ins(sm.insert)
            pendingSmart = nil
            lastAutocorrect = nil
            resetLiveWord()
            updateAutoShift()
            scheduleCheck()
            return true
        }
        guard let o = barOverride, !w.isEmpty else { return false }
        switch o {
        case .swipe(let word):
            guard ctx.hasSuffix(word) else { return false }
            del(word.count)
            ins(w)
        case .synonyms(let word, let inDoc):
            guard inDoc else { return false }           // a suggestion's synonym: typed like a suggestion
            guard ctx.hasSuffix(word + " ") else { return false }
            del(word.count + 1)
            ins(w + " ")
        }
        clearBarOverride()
        lastAutocorrect = nil
        resetLiveWord()
        updateAutoShift()
        scheduleCheck()
        return true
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
    static func pendingCorrection(engine: GrammarEngine, before: String, rejected: Set<String>, capStart: Bool = false,
                                  learned: [String: String] = [:]) -> (word: String, fix: String)? {
        let word = GrammarEngine.trailingWord(before)
        guard !word.isEmpty, !rejected.contains(word.lowercased()) else { return nil }
        // Personalized: a fix you picked yourself for this word (twice) wins
        if let f = learned[word.lowercased()], f != word { return (word, SpellCore.matchCase(f, like: word)) }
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
            if let fix = cached.fix, !blocked.contains(word.lowercased()) {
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
        let rejected = blocked
        let engine = fixEngine
        let cap = sAutoCap && !fieldAutocapOff
        let learned = learnedFixes
        let g = fixGen
        let token = g.next()
        fixQueue.async { [weak self] in
            guard g.isCurrent(token) else { return }       // a newer key already asked: skip the stale work
            let c = KeyboardModel.pendingCorrection(engine: engine, before: before, rejected: rejected, capStart: cap, learned: learned)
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
        let rejected = blocked
        let engine = fixEngine
        let cap = sAutoCap && !fieldAutocapOff
        let learned = learnedFixes
        fixQueue.async { [weak self] in
            guard let c = KeyboardModel.pendingCorrection(engine: engine, before: before, rejected: rejected, capStart: cap, learned: learned), c.word == word else { return }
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
        clearBarOverride()
        let undoOn = prefs[.undoAutocorrection]
        if undoOn, undoLiveFix() { scheduleCheck(); return }
        if undoOn, let ac = lastAutocorrect, let last = ctx.last,
           last == " " || last == "\n" || ".,!?;:".contains(last), ctx.dropLast().hasSuffix(ac.corrected) {
            del(ac.corrected.count + 1)
            ins(ac.original)
            reject(ac.original)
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
        clearBarOverride()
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
        if now - lastShiftTap < 0.32, prefs[.capsLock] {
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
        let rejected = blocked
        let learned = learnedFixes
        let engine = bgEngine
        let pf = prefs
        let smartOpts = SmartFormat.Options(math: pf.smart(.smartMath), units: pf.smart(.smartUnits),
                                            phone: pf.smart(.smartPhone), dates: pf.smart(.smartDates))
        let smartOn = pf[.smartFormatting]
        let inlineOn = pf[.inlineCompletions]
        let synDelayOn = pf[.synonyms] && pf[.synonymsAfterDelay]
        let personalOn = pf[.personalizedCorrections]
        armResync()
        checks.submit(after: delay, compute: { () -> CheckResult in
            let before = String(full.suffix(800))
            let issues = checkLive ? engine.check(before, ignoreTrailingWord: true, endPunctuation: before.hasSuffix("\n")) : []
            var preds = engine.predictions(context: before)
            var corrIndex: Int?
            var compIndex: Int?
            var smartIndex: Int?
            let partialWord = GrammarEngine.trailingWord(before)
            let found = correct ? KeyboardModel.pendingCorrection(engine: engine, before: before, rejected: rejected, learned: learned) : nil
            let smart = (smartOn && found == nil) ? SmartFormat.suggest(before, options: smartOpts) : nil
            if let sm = smart {
                preds = [sm.display] + Array(preds.filter { !$0.isEmpty && !$0.hasPrefix("“") }.prefix(2))
                smartIndex = 0
            } else if let c = found {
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
            // Inline completion: the rest of the word being typed, shown grey in the first slot
            if inlineOn, smart == nil, found == nil, partialWord.count >= 2 {
                let lower = partialWord.lowercased()
                var comp: String?
                if personalOn, let p = Personalizer.shared.read({ $0.completion(for: lower) }) { comp = SpellCore.matchCase(p, like: partialWord) }
                if comp == nil { comp = preds.first { $0.count > partialWord.count && $0.lowercased().hasPrefix(lower) && !$0.hasPrefix("“") } }
                if comp == nil { comp = Lexicon.shared.completion(for: partialWord) }
                if let c = comp {
                    preds = [c] + preds.filter { $0 != c && !$0.isEmpty }
                    compIndex = 0
                }
            }
            while preds.count < 3 { preds.append("") }      // always 3 iOS-style slots
            if preds.count > 3 { preds = Array(preds.prefix(3)) }
            let tone = toneOn ? ToneDetector.detect(before) : nil
            // Synonyms after a pause on a finished word ("happy␣")
            var lastWord = ""
            var lastSyns: [String] = []
            if synDelayOn, before.hasSuffix(" "), partialWord.isEmpty {
                lastWord = GrammarEngine.trailingWord(String(before.dropLast()))
                if lastWord.count > 2 { lastSyns = Thesaurus.shared.synonyms(for: lastWord, limit: 3) }
            }
            return CheckResult(before: before, issues: issues, preds: preds, corrIndex: corrIndex,
                               partialWord: partialWord, fix: found?.fix, correct: correct, tone: tone,
                               compIndex: compIndex, compTyped: partialWord.count, smart: smart, smartIndex: smartIndex,
                               lastWord: lastWord, lastSyns: lastSyns)
        }, apply: { [weak self] r in
            guard let self = self else { return }
            self.contextSnapshot = r.before
            if self.ui.issues.map(\.id) != r.issues.map(\.id) {
                withAnimation(.spring(response: 0.32, dampingFraction: 0.82)) { self.ui.issues = r.issues }
            }
            if r.correct && !r.partialWord.isEmpty {
                self.cachedCorrection = (r.partialWord, r.fix)
            } else {
                self.cachedCorrection = nil
            }
            if self.ui.tone != r.tone { self.ui.tone = r.tone }
            guard self.barOverride == nil else { return }          // synonyms / swipe alternatives showing
            self.pendingSmart = r.smart
            if self.ui.predictions != r.preds { self.ui.predictions = r.preds }
            if self.ui.correctionIndex != r.corrIndex { self.ui.correctionIndex = r.corrIndex }
            if self.ui.completionIndex != r.compIndex { self.ui.completionIndex = r.compIndex }
            if self.ui.completionTyped != r.compTyped { self.ui.completionTyped = r.compTyped }
            if self.ui.smartIndex != r.smartIndex { self.ui.smartIndex = r.smartIndex }
            if !r.lastSyns.isEmpty { self.scheduleDelayedSynonyms(r.lastSyns, for: r.lastWord, context: r.before) }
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
        let compIndex: Int?
        let compTyped: Int
        let smart: SmartSuggestion?
        let smartIndex: Int?
        let lastWord: String
        let lastSyns: [String]
    }

    /// Show Synonyms After Delay: if nothing is typed for a second after a finished word, the bar
    /// shows its synonyms (any key brings the normal suggestions back).
    private func scheduleDelayedSynonyms(_ syns: [String], for word: String, context: String) {
        synonymWork?.cancel()
        let stamp = lastOwnEdit
        let w = DispatchWorkItem { [weak self] in
            guard let self = self, self.lastOwnEdit == stamp, self.barOverride == nil, !self.ui.promptFocused,
                  self.ctx.hasSuffix(word + " ") else { return }
            self.presentSynonyms(syns, for: word, inDoc: true)
        }
        synonymWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0, execute: w)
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
        // the finger lifting after the long-press that opened synonyms must not also insert the word
        if CACurrentMediaTime() < suppressChooseUntil { suppressChooseUntil = 0; return }
        gridFeedback()
        guard !raw.isEmpty else { return }
        if !ui.promptFocused, chooseOverride(raw) { return }
        clearBarOverride()
        // Personalized: remember the fix you picked for the word you typed
        if prefs[.personalizedCorrections], let ci = ui.correctionIndex, ci < ui.predictions.count, ui.predictions[ci] == raw {
            let typed = TextScan.trailingWord(ctx)
            if !typed.isEmpty, typed != raw {
                personalQueue.async { Personalizer.shared.update { $0.recordAccepted(typed, fix: raw) } }
            }
        }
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
        if literal { store.addWord(w); reject(w, learn: false) }
        lastAutocorrect = nil
        updateAutoShift()
        syncContext()
        scheduleCheck()
    }

    // MARK: Panels

    /// Return / send in the prompt bar: AI Write, or the AI Reply instruction.
    func submitPrompt() {
        let p = ui.prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        if ui.promptTarget == .ask {
            setPromptFocused(false)
            if !p.isEmpty {
                if ui.panel == .reply { replyAskAI(p) } else { askAI(p) }
            }
            return
        }
        if ui.promptTarget == .ai && ui.tab == .ai {
            setPromptFocused(false)
            if ui.replyMode { replyWithPrefs(instruction: p) } else if !p.isEmpty { writeWithPrefs(p) }
            return
        }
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
        if !on && ui.promptTarget == .ask {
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
        if p != .none { refreshSource() }
        controller?.layoutForState()
        refreshEnvironment()
    }

    /// Selection in the field, else the visible draft around the cursor. Sparkle and menu tools never use the clipboard.
    func currentSource() -> (text: String, kind: TextSourceKind) {
        if let sel = proxy?.selectedText?.trimmingCharacters(in: .whitespacesAndNewlines), !sel.isEmpty {
            return (sel, .selected)
        }
        let draft = fieldText()
        if !draft.isEmpty { return (draft, .draft) }
        return ("", .empty)
    }

    func refreshSource() {
        let s = currentSource()
        ui.sourceText = s.text
        ui.sourceKind = s.kind
        ui.summaryCanImprove = !fieldText().isEmpty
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
        if ui.toolRow != .none && ui.toolRow != .tools { ui.toolRow = .tools }
        setPanel(.none)
        scheduleCheck()
    }

    // MARK: AI

    func targetText(for action: WriteAction) -> String {
        currentSource().text
    }

    func run(_ action: WriteAction) {
        gridFeedback()
        refreshSource()
        if ui.panel != .assistant { ui.tab = WriteAction.toneSet.contains(action) ? .rewrite : .ai; setPanel(.assistant) }
        ui.lastAction = action
        lastTask = nil
        ui.activeTool = nil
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

    func retry() {
        if let t = lastTask { runTask(t, tool: ui.activeTool); return }
        if let a = ui.lastAction { run(a) }
    }

    // MARK: AI tools (order set on the Feature Order screen)

    private var lastTask: AITask?

    func saveToolOrder(_ order: [AITool]) {
        ui.toolOrder = order
        store.toolOrder = order
    }

    func setTextPrefs(_ p: TextPrefs) {
        guard p != ui.textPrefs else { return }
        ui.textPrefs = p
        store.textPrefs = p
    }

    func setReplyMode(_ on: Bool) {
        gridFeedback()
        ui.replyMode = on
        ui.errorText = nil
        if ui.promptTarget == .ask { ui.promptTarget = .ai; ui.prompt = "" }
    }

    func toggleTextPrefs() {
        gridFeedback()
        if ui.promptFocused { setPromptFocused(false) }
        ui.showTextPrefs.toggle()
    }

    /// Text the tools work on: the selection, else the draft in the field, else a copied message.
    private func toolText() -> String {
        currentSource().text
    }

    func useTool(_ t: AITool) {
        gridFeedback()
        refreshSource()
        ui.errorText = nil
        ui.synonymResults = []
        switch t {
        case .reply:
            ui.toolPicker = .none
            openReply()
        case .toneChanger:
            ui.toolPicker = ui.toolPicker == .tone ? .none : .tone
            ui.activeTool = ui.toolPicker == .tone ? t : nil
        case .translate:
            ui.toolPicker = ui.toolPicker == .translate ? .none : .translate
            ui.activeTool = ui.toolPicker == .translate ? t : nil
        case .askAI:
            ui.toolPicker = .none
            ui.activeTool = t
            ui.promptTarget = .ask
            ui.prompt = ""
            setPromptFocused(true)
        case .continueText:
            ui.toolPicker = .none
            let x = toolText()
            guard !x.isEmpty else { ui.errorText = "Type something first, then tap Continue Text."; return }
            runTask(.continueText(x), tool: t)
        case .checkGrammar:
            ui.toolPicker = .none
            let x = toolText()
            guard !x.isEmpty else { ui.errorText = "Type or select some text first."; return }
            runTask(.checkGrammar(x), tool: t)
        case .paraphrase:
            ui.toolPicker = .none
            let x = toolText()
            guard !x.isEmpty else { ui.errorText = "Type or select some text first."; return }
            runTask(.paraphrase(x), tool: t)
        case .findSynonyms:
            ui.toolPicker = .none
            findSynonyms()
        }
    }

    func changeTone(_ tone: WritingTone) {
        gridFeedback()
        let x = toolText()
        guard !x.isEmpty else { ui.errorText = "Type or select some text first."; return }
        runTask(.tone(tone, text: x), tool: .toneChanger)
    }

    func translate(to lang: String) {
        gridFeedback()
        ui.translateLanguage = lang
        store.translateLanguage = lang
        let x = toolText()
        guard !x.isEmpty else { ui.errorText = "Type or select some text first."; return }
        runTask(.translate(x, language: lang), tool: .translate)
    }

    func askAI(_ q: String) {
        runTask(.ask(question: q, context: String(toolText().suffix(1000))), tool: .askAI)
    }

    /// Write mode: generate from the prompt using Text Preferences.
    func writeWithPrefs(_ prompt: String) {
        runTask(.write(prompt: prompt, prefs: ui.textPrefs), tool: nil)
    }

    /// Reply mode: answer the copied message (or the text in the field) using Text Preferences.
    func replyWithPrefs(instruction: String) {
        let src = replySourceText()
        guard !src.text.isEmpty else {
            ui.errorText = controller?.hasFullAccess == true
                ? "Copy the message you want to answer (long-press it > Copy), then tap ↑."
                : "Turn on Allow Full Access so WriteWise can read the message you copy, or type the message here."
            return
        }
        if src.from == "copied message" { store.remember("them", src.text) }
        runTask(.reply(message: String(src.text.suffix(2000)), prefs: ui.textPrefs, instruction: instruction), tool: nil)
    }

    /// The word the synonym tool works on: the selection, the word at the cursor, or the word just typed.
    private func synonymTarget() -> (word: String, deleteCount: Int, isSelection: Bool)? {
        guard let p = proxy else { return nil }
        if let sel = p.selectedText?.trimmingCharacters(in: .whitespacesAndNewlines), !sel.isEmpty, !sel.contains(" ") {
            return (sel, 0, true)
        }
        let before = p.documentContextBeforeInput ?? ""
        var trailingSpace = 0
        var chars = Array(before)
        while let l = chars.last, l == " " { chars.removeLast(); trailingSpace += 1 }
        var word = ""
        while let l = chars.last, l.isLetter || l == "'" { word.insert(l, at: word.startIndex); chars.removeLast() }
        guard !word.isEmpty, trailingSpace <= 1 else { return nil }
        return (word, word.count + trailingSpace, false)
    }

    private func findSynonyms() {
        guard let t = synonymTarget() else {
            ui.errorText = "Type or select a word, then tap Find Synonyms."
            return
        }
        ui.activeTool = .findSynonyms
        ui.synonymWord = t.word
        ui.result = nil
        let local = Thesaurus.shared.synonyms(for: t.word, limit: 8)
        if !local.isEmpty { ui.synonymResults = local; return }
        // not in the offline thesaurus: ask the AI (same engine chain)
        ui.busy = true
        let state = ui
        let allow = controller?.hasFullAccess ?? false
        let word = t.word
        let sentence = String((proxy?.documentContextBeforeInput ?? "").suffix(200))
        Task {
            let out = try? await AIService.runTask(.synonyms(word: word, sentence: sentence), allowNetwork: allow)
            await MainActor.run {
                state.busy = false
                let list = out.map { AITask.parseSynonyms($0.text, excluding: word) } ?? []
                if list.isEmpty { state.errorText = "No synonyms found for “\(word)”." } else {
                    state.synonymResults = list
                    if state.toolRow != .none { state.toolRow = .synonyms }
                }
            }
        }
    }

    func chooseSynonym(_ s: String) {
        gridFeedback()
        guard let p = proxy, let t = synonymTarget(), t.word == ui.synonymWord else { ui.synonymResults = []; return }
        var out = s
        if let f = t.word.first, f.isUppercase { out = s.prefix(1).uppercased() + s.dropFirst() }
        if t.isSelection {
            p.insertText(out)
        } else {
            let hadSpace = t.deleteCount > t.word.count
            for _ in 0..<t.deleteCount { p.deleteBackward() }
            p.insertText(hadSpace ? out + " " : out)
        }
        ui.synonymResults = []
        ui.synonymWord = out
        syncContext()
        scheduleCheck()
    }

    func runTask(_ task: AITask, tool: AITool?) {
        refreshSource()
        if ui.panel != .assistant { ui.tab = .ai; setPanel(.assistant) }
        lastTask = task
        ui.lastAction = nil
        ui.activeTool = tool
        ui.busy = true
        ui.errorText = nil
        ui.result = nil
        ui.showTextPrefs = false
        if ui.promptFocused { setPromptFocused(false) }
        let allow = controller?.hasFullAccess ?? false
        let state = ui
        Task {
            do {
                let out = try await AIService.runTask(task, allowNetwork: allow)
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

    func insertResult() {
        gridFeedback()
        guard let r = ui.result else { return }
        replaceField(with: r)
        ui.result = nil
        setPanel(.none)
    }

    func copyResult() {
        copyOutput(ui.result ?? "", errorSlot: .assistant)
    }

    func replaceWithResult() {
        gridFeedback()
        guard let r = ui.result else { return }
        replaceField(with: r)
        ui.result = nil
        setPanel(.none)
    }

    /// Replace the selection, or as much of the field as the host will let us walk, with `text`.
    /// Keyboards only see a limited window of text, so a very long field may not be fully replaced.
    /// Menu tool Apply: always replaces (selection, or the whole field) and offers Undo to the original.
    func replaceField(with text: String) {
        let g = gatherField()
        undoOriginal = g.text
        undoSelectionOnly = g.selected
        replaceField(with: text, selectionOnly: g.selected)
        lastOwnEdit = CACurrentMediaTime()
        presentUndo(label: "Applied", isFixed: false)
    }

    func replaceField(with text: String, selectionOnly: Bool) {
        guard let p = proxy else { return }
        if selectionOnly, let sel = p.selectedText, !sel.isEmpty {
            p.insertText(text)
        } else {
            FieldWriter.replaceAll(ProxyField(p), with: text)
        }
        updateAutoShift()
        syncContext()
        scheduleCheck()
    }

    enum CopySlot { case assistant, reply, summary }

    func copyOutput(_ text: String, errorSlot: CopySlot) {
        gridFeedback()
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        guard controller?.hasFullAccess == true else {
            let msg = "Turn on Allow Full Access to copy."
            switch errorSlot {
            case .assistant: ui.errorText = msg
            case .reply: ui.replyToolError = msg
            case .summary: ui.summaryError = msg
            }
            return
        }
        UIPasteboard.general.string = t
        showToast("Copied")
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
        prepareReplyPanel()
    }

    /// Load the copied message and visible chips, with nothing selected and no reply yet.
    func prepareReplyPanel() {
        replyDebounce?.cancel()
        replyGen.next()
        let src = replySourceText()
        ui.replySource = src.text
        ui.replyFrom = src.from
        ui.replyStyles = store.replyStyleIDs
        ui.replyBlendIDs = []
        ui.replyText = ""
        ui.replyBusy = false
        ui.replyEngine = ""
        ui.selectedReplyID = nil
        ui.replyError = ui.replyStyles.isEmpty
            ? "Turn on at least one AI Reply style in Settings, or hold the W logo and use the AI Reply style toggles."
            : nil
        ui.convoCount = store.conversation.count
        ui.replyPicker = .none
        ui.replySynonymResults = []
        ui.replyToolError = nil
        ui.replyToolBusy = false
        ui.replyActiveTool = nil
        ui.replies = []
    }

    private func fieldText() -> String {
        gatherField(moveOnly: true).text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Field text first. Reply may also use a copied message or the saved conversation if the field is empty.
    private func replySourceText() -> (text: String, from: String) {
        let s = currentSource()
        switch s.kind {
        case .selected: return (s.text, "selected text")
        case .draft: return (s.text, "text in this field")
        case .copied: return (s.text, "copied message")
        case .empty:
            // Only the field (or a copied message if the field is truly empty). Never a stale conversation turn.
            if controller?.hasFullAccess == true, UIPasteboard.general.hasStrings,
               let c = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines), !c.isEmpty {
                return (c, "copied message")
            }
            return ("", "")
        }
    }

    private var replyDebounce: DispatchWorkItem?
    private let replyDebounceSec: Double = 0.35

    /// Tap a visible chip: turn it green (selected for the blend) or off, then debounce one regeneration.
    func toggleBlendStyle(_ id: String) {
        gridFeedback()
        guard ui.replyStyles.contains(id) else { return }
        if let i = ui.replyBlendIDs.firstIndex(of: id) {
            ui.replyBlendIDs.remove(at: i)
        } else {
            ui.replyBlendIDs = ReplyCore.normalize(ui.replyBlendIDs + [id])
        }
        scheduleGenerateReply()
    }

    /// Wait briefly so tapping several chips makes one request, and cancel any in-flight reply.
    func scheduleGenerateReply() {
        replyDebounce?.cancel()
        replyGen.next()
        if ui.replyBlendIDs.isEmpty {
            ui.replyText = ""
            ui.replyBusy = false
            ui.replyEngine = ""
            ui.replyError = nil
            return
        }
        let work = DispatchWorkItem { [weak self] in self?.generateReplies() }
        replyDebounce = work
        DispatchQueue.main.asyncAfter(deadline: .now() + replyDebounceSec, execute: work)
    }

    /// Build one reply that blends every green chip. The Regenerate button calls this immediately.
    func generateReplies() {
        replyDebounce?.cancel()
        refreshSource()
        let src = replySourceText()
        ui.replySource = src.text
        ui.replyFrom = src.from
        ui.replyStyles = store.replyStyleIDs
        ui.replyBlendIDs = ui.replyBlendIDs.filter { ui.replyStyles.contains($0) }
        if ui.replyStyles.isEmpty {
            ui.replyText = ""
            ui.replyBusy = false
            ui.replyError = "Turn on at least one AI Reply style in Settings, or hold the W logo and use the AI Reply style toggles."
            return
        }
        if ui.replyBlendIDs.isEmpty {
            ui.replyText = ""
            ui.replyBusy = false
            ui.replyEngine = ""
            ui.replyError = nil
            return
        }
        if src.text.isEmpty && !ReplyCore.canOpenWithoutMessage(ui.replyBlendIDs) {
            ui.replyText = ""
            ui.replyBusy = false
            ui.replyError = controller?.hasFullAccess == true
                ? "Copy the message you want to answer (long-press it > Copy), then tap a style. Good Morning, How's Your Day, My Day Update and Greetings also work with no message."
                : "Turn on Allow Full Access so WriteWise can read the message you copy, or type the message here. Good Morning, How's Your Day, My Day Update and Greetings also work with no message."
            return
        }
        let draft: String
        if src.text.isEmpty {
            draft = ""
        } else if src.from == "copied message" {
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
        replyToolGen.next()
        ui.replyPicker = .none
        ui.replySynonymResults = []
        ui.replyToolError = nil
        ui.replyToolBusy = false
        ui.replyActiveTool = nil
        let g = replyGen.next()
        let gen = replyGen
        let state = ui
        let allow = controller?.hasFullAccess ?? false
        let styles = ui.replyBlendIDs
        let instruction = ui.replyInstruction
        let message = src.text
        Task { [weak self] in
            let ok = await AIService.generateReply(styles: styles, history: history, latest: message, draft: draft,
                                          instruction: instruction, allowNetwork: allow) { text, engine in
                guard gen.isCurrent(g) else { return }
                state.replyText = text
                state.replyEngine = engine
                state.selectedReplyID = "reply"
            }
            await MainActor.run {
                guard gen.isCurrent(g) else { return }
                state.replyBusy = false
                if !ok, state.replyText.isEmpty {
                    state.replyError = AIService.needsKeyNotice
                    self?.showToast(AIService.needsKeyNotice)
                }
            }
        }
    }

    func setReplyStyles(_ ids: [String]) {
        store.replyStyleIDs = ids
        ui.replyStyles = store.replyStyleIDs
    }

    func setReplyStyle(_ id: String, on: Bool) {
        gridFeedback()
        setReplyStyles(ReplyCore.set(id, on: on, in: store.replyStyleIDs))
    }

    func toggleReplyStyle(_ id: String) {
        setReplyStyle(id, on: !store.replyStyleIDs.contains(id))
        ui.replyBlendIDs = ui.replyBlendIDs.filter { ui.replyStyles.contains($0) }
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
        if !ui.replyBlendIDs.isEmpty { generateReplies() }
    }

    func selectReply(_ id: String) {
        gridFeedback()
        ui.selectedReplyID = id
        ui.replyPicker = .none
        ui.replySynonymResults = []
        ui.replyToolError = nil
    }

    func insertReply(_ card: ReplyCard) {
        insertReplyText(card.text)
    }

    func insertCurrentReply() { insertReplyText(ui.replyText) }

    func replaceCurrentReply() {
        gridFeedback()
        guard !ui.replyText.isEmpty else { return }
        replaceField(with: ui.replyText)
        store.remember("me", ui.replyText)
        ui.convoCount = store.conversation.count
        setPanel(.none)
    }

    func copyCurrentReply() {
        copyOutput(ui.replyText, errorSlot: .reply)
    }

    func retryReply() {
        generateReplies()
    }

    private func insertReplyText(_ text: String) {
        gridFeedback()
        guard !text.isEmpty else { return }
        replaceField(with: text)
        store.remember("me", text)
        ui.convoCount = store.conversation.count
        setPanel(.none)
    }

    // MARK: Feature Order tools inside AI Reply (transform a draft, then insert)

    private let replyToolGen = Generation()

    private func currentReplyTarget(for tool: AITool) -> ReplyToolTarget? {
        let draft = ui.replyText.trimmingCharacters(in: .whitespacesAndNewlines)
        return ReplyToolApply.target(tool: tool, selectedID: "reply",
                                     drafts: draft.isEmpty ? [] : [("reply", ui.replyText)],
                                     incoming: ui.replySource)
    }

    func useReplyTool(_ t: AITool) {
        gridFeedback()
        ui.replyToolError = nil
        ui.replySynonymResults = []
        guard t != .reply, !ui.replyBusy else { return }
        switch t {
        case .reply:
            break
        case .toneChanger:
            ui.replyPicker = ui.replyPicker == .tone ? .none : .tone
            ui.replyActiveTool = ui.replyPicker == .tone ? t : nil
        case .translate:
            ui.replyPicker = ui.replyPicker == .translate ? .none : .translate
            ui.replyActiveTool = ui.replyPicker == .translate ? t : nil
        case .askAI:
            ui.replyPicker = .none
            ui.replyActiveTool = t
            ui.promptTarget = .ask
            ui.prompt = ""
            setPromptFocused(true)
        case .continueText, .checkGrammar, .paraphrase:
            ui.replyPicker = .none
            ui.replyActiveTool = t
            startReplyTool(t)
        case .findSynonyms:
            ui.replyPicker = .none
            ui.replyActiveTool = t
            findReplySynonyms()
        }
    }

    func changeReplyTone(_ tone: WritingTone) {
        gridFeedback()
        guard let tgt = currentReplyTarget(for: .toneChanger) else { missingReplyTarget(.toneChanger); return }
        runReplyTask(.tone(tone, text: tgt.text), tool: .toneChanger, target: tgt)
    }

    func translateReply(to lang: String) {
        gridFeedback()
        ui.translateLanguage = lang
        store.translateLanguage = lang
        guard let tgt = currentReplyTarget(for: .translate) else { missingReplyTarget(.translate); return }
        runReplyTask(.translate(tgt.text, language: lang), tool: .translate, target: tgt)
    }

    func replyAskAI(_ q: String) {
        let tgt = currentReplyTarget(for: .askAI)
        let ctx: String
        switch tgt {
        case .draft(_, let text):
            ctx = "Reply draft I wrote:\n\"\"\"\n\(text)\n\"\"\"\n\nIncoming message:\n\"\"\"\n\(ui.replySource)\n\"\"\""
        case .incoming(let text):
            ctx = "Incoming message:\n\"\"\"\n\(text)\n\"\"\""
        case .none:
            ctx = ui.replySource.isEmpty ? "" : "Incoming message:\n\"\"\"\n\(ui.replySource)\n\"\"\""
        }
        runReplyTask(.ask(question: q, context: String(ctx.suffix(2000))), tool: .askAI, target: tgt)
    }

    private func missingReplyTarget(_ tool: AITool) {
        ui.replyToolError = ui.replySource.isEmpty
            ? "Copy the message you want to answer, generate a reply, then tap \(tool.title)."
            : "Generate a reply first, then tap \(tool.title) to change it."
    }

    private func startReplyTool(_ tool: AITool) {
        guard let tgt = currentReplyTarget(for: tool) else { missingReplyTarget(tool); return }
        let task: AITask
        switch tool {
        case .continueText: task = .continueText(tgt.text)
        case .checkGrammar: task = .checkGrammar(tgt.text)
        case .paraphrase: task = .paraphrase(tgt.text)
        default: return
        }
        runReplyTask(task, tool: tool, target: tgt)
    }

    private func findReplySynonyms() {
        guard let tgt = currentReplyTarget(for: .findSynonyms),
              let r = ReplyToolApply.replaceLastWord(tgt.text, with: "") else {
            ui.replyToolError = "Generate a reply first, then tap Find Synonyms — it offers alternatives for the last word of the selected reply."
            return
        }
        let word = r.word
        ui.replySynonymWord = word
        let local = Thesaurus.shared.synonyms(for: word, limit: 8)
        if !local.isEmpty { ui.replySynonymResults = local; return }
        ui.replyToolBusy = true
        let state = ui
        let allow = controller?.hasFullAccess ?? false
        let g = replyToolGen.next()
        let gen = replyToolGen
        Task {
            let out = try? await AIService.runTask(.synonyms(word: word, sentence: String(tgt.text.suffix(200))), allowNetwork: allow)
            await MainActor.run {
                guard gen.isCurrent(g) else { return }
                state.replyToolBusy = false
                let list = out.map { AITask.parseSynonyms($0.text, excluding: word) } ?? []
                if list.isEmpty { state.replyToolError = "No synonyms found for “\(word)”." } else { state.replySynonymResults = list }
            }
        }
    }

    func chooseReplySynonym(_ s: String) {
        gridFeedback()
        guard let tgt = currentReplyTarget(for: .findSynonyms),
              let r = ReplyToolApply.replaceLastWord(tgt.text, with: s),
              r.word.lowercased() == ui.replySynonymWord.lowercased() else {
            ui.replySynonymResults = []
            return
        }
        applyReplyToolResult(r.text, target: tgt, tool: .findSynonyms)
        ui.replySynonymResults = []
        ui.replySynonymWord = s
    }

    private func runReplyTask(_ task: AITask, tool: AITool, target: ReplyToolTarget?) {
        ui.replyToolBusy = true
        ui.replyToolError = nil
        ui.replyActiveTool = tool
        if ui.promptFocused { setPromptFocused(false) }
        let g = replyToolGen.next()
        let gen = replyToolGen
        let state = ui
        let allow = controller?.hasFullAccess ?? false
        let append = (tool == .continueText)
        let original = target?.text ?? ""
        Task {
            do {
                let out = try await AIService.runTask(task, allowNetwork: allow)
                await MainActor.run {
                    guard gen.isCurrent(g) else { return }
                    var text = out.text
                    if append { text = ReplyToolApply.appendContinuation(original: original, addition: text) }
                    applyReplyToolResult(text, target: target, tool: tool, engine: out.engine)
                    state.replyToolBusy = false
                }
            } catch {
                let msg = error.localizedDescription
                await MainActor.run {
                    guard gen.isCurrent(g) else { return }
                    state.replyToolError = msg
                    state.replyToolBusy = false
                }
            }
        }
    }

    private func applyReplyToolResult(_ text: String, target: ReplyToolTarget?, tool: AITool, engine: String? = nil) {
        guard !text.isEmpty else { return }
        if let engine { ui.replyEngine = engine }
        ui.replyText = text
        ui.selectedReplyID = "reply"
    }

    // MARK: Typing latency (measured in the key grid, shown in the app's diagnostics)

    func saveLatencyStats() {
        flushPersonalization()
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
        // Opt-in only (Settings): the mic opens the WriteWise Voice tab and the text comes back.
        if store.voiceViaApp { micHandoff(); return }
        // Default: record inside the keyboard. Only if this phone refused the keyboard mic does it use the warm session.
        if store.micCaptureBroken { startWarmVoice(); return }
        startDictation()
    }

    /// Long-press on the mic: open the full Voice tab (never while recording).
    func micLongPressed() {
        guard ui.panel != .dictation else { return }
        micHandoff()
    }

    func retryVoice() {
        if store.micCaptureBroken { startWarmVoice() } else { startDictation() }
    }

    func retryKeyboardMic() {
        store.micCaptureBroken = false
        startDictation()
    }

    func setVoiceViaApp(_ on: Bool) {
        store.voiceViaApp = on
        ui.voiceViaApp = on
    }

    func startDictation() {
        dictation?.cancel()
        dict.reset()
        resetLive()
        ui.toolRow = .none
        setPanel(.dictation)
        guard let c = controller else { return }
        store.recordKeyboardStatus(fullAccess: c.hasFullAccess)
        guard c.hasFullAccess else {
            store.keyboardMicLog = "Step 1 Full Access: NO (hasFullAccess = false)"
            dict.phase = .error(.needsFullAccess)
            controller?.layoutForState()
            return
        }
        // Speech + the hidden web view are created only here, on a mic tap — never at keyboard launch.
        let cap: WebAudioCapture
        if let existing = webCapture { cap = existing } else { cap = WebAudioCapture(); webCapture = cap }
        let d = KeyboardDictation(capture: cap, host: c.view)
        dictation = d
        let state = dict
        let before = proxy?.documentContextBeforeInput ?? ""
        livePrefix = (before.last.map { !$0.isWhitespace } ?? false) ? " " : ""
        d.onStarted = { onDevice in
            state.onDevice = onDevice
            state.startedAt = Date()
            withAnimation(.easeOut(duration: 0.2)) { state.phase = .listening }
        }
        d.onText = { [weak self] t in
            state.transcript = t
            self?.writeLive(t)
        }
        d.onLevel = { l in state.push(l) }
        d.onError = { [weak self] e in
            guard let self = self else { return }
            self.dictation = nil
            if e.shouldTryWarm && !self.store.voiceViaApp {
                // The extension was refused the mic (or couldn't capture): remember it and use the warm session.
                self.store.micCaptureBroken = true
                self.startWarmVoice(reason: e.message)
                return
            }
            state.phase = .error(e)
            self.controller?.layoutForState()
        }
        d.onAutoFinish { [weak self] text in self?.dictationFinished(text) }
        d.start()
    }

    func finishDictation() {
        if warmState != .idle { stopWarmRecording(); return }
        guard let d = dictation else { closePanel(); return }
        dict.phase = .finishing
        d.stop { [weak self] text in self?.dictationFinished(text) }
    }

    // MARK: Live voice typing into the host field

    /// What this dictation has written into the field so far (without the leading space).
    private var liveWritten = ""
    private var livePrefix = ""
    private var liveBroken = false

    private func resetLive() {
        liveWritten = ""
        livePrefix = ""
        liveBroken = false
    }

    /// Replace the previous partial with `text`, touching only the changed tail (like iPhone dictation).
    private func writeLive(_ raw: String) {
        guard !liveBroken, let p = proxy else { return }
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty || !liveWritten.isEmpty else { return }
        let old = liveWritten.isEmpty ? "" : livePrefix + liveWritten
        let new = text.isEmpty ? "" : livePrefix + text
        if !old.isEmpty {
            let before = p.documentContextBeforeInput ?? ""
            // The user moved the cursor or typed: stop rewriting; the final text is inserted at the cursor.
            if !before.hasSuffix(String(old.suffix(min(old.count, 40)))) { liveBroken = true; return }
        }
        let common = zip(old, new).prefix(while: { $0.0 == $0.1 }).count
        let drop = old.count - common
        for _ in 0..<drop { p.deleteBackward() }
        let add = String(new.dropFirst(common))
        if !add.isEmpty { p.insertText(add) }
        liveWritten = text
        lastOwnEdit = CACurrentMediaTime()
    }

    private func dictationFinished(_ text: String) {
        dictation = nil
        let raw = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { resetLive(); setPanel(.none); return }
        writeLive(raw)                       // make sure the last words are in the field
        let mode = store.voiceMode
        let allow = controller?.hasFullAccess ?? false
        let polish = dict.polish
        setPanel(.none)
        Task { [weak self] in
            let prepared = await self?.prepareTranscript(raw, mode: mode, polish: polish, allowNetwork: allow) ?? raw
            await MainActor.run {
                guard let self = self else { return }
                if self.store.voiceReplacesField {
                    // Default: the cleaned text REPLACES the whole field (old text + raw live words), once.
                    self.replaceFieldAfterVoice(prepared)
                } else if self.liveWritten.isEmpty {
                    self.insertSmart(prepared)
                } else if !self.liveBroken {
                    self.writeLive(prepared)          // processed text replaces the live words in place
                }
                if !self.store.voiceReplacesField, self.liveBroken, !self.liveWritten.isEmpty, let p = self.proxy {
                    // Cursor moved: swap the raw words for the cleaned text across the whole field, never append.
                    let field = self.gatherField(moveOnly: true).text
                    let next = FieldWriter.substitute(in: field, raw: self.liveWritten, cleaned: prepared) ?? field
                    FieldWriter.replaceAll(ProxyField(p), with: next)
                    self.lastOwnEdit = CACurrentMediaTime()
                }
                self.store.updateVoiceMemory { $0.noteUsed(prepared) }
                self.lastVoiceInsert = (prepared, CACurrentMediaTime())
                self.resetLive()
                self.dict.reset()
                self.syncContext()
                self.updateAutoShift()
                self.scheduleCheck()
                self.armVoiceEditWatch()
            }
        }
    }

    /// Voice ✓: read the whole field (same full-field reader as the AI tools), replace it with the cleaned
    /// dictation exactly once, and offer Undo back to what was there.
    func replaceFieldAfterVoice(_ cleaned: String) {
        guard let p = proxy else { return }
        let field = gatherField(moveOnly: true).text
        undoOriginal = field
        undoSelectionOnly = false
        let next = VoiceText.finalField(field: field, raw: liveWritten, cleaned: cleaned, replaceWhole: true)
        FieldWriter.replaceAll(ProxyField(p), with: next)
        lastOwnEdit = CACurrentMediaTime()
        presentUndo(label: "Voice", isFixed: false)
        updateAutoShift()
    }

    func setVoiceReplacesField(_ on: Bool) {
        store.voiceReplacesField = on
        ui.voiceReplacesField = on
    }

    /// Frees the hidden web view (and its memory) when the keyboard goes away.
    func releaseAudio() {
        webCapture?.tearDown()
        webCapture = nil
        warmClientStore?.release()
        warmClientStore = nil
    }

    func copyDictationDetails(_ e: DictationError) {
        UIPasteboard.general.string = e.message + "\n\n" + e.detail
        showToast("Mic details copied")
    }

    func cancelDictation() {
        if warmState != .idle {
            if warmState != .finishing { warmClientStore?.cancel() }   // already transcribing: let the text arrive
            warmState = .idle
            warmTimeout?.cancel()
        }
        dictation?.cancel()
        dictation = nil
        dict.reset()
        resetLive()                         // words already typed live stay in the field
        setPanel(.none)
    }

    /// Hidden fallback: only offered inside the mic error message.
    func openApp(_ path: String) {
        if let url = URL(string: "writewise://\(path)") { controller?.openContainer(url) }
    }

    func checkPendingDictation() {
        // Back from "Open WriteWise once": tell the user the voice session is on.
        if case .error(let e) = dict.phase, case .needsWarm = e {
            warmClient().ping { [weak self] alive in
                guard let self = self, alive, case .error(let e2) = self.dict.phase, case .needsWarm = e2 else { return }
                self.dict.reset()
                self.setPanel(.none)
                self.showToast("Voice is on — tap the mic to talk", seconds: 3)
            }
        }
        if let t = store.takePendingDictation() {
            store.awaitingDictationAt = nil
            store.awaitingDictationClip = nil
            insertSmart(t)
            showToast("Inserted text from WriteWise")
            return
        }
        // Free Apple ID sideloads often can't share App Group settings; the Dictate tab also copies the text.
        guard let at = store.awaitingDictationAt, Date().timeIntervalSince(at) < 900 else { return }
        store.awaitingDictationAt = nil
        let before = store.awaitingDictationClip
        store.awaitingDictationClip = nil
        guard controller?.hasFullAccess == true,
              let t = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines),
              !t.isEmpty, t != before else { return }
        insertSmart(t)
        showToast("Inserted text from WriteWise")
    }

    /// Fallback only, when in-keyboard voice typing can't start (no Full Access, or it failed).
    /// The top-bar mic never calls this first — it stays inside the keyboard.
    func micHandoff() {
        gridFeedback()
        store.awaitingDictationAt = Date()
        store.awaitingDictationClip = UIPasteboard.general.string
        showToast("Opening WriteWise Voice — talk, tap stop, then swipe back")
        openApp("dictate")
    }

    // MARK: Warm voice session (app records in the background; the keyboard button drives it)

    enum WarmState { case idle, starting, recording, finishing }
    private(set) var warmState: WarmState = .idle
    private var warmClientStore: KeyboardWarm?
    private var warmTimeout: DispatchWorkItem?
    private var warmPasteCount = 0

    private func warmClient() -> KeyboardWarm {
        if let w = warmClientStore { return w }
        let w = KeyboardWarm()
        w.onStarted = { [weak self] in
            guard let self = self, self.warmState == .starting else { return }
            self.warmTimeout?.cancel()
            self.warmState = .recording
            self.dict.startedAt = Date()
            withAnimation(.easeOut(duration: 0.2)) { self.dict.phase = .listening }
        }
        w.onLevel = { [weak self] l in
            guard let self = self, self.warmState == .recording else { return }
            self.dict.push(CGFloat(l))
        }
        w.onResult = { [weak self] in self?.warmResult() }
        w.onEmpty = { [weak self] in self?.warmEnded(toast: "Didn't catch that — try again") }
        w.onFailed = { [weak self] in self?.warmEnded(toast: "Voice couldn't transcribe that — try again") }
        w.onCold = { [weak self] in
            guard let self = self, self.warmState != .idle else { return }
            self.warmState = .idle
            self.warmTimeout?.cancel()
            self.dict.phase = .error(.needsWarm("The voice session in WriteWise ended."))
            self.controller?.layoutForState()
        }
        warmClientStore = w
        return w
    }

    /// Mic tap on a phone where the keyboard itself can't record. Never opens the app by itself.
    func startWarmVoice(reason: String? = nil) {
        dictation?.cancel()
        dictation = nil
        dict.reset()
        dict.viaWarm = true
        resetLive()
        ui.toolRow = .none
        setPanel(.dictation)
        guard let c = controller else { return }
        store.recordKeyboardStatus(fullAccess: c.hasFullAccess)
        guard c.hasFullAccess else {
            dict.phase = .error(.needsFullAccess)
            c.layoutForState()
            return
        }
        warmClient().ping { [weak self] alive in
            guard let self = self, self.ui.panel == .dictation, self.warmState == .idle else { return }
            if alive {
                self.beginWarmRecording()
            } else {
                self.dict.phase = .error(.needsWarm(reason ?? ""))
                self.controller?.layoutForState()
            }
        }
    }

    private func beginWarmRecording() {
        warmState = .starting
        dict.phase = .starting
        dict.viaWarm = true
        warmClient().start()
        scheduleWarmTimeout(4) { [weak self] in
            guard let self = self, self.warmState == .starting else { return }
            self.warmState = .idle
            self.dict.phase = .error(.needsWarm("WriteWise didn't answer the voice session."))
            self.controller?.layoutForState()
        }
    }

    private func stopWarmRecording() {
        guard warmState == .starting || warmState == .recording else { return }
        warmState = .finishing
        dict.phase = .finishing
        warmPasteCount = UIPasteboard.general.changeCount
        warmClient().stop()
        scheduleWarmTimeout(120) { [weak self] in
            guard let self = self, self.warmState == .finishing else { return }
            self.warmState = .idle
            self.dict.reset()
            self.setPanel(.none)
            self.showToast("Transcribing took too long — try again", seconds: 3)
        }
    }

    private func scheduleWarmTimeout(_ seconds: Double, _ work: @escaping () -> Void) {
        warmTimeout?.cancel()
        let item = DispatchWorkItem(block: work)
        warmTimeout = item
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: item)
    }

    private func warmEnded(toast: String) {
        guard warmState != .idle else { return }
        warmTimeout?.cancel()
        warmState = .idle
        dict.reset()
        setPanel(.none)
        showToast(toast, seconds: 3)
    }

    private func warmResult() {
        guard warmState == .finishing else { return }
        warmTimeout?.cancel()
        warmState = .idle
        var text = store.takePendingDictation()
        if text == nil, controller?.hasFullAccess == true, UIPasteboard.general.changeCount != warmPasteCount {
            text = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        dict.reset()
        setPanel(.none)
        guard let t = text, !t.isEmpty else {
            showToast("Transcribed, but the text didn't reach the keyboard — check Allow Full Access", seconds: 4)
            return
        }
        if store.voiceReplacesField { replaceFieldAfterVoice(t) } else { insertSmart(t) }
        store.updateVoiceMemory { $0.noteUsed(t) }
        lastVoiceInsert = (t, CACurrentMediaTime())
        syncContext()
        updateAutoShift()
        scheduleCheck()
        armVoiceEditWatch()
    }

    /// Error card button: the one-time trip to the app that starts the voice session.
    func enableWarmVoice() {
        gridFeedback()
        showToast("Start the voice session, then swipe back", seconds: 3)
        openApp("warm")
    }

    /// Logo tap: show or hide the straight tool row in place of the predictions.
    func toggleAIMenu() {
        gridFeedback()
        if ui.toolRow != .none {
            ui.toolRow = .none
            if ui.panel == .menu { setPanel(.none) }
            return
        }
        if ui.panel == .dictation { finishDictation() }
        if ui.panel == .settings || ui.panel == .issues { setPanel(.none) }
        ui.toolRow = .tools
    }

    /// TypeAI-style row: Write first, then the ordered tools, plus Expand, Shorten and Summarize.
    var menuItems: [MenuItem] { [.write] + ui.toolOrder.map { MenuItem.tool($0) } + [.expand, .shorten, .summarize] }

    func backToTools() { gridFeedback(); ui.toolRow = .tools }

    func chooseMenuItem(_ m: MenuItem) {
        switch m {
        case .summarize:
            gridFeedback()
            ui.activeTool = nil
            run(.summarize)
        case .expand:
            gridFeedback()
            ui.activeTool = nil
            run(.lengthen)
        case .shorten:
            gridFeedback()
            ui.activeTool = nil
            run(.shorten)
        case .write:
            gridFeedback()
            ui.activeTool = nil
            ui.lastAction = nil
            ui.errorText = nil
            ui.result = nil
            ui.tab = .ai
            ui.replyMode = false
            ui.promptTarget = .ai
            ui.prompt = ""
            if ui.panel != .assistant { setPanel(.assistant) }
            setPromptFocused(true)
        case .tool(let t): chooseMenuTool(t)
        }
    }

    func chooseMenuTool(_ t: AITool) {
        gridFeedback()
        ui.errorText = nil
        switch t {
        case .reply:
            ui.toolRow = .replyStyles
            if ui.panel != .reply { setPanel(.reply); prepareReplyPanel() }
        case .toneChanger:
            ui.activeTool = t
            ui.toolRow = .tones
        case .translate:
            ui.activeTool = t
            ui.toolRow = .languages
        case .findSynonyms:
            useTool(t)
            if ui.panel != .assistant { setPanel(.assistant) }
            if !ui.synonymResults.isEmpty { ui.toolRow = .synonyms }
        default:
            useTool(t)
        }
    }

    func chooseTone(_ t: WritingTone) { changeTone(t) }
    func pickSynonymFromRow(_ w: String) {
        chooseSynonym(w)
        ui.toolRow = .tools
        if ui.panel == .assistant { setPanel(.none) }
    }
    func chooseLanguage(_ l: String) { translate(to: l) }

    private var lastSummary: (WriteAction, String, String)?

    /// Sparkle: improve/fix, or summarize if long, and write the result directly into the host field.
    func openSummary() { sparkleTapped() }

    func improveDraft() {
        gridFeedback()
        let d = fieldText()
        guard !d.isEmpty else { ui.summaryError = "Type a draft first."; return }
        ui.sourceText = d
        ui.sourceKind = .draft
        runSummary(.improve, text: d, note: "your draft")
    }

    func retrySummary() {
        if let last = lastSummary {
            runSummary(last.0, text: last.1, note: last.2)
        } else {
            let s = currentSource()
            guard !s.text.isEmpty else { return }
            runSummary(.summarize, text: s.text, note: s.kind == .draft ? "your draft" : s.kind.title.lowercased())
        }
    }

    private func runSummary(_ action: WriteAction, text: String, note: String) {
        lastSummary = (action, text, note)
        ui.summaryBusy = true
        ui.summaryError = nil
        let state = ui
        let allow = controller?.hasFullAccess ?? false
        Task {
            do {
                let out = try await AIService.run(action, text: text, allowNetwork: allow)
                await MainActor.run {
                    state.summaryText = out.text
                    state.summaryEngine = out.engine + (note.isEmpty ? "" : " · from \(note)")
                    state.summaryBusy = false
                }
            } catch {
                let msg = error.localizedDescription
                await MainActor.run { state.summaryError = msg; state.summaryBusy = false }
            }
        }
    }

    func insertSummary() {
        gridFeedback()
        guard !ui.summaryText.isEmpty else { return }
        replaceField(with: ui.summaryText)
        setPanel(.none)
    }

    func replaceSummary() {
        gridFeedback()
        guard !ui.summaryText.isEmpty else { return }
        replaceField(with: ui.summaryText)
        setPanel(.none)
    }

    func copySummary() {
        copyOutput(ui.summaryText, errorSlot: .summary)
    }

    // MARK: Field walk (long pasted text)

    private func utf16Len(_ s: String) -> Int { (s as NSString).length }

    /// Walk the caret as far as the host allows so we can read (and later replace) more than one context window.
    /// Leaves the caret at the end of the reachable text. Returns the gathered string.
    @discardableResult
    func gatherField(moveOnly: Bool = false) -> (text: String, selected: Bool) {
        guard let p = proxy else { return ("", false) }
        if !moveOnly, let sel = p.selectedText, !sel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return (sel, true)
        }
        return (FieldWriter.readAll(ProxyField(p), restoreCaret: true), false)
    }

    private func eraseFieldFromEnd(_ p: UITextDocumentProxy) {
        for _ in 0..<80 {
            let before = p.documentContextBeforeInput ?? ""
            if before.isEmpty { break }
            let n = before.count
            if n == 0 { break }
            for _ in 0..<n { p.deleteBackward() }
            let now = p.documentContextBeforeInput ?? ""
            if now == before { break }
        }
    }

    // MARK: Sparkle — write into the host field

    private let sparkleGen = Generation()
    private var sparkleOriginal: String?
    private var sparkleWritten = ""
    private var sparkleSelectionOnly = false
    private var undoOriginal: String?
    private var undoSelectionOnly = false

    private var sparkleRound = 0
    private var sparkleFirstJob: SparkleJob = .improve
    /// The last full result sparkle wrote; if the field no longer holds it, the next tap starts fresh.
    private var sparkleLastOutput = ""

    /// Sparkle: the do-everything AI on the message field. First tap picks the job; each further tap
    /// replaces the field with a different version built from the ORIGINAL text.
    func sparkleTapped() {
        gridFeedback()
        if ui.panel == .dictation { finishDictation() }
        if ui.panel != .none { setPanel(.none) }
        ui.toolRow = .none
        let gathered = gatherField()
        let visible = gathered.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !visible.isEmpty else {
            showToast("Type or paste some text in the message field first")
            return
        }
        let norm: (String) -> String = { $0.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ") }
        let continuing = sparkleOriginal != nil && !sparkleLastOutput.isEmpty && norm(visible) == norm(sparkleLastOutput)
        if continuing {
            sparkleRound += 1
        } else {
            sparkleOriginal = visible
            sparkleRound = 0
            sparkleFirstJob = SparkleJob.pick(visible, typedByUser: typedChars * 2 >= visible.count)
            undoOriginal = visible
        }
        let source = sparkleOriginal ?? visible
        if undoOriginal == nil { undoOriginal = source }
        undoSelectionOnly = gathered.selected
        sparkleSelectionOnly = gathered.selected
        sparkleWritten = ""
        ui.sparkleBusy = true
        let job = SparkleJob.cycle(first: sparkleFirstJob, round: sparkleRound)
        let action: WriteAction
        switch job {
        case .summarize: action = .summarize
        case .reply: action = .reply
        case .expand, .rewriteDetailed: action = .lengthen
        case .improve: action = .improve
        }
        let extra = job.instructions(variation: sparkleRound)
        let g = sparkleGen.next()
        let allow = controller?.hasFullAccess ?? false
        let state = ui
        Task { [weak self] in
            do {
                let out = try await AIService.runStreaming(action, text: source, prompt: extra, allowNetwork: allow, long: true) { chunk, _ in
                    self?.writeSparkleChunk(chunk, gen: g)
                }
                await MainActor.run {
                    guard let self = self, self.sparkleGen.isCurrent(g) else { return }
                    state.sparkleBusy = false
                    self.sparkleLastOutput = self.sparkleWritten.isEmpty ? out.text : self.sparkleWritten
                    self.presentUndo(label: job.label, isFixed: false)
                }
            } catch {
                let msg = error.localizedDescription
                await MainActor.run {
                    guard let self = self, self.sparkleGen.isCurrent(g) else { return }
                    state.sparkleBusy = false
                    if self.sparkleWritten.isEmpty && self.sparkleRound == 0 { self.undoOriginal = nil; self.sparkleOriginal = nil }
                    self.showToast(msg)
                }
            }
        }
    }

    private func writeSparkleChunk(_ chunk: String, gen: Int) {
        guard sparkleGen.isCurrent(gen), let p = proxy else { return }
        let t = chunk
        guard !t.isEmpty else { return }
        if sparkleWritten.isEmpty {
            replaceField(with: t, selectionOnly: sparkleSelectionOnly)
            sparkleWritten = t
            return
        }
        if t.hasPrefix(sparkleWritten) {
            let suffix = String(t.dropFirst(sparkleWritten.count))
            if !suffix.isEmpty {
                p.insertText(suffix)
                sparkleWritten = t
            }
        } else {
            for _ in 0..<sparkleWritten.count { p.deleteBackward() }
            p.insertText(t)
            sparkleWritten = t
        }
        lastOwnEdit = CACurrentMediaTime()
    }

    /// Auto Grammar's last edit: the fixed text now at the end of the field, and what it replaced.
    private var grammarUndo: (fixed: String, original: String)?
    private var undoHideWork: DispatchWorkItem?

    /// Undo lives in the bar (where the predictions are), so the keyboard height never jumps.
    func presentUndo(label: String, isFixed: Bool) {
        ui.undoLabel = label
        ui.undoIsFixed = isFixed
        ui.undoVisible = undoOriginal != nil || grammarUndo != nil
        undoHideWork?.cancel()
        let w = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            if self.ui.undoIsFixed { self.grammarUndo = nil; self.ui.undoVisible = self.undoOriginal != nil }
        }
        undoHideWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + (isFixed ? 2.5 : 30), execute: w)
    }

    func undoLastChange() {
        gridFeedback()
        if let g = grammarUndo, let p = proxy {
            grammarUndo = nil
            if (p.documentContextBeforeInput ?? "").hasSuffix(g.fixed) {
                for _ in 0..<g.fixed.count { p.deleteBackward() }
                p.insertText(g.original)
                lastOwnEdit = CACurrentMediaTime()
                syncContext()
            }
            ui.undoVisible = undoOriginal != nil
            return
        }
        guard let orig = undoOriginal else { clearUndo(); return }
        sparkleGen.next()
        ui.sparkleBusy = false
        replaceField(with: orig, selectionOnly: undoSelectionOnly)
        clearUndo()
        sparkleOriginal = nil
        sparkleWritten = ""
        showToast("Undone")
    }

    func clearUndo() {
        undoOriginal = nil
        grammarUndo = nil
        if ui.undoVisible { ui.undoVisible = false }
    }

    /// Per keystroke: just flag checks, no layout and no proxy reads.
    func dismissUndoIfTyping() {
        if sparkleOriginal != nil, !ui.sparkleBusy { sparkleOriginal = nil; sparkleLastOutput = "" }
        if undoOriginal != nil, !ui.sparkleBusy { clearUndo() }
    }

    func applyPreviewResult() {
        gridFeedback()
        ui.toolRow = .none
        if ui.panel == .reply {
            let t = ui.replyText.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !t.isEmpty else { return }
            replaceField(with: t)
            setPanel(.none)
            return
        }
        if let r = ui.result, !r.isEmpty {
            if ui.activeTool == .continueText {
                let field = gatherField(moveOnly: true).text.trimmingCharacters(in: .whitespacesAndNewlines)
                replaceField(with: field.isEmpty ? r : field + " " + r)
                ui.result = nil
                setPanel(.none)
            } else if ui.activeTool == .askAI {
                replaceField(with: r)
                ui.result = nil
                setPanel(.none)
            } else {
                replaceWithResult()
            }
            return
        }
        if !ui.summaryText.isEmpty { replaceSummary() }
    }

    // MARK: Voice transcript insert + My Voice

    private var lastVoiceInsert: (text: String, at: CFTimeInterval)?
    private var voiceEditWork: DispatchWorkItem?

    func prepareTranscript(_ raw: String, mode: VoiceMode, polish: Bool, allowNetwork: Bool) async -> String {
        let custom = store.voiceCorrections + store.voiceMemory.corrections
        let repaired = PidginEnglish.repair(raw, custom: custom)
        switch mode {
        case .nigerian:
            return polish ? DictationPolish.polish(repaired) : repaired
        case .cleanEnglish:
            var out = await AIService.cleanSpoken(repaired, allowNetwork: allowNetwork)
            if sAutoGrammar, !PidginEnglish.looksLikePidgin(out) {
                let fixed = AutoGrammar.correct(out, addEndPunctuation: AutoGrammar.looksComplete(out))
                if AutoGrammar.isConservativeChange(out, fixed) { out = fixed }
            }
            return out
        }
    }

    func armVoiceEditWatch() {
        guard lastVoiceInsert != nil else { return }
        voiceEditWork?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.captureVoiceEdit() }
        voiceEditWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.4, execute: work)
    }

    private func captureVoiceEdit() {
        guard let last = lastVoiceInsert else { return }
        let elapsed = CACurrentMediaTime() - last.at
        if elapsed < 2.0 {
            armVoiceEditWatch()
            return
        }
        if elapsed > 8 {
            lastVoiceInsert = nil
            return
        }
        let before = proxy?.documentContextBeforeInput ?? ""
        if before.hasSuffix(last.text) || before.hasSuffix(last.text + " ") || before.contains(last.text) {
            lastVoiceInsert = nil
            return
        }
        let edited = String(before.suffix(max(last.text.count + 48, 24)))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if !edited.isEmpty, edited != last.text, edited.count < 400 {
            store.updateVoiceMemory { $0.noteCorrection(from: last.text, to: edited) }
        }
        lastVoiceInsert = nil
    }

    // MARK: Auto Grammar

    private let grammarGen = Generation()
    private var grammarWork: DispatchWorkItem?

    /// Called after every key, so it must be nearly free: no proxy IPC, no disk. Only sentence ends / spaces arm it.
    func scheduleAutoGrammar(after typed: String) {
        guard sAutoGrammar, let last = typed.last else { return }
        let terminator = ".!?\n".contains(last)
        let space = last == " "
        guard terminator || space else { return }
        grammarWork?.cancel()
        let idle = space && !terminator
        let snap = String(ctx.suffix(600))
        let g = grammarGen.next()
        let work = DispatchWorkItem { [weak self] in self?.runAutoGrammar(snapshot: snap, idle: idle, gen: g) }
        grammarWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + (terminator ? 0.15 : 1.2), execute: work)
    }

    private func runAutoGrammar(snapshot: String, idle: Bool, gen: Int) {
        guard sAutoGrammar, grammarGen.isCurrent(gen) else { return }
        guard String(ctx.suffix(600)) == snapshot else { return }      // typing moved on
        bgQueue.async { [weak self] in
            guard let self = self else { return }
            guard let target = AutoGrammar.targetSentence(beforeCursor: snapshot, idleAfterSpace: idle) else { return }
            if PidginEnglish.looksLikePidgin(target.text) { return }
            let fixed = AutoGrammar.correct(target.text, addEndPunctuation: target.addPunct)
            if fixed != target.text {
                guard AutoGrammar.isConservativeChange(target.text, fixed) else { return }
                DispatchQueue.main.async {
                    self.applyAutoGrammar(snapshot: snapshot, sentence: target.text, trailing: target.trailing, replacement: fixed, gen: gen)
                }
                return
            }
            guard AIService.onDeviceAvailable else { return }
            Task {
                let out = try? await AIService.run(.fixGrammar, text: target.text, allowNetwork: false)
                let cand = out?.text.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                guard !cand.isEmpty, cand != target.text, AutoGrammar.isConservativeChange(target.text, cand),
                      !PidginEnglish.looksLikePidgin(cand) else { return }
                DispatchQueue.main.async {
                    self.applyAutoGrammar(snapshot: snapshot, sentence: target.text, trailing: target.trailing, replacement: cand, gen: gen)
                }
            }
        }
    }

    private func applyAutoGrammar(snapshot: String, sentence: String, trailing: String, replacement: String, gen: Int) {
        guard sAutoGrammar, grammarGen.isCurrent(gen), let p = proxy, replacement != sentence else { return }
        guard String(ctx.suffix(600)) == snapshot else { return }
        let now = p.documentContextBeforeInput ?? ""
        guard now.hasSuffix(sentence + trailing) else { return }
        // Delete the sentence + trailing whitespace (cursor is at the end of snapshot).
        let drop = sentence + trailing
        for _ in 0..<drop.count { p.deleteBackward() }
        p.insertText(replacement + trailing)
        lastOwnEdit = CACurrentMediaTime()
        syncContext()
        grammarUndo = (fixed: replacement + trailing, original: sentence + trailing)
        undoOriginal = nil
        presentUndo(label: "Fixed", isFixed: true)
    }
}


/// UITextDocumentProxy adapter for FieldWriter.
final class ProxyField: FieldTextProxy {
    let p: UITextDocumentProxy
    init(_ p: UITextDocumentProxy) { self.p = p }
    var beforeText: String? { p.documentContextBeforeInput }
    var afterText: String? { p.documentContextAfterInput }
    func moveCaret(by utf16Offset: Int) { p.adjustTextPosition(byCharacterOffset: utf16Offset) }
    func deleteOne() { p.deleteBackward() }
    func insert(_ text: String) { p.insertText(text) }
}
