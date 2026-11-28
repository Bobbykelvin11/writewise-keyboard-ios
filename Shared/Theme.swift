import SwiftUI

enum Brand {
    static let accent = Color(red: 0.082, green: 0.769, blue: 0.494)   // #15C47E
    static let accentSoft = Color(red: 0.082, green: 0.769, blue: 0.494).opacity(0.14)
    static let teal = Color(red: 0.13, green: 0.79, blue: 0.59)
}

extension WritingIssue.Kind {
    var color: Color {
        switch self {
        case .spelling: return Color(red: 0.93, green: 0.27, blue: 0.33)
        case .grammar: return Color(red: 0.98, green: 0.58, blue: 0.13)
        case .punctuation: return Color(red: 0.20, green: 0.55, blue: 0.98)
        case .clarity: return Color(red: 0.62, green: 0.40, blue: 0.95)
        }
    }
}
