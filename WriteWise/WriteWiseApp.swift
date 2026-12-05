import SwiftUI
import UIKit
import Speech
import AVFoundation

final class AppRouter: ObservableObject {
    @Published var tab = 0
    @Published var autoDictate = false
    @Published var showDiagnostics = false
}

@main
struct WriteWiseApp: App {
    @StateObject private var router = AppRouter()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(router)
                .tint(Brand.accent)
                .onOpenURL { url in
                    if url.host == "dictate" || url.path.contains("dictate") {
                        router.tab = 3
                        router.autoDictate = true
                    } else if url.host == "warm" {
                        router.tab = 3
                        Task { await WarmSession.shared.enable() }
                    } else if url.host == "permissions" {
                        router.tab = 0
                        Permissions.request()
                    } else if url.host == "diagnostics" {
                        router.tab = 0
                        router.showDiagnostics = true
                    } else if url.host == "ai" {
                        router.tab = 2
                    } else if url.host == "chat" {
                        router.tab = 1
                    }
                }
        }
    }
}

enum Permissions {
    static var granted: Bool {
        SFSpeechRecognizer.authorizationStatus() == .authorized && AVAudioSession.sharedInstance().recordPermission == .granted
    }
    /// The keyboard can't show permission prompts, so the app asks once for both.
    static func request(_ done: ((Bool) -> Void)? = nil) {
        SFSpeechRecognizer.requestAuthorization { s in
            AVAudioSession.sharedInstance().requestRecordPermission { mic in
                DispatchQueue.main.async { done?(s == .authorized && mic) }
            }
        }
    }
}

struct RootView: View {
    @EnvironmentObject var router: AppRouter

    var body: some View {
        TabView(selection: $router.tab) {
            SetupView().tabItem { Label("Setup", systemImage: "keyboard") }.tag(0)
            ChatView().tabItem { Label("AI Chat", systemImage: "bubble.left.and.bubble.right.fill") }.tag(1)
            AIWriteView().tabItem { Label("AI Write", systemImage: "sparkles") }.tag(2)
            VoiceStudioView().tabItem { Label("Voice", systemImage: "mic.fill") }.tag(3)
            SettingsView().tabItem { Label("Settings", systemImage: "gearshape") }.tag(4)
        }
        .onAppear {
            if SFSpeechRecognizer.authorizationStatus() == .notDetermined || AVAudioSession.sharedInstance().recordPermission == .undetermined {
                Permissions.request()
            }
        }
    }
}

// MARK: Setup

