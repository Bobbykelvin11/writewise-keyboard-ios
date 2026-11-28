import SwiftUI
import UIKit
import Speech
import AVFoundation

final class Dictator: ObservableObject {
    @Published var transcript = ""
    @Published var isRecording = false
    @Published var levels: [CGFloat] = Array(repeating: 0.04, count: 40)
    @Published var status = "Tap the mic and start talking."
    @Published var onDevice = false

    private let engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var recognizer: SFSpeechRecognizer?

    private static func preferredRecognizer() -> SFSpeechRecognizer? {
        for id in ["en-NG", "en_NG"] {
            if let r = SFSpeechRecognizer(locale: Locale(identifier: id)), r.isAvailable { return r }
        }
        if let r = SFSpeechRecognizer(locale: Locale(identifier: "en-US")), r.isAvailable { return r }
        if let r = SFSpeechRecognizer(locale: Locale.current), r.isAvailable { return r }
        return SFSpeechRecognizer()
    }

    private var committed = ""

    func toggle() { isRecording ? stop() : start() }

    func start() {
        SFSpeechRecognizer.requestAuthorization { auth in
            DispatchQueue.main.async {
                guard auth == .authorized else {
                    self.status = "Allow Speech Recognition for WriteWise in Settings."
                    return
                }
                AVAudioSession.sharedInstance().requestRecordPermission { ok in
                    DispatchQueue.main.async {
                        if ok { self.begin() } else { self.status = "Allow the Microphone for WriteWise in Settings." }
                    }
                }
            }
        }
    }

    private var acc = DictationAccumulator()
    private var errorsInARow = 0

    private func begin() {
        recognizer = Self.preferredRecognizer()
        guard let rec = recognizer, rec.isAvailable else {
            status = "Speech recognition isn't available right now."
            return
        }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record, mode: .measurement, options: [.duckOthers])
            try session.setActive(true, options: .notifyOthersOnDeactivation)
            onDevice = rec.supportsOnDeviceRecognition
            acc.reset()
            acc.partial(transcript)          // keep text from an earlier take
            acc.endSegment()
            let input = engine.inputNode
            let fmt = input.outputFormat(forBus: 0)
            input.removeTap(onBus: 0)
            input.installTap(onBus: 0, bufferSize: 1024, format: fmt) { [weak self] buffer, _ in
                guard let self = self else { return }
                self.request?.append(buffer)
                let level = Dictator.rms(buffer)
                DispatchQueue.main.async { self.push(level) }
            }
            engine.prepare()
            try engine.start()
            isRecording = true
            errorsInARow = 0
            status = onDevice ? "Listening (on-device)…" : "Listening…"
            startTask()
        } catch {
            status = "Couldn't start the microphone: \(error.localizedDescription)"
            stop()
        }
    }

    /// New recognition segment. Pauses, isFinal and errors only start a new segment;
    /// the text stays (accumulated) until you tap stop.
    private func startTask() {
        guard let rec = recognizer, isRecording else { return }
        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        if rec.supportsOnDeviceRecognition && rec.locale.identifier.hasPrefix("en") { req.requiresOnDeviceRecognition = true }
        req.addsPunctuation = true
        req.taskHint = .dictation
        let store = SharedStore.shared
        let mem = store.voiceMemory
        req.contextualStrings = PidginEnglish.recognizerHints(
            custom: store.voiceCorrections + mem.corrections,
            personal: store.personalWords + mem.words + mem.frequentPhrases(minCount: 1, limit: 30)
        )
        request = req
        task = rec.recognitionTask(with: req) { [weak self] result, error in
            DispatchQueue.main.async {
                guard let self = self, self.request === req, self.isRecording else { return }
                if let r = result {
                    self.errorsInARow = 0
                    self.acc.partial(r.bestTranscription.formattedString)
                    self.transcript = self.acc.text
                }
                if error != nil || (result?.isFinal ?? false) {
                    self.acc.endSegment()
                    self.transcript = self.acc.text
                    if error != nil { self.errorsInARow += 1 }
                    guard self.errorsInARow < 30 else { self.stop(); return }
                    DispatchQueue.main.asyncAfter(deadline: .now() + (self.errorsInARow > 3 ? 0.5 : 0)) { self.startTask() }
                }
            }
        }
    }

    func stop() {
        if engine.isRunning { engine.stop() }
        engine.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        task?.finish()
        task = nil
        request = nil
        isRecording = false
        levels = Array(repeating: 0.04, count: levels.count)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        status = transcript.isEmpty ? "Tap the mic and start talking." : "Done. Polish it or send it to the keyboard."
    }

    private func push(_ level: CGFloat) {
        levels.removeFirst()
        levels.append(max(0.04, min(1, level)))
    }

    static func rms(_ buffer: AVAudioPCMBuffer) -> CGFloat {
        guard let ch = buffer.floatChannelData?[0] else { return 0 }
        let n = Int(buffer.frameLength)
        guard n > 0 else { return 0 }
        var sum: Float = 0
        for i in 0..<n { sum += ch[i] * ch[i] }
        let rms = sqrt(sum / Float(n))
        return CGFloat(min(1, rms * 12))
    }
}

