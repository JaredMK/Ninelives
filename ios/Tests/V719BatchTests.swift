import XCTest
@testable import GameCore

/// v7.19 BATCH — Trapdoor first-landing-only (the infinite-bounce fix),
/// LONG ODDS' durable purge (the missing flow write-back), and the NETWORK
/// sticker pair (Network Bury / Network Coins).
final class V719BatchTests: XCTestCase {
    private let data = GameData.shared

    private func spec(_ id: Int, _ rank: Int, _ suit: String = "♠",
                      _ stickers: [String] = []) -> CardSpec {
        IV.spec(id, rank, suit, stickers)
    }
    private func logLines(_ e: GameEngine) -> [String] {
        e.run.log.flatMap { [$0.title] + $0.lines }
    }
    /// Force `id` to the front of the draw deck (bounce simulation without
    /// depending on returnCard's seeded random position).
    private func bringToFront(_ e: GameEngine, _ id: Int,
                              file: StaticString = #filePath, line: UInt = #line) {
        guard let c = e.deck.takeFirst(where: { $0.id == id }) else {
            return XCTFail("card \(id) is not in the deck", file: file, line: line)
        }
        e.deck.putNext(c)
    }

    // MARK: - 1. Trapdoor: first landing only

    func testTrapdoorFiresOnTheFirstLandingOnly() {
        let e = IV.engine(tops: [spec(1, 5, "♠"), spec(2, 6, "♥"), spec(3, 7, "♦")],
                          deckOrder: [spec(50, 8, "♠", ["trapdoor"]), spec(51, 10, "♣", ["trapdoor"]),
                                      spec(52, 4, "♥")])
        var drops = 0
        e.on { if case .trapdoorDropped = $0 { drops += 1 } }

        e.guess(0, .higher)   // 8♠ on 5♠ — correct; Trapdoor opens, card 1 falls back into the deck
        XCTAssertEqual(drops, 1, "the first landing opens the Trapdoor")
        XCTAssertEqual(e.run.trapdoorFired, [50])
        XCTAssertEqual(e.board.piles[0].cards.map(\.id), [50], "the pile's bottom card slipped out")

        bringToFront(e, 51)
        e.guess(0, .higher)   // 10♣ on 8♠ — correct; the SECOND carrier opens, dropping 50 back
        XCTAssertEqual(drops, 2)
        XCTAssertEqual(e.run.trapdoorFired, [50, 51])
        XCTAssertEqual(e.board.piles[0].cards.map(\.id), [51])

        // The bounce: 50 re-lands (pre-fix it would have dropped 51 and looped).
        bringToFront(e, 50)
        let deckBefore = e.deck.remaining()
        e.guess(0, .lower)    // 8♠ on 10♣ — correct; the re-landing is INERT
        XCTAssertEqual(drops, 2, "no second drop — the carrier already fired this deal")
        XCTAssertEqual(e.deck.remaining(), deckBefore - 1, "only the draw left the deck")
        XCTAssertEqual(e.board.piles[0].cards.map(\.id), [51, 50], "the landing itself is normal")
        XCTAssertTrue(logLines(e).contains { $0.contains("⚡") && $0.contains("skipped 1 (Trapdoor [sticker])") },
                      "the skip is recT'd (telemetry + logbook)")

        // And the other carrier's second landing is inert too. (Surgery stands
        // in for the bottom-drop a third Trapdoor would have caused pre-fix.)
        let bounced = e.board.piles[0].cards.removeFirst()   // 51, the pile's bottom
        e.deck.putNext(bounced)
        e.guess(0, .higher)   // 10♣ on 8♠ — correct; still inert
        XCTAssertEqual(drops, 2, "51 already fired as well")
        XCTAssertEqual(e.board.piles[0].cards.map(\.id), [50, 51])
    }

    func testTrapdoorSkippedFeedLine() {
        XCTAssertEqual(EventFeed.message(klass: "sticker", id: "trapdoor",
                                         label: "Trapdoor", values: ["skipped": 1]),
                       "already triggered this deal (Trapdoor)")
    }

