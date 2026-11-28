import SwiftUI
import UIKit

final class AppRouter: ObservableObject {
    @Published var tab = 0
    @Published var autoDictate = false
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
                    } else if url.host == "ai" {
                        router.tab = 2
                    }
                }
        }
    }
}

struct RootView: View {
    @EnvironmentObject var router: AppRouter

    var body: some View {
        TabView(selection: $router.tab) {
            SetupView().tabItem { Label("Setup", systemImage: "keyboard") }.tag(0)
            CheckerView().tabItem { Label("Write", systemImage: "checkmark.seal") }.tag(1)
            AIWriteView().tabItem { Label("AI Write", systemImage: "sparkles") }.tag(2)
            DictationView().tabItem { Label("Dictate", systemImage: "mic.fill") }.tag(3)
            SettingsView().tabItem { Label("Settings", systemImage: "gearshape") }.tag(4)
        }
    }
}

// MARK: Setup

struct SetupView: View {
    @State private var tryText = ""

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
                Section("Turn it on (1 minute)") {
                    StepRow(n: 1, text: "Open Settings > General > Keyboard > Keyboards.")
                    StepRow(n: 2, text: "Tap Add New Keyboard… and choose WriteWise.")
                    StepRow(n: 3, text: "Tap WriteWise and turn on Allow Full Access (needed for haptics, AI with your key, clipboard and voice).")
                    StepRow(n: 4, text: "In any app, hold the 🌐 globe key and pick WriteWise.")
                    Button {
                        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                    } label: {
                        Label("Open WriteWise in Settings", systemImage: "gear")
                    }
                    Text("Tip: the Settings page that opens has Keyboards > WriteWise and Allow Full Access.")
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
                    Label("The mic dictates. It opens WriteWise, you talk, then swipe back and the text is inserted.", systemImage: "mic.fill")
                    Label("Long-press space to add the last word to your dictionary.", systemImage: "book")
                }
                Section("Status") {
                    LabeledContent("Shared settings (App Group)", value: SharedStore.shared.isShared ? "On" : "Off")
                    LabeledContent("Apple on-device AI", value: AIService.onDeviceStatus)
                    LabeledContent("AI engine now", value: AIService.engineSummary(allowNetwork: true))
                    if !SharedStore.shared.isShared {
                        Text("Without the App Group, the keyboard keeps its own settings and dictation comes back through the clipboard (tap Paste dictation on the keyboard).")
                            .font(.footnote).foregroundColor(.secondary)
                    }
                }
            }
            .navigationTitle("WriteWise")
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
    @Published var inKeyboardMic: Bool { didSet { s.inKeyboardMic = inKeyboardMic } }
    @Published var provider: AIProvider { didSet { s.provider = provider } }
    @Published var baseURL: String { didSet { s.baseURL = baseURL } }
    @Published var apiKey: String { didSet { s.apiKey = apiKey } }
    @Published var model: String { didSet { s.model = model } }
    @Published var translateLanguage: String { didSet { s.translateLanguage = translateLanguage } }
    @Published var words: [String]

    init() {
        autocorrect = s.autocorrect
        autoCapitalize = s.autoCapitalize
        doubleSpacePeriod = s.doubleSpacePeriod
        haptics = s.haptics
        sound = s.sound
        liveChecks = s.liveChecks
        toneSuggestions = s.toneSuggestions
        inKeyboardMic = s.inKeyboardMic && !s.micCrashed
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
        if provider == .offline || provider == .onDevice { provider = .auto }
    }

    func addWord(_ w: String) { s.addWord(w); words = s.personalWords }
    func removeWords(at offsets: IndexSet) {
        for i in offsets { s.removeWord(words[i]) }
        words = s.personalWords
    }
}

struct SettingsView: View {
    @StateObject private var m = SettingsModel()
    @State private var newWord = ""
    @State private var testResult = ""
    @State private var testing = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Typing") {
                    Toggle("Autocorrect", isOn: $m.autocorrect)
                    Toggle("Auto-capitalization", isOn: $m.autoCapitalize)
                    Toggle("“.” shortcut (double-space)", isOn: $m.doubleSpacePeriod)
                    Toggle("Live grammar & spelling checks", isOn: $m.liveChecks)
                    Toggle("Tone & rewrite suggestions", isOn: $m.toneSuggestions)
                    Toggle("Haptic feedback", isOn: $m.haptics)
                    Toggle("Key click sound", isOn: $m.sound)
                    Toggle("Try mic inside the keyboard first", isOn: $m.inKeyboardMic)
                    Text("Haptics, sound, clipboard and your AI key work only with Allow Full Access on. If the in-keyboard mic is blocked, WriteWise opens this app to dictate instead.")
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
                    TextField("API base URL (OpenAI-compatible)", text: $m.baseURL)
                        .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                    SecureField("API key (blank for Ollama / LM Studio)", text: $m.apiKey)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    TextField("Model", text: $m.model)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    TextField("Translate to", text: $m.translateLanguage)
                    Button {
                        testing = true
                        testResult = ""
                        Task {
                            do {
                                let r = try await AIService.runCustom(system: "Reply with exactly: OK", user: "Say OK")
                                await MainActor.run { testResult = "Connected: \(r.prefix(60))"; testing = false }
                            } catch {
                                let msg = error.localizedDescription
                                await MainActor.run { testResult = "Failed: \(msg)"; testing = false }
                            }
                        }
                    } label: {
                        HStack { Text("Test connection"); if testing { Spacer(); ProgressView() } }
                    }
                    .disabled(m.baseURL.isEmpty || testing)
                    if !testResult.isEmpty { Text(testResult).font(.footnote) }
                } header: {
                    Text("AI")
                } footer: {
                    Text("On-device by default: Apple Intelligence (iOS 26) runs on your iPhone. Without it, add a free Groq or OpenRouter key, or point to Ollama / LM Studio on your computer. Presets: \(AIPreset.all.map { "\($0.name) — \($0.note)" }.joined(separator: " · ")). Your key is stored only on this iPhone.")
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
}