struct DictationView: View {
    @EnvironmentObject var router: AppRouter
    @StateObject private var d = Dictator()
    @State private var autoPolish = true
    @State private var useAI = false
    @State private var polishing = false
    @State private var sentBanner = false
    @State private var cameFromKeyboard = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    if cameFromKeyboard {
                        Label("Talk, tap stop, then go back to your app (◀ top-left). The keyboard inserts the text.", systemImage: "keyboard")
                            .font(.footnote)
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 12).fill(Brand.accent.opacity(0.12)))
                    }

                    Waveform(levels: d.levels, active: d.isRecording)
                        .frame(height: 70)

                    Button(action: tapMic) {
                        ZStack {
                            Circle().fill(d.isRecording ? Color.red : Brand.accent).frame(width: 96, height: 96)
                                .shadow(color: (d.isRecording ? Color.red : Brand.accent).opacity(0.4), radius: 14)
                            Image(systemName: d.isRecording ? "stop.fill" : "mic.fill").font(.system(size: 38)).foregroundColor(.white)
                        }
                    }
                    Text(d.status).font(.subheadline).foregroundColor(.secondary)

                    VStack(alignment: .leading, spacing: 6) {
                        Text("Transcript").font(.caption.bold()).foregroundColor(.secondary)
                        TextEditor(text: $d.transcript)
                            .frame(minHeight: 150)
                            .padding(6)
                            .background(RoundedRectangle(cornerRadius: 12).fill(Color(.secondarySystemBackground)))
                    }

                    Toggle("Auto-polish when I stop (remove ums, fix grammar)", isOn: $autoPolish)
                    Toggle("Polish with AI when available", isOn: $useAI)

                    HStack(spacing: 10) {
                        Button { polish() } label: {
                            Label(polishing ? "Polishing…" : "Polish", systemImage: "wand.and.stars").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .disabled(d.transcript.isEmpty || polishing)
                        Button { send() } label: {
                            Label("Send to keyboard", systemImage: "keyboard").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(d.transcript.isEmpty)
                    }
                    Button(role: .destructive) { d.transcript = "" } label: { Text("Clear") }
                        .disabled(d.transcript.isEmpty)

                    if sentBanner {
                        Label("Copied and saved. Now go back to your app — tap ◀ at the top-left or swipe along the bottom. The keyboard inserts it automatically.", systemImage: "checkmark.circle.fill")
                            .font(.footnote)
                            .foregroundColor(Brand.teal)
                    }
                }
                .padding()
            }
            .navigationTitle("Dictate")
            .onAppear(perform: handleAuto)
            .onChange(of: router.autoDictate) { _ in handleAuto() }
        }
    }

    func handleAuto() {
        guard router.autoDictate else { return }
        router.autoDictate = false
        cameFromKeyboard = true
        sentBanner = false
        d.transcript = ""
        if !d.isRecording { d.start() }
    }

    func tapMic() {
        if d.isRecording {
            d.stop()
            if autoPolish { polish(thenSend: cameFromKeyboard) } else if cameFromKeyboard { send() }
        } else {
            sentBanner = false
            d.start()
        }
    }

    func polish(thenSend: Bool = false) {
        let raw = d.transcript
        guard !raw.isEmpty else { return }
        if useAI && (AIService.onDeviceAvailable || SharedStore.shared.hasCustomEndpoint) {
            polishing = true
            Task {
                let out = await AIService.polishDictation(raw, allowNetwork: true)   // words never change
                await MainActor.run {
                    d.transcript = out
                    polishing = false
                    if thenSend { send() }
                }
            }
        } else {
            d.transcript = RewriteEngine.polishDictation(raw)
            if thenSend { send() }
        }
    }

    func send() {
        let t = d.transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        SharedStore.shared.setPendingDictation(t)
        UIPasteboard.general.string = t
        sentBanner = true
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }
}

struct Waveform: View {
    let levels: [CGFloat]
    let active: Bool

    var body: some View {
        GeometryReader { geo in
            HStack(alignment: .center, spacing: 3) {
                ForEach(Array(levels.enumerated()), id: \.offset) { _, l in
                    Capsule()
                        .fill(active ? Brand.accent : Color.secondary.opacity(0.35))
                        .frame(height: max(4, geo.size.height * l))
                }
            }
            .frame(maxHeight: .infinity)
            .animation(.easeOut(duration: 0.08), value: levels)
        }
    }
}
