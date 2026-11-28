import XCTest
@testable import DictationCore

final class ReplyCoreTests: XCTestCase {
    func testDefaultStyles() {
        XCTAssertEqual(ReplyCore.styles.count, 12)
        XCTAssertEqual(ReplyCore.styles.map(\.id), [
            "romantic", "keepgoing", "friendly", "detailed", "flirty", "short", "professional",
            "myreply", "engaging", "latereply", "goodmorning", "howsday"
        ])
        XCTAssertEqual(ReplyCore.styles.suffix(5).map(\.title), [
            "My Reply", "Engaging", "Sorry for the Late Reply", "Good Morning", "How's Your Day"
        ])
        XCTAssertEqual(ReplyCore.styles.suffix(5).map(\.icon), [
            "person.fill", "bubble.left.and.text.bubble.right", "clock.arrow.circlepath", "sun.max.fill", "hand.wave"
        ])
        XCTAssertEqual(ReplyCore.normalize([]), [])
        XCTAssertEqual(ReplyCore.defaultSelection, [
            "romantic", "keepgoing", "friendly", "detailed",
            "myreply", "engaging", "latereply", "goodmorning", "howsday"
        ])
        XCTAssertFalse(ReplyCore.defaultSelection.contains("flirty"))
        XCTAssertEqual(ReplyCore.normalize(ReplyCore.defaultSelection), ReplyCore.defaultSelection)
    }

    func testSetOnOffHasNoLimit() {
        var s = ReplyCore.defaultSelection
        s = ReplyCore.set("flirty", on: true, in: s)
        XCTAssertEqual(s.count, 10)
        XCTAssertTrue(s.contains("flirty"))
        s = ReplyCore.set("short", on: true, in: s)
        s = ReplyCore.set("professional", on: true, in: s)
        XCTAssertEqual(s, ReplyCore.styles.map(\.id))          // all 12 can be on
        XCTAssertEqual(ReplyCore.set("romantic", on: false, in: ["romantic"]), [])
        XCTAssertEqual(ReplyCore.toggle("short", in: ["short"]), [])
        XCTAssertEqual(ReplyCore.toggle("romantic", in: []), ["romantic"])
        XCTAssertEqual(ReplyCore.set("bogus", on: true, in: ["friendly"]), ["friendly"])
    }

    func testMigrateEnablesNewStylesOnce() {
        let old = ["romantic", "keepgoing", "friendly", "detailed"]
        let first = ReplyCore.migrateEnabled(old, alreadyMigrated: false)
        XCTAssertEqual(first, old + ReplyCore.addedInV110)
        let afterUserTurnsOff = ReplyCore.migrateEnabled(["romantic"], alreadyMigrated: true)
        XCTAssertEqual(afterUserTurnsOff, ["romantic"])       // don't turn new ones back on
        XCTAssertEqual(ReplyCore.migrateEnabled(ReplyCore.defaultSelection, alreadyMigrated: false), ReplyCore.defaultSelection)
    }

    func testCanOpenWithoutMessage() {
        XCTAssertTrue(ReplyCore.canOpenWithoutMessage(["goodmorning"]))
        XCTAssertTrue(ReplyCore.canOpenWithoutMessage(["howsday", "short"]))
        XCTAssertFalse(ReplyCore.canOpenWithoutMessage(["romantic", "friendly"]))
        XCTAssertFalse(ReplyCore.canOpenWithoutMessage([]))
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
        let p = ReplyCore.prompt(styles: ["romantic", "keepgoing", "friendly", "detailed"], history: h, latest: "What are you doing tonight?", draft: "", instruction: "ask her out")
        XCTAssertTrue(p.contains("Them: I miss you\nMe: I miss you more"))
        XCTAssertTrue(p.contains("What are you doing tonight?"))
        XCTAssertTrue(p.contains("ask her out"))
        XCTAssertTrue(p.contains("Romantic: <reply>"))
        XCTAssertTrue(p.contains("Keep it going: <reply>"))
        XCTAssertFalse(p.contains("Professional: <reply>"))
        XCTAssertFalse(ReplyCore.systemPrompt.contains("As an AI,"))
        let mine = ReplyCore.prompt(styles: ["myreply"], history: h, latest: "Dinner?", draft: "", instruction: "",
                                    personalVocab: ["dude", "lol"], lastMe: "yeah I'm down lol")
        XCTAssertTrue(mine.contains("dude") && mine.contains("yeah I'm down lol") && mine.contains("sound like me"))
        let bare = ReplyCore.prompt(styles: ["goodmorning"], history: [], latest: "", draft: "", instruction: "")
        XCTAssertTrue(bare.contains("no incoming message"))
        XCTAssertTrue(bare.contains("Good Morning: <reply>"))
        XCTAssertFalse(bare.contains("Their latest message"))
    }

