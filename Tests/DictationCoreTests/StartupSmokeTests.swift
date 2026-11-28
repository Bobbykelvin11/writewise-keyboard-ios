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
        let long = String(repeating: "This is a long pasted article sentence about many things. ", count: 12)
        XCTAssertEqual(SparkleJob.pick(long, typedByUser: true), .summarize)
        XCTAssertEqual(SparkleJob.pick("Hey, are you coming to the party tonight?", typedByUser: false), .reply)
        XCTAssertEqual(SparkleJob.pick("i cant come tomorow sorry", typedByUser: true), .fixAndImprove)
        XCTAssertEqual(SparkleJob.pick("Quarterly numbers attached.", typedByUser: false), .improve)
    }
}
