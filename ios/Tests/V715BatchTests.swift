import XCTest
@testable import GameCore

/// v7.15 — the flat curse pool (1), Guard rare (2), the item behavior
/// changes (3–8) and the mystery-reveal debug toggle (10).
final class V715BatchTests: XCTestCase {
    private let data = GameData.shared

    private func spec(_ id: Int, _ rank: Int, _ suit: String = "♠",
                      _ stickers: [String] = []) -> CardSpec {
        IV.spec(id, rank, suit, stickers)
    }

    // MARK: - 1. Every curse weighs the same; the exclusion pathways stand

    func testEveryCurseCarriesTheSameWeightAndTheExclusionsStand() {
        let curses = data.stickerTypes.all().filter(\.cursed)
        XCTAssertEqual(curses.count, 17)   // v7.32: the Reaper and the Thief
        XCTAssertTrue(curses.allSatisfy { $0.curseWeight == 1 }, "flat: \(curses.map { "\($0.id)=\($0.curseWeight)" })")
        // curseExclude pathways are untouched (v7.23: "blessing" joins
        // Saboteur's — the Joker's blessing bundle's curse leg).
        XCTAssertEqual(Set(data.stickerTypes.get("saboteur")?.curseExclude ?? []),
                       ["purge", "duplicate", "sticker", "blessing"])
        XCTAssertTrue(data.stickerTypes.get("flatline")?.curseExclude.contains("duplicate") == true)
        XCTAssertTrue(data.stickerTypes.get("leech")?.curseExclude.isEmpty == true)
        // A uniform roll: the "sticker" pathway (everything but Saboteur and,
        // v7.32, the Reaper) hands each of its 15 curses one equal slice of [0,1).
        let pool = data.stickerTypes.cursePool(path: "sticker")
        XCTAssertEqual(pool.count, 15)
        for (i, def) in pool.enumerated() {
            let pick = data.stickerTypes.rollCurse(path: "sticker", roll: (Double(i) + 0.5) / Double(pool.count))
            XCTAssertEqual(pick?.id, def.id, "slice \(i) belongs to \(def.id)")
        }
    }

    // MARK: - 2. Guard

    func testGuardIsRare() {
        XCTAssertEqual(data.stickerTypes.get("suitImmunity")?.tier, "rare")
        XCTAssertEqual(data.stickerTypes.get("suitImmunity")?.label, "Guard")
    }

    // MARK: - 3. Pauper's Heart tells (and peeks flat broke); no shield

    func testPaupersHeartTellsWhileBrokeAndPeeksFlatBroke() {
        let tops = [spec(1, 5, "♠"), spec(2, 6, "♥"), spec(3, 6, "♣")]
        let draws = [spec(50, 7, "♥"), spec(51, 3, "♦")]
        XCTAssertEqual(data.pillarTypes.get("pauperHeart")?.effect, "pauperHeartTell")
        // v7.33: the ceiling is read from the data file (it moved 10 → 5).
        let ceiling = data.pillarTypes.get("pauperHeart")!.int("purseBelow", 0)
        let broke = IV.engine(tops: tops, deckOrder: draws, pillars: ["pauperHeart", nil, nil], purse: ceiling - 1)
        broke.guess(0, .higher)   // 7 on 5: correct
        XCTAssertTrue(broke.run.tellPiles.contains(0), "under the ceiling — a tell arms on the landing pile")
        XCTAssertEqual(broke.pileHint(0), .lower, "the tell names the next draw (3 on 7)")
        XCTAssertFalse(broke.run.revealNextActive, "not flat broke — no peek")
        let flat = IV.engine(tops: tops, deckOrder: draws, pillars: ["pauperHeart", nil, nil], purse: 0)
        flat.guess(0, .higher)
        XCTAssertTrue(flat.run.tellPiles.contains(0), "flat broke — the tell still arms")
        XCTAssertTrue(flat.run.revealNextActive, "…and the next card peeks")
        let rich = IV.engine(tops: tops, deckOrder: draws, pillars: ["pauperHeart", nil, nil], purse: ceiling)
        rich.guess(0, .higher)
        XCTAssertFalse(rich.run.tellPiles.contains(0), "at the ceiling the pillar sleeps")
        // No longer a shield: a WRONG ♥ landing dies while broke.
        let wrong = IV.engine(tops: tops, deckOrder: draws, pillars: ["pauperHeart", nil, nil], purse: ceiling - 1)
        wrong.guess(0, .lower)
        XCTAssertFalse(wrong.board.isActive(0), "v7.15: the landing shield is gone")
    }

