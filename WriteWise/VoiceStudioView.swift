import SwiftUI
import UIKit
import AVFoundation

// Voice tab inspired by Hex (kitlangton/Hex, MIT License, © 2025 Kit Langton): push-to-talk,
// on-device Whisper, transcription history and a custom word list — adapted for iPhone.
// The keyboard can't record, so its mic opens this screen (writewise://dictate), and the text
// comes back to the keyboard through the hand-off (App Group, or the pasteboard on free Apple IDs).

struct VoiceHistoryItem: Codable, Identifiable, Equatable {
    var id = UUID()
    var text: String
    var raw: String
    var date: Date
    var engine: String
}

final class VoiceLibrary: ObservableObject {
    @Published var history: [VoiceHistoryItem] = []
    @Published var vocab: [String] = []

    init() {
        if let d = UserDefaults.standard.data(forKey: "voiceHistory"),
           let a = try? JSONDecoder().decode([VoiceHistoryItem].self, from: d) { history = a }
        vocab = UserDefaults.standard.stringArray(forKey: "voiceVocab") ?? []
        if SharedStore.shared.voiceVocab != vocab { SharedStore.shared.voiceVocab = vocab }   // keyboard reads it too
    }
    func add(_ item: VoiceHistoryItem) {
        history.insert(item, at: 0)
        if history.count > 100 { history = Array(history.prefix(100)) }
        saveHistory()
    }
    func remove(_ offsets: IndexSet) { history.remove(atOffsets: offsets); saveHistory() }
    func clearHistory() { history = []; saveHistory() }
    private func saveHistory() { UserDefaults.standard.set(try? JSONEncoder().encode(history), forKey: "voiceHistory") }

    func addWord(_ w: String) {
        let t = w.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty, !vocab.contains(where: { $0.caseInsensitiveCompare(t) == .orderedSame }) else { return }
        vocab.append(t)
        UserDefaults.standard.set(vocab, forKey: "voiceVocab")
        SharedStore.shared.voiceVocab = vocab
    }
    func removeWords(_ offsets: IndexSet) {
        vocab.remove(atOffsets: offsets)
        UserDefaults.standard.set(vocab, forKey: "voiceVocab")
        SharedStore.shared.voiceVocab = vocab
    }
}

enum VoiceEngineChoice: String, CaseIterable, Identifiable {
    case whisper, apple
    var id: String { rawValue }
    var title: String { self == .whisper ? "Whisper (on-device)" : "Apple speech" }
}

struct VoiceStudioView: View {
    @EnvironmentObject var router: AppRouter
    @StateObject private var rec = VoiceRecorder()
    @StateObject private var lib = VoiceLibrary()
    @ObservedObject private var whisper = WhisperEngine.shared

    @AppStorage("voiceEngine") private var engineRaw = VoiceEngineChoice.whisper.rawValue
    @AppStorage("voiceHoldToTalk") private var holdToTalk = true
    @AppStorage("whisperKeepWarm") private var keepWarm = false
    @AppStorage("whisperModel") private var modelName = "tiny"
    @State private var mode: VoiceMode = SharedStore.shared.voiceMode
    @State private var transcript = ""
    @State private var status = "Hold the mic and talk. Let go to transcribe."
    @State private var working = false
    @State private var pressing = false
    @State private var cameFromKeyboard = false
    @State private var sentBanner = false
    @State private var newWord = ""

