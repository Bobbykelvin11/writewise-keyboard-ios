import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

enum WriteAction: String, CaseIterable, Identifiable {
    case reply, compose, improve, shorten, lengthen, formal, casual, friendly, confident, professional, summarize, translate, fixGrammar

    var id: String { rawValue }

    var title: String {
        switch self {
        case .reply: return "Write a reply"
        case .compose: return "Compose"
        case .improve: return "Improve"
        case .shorten: return "Shorten"
        case .lengthen: return "Lengthen"
        case .formal: return "Formal"
        case .casual: return "Casual"
        case .friendly: return "Friendly"
        case .confident: return "Confident"
        case .professional: return "Professional"
        case .summarize: return "Summarize"
        case .translate: return "Translate"
        case .fixGrammar: return "Fix all"
        }
    }

    var icon: String {
        switch self {
        case .reply: return "arrowshape.turn.up.left.fill"
        case .compose: return "square.and.pencil"
        case .improve: return "wand.and.stars"
        case .shorten: return "arrow.down.right.and.arrow.up.left"
        case .lengthen: return "arrow.up.left.and.arrow.down.right"
        case .formal: return "building.columns"
        case .casual: return "face.smiling"
        case .friendly: return "hand.wave"
        case .confident: return "bolt.fill"
        case .professional: return "briefcase.fill"
        case .summarize: return "list.bullet"
        case .translate: return "globe"
        case .fixGrammar: return "checkmark.seal.fill"
        }
    }

    /// Tone / rewrite tools (work offline too).
    static let toneSet: [WriteAction] = [.improve, .shorten, .formal, .casual, .friendly, .confident, .fixGrammar]
    /// AI panel quick actions.
    static let aiQuick: [WriteAction] = [.reply, .compose, .improve, .shorten, .lengthen, .formal, .casual, .friendly, .confident, .professional, .summarize, .translate, .fixGrammar]

    var needsText: Bool { self != .compose }

    func instruction(language: String) -> String {
        switch self {
        case .reply: return "Write a natural reply to the message below, as the person who received it. Keep it short (1-3 sentences) unless the message needs more."
        case .compose: return "Write the text described in the request."
        case .improve: return "Improve the text: fix grammar, spelling and punctuation, and make it clearer and more fluent. Keep the meaning and roughly the same length."
        case .shorten: return "Make the text shorter and more concise without losing key information."
        case .lengthen: return "Expand the text with a little more detail and context, keeping the same tone and meaning."
        case .formal: return "Rewrite the text in a formal tone."
        case .casual: return "Rewrite the text in a relaxed, casual tone."
        case .friendly: return "Rewrite the text in a warm, friendly tone."
        case .confident: return "Rewrite the text so it sounds confident and direct. Remove hedging words."
        case .professional: return "Rewrite the text in a clear, polished, professional tone suitable for work."
        case .summarize: return "Summarize the text in one or two short sentences."
        case .translate: return "Translate the text into \(language). Keep names and formatting."
        case .fixGrammar: return "Fix only grammar, spelling, punctuation and capitalization. Remove filler words like um, uh and you know. Change nothing else."
        }
    }
}

struct AIOutput {
    let text: String
    let engine: String
}

enum AIError: LocalizedError {
    case needsAI(String)
    case network(String)

    var errorDescription: String? {
        switch self {
        case .needsAI(let m): return m
        case .network(let m): return m
        }
    }
}

enum AIService {

