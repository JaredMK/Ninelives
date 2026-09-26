import XCTest
@testable import GameCore

/// v7.22 — the item batch: WARD (curse-proofing), HEAVY un-retired (+2, ♦),
/// SCOUT un-retired (the plain peek), REVEALER + DIAMOND REVEAL (reveal-3),
/// DIAMOND WEIGHT, TWIN SPARK's X-peek, FLAT PURGE repriced, the event feed
/// naming the involved card, and the COPIER/SCRUB store services.
final class V722BatchTests: XCTestCase {
    private let data = GameData.shared

    private func spec(_ id: Int, _ rank: Int, _ suit: String = "♠",
                      _ stickers: [String] = []) -> CardSpec {
        IV.spec(id, rank, suit, stickers)
    }
    private func campaign(seed: UInt32 = 4242) -> CampaignState {
        let c = CampaignState(store: MemoryStore())
        c.setDeck("pink"); c.setTier("regular"); c.setSeedOverride(seed); c.reset()
        return c
    }

    // MARK: - 3. Ward

    func testWardProtectsOtherStickersFromConversion() {
        // The carrier kills its pile: with a Ward worn, NOTHING converts —
        // the Quick Bury survives, and (v7.25) so does the Ward itself.
        let e = IV.engine(tops: [IV.spec(1, 9), IV.spec(2, 6), IV.spec(3, 5)],
                          deckOrder: [spec(50, 10, "♥", ["stickerWard", "quickBury"]), spec(51, 2)])
        e.guess(0, .lower)   // wrong — pile dies
        let types = e.board.piles[0].cards.last!.stickers.map(\.type)
        XCTAssertTrue(types.contains("quickBury"), "the Ward's card keeps its other sticker")
        XCTAssertTrue(types.contains("stickerWard"), "the Ward is not cursable (v7.25)")
        XCTAssertEqual(e.board.piles[0].cards.last!.stickers.filter {
            data.stickerTypes.get($0.type)?.cursed == true }.count, 0, "no curse at all")
    }

    func testWardlessCardConvertsNormally() {
        let e = IV.engine(tops: [IV.spec(1, 9), IV.spec(2, 6), IV.spec(3, 5)],
                          deckOrder: [spec(50, 10, "♥", ["quickBury"]), spec(51, 2)])
        e.guess(0, .lower)
        XCTAssertFalse(e.board.piles[0].cards.last!.stickers.contains { $0.type == "quickBury" },
                       "no Ward → the killCurse sticker converts")
    }

    // MARK: - 4/6. Heavy + Scout un-retired

    func testHeavyIsBackAtPlusTwoDiamondsOnly() {
        let def = data.stickerTypes.get("heavy")!
        XCTAssertFalse(def.inactive)
        XCTAssertEqual(def.num("value", 0), 2)
        XCTAssertEqual(def.suits, ["♦"], "♦-only (the retired Massive's old cut)")
        XCTAssertTrue(data.stickerTypes.grantableBase().contains { $0.id == "heavy" },
                      "back in the acquisition pool")
        // …and it lands +2: a ♦ carrier with a ♦ twin on the board.
        let e = IV.engine(tops: [IV.spec(1, 9), IV.spec(2, 6, "♦"), IV.spec(3, 5)],
                          deckOrder: [spec(50, 7, "♦", ["heavy"]), spec(51, 2)])
        e.guess(0, .lower)   // 7 on 9: correct
        XCTAssertEqual(e.board.pileSize(0), 4, "1 base + 1 landed + 2 latched")
    }

    func testScoutIsThePlainPeekAgain() {
        let def = data.stickerTypes.get("revealNext")!
        XCTAssertFalse(def.inactive, "un-retired — Twin Spark's old job")
        XCTAssertEqual(def.description, "Peek the next card. Cursable")   // v7.32: cursable
        let e = IV.engine(tops: [IV.spec(1, 9), IV.spec(2, 6), IV.spec(3, 5)],
                          deckOrder: [spec(50, 10, "♠", ["revealNext"]), spec(51, 2)])
        e.guess(0, .higher)
        XCTAssertTrue(e.run.revealNextActive, "a Scout landing peeks the next card")
        XCTAssertEqual(e.peekedCards().map(\.id), [51])
    }

    // MARK: - 5. Revealer (reveal-3)