    private var engine: VoiceEngineChoice { VoiceEngineChoice(rawValue: engineRaw) ?? .whisper }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if cameFromKeyboard {
                        Label("Talk, tap stop, then swipe back to your app (◀ top-left or swipe along the bottom). The keyboard inserts the text.", systemImage: "keyboard")
                            .font(.footnote).padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 12).fill(Brand.accent.opacity(0.12)))
                    }
                    Waveform(levels: rec.levels, active: rec.isRecording).frame(height: 64)
                    micButton
                    Text(working ? "Working…" : status).font(.subheadline).foregroundColor(.secondary).multilineTextAlignment(.center)

                    VStack(alignment: .leading, spacing: 6) {
                        Text("Transcript").font(.caption.bold()).foregroundColor(.secondary)
                        TextEditor(text: $transcript)
                            .frame(minHeight: 120).padding(6)
                            .background(RoundedRectangle(cornerRadius: 12).fill(Color(.secondarySystemBackground)))
                    }
                    HStack(spacing: 10) {
                        Button { send() } label: { Label("Send to keyboard", systemImage: "keyboard").frame(maxWidth: .infinity) }
                            .buttonStyle(.borderedProminent).disabled(transcript.isEmpty)
                        Button { UIPasteboard.general.string = transcript } label: { Label("Copy", systemImage: "doc.on.doc").frame(maxWidth: .infinity) }
                            .buttonStyle(.bordered).disabled(transcript.isEmpty)
                    }
                    if sentBanner {
                        Label("Saved for the keyboard. Swipe back to your app — it inserts automatically.", systemImage: "checkmark.circle.fill")
                            .font(.footnote).foregroundColor(Brand.teal)
                    }
                    WarmCard()
                    settingsCard
                    NavigationLink { VoiceHistoryView(lib: lib) } label: {
                        Label("History (\(lib.history.count))", systemImage: "clock.arrow.circlepath").frame(maxWidth: .infinity, alignment: .leading)
                    }
                    NavigationLink { VoiceVocabView(lib: lib) } label: {
                        Label("Custom words (\(lib.vocab.count))", systemImage: "character.book.closed").frame(maxWidth: .infinity, alignment: .leading)
                    }
                    Text("Voice features inspired by Hex by Kit Langton (MIT License). Whisper runs on-device via WhisperKit by Argmax (MIT License).")
                        .font(.caption2).foregroundColor(.secondary)
                }
                .padding()
            }
            .navigationTitle("Voice")
            .onAppear { mode = SharedStore.shared.voiceMode; handleAuto() }
            .onChange(of: router.autoDictate) { _ in handleAuto() }
        }
    }

    private var micButton: some View {
        let active = rec.isRecording
        let circle = ZStack {
            Circle().fill(active ? Color.red : Brand.accent).frame(width: 104, height: 104)
                .shadow(color: (active ? Color.red : Brand.accent).opacity(0.4), radius: 14)
            Image(systemName: active ? "stop.fill" : "mic.fill").font(.system(size: 40)).foregroundColor(.white)
        }
        return Group {
            if holdToTalk && !cameFromKeyboard {
                circle.gesture(DragGesture(minimumDistance: 0)
                    .onChanged { _ in if !pressing { pressing = true; startRecording() } }
                    .onEnded { _ in pressing = false; stopAndTranscribe() })
            } else {
                Button { active ? stopAndTranscribe() : startRecording() } label: { circle }
            }
        }
        .disabled(working)
    }

    private var settingsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("Engine", selection: $engineRaw) {
                ForEach(VoiceEngineChoice.allCases) { Text($0.title).tag($0.rawValue) }
            }.pickerStyle(.segmented)
            if engine == .whisper {
                Picker("Model", selection: Binding(get: { modelName }, set: { modelName = $0; whisper.model = $0 })) {
                    ForEach(WhisperEngine.models, id: \.self) { m in Text("\(m.capitalized) · \(WhisperEngine.sizeNote(m))").tag(m) }
                }.pickerStyle(.segmented)
                Toggle("Keep session warm (faster repeat dictation, uses more memory)",
                       isOn: Binding(get: { keepWarm }, set: { keepWarm = $0; whisper.keepWarm = $0 }))
                Text(whisper.status).font(.caption).foregroundColor(.secondary)
            }
            Picker("Output", selection: Binding(get: { mode }, set: { mode = $0; SharedStore.shared.voiceMode = $0 })) {
                Text("Clean English").tag(VoiceMode.cleanEnglish)
                Text("Keep as said").tag(VoiceMode.nigerian)
            }.pickerStyle(.segmented)
            Toggle("Hold to talk (push-to-talk)", isOn: $holdToTalk)
            Text("Nigerian English and Pidgin are understood. Clean English turns them into proper standard English.")
                .font(.caption).foregroundColor(.secondary)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color(.secondarySystemBackground)))
    }

    private func handleAuto() {
        guard router.autoDictate else { return }
        router.autoDictate = false
        cameFromKeyboard = true
        sentBanner = false
        transcript = ""
        if engine == .whisper { Task { _ = await whisper.prepare() } }     // warm the model while you talk
        if !rec.isRecording { startRecording() }
    }

    private func startRecording() {
        guard !rec.isRecording else { return }
        sentBanner = false
        Permissions.request { ok in
            guard ok else { status = "Allow the Microphone and Speech Recognition for WriteWise in Settings."; return }
            do {
                try rec.start()
                status = holdToTalk && !cameFromKeyboard ? "Listening… let go to transcribe." : "Listening… tap stop when done."
                if engine == .whisper && !whisper.ready { Task { _ = await whisper.prepare() } }
            } catch {
                status = error.localizedDescription
            }
        }
    }

    private func stopAndTranscribe() {
        guard rec.isRecording, let url = rec.stop() else { return }
        working = true
        let custom = SharedStore.shared.voiceCorrections + SharedStore.shared.voiceMemory.corrections
        let vocab = lib.vocab
        let useMode = mode
        let choice = engine
        Task {
            var raw = ""
            var used = "Apple speech"
            if choice == .whisper, let t = try? await whisper.transcribe(url), !t.isEmpty {
                raw = t
                used = "Whisper \(whisper.model)"
            } else {
                raw = (try? await AppleFileSpeech.transcribe(url, hints: VoiceText.hints(custom: custom, vocab: vocab))) ?? ""
            }
            try? FileManager.default.removeItem(at: url)
            guard !raw.isEmpty else {
                await MainActor.run { working = false; status = "Didn't catch that. Try again a little closer to the mic." }
                return
            }
            let repaired = PidginEnglish.repair(raw, custom: custom)
            var out: String
            if useMode == .cleanEnglish {
                out = await AIService.cleanSpoken(repaired, allowNetwork: true)
            } else {
                out = DictationPolish.polish(repaired)
            }
            out = VoiceText.applyCasing(out, words: vocab)
            let final = out
            await MainActor.run {
                transcript = final
                working = false
                status = "Done with \(used)."
                lib.add(VoiceHistoryItem(text: final, raw: raw, date: Date(), engine: used))
                SharedStore.shared.updateVoiceMemory { $0.noteUsed(final) }
                if cameFromKeyboard { send() }
            }
        }
    }

    private func send() {
        let t = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        SharedStore.shared.setPendingDictation(t)
        UIPasteboard.general.string = t
        sentBanner = true
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }
}

