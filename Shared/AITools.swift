import Foundation

/// The 8 AI tools in the keyboard's AI panel. Their order is set on the Feature Order screen.
enum AITool: String, CaseIterable, Codable, Identifiable {
    case reply, toneChanger, continueText, checkGrammar, askAI, translate, paraphrase, findSynonyms

    var id: String { rawValue }

    var title: String {
        switch self {
        case .reply: return "Reply"
        case .toneChanger: return "Tone Changer"
        case .continueText: return "Continue Text"
        case .checkGrammar: return "Check Grammar"
        case .askAI: return "Ask AI"
        case .translate: return "Translate"
        case .paraphrase: return "Paraphrase"
        case .findSynonyms: return "Find Synonyms"
        }
    }

    var icon: String {
        switch self {
        case .reply: return "arrowshape.turn.up.left.fill"
        case .toneChanger: return "theatermasks.fill"
        case .continueText: return "text.append"
        case .checkGrammar: return "checkmark.seal.fill"
        case .askAI: return "bubble.left.and.text.bubble.right.fill"
        case .translate: return "globe"
        case .paraphrase: return "arrow.triangle.2.circlepath"
        case .findSynonyms: return "character.book.closed.fill"
        }
    }

    /// Saved order -> full list: unknown names dropped, duplicates removed, missing tools appended.
    static func normalize(_ raw: [String]) -> [AITool] {
        var out: [AITool] = []
        for r in raw { if let t = AITool(rawValue: r), !out.contains(t) { out.append(t) } }
        for t in AITool.allCases where !out.contains(t) { out.append(t) }
        return out
    }

    /// Same as List's onMove: moves the items at `offsets` to before `destination`.
    static func move(_ list: [AITool], from offsets: IndexSet, to destination: Int) -> [AITool] {
        var l = list
        let moving = offsets.sorted().map { l[$0] }
        for i in offsets.sorted(by: >) { l.remove(at: i) }
        let before = offsets.filter { $0 < destination }.count
        l.insert(contentsOf: moving, at: max(0, min(l.count, destination - before)))
        return l
    }
}

// MARK: Text Preferences (Write | Reply)

enum TextType: String, CaseIterable, Codable, Identifiable {
    case email, message
    var id: String { rawValue }
    var title: String { self == .email ? "Email" : "Text Message" }
}

enum TextLength: String, CaseIterable, Codable, Identifiable {
    case short, medium, long
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    var guide: String {
        switch self {
        case .short: return "Keep it short: 1-2 sentences (an email: 2-4 sentences)."
        case .medium: return "Medium length: 3-5 sentences (an email: 1-2 short paragraphs)."
        case .long: return "Longer and detailed: several sentences (an email: 3-4 paragraphs)."
        }
    }
}

enum WritingTone: String, CaseIterable, Codable, Identifiable {
    case professional, business, academic, confident, friendly, happy, flirty, romantic, sad, angry, sarcastic, witty
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    var emoji: String {
        switch self {
        case .professional: return "🧐"
        case .business: return "💼"
        case .academic: return "📚"
        case .confident: return "💪"
        case .friendly: return "😊"
        case .happy: return "😄"
        case .flirty: return "😘"
        case .romantic: return "🥰"
        case .sad: return "😢"
        case .angry: return "😠"
        case .sarcastic: return "🤓"
        case .witty: return "😂"
        }
    }
    var guide: String {
        switch self {
        case .professional: return "professional, polished and courteous"
        case .business: return "businesslike, concise and to the point"
        case .academic: return "academic, precise and well-structured"
        case .confident: return "confident and direct, with no hedging"
        case .friendly: return "warm and friendly"
        case .happy: return "cheerful and upbeat"
        case .flirty: return "playful and flirty (tasteful)"
        case .romantic: return "romantic, sweet and affectionate"
        case .sad: return "sad and heartfelt"
        case .angry: return "firm and clearly upset, but not abusive"
        case .sarcastic: return "dry and sarcastic (light, not mean)"
        case .witty: return "witty and funny"
        }
    }
}

struct TextPrefs: Codable, Equatable {
    var type: TextType = .message
    var length: TextLength = .short
    var tone: WritingTone = .friendly

    init(type: TextType = .message, length: TextLength = .short, tone: WritingTone = .friendly) {
        self.type = type; self.length = length; self.tone = tone
    }

    var summary: String { "\(type.title) · \(length.title) · \(tone.emoji) \(tone.title)" }
}

// MARK: Prompts for every AI task (used with Apple on-device AI, then your key; offline fallbacks live in AIService)

enum AITask: Equatable {
    case write(prompt: String, prefs: TextPrefs)
    case reply(message: String, prefs: TextPrefs, instruction: String)
    case tone(WritingTone, text: String)
    case continueText(String)
    case checkGrammar(String)
    case ask(question: String, context: String)
    case translate(String, language: String)
    case paraphrase(String)
    case synonyms(word: String, sentence: String)

