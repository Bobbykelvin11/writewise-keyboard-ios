import Foundation

/// One reply style the user can pick for AI Reply.
struct ReplyStyle: Equatable {
    let id: String
    let title: String
    let icon: String          // SF Symbol
    let guide: String         // what this style means, told to the model
}

/// One line of the remembered conversation: "them" = a message you got, "me" = what you sent.
struct ConvoTurn: Codable, Equatable {
    var who: String
    var text: String
    var time: Double
}

/// Pure (Foundation-only) logic for AI Reply: styles, conversation memory, prompt, parsing.
/// Unit-tested with `swift test`.
enum ReplyCore {
    static let styles: [ReplyStyle] = [
        ReplyStyle(id: "romantic", title: "Romantic", icon: "heart.fill",
                   guide: "affectionate, sweet and tasteful; make them feel special and missed, warm compliments, a soft emoji like 💕 or 🥰 is fine if it fits"),
        ReplyStyle(id: "keepgoing", title: "Keep it going", icon: "bubble.left.and.bubble.right.fill",
                   guide: "keep the conversation alive: react to what they said, share a little something about me, and end with an engaging follow-up question"),
        ReplyStyle(id: "friendly", title: "Friendly", icon: "face.smiling",
                   guide: "warm, relaxed and natural, like texting a good friend"),
        ReplyStyle(id: "detailed", title: "Detailed", icon: "text.alignleft",
                   guide: "a fuller, thoughtful reply (3-5 sentences) that answers everything they said or asked, with real detail and feeling"),
        ReplyStyle(id: "flirty", title: "Flirty", icon: "sparkles",
                   guide: "playful, teasing and charming, confident but respectful, a wink or 😏 is fine"),
        ReplyStyle(id: "short", title: "Short", icon: "bolt.fill",
                   guide: "a quick, natural reply of one short sentence"),
        ReplyStyle(id: "professional", title: "Professional", icon: "briefcase.fill",
                   guide: "polite, clear and professional, but still human"),
    ]
    static let defaultSelection = ["romantic", "keepgoing", "friendly", "detailed"]
    static let maxSelected = 4
    static let maxTurns = 20
    static let idleReset: Double = 12 * 3600

    static func style(_ id: String) -> ReplyStyle? { styles.first { $0.id == id } }

    /// Valid, de-duplicated, 1...4 styles in the canonical order.
    static func normalize(_ ids: [String]) -> [String] {
        var seen = Set<String>()
        let valid = ids.filter { style($0) != nil && seen.insert($0).inserted }
        let ordered = styles.map(\.id).filter { valid.contains($0) }
        let out = Array(ordered.prefix(maxSelected))
        return out.isEmpty ? defaultSelection : out
    }

    /// Turns on/off a style in the selection (keeps at least one, at most four).
    static func toggle(_ id: String, in ids: [String]) -> [String] {
        var cur = normalize(ids)
        if let i = cur.firstIndex(of: id) {
            if cur.count > 1 { cur.remove(at: i) }
        } else if cur.count < maxSelected {
            cur.append(id)
        } else {
            cur.removeLast()
            cur.append(id)
        }
        return normalize(cur)
    }

    // MARK: Conversation memory