    // MARK: - 4. Rank Gap buries instead of saving

    func testRankGapBuriesOnAGapAndSavesNothing() {
        XCTAssertEqual(data.pillarTypes.get("rankGapSafe")?.effect, "rankGapBury")
        XCTAssertEqual(data.pillarTypes.get("rankGapSafe")?.kind, "live")
        let tops = [spec(1, 9, "♠"), spec(2, 10, "♥"), spec(3, 11, "♣")]
        // 6 lands on the 9 (lower, correct); no 7 anywhere → bury 1.
        let gap = IV.engine(tops: tops, deckOrder: [spec(50, 6, "♦"), spec(60, 5, "♥"), spec(61, 8, "♥")],
                            pillars: ["rankGapSafe", nil, nil])
        gap.guess(0, .lower)
        XCTAssertEqual(gap.board.piles[0].cards.count, 3, "the landing plus 1 buried")
        XCTAssertEqual(gap.deck.remaining(), 1, "the buried card came off the deck's bottom")
        // Both neighbours held → nothing.
        let none = IV.engine(tops: tops, deckOrder: [spec(50, 6, "♦"), spec(60, 5, "♥"), spec(61, 7, "♥")],
                             pillars: ["rankGapSafe", nil, nil])
        none.guess(0, .lower)
        XCTAssertEqual(none.board.piles[0].cards.count, 2, "5s and 7s held — no bury")
        // The gap no longer saves a wrong call.
        let wrong = IV.engine(tops: tops, deckOrder: [spec(50, 6, "♦"), spec(60, 5, "♥"), spec(61, 8, "♥")],
                              pillars: ["rankGapSafe", nil, nil])
        wrong.guess(0, .higher)   // 6 on 9 called higher: wrong
        XCTAssertFalse(wrong.board.isActive(0), "v7.15: the landing shield is gone")
    }

    // MARK: - 5. Solo Shield

    func testSoloShieldProtectsOnlyRanksHeldOnce() {
        let def = data.pillarTypes.get("rankShield")!
        XCTAssertEqual(def.label, "Solo Shield")
        XCTAssertTrue(def.description.hasPrefix("If your full deck holds only 1 card of a rank →"), def.description)
        XCTAssertFalse(def.description.contains("{rank}"), "no template: the read is per landing")
        let tops = [spec(1, 5, "♠"), spec(2, 6, "♥"), spec(3, 7, "♣")]
        let solo = IV.engine(tops: tops, deckOrder: [spec(50, 9, "♥"), spec(51, 3, "♦"), spec(52, 3, "♣")],
                             pillars: ["rankShield", nil, nil])
        XCTAssertNil(solo.run.shopRolls["rankShield"], "no deal-start pick")
        solo.guess(0, .lower)     // the only 9, called wrong
        XCTAssertTrue(solo.board.isActive(0), "a rank held once is safe")
        let twin = IV.engine(tops: tops, deckOrder: [spec(50, 9, "♥"), spec(51, 9, "♦"), spec(52, 3, "♣")],
                             pillars: ["rankShield", nil, nil])
        twin.guess(0, .lower)
        XCTAssertFalse(twin.board.isActive(0), "a rank held twice is not")
        // The most-held rank — the OLD trigger — is exactly what it no longer shields.
        let dense = IV.engine(tops: tops, deckOrder: [spec(50, 9, "♥"), spec(51, 9, "♦"), spec(52, 9, "♣")],
                              pillars: ["rankShield", nil, nil])
        dense.guess(0, .lower)
        XCTAssertFalse(dense.board.isActive(0), "density is the inverse of the new read")
    }

    // MARK: - 6. Royal Sanctuary tells; no shield