    func testRevealerRevealsThreeOneGenuinelyNext() {
        let e = IV.engine(tops: [IV.spec(1, 9), IV.spec(2, 6), IV.spec(3, 5)],
                          deckOrder: [spec(50, 10, "♥", ["revealer"]), spec(51, 3), spec(52, 4),
                                      spec(53, 5), spec(54, 6), spec(55, 7)])
        e.guess(0, .higher)
        let shown = e.revealedDeckCards()
        XCTAssertEqual(shown.count, 3, "three cards revealed")
        XCTAssertTrue(shown.contains { $0.id == 51 }, "one is GENUINELY the next card")
        XCTAssertEqual(Set(shown.map(\.id)).count, 3, "…all distinct")
        // The next draw spends the reveal (the peek's rule).
        e.guess(0, .higher)
        XCTAssertTrue(e.revealedDeckCards().isEmpty, "the draw spends the reveal")
    }

    func testRevealerShufflesTheRealCardsSlot() {
        // Over seeds, the real next card's position in the revealed row varies.
        var slots = Set<Int>()
        for s: UInt32 in 1...40 {
            let e = IV.engine(tops: [IV.spec(1, 9), IV.spec(2, 6), IV.spec(3, 5)],
                              deckOrder: [spec(50, 10, "♥", ["revealer"]), spec(51, 3), spec(52, 4),
                                          spec(53, 5), spec(54, 6), spec(55, 7)],
                              seed: s * 1000)
            e.guess(0, .higher)
            if let at = e.revealedDeckCards().firstIndex(where: { $0.id == 51 }) { slots.insert(at) }
        }
        XCTAssertGreaterThan(slots.count, 1, "the real card's position is randomized (got \(slots))")
    }

    // MARK: - 7/8. Diamond Weight + Diamond Reveal

    func testDiamondWeightCountsDouble() {
        let e = IV.engine(tops: [IV.spec(1, 9), IV.spec(2, 6), IV.spec(3, 5)],
                          deckOrder: [spec(50, 7, "♦"), spec(51, 8, "♥")],
                          pillars: ["diamondDoubleSize", nil, nil])
        e.guess(0, .lower)   // ♦ lands in the column
        XCTAssertEqual(e.board.pileSize(0), 3, "1 base + the ♦ counting as 2")
        e.guess(0, .higher)  // a ♥ lands: no bonus
        XCTAssertEqual(e.board.pileSize(0), 4, "a non-♦ lands plain")
    }

    func testDiamondRevealArmsTheReveal() {
        let e = IV.engine(tops: [IV.spec(1, 9), IV.spec(2, 6), IV.spec(3, 5)],
                          deckOrder: [spec(50, 7, "♦"), spec(51, 3), spec(52, 4), spec(53, 5), spec(54, 6)],
                          pillars: ["diamondReveal", nil, nil])
        e.guess(0, .lower)
        let shown = e.revealedDeckCards()
        XCTAssertEqual(shown.count, 3, "the pillar reveals three")
        XCTAssertTrue(shown.contains { $0.id == 51 }, "one is genuinely next")
    }

    // MARK: - 9. Twin Spark's X-peek

    func testTwinSparkPeeksPerRankMatch() {
        // Carrier 7♥; two OTHER piles show a 7 → peek 2.
        let e = IV.engine(tops: [IV.spec(1, 9), IV.spec(2, 7, "♦"), IV.spec(3, 7, "♣"), IV.spec(4, 5)],
                          deckOrder: [spec(50, 7, "♥", ["twinSpark"]), spec(51, 2), spec(52, 3), spec(53, 4)])
        e.guess(0, .lower)
        XCTAssertEqual(e.run.peekNextCount, 2, "X = the piles with a rank match")
        XCTAssertEqual(e.peekedCards().map(\.id), [51], "v7.29: ONE card at a time — the next")
        e.guess(0, .lower)    // 2 on 7: correct; spends one peek
        XCTAssertEqual(e.run.peekNextCount, 1, "each draw spends one peek")
        XCTAssertEqual(e.peekedCards().map(\.id), [52], "…and the remaining peek shows the NEW next card")
        e.guess(0, .higher)   // 3 on 2: correct; the last peek is spent
        XCTAssertEqual(e.run.peekNextCount, 0)
        XCTAssertEqual(e.peekedCards().map(\.id), [])
    }

    func testTwinSparkNoMatchNoPeek() {
        let e = IV.engine(tops: [IV.spec(1, 9), IV.spec(2, 6), IV.spec(3, 5)],
                          deckOrder: [spec(50, 7, "♥", ["twinSpark"]), spec(51, 2)])
        e.guess(0, .lower)
        XCTAssertEqual(e.run.peekNextCount, 0, "no rank twin → no peek")
    }

    // MARK: - 10. Flat Purge repriced

    func testFlatPurgeHalvesRoundingUpWithNoFloor() {
        let def = data.pillarTypes.get("purgeFlatFive")!
        XCTAssertEqual(def.num("fraction", 0), 0.5)
        XCTAssertNil(def.raw["value"], "the old value-floor knob is gone")
        XCTAssertFalse(def.description.contains("minimum"), "the text never mentions a floor or rounding")
    }