    static func squash(_ s: String) -> String {
        s.lowercased().components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }.joined(separator: " ")
    }

    /// Adds a turn unless it is already the latest one from that side; drops stale history.
    static func remember(_ history: [ConvoTurn], who: String, text: String, now: Double) -> [ConvoTurn] {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        var h = fresh(history, now: now)
        guard !t.isEmpty else { return h }
        let key = squash(t)
        if let lastSame = h.last(where: { $0.who == who }), squash(lastSame.text) == key { return h }
        h.append(ConvoTurn(who: who, text: String(t.prefix(1500)), time: now))
        if h.count > maxTurns { h = Array(h.suffix(maxTurns)) }
        return h
    }

    /// History is forgotten after 12 hours without activity.
    static func fresh(_ history: [ConvoTurn], now: Double) -> [ConvoTurn] {
        guard let last = history.last else { return [] }
        return now - last.time > idleReset ? [] : history
    }

    /// Plain-text chat log for the model, newest at the bottom, clipped to `limit` characters.
    static func transcript(_ history: [ConvoTurn], limit: Int = 3000) -> String {
        var lines: [String] = []
        var total = 0
        for t in history.reversed() {
            let line = (t.who == "me" ? "Me: " : "Them: ") + t.text.replacingOccurrences(of: "\n", with: " ")
            if total + line.count > limit { break }
            total += line.count
            lines.insert(line, at: 0)
        }
        return lines.joined(separator: "\n")
    }

    /// Short, medium or long: replies follow the length and energy of what they sent.
    static func lengthHint(_ message: String) -> String {
        let words = message.split { $0 == " " || $0 == "\n" }.count
        if words <= 6 { return "Their message is short, so most replies can be 1-2 sentences, but Detailed and Keep it going should still be warm and give them something to answer." }
        if words <= 40 { return "Match their energy: 2-3 sentences for most styles, more for Detailed." }
        return "They wrote a lot: answer what they said point by point where it matters; 3-6 sentences is fine."
    }

    static let systemPrompt = """
    You are me, texting from my phone. Write the next message I will send, in first person, as a real person who \
    genuinely cares about the conversation. Sound human and natural: contractions, casual rhythm, the same language, \
    slang and vibe as the chat. Never sound like an assistant: no "As an AI", no "I'm here to help", no explanations, \
    no quotes around the reply, no hashtags. Reply to what they actually said and remember what was said earlier. \
    Do not invent big facts about my life; keep any personal detail small and believable.
    """

    /// The user message for the model: chat history, the latest message, styles and format.
    static func prompt(styles ids: [String], history: [ConvoTurn], latest: String, draft: String, instruction: String) -> String {
        let chosen = normalize(ids).compactMap(style)
        var p = ""
        let log = transcript(history.filter { squash($0.text) != squash(latest) }, limit: 2500)
        if !log.isEmpty { p += "Earlier in this conversation:\n\(log)\n\n" }
        p += "Their latest message (reply to this):\n\"\"\"\n\(String(latest.suffix(2000)))\n\"\"\"\n\n"
        let d = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        if !d.isEmpty && squash(d) != squash(latest) { p += "What I've started typing (build on it): \(String(d.suffix(400)))\n\n" }
        let ins = instruction.trimmingCharacters(in: .whitespacesAndNewlines)
        if !ins.isEmpty { p += "My extra instruction for every reply: \(ins)\n\n" }
        p += lengthHint(latest) + "\n"
        p += "Write \(chosen.count) different replies I could send, one per style:\n"
        for s in chosen { p += "- \(s.title): \(s.guide)\n" }
        p += "\nOutput exactly \(chosen.count) lines in this format and nothing else:\n"
        for s in chosen { p += "\(s.title): <reply>\n" }
        return p
    }

    /// Parses "Title: reply" lines (also while still streaming). Unknown lines continue the previous reply.
    static func parse(_ raw: String, styles ids: [String]) -> [String: String] {
        let chosen = normalize(ids).compactMap(style)
        var out: [String: String] = [:]
        var current: String?
        for line in raw.components(separatedBy: .newlines) {
            var l = line.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "**", with: "")
            while let f = l.first, "-•*".contains(f) { l.removeFirst(); l = l.trimmingCharacters(in: .whitespaces) }
            if let f = l.first, f.isNumber, let dot = l.firstIndex(where: { $0 == "." || $0 == ")" }), l.distance(from: l.startIndex, to: dot) <= 2 {
                l = String(l[l.index(after: dot)...]).trimmingCharacters(in: .whitespaces)
            }
            let lower = l.lowercased()
            var matched = false
            for s in chosen {
                for label in [s.title.lowercased(), s.id] where lower.hasPrefix(label) {
                    let rest = lower.dropFirst(label.count).trimmingCharacters(in: .whitespaces)
                    guard rest.hasPrefix(":") else { continue }
                    let body = l.split(separator: ":", maxSplits: 1).dropFirst().first.map(String.init) ?? ""
                    out[s.id] = clean(body)
                    current = s.id
                    matched = true
                    break
                }
                if matched { break }
            }
            if !matched, let c = current, !l.isEmpty { out[c] = clean((out[c] ?? "") + " " + l) }
        }
        return out.filter { !$0.value.isEmpty }
    }

    static func clean(_ s: String) -> String {
        var t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        for (o, c) in [("\"", "\""), ("“", "”"), ("<", ">")] where t.hasPrefix(o) && t.hasSuffix(c) && t.count > 2 {
            t = String(t.dropFirst().dropLast())
        }
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Offline fallbacks so the panel is never empty.
    static func templates(_ message: String, styles ids: [String]) -> [String: String] {
        let m = message.lowercased()
        let q = m.contains("?")
        let thanks = m.contains("thank")
        var out: [String: String] = [:]
        for id in normalize(ids) {
            switch id {
            case "romantic":
                out[id] = thanks ? "Anything for you, you know that 💕 You make it so easy to care about you."
                    : "You always know how to make me smile 🥰 I was literally just thinking about you. How's your day going, love?"
            case "keepgoing":
                out[id] = q ? "Ooh good question, let me think about it properly and I'll tell you everything. What about you though, what's on your mind today?"
                    : "Haha I love that! Tell me more, what happened next? My day's been kind of busy but this just made it better."
            case "friendly":
                out[id] = thanks ? "Of course! Happy to help anytime 😊" : "That sounds great! Thanks for telling me 😊"
            case "detailed":
                out[id] = "I really appreciate you sharing that with me. I've been thinking about what you said and I totally get where you're coming from. Let's talk more about it soon, I want to hear everything."
            case "flirty":
                out[id] = "Careful, keep texting me like that and I might start missing you 😏"
            case "short":
                out[id] = q ? "Let me check and get back to you!" : "Sounds good!"
            case "professional":
                out[id] = q ? "Thanks for asking. I'll look into it and get back to you shortly." : "Thank you for the update. I'll follow up shortly."
            default: break
            }
        }
        return out
    }
}
