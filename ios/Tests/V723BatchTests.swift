import XCTest
@testable import GameCore

/// v7.23 — the Kowboy's TABLE games (Blackjack, Inside or Outside — since
/// v7.25 deal-board modes; the game-flow tests live in V725BatchTests), the
/// COMMONS pair of stickers, the SAME POWER MAGNET pillar, and the five new
/// Bases. (The four new Old Joker offers pin in OldJokerTests.)
final class V723BatchTests: XCTestCase {
    private let data = GameData.shared

    private func campaign(seed: UInt32 = 4242) -> CampaignState {
        let c = CampaignState(store: MemoryStore())
        c.setDeck("pink"); c.setTier("regular"); c.setSeedOverride(seed); c.reset()
        return c
    }
    private func deck() -> [CardSpec] { DeckManager.buildStandardDeck() }
    private func spec(_ id: Int, _ rank: Int, _ suit: String = "♠",
                      _ stickers: [String] = []) -> CardSpec { IV.spec(id, rank, suit, stickers) }

    // MARK: - 1. Blackjack (v7.25: the board mode — the v7.23 bet/table are gone)

    func testBlackjackHasNoPurseGateAnyMore() {
        // v7.33: Blackjack is CUT by default (the review switchboard); this
        // test pins his full five-game pool, so it switches the cut off.
        Tuning.shared.set(.cutBlackjack, false)
        defer { Tuning.shared.resetAll() }
        // v7.25: no bet, so no stake — blackjack is always in his pool.
        let kc = campaign()
        XCTAssertEqual(kc.getCoins(), 0)
        var saw = false
        for node in 0..<200 where kc.rollKowboyGame(node) == "blackjack" { saw = true; break }
        XCTAssertTrue(saw, "at a 0 purse blackjack still rolls")
        XCTAssertEqual(Set(MysteryConfig.kowboyKeys), ["redOrBlack", "standoff", "callTheSuit", "blackjack", "insideOutside"])
    }

    func testBlackjackHandValues() {
        // Soft aces, faces, jokers-as-aces, blanks-as-nothing.
        func v(_ ranks: [Int], jokers: Int = 0, blanks: Int = 0) -> Int {
            var hand = ranks.map { spec($0 + 100, $0) }
            for i in 0..<jokers { hand.append(CardSpec.joker(id: 900 + i)) }
            for i in 0..<blanks { hand.append(CardSpec.blank(id: 950 + i)) }
            return Blackjack.handValue(hand.map { DeckManager.toCard($0, data: data) })
        }
        XCTAssertEqual(v([14, 13]), 21, "A + K = 21")
        XCTAssertEqual(v([14, 14]), 12, "A + A = 12 (soft)")
        XCTAssertEqual(v([14, 14, 13]), 12, "A + A + K = 12 (both soften)")
        XCTAssertEqual(v([12, 12]), 20, "Q + Q = 20")
        XCTAssertEqual(v([14], jokers: 1), 12, "A + ★: both soft, 22 drops to 12")
        XCTAssertEqual(v([9], blanks: 1), 9, "a ∅ counts nothing")
        XCTAssertEqual(Blackjack.payoutPerWin(), data.items.mystery.int("blackjack", "payout", 1))
    }

    func testBlackjackSlotsInterleaveHisRowAndYours() {
        let l = Blackjack.layout()
        XCTAssertEqual(l.cols, [2, 2, 2, 2, 2])
        XCTAssertEqual(l.piles, 10)
        XCTAssertEqual(Blackjack.dealerSlots, [0, 2, 4, 6, 8], "his row: the top pile of every column")
        XCTAssertEqual(Blackjack.playerSlots, [1, 3, 5, 7, 9], "yours: the bottom pile")
        XCTAssertEqual(Blackjack.playerSlot(7), 9, "a 6th+ card stacks on the last slot")
    }

    // MARK: - 2. Inside or Outside (v7.25: the board mode)