    func testParse() {
        let raw = """
        **Romantic:** "Aww you're the sweetest 🥰 I can't wait to see you."
        Keep it going: Haha same! So what's the plan
        for tonight?
        - Friendly: Sounds fun!
        3. Detailed: I had such a long day.
        My Reply: Yeah I'm down, let's do it.
        Engaging: Ooh nice, what time were you thinking?
        Sorry for the Late Reply: Sorry I'm just getting back to you — yes I'm free.
        Good Morning: Good morning ☀️ just saw this, hope your day's starting well.
        How's Your Day: Glad you texted. How's the rest of your day going?
        """
        let ids = ["romantic", "keepgoing", "friendly", "detailed", "myreply", "engaging", "latereply", "goodmorning", "howsday"]
        let r = ReplyCore.parse(raw, styles: ids)
        XCTAssertEqual(r["romantic"], "Aww you're the sweetest 🥰 I can't wait to see you.")
        XCTAssertEqual(r["keepgoing"], "Haha same! So what's the plan for tonight?")
        XCTAssertEqual(r["friendly"], "Sounds fun!")
        XCTAssertEqual(r["detailed"], "I had such a long day.")
        XCTAssertEqual(r["myreply"], "Yeah I'm down, let's do it.")
        XCTAssertEqual(r["engaging"], "Ooh nice, what time were you thinking?")
        XCTAssertEqual(r["latereply"], "Sorry I'm just getting back to you — yes I'm free.")
        XCTAssertEqual(r["goodmorning"], "Good morning ☀️ just saw this, hope your day's starting well.")
        XCTAssertEqual(r["howsday"], "Glad you texted. How's the rest of your day going?")
    }

    func testTemplatesCoverSelectionAndUseTheMessage() {
        let t = ReplyCore.templates("hey?", styles: ["flirty", "short", "professional"])
        XCTAssertEqual(Set(t.keys), ["flirty", "short", "professional"])
        let all = ReplyCore.templates("Want to get dinner tonight?", styles: ReplyCore.styles.map(\.id))
        XCTAssertEqual(Set(all.keys), Set(ReplyCore.styles.map(\.id)))
        XCTAssertTrue(all["latereply"]!.lowercased().contains("sorry"))
        XCTAssertTrue(all["latereply"]!.contains("dinner tonight") || all["latereply"]!.lowercased().contains("sorry"))
        XCTAssertTrue(all["goodmorning"]!.lowercased().contains("morning"))
        XCTAssertTrue(all["howsday"]!.lowercased().contains("day"))
        XCTAssertTrue(all["engaging"]!.contains("?"))
        // empty incoming: Good Morning and How's Your Day still produce a standalone message
        let bare = ReplyCore.templates("", styles: ["goodmorning", "howsday", "latereply", "myreply", "engaging"])
        XCTAssertEqual(bare.count, 5)
        XCTAssertTrue(bare["goodmorning"]!.lowercased().contains("morning"))
        XCTAssertTrue(bare["howsday"]!.contains("?"))
        // same seed keeps the same wording; different messages can differ
        XCTAssertEqual(ReplyCore.templates("hello there!", styles: ["engaging"])["engaging"],
                       ReplyCore.templates("hello there!", styles: ["engaging"])["engaging"])
        let a = ReplyCore.templates("I got a new puppy today", styles: ["engaging"])["engaging"]!
        let b = ReplyCore.templates("The flight was delayed again", styles: ["engaging"])["engaging"]!
        XCTAssertNotEqual(a, b)
        XCTAssertTrue(a.contains("puppy") || a.contains("?"))
    }
}