    var title: String {
        switch self {
        case .write: return "Write"
        case .reply: return "Reply"
        case .tone(let t, _): return "\(t.emoji) \(t.title)"
        case .continueText: return AITool.continueText.title
        case .checkGrammar: return AITool.checkGrammar.title
        case .ask: return AITool.askAI.title
        case .translate(_, let l): return "Translate to \(l)"
        case .paraphrase: return AITool.paraphrase.title
        case .synonyms: return AITool.findSynonyms.title
        }
    }

    static let baseSystem = "You are WriteWise, a writing assistant built into a phone keyboard. Output only the final text: no quotes, no explanations, no preamble, no markdown. Keep names and facts."

    var prompts: (system: String, user: String) {
        let sys = AITask.baseSystem
        switch self {
        case .write(let p, let prefs):
            var u = "Write \(prefs.type == .email ? "an email" : "a text message") about the request below, in a \(prefs.tone.guide) tone. \(prefs.length.guide)"
            if prefs.type == .email { u += " Include a greeting and a sign-off; put a subject line first as 'Subject: ...' then a blank line." }
            u += "\n\nRequest: \(p)"
            return (sys, u)
        case .reply(let m, let prefs, let instr):
            var u = "Write a reply \(prefs.type == .email ? "email" : "text message") to the message below, as the person who received it, in a \(prefs.tone.guide) tone. \(prefs.length.guide)"
            if prefs.type == .email { u += " Include a greeting and a sign-off." }
            if !instr.isEmpty { u += "\nWhat to say: \(instr)" }
            u += "\n\nMessage:\n\"\"\"\n\(m)\n\"\"\""
            return (sys, u)
        case .tone(let t, let text):
            return (sys, "Rewrite the text in a \(t.guide) tone. Keep the meaning and about the same length.\n\nText:\n\"\"\"\n\(text)\n\"\"\"")
        case .continueText(let text):
            return (sys + " Write only the continuation, not the original text.",
                    "Continue the text naturally for one or two sentences, in the same voice and language.\n\nText:\n\"\"\"\n\(text)\n\"\"\"")
        case .checkGrammar(let text):
            return (sys, "Fix only grammar, spelling, punctuation and capitalization. Change nothing else.\n\nText:\n\"\"\"\n\(text)\n\"\"\"")
        case .ask(let q, let ctx):
            var u = "Answer the question helpfully and concisely, ready to paste into a message."
            if !ctx.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { u += "\nContext (text being written):\n\"\"\"\n\(ctx)\n\"\"\"" }
            u += "\n\nQuestion: \(q)"
            return ("You are WriteWise, a helpful assistant inside a phone keyboard. Answer in plain text without markdown.", u)
        case .translate(let text, let lang):
            return (sys, "Translate the text into \(lang). Keep names, emoji and formatting.\n\nText:\n\"\"\"\n\(text)\n\"\"\"")
        case .paraphrase(let text):
            return (sys, "Paraphrase the text: say the same thing with different wording and sentence structure. Keep the meaning, tone and length.\n\nText:\n\"\"\"\n\(text)\n\"\"\"")
        case .synonyms(let w, let sentence):
            var u = "Give 6 single-word or short synonyms for \"\(w)\""
            if !sentence.isEmpty { u += " as used in: \"\(sentence)\"" }
            u += ". Output them on one line, separated by commas, nothing else."
            return (sys, u)
        }
    }

    /// Splits an AI synonym answer ("big, large, huge") into clean words.
    static func parseSynonyms(_ s: String, excluding w: String) -> [String] {
        let parts = s.replacingOccurrences(of: "\n", with: ",").split(separator: ",")
        var out: [String] = []
        for p in parts {
            var t = p.trimmingCharacters(in: .whitespacesAndNewlines)
            while let f = t.first, f == "-" || f == "•" || f.isNumber || f == "." || f == ")" || f == " " { t.removeFirst() }
            t = t.trimmingCharacters(in: CharacterSet(charactersIn: "\"'“”. "))
            if !t.isEmpty, t.count <= 30, t.lowercased() != w.lowercased(), !out.contains(t) { out.append(t) }
        }
        return Array(out.prefix(8))
    }
}

/// Translate targets (the last one picked is remembered).
enum Languages {
    static let all = ["Spanish", "French", "German", "Italian", "Portuguese", "Chinese (Simplified)", "Japanese", "Korean",
                      "Arabic", "Hindi", "Russian", "Turkish", "Dutch", "Polish", "Swahili", "Yoruba", "Igbo", "Hausa",
                      "Indonesian", "Vietnamese", "Filipino", "Greek", "Hebrew", "Ukrainian", "English"]
}