    func testInsideOutsideTiesCountInsideAndAdjacentOrIdenticalEdges() {
        func c(_ id: Int, _ r: Int, _ s: String = "♠") -> LiveCard { DeckManager.toCard(spec(id, r, s), data: data) }
        XCTAssertTrue(InsideOutside.isInside(c(3, 7), lo: c(1, 5), hi: c(2, 9)), "7 sits between 5 and 9")
        XCTAssertTrue(InsideOutside.isInside(c(6, 13), lo: c(4, 2), hi: c(5, 13)), "ties count as inside")
        XCTAssertFalse(InsideOutside.isInside(c(9, 2), lo: c(7, 5), hi: c(8, 9)), "a 2 falls outside 5·9")
        // Adjacent (5·6): inside = the two end ranks only. Identical (8·8): the one rank.
        XCTAssertTrue(InsideOutside.isInside(c(3, 5), lo: c(1, 5), hi: c(2, 6)))
        XCTAssertFalse(InsideOutside.isInside(c(3, 7), lo: c(1, 5), hi: c(2, 6)))
        XCTAssertTrue(InsideOutside.isInside(c(3, 8), lo: c(1, 8), hi: c(2, 8)))
        XCTAssertEqual(InsideOutside.layout().cols, [1, 1, 1], "lo · middle · hi")
        XCTAssertEqual([InsideOutside.loPile, InsideOutside.midPile, InsideOutside.hiPile], [0, 1, 2])
    }

    // MARK: - 7/8. The Commons pair

    // v7.29: the pair no longer fires at deal start — a carrier re-reads the
    // deck the moment the deck CHANGES (CampaignState's deck-change hook).
    // The campaign-level coverage lives in V729BatchTests.

    // MARK: - 10-14. The five bases

    private func baseEngine(pillars: [String?] = [nil, nil, nil],
                            deckOrder: [CardSpec]? = nil, tops: [CardSpec]? = nil) -> GameEngine {
        // cols [3]: ONE column of three piles — the curse bases read "this column".
        IV.engine(tops: tops ?? [IV.spec(1, 5), IV.spec(2, 6), IV.spec(3, 7)],
                  deckOrder: deckOrder ?? [spec(50, 9), spec(51, 10), spec(52, 11), spec(53, 12)],
                  cols: [3], bases: ["curseCountPeek", nil, nil])
    }

    func testCurseSightPeeksPerCursedTop() {
        var tops = [IV.spec(1, 5), IV.spec(2, 6), IV.spec(3, 7)]
        tops[0].stickers = [StickerRecord(type: "leech")]
        tops[1].stickers = [StickerRecord(type: "mute")]
        let e = baseEngine(tops: tops)
        let res = e.baseActivate(col: 0)
        XCTAssertEqual(res?.peekCount, 2, "X = the column's cursed tops")
        XCTAssertEqual(e.run.kamikazeRevealLeft, 2)
    }

    func testCurseDigBuriesUnderEachCursedTop() {
        var tops = [IV.spec(1, 5), IV.spec(2, 6), IV.spec(3, 7)]
        tops[0].stickers = [StickerRecord(type: "leech")]
        tops[2].stickers = [StickerRecord(type: "mute")]
        let e = IV.engine(tops: tops,
                          deckOrder: [spec(50, 9), spec(51, 10), spec(52, 11), spec(53, 12)],
                          cols: [3], bases: ["curseBury", nil, nil])
        let before = e.deck.remaining()
        let res = e.baseActivate(col: 0)
        XCTAssertNotNil(res)
        XCTAssertEqual(e.deck.remaining(), before - 2, "one burial per cursed top")
        XCTAssertEqual(e.board.piles[0].cards.count, 2)
        XCTAssertEqual(e.board.piles[2].cards.count, 2)
        XCTAssertEqual(e.board.piles[1].cards.count, 1, "the clean top gets nothing")
    }

