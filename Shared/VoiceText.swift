import Foundation

/// Pure text helpers for WriteWise Voice (Hex-style dictation). Linux-testable.
enum VoiceText {
    /// Whisper adds tags like [BLANK_AUDIO] or (music); drop them and tidy spaces.
    static func cleanWhisper(_ s: String) -> String {
        var t = s.replacingOccurrences(of: "\\[[^\\]]*\\]", with: " ", options: .regularExpression)
        t = t.replacingOccurrences(of: "\\((?:music|applause|laughs?|silence|noise|inaudible)[^)]*\\)", with: " ",
                                   options: [.regularExpression, .caseInsensitive])
        t = t.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Custom word list: names and terms keep the exact spelling the user typed in.
    static func applyCasing(_ text: String, words: [String]) -> String {
        var t = text
        for raw in words {
            let w = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !w.isEmpty else { continue }
            let pattern = "(?<![\\p{L}\\p{N}])" + NSRegularExpression.escapedPattern(for: w) + "(?![\\p{L}\\p{N}])"
            t = t.replacingOccurrences(of: pattern, with: NSRegularExpression.escapedTemplate(for: w),
                                       options: [.regularExpression, .caseInsensitive])
        }
        return t
    }

    /// Hints for Apple's recognizer: Pidgin/Nigerian words for understanding, plus the custom list.
    static func hints(custom: [VoiceCorrection], vocab: [String]) -> [String] {
        Array(PidginEnglish.recognizerHints(custom: custom, personal: vocab).prefix(100))
    }
}
