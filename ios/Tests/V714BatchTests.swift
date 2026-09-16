import XCTest
@testable import GameCore

/// v7.14 — the Odds Assist information leak (1), the Purge ladder economy
/// (2–4), Crowd Favorite (5) and the Higher/Lower Block curses (6).
final class V714BatchTests: XCTestCase {
    private let data = GameData.shared

    private func spec(_ id: Int, _ rank: Int, _ suit: String = "♠",
                      _ stickers: [String] = []) -> CardSpec {
        IV.spec(id, rank, suit, stickers)
    }
    private func keys(_ recs: [(pile: Int, call: Guess)]) -> Set<String> {
        Set(recs.map { "\($0.pile):\($0.call.rawValue)" })
    }

    // MARK: - 1. The assist reasons from the histogram's census, never the true pile

    /// A SUBSET deal: the draw pile is 9,3 but the run deck also holds five
    /// 2s that were left out of this deal. The histogram shows every unseen
    /// card (9,3 + the 2s); the assist must advise from exactly that.
    func testAssistInputsMatchTheHistogramOnASubsetDeal() {
        let e = IV.engine(tops: [spec(1, 5), spec(2, 6), spec(3, 6)],
                          deckOrder: [spec(50, 9), spec(51, 3)])
        let dealt = e.deck.peekAll() + e.board.piles.flatMap(\.cards)
        let leftOut = (60..<65).map { DeckManager.toCard(spec($0, 2), data: data) }
        e.fullDeckProvider = { dealt + leftOut }   // the campaign's full-deck hook
        // The engine's TRUE pile is hidden information on a subset deal…
        XCTAssertEqual(e.deck.remainingCounts(), [9: 1, 3: 1])
        // …the histogram's census folds the left-out cards in — and that is
        // the ONE distribution the assist consumes.
        let histogram: [Int: Int] = [9: 1, 3: 1, 2: 5]
        XCTAssertEqual(e.visibleRankCounts(), histogram, "the census the band draws")
        // Off the true pile every call would tie at 1/2 (six glows); off the
        // visible census LOWER is 6/7 on every pile and nothing else contends.
        XCTAssertEqual(keys(e.assistRecommendations()), ["0:lower", "1:lower", "2:lower"],
                       "the assist advised from the player-visible census")
        // Playing a card keeps the two in lockstep: the 9 lands on the 5
        // (higher, correct) — the histogram loses the 9, so does the assist.
        e.guess(0, .higher)
        XCTAssertEqual(e.visibleRankCounts(), [3: 1, 2: 5])
        XCTAssertEqual(Set(e.assistRecommendations().map(\.call)), [.lower], "only lower survives a 3-and-2s census")
        // And without a full-deck hook (Zen, bare tests) the census IS the pile.
        e.fullDeckProvider = nil
        XCTAssertEqual(e.visibleRankCounts(), e.deck.remainingCounts())
    }

    func testVisibleCensusMirrorsTheHistogramsFold() {
        // The histogram's own rule, applied independently: full-deck ranks
        // (★ → 0, Blanks skipped) minus every card this deal holds.
        let e = IV.engine(tops: [spec(1, 5), IV.spec(2, 0, joker: true), spec(3, 6)],
                          deckOrder: [spec(50, 9), spec(51, 3)])
        let dealt = e.deck.peekAll() + e.board.piles.flatMap(\.cards)
        let leftOut = [DeckManager.toCard(spec(60, 12), data: data),
                       DeckManager.toCard(.joker(id: 61), data: data),
                       DeckManager.toCard(spec(62, 12), data: data)]
        e.fullDeckProvider = { dealt + leftOut }
        var expected = e.deck.remainingCounts()
        for c in leftOut { expected[c.joker ? 0 : c.value, default: 0] += 1 }
        XCTAssertEqual(e.visibleRankCounts(), expected)
        XCTAssertEqual(e.visibleRankCounts()[0], 1, "a left-out ★ counts under 0, the board's ★ does not")
        XCTAssertEqual(e.visibleSuitCounts()["♠"], (e.deck.remainingSuitCounts()["♠"] ?? 0) + 2,
                       "the suit tallies fold the same way (★ suitless)")
    }

    // MARK: - 2–4. The Purge ladder

    private func climb() -> CampaignState {
        let c = CampaignState(store: MemoryStore())
        c.setDeck("pink"); c.setTier("regular"); c.setSeedOverride(7); c.reset()
        _ = c.addCoins(500)
        return c
    }