    // MARK: - 18. The feed names the card

    func testFeedNamesTheInvolvedCard() {
        XCTAssertEqual(EventFeed.message(klass: "samePower", id: "linkPurge", label: "Long Odds",
                                         values: ["purged": 1], detail: "7♥"),
                       "7♥ → purged (Long Odds)")
        XCTAssertEqual(EventFeed.message(klass: "pillar", id: "flypaper", label: "Flypaper",
                                         values: ["applied": 1], detail: "K♠"),
                       "sticker on K♠ (Flypaper)")
        XCTAssertEqual(EventFeed.message(klass: "sticker", id: "quickBury", label: "Quick Bury",
                                         values: ["converted": 1], detail: "9♦"),
                       "9♦ → Quick Bury became a curse")
        // No detail, no actor → the generic line (v7.29 grammar: action, then item).
        XCTAssertEqual(EventFeed.message(klass: "samePower", id: "linkPurge", label: "Long Odds",
                                         values: ["purged": 1]),
                       "card purged (Long Odds)")
    }

    // MARK: - 1/2. Copier + Scrub

    func testCopierDuplicatesThePickedCard() {
        let c = campaign()
        let deckBefore = c.getRunDeck().count
        let src = c.getRunDeck().first { !$0.joker && !$0.blank }!
        // Sticker the source first — the copy carries them.
        let copyId = c.copyDeckCard(src.id)
        XCTAssertNotNil(copyId)
        XCTAssertEqual(c.getRunDeck().count, deckBefore + 1, "the copy JOINS the deck")
        let copy = c.getRunDeck().first { $0.id == copyId! }!
        XCTAssertEqual(copy.currentRank, src.currentRank)
        XCTAssertEqual(copy.suit, src.suit)
        XCTAssertNotEqual(copy.id, src.id, "a fresh identity")
    }

    func testScrubStripsStickersAndCurses() {
        let c = campaign()
        let src = c.getRunDeck().first { !$0.joker && !$0.blank }!
        // A sticker AND a curse on the card (both ride the same list; the
        // curse goes on directly — curses only ever arrive by conversion).
        if let i = c.baseDeck.firstIndex(where: { $0.id == src.id }) {
            c.baseDeck[i].stickers.append(StickerRecord(type: "quickBury"))
            c.baseDeck[i].stickers.append(StickerRecord(type: "leech"))
        }
        XCTAssertEqual(c.getRunDeck().first { $0.id == src.id }!.stickers.count, 2)
        XCTAssertTrue(c.scrubDeckCard(src.id))
        XCTAssertTrue(c.getRunDeck().first { $0.id == src.id }!.stickers.isEmpty,
                      "stickers AND curses gone")
        XCTAssertFalse(c.scrubDeckCard(src.id), "a bare card refuses (the buy can't charge for nothing)")
    }

    func testServicesRollAndSellOncePerShelf() {
        // The service class must actually REACH shelves (weight 12) and never
        // repeat within one.
        var seen = 0
        for seed: UInt32 in 1...25 {
            let c = campaign(seed: seed)
            _ = c.openStore()
            let services = (c.getStoreOffer()?.slots ?? []).compactMap { $0 }.filter { $0.kind == "service" }
            XCTAssertEqual(Set(services.map(\.id)).count, services.count,
                           "seed \(seed): never twice on one shelf")
            seen += services.count
        }
        XCTAssertGreaterThan(seen, 0, "the service class rolls onto shelves")
        // Buy path: picker confirm charges and applies.
        let c = campaign()
        _ = c.addCoins(500)
        _ = c.openStore()
        c.storeOffer = StoreOffer(slots: [StoreSlot(kind: "service", id: "copier")], rerollCost: 0)
        testCopierPurchaseApplies(c)
    }

    private func testCopierPurchaseApplies(_ c: CampaignState) {
        let before = c.getRunDeck().count
        let coins = c.getCoins()
        let plain = c.getRunDeck().filter { !$0.joker && !$0.blank }
        let src = plain[0], victim = plain[1]
        // v7.25: the copy REPLACES a chosen card — the second picker's pick.
        XCTAssertTrue(c.buyService(slot: 0, cardId: src.id, replacing: victim.id))
        XCTAssertEqual(c.getRunDeck().count, before, "a copy in, the replaced card out")
        XCTAssertLessThan(c.getCoins(), coins, "the confirm charged the purse")
        XCTAssertNil(c.getStoreOffer()?.slots[safe: 0] ?? nil, "the slot depleted")
        XCTAssertFalse(c.buyService(slot: 0, cardId: src.id, replacing: plain[2].id), "a spent slot refuses")
    }
}