struct VoiceHistoryView: View {
    @ObservedObject var lib: VoiceLibrary
    var body: some View {
        List {
            if lib.history.isEmpty { Text("Nothing yet. Your dictations appear here.").foregroundColor(.secondary) }
            ForEach(lib.history) { item in
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.text)
                    Text("\(item.date.formatted(date: .abbreviated, time: .shortened)) · \(item.engine)")
                        .font(.caption).foregroundColor(.secondary)
                }
                .contextMenu {
                    Button("Copy") { UIPasteboard.general.string = item.text }
                    Button("Send to keyboard") { SharedStore.shared.setPendingDictation(item.text); UIPasteboard.general.string = item.text }
                }
            }
            .onDelete(perform: lib.remove)
        }
        .navigationTitle("History")
        .toolbar { Button("Clear", role: .destructive) { lib.clearHistory() }.disabled(lib.history.isEmpty) }
    }
}

struct VoiceVocabView: View {
    @ObservedObject var lib: VoiceLibrary
    @State private var word = ""
    var body: some View {
        List {
            Section {
                HStack {
                    TextField("Add a name or word (e.g. Tunde, Lekki)", text: $word)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    Button("Add") { lib.addWord(word); word = "" }.disabled(word.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            } footer: {
                Text("Custom words help Apple speech hear them, and every transcript uses your exact spelling.")
            }
            ForEach(lib.vocab, id: \.self) { Text($0) }.onDelete(perform: lib.removeWords)
        }
        .navigationTitle("Custom words")
    }
}