    func testTheNakedLadderClimbsByTwoPerPurge() {
        let c = climb()
        let cfg = data.items.store.removal
        XCTAssertEqual(cfg.priceStep, 2, "v7.14: +2 per purchase")
        let p0 = Int(c.removalPrice())
        XCTAssertTrue(c.buyRemoval(c.getRunDeck()[0].id))
        XCTAssertEqual(Int(c.removalPrice()), p0 + 2)
        XCTAssertTrue(c.buyRemoval(c.getRunDeck()[0].id))
        XCTAssertEqual(Int(c.removalPrice()), p0 + 4)
    }

    func testBulkRateMakesTheStepPlusOne() {
        let c = climb()
        let def = data.pillarTypes.get("bulkRate")!
        XCTAssertEqual(def.value, 1, "the cut is 1 → 2 − 1 = +1 a purge")
        XCTAssertTrue(def.description.hasPrefix("The store's Purge price climbs +1 per Purge instead of +2"))
        c.pillarInventory["bulkRate", default: 0] += 1
        c.setColumnPillar(col: 0, typeId: "bulkRate")
        let p0 = Int(c.removalPrice())
        XCTAssertTrue(c.buyRemoval(c.getRunDeck()[0].id))
        XCTAssertEqual(Int(c.removalPrice()), p0 + 1, "with Bulk Rate the ladder climbs +1")
        XCTAssertTrue(c.buyRemoval(c.getRunDeck()[0].id))
        XCTAssertEqual(Int(c.removalPrice()), p0 + 2)
        // Unequipped, the two rungs already bought price at the full step.
        c.setColumnPillar(col: 0, typeId: nil)
        XCTAssertEqual(Int(c.removalPrice()), p0 + 4, "derived live: the +2 ladder returns")
    }

    func testBulkRatePaysTheCurrentPurgePriceLikeFlatPurge() {
        XCTAssertEqual(data.pillarTypes.get("bulkRate")?.raw["payoutPurge"]?.asString, "price")
        XCTAssertEqual(data.pillarTypes.get("purgeFlatFive")?.raw["payoutPurge"]?.asString, "price")
        let tops = [spec(1, 5, "♠"), spec(2, 6, "♥"), spec(3, 7, "♦")]
        for pid in ["bulkRate", "purgeFlatFive"] {
            let e = IV.engine(tops: tops, deckOrder: [spec(50, 9)],
                              pillars: [pid, nil, nil], purgePrice: 9, purgesBought: 4)
            let line = e.computePillarPayout().lines.first { $0.col == 0 }
            XCTAssertEqual(line?.amount, 9, "\(pid): X = the store's current Purge price, not the count bought")
        }
        // The live preview names the same number.
        let c = climb()
        c.removalsBought = 2
        let price = Int(c.removalPrice())
        XCTAssertEqual(c.pillarLivePreview(data.pillarTypes.get("bulkRate")!),
                       "(+\(price) coin\(price == 1 ? "" : "s") at deal end)")
    }

    // MARK: - 5. Crowd Favorite

    func testCrowdFavoritePaysThree() {
        let def = data.pillarTypes.get("crowdFavorite")!
        XCTAssertEqual(def.value, 3)
        XCTAssertTrue(def.description.hasSuffix("→ +3 coins"), def.description)
    }

    // MARK: - 6. Higher Block / Lower Block

    /// Pile 1's top carries the curse; the draw is a 9 over a 5.
    private func cursedTop(_ stickers: [String]) -> GameEngine {
        IV.engine(tops: [spec(1, 5, "♠", stickers), spec(2, 6, "♥"), spec(3, 7, "♦")],
                  deckOrder: [spec(50, 9), spec(51, 3), spec(52, 5)])
    }

    func testEachBlockRefusesOnlyItsOwnCall() {
        for (curse, call, others) in [("blockHigher", Guess.higher, [Guess.lower, .same]),
                                      ("blockLower", .lower, [.higher, .same]),
                                      ("mute", .same, [.higher, .lower])] {
            let e = cursedTop([curse])
            XCTAssertEqual(e.blockedCalls(0), [call], "\(curse) blocks exactly \(call)")
            XCTAssertEqual(e.blockedCalls(1), [], "\(curse): the other piles are untouched")
            let before = e.deck.remaining()
            e.guess(0, call)
            XCTAssertEqual(e.deck.remaining(), before, "\(curse): the blocked call is refused — no draw consumed")
            XCTAssertEqual(e.board.top(0)?.id, 1, "\(curse): nothing landed")
            // The assist never glows a refused call on that pile.
            XCTAssertFalse(e.assistRecommendations().contains { $0.pile == 0 && $0.call == call }, "\(curse)")
            // Every other call still goes through.
            for other in others {
                let f = cursedTop([curse])
                f.guess(0, other)
                XCTAssertEqual(f.deck.remaining(), 2, "\(curse): \(other) was taken")
            }
        }
    }