    func testTrapdoorFiredSetRoundTripsTheMidDealSnapshot() {
        func build() -> GameEngine {
            IV.engine(tops: [spec(1, 5, "♠"), spec(2, 6, "♥"), spec(3, 7, "♦")],
                      deckOrder: [spec(50, 8, "♠", ["trapdoor"]), spec(51, 10, "♣", ["trapdoor"]),
                                  spec(52, 4, "♥")])
        }
        let e = build()
        e.guess(0, .higher)                 // 50 fires
        bringToFront(e, 51)
        e.guess(0, .higher)                 // 51 fires, 50 falls back into the deck
        XCTAssertEqual(e.run.trapdoorFired, [50, 51])

        let twin = build()
        XCTAssertTrue(twin.restoreSnapshot(e.snapshot()), "the mid-deal snapshot restores")
        XCTAssertEqual(twin.run.trapdoorFired, [50, 51],
                       "save/resume must NOT re-arm a fired Trapdoor (that would reopen the loop)")

        var drops = 0
        twin.on { if case .trapdoorDropped = $0 { drops += 1 } }
        bringToFront(twin, 50)
        twin.guess(0, .lower)               // the resumed re-landing stays inert
        XCTAssertEqual(drops, 0, "a resumed deal does not drop twice")
        XCTAssertEqual(twin.board.piles[0].cards.map(\.id), [51, 50])
    }

    func testTrapdoorLoopTerminatesTheDeal() {
        // The pre-fix shape: two Trapdoor carriers bounce each other's pile
        // bottom back into the deck forever, so the deck never drains. With
        // first-landing-only, each carrier drops exactly once and the deal
        // runs out of cards.
        let e = IV.engine(tops: [spec(1, 5, "♠"), spec(2, 6, "♥"), spec(3, 7, "♦")],
                          deckOrder: [spec(50, 8, "♠", ["trapdoor"]), spec(51, 10, "♣", ["trapdoor"]),
                                      spec(52, 4, "♥"), spec(53, 12, "♦"), spec(54, 3, "♣")])
        var guesses = 0
        while e.status == "playing", guesses < 40 {
            guard let top = e.board.top(0), let next = e.deck.peek(1).first else { break }
            let g: Guess = next.value > top.value ? .higher : (next.value < top.value ? .lower : .same)
            e.guess(0, g)
            guesses += 1
        }
        XCTAssertEqual(e.status, "won", "the deck drains — the bounce is capped at one drop per carrier")
        XCTAssertLessThanOrEqual(guesses, 10, "…and quickly (pre-fix this never terminated)")
    }

    // MARK: - 2. Long Odds: the durable purge

    func testLongOddsPurgedCardLeavesTheCampaignDeckForGood() {
        let c = CampaignState(store: MemoryStore())
        c.setDeck("pink"); c.setTier("regular"); c.setSeedOverride(7); c.reset()
        let deck = c.getRunDeck()
        // A fresh climb starts with a 13-card one-of-each-rank deck, so the
        // Same is forced: the drawn card is a real owned card with its rank
        // pinned to the victim's (the engine reads the spec; the campaign's
        // own copy is untouched).
        let plain = deck.filter { !$0.joker && !$0.blank }
        guard plain.count >= 4 else { return XCTFail("a fresh deck has cards") }
        let victim = plain[0]
        var drawn = plain[1]
        drawn.currentRank = victim.currentRank
        let t1 = plain[2], t2 = plain[3]

        let e = IV.engine(tops: [victim, t1, t2], deckOrder: [drawn],
                          samePower: "linkPurge")
        var res: SamePowerResult?
        e.on { if case .samePower(let r) = $0 { res = r } }
        e.guess(0, .same)     // the ranks match — a correct Same fires Long Odds
        guard let purged = res?.purgedCardId else { return XCTFail("Long Odds did not report its purge") }
        XCTAssertEqual(purged, victim.id, "the card the Same landed ON is the purge victim")

        // THE FIX'S PIN — the flow's durable half, exactly the call
        // DealController's .samePower branch now makes (app-target; this test
        // drives the same campaign API on the same engine result).
        let sizeBefore = c.deckSize()
        XCTAssertTrue(c.removeDeckCard(purged))
        XCTAssertEqual(c.deckSize(), sizeBefore - 1, "one card gone")
        XCTAssertFalse(c.getRunDeck().contains { $0.id == purged },
                       "the purged card does NOT come back next deal")
        // …and it survives save/restore.
        let c2 = CampaignState(store: MemoryStore())
        XCTAssertTrue(c2.restore(c.serialize()))
        XCTAssertFalse(c2.getRunDeck().contains { $0.id == purged }, "the purge is durable")
    }

