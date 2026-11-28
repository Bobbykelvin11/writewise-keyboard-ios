import Foundation

/// What one tap of the sparkle button does with the text in the message field.
enum SparkleJob: String, Equatable {
    case summarize, reply, fixAndImprove, improve

    var label: String {
        switch self {
        case .summarize: return "Summarized"
        case .reply: return "Replied"
        case .fixAndImprove: return "Fixed & improved"
        case .improve: return "Improved"
        }
    }

    /// Long text → summarize. Pasted text that reads like a message from someone else → reply.
    /// The user's own typed draft → fix and improve. Anything else → improve.
    static func pick(_ raw: String, typedByUser: Bool) -> SparkleJob {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let words = t.split(whereSeparator: { $0.isWhitespace }).count
        let lines = t.split(whereSeparator: { $0 == "\n" }).count
        if words >= 90 || t.count >= 520 || (lines >= 6 && words >= 50) { return .summarize }
        if typedByUser { return .fixAndImprove }
        if looksIncoming(t) { return .reply }
        return .improve
    }

    /// A question, or a message addressed to the reader ("you", a greeting, a request).
    static func looksIncoming(_ t: String) -> Bool {
        let lower = " " + t.lowercased() + " "
        if t.contains("?") { return true }
        let cues = [" you ", " your ", " you're ", " u ", " ur ", "can you", "could you", "let me know", "are you",
                    "hey ", "hi ", "hello", "good morning", "how far", "how you dey", "wetin", "abeg", "pls", "please"]
        let hits = cues.filter { lower.contains($0) }.count
        return hits >= 1 && t.split(whereSeparator: { $0.isWhitespace }).count >= 2
    }
}
