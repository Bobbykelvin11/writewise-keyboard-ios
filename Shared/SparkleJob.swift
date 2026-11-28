import Foundation

/// What one tap of the sparkle button does with the text in the message field.
enum SparkleJob: String, Equatable, CaseIterable {
    case summarize, reply, rewriteDetailed, expand, improve

    var label: String {
        switch self {
        case .summarize: return "Summarized"
        case .reply: return "Reply written"
        case .rewriteDetailed: return "Rewritten"
        case .expand: return "Expanded"
        case .improve: return "Improved"
        }
    }

    /// First tap: read the text and pick what's needed.
    /// Article / long paste → summarize. Pasted message from someone else → reply.
    /// Bad English or spelling → detailed rewrite. Short message → expand. Otherwise → detailed improve.
    static func pick(_ raw: String, typedByUser: Bool) -> SparkleJob {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let words = t.split(whereSeparator: { $0.isWhitespace }).count
        if looksLikeArticle(t, words: words, typedByUser: typedByUser) { return .summarize }
        if !typedByUser && looksIncoming(t) { return .reply }
        if looksRough(t) { return .rewriteDetailed }
        if words <= 14 { return .expand }
        return .improve
    }

    /// Each further tap: a different approach, always from the ORIGINAL text.
    static func cycle(first: SparkleJob, round: Int) -> SparkleJob {
        let rest: [SparkleJob]
        switch first {
        case .summarize: rest = [.improve, .expand, .reply]
        case .reply: rest = [.reply, .rewriteDetailed, .expand]
        default: rest = [.rewriteDetailed, .expand, .reply, .improve]
        }
        return round == 0 ? first : rest[(round - 1) % rest.count]
    }

    static func looksLikeArticle(_ t: String, words: Int, typedByUser: Bool) -> Bool {
        let paragraphs = t.components(separatedBy: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.count
        if words >= 220 { return true }
        if !typedByUser && words >= 120 { return true }
        return paragraphs >= 4 && words >= 120
    }

    /// Spelling / grammar that clearly needs a rewrite (lower-case i, missing apostrophes, texting shorthand, Pidgin, no capitals).
    static func looksRough(_ t: String) -> Bool {
        let lower = " " + t.lowercased() + " "
        var score = 0
        let cues = [" i ", " im ", " dont ", " cant ", " wont ", " didnt ", " doesnt ", " isnt ", " ur ", " u ", " pls ", " plz ",
                    " wanna ", " gonna ", " thx ", " tho ", " cuz ", " bcos ", " becos ", " wat ", " dat ", " dis ", " dey ", " wetin ",
                    " abeg ", " na ", " una ", " sabi ", " teh ", " recieve ", " alot ", " definately ", " tommorow ", " tomorow "]
        score += cues.filter { lower.contains($0) }.count
        if let f = t.first(where: { $0.isLetter }), f.isLowercase { score += 1 }
        if AutoGrammar.correct(t) != t { score += 1 }
        return score >= 2
    }

    /// A question, or a message addressed to the reader ("you", a greeting, a request).
    static func looksIncoming(_ t: String) -> Bool {
        let lower = " " + t.lowercased() + " "
        if t.contains("?") { return true }
        let cues = [" you ", " your ", " you're ", " u ", " ur ", "can you", "could you", "let me know", "are you",
                    "hey ", "hi ", "hello", "good morning", "how far", "how you dey", "wetin", "abeg", "pls", "please"]
        return cues.contains { lower.contains($0) } && t.split(whereSeparator: { $0.isWhitespace }).count >= 2
    }

    /// Strong instructions for the AI engine.
    func instructions(variation: Int) -> String {
        var s: String
        switch self {
        case .summarize:
            s = "This is an article or long pasted text. Write a clear, well-organized summary in good English: the key points, names and numbers, in a few short sentences or bullet-like lines."
        case .reply:
            s = "This is a message someone sent me. Write a warm, natural, detailed reply from me that answers everything they said or asked, in clear, correct English, ready to send. Write only the reply."
        case .rewriteDetailed:
            s = "Rewrite this into correct, clear, natural and DETAILED English. Fix every spelling, grammar and punctuation mistake, turn any Pidgin or texting shorthand into proper English, and make it fuller and more complete (add helpful detail and smooth sentences) while keeping exactly my meaning and intent. Do not answer it; it is my own message."
        case .expand:
            s = "This message is short. Expand it into a longer, fuller, well-written message with the same meaning and intent: about 3 to 5 sentences, warm and natural, correct English. Do not answer it; it is my own message."
        case .improve:
            s = "Improve this message: correct English, better clarity, flow and word choice, and a bit more detail where it helps. Keep my meaning and intent. Do not answer it; it is my own message."
        }
        s += " Output only the final text, with no quotes, labels or explanations."
        if variation > 0 {
            s += " This is version \(variation + 1): use clearly different wording, sentence structure and length from any earlier version."
        }
        return s
    }
}