    func testTwoBlocksLeaveExactlyOneCall() {
        let e = cursedTop(["mute", "blockHigher"])
        XCTAssertEqual(e.blockedCalls(0), [.same, .higher])
        e.guess(0, .higher); e.guess(0, .same)
        XCTAssertEqual(e.deck.remaining(), 3, "both refused")
        e.guess(0, .lower)   // 9 on 5 called lower: taken (wrong, the pile dies — but it was CALLABLE)
        XCTAssertEqual(e.deck.remaining(), 2, "the one remaining call goes through")
    }

    func testAThirdCallBlockIsPreventedAtEveryApplicationPath() {
        let two = DeckManager.toCard(spec(7, 7, "♠", ["mute", "blockHigher"]), data: data)
        let one = DeckManager.toCard(spec(8, 8, "♠", ["mute"]), data: data)
        // The global gate refuses the third (both overloads).
        XCTAssertFalse(CardRules.stickerEligible(two, "blockLower"), "two blocks: no third")
        XCTAssertFalse(CardRules.stickerEligible(spec(7, 7, "♠", ["mute", "blockHigher"]), "blockLower"))
        XCTAssertTrue(CardRules.stickerEligible(two, "leech"), "…other curses still stick")
        XCTAssertTrue(CardRules.stickerEligible(one, "blockHigher"), "one block: a second is fine")
        XCTAssertTrue(CardRules.stickerEligible(spec(8, 8, "♠", ["mute"]), "blockLower"))
        // So no curse roll can hand out a third: the Devil's Deal pool and
        // the conversion pathway both filter through the gate.
        let e = cursedTop(["mute", "blockHigher"])
        let top = e.board.top(0)!
        XCTAssertFalse(e.cursedStickerPoolFor(top).contains { $0.id == "blockLower" })
        XCTAssertTrue(e.cursedStickerPoolFor(top).contains { $0.id == "leech" })
        for _ in 0..<200 {
            if let pick = e.rollStickerPathCurse(for: top) {
                XCTAssertNotEqual(pick.id, "blockLower", "the conversion pathway never rolls a third block")
            }
        }
        // The campaign's apply path (mysteries, duplicates) rides the same gate.
        let c = climb()
        let id = c.getRunDeck().first { !$0.joker && !$0.blank }!.id
        XCTAssertTrue(c.applyStickerDirect(id, "mute"))
        XCTAssertTrue(c.applyStickerDirect(id, "blockHigher"))
        XCTAssertFalse(c.applyStickerDirect(id, "blockLower"), "the campaign refuses the third block")
    }

    func testAHandBuiltThirdBlockIsIgnoredSoThePileStaysCallable() {
        // IV.spec bypasses the gate — the engine caps the blocks in sticker
        // order: the third never takes hold, LOWER stays callable.
        let e = cursedTop(["mute", "blockHigher", "blockLower"])
        XCTAssertEqual(e.blockedCalls(0), [.same, .higher], "the third (Lower Block) is ignored")
        e.guess(0, .lower)
        XCTAssertEqual(e.deck.remaining(), 2, "the pile was never uncallable")
        XCTAssertEqual(CardRules.callBlocks(on: e.board.piles[0].cards[0]), [.same, .higher])
    }

    func testTheBlocksRollLikeEveryOtherCurse() {
        // v7.15: the flat pool — every curse weighs 1; the Blocks carry no
        // pathway exclusion, so every pathway can hand them out.
        for id in ["blockHigher", "blockLower"] {
            let def = data.stickerTypes.get(id)!
            XCTAssertTrue(def.cursed); XCTAssertEqual(def.curseWeight, 1, "\(id): the flat weight")
            XCTAssertTrue(def.curseExclude.isEmpty, "\(id): no pathway exclusion")
            XCTAssertTrue(data.stickerTypes.cursePool(path: "sticker").contains { $0.id == id })
            XCTAssertTrue(data.stickerTypes.cursePool(path: "mystery").contains { $0.id == id })
            XCTAssertTrue(def.description.hasPrefix("Cursed. Cannot call"), def.description)   // v7.27 wording
        }
        XCTAssertEqual(data.stickerTypes.get("mute")?.curseWeight, 1, "Mute weighs the same")
    }
}
