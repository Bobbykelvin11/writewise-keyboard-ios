import XCTest
@testable import DictationCore

/// Everything the keyboard can touch while starting must load fast, without traps, and without duplicate keys.
final class StartupSmokeTests: XCTestCase {
    func testStaticMapsLoadQuicklyWithoutDuplicates() {
        let start = Date()
        let phrases = PidginEnglish.phrases
        let repairs = PidginEnglish.repairs
        let hints = PidginEnglish.contextualStrings
        XCTAssertLessThan(Date().timeIntervalSince(start), 0.5)
        XCTAssertGreaterThanOrEqual(phrases.count, 150)
        XCTAssertEqual(Set(phrases.map { $0.0.lowercased() }).count, phrases.count, "duplicate phrase keys")
        XCTAssertEqual(Set(repairs.map { $0.0.lowercased() }).count, repairs.count, "duplicate repair keys")
        XCTAssertFalse(hints.isEmpty)
        XCTAssertFalse(PidginEnglish.markers.isEmpty)
    }

    func testVoiceMemoryLoadIsGuarded() {
        let suite = "writewise.smoke.\(UUID().uuidString)"
        let d = UserDefaults(suiteName: suite)!
        defer { d.removePersistentDomain(forName: suite) }
        d.set(Data("not json".utf8), forKey: "voiceMemory")
        let m = VoiceMemoryStore.load(groupID: "group.does.not.exist", defaults: d)
        XCTAssertNotNil(m)
        XCTAssertFalse(VoiceMemoryStore.fileURL(groupID: nil).path.isEmpty)
    }

    func testAutoGrammarHandlesOddInput() {
        for s in ["", " ", ".", "\n\n", "😀😀.", "i", String(repeating: "a ", count: 400)] {
            _ = AutoGrammar.correct(s, addEndPunctuation: true)
            _ = AutoGrammar.targetSentence(beforeCursor: s, idleAfterSpace: true)
            _ = AutoGrammar.targetSentence(beforeCursor: s, idleAfterSpace: false)
            _ = PidginEnglish.toStandardEnglish(s)
        }
    }
}

final class SparkleJobTests: XCTestCase {
    func testPicksTheJob() {
        let article = String(repeating: "This is a long pasted article sentence about many things in the news today. ", count: 20)
        XCTAssertEqual(SparkleJob.pick(article, typedByUser: false), .summarize)
        XCTAssertEqual(SparkleJob.pick("Hey, are you coming to the party tonight?", typedByUser: false), .reply)
        XCTAssertEqual(SparkleJob.pick("i dont no if i can come tomorow sha", typedByUser: true), .rewriteDetailed)
        XCTAssertEqual(SparkleJob.pick("Running late, see you soon.", typedByUser: true), .expand)
    }

    func testRetapsCycleDifferentJobs() {
        let a = SparkleJob.cycle(first: .expand, round: 1)
        let b = SparkleJob.cycle(first: .expand, round: 2)
        let c = SparkleJob.cycle(first: .expand, round: 3)
        XCTAssertEqual(SparkleJob.cycle(first: .expand, round: 0), .expand)
        XCTAssertEqual(Set([a, b, c]).count, 3)
        XCTAssertTrue(SparkleJob.reply.instructions(variation: 2).contains("version 3"))
    }
}

final class StandardEnglishOutputTests: XCTestCase {
    let pidginInputs = [
        "abeg how far, wetin dey happen for there?",
        "I no sabi wetin una dey talk sha, no wahala",
        "oya make we go, I dey come now now",
    ]

    func testGuardRemovesPidginMarkers() {
        for i in pidginInputs {
            let out = PidginEnglish.ensureStandard(i)
            XCTAssertFalse(PidginEnglish.looksLikePidgin(out), "Pidgin left in: \(out)")
            XCTAssertFalse(out.isEmpty)
        }
    }

    func testOfflineReplyFallbackIsStandardEnglish() {
        for i in pidginInputs {
            let reply = ReplyCore.blendTemplate(PidginEnglish.ensureStandard(i), styles: ReplyCore.defaultSelection, personalVocab: [], lastMe: nil)
            XCTAssertFalse(PidginEnglish.looksLikePidgin(PidginEnglish.ensureStandard(reply)), reply)
        }
    }

    func testSparklePromptsDemandStandardEnglish() {
        XCTAssertTrue(PidginEnglish.standardEnglishRule.contains("Never write Nigerian Pidgin"))
        XCTAssertFalse(PidginEnglish.looksLikePidgin("Here is the gist of the plan."))
        XCTAssertEqual(VoiceMode.defaultMode, .cleanEnglish)
    }
}

/// Fake host field: text plus a caret, with a limited visible window like iOS.
final class FakeField: FieldTextProxy {
    var text: String
    var caret: Int
    let window: Int
    var deletes = 0
    init(_ t: String, caret: Int? = nil, window: Int = 50) { text = t; self.caret = caret ?? t.count; self.window = window }
    var beforeText: String? { let s = text.index(text.startIndex, offsetBy: max(0, caret - window)); let e = text.index(text.startIndex, offsetBy: caret); return String(text[s..<e]) }
    var afterText: String? { let s = text.index(text.startIndex, offsetBy: caret); let e = text.index(text.startIndex, offsetBy: min(text.count, caret + window)); return String(text[s..<e]) }
    func moveCaret(by n: Int) { caret = max(0, min(text.count, caret + n)) }
    func deleteOne() { guard caret > 0 else { return }; let i = text.index(text.startIndex, offsetBy: caret - 1); text.remove(at: i); caret -= 1; deletes += 1 }
    func insert(_ t: String) { let i = text.index(text.startIndex, offsetBy: caret); text.insert(contentsOf: t, at: i); caret += t.count }
}

final class FieldReplaceTests: XCTestCase {
    func testReplaceNeverKeepsOriginal() {
        let original = String(repeating: "i dont no wat u mean bro. ", count: 20)
        let f = FakeField(original, caret: 37)          // caret in the middle, long text beyond the window
        FieldWriter.replaceAll(f, with: "I don't know what you mean.")
        XCTAssertEqual(f.text, "I don't know what you mean.")
        XCTAssertFalse(f.text.contains("bro"))
    }

    func testEmptyFieldAndCap() {
        let f = FakeField("")
        FieldWriter.replaceAll(f, with: "Hello.")
        XCTAssertEqual(f.text, "Hello.")
        let g = FakeField(String(repeating: "a", count: 500))
        XCTAssertFalse(FieldWriter.clearAll(g, cap: 100))
        XCTAssertLessThanOrEqual(g.deletes, 100)
    }

    func testUndoRestoresOriginal() {
        let original = "abeg send am now"
        let f = FakeField(original, caret: 4)
        FieldWriter.replaceAll(f, with: "Please send it now.")
        FieldWriter.replaceAll(f, with: original)       // Undo path writes the saved original back
        XCTAssertEqual(f.text, original)
    }

    func testVoiceCleanupSubstitutesNotAppends() {
        let field = "Hi Tunde. I dey come now now"
        let out = FieldWriter.substitute(in: field, raw: "I dey come now now", cleaned: "I'm coming right away.")
        XCTAssertEqual(out, "Hi Tunde. I'm coming right away.")
    }
}
