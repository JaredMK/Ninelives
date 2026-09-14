import XCTest
@testable import GameCore

/// v7.11 — LONG ODDS purges the card the landed card lands ON: immediate,
/// permanent (the flow's durable write off `purgedCardId`), the card leaves
/// the pile. No roll, no picker, no deferred queue.
final class V711BatchTests: XCTestCase {
    private let data = GameData.shared

    private func spec(_ id: Int, _ rank: Int, _ suit: String = "♠",
                      _ stickers: [String] = []) -> CardSpec {
        IV.spec(id, rank, suit, stickers)
    }
    private func card(_ id: Int, _ rank: Int, _ suit: String = "♠") -> LiveCard {
        DeckManager.toCard(spec(id, rank, suit), data: data)
    }
    /// Fire on a REAL correct Same and capture the power's result.
    private func sameOnPileZero(_ e: GameEngine) -> SamePowerResult? {
        var fired: SamePowerResult?
        e.on { if case .samePower(let r) = $0 { fired = r } }
        e.guess(0, .same)
        return fired
    }

    func testLongOddsPurgesTheCardTheLandedCardLandsOn() {
        // Pile 1: a 3♣ base with a 7♠ on top; the draw is a 7♥ → correct Same.
        let e = IV.engine(tops: [spec(1, 7, "♠"), spec(2, 6, "♥"), spec(3, 5, "♦")],
                          deckOrder: [spec(50, 7, "♥"), spec(51, 2)], samePower: "linkPurge")
        e.board.piles[0].cards.insert(card(90, 3, "♣"), at: 0)
        XCTAssertEqual(e.board.piles[0].cards.map(\.id), [90, 1], "setup: base 3♣, top 7♠")
        let deckBefore = e.deck.remaining()
        guard let res = sameOnPileZero(e) else { return XCTFail("Long Odds did not fire on a correct Same") }
        XCTAssertTrue(e.board.isActive(0), "a correct Same — the pile lives")
        XCTAssertEqual(e.board.piles[0].cards.map(\.id), [90, 50],
                       "the 7♠ the 7♥ landed on left the pile; the base and the landed card stay")
        XCTAssertEqual(res.purgedCardId, 1, "the beneath card is reported for the flow's durable deck removal")
        XCTAssertEqual(res.amount, 1)
        XCTAssertEqual(e.deck.remaining(), deckBefore - 1, "only the draw left the deck — the purge is on the board")
        XCTAssertEqual(EventFeed.message(klass: "samePower", id: "linkPurge", label: "Long Odds", values: ["purged": 1]),
                       "Card purged by Long Odds")
    }

    func testEdgeATwoCardPileSurvivesAsTheLandedCardAlone() {
        // The landed card sits directly on the pile's base card: purging it
        // leaves a ONE-card pile — the landed card — which is a normal pile.
        let e = IV.engine(tops: [spec(1, 7, "♠"), spec(2, 6, "♥"), spec(3, 5, "♦")],
                          deckOrder: [spec(50, 7, "♥"), spec(51, 2), spec(52, 9)], samePower: "linkPurge")
        guard let res = sameOnPileZero(e) else { return XCTFail("did not fire") }
        XCTAssertEqual(res.purgedCardId, 1, "the base card was the beneath card")
        XCTAssertTrue(e.board.isActive(0), "the pile survives")
        XCTAssertEqual(e.board.piles[0].cards.map(\.id), [50], "…as the landed card alone")
        XCTAssertEqual(e.board.pileSize(0), 1)
        // …and it keeps playing: the next draw lands on that lone card.
        e.guess(0, .lower)   // 2 on 7: correct
        XCTAssertTrue(e.board.isActive(0))
        XCTAssertEqual(e.board.piles[0].cards.map(\.id), [50, 51], "the lone card took the next landing normally")
    }

    func testEdgeAJokerBeneathIsCut() {
        // v7.20: a Same on a Joker top is always correct, so the power fires —
        // and the Joker IS purged. Jokers being purgeable is deliberate: an
        // exempt Joker top was a free permanent shield for the pile beneath
        // it. Only a Blank stays uncuttable.
        let e = IV.engine(tops: [IV.spec(1, 0, joker: true), spec(2, 6, "♥"), spec(3, 5, "♦")],
                          deckOrder: [spec(50, 7, "♥"), spec(51, 2)], samePower: "linkPurge")
        guard let res = sameOnPileZero(e) else { return XCTFail("did not fire") }
        XCTAssertEqual(res.purgedCardId, 1, "the Joker the card landed on is purged")
        XCTAssertEqual(e.board.piles[0].cards.map(\.id), [50], "the pile keeps the landed card alone")
        XCTAssertTrue(e.board.isActive(0), "…and survives as a one-card pile")
    }

    func testNoDeferredQueueRemains() {
        let def = data.samePowerTypes.get("linkPurge")!
        XCTAssertNil(def.raw["deferred"]); XCTAssertNil(def.raw["chance"])
        // The campaign save no longer carries the owed-purge count.
        let c = CampaignState(store: MemoryStore())
        c.setDeck("pink"); c.setTier("regular"); c.setSeedOverride(7); c.reset()
        XCTAssertFalse(String(describing: c.serialize()).contains("pendingPurges"),
                       "no pendingPurges key in the blob")
        // A pre-v7.11 blob carrying the key still restores (the key is ignored).
        var blob = c.serialize()
        blob["pendingPurges"] = .number(3)
        let twin = CampaignState(store: MemoryStore())
        XCTAssertTrue(twin.restore(blob), "an old save with the retired key restores cleanly")
        // The durable-write contract the flow relies on still holds.
        let victim = c.getRunDeck()[0].id
        XCTAssertTrue(c.removeDeckCard(victim))
        XCTAssertFalse(c.getRunDeck().contains { $0.id == victim }, "removeDeckCard is permanent")
    }
}
