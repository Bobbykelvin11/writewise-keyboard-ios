import Foundation
import Speech
import AVFoundation
import QuartzCore

enum DictationError: Equatable {
    case needsFullAccess
    case micDenied
    case speechDenied
    case unavailable(String)

    var message: String {
        switch self {
        case .needsFullAccess:
            return "Voice typing needs Full Access. Go to Settings > General > Keyboard > Keyboards > WriteWise and turn on Allow Full Access."
        case .micDenied:
            return "The microphone isn't allowed yet. Open the WriteWise app once and tap “Allow microphone & speech”."
        case .speechDenied:
            return "Speech recognition isn't allowed yet. Open the WriteWise app once and tap “Allow microphone & speech”."
        case .unavailable(let m):
            return m
        }
    }
}

/// Voice typing inside the keyboard: AVAudioEngine + SFSpeechRecognizer (on-device when supported).
/// The recognition task is rolled over every 50 s so long dictation keeps going.
final class KeyboardDictation {
    var onText: ((String) -> Void)?
    var onLevel: ((CGFloat) -> Void)?
    var onError: ((DictationError) -> Void)?
    var onStarted: ((Bool) -> Void)?   // Bool = on-device

    private var engine: AVAudioEngine?
    private var recognizer: SFSpeechRecognizer?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private let lock = NSLock()
    private var committed = ""
    private var current = ""
    private var restartTimer: Timer?
    private var stopped = false
    private var finished = false
    private var completion: ((String) -> Void)?
    private var failures = 0
    private var lastLevel: CFTimeInterval = 0

    var fullText: String {
        [committed, current].filter { !$0.isEmpty }.joined(separator: " ")
    }

    func start() {
        switch SFSpeechRecognizer.authorizationStatus() {
        case .authorized:
            checkMic()
        case .notDetermined:
            SFSpeechRecognizer.requestAuthorization { s in
                DispatchQueue.main.async { s == .authorized ? self.checkMic() : self.fail(.speechDenied) }
            }
        default:
            fail(.speechDenied)
        }
    }

    private func checkMic() {
        let session = AVAudioSession.sharedInstance()
        switch session.recordPermission {
        case .granted:
            begin()
        case .undetermined:
            session.requestRecordPermission { ok in
                DispatchQueue.main.async { ok ? self.begin() : self.fail(.micDenied) }
            }
        default:
            fail(.micDenied)
        }
    }

    private func begin() {
        guard !stopped else { return }
        let rec = SFSpeechRecognizer(locale: Locale.current) ?? SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
        guard let r = rec, r.isAvailable else {
            fail(.unavailable("Speech recognition isn't available right now. Check your connection or turn on on-device dictation in Settings > General > Keyboard."))
            return
        }
        recognizer = r
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record, mode: .measurement, options: [.duckOthers])
            try session.setActive(true, options: .notifyOthersOnDeactivation)
            let engine = AVAudioEngine()
            self.engine = engine
            let input = engine.inputNode
            let fmt = input.outputFormat(forBus: 0)
            guard fmt.sampleRate > 0, fmt.channelCount > 0 else {
                fail(.micDenied)
                return
            }
            input.installTap(onBus: 0, bufferSize: 1024, format: fmt) { [weak self] buffer, _ in
                self?.handle(buffer)
            }
            engine.prepare()
            try engine.start()
            startTask()
            restartTimer = Timer.scheduledTimer(withTimeInterval: 50, repeats: true) { [weak self] _ in self?.rollover() }
            onStarted?(r.supportsOnDeviceRecognition)
        } catch {
            fail(.unavailable("Couldn't start the microphone (\(error.localizedDescription)). Make sure Allow Full Access is on."))
        }
    }

    private func handle(_ buffer: AVAudioPCMBuffer) {
        lock.lock()
        let req = request
        lock.unlock()
        req?.append(buffer)
        let now = CACurrentMediaTime()
        guard now - lastLevel > 0.05, let ch = buffer.floatChannelData?[0] else { return }
        lastLevel = now
        let n = Int(buffer.frameLength)
        guard n > 0 else { return }
        var sum: Float = 0
        var i = 0
        while i < n { sum += ch[i] * ch[i]; i += 2 }
        let rms = sqrt(sum / Float(max(1, n / 2)))
        let level = CGFloat(min(1, rms * 14))
        DispatchQueue.main.async { [weak self] in self?.onLevel?(level) }
    }

    private func startTask() {
        guard let rec = recognizer else { return }
        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        if rec.supportsOnDeviceRecognition { req.requiresOnDeviceRecognition = true }
        req.addsPunctuation = true
        req.taskHint = .dictation
        lock.lock()
        request = req
        lock.unlock()
        current = ""
        task = rec.recognitionTask(with: req) { [weak self] result, error in
            DispatchQueue.main.async { self?.handleResult(result, error, req) }
        }
    }

    private func handleResult(_ result: SFSpeechRecognitionResult?, _ error: Error?, _ req: SFSpeechAudioBufferRecognitionRequest) {
        lock.lock()
        let isCurrent = req === request
        lock.unlock()
        guard isCurrent, !finished else { return }
        if let r = result {
            current = r.bestTranscription.formattedString
            failures = 0
            onText?(fullText)
            if r.isFinal {
                if stopped { complete(); return }
                committed = fullText
                current = ""
                startTask()
                return
            }
        }
        if error != nil {
            if stopped { complete(); return }
            // Silence timeouts and hiccups: keep listening with a fresh task.
            failures += 1
            if failures > 4 && fullText.isEmpty {
                fail(.unavailable("Couldn't hear anything. Check that the microphone works and try again."))
                return
            }
            committed = fullText
            current = ""
            startTask()
        }
    }

    private func rollover() {
        guard !stopped, !finished else { return }
        let oldTask = task
        let oldReq = request
        committed = fullText
        current = ""
        startTask()
        oldReq?.endAudio()
        oldTask?.cancel()
    }

    /// Stop listening and return the final text (waits briefly for the last words).
    func stop(_ done: @escaping (String) -> Void) {
        guard !finished else { return }
        stopped = true
        completion = done
        restartTimer?.invalidate()
        restartTimer = nil
        stopEngine()
        request?.endAudio()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in self?.complete() }
    }

    func cancel() {
        stopped = true
        finished = true
        completion = nil
        cleanup()
    }

    private func complete() {
        guard !finished else { return }
        finished = true
        let text = fullText
        cleanup()
        completion?(text)
        completion = nil
    }

    private func fail(_ e: DictationError) {
        guard !finished else { return }
        finished = true
        stopped = true
        cleanup()
        onError?(e)
    }

    private func stopEngine() {
        if let e = engine {
            if e.isRunning { e.stop() }
            e.inputNode.removeTap(onBus: 0)
        }
    }

    /// Release everything so the keyboard's memory stays low.
    private func cleanup() {
        restartTimer?.invalidate()
        restartTimer = nil
        stopEngine()
        engine = nil
        task?.cancel()
        task = nil
        lock.lock()
        request = nil
        lock.unlock()
        recognizer = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}