    func testRoyalSanctuaryTellsWithoutTwosAndSavesNothing() {
        XCTAssertEqual(data.pillarTypes.get("royalSanctuary")?.effect, "royalTellNoTwos")
        let tops = [spec(1, 5, "♠"), spec(2, 6, "♥"), spec(3, 6, "♣")]
        let e = IV.engine(tops: tops, deckOrder: [spec(50, 11, "♥"), spec(51, 3, "♦")],
                          pillars: ["royalSanctuary", nil, nil])
        e.guess(0, .higher)       // J on 5: correct
        XCTAssertTrue(e.run.tellPiles.contains(0), "no 2s — the royal landing tells")
        let twos = IV.engine(tops: [spec(1, 5, "♠"), spec(2, 6, "♥"), spec(3, 2, "♣")],
                             deckOrder: [spec(50, 11, "♥"), spec(51, 3, "♦")],
                             pillars: ["royalSanctuary", nil, nil])
        twos.guess(0, .higher)
        XCTAssertFalse(twos.run.tellPiles.contains(0), "a 2 anywhere in the full deck closes it")
        let commoner = IV.engine(tops: tops, deckOrder: [spec(50, 9, "♥"), spec(51, 3, "♦")],
                                 pillars: ["royalSanctuary", nil, nil])
        commoner.guess(0, .higher)
        XCTAssertFalse(commoner.run.tellPiles.contains(0), "a 9 is no royal")
        let wrong = IV.engine(tops: tops, deckOrder: [spec(50, 11, "♥"), spec(51, 3, "♦")],
                              pillars: ["royalSanctuary", nil, nil])
        wrong.guess(0, .lower)    // J on 5 called lower: wrong
        XCTAssertFalse(wrong.board.isActive(0), "v7.15: royals are no longer safe")
    }

    // MARK: - 7. Scarce Suit buries; ties and the plaque set stay

    func testScarceSuitBuriesForTheScarceSuitAndKeepsItsTies() {
        XCTAssertEqual(data.pillarTypes.get("suitShield")?.effect, "suitScarceBury")
        // Full deck ♠2 ♥1 ♦2 ♣1 → ♥ and ♣ tie for fewest (the plaque set).
        let e = IV.engine(tops: [spec(1, 9, "♠"), spec(2, 6, "♠"), spec(3, 7, "♥")],
                          deckOrder: [spec(50, 2, "♣"), spec(51, 9, "♦"), spec(52, 9, "♦")],
                          pillars: ["suitShield", nil, nil])
        XCTAssertEqual(Set((e.run.dailySuits?[0] ?? "").map(String.init)), ["♥", "♣"], "ties → every tied suit")
        e.guess(0, .lower)        // 2♣ on 9♠: correct → the scarce ♣ buries 1
        XCTAssertEqual(e.board.piles[0].cards.count, 3)
        XCTAssertEqual(EventFeed.message(klass: "pillar", id: "suitShield", label: "Scarce Suit", values: ["buried": 1]),
                       "buried 1 (Scarce Suit)")
        // No longer a shield: a wrong scarce-suit landing dies.
        let wrong = IV.engine(tops: [spec(1, 9, "♠"), spec(2, 6, "♠"), spec(3, 7, "♥")],
                              deckOrder: [spec(50, 2, "♣"), spec(51, 9, "♦"), spec(52, 9, "♦")],
                              pillars: ["suitShield", nil, nil])
        wrong.guess(0, .higher)
        XCTAssertFalse(wrong.board.isActive(0), "v7.15: the landing shield is gone")
    }

    // MARK: - 8. Rank Flood floods THIS column only