    static var onDeviceAvailable: Bool {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            if case .available = SystemLanguageModel.default.availability { return true }
        }
        #endif
        return false
    }

    static var onDeviceStatus: String {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            switch SystemLanguageModel.default.availability {
            case .available: return "Ready (Apple Intelligence)"
            case .unavailable(let reason):
                switch reason {
                case .deviceNotEligible: return "This iPhone doesn't support Apple Intelligence"
                case .appleIntelligenceNotEnabled: return "Turn on Apple Intelligence in Settings"
                case .modelNotReady: return "Apple Intelligence is still downloading"
                @unknown default: return "Not available"
                }
            }
        }
        return "Needs iOS 26 with Apple Intelligence"
        #else
        return "Not included in this build"
        #endif
    }

    /// Short description of which engine will run.
    static func engineSummary(allowNetwork: Bool) -> String {
        let s = SharedStore.shared
        switch s.provider {
        case .offline: return "Offline rules"
        case .onDevice:
            if onDeviceAvailable { return "Apple on-device AI" }
            if s.hasCustomEndpoint && allowNetwork { return "Your API (Apple AI unavailable)" }
            return "Offline rules (Apple AI unavailable)"
        case .custom:
            if !s.hasCustomEndpoint { return "Offline rules (no API set)" }
            return allowNetwork ? "Your API (\(s.model.isEmpty ? "default model" : s.model))" : "Offline rules (turn on Full Access for your API)"
        case .auto:
            if onDeviceAvailable { return "Apple on-device AI" }
            if s.hasCustomEndpoint && allowNetwork { return "Your API (\(s.model.isEmpty ? "default model" : s.model))" }
            return "Offline rules"
        }
    }

    /// Extra system text so models handle Nigerian English / Pidgin and can copy the user's voice.
    static func nigerianStyleHint(for text: String) -> String {
        let s = SharedStore.shared
        var out = " Understand Nigerian English and Nigerian Pidgin when they appear; keep names and meaning."
        let ex = s.voiceMemory.styleExamples()
        if !ex.isEmpty { out += " Examples of how this person speaks: " + ex.prefix(6).joined(separator: " | ") + "." }
        else if PidginEnglish.looksLikePidgin(text) { out += " The text may include Pidgin words such as dey, wetin, abeg, wahala or sabi." }
        return out
    }

    static func buildPrompt(_ action: WriteAction, text: String, prompt: String, language: String, long: Bool) -> (String, String) {
        var system = "You are WriteWise, a writing assistant built into a phone keyboard. Follow the task exactly. Output only the final text: no quotes, no explanations, no preamble, no markdown. Keep the user's meaning, names and facts. Answer in the same language as the input unless asked to translate."
        system += nigerianStyleHint(for: text)
        if long { system += " Longer, detailed output is fine when it helps." }
        var user = action.instruction(language: language)
        let p = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        if action == .compose {
            user += "\n\nRequest: \(p)"
            if !text.isEmpty { user += "\n\nContext (text already written):\n\"\"\"\n\(text)\n\"\"\"" }
        } else {
            if !p.isEmpty { user += "\nExtra instructions: \(p)" }
            user += "\n\nText:\n\"\"\"\n\(text)\n\"\"\""
        }
        return (system, user)
    }

    static func offline(_ action: WriteAction, text: String) -> String? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return nil }
        switch action {
        case .improve: return RewriteEngine.improve(t)
        case .shorten: return RewriteEngine.shorten(t)
        case .formal: return RewriteEngine.formal(t)
        case .casual: return RewriteEngine.casual(t)
        case .friendly: return RewriteEngine.friendly(t)
        case .confident: return RewriteEngine.confident(t)
        case .professional: return RewriteEngine.professional(t)
        case .fixGrammar: return RewriteEngine.fixGrammar(t)
        case .summarize: return RewriteEngine.basicSummary(t)
        case .reply:
            let r = ReplyCore.blendTemplate(t, styles: ReplyCore.defaultSelection, personalVocab: [], lastMe: nil)
            return r.isEmpty ? nil : r
        case .compose, .lengthen, .translate: return nil
        }
    }

    static func run(_ action: WriteAction, text: String, prompt: String = "", allowNetwork: Bool, long: Bool = false) async throws -> AIOutput {
        let s = SharedStore.shared
        let provider = s.provider
        let (system, user) = buildPrompt(action, text: text, prompt: prompt, language: s.translateLanguage, long: long)
        var lastError: Error?

        if (provider == .auto || provider == .onDevice) && onDeviceAvailable {
            do {
                let out = clean(try await runOnDevice(system: system, user: user))
                if !out.isEmpty { return AIOutput(text: out, engine: "Apple on-device AI") }
            } catch { lastError = error }
        }
        // Your API is the main engine for .custom and the fallback for .auto / .onDevice.
        let useCustom = provider != .offline
        if useCustom && s.hasCustomEndpoint && allowNetwork {
            do {
                let out = clean(try await runCustom(system: system, user: user))
                if !out.isEmpty { return AIOutput(text: out, engine: "Your API · \(s.model.isEmpty ? "default" : s.model)") }
            } catch { lastError = error }
        }
        if let off = offline(action, text: text) {
            return AIOutput(text: off, engine: lastError == nil ? "Offline rules" : "Offline rules (AI failed: \(lastError!.localizedDescription))")
        }
        if provider == .custom && s.hasCustomEndpoint && !allowNetwork {
            throw AIError.needsAI("Turn on Allow Full Access for the WriteWise keyboard so it can use your API key.")
        }
        if let e = lastError { throw e }
        throw AIError.needsAI("“\(action.title)” needs Apple Intelligence (iOS 26) or an AI key. Add a free key in the WriteWise app > Settings > AI.")
    }


    /// Same engines as `run`, but streams the growing text to `update` on the main queue when the on-device model can stream.
    static func runStreaming(_ action: WriteAction, text: String, prompt: String = "", allowNetwork: Bool, long: Bool = false,
                             update: @escaping (String, String) -> Void) async throws -> AIOutput {
        let s = SharedStore.shared
        let (system, user) = buildPrompt(action, text: text, prompt: prompt, language: s.translateLanguage, long: long)
        if (s.provider == .auto || s.provider == .onDevice) && onDeviceAvailable {
            #if canImport(FoundationModels)
            if #available(iOS 26.0, *) {
                do {
                    let session = LanguageModelSession(instructions: system)
                    var last = ""
                    var shown = 0
                    for try await snapshot in session.streamResponse(to: user) {
                        last = snapshot.content
                        if last.count - shown < 8 { continue }
                        shown = last.count
                        let text = clean(last)
                        if !text.isEmpty { DispatchQueue.main.async { update(text, "Apple on-device AI") } }
                    }
                    let final = clean(last)
                    if !final.isEmpty {
                        DispatchQueue.main.async { update(final, "Apple on-device AI") }
                        return AIOutput(text: final, engine: "Apple on-device AI")
                    }
                } catch {}
            }
            #endif
        }
        let out = try await run(action, text: text, prompt: prompt, allowNetwork: allowNetwork, long: long)
        DispatchQueue.main.async { update(out.text, out.engine) }
        return out
    }

    /// Clean English from a Nigerian English / Pidgin transcript: offline map first, then the AI engines.
    static func cleanSpoken(_ raw: String, allowNetwork: Bool) async -> String {
        let s = SharedStore.shared
        let custom = s.voiceCorrections + s.voiceMemory.corrections
        let mapped = PidginEnglish.toStandardEnglish(raw, custom: custom)
        var system = "You are WriteWise. " + PidginEnglish.cleanPrompt
        let examples = s.voiceMemory.styleExamples()
        if !examples.isEmpty { system += " The speaker often says things like: " + examples.joined(separator: " | ") + "." }
        let user = "Speech:\n\"\"\"\n\(mapped)\n\"\"\""
        var candidate: String?
        if (s.provider == .auto || s.provider == .onDevice) && onDeviceAvailable {
            candidate = try? await runOnDevice(system: system, user: user)
        }
        if candidate == nil, allowNetwork, s.hasCustomEndpoint, s.provider != .offline {
            candidate = try? await runCustom(system: system, user: user, temperature: 0.3)
        }
        if let c = candidate.map(clean), !c.isEmpty { return c }
        return mapped
    }

    // MARK: AI tools (Feature Order) and Write | Reply with Text Preferences

    /// Same engine order as every other AI action: Apple on-device AI -> your API key -> offline rules.
    static func runTask(_ task: AITask, allowNetwork: Bool) async throws -> AIOutput {
        let s = SharedStore.shared
        let provider = s.provider
        let (system, user) = task.prompts
        var lastError: Error?
        if (provider == .auto || provider == .onDevice) && onDeviceAvailable {
            do {
                let out = clean(try await runOnDevice(system: system, user: user))
                if !out.isEmpty { return AIOutput(text: out, engine: "Apple on-device AI") }
            } catch { lastError = error }
        }
        if provider != .offline && s.hasCustomEndpoint && allowNetwork {
            do {
                let out = clean(try await runCustom(system: system, user: user, temperature: 0.7))
                if !out.isEmpty { return AIOutput(text: out, engine: "Your API · \(s.model.isEmpty ? "default" : s.model)") }
            } catch { lastError = error }
        }
        if let off = offlineTask(task) {
            return AIOutput(text: off, engine: lastError == nil ? "Offline rules" : "Offline rules (AI failed: \(lastError!.localizedDescription))")
        }
        if provider == .custom && s.hasCustomEndpoint && !allowNetwork {
            throw AIError.needsAI("Turn on Allow Full Access for the WriteWise keyboard so it can use your API key.")
        }
        if let e = lastError { throw e }
        throw AIError.needsAI("“\(task.title)” needs Apple Intelligence (iOS 26) or an AI key. Add a free key in the WriteWise app > Settings > AI.")
    }

    /// What still works with no AI at all.
    static func offlineTask(_ task: AITask) -> String? {
        switch task {
        case .tone(let t, let text):
            let x = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !x.isEmpty else { return nil }
            switch t {
            case .professional, .business: return RewriteEngine.professional(x)
            case .academic: return RewriteEngine.formal(x)
            case .confident: return RewriteEngine.confident(x)
            case .friendly, .happy: return RewriteEngine.friendly(x)
            default: return nil
            }
        case .checkGrammar(let text): return text.isEmpty ? nil : RewriteEngine.fixGrammar(text)
        case .paraphrase(let text): return text.isEmpty ? nil : RewriteEngine.improve(text)
        case .reply(let m, _, _):
            let t = ReplyCore.templates(m, styles: ReplyCore.defaultSelection)
            return ReplyCore.defaultSelection.compactMap { t[$0] }.first
        case .synonyms(let w, _):
            let s = Thesaurus.shared.synonyms(for: w, limit: 8)
            return s.isEmpty ? nil : s.joined(separator: ", ")
        case .write, .continueText, .ask, .translate: return nil
        }
    }

    // MARK: Voice typing polish (punctuation/capitalization only)

    /// AI polish that is only accepted if every word is unchanged and in order; otherwise the
    /// rule-based, word-preserving polish is used.
    static func polishDictation(_ raw: String, allowNetwork: Bool) async -> String {
        let rules = DictationPolish.polish(raw)
        let system = "You fix dictated text. Fix punctuation and capitalization only, do not change words. Do not add, remove, reorder or replace any word (you may drop only the fillers um and uh). Output only the corrected text."
        let user = "Text:\n\"\"\"\n\(raw)\n\"\"\""
        var candidate: String?
        if onDeviceAvailable { candidate = try? await runOnDevice(system: system, user: user) }
        if candidate == nil, allowNetwork, SharedStore.shared.hasCustomEndpoint, SharedStore.shared.provider != .offline {
            candidate = try? await runCustom(system: system, user: user)
        }
        if let c = candidate.map(clean), !c.isEmpty, DictationPolish.sameWords(raw, c) { return c }
        return rules
    }

    // MARK: AI Reply (one blended message from the styles you tapped)

    /// Streams a single reply that blends every selected style; `update` runs on the main queue with the text + engine name.
    /// Order: Apple on-device model (streaming) -> your API -> blended offline templates.
    static func generateReply(styles: [String], history: [ConvoTurn], latest: String, draft: String, instruction: String,
                              allowNetwork: Bool, update: @escaping (String, String) -> Void) async {
        let s = SharedStore.shared
        let ids = ReplyCore.normalize(styles)
        guard !ids.isEmpty else { return }
        let lastMe = history.last(where: { $0.who == "me" })?.text
        var vocab = s.personalWords
        let frequent = Personalizer.shared.read { m in
            m.typed.filter { $0.value >= PersonalModel.learnAfter }
                .sorted { $0.value > $1.value }
                .prefix(15)
                .map(\.key)
        }
        for w in frequent where !vocab.contains(where: { $0.lowercased() == w.lowercased() }) { vocab.append(w) }
        let prompt = ReplyCore.blendPrompt(styles: ids, history: history, latest: latest, draft: draft, instruction: instruction,
                                           personalVocab: vocab, lastMe: lastMe)
        if (s.provider == .auto || s.provider == .onDevice) && onDeviceAvailable {
            #if canImport(FoundationModels)
            if #available(iOS 26.0, *) {
                do {
                    let session = LanguageModelSession(instructions: ReplyCore.systemPrompt)
                    var last = ""
                    var shown = 0
                    for try await snapshot in session.streamResponse(to: prompt) {
                        last = snapshot.content
                        if last.count - shown < 8 { continue }      // coalesce tiny chunks
                        shown = last.count
                        let text = ReplyCore.cleanBlend(last, styles: ids)
                        if !text.isEmpty { DispatchQueue.main.async { update(text, "Apple on-device AI") } }
                    }
                    let final = ReplyCore.cleanBlend(last, styles: ids)
                    if !final.isEmpty {
                        DispatchQueue.main.async { update(final, "Apple on-device AI") }
                        return
                    }
                } catch {
                    // fall through to the next engine
                }
            }
            #endif
        }
        if s.provider != .offline && s.hasCustomEndpoint && allowNetwork {
            if let raw = try? await runCustom(system: ReplyCore.systemPrompt, user: prompt, temperature: 0.85) {
                let text = ReplyCore.cleanBlend(raw, styles: ids)
                if !text.isEmpty {
                    let engine = "Your API · " + (s.model.isEmpty ? "default" : s.model)
                    DispatchQueue.main.async { update(text, engine) }
                    return
                }
            }
        }
        let t = ReplyCore.blendTemplate(latest, styles: ids, personalVocab: vocab, lastMe: lastMe)
        if !t.isEmpty { DispatchQueue.main.async { update(t, "Quick reply (no AI available)") } }
    }

    static func runOnDevice(system: String, user: String) async throws -> String {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            let session = LanguageModelSession()
            let response = try await session.respond(to: system + "\n\n" + user)
            return response.content
        }
        #endif
        throw AIError.needsAI("Apple on-device AI isn't available on this iPhone.")
    }

    static func normalizedBase() -> String {
        var base = SharedStore.shared.baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        while base.hasSuffix("/") { base.removeLast() }
        if base.hasSuffix("/chat/completions") { base = String(base.dropLast("/chat/completions".count)) }
        return base
    }

    /// True for servers on your own computer/network (Ollama, LM Studio) that need no key.
    static var isLocalServer: Bool {
        guard let host = URL(string: normalizedBase())?.host?.lowercased() else { return false }
        return host == "localhost" || host.hasSuffix(".local") || host.hasPrefix("192.168.") || host.hasPrefix("10.")
            || host.hasPrefix("172.") || host.hasPrefix("127.") || host.hasPrefix("100.")
    }

    private static func authorizedRequest(_ url: URL, timeout: TimeInterval) -> URLRequest {
        var req = URLRequest(url: url, timeoutInterval: timeout)
        let key = SharedStore.shared.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if !key.isEmpty { req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization") }
        req.setValue("WriteWise", forHTTPHeaderField: "X-Title")
        return req
    }

    private static func errorMessage(_ json: [String: Any]) -> String? {
        if let err = json["error"] as? [String: Any], let msg = err["message"] as? String { return msg }
        return json["error"] as? String
    }

    static func runCustom(system: String, user: String, temperature: Double = 0.6) async throws -> String {
        let s = SharedStore.shared
        let model = s.model.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            return try await chat(model: model.isEmpty ? "gpt-4o-mini" : model, system: system, user: user, temperature: temperature)
        } catch AIError.network(let msg) {
            // Groq retires models now and then: fall back to the small always-on model.
            let lower = msg.lowercased()
            if normalizedBase().contains("groq.com"), model != "llama-3.1-8b-instant",
               lower.contains("does not exist") || lower.contains("decommissioned") || lower.contains("not found") {
                return try await chat(model: "llama-3.1-8b-instant", system: system, user: user, temperature: temperature)
            }
            throw AIError.network(msg)
        }
    }

    private static func chat(model: String, system: String, user: String, temperature: Double = 0.6) async throws -> String {
        let s = SharedStore.shared
        if s.apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isLocalServer {
            throw AIError.network("API key is empty. Paste your key in WriteWise > Settings > AI > API key.")
        }
        guard let url = URL(string: normalizedBase() + "/chat/completions"), url.scheme != nil else {
            throw AIError.network("The API URL isn't valid.")
        }
        var req = authorizedRequest(url, timeout: 60)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body: [String: Any] = [
            "model": model,
            "temperature": temperature,
            "messages": [["role": "system", "content": system], ["role": "user", "content": user]],
        ]
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, resp) = try await URLSession.shared.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw AIError.network("The AI server answered with HTTP \(code).")
        }
        if let msg = errorMessage(json) { throw AIError.network(msg) }
        guard let choices = json["choices"] as? [[String: Any]],
              let message = choices.first?["message"] as? [String: Any],
              let content = message["content"] as? String else {
            throw AIError.network("Unexpected answer from the AI server (HTTP \(code)).")
        }
        return content
    }

    /// GET {base}/models: the model names this key can use.
    static func listModels() async throws -> [String] {
        let s = SharedStore.shared
        if s.apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isLocalServer {
            throw AIError.network("API key is empty.")
        }
        guard let url = URL(string: normalizedBase() + "/models"), url.scheme != nil else {
            throw AIError.network("The API URL isn't valid.")
        }
        let (data, resp) = try await URLSession.shared.data(for: authorizedRequest(url, timeout: 20))
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw AIError.network("The AI server answered with HTTP \(code).")
        }
        if let msg = errorMessage(json) { throw AIError.network(msg) }
        let items = (json["data"] as? [[String: Any]]) ?? (json["models"] as? [[String: Any]]) ?? []
        let ids = items.compactMap { ($0["id"] as? String) ?? ($0["name"] as? String) }
        if ids.isEmpty { throw AIError.network("No models found (HTTP \(code)).") }
        return ids.sorted()
    }

    static func clean(_ s: String) -> String {
        var t = s
        if let r = t.range(of: "</think>") { t = String(t[r.upperBound...]) }
        t = t.trimmingCharacters(in: .whitespacesAndNewlines)
        var lines = t.components(separatedBy: "\n")
        if let first = lines.first, lines.count > 1, first.lowercased().hasPrefix("here"), first.hasSuffix(":") {
            lines.removeFirst()
            t = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        }
        for q in ["\"\"\"", "\"", "“"] where t.hasPrefix(q) && t.count > 2 * q.count {
            let end = q == "“" ? "”" : q
            if t.hasSuffix(end) { t = String(t.dropFirst(q.count).dropLast(end.count)) }
        }
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