struct SetupView: View {
    @EnvironmentObject var router: AppRouter
    @State private var tryText = ""
    @State private var permsOK = Permissions.granted

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 14) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 14).fill(Brand.accent).frame(width: 56, height: 56)
                            Text("W").font(.system(size: 30, weight: .heavy, design: .rounded)).foregroundColor(.white)
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            Text("WriteWise Keyboard").font(.title3.bold())
                            Text("Grammar, spelling, tone, AI writing and voice — right in your keyboard.")
                                .font(.subheadline).foregroundColor(.secondary)
                        }
                    }
                    .padding(.vertical, 6)
                }
                Section("In-app Features") {
                    NavigationLink { AskAIChatView() } label: {
                        InAppFeatureCard(title: "Ask AI", subtitle: "Ask something to WriteWise", icon: "note.text", colors: InAppFeatureCard.green)
                    }
                    .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0))
                    .listRowBackground(Color.clear)
                    NavigationLink { EmailWriterView() } label: {
                        InAppFeatureCard(title: "Email Writer", subtitle: "Write me an Email", icon: "envelope.fill", colors: InAppFeatureCard.blue)
                    }
                    .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0))
                    .listRowBackground(Color.clear)
                }
                Section("Turn it on (1 minute)") {
                    StepRow(n: 1, text: "Open Settings > General > Keyboard > Keyboards.")
                    StepRow(n: 2, text: "Tap Add New Keyboard… and choose WriteWise.")
                    StepRow(n: 3, text: "Tap WriteWise and turn on Allow Full Access (needed for haptics, AI with your key, clipboard and voice).")
                    StepRow(n: 4, text: "Allow microphone & speech below, so voice typing works inside the keyboard.")
                    StepRow(n: 5, text: "In any app, hold the 🌐 globe key and pick WriteWise.")
                    Button {
                        Permissions.request { ok in
                            permsOK = ok
                            if !ok, let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                        }
                    } label: {
                        Label(permsOK ? "Microphone & speech allowed" : "Allow microphone & speech", systemImage: permsOK ? "checkmark.circle.fill" : "mic.badge.plus")
                    }
                    Button {
                        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                    } label: {
                        Label("Open WriteWise in Settings", systemImage: "gear")
                    }
                    Text("Tip: the Settings page that opens has Keyboards > WriteWise and Allow Full Access.")
                        .font(.footnote).foregroundColor(.secondary)
                }
                Section("Voice typing") {
                    NavigationLink {
                        MicDiagnosticsView()
                    } label: {
                        Label("Mic diagnostics", systemImage: "stethoscope")
                    }
                    Text("If the mic in the keyboard doesn't work, open this: it checks Full Access, microphone and speech permission and on-device support, and runs a live test.")
                        .font(.footnote).foregroundColor(.secondary)
                }
                Section("Try it here") {
                    TextField("Type here with the WriteWise keyboard…", text: $tryText, axis: .vertical)
                        .lineLimit(3...8)
                }
                Section("How to use") {
                    Label("Tap a suggestion card above the keys to fix it in place. The W badge shows how many issues there are.", systemImage: "checkmark.seal")
                    Label("The wand opens Rewrite: Improve, Shorten, Formal, Casual, Friendly, Confident, Fix all.", systemImage: "wand.and.stars")
                    Label("The sparkles open AI Write: reply, compose from a prompt, lengthen, summarize, translate and more.", systemImage: "sparkles")
                    Label("The mic does voice typing right on top of the keys — talk, then tap Done.", systemImage: "mic.fill")
                    Label("Hold or slide on the space bar to move the cursor. Swipe left on delete to erase whole words.", systemImage: "hand.draw")
                    Label("Hold a letter like e, a or o for accents.", systemImage: "character")
                }
                Section("Status") {
                    LabeledContent("Shared settings (App Group)", value: SharedStore.shared.isShared ? "On" : "Off")
                    LabeledContent("Apple on-device AI", value: AIService.onDeviceStatus)
                    LabeledContent("AI engine now", value: AIService.engineSummary(allowNetwork: true))
                    LabeledContent("Microphone & speech", value: permsOK ? "Allowed" : "Not yet")
                    LabeledContent("Keyboard per-key work", value: SharedStore.shared.keyLatency.isEmpty
                                   ? (SharedStore.shared.isShared ? "Type with WriteWise first" : "Needs App Group")
                                   : SharedStore.shared.keyLatency)
                    if !SharedStore.shared.isShared {
                        Text("Without the App Group, the keyboard keeps its own settings (voice typing still works inside the keyboard).")
                            .font(.footnote).foregroundColor(.secondary)
                    }
                }
            }
            .navigationTitle("WriteWise")
            .navigationDestination(isPresented: $router.showDiagnostics) { MicDiagnosticsView() }
        }
    }
}

struct StepRow: View {
    let n: Int
    let text: String
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Text("\(n)").font(.headline).foregroundColor(.white)
                .frame(width: 26, height: 26).background(Circle().fill(Brand.accent))
            Text(text)
        }
    }
}

// MARK: Settings