    func testRankFloodFloodsOnlyTheHubsColumn() {
        XCTAssertTrue(data.samePowerTypes.get("rankFlood")?.description.hasPrefix("Set this column's top cards") == true)
        // cols [2, 1]: piles 0 and 1 share a column; pile 2 sits alone.
        let e = IV.engine(tops: [spec(1, 9, "♠"), spec(2, 6, "♦"), spec(3, 7, "♥")],
                          deckOrder: [spec(50, 9, "♣"), spec(51, 3)], cols: [2, 1], samePower: "rankFlood")
        var fired: SamePowerResult?
        e.on { if case .samePower(let r) = $0 { fired = r } }
        e.guess(0, .same)         // 9♣ on 9♠: a correct Same fires the power
        XCTAssertEqual(e.board.top(1)?.value, 9, "the column-mate took the rank")
        XCTAssertEqual(e.board.top(2)?.value, 7, "the other column is untouched")
        XCTAssertEqual(Set(fired?.rankApplied.map(\.cardId) ?? []), [50, 2], "the hub top and its column-mate report")
        // Joker rule unchanged: a Joker Same ranks the column by the ranked card.
        let j = IV.engine(tops: [spec(1, 9, "♠"), spec(2, 6, "♦"), spec(3, 7, "♥")],
                          deckOrder: [IV.spec(50, 0, joker: true), spec(51, 3)], cols: [2, 1], samePower: "rankFlood")
        j.guess(0, .same)
        XCTAssertEqual(j.board.top(1)?.value, 9, "the ★ on the 9 ranks the column-mate by the 9")
        XCTAssertEqual(j.board.top(2)?.value, 7)
    }

    // MARK: - 10. Mystery reveal (debug)

    private func climb(seed: UInt32, reveal: Bool) -> CampaignState {
        let c = CampaignState(store: MemoryStore())
        c.setDeck("pink"); c.setTier("regular"); c.setSeedOverride(seed); c.reset()
        c.setDebugMysteryReveal(reveal)
        return c
    }
    private func mysteries(_ c: CampaignState) -> [MapNode] {
        (c.runMap?.nodes ?? []).filter { $0.type == "mystery" }
    }

    func testMysteryRevealIsOffByDefault() {
        let c = CampaignState(store: MemoryStore())
        XCTAssertFalse(c.debugMysteryRevealOn())
        c.setDeck("pink"); c.setTier("regular"); c.setSeedOverride(7); c.reset()
        let nodes = mysteries(c)
        XCTAssertFalse(nodes.isEmpty, "the map holds mystery nodes")
        XCTAssertTrue(nodes.allSatisfy { c.mysteryRevealCharacter($0) == nil }, "off: nothing reveals")
    }

    func testMysteryRevealIsSeededPerNodeAndNamesTheRealCharacter() {
        let c = climb(seed: 7, reveal: true)
        let nodes = mysteries(c)
        let revealed = nodes.compactMap { n in c.mysteryRevealCharacter(n).map { (n.id, $0) } }
        for (id, who) in revealed {
            XCTAssertTrue(["joker", "queen", "two", "kowboy"].contains(who), "node \(id): \(who)")   // v7.18: the Kowboy joined
            XCTAssertEqual(who, c.mysteryCharacter(id), "the reveal names who the node would hold")
            // …which is exactly the arrival's own rolls.
            let expected = c.rollOldJoker(id) != nil ? "joker"
                : CampaignState.characterForKey(c.rollMysteryEvent(id))
            XCTAssertEqual(who, expected, "node \(id)")
        }
        // Stable on reload: a twin climb with the same seed reveals the same nodes.
        let twin = climb(seed: 7, reveal: true)
        XCTAssertEqual(mysteries(twin).map { twin.mysteryRevealCharacter($0) },
                       nodes.map { c.mysteryRevealCharacter($0) })
        // Non-mystery nodes never reveal; a mystery never reveals with the toggle off.
        XCTAssertTrue((c.runMap?.nodes ?? []).filter { $0.type != "mystery" }
                        .allSatisfy { c.mysteryRevealCharacter($0) == nil })
        c.setDebugMysteryReveal(false)
        XCTAssertTrue(nodes.allSatisfy { c.mysteryRevealCharacter($0) == nil })
    }

    func testMysteryRevealShowsAboutHalfTheNodes() {
        var total = 0, shown = 0
        for seed: UInt32 in 1...40 {
            let c = climb(seed: seed, reveal: true)
            for n in mysteries(c) {
                total += 1
                if c.mysteryRevealCharacter(n) != nil { shown += 1 }
            }
        }
        XCTAssertGreaterThan(total, 40)
        let share = Double(shown) / Double(total)
        XCTAssertEqual(share, 0.5, accuracy: 0.15, "\(shown) of \(total) revealed")
    }
}
