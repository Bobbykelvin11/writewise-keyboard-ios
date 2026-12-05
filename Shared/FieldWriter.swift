import Foundation

/// The minimal text-field surface a keyboard sees (UITextDocumentProxy in the app, a fake in tests).
protocol FieldTextProxy: AnyObject {
    var beforeText: String? { get }
    var afterText: String? { get }
    func moveCaret(by utf16Offset: Int)
    func deleteOne()
    func insert(_ text: String)
}

/// Every AI result REPLACES the whole field text: move to the end, delete everything, then insert.
enum FieldWriter {
    /// Hard cap on deleteBackward calls so a misbehaving host can never hang the keyboard.
    static let deleteCap = 20_000

    /// Moves the caret to the end of the field (a few passes, the host only shows a window).
    static func moveToEnd(_ p: FieldTextProxy) {
        for _ in 0..<60 {
            let after = p.afterText ?? ""
            if after.isEmpty { return }
            p.moveCaret(by: after.utf16.count)
            if (p.afterText ?? "") == after { return }   // host did not move
        }
    }

    /// Deletes every character in the field. Returns true when both contexts end up empty.
    @discardableResult
    static func clearAll(_ p: FieldTextProxy, cap: Int = deleteCap) -> Bool {
        moveToEnd(p)
        var deleted = 0
        var stalls = 0
        while deleted < cap {
            let before = p.beforeText ?? ""
            let after = p.afterText ?? ""
            if before.isEmpty && after.isEmpty { return true }
            if before.isEmpty {
                // Text remains after the caret: hop to the end and keep deleting.
                p.moveCaret(by: after.utf16.count)
                if (p.beforeText ?? "").isEmpty { stalls += 1; if stalls > 3 { return false } }
                continue
            }
            let n = min(before.count, cap - deleted)
            for _ in 0..<n { p.deleteOne() }
            deleted += n
            if (p.beforeText ?? "") == before { stalls += 1; if stalls > 3 { return false } } else { stalls = 0 }
        }
        let b = p.beforeText ?? "", a = p.afterText ?? ""
        return b.isEmpty && a.isEmpty
    }

    /// Clears the field, then inserts `text`. The original is never kept beside the result.
    static func replaceAll(_ p: FieldTextProxy, with text: String, cap: Int = deleteCap) {
        clearAll(p, cap: cap)
        if !text.isEmpty { p.insert(text) }
    }

    /// Voice cleanup: swap the raw spoken words for the cleaned text inside the full field text.
    static func substitute(in field: String, raw: String, cleaned: String) -> String? {
        guard !raw.isEmpty, let r = field.range(of: raw, options: .backwards) else { return nil }
        var f = field
        f.replaceSubrange(r, with: cleaned)
        return f
    }
}