final class SettingsModel: ObservableObject {
    let s = SharedStore.shared
    @Published var autocorrect: Bool { didSet { s.autocorrect = autocorrect } }
    @Published var autoCapitalize: Bool { didSet { s.autoCapitalize = autoCapitalize } }
    @Published var doubleSpacePeriod: Bool { didSet { s.doubleSpacePeriod = doubleSpacePeriod } }
    @Published var haptics: Bool { didSet { s.haptics = haptics } }
    @Published var sound: Bool { didSet { s.sound = sound } }
    @Published var liveChecks: Bool { didSet { s.liveChecks = liveChecks } }
    @Published var toneSuggestions: Bool { didSet { s.toneSuggestions = toneSuggestions } }
    @Published var polishDictation: Bool { didSet { s.polishDictation = polishDictation } }
    @Published var autoGrammar: Bool { didSet { s.autoGrammar = autoGrammar } }
    @Published var voiceReplacesField: Bool { didSet { s.voiceReplacesField = voiceReplacesField } }
    @Published var voiceMode: VoiceMode { didSet { s.voiceMode = voiceMode } }
    @Published var voiceCorrections: [VoiceCorrection]
    @Published var voiceMemory: VoiceMemory
    @Published var showTone: Bool { didSet { s.showTone = showTone } }
    @Published var theme: AppTheme { didSet { s.theme = theme } }
    @Published var boldKeys: Bool { didSet { s.boldKeys = boldKeys } }
    @Published var keySize: KeySize { didSet { s.keySize = keySize } }
    @Published var uppercaseLabels: Bool { didSet { s.uppercaseLabels = uppercaseLabels } }
    @Published var emojiPredictions: Bool { didSet { s.emojiPredictions = emojiPredictions } }
    @Published var replyStyles: [String] { didSet { s.replyStyleIDs = replyStyles } }
    @Published var provider: AIProvider { didSet { s.provider = provider } }
    @Published var baseURL: String { didSet { s.baseURL = baseURL } }
    @Published var apiKey: String {
        didSet {
            s.apiKey = apiKey
            // Show the Groq URL in the form as soon as a key is pasted.
            if !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
               baseURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                baseURL = s.baseURL
                if model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { model = s.model }
            }
        }
    }
    @Published var model: String { didSet { s.model = model } }
    @Published var translateLanguage: String { didSet { s.translateLanguage = translateLanguage } }
    @Published var words: [String]
    /// v1.8 keyboard toggles (same list as the in-keyboard settings)
    @Published var prefs: PrefValues

    init() {
        prefs = SharedStore.shared.prefs
        autocorrect = s.autocorrect
        autoCapitalize = s.autoCapitalize
        doubleSpacePeriod = s.doubleSpacePeriod
        haptics = s.haptics
        sound = s.sound
        liveChecks = s.liveChecks
        toneSuggestions = s.toneSuggestions
        polishDictation = s.polishDictation
        autoGrammar = s.autoGrammar
        voiceReplacesField = s.voiceReplacesField
        voiceMode = s.voiceMode
        voiceCorrections = s.voiceCorrections
        voiceMemory = s.voiceMemory
        showTone = s.showTone
        theme = s.theme
        boldKeys = s.boldKeys
        keySize = s.keySize
        uppercaseLabels = s.uppercaseLabels
        emojiPredictions = s.emojiPredictions
        replyStyles = s.replyStyleIDs
        provider = s.provider
        baseURL = s.baseURL
        apiKey = s.apiKey
        model = s.model
        translateLanguage = s.translateLanguage
        words = s.personalWords
    }

    func apply(_ p: AIPreset) {
        baseURL = p.baseURL
        model = p.model
        if provider == .offline { provider = .auto }
    }

    func binding(_ p: Pref) -> Binding<Bool> {
        Binding(get: { self.prefs[p] }, set: { v in self.prefs[p] = v; self.s.setPref(p, v) })
    }

    func resetLearning() { Personalizer.shared.reset() }

    func toggleReplyStyle(_ id: String) { replyStyles = ReplyCore.toggle(id, in: replyStyles) }

    func replyStyleBinding(_ id: String) -> Binding<Bool> {
        Binding(get: { self.replyStyles.contains(id) },
                set: { on in self.replyStyles = ReplyCore.set(id, on: on, in: self.replyStyles) })
    }

    func addWord(_ w: String) { s.addWord(w); words = s.personalWords }
    func removeWords(at offsets: IndexSet) {
        for i in offsets { s.removeWord(words[i]) }
        words = s.personalWords
    }
    func addVoiceCorrection(from: String, to: String) {
        s.addVoiceCorrection(VoiceCorrection(from: from, to: to))
        voiceCorrections = s.voiceCorrections
    }
    func removeVoiceCorrections(at offsets: IndexSet) {
        let drop = offsets.map { voiceCorrections[$0] }
        for c in drop { s.removeVoiceCorrection(c) }
        voiceCorrections = s.voiceCorrections
    }
    func reloadVoiceMemory() { voiceMemory = s.voiceMemory }
    func clearVoiceMemory() { s.clearVoiceMemory(); voiceMemory = s.voiceMemory }
}

struct FieldRow<Content: View>: View {
    let title: String
    let hint: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption.weight(.semibold)).foregroundColor(.secondary)
            content()
            if !hint.isEmpty { Text(hint).font(.caption2).foregroundColor(.secondary) }
        }
        .padding(.vertical, 2)
    }
}

struct SettingsView: View {
    @StateObject private var m = SettingsModel()
    @State private var newWord = ""
    @State private var newHeard = ""
    @State private var newMeant = ""
    @State private var testResult = ""
    @State private var testing = false
    @State private var models: [String] = []

