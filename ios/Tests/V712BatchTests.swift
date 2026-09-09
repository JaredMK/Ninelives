import XCTest
@testable import GameCore

/// v7.12 — ONE notice line for every engine-raised in-deal message: each
/// holds for a finite time and a tap ends it early (DealNotice/NoticeQueue,
/// the model DealScene drives). The bug: Long Odds and MALFUNCTION drew on
/// the hold-help panel, which only hides on a touch.
final class V712BatchTests: XCTestCase {
    private func spec(_ id: Int, _ rank: Int) -> CardSpec { IV.spec(id, rank) }

    /// Every producer shape the scene has: a feed burst, a titled popup, a
    /// titled popup with a card — none may outstay the cap.
    private var everyShape: [(String, DealNotice)] {
        [
            ("feed burst", .feed(["Card purged by Long Odds", "+2 coins from Bonus Coin"])),
            ("feed burst, capped", .feed((1...9).map { "line \($0)" })),
            ("MALFUNCTION", DealNotice(title: "MALFUNCTION",
                                       lines: ["K♠ malfunctioned. The correct guess killed the pile."])),
            ("Long Odds", DealNotice(title: "LONG ODDS", lines: ["7♠ purged from the deck"], card: spec(7, 7))),
            ("long body", DealNotice(title: "X", lines: (1...12).map { "line \($0)" })),
        ]
    }

    func testEveryNoticeAutoDismissesInsideTheCap() {
        for (name, n) in everyShape {
            XCTAssertGreaterThan(n.hold, 0, "\(name): shows for a moment")
            XCTAssertLessThanOrEqual(n.hold, DealNotice.maxHold, "\(name): never outstays the cap")
            XCTAssertTrue(n.hold.isFinite, "\(name): a finite hold — nothing waits for a touch")
        }
        // The feed's v7.01 curve, the title counting as a line.
        XCTAssertEqual(DealNotice.feed(["a", "b"]).hold, 1.3 + 0.8, accuracy: 0.001)
        XCTAssertEqual(DealNotice(title: "T", lines: ["a"]).hold, 1.3 + 0.8, accuracy: 0.001)
    }

    func testFeedBurstCapsAtFourLinesFoldingTheOverflow() {
        let n = DealNotice.feed((1...9).map { "line \($0)" })
        XCTAssertEqual(n.lines, ["line 1", "line 2", "line 3", "+6 more…"])
        XCTAssertNil(n.title); XCTAssertNil(n.card)
        XCTAssertEqual(DealNotice.feed(["a", "b", "c", "d"]).lines.count, 4, "four fit as they are")
    }

    func testNoticesQueueInOrderAndATapAdvancesAtOnce() {
        var q = NoticeQueue()
        let burst = DealNotice.feed(["Card purged by Long Odds"])
        let odds = DealNotice(title: "LONG ODDS", lines: ["7♠ purged from the deck"], card: spec(7, 7))
        let mal = DealNotice(title: "MALFUNCTION", lines: ["K♠ malfunctioned."])
        XCTAssertEqual(q.enqueue(burst), burst, "an empty line shows the first at once")
        XCTAssertNil(q.enqueue(odds), "…the next waits behind it")
        XCTAssertNil(q.enqueue(mal))
        XCTAssertEqual(q.showing, burst)
        XCTAssertEqual(q.pending, [odds, mal])
        // A tap (or the timer) ends the showing one: the next follows immediately.
        XCTAssertEqual(q.finish(), odds)
        XCTAssertEqual(q.showing, odds)
        XCTAssertEqual(q.finish(), mal)
        XCTAssertNil(q.finish(), "the line empties")
        XCTAssertNil(q.showing)
        XCTAssertEqual(q.enqueue(burst), burst, "…and the next arrival shows at once again")
        q.clear()
        XCTAssertNil(q.showing); XCTAssertTrue(q.pending.isEmpty)
    }

    func testLongOddsFeedLineStillReads() {
        XCTAssertEqual(EventFeed.message(klass: "samePower", id: "linkPurge", label: "Long Odds", values: ["purged": 1]),
                       "Card purged by Long Odds")
    }
}