    // MARK: - 3. The Network pair

    // v7.27: the pair counts OTHER piles only — the carrier's own pile never
    // counts toward its own total.
    func testNetworkBuryBuriesUnderEachOtherMatchingPile() {
        let e = IV.engine(tops: [spec(1, 5, "♠"), spec(2, 6, "♠"), spec(3, 6, "♥")],
                          deckOrder: [spec(50, 9, "♠", ["networkBury"]), spec(51, 2),
                                      spec(52, 3), spec(53, 4)])
        let deckBefore = e.deck.remaining()
        e.guess(0, .higher)   // 9♠ on 5♠ — correct
        XCTAssertEqual(e.board.piles[0].cards.count, 2, "the landing only — its OWN pile never counts")
        XCTAssertEqual(e.board.piles[1].cards.count, 2, "the other ♠-topped pile got its burial")
        XCTAssertEqual(e.board.piles[2].cards.count, 1, "the ♥ top does not match")
        XCTAssertEqual(e.deck.remaining(), deckBefore - 2, "the draw + 1 burial left the deck")
    }

    func testNetworkCoinsPaysPerOtherMatchingPile() {
        let e = IV.engine(tops: [spec(1, 5, "♠"), spec(2, 6, "♠"), spec(3, 6, "♥")],
                          deckOrder: [spec(50, 9, "♠", ["networkCoins"]), spec(51, 2)])
        e.guess(0, .higher)
        XCTAssertEqual(e.run.bonusCoins, 1, "+1 for the other ♠ top — its own pile never counts")
        XCTAssertTrue(logLines(e).contains { $0.contains("⚡") && $0.contains("+1 coins (Network Coins [sticker])") },
                      "the pay is recT'd")
    }

    func testNetworkPairFiresOnASameChargeSavedLanding() {
        // A saved landing IS a landing (the v6.57 rule) — the Network pair
        // rides the same maybeExpansionStickers path as Quick Bury/Bonus Coin.
        let e = IV.engine(tops: [spec(1, 9, "♠"), spec(2, 6, "♠"), spec(3, 6, "♥")],
                          deckOrder: [spec(50, 2, "♠", ["networkBury", "networkCoins"]),
                                      spec(51, 3), spec(52, 4), spec(53, 5)],
                          sameCharge: true)
        let deckBefore = e.deck.remaining()
        e.guess(0, .higher)   // 2♠ on 9♠ — WRONG, saved by the Same Shield: the card lands
        XCTAssertTrue(e.board.isActive(0), "the charge saved the pile")
        XCTAssertEqual(e.run.bonusCoins, 1, "Network Coins paid on the saved landing — the other ♠ top")
        XCTAssertEqual(e.board.piles[0].cards.count, 2, "Network Bury never buries under its own pile")
        XCTAssertEqual(e.board.piles[1].cards.count, 2, "…the other ♠ top got its burial")
        XCTAssertEqual(e.deck.remaining(), deckBefore - 2)
    }

    func testNetworkPairSkipsNonMatchingAndDeadPiles() {
        let e = IV.engine(tops: [spec(1, 5, "♠"), nil, spec(3, 6, "♥")],
                          deckOrder: [spec(50, 9, "♠", ["networkBury", "networkCoins"]), spec(51, 2)])
        e.guess(0, .higher)
        XCTAssertEqual(e.run.bonusCoins, 0, "no OTHER pile matches (pile 1 is dead) — nothing fires")
        XCTAssertEqual(e.board.piles[0].cards.count, 2, "the landing only")
        XCTAssertEqual(e.board.piles[2].cards.count, 1, "the ♥ top gets nothing")
    }
}