    var body: some View {
        NavigationStack {
            Form {
                Section("Look") {
                    Picker("Keyboard theme", selection: $m.theme) {
                        ForEach(AppTheme.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    Picker("Key size", selection: $m.keySize) {
                        ForEach(KeySize.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    Toggle("Bold keys", isOn: $m.boldKeys)
                    Text("The theme follows your iPhone (light or dark) unless you pick one; Large keys are the default. If these don't reach the keyboard (free Apple ID sideloads can't share settings), hold the W badge on the keyboard to change them there.")
                        .font(.footnote).foregroundColor(.secondary)
                }
                Section {
                    ForEach(ReplyCore.styles, id: \.id) { st in
                        Toggle(isOn: m.replyStyleBinding(st.id)) {
                            Label(st.title, systemImage: st.icon)
                        }
                        .tint(Brand.accent)
                    }
                } header: {
                    Text("AI Reply styles")
                } footer: {
                    Text("Turn a style on to show it as a chip in the keyboard's AI Reply panel. Tap one or more chips to blend them into a single reply (for example Human Reply + Engaging). Turn a style off to hide its chip; it stays listed here. There is no limit — you can have every style on. Replies are written as you, match the length and energy of the message, and remember the conversation (kept only on this iPhone; clear it from the reply panel). If these don't reach the keyboard (free Apple ID sideloads can't share settings), hold the W logo and use the AI Reply style toggles there. The keyboard's AI Reply panel also shows Tone Changer, Continue Text, Check Grammar, Ask AI, Translate, Paraphrase and Find Synonyms (in your Feature Order) so you can change the reply before inserting it.")
                }
                Section {
                    NavigationLink { FeatureOrderScreen() } label: {
                        Label("Feature Order", systemImage: "line.3.horizontal")
                    }
                    NavigationLink { TextPrefsScreen() } label: {
                        Label("Text Preferences", systemImage: "slider.horizontal.3")
                    }
                } header: {
                    Text("AI tools")
                } footer: {
                    Text("Drag to set the order of Reply, Tone Changer, Continue Text, Check Grammar, Ask AI, Translate, Paraphrase and Find Synonyms in the keyboard's AI panel. Also in the keyboard: hold the W badge > Feature Order.")
                }
                ForEach(Array(Pref.groups.enumerated()), id: \.offset) { gi, group in
                    Section {
                        ForEach(group, id: \.self) { r in prefRow(r) }
                    } header: {
                        if gi == 0 { Text("Keyboard") }
                    } footer: {
                        if gi == Pref.groups.count - 1 {
                            Button("Reset what the keyboard has learned", role: .destructive) { m.resetLearning() }
                                .font(.footnote)
                        }
                    }
                }
                Section("Writing help") {
                    Toggle("Live grammar & spelling checks", isOn: $m.liveChecks)
                    Toggle("Tone & rewrite suggestions", isOn: $m.toneSuggestions)
                    Toggle("Tone detector (“Sounds: friendly”)", isOn: $m.showTone)
                    Toggle("Polish voice typing (punctuation & capitals only, never changes your words)", isOn: $m.polishDictation)
                    Toggle("Auto Grammar (fixes a sentence after you end it, or after a short pause)", isOn: $m.autoGrammar)
                    Toggle("Voice replaces whole field (off: only the dictated part)", isOn: $m.voiceReplacesField)
                    Picker("Voice Mode", selection: $m.voiceMode) {
                        ForEach(VoiceMode.allCases) { Text($0.title).tag($0) }
                    }
                    Text("Clean English is the default: speech in Nigerian English or Pidgin is understood (en-NG first, then US English) and written as proper standard English. 'Keep as said' is off by default and only affects voice. Everything else the keyboard writes is always standard English. Voice typing, key clicks and your AI key need Allow Full Access. If a change here doesn't reach the keyboard (free Apple ID sideloads can't share settings), hold the W badge on the keyboard to change it there.")
                        .font(.footnote).foregroundColor(.secondary)
                }

                Section {
                    Picker("Engine", selection: $m.provider) {
                        ForEach(AIProvider.allCases) { Text($0.title).tag($0) }
                    }
                    LabeledContent("Apple on-device", value: AIService.onDeviceStatus)
                    Menu {
                        ForEach(AIPreset.all) { p in
                            Button(p.name) { m.apply(p) }
                        }
                    } label: {
                        Label("Fill from a preset", systemImage: "list.bullet.rectangle")
                    }
                    FieldRow(title: "API URL", hint: "OpenAI-compatible base URL") {
                        TextField("https://api.groq.com/openai/v1", text: $m.baseURL)
                            .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                    }
                    FieldRow(title: "Free Groq key", hint: "Paste the key (it starts with gsk_) — this is the recommended free engine") {
                        SecureField("Paste your Groq key", text: $m.apiKey)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                    }
                    FieldRow(title: "Model", hint: models.isEmpty ? "Tap Test connection to load the models your key can use" : "\(models.count) models available") {
                        TextField("llama-3.3-70b-versatile", text: $m.model)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                    }
                    if !models.isEmpty {
                        Picker("Choose model", selection: $m.model) {
                            if !models.contains(m.model) { Text(m.model.isEmpty ? "—" : m.model).tag(m.model) }
                            ForEach(models, id: \.self) { Text($0).tag($0) }
                        }
                        .pickerStyle(.navigationLink)
                    }
                    Button {
                        testConnection()
                    } label: {
                        HStack { Label("Test connection", systemImage: "bolt.horizontal.circle"); if testing { Spacer(); ProgressView() } }
                    }
                    .disabled(m.baseURL.trimmingCharacters(in: .whitespaces).isEmpty || testing)
                    if !testResult.isEmpty {
                        Text(testResult).font(.footnote)
                            .foregroundColor(testResult.hasPrefix("✅") ? .green : .red)
                    }
                } header: {
                    Text("AI")
                } footer: {
                    Text("""
                    How to add the free Groq key (works on any iPhone, no Apple Intelligence needed):
                    1. On this iPhone, open Safari and go to console.groq.com/keys
                    2. Sign up or log in (free; use your email)
                    3. Tap Create API Key, then copy the key (it starts with gsk_)
                    4. Paste it in the “Free Groq key” field above and tap Test connection
                    5. If Sparkle or Reply still say to add a key, the keyboard couldn't share settings (common on a free Apple ID). Hold the W badge on the keyboard, then tap Paste key.
                    Without a key, WriteWise tries a no-key free service when it can, but that service is often busy. Offline mode only fixes spelling; it will not invent a reply. Your key is stored only on this iPhone. Other presets: \(AIPreset.all.map { "\($0.name) — \($0.note)" }.joined(separator: " · ")).
                    """)
                }

                Section {
                    FieldRow(title: "Translate to", hint: "Language used by the Translate action") {
                        TextField("Spanish", text: $m.translateLanguage)
                    }
                } header: {
                    Text("Translate")
                }

                Section {
                    HStack {
                        TextField("Add a word (names, slang…)", text: $newWord)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                        Button("Add") { m.addWord(newWord); newWord = "" }.disabled(newWord.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                    ForEach(m.words, id: \.self) { Text($0) }
                        .onDelete(perform: m.removeWords)
                } header: {
                    Text("Personal dictionary")
                } footer: {
                    Text("These words are never flagged and show up in predictions. Swipe left to delete.")
                }

                Section {
                    HStack {
                        TextField("Heard", text: $newHeard)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                        Image(systemName: "arrow.right").foregroundColor(.secondary)
                        TextField("Meant", text: $newMeant)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                        Button("Add") {
                            m.addVoiceCorrection(from: newHeard, to: newMeant)
                            newHeard = ""; newMeant = ""
                        }
                        .disabled(newHeard.trimmingCharacters(in: .whitespaces).isEmpty || newMeant.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                    ForEach(m.voiceCorrections) { c in
                        HStack {
                            Text(c.from)
                            Image(systemName: "arrow.right").foregroundColor(.secondary)
                            Text(c.to).fontWeight(.semibold)
                        }
                    }
                    .onDelete(perform: m.removeVoiceCorrections)
                } header: {
                    Text("My words")
                } footer: {
                    Text("Corrections for voice typing (for example “what in” → “wetin”). They’re used to repair transcripts and as recognition hints. Swipe left to delete.")
                }

                Section {
                    if m.voiceMemory.isEmpty {
                        Text("Nothing learned yet. After you insert voice text, WriteWise remembers words, frequent phrases, and edits you make in the next few seconds.")
                            .foregroundColor(.secondary)
                    } else {
                        if !m.voiceMemory.frequentPhrases(minCount: 1, limit: 20).isEmpty {
                            ForEach(m.voiceMemory.frequentPhrases(minCount: 1, limit: 20), id: \.self) { p in
                                Text(p)
                            }
                        }
                        if !m.voiceMemory.corrections.isEmpty {
                            ForEach(m.voiceMemory.corrections) { c in
                                HStack {
                                    Text(c.from)
                                    Image(systemName: "arrow.right").foregroundColor(.secondary)
                                    Text(c.to).fontWeight(.semibold)
                                }
                            }
                        }
                    }
                    Button("Clear My Voice", role: .destructive) { m.clearVoiceMemory() }
                        .disabled(m.voiceMemory.isEmpty)
                } header: {
                    Text("My Voice")
                } footer: {
                    Text("Stored on this iPhone in the keyboard’s own container (and in the App Group when the app and keyboard can share). Used as recognition hints, repair examples, and style examples for AI. On a free Apple ID sideload the app may not see what the keyboard learned if the App Group isn’t available.")
                }
                .onAppear { m.reloadVoiceMemory() }

                Section("About") {
                    LabeledContent("Version", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0")
                    LabeledContent("Shared with keyboard", value: SharedStore.shared.isShared ? "Yes (App Group)" : "No (separate storage)")
                    Text("WriteWise is an independent open-source keyboard by Bobby Media Co. It is not affiliated with Grammarly.")
                        .font(.footnote).foregroundColor(.secondary)
                }
            }
            .navigationTitle("Settings")
        }
    }

    @ViewBuilder func prefRow(_ r: Pref.Row) -> some View {
        switch r {
        case .toggle(let p): PrefToggleRow(pref: p, isOn: m.binding(p), disabled: m.prefs.isDisabled(p))
        case .smartFormatting:
            NavigationLink {
                PrefScreen(title: Pref.smartFormatting.title, prefs: Pref.smartScreen, m: m)
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(Pref.smartFormatting.title)
                    Text(Pref.smartFormatting.caption ?? "").font(.caption).foregroundColor(.secondary)
                }
            }
        case .feedback:
            NavigationLink(Pref.feedbackTitle) {
                PrefScreen(title: Pref.feedbackTitle, prefs: Pref.feedbackScreen, m: m)
            }
        }
    }

    func testConnection() {
        testResult = ""
        if m.apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !AIService.isLocalServer {
            testResult = "❌ API key is empty. Paste your key above (Groq keys are free at console.groq.com)."
            return
        }
        testing = true
        Task {
            var list: [String] = []
            var listError: String?
            do { list = try await AIService.listModels() } catch { listError = error.localizedDescription }
            var chatResult: String
            do {
                let r = try await AIService.runCustom(system: "Reply with exactly: OK", user: "Say OK")
                chatResult = "✅ Connected with \(SharedStore.shared.model.isEmpty ? "the default model" : SharedStore.shared.model): \(r.prefix(40))"
            } catch {
                chatResult = "❌ \(error.localizedDescription)"
                if !list.isEmpty && !list.contains(SharedStore.shared.model) { chatResult += " Pick a model from the list below." }
            }
            if list.isEmpty, let le = listError, chatResult.hasPrefix("❌") { chatResult += " (Models: \(le))" }
            let final = chatResult
            await MainActor.run {
                models = list
                testResult = final
                testing = false
            }
        }
    }
}

/// One keyboard toggle with its caption (greyed out when its parent setting makes it moot).
struct PrefToggleRow: View {
    let pref: Pref
    let isOn: Binding<Bool>
    let disabled: Bool

    var body: some View {
        Toggle(isOn: isOn) {
            VStack(alignment: .leading, spacing: 2) {
                Text(pref.title)
                if let c = pref.caption, pref != .smartFormatting {
                    Text(c).font(.caption).foregroundColor(.secondary)
                }
            }
        }
        .tint(Brand.accent)
        .disabled(disabled)
    }
}

/// Smart Formatting / Sound & Haptic Feedback screens.
struct PrefScreen: View {
    let title: String
    let prefs: [Pref]
    @ObservedObject var m: SettingsModel

    var body: some View {
        Form {
            Section {
                ForEach(prefs, id: \.self) { p in
                    PrefToggleRow(pref: p, isOn: m.binding(p), disabled: m.prefs.isDisabled(p))
                }
            } footer: {
                if prefs.contains(.useSystemFeedback) {
                    Text("With Use System Settings on, key clicks follow iOS Settings > Sounds & Haptics > Keyboard Feedback (iOS plays them only when Keyboard Clicks are on) and haptics stay on. Turn it off to choose here. Sound needs Allow Full Access.")
                } else {
                    Text("Suggestions appear in the bar above the keys; tap one to use it.")
                }
            }
        }
        .navigationTitle(title)
    }
}