    func testMassReviveProbabilityMath() throws {
        // Patch the knobs: 100% → always; 0% → never.
        func patched(_ value: Int) throws -> GameData {
            let url = GameData.resourceBundle.url(forResource: "items", withExtension: "json")!
            var root = try JSONDecoder().decode([String: JSONValue].self, from: Data(contentsOf: url))
            var bases = root["bases"]!.asArray!
            for (i, b) in bases.enumerated() where b.asObject?["id"]?.asString == "massRevive" {
                var o = b.asObject!
                o["value"] = .number(Double(value))
                bases[i] = .object(o)
            }
            root["bases"] = .array(bases)
            let items = try ItemData.decode(JSONEncoder().encode(root),
                                            unlockStats: GameData.shared.meta.itemUnlockStats)
            return GameData(items: items, difficulty: GameData.shared.difficulty,
                            tutorial: GameData.shared.tutorial, meta: GameData.shared.meta)
        }
        // Board: pile 1 dead, two alive (no ♦ tops) → the roll is exactly value%.
        func engine(_ d: GameData, diamondTops: Bool = false) -> GameEngine {
            let tops: [CardSpec] = diamondTops
                ? [IV.spec(1, 5, "♦"), IV.spec(2, 6, "♥"), IV.spec(3, 7, "♦")]
                : [IV.spec(1, 5, "♠"), IV.spec(2, 6, "♥"), IV.spec(3, 7, "♣")]
            let e = GameEngine(deckSpecs: tops + [spec(50, 9), spec(51, 10)],
                               pileCount: 3, runConfig: RunConfig(cols: [1, 1, 1]), data: d)
            e.start(seedOverride: 7)
            e.startRun(pillars: [nil, nil, nil], bases: ["massRevive", nil, nil], samePower: .some(nil))
            return e
        }
        let always = try patched(100)
        let e1 = engine(always)
        e1.board.kill(1)
        XCTAssertNotNil(e1.baseActivate(col: 0))
        XCTAssertTrue(e1.board.isActive(1), "at 100% every dead pile rises")
        let never = try patched(0)
        let e2 = engine(never)
        e2.board.kill(1)
        XCTAssertNotNil(e2.baseActivate(col: 0))
        XCTAssertFalse(e2.board.isActive(1), "at 0% nothing rises")
        // The ♦ bonus reads live. Real knobs (v7.31): 10 + 10 × 2 ♦-topped alive piles.
        let e3 = IV.engine(tops: [IV.spec(1, 5, "♦"), IV.spec(2, 6, "♥"), IV.spec(3, 7, "♦")],
                           deckOrder: [spec(50, 9), spec(51, 10)],
                           cols: [1, 1, 1], bases: ["massRevive", nil, nil])
        XCTAssertEqual(e3.baseLiveCounter(0), 30, "10% + 10% per ♦-topped alive pile")
        // Patched to 0: the bonus alone drives it (tops placed by hand — the
        // direct engine's deal shuffles).
        let d0 = try patched(0)
        let e4 = engine(d0, diamondTops: true)
        for (i, c) in [IV.spec(1, 5, "♦"), IV.spec(2, 6, "♥"), IV.spec(3, 7, "♦")].enumerated() {
            e4.board.piles[i].cards = [DeckManager.toCard(c, data: d0)]
        }
        XCTAssertEqual(e4.baseLiveCounter(0), 20, "0 + 10% × 2 ♦ tops (patched value)")
    }

    func testDuplicatorCopiesATopOntoAnother() {
        var tops = [IV.spec(1, 5, "♠"), IV.spec(2, 6, "♥"), IV.spec(3, 7, "♣")]
        tops[0].stickers = [StickerRecord(type: "quickBury")]
        let e = IV.engine(tops: tops,
                          deckOrder: [spec(50, 9), spec(51, 10)],
                          bases: ["topCardDuplicate", nil, nil])
        let deckBefore = e.deck.remaining()
        let res = e.baseActivate(col: 0, targetIndex: 0, destIndex: 2)
        XCTAssertNotNil(res)
        let newTop = e.board.top(2)!
        XCTAssertEqual(newTop.value, 5, "the copy's face is the source's")
        XCTAssertEqual(newTop.suit, "♠")
        XCTAssertEqual(newTop.stickers.map(\.type), ["quickBury"], "stickers copy too")
        XCTAssertNotEqual(newTop.id, 1, "the copy is its own (deal-local) identity")
        XCTAssertEqual(e.deck.remaining(), deckBefore + 1, "the replaced top returns from the board — deck +1")
        XCTAssertNil(e.baseActivate(col: 0, targetIndex: 0, destIndex: 1), "the charge is spent")
    }

    func testDeepRevealRevealsThreeOneGenuinelyNext() {
        let e = IV.engine(tops: [IV.spec(1, 5), IV.spec(2, 6), IV.spec(3, 7)],
                          deckOrder: [spec(50, 9), spec(51, 10), spec(52, 11), spec(53, 12), spec(54, 13)],
                          bases: ["revealThree", nil, nil])
        XCTAssertNotNil(e.baseActivate(col: 0))
        XCTAssertEqual(e.run.revealCards.count, 3)
        XCTAssertTrue(e.run.revealCards.contains(50), "one is genuinely the next draw")
    }

    // MARK: - 9. Same-Power Magnet

    func testPowerMagnetKeepsTheShelfStockedAndTheShieldCharged() {
        let c = campaign()
        c.pillarInventory["samePowerMagnet", default: 0] += 1
        c.setColumnPillar(col: 1, typeId: "samePowerMagnet")
        for _ in 0..<6 {
            _ = c.openStore()
            let has = c.getStoreOffer()?.slots.contains { $0?.kind == "samepower" } ?? false
            XCTAssertTrue(has, "the Mystery Same-Power slot is always offered")
            _ = c.rerollStore() == false ? () : ()   // reroll if affordable
        }
        // The deal leg: the RunConfig starts charged (the DealController read).
        XCTAssertTrue(c.samePowerMagnetEquipped())
    }
}
