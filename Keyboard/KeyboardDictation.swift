import Foundation
import Speech
import AVFoundation

/// Best-effort dictation inside the keyboard (needs Full Access; iOS may still block the mic).
/// Any failure falls back to dictating in the WriteWise app.
final class KeyboardDictation {
    var onPartial: ((String) -> Void)?
    var onFinish: ((String) -> Void)?
    var onFail: ((String) -> Void)?

    private let engine = AVAudioEngine()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var recognizer: SFSpeechRecognizer?
    private var text = ""
    private var done = false
    private var tapInstalled = false

    func start() {
        SharedStore.shared.micAttemptInProgress = true
        switch SFSpeechRecognizer.authorizationStatus() {
        case .authorized:
            begin()
        case .notDetermined:
            SFSpeechRecognizer.requestAuthorization { status in
                DispatchQueue.main.async {
                    if status == .authorized { self.begin() } else { self.fail("Speech permission not available in the keyboard") }
                }
            }
        default:
            fail("Speech permission not available in the keyboard")
        }
    }

    private func begin() {
        guard let rec = SFSpeechRecognizer(locale: Locale(identifier: "en-US")), rec.isAvailable else {
            fail("Speech recognizer unavailable")
            return
        }
        recognizer = rec
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record, mode: .measurement, options: [.duckOthers])
            try session.setActive(true, options: .notifyOthersOnDeactivation)
            let req = SFSpeechAudioBufferRecognitionRequest()
            req.shouldReportPartialResults = true
            if rec.supportsOnDeviceRecognition { req.requiresOnDeviceRecognition = true }
            req.addsPunctuation = true
            let input = engine.inputNode
            let fmt = input.outputFormat(forBus: 0)
            guard fmt.sampleRate > 0, fmt.channelCount > 0 else {
                fail("The keyboard has no microphone access")
                return
            }
            input.installTap(onBus: 0, bufferSize: 1024, format: fmt) { buffer, _ in
                req.append(buffer)
            }
            tapInstalled = true
            engine.prepare()
            try engine.start()
            request = req
            task = rec.recognitionTask(with: req) { [weak self] result, error in
                DispatchQueue.main.async {
                    guard let self = self, !self.done else { return }
                    if let r = result {
                        self.text = r.bestTranscription.formattedString
                        self.onPartial?(self.text)
                        if r.isFinal { self.finish() }
                    }
                    if error != nil {
                        if self.text.isEmpty { self.fail("Recognition failed") } else { self.finish() }
                    }
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 60) { [weak self] in self?.stop() }
        } catch {
            fail(error.localizedDescription)
        }
    }

    func stop() {
        guard !done else { return }
        request?.endAudio()
        stopEngine()
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in self?.finish() }
    }

    private func stopEngine() {
        if engine.isRunning { engine.stop() }
        if tapInstalled { engine.inputNode.removeTap(onBus: 0); tapInstalled = false }
    }

    private func cleanup() {
        stopEngine()
        task?.cancel()
        task = nil
        request = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        SharedStore.shared.micAttemptInProgress = false
    }

    private func finish() {
        guard !done else { return }
        done = true
        let t = text
        cleanup()
        onFinish?(t)
    }

    private func fail(_ msg: String) {
        guard !done else { return }
        done = true
        cleanup()
        onFail?(msg)
    }
}
