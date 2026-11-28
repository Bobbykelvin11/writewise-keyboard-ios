import XCTest
@testable import DictationCore

final class ReplyCoreTests: XCTestCase {
    func testDefaultStyles() {
        XCTAssertEqual(ReplyCore.normalize([]), ["romantic", "keepgoing", "friendly", "detailed"])
        XCTAssertEqual(ReplyCore.styles.count, 7)
    }

    func testToggleKeepsOneToFour() {
        var s = ReplyCore.defaultSelection
        s = ReplyCore.toggle("flirty", in: s)               // full: replaces the last one
        XCTAssertEqual(s.count, 4)
        XCTAssertTrue(s.contains("flirty"))
        s = ["short"]
        XCTAssertEqual(ReplyCore.toggle("short", in: s), ["short"])   // never empty
        XCTAssertEqual(ReplyCore.toggle("romantic", in: s), ["romantic", "short"])
    }

    func testMemoryDedupesAndExpires() {
        var h: [ConvoTurn] = []
        h = ReplyCore.remember(h, who: "them", text: "Hey how was your day?", now: 100)
        h = ReplyCore.remember(h, who: "them", text: "hey how was  your day?", now: 110)
        XCTAssertEqual(h.count, 1)
        h = ReplyCore.remember(h, who: "me", text: "Long but good!", now: 120)
        XCTAssertEqual(h.count, 2)
        XCTAssertEqual(ReplyCore.transcript(h), "Them: Hey how was your day?\nMe: Long but good!")
        h = ReplyCore.remember(h, who: "them", text: "New day", now: 120 + 13 * 3600)
        XCTAssertEqual(h.map(\.text), ["New day"])
        for i in 0..<40 { h = ReplyCore.remember(h, who: i % 2 == 0 ? "me" : "them", text: "m\(i)", now: 200_000 + Double(i)) }
        XCTAssertEqual(h.count, ReplyCore.maxTurns)
    }

    func testPromptHasHistoryStylesAndFormat() {
        let h = [ConvoTurn(who: "them", text: "I miss you", time: 1), ConvoTurn(who: "me", text: "I miss you more", time: 2)]
        let p = ReplyCore.prompt(styles: ReplyCore.defaultSelection, history: h, latest: "What are you doing tonight?", draft: "", instruction: "ask her out")
        XCTAssertTrue(p.contains("Them: I miss you\nMe: I miss you more"))
        XCTAssertTrue(p.contains("What are you doing tonight?"))
        XCTAssertTrue(p.contains("ask her out"))
        XCTAssertTrue(p.contains("Romantic: <reply>"))
        XCTAssertTrue(p.contains("Keep it going: <reply>"))
        XCTAssertFalse(p.contains("Professional: <reply>"))
        XCTAssertFalse(ReplyCore.systemPrompt.contains("As an AI,"))
    }

    func testParse() {
        let raw = """
        **Romantic:** "Aww you're the sweetest 🥰 I can't wait to see you."
        Keep it going: Haha same! So what's the plan
        for tonight?
        - Friendly: Sounds fun!
        3. Detailed: I had such a long day.
        """
        let r = ReplyCore.parse(raw, styles: ReplyCore.defaultSelection)
        XCTAssertEqual(r["romantic"], "Aww you're the sweetest 🥰 I can't wait to see you.")
        XCTAssertEqual(r["keepgoing"], "Haha same! So what's the plan for tonight?")
        XCTAssertEqual(r["friendly"], "Sounds fun!")
        XCTAssertEqual(r["detailed"], "I had such a long day.")
    }

    func testTemplatesCoverSelection() {
        let t = ReplyCore.templates("hey?", styles: ["flirty", "short", "professional"])
        XCTAssertEqual(Set(t.keys), ["flirty", "short", "professional"])
    }
}
