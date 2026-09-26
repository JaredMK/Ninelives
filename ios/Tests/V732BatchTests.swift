import XCTest
@testable import GameCore

/// v7.32 — Wild Sticker persists (the write-back contract); no starting-deck
/// stickers but Mr. Garden's; Bases read amber on a no-op; Quick Bury ♣-only;
/// Scout cursable; Red or Black pays the second pile; the Reaper and Thief.
final class V732BatchTests: XCTestCase {
    private let data = GameData.shared

    private func spec(_ id: Int, _ rank: Int, _ suit: String = "♠",
                      _ stickers: [String] = []) -> CardSpec { IV.spec(id, rank, suit, stickers) }
    private func climb(_ deck: String, _ tier: String = "regular", _ seed: UInt32 = 7) -> CampaignState {
        let c = CampaignState(store: MemoryStore())
        c.setDeck(deck); c.setTier(tier); c.setSeedOverride(seed); c.reset()
        return c
    }
    private var iosRoot: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    }
    private func source(_ relative: String) throws -> String {
        try String(contentsOf: iosRoot.appendingPathComponent(relative), encoding: .utf8)
    }

    // MARK: - 1. Wild Sticker's grant persists — the durable write-back contract

    func testEngineGrantedStickersWriteBackWithoutAnInventory() {
        // THE ROOT CAUSE: the Base handler wrote Wild Sticker's grant through
        // `applySticker` — the INVENTORY path — which refuses when no such
        // sticker is held. Every engine grant must use `applyStickerDirect`.
        let c = climb("pink")
        let id = c.getRunDeck().first { !$0.joker && !$0.blank }!.id
        XCTAssertFalse(c.applySticker(id, "tell"), "the inventory path refuses: nothing held")
        XCTAssertTrue(c.applyStickerDirect(id, "tell"), "the direct path writes the grant")
        XCTAssertEqual(c.findById(id)!.stickers.map(\.type), ["tell"])
        // …and it outlives a save round trip (the deal end persists the same blob).
        let r = CampaignState(store: MemoryStore())
        XCTAssertTrue(r.restore(c.serialize()))
        XCTAssertEqual(r.findById(id)!.stickers.map(\.type), ["tell"], "persists through restore")
    }

    func testTheWildStickerFireReportsItsGrantForTheWriteBack() {
        // Wild Sticker: a random sticker onto a random top in its column —
        // the result names the card and the type the controller writes through.
        let e = IV.engine(tops: [spec(1, 5), spec(2, 6), spec(3, 7)], deckOrder: [spec(50, 9), spec(51, 10)],
                          cols: [3], bases: ["randomSticker"])
        guard let res = e.baseActivate(col: 0), let s = res.stickerApplied else { return XCTFail("no grant") }
        XCTAssertTrue(e.board.top(s.pileIndex)!.stickers.contains { $0.type == s.typeId }, "the live card wears it")
        XCTAssertEqual(e.board.top(s.pileIndex)!.id, s.cardId)
    }

    func testEveryBaseGrantWritesBackDirect() throws {
        // The controller's Base handler routes EVERY `stickerApplied` through
        // applyStickerDirect — no inventory path is left on any engine grant.
        let src = try source("UI/DealController.swift")
        XCTAssertFalse(src.contains("campaign.applySticker(s.cardId"), "the inventory path is gone from the Base write-back")
        XCTAssertTrue(src.contains("_ = campaign.applyStickerDirect(s.cardId, s.typeId)"), "the Base grant writes direct")
        // Flypaper (.pillarSticker) and Sticker Spray (stickersApplied) already did.
        XCTAssertTrue(src.contains("for s in res.stickersApplied { _ = campaign.applyStickerDirect(s.cardId, s.typeId) }"))
        XCTAssertTrue(src.contains("case .pillarSticker(let col, let pileIndex, let cardId, let typeId):\n            // Flypaper's catch: persist the sticker durably.")
                      || src.contains("case .pillarSticker"), "Flypaper's own write-back")
    }

    // MARK: - 2. No starting-deck stickers except Mr. Garden — including after the map locks its cards

    /// THE ROOT CAUSE, pinned: the flow starts a climb as reset() (whose own
    /// startNewRun generates a map and dresses pool cards) and THEN
    /// startNewRun() with the entered seed. The second start must draw from
    /// a FRESH pool — never a pool card the first map stickered.
    func testASecondRunStartNeverDealsAPoolCardTheFirstMapDressed() {
        for deck in ["pink", "mamma", "slyrex", "rocko", "blubbery"] {
            for tier in DifficultyData.tierIds {
                for seed: UInt32 in [41, 1, 7, 4242] {
                    let c = CampaignState(store: MemoryStore())
                    c.setDeck(deck); c.setTier(tier); c.reset()   // the flow's first (discarded) run
                    // Dress the pool the way a first map's locks can — and
                    // harder: EVERY unowned pool card wears a sticker.
                    let own = Set(c.ownedIds)
                    for i in c.baseDeck.indices where !own.contains(c.baseDeck[i].id) && !c.baseDeck[i].joker {
                        c.baseDeck[i].stickers = [StickerRecord(type: "tell")]
                    }
                    c.setSeedOverride(seed)
                    c.startNewRun()                                // the flow's real run
                    for card in c.getRunDeck() {
                        XCTAssertTrue(card.stickers.isEmpty,
                                      "\(deck)/\(tier)/\(seed): start card \(card.id) wears \(card.stickers.map(\.type)) from the discarded run's pool")
                    }
                    // (The new map's own locks may dress UNOWNED pool cards —
                    // that is the v7.27 map-card roll, by design.)
                }
            }
        }
        // Mr. Garden's second start still dresses every card.
        let g = CampaignState(store: MemoryStore())
        g.setDeck("garden"); g.setTier("regular"); g.reset()
        g.setSeedOverride(41); g.startNewRun()
        XCTAssertTrue(g.getRunDeck().filter { !$0.joker && !$0.blank }.allSatisfy { !$0.stickers.isEmpty })
    }

    func testNoCharacterButGardenOpensWithAStickeredCardEvenAfterTheMapLocks() {
        for deck in ["pink", "mamma", "slyrex", "rocko", "blubbery"] {
            for tier in DifficultyData.tierIds {
                for seed: UInt32 in [1, 7, 42, 4242, 20_260_925] {
                    let c = climb(deck, tier, seed)
                    // Preview every map card the way the map does — locking
                    // pickups and pack pairs rolls the 5% map sticker; none
                    // of those may be an OWNED card.
                    for n in c.runMap!.nodes {
                        if n.type == "pickup" { _ = c.previewPickupCard(n) }
                        if n.type == "pack" { _ = c.commitPackCards(n) }
                    }
                    for card in c.getRunDeck() {
                        XCTAssertTrue(card.stickers.isEmpty,
                                      "\(deck)/\(tier)/\(seed): start card \(card.id) wears \(card.stickers.map(\.type))")
                    }
                    let r = CampaignState(store: MemoryStore())
                    XCTAssertTrue(r.restore(c.serialize()))
                    XCTAssertTrue(r.getRunDeck().allSatisfy { $0.stickers.isEmpty }, "\(deck)/\(tier)/\(seed): still bare after a restore")
                }
            }
        }
        let g = climb("garden")
        XCTAssertTrue(g.getRunDeck().filter { !$0.joker && !$0.blank }.allSatisfy { !$0.stickers.isEmpty }, "Mr. Garden's coat")
    }

    // MARK: - 4. Bases read amber when their fire would be a no-op

    func testRankSetterNeedsTwoPilesAndADifferingRank() {
        let one = IV.engine(tops: [spec(1, 5)], deckOrder: [spec(50, 9)], cols: [1], bases: ["setValue"])
        XCTAssertFalse(one.baseAvailable(0), "one pile — nothing to set")
        XCTAssertEqual(one.baseUnavailableReason(0), "Needs more than one alive pile in this column.")
        let same = IV.engine(tops: [spec(1, 5, "♠"), spec(2, 5, "♥"), spec(3, 5, "♦")], deckOrder: [spec(50, 9)],
                             cols: [3], bases: ["setValue"])
        XCTAssertFalse(same.baseAvailable(0), "every top already shares the bottom pile's rank")
        let live = IV.engine(tops: [spec(1, 5), spec(2, 6), spec(3, 7)], deckOrder: [spec(50, 9)],
                             cols: [3], bases: ["setValue"])
        XCTAssertTrue(live.baseAvailable(0))
    }

    func testShufflerBallastAndChorusReadAmberOnANoOp() {
        // SHUFFLER: one alive pile.
        let sh = IV.engine(tops: [spec(1, 5), spec(2, 6)], deckOrder: [spec(50, 9)], cols: [2], bases: ["shuffleColumn"])
        sh.board.kill(1)
        XCTAssertFalse(sh.baseAvailable(0), "one alive pile has nothing to shuffle with")
        sh.board.revive(1)
        XCTAssertTrue(sh.baseAvailable(0))
        // BALLAST: every pile within 1 card of the others.
        let bl = IV.engine(tops: [spec(1, 5), spec(2, 6), spec(3, 7)], deckOrder: [spec(50, 9), spec(51, 10), spec(52, 11)],
                           cols: [3], bases: ["evenOut"])
        XCTAssertFalse(bl.baseAvailable(0), "sizes 1/1/1 — nothing to move")
        bl.board.piles[0].cards.insert(DeckManager.toCard(spec(90, 3), data: data), at: 0)
        bl.board.piles[0].cards.insert(DeckManager.toCard(spec(91, 4), data: data), at: 0)
        XCTAssertTrue(bl.baseAvailable(0), "3/1/1 — a move exists")
        // CHORUS: every ranked top already the most-copied rank.
        let ch = IV.engine(tops: [spec(1, 9), spec(2, 9), spec(3, 9)], deckOrder: [spec(50, 9), spec(51, 2)],
                           cols: [3], bases: ["chorus"])
        XCTAssertEqual(ch.mostCopiedRank(), 9)
        XCTAssertFalse(ch.baseAvailable(0), "every top is already a 9")
        let ch2 = IV.engine(tops: [spec(1, 9), spec(2, 5), spec(3, 9)], deckOrder: [spec(50, 9), spec(51, 2)],
                            cols: [3], bases: ["chorus"])
        XCTAssertTrue(ch2.baseAvailable(0))
    }

    // MARK: - 5 / 6. Quick Bury ♣-only, Scout cursable

    func testQuickBuryIsClubsOnlyAndScoutIsCursable() {
        let qb = data.stickerTypes.get("quickBury")!
        XCTAssertEqual(qb.suits, ["♣"])
        XCTAssertTrue(CardRules.stickerEligible(spec(1, 9, "♣"), "quickBury", data: data))
        XCTAssertFalse(CardRules.stickerEligible(spec(2, 9, "♠"), "quickBury", data: data), "a ♠ can't take it")
        let sc = data.stickerTypes.get("revealNext")!
        XCTAssertEqual(sc.raw["killCurse"]?.asBool, true)
        XCTAssertEqual(Keywords.plain(sc.descriptionMarkup), "Peek the next card. Cursable")
        // A Scout carrier that kills its pile converts.
        let e = IV.engine(tops: [spec(1, 5), spec(2, 6), spec(3, 7)],
                          deckOrder: [spec(50, 3, "♠", ["revealNext"]), spec(51, 4), spec(52, 4)])
        e.guess(0, .higher)   // 3 on 5: wrong — the carrier dies with its pile
        XCTAssertFalse(e.board.isActive(0))
        let dead = e.board.piles[0].cards.last!
        XCTAssertFalse(dead.stickers.contains { $0.type == "revealNext" }, "Scout converted")
        XCTAssertEqual(dead.stickers.filter { data.stickerTypes.get($0.type)?.cursed == true }.count, 1)
    }

    // MARK: - 7. Red or Black pays the SECOND biggest pile

    func testRedOrBlackPaysTheSecondBiggestPile() {
        XCTAssertEqual(RedOrBlack.payout(pileCardCounts: [5, 3, 2]), 3)
        XCTAssertEqual(RedOrBlack.payout(pileCardCounts: [2, 7, 7]), 7)
        XCTAssertEqual(RedOrBlack.payout(pileCardCounts: [4]), 0, "one pile pays nothing")
        XCTAssertEqual(RedOrBlack.payout(pileCardCounts: []), 0)
        let e = IV.engine(tops: [spec(1, 5), spec(2, 6), spec(3, 7)], deckOrder: [spec(50, 9), spec(51, 10)])
        e.board.piles[0].cards.insert(DeckManager.toCard(spec(90, 3), data: data), at: 0)
        e.board.piles[0].cards.insert(DeckManager.toCard(spec(91, 4), data: data), at: 0)
        e.board.piles[1].cards.insert(DeckManager.toCard(spec(92, 4), data: data), at: 0)
        XCTAssertEqual(e.largestPileCount(), 3)
        XCTAssertEqual(e.secondLargestPileCount(), 2)
    }

    // MARK: - 8 / 9. The Reaper and the Thief

    func testReaperKillsARandomPileAtItsChanceButNeverTheLastOne() {
        let def = data.stickerTypes.get("curseReaper")!
        XCTAssertTrue(def.cursed); XCTAssertEqual(def.num("chance", 0), 0.25)
        XCTAssertEqual(def.curseWeight, 1, "flat, like the rest of the pool")
        for path in ["purge", "duplicate", "sticker", "blessing"] {
            XCTAssertFalse(data.stickerTypes.cursePool(path: path).contains { $0.id == "curseReaper" }, "never from \(path)")
        }
        XCTAssertTrue(data.stickerTypes.cursePool(path: "mystery").contains { $0.id == "curseReaper" })
        // A Reaper top on pile 0; guesses on pile 1 keep the board alive.
        var kills = 0, guesses = 0
        for seed: UInt32 in 1...300 {
            let e = IV.engine(tops: [spec(1, 5, "♠", ["curseReaper"]), spec(2, 6), spec(3, 7)],
                              deckOrder: [spec(50, 9), spec(51, 10), spec(52, 11)], seed: seed)
            let alive = e.board.aliveCount()
            e.guess(1, .higher)   // 9 on 6: right
            guesses += 1
            if e.board.aliveCount() < alive { kills += 1 }
        }
        let rate = Double(kills) / Double(guesses)
        XCTAssertEqual(rate, 0.25, accuracy: 0.08, "\(kills)/\(guesses) guesses reaped a pile")
        // Never the last pile: a lone alive pile wearing a Reaper survives every guess.
        for seed: UInt32 in 1...40 {
            let e = IV.engine(tops: [spec(1, 5, "♠", ["curseReaper"])], deckOrder: [spec(50, 9), spec(51, 10)],
                              cols: [1], seed: seed)
            e.guess(0, .higher)
            XCTAssertTrue(e.board.isActive(0), "seed \(seed): a curse alone never ends the deal")
        }
    }

    func testThiefStealsOneNonCurseStickerDurably() {
        let def = data.stickerTypes.get("cursePeelRandom")!
        XCTAssertTrue(def.cursed); XCTAssertEqual(def.curseWeight, 1)
        XCTAssertFalse(data.stickerTypes.cursePool(path: "duplicate").contains { $0.id == "cursePeelRandom" })
        XCTAssertTrue(data.stickerTypes.cursePool(path: "sticker").contains { $0.id == "cursePeelRandom" })
        // The only stickered top besides the Thief's own carrier: a Tell + a
        // Reaper on pile 1. The Thief may steal the Tell, never the Reaper.
        var stolen: [String] = []
        for seed: UInt32 in 1...30 {
            let e = IV.engine(tops: [spec(1, 5, "♠", ["cursePeelRandom"]), spec(2, 6, "♥", ["tell", "curseReaper"]), spec(3, 7)],
                              deckOrder: [spec(50, 9), spec(51, 10)], seed: seed)
            var peeled: [(Int, [String])] = []
            e.on { if case .cursePeeled(_, let cardId, let types) = $0 { peeled.append((cardId, types)) } }
            e.guess(2, .higher)   // 9 on 7: right
            for (cardId, types) in peeled {
                XCTAssertEqual(cardId, 2, "seed \(seed): the one card with a plain sticker")
                XCTAssertEqual(types, ["tell"], "seed \(seed): never a curse")
                stolen += types
            }
            XCTAssertTrue(e.board.top(1)!.stickers.contains { $0.type == "curseReaper" }, "seed \(seed): the Reaper stays")
        }
        XCTAssertGreaterThan(stolen.count, 15, "the Thief steals whenever a plain sticker is on a live top")
        // Nothing to steal (only curses on the board): a quiet no-op.
        let q = IV.engine(tops: [spec(1, 5, "♠", ["cursePeelRandom"]), spec(2, 6, "♥", ["curseReaper"]), spec(3, 7)],
                          deckOrder: [spec(50, 9), spec(51, 10)])
        var any = false
        q.on { if case .cursePeeled = $0 { any = true } }
        q.guess(2, .higher)
        XCTAssertFalse(any)
        XCTAssertEqual(q.board.top(1)!.stickers.map(\.type), ["curseReaper"])
    }

    func testTopStateCursesStayOutOfTheKowboysGames() {
        let e = GameEngine(deckSpecs: [spec(1, 5, "♠", ["curseReaper", "cursePeelRandom"]), spec(2, 6, "♥", ["tell"]), spec(3, 7)]
                           + (10...20).map { spec($0, 2 + ($0 % 13), ["♠", "♥"][$0 % 2]) },
                           pileCount: 3, runConfig: RedOrBlack.runConfig(cols: [1, 1, 1], noStickers: false))
        e.start(seedOverride: 3)
        e.startRun(pillars: [nil, nil, nil], bases: [nil, nil, nil], samePower: .some(nil))
        var fired = false
        e.on { if case .curseFired(_, let curse, _, _) = $0, curse == "curseReaper" || curse == "cursePeelRandom" { fired = true } }
        for _ in 0..<6 where e.status == "playing" {
            if let i = (0..<3).first(where: { e.board.isActive($0) }) { e.guess(i, .red) }
        }
        XCTAssertFalse(fired, "his games make no durable change and score their own kills")
    }
}
