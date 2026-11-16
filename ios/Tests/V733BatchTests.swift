import XCTest
@testable import GameCore

/// v7.33 — the v7.32 design review, Phase 1: per-call odds and the decision
/// tally, Pauper's deal-start purse, the spread price ladder and the review
/// switchboard (flags, cuts, overrides), the opening-row pile floor, stage
/// multipliers, the store fit line, and the deck voices.
final class V733BatchTests: XCTestCase {
    private let data = GameData.shared

    override func tearDown() {
        Tuning.shared.resetAll()   // every test leaves the switchboard as shipped
        super.tearDown()
    }

    private func spec(_ id: Int, _ rank: Int, _ suit: String = "♠",
                      _ stickers: [String] = []) -> CardSpec { IV.spec(id, rank, suit, stickers) }
    private func climb(seed: UInt32, deck: String = "pink", wins: Int = 0) -> CampaignState {
        let c = CampaignState(store: MemoryStore())
        if wins > 0 { var s = c.stats.get(); s.campaignsWon = wins; c.stats.put(s) }
        c.setDeck(deck); c.setTier("regular"); c.setSeedOverride(seed); c.reset()
        return c
    }

    // MARK: - 1A. Per-call odds

    func testCallOddsAreTheHistogramSplitAndAgreeWithTheAssist() {
        // Tops 7 / Q / A; nine cards to come: 2–6 and 8–J.
        let e = IV.engine(tops: [spec(1, 7), spec(2, 12), spec(3, 14)],
                          deckOrder: [2, 3, 4, 5, 6, 8, 9, 10, 11].enumerated().map { spec(50 + $0.offset, $0.element) })
        let odds = e.callOdds()
        XCTAssertEqual(odds.count, 3)
        let seven = odds[0]
        XCTAssertEqual(seven.higher ?? -1, 4.0 / 9, accuracy: 1e-9)
        XCTAssertEqual(seven.lower ?? -1, 5.0 / 9, accuracy: 1e-9)
        XCTAssertEqual(seven.same ?? -1, 0, accuracy: 1e-9)
        XCTAssertEqual(seven.best?.call, .lower)
        XCTAssertEqual(odds[1].lower ?? -1, 1, accuracy: 1e-9, "every card left is under the Queen")
        // The assist's best set is exactly the calls that hit the table's maximum.
        let best = odds.compactMap { $0.best?.p }.max() ?? 0
        var fromTable: [String] = []
        for o in odds {
            for g in [Guess.higher, .lower, .same] where abs((o.chance(g) ?? -1) - best) < 1e-9 {
                fromTable.append("\(o.pile)\(g.rawValue)")
            }
        }
        XCTAssertEqual(Set(e.assistRecommendations().map { "\($0.pile)\($0.call.rawValue)" }), Set(fromTable))
    }

    func testEveryGuessRecordsItsOddsAndTheBestOnTheBoard() {
        let e = IV.engine(tops: [spec(1, 7), spec(2, 12), spec(3, 14)],
                          deckOrder: [8, 2, 3, 4, 5, 6, 9, 10, 11].enumerated().map { spec(50 + $0.offset, $0.element) })
        var sunk: [CallRecord] = []
        e.callSink = { sunk.append($0) }
        e.guess(0, .higher)   // 8 on 7: right, at 4/9 — with a 100% call sitting on the Queen
        let rec = try! XCTUnwrap(e.run.lastCall)
        XCTAssertEqual(rec.p, 4.0 / 9, accuracy: 1e-9)
        XCTAssertEqual(rec.bestP, 1, accuracy: 1e-9)
        XCTAssertEqual(rec.bestPile, 1); XCTAssertEqual(rec.bestCall, .lower)
        XCTAssertTrue(rec.rawCorrect); XCTAssertTrue(rec.correct)
        XCTAssertFalse(rec.withOdds, "44% with 100% on the board is against the odds")
        XCTAssertEqual(sunk, [rec], "the sink sees exactly the recorded call")
        XCTAssertEqual(e.run.calls.calls, 1); XCTAssertEqual(e.run.calls.withOdds, 0)
        XCTAssertEqual(e.run.calls.expected, 4.0 / 9, accuracy: 1e-9)
        XCTAssertEqual(e.run.calls.rawCorrect, 1)
        XCTAssertEqual(e.run.calls.luck, 1 - 4.0 / 9, accuracy: 1e-9, "calls won minus calls expected")
        e.guess(1, .lower)    // the sure thing
        XCTAssertEqual(e.run.calls.withOdds, 1)
        XCTAssertTrue(e.run.lastCall?.withOdds == true)
    }

    func testWithinToleranceStillCountsAsWithTheOdds() {
        // 21 cards to come; an 8 top: lower 10/21 (48%), higher 11/21 (52%).
        let deck = (2...7).flatMap { [$0, $0] }.prefix(10) + (9...14).flatMap { [$0, $0] }.prefix(11)
        let e = IV.engine(tops: [spec(1, 8), spec(2, 8, "♥"), spec(3, 8, "♦")],
                          deckOrder: deck.enumerated().map { spec(50 + $0.offset, $0.element) })
        e.guess(0, .lower)
        let rec = try! XCTUnwrap(e.run.lastCall)
        XCTAssertLessThan(rec.p, rec.bestP)
        XCTAssertLessThanOrEqual(rec.bestP - rec.p, GameEngine.withOddsTolerance)
        XCTAssertTrue(rec.withOdds, "a call inside the data file's tolerance is with the odds")
    }

    func testAnItemSaveIsNotAPlayerCorrectCall() {
        // Column Tie-Safe: a HIGHER call that draws a tie survives — the
        // engine counts it correct (the pile lives); the player was wrong.
        let e = IV.engine(tops: [spec(1, 7), spec(2, 12), spec(3, 14)],
                          deckOrder: [spec(50, 7, "♥"), spec(51, 3), spec(52, 4)],
                          pillars: ["columnTieSafe", nil, nil])
        e.guess(0, .higher)
        XCTAssertEqual(e.run.correctGuesses, 1, "the engine's count keeps the save")
        XCTAssertEqual(e.run.calls.rawCorrect, 0, "…the decision tally does not")
        XCTAssertEqual(e.run.calls.itemSaves, 1)
        XCTAssertTrue(e.run.lastCall?.correct == true)
        XCTAssertFalse(e.run.lastCall?.rawCorrect ?? true)
        // A ★ on either side is the RULE, not an item.
        let j = IV.engine(tops: [spec(1, 7), spec(2, 12), spec(3, 14)],
                          deckOrder: [IV.spec(50, 0, joker: true), spec(51, 3), spec(52, 4)])
        j.guess(0, .higher)
        XCTAssertEqual(j.run.calls.rawCorrect, 1); XCTAssertEqual(j.run.calls.itemSaves, 0)
    }

    func testTheKowboysGamesAndHisTurnsRecordNothing() {
        let tops = [spec(1, 7), spec(2, 12), spec(3, 14)]
        let draws = [spec(50, 9, "♥"), spec(51, 3), spec(52, 4)]
        let e = GameEngine(deckSpecs: tops + draws, pileCount: 3,
                           runConfig: RunConfig(cols: [1, 1, 1], redOrBlack: true))
        e.start(seedOverride: 3)
        e.startRun(pillars: [nil, nil, nil], bases: [nil, nil, nil], samePower: .some(nil))
        e.guess(0, .red)
        XCTAssertEqual(e.run.calls.calls, 0, "a colour call has no histogram odds")
        XCTAssertNil(e.run.lastCall)
        XCTAssertTrue(e.callOdds().isEmpty, "the odds are dark where the assist is")
    }

    func testTheTallyAndTheDealStartPurseSurviveAMidDealSnapshot() {
        func make() -> GameEngine {
            // The first draw is a ♥ in Pauper's Heart's column, so the purse is read.
            IV.engine(tops: [spec(1, 7), spec(2, 12), spec(3, 14)],
                      deckOrder: [8, 2, 3, 4, 5, 6, 9, 10, 11].enumerated().map {
                          spec(50 + $0.offset, $0.element, $0.offset == 0 ? "♥" : "♠")
                      },
                      pillars: ["pauperHeart", nil, nil], purse: 3)
        }
        let a = make()
        a.guess(0, .higher); a.guess(1, .lower)
        let b = make()
        XCTAssertTrue(b.restoreSnapshot(a.snapshot()))
        XCTAssertEqual(b.run.calls, a.run.calls)
        XCTAssertEqual(b.run.purseAtStart, 3)
        // The tally's own JSON, both ways.
        XCTAssertEqual(CallTally(json: a.run.calls.json), a.run.calls)
        XCTAssertEqual(CallTally(json: nil), CallTally())
    }

    // MARK: - 1E. Pauper reads the purse as the deal starts

    func testPauperGatesOnThePurseAsTheDealStartedNotTheLivePurse() {
        let def = try! XCTUnwrap(data.pillarTypes.get("pauperHeart"))
        let ceiling = def.int("purseBelow", 0)
        XCTAssertLessThan(ceiling, 10, "v7.33: the ceiling came down")
        let tops = [spec(1, 5, "♠"), spec(2, 6, "♥"), spec(3, 6, "♣")]
        let draws = [spec(50, 7, "♥"), spec(51, 8, "♥"), spec(52, 3, "♦"), spec(53, 4, "♦")]
        // Broke at the start, rich by the second landing: still broke for the deal.
        var purse = ceiling - 1
        let e = IV.engine(tops: tops, deckOrder: draws, pillars: ["pauperHeart", nil, nil])
        e.purseCoinsProvider = { purse }
        e.guess(0, .higher)
        XCTAssertTrue(e.run.tellPiles.contains(0), "broke as the deal started")
        XCTAssertEqual(e.run.purseAtStart, ceiling - 1)
        purse = 99
        e.guess(0, .higher)
        XCTAssertTrue(e.run.tellPiles.contains(0), "coins arriving mid-deal do not wake the gate")
        // Rich at the start, broke later: asleep for the deal.
        var purse2 = ceiling
        let r = IV.engine(tops: tops, deckOrder: draws, pillars: ["pauperHeart", nil, nil])
        r.purseCoinsProvider = { purse2 }
        r.guess(0, .higher)
        XCTAssertFalse(r.run.tellPiles.contains(0))
        purse2 = 0
        r.guess(0, .higher)
        XCTAssertFalse(r.run.tellPiles.contains(0), "going broke mid-deal does not wake it either")
        // The keyword says so.
        XCTAssertTrue(Keywords.entry("broke")?.definition.contains("when the deal started") == true)
        XCTAssertTrue(Keywords.entry("broke")?.definition.contains("\(ceiling)") == true,
                      "the Broke definition names the data file's ceiling")
    }

    // MARK: - 1E. Prices, tiers and the switchboard

    func testThePriceLadderSpreadsAndTheOldOneIsOneSwitchAway() {
        let active: (ItemRegistry) -> [ItemDef] = { $0.all().filter { !$0.cursed && !$0.inactive } }
        let pillars = active(data.pillarTypes), bases = active(data.baseTypes), stickers = active(data.stickerTypes)
        XCTAssertGreaterThanOrEqual(Set(pillars.map(\.price)).count, 5, "pillars no longer share one price")
        XCTAssertGreaterThanOrEqual(Set(bases.map(\.price)).count, 4)
        for d in pillars + bases { XCTAssertTrue((4...12).contains(d.price), "\(d.id) sits in the 4–12 ladder") }
        for d in stickers { XCTAssertTrue((1...6).contains(d.price), "\(d.id) sits in the 1–6 ladder") }
        // OLD ladder: every repriced item reads its priceV1.
        let repriced = (pillars + bases + stickers).filter { $0.legacyPrice != nil }
        XCTAssertFalse(repriced.isEmpty)
        Tuning.shared.set(.newPriceLadder, false)
        for d in repriced { XCTAssertEqual(d.price, d.legacyPrice, "\(d.id) on the old ladder") }
        Tuning.shared.set(.newPriceLadder, true)
        for d in repriced { XCTAssertEqual(d.price, d.dataPrice) }
    }

    func testTheEditorsOverridesWinPersistAndReset() {
        let d = try! XCTUnwrap(data.pillarTypes.get("envy"))
        var saved: String?
        Tuning.shared.persist = { saved = $0 }
        defer { Tuning.shared.persist = nil }
        Tuning.shared.setPrice(klass: "pillar", id: "envy", 2)
        Tuning.shared.setTier(klass: "pillar", id: "envy", "rare")
        XCTAssertEqual(d.price, 2); XCTAssertEqual(d.tier, "rare")
        XCTAssertEqual(d.dataTier, "uncommon", "the data file is untouched")
        XCTAssertEqual(Tuning.shared.overriddenKeys, ["pillar:envy"])
        // An override outranks the ladder switch.
        Tuning.shared.set(.newPriceLadder, false)
        XCTAssertEqual(d.price, 2)
        // The blob round-trips through a fresh table.
        let other = Tuning()
        other.load(saved)
        XCTAssertEqual(other.priceOverride(klass: "pillar", id: "envy"), 2)
        XCTAssertEqual(other.tierOverride(klass: "pillar", id: "envy"), "rare")
        XCTAssertFalse(other.isOn(.newPriceLadder))
        // A class key: the Base that shares the Pillar's id is not touched.
        Tuning.shared.setPrice(klass: "pillar", id: "revive", 1)
        XCTAssertNotEqual(data.baseTypes.get("revive")?.price, 1)
        Tuning.shared.resetPricesAndTiers()
        XCTAssertEqual(d.price, d.legacyPrice ?? d.dataPrice, "back to the data file (old ladder still selected)")
        XCTAssertTrue(Tuning.shared.overriddenKeys.isEmpty)
    }

    func testEveryCutIsOnByDefaultLeavesThePoolsAndComesBack() {
        for f in DesignFlag.allCases { XCTAssertTrue(Tuning.shared.isOn(f), "\(f.rawValue) ships on") }
        let cuts: [(DesignFlag, ItemRegistry, String)] = [
            (.cutBallast, data.baseTypes, "evenOut"), (.cutDemolish, data.baseTypes, "demolish"),
            (.cutAnchor, data.stickerTypes, "anchor"), (.cutSuitChangers, data.stickerTypes, "changeSuitSpade"),
            (.cutSuitChangers, data.stickerTypes, "changeSuitRandom"),
        ]
        for (flag, reg, id) in cuts {
            XCTAssertFalse(reg.grantableBase().contains { $0.id == id }, "\(id) is cut")
            XCTAssertNotNil(reg.get(id), "…but still registered: old saves keep firing it")
            Tuning.shared.set(flag, false)
            XCTAssertTrue(reg.grantableBase().contains { $0.id == id }, "\(id) is back with \(flag.rawValue) off")
            Tuning.shared.set(flag, true)
        }
        XCTAssertTrue(data.stickerTypes.grantableBase().contains { $0.id == "changeSuitHeart" },
                      "one suit changer stays on the shelf")
        // Every class still seats at least two starting items with the cuts on.
        XCTAssertGreaterThanOrEqual(data.baseTypes.grantableBase().filter { $0.unlock == nil }.count, 2)
        XCTAssertGreaterThanOrEqual(data.stickerTypes.grantableBase().filter { $0.unlock == nil }.count, 2)
    }

    // MARK: - 1D. The opening floor

    func testTheOpeningRowSeatsAtLeastTheFloorUntilAClimbIsWon() {
        let floor = Tuning.shared.openingFloorPiles
        var sawLow = false
        for seed: UInt32 in 1...30 {
            let rookie = climb(seed: seed)
            XCTAssertEqual(rookie.openingFloor, floor)
            let open = rookie.runMap!.nodes.filter { ($0.phase ?? 0) == 0 && ($0.localRow ?? $0.row) == 0 && $0.type == "deal" }
            XCTAssertFalse(open.isEmpty)
            for n in open { XCTAssertGreaterThanOrEqual(n.piles ?? 0, floor, "seed \(seed) node \(n.id)") }
            // The same seed for a player who HAS won: the generator's own piles.
            let vet = climb(seed: seed, wins: 1)
            XCTAssertEqual(vet.openingFloor, 0)
            let vetOpen = vet.runMap!.nodes.filter { ($0.phase ?? 0) == 0 && ($0.localRow ?? $0.row) == 0 && $0.type == "deal" }
            if vetOpen.contains(where: { ($0.piles ?? 99) < floor }) { sawLow = true }
            // Nothing else about the map moved.
            XCTAssertEqual(rookie.runMap!.nodes.map(\.type), vet.runMap!.nodes.map(\.type), "seed \(seed)")
            // A raised node's danger follows its pile count down.
            for (a, b) in zip(open, vetOpen) where (b.piles ?? 0) < floor {
                XCTAssertLessThan(a.targetD ?? 0, b.targetD ?? 0, "more piles on the same deck is an easier deal")
            }
            // …and a restore regenerates the same floored row.
            let back = CampaignState(store: MemoryStore())
            XCTAssertTrue(back.restore(rookie.serialize()))
            XCTAssertEqual(back.runMap!.nodes.map { $0.piles ?? -1 }, rookie.runMap!.nodes.map { $0.piles ?? -1 })
        }
        XCTAssertTrue(sawLow, "the sample includes opening deals the floor actually lifted")
        // Switched off, a rookie plays the generator's own map.
        Tuning.shared.set(.openingFloor, false)
        XCTAssertEqual(climb(seed: 5).openingFloor, 0)
    }

    func testTheKowboySliderIsCapturedPerClimb() {
        Tuning.shared.kowboyRate = 0
        let none = climb(seed: 9)
        XCTAssertEqual(none.kowboyChanceRun, 0)
        XCTAssertFalse(none.runMap!.nodes.contains { $0.type == "kowboy" }, "rate 0 → no Kowboy nodes")
        let blob = none.serialize()
        Tuning.shared.kowboyRate = 1
        let back = CampaignState(store: MemoryStore())
        XCTAssertTrue(back.restore(blob))
        XCTAssertFalse(back.runMap!.nodes.contains { $0.type == "kowboy" },
                       "a running climb keeps the rate it was rolled at")
        Tuning.shared.kowboyRate = nil
        XCTAssertNil(climb(seed: 9).kowboyChanceRun, "no override → the data file's rate, nothing persisted")
        XCTAssertNil(climb(seed: 9).serialize()["kowboyChance"])
    }

    // MARK: - 1C. What "Correct %" really was

    /// A measurement, printed for the batch report: with save items equipped
    /// (Column Tie-Safe, Wild Aces, Same Suit Safe) the engine's "correct"
    /// count runs above the calls the player actually got right. The only
    /// assertion is the direction — the size is what the print is for.
    func testMeasureEngineCorrectAgainstPlayerRight() {
        var engineRight = 0, playerRight = 0, total = 0, saves = 0
        for seed: UInt32 in 1...300 {
            let rng = RNG(seed: seed)
            var deck: [CardSpec] = []
            var id = 1
            for copy in 0..<2 { for r in 2...14 { deck.append(spec(id, r, ["♠", "♥", "♦", "♣"][(r + copy) % 4])); id += 1 } }
            for i in stride(from: deck.count - 1, to: 0, by: -1) { deck.swapAt(i, Int(rng.next() * Double(i + 1))) }
            let e = IV.engine(tops: Array(deck.prefix(6)), deckOrder: Array(deck.dropFirst(6)), cols: [2, 2, 2],
                              pillars: ["columnTieSafe", "wildAces", "sameTolSuit"], seed: seed)
            // A "gut" player: any live pile, higher under an 8, lower over it.
            while e.status == "playing", !e.deck.isEmpty {
                let alive = (0..<e.board.size).filter { e.board.isActive($0) }
                guard !alive.isEmpty, let top = e.board.top(alive[Int(rng.next() * Double(alive.count))]) else { break }
                let pile = alive.first { e.board.top($0)?.id == top.id } ?? alive[0]
                let before = e.run.totalGuesses
                e.guess(pile, top.value < 8 ? .higher : .lower)
                if e.run.totalGuesses == before { break }
            }
            engineRight += e.run.correctGuesses; playerRight += e.run.calls.rawCorrect
            total += e.run.calls.calls; saves += e.run.calls.itemSaves
        }
        XCTAssertGreaterThan(total, 1000)
        XCTAssertLessThanOrEqual(playerRight, engineRight)
        XCTAssertEqual(engineRight - playerRight, saves, "the gap IS the item saves")
        let pct: (Int) -> String = { String(format: "%.1f%%", Double($0) * 100 / Double(total)) }
        print("CORRECTPCT|calls=\(total)|engine=\(pct(engineRight))|player=\(pct(playerRight))|itemSaves=\(saves)")
    }

    // MARK: - Phase 2. The debug switchboard's own levers

    func testTheFloorCanBeForcedForAPlayerWhoHasAlreadyWon() {
        XCTAssertEqual(climb(seed: 7, wins: 2).openingFloor, 0)
        Tuning.shared.openingFloorAlways = true
        XCTAssertEqual(climb(seed: 7, wins: 2).openingFloor, Tuning.shared.openingFloorPiles)
        Tuning.shared.set(.openingFloor, false)
        XCTAssertEqual(climb(seed: 7, wins: 2).openingFloor, 0, "the master switch still wins")
    }

    func testBlackjackLeavesTheKowboysPoolWhileItsCutIsOn() {
        let c = climb(seed: 11)
        let rolls = (0..<400).map { c.rollKowboyGame($0) }
        XCTAssertFalse(rolls.contains("blackjack"), "cut: never rolled")
        XCTAssertTrue(rolls.contains("insideOutside"), "Inside or Outside stays")
        XCTAssertEqual(Set(rolls).count, MysteryConfig.kowboyKeys.count - 1)
        Tuning.shared.set(.cutBlackjack, false)
        XCTAssertTrue((0..<400).map { c.rollKowboyGame($0) }.contains("blackjack"), "switched back on")
    }

    func testTheEditorReachesTheStoresFixedPrices() {
        let c = climb(seed: 3)
        let base = c.removalPrice()
        Tuning.shared.setPrice(klass: "service", id: "removal", base + 4)
        XCTAssertEqual(c.removalPrice(), base + 4, "the Purge ladder starts from the override")
        Tuning.shared.setPrice(klass: "service", id: "removal", nil)
        XCTAssertEqual(c.removalPrice(), base)
        // The whole blob — flags, floor scope, assist mode, rate — round-trips.
        Tuning.shared.openingFloorAlways = true
        Tuning.shared.assistDefault = .off
        Tuning.shared.kowboyRate = 0.4
        Tuning.shared.set(.barks, false)
        let other = Tuning()
        other.load(Tuning.shared.serialize())
        XCTAssertTrue(other.openingFloorAlways)
        XCTAssertEqual(other.assistDefault, .off)
        XCTAssertEqual(other.kowboyRate, 0.4)
        XCTAssertFalse(other.isOn(.barks))
        other.load("not json")
        XCTAssertTrue(other.isOn(.barks), "a bad blob reads as the shipped defaults")
        XCTAssertEqual(other.assistDefault, .always)
    }

    // MARK: - 1E. The store fit line

    func testFitLinesReadTheLiveDeck() {
        let c = climb(seed: 4)
        let deck = c.getRunDeck()
        XCTAssertEqual(c.storeFit(for: StoreSlot(kind: "removal", id: "removal"))?.text,
                       "\(deck.count) → \(deck.count - 1) CARDS")
        // A ♠-only sticker counts the ♠ cards that can still wear one.
        let scout = try! XCTUnwrap(data.stickerTypes.get("revealNext"))
        let spades = deck.filter { $0.suit == "♠" && !$0.joker }.count
        let fit = try! XCTUnwrap(c.storeFit(for: StoreSlot(kind: "sticker", id: scout.id)))
        XCTAssertEqual(fit.text, "FITS \(spades) ♠ CARD\(spades == 1 ? "" : "S")")
        XCTAssertEqual(fit.tone, .good)
        // Pinky's start holds one of each rank: nothing is held twice.
        XCTAssertEqual(c.storeFit(for: StoreSlot(kind: "sticker", id: "tieSafe"))?.tone, .inert)
        XCTAssertEqual(c.storeFit(for: StoreSlot(kind: "pillar", id: "mostHeldRankTell"))?.tone, .neutral)
        // A shop-rolled rank the deck does not hold is inert; one it holds is not.
        let held = deck.first { !$0.joker }!.currentRank
        XCTAssertEqual(c.storeFit(for: StoreSlot(kind: "pillar", id: "crowdFavorite", rollRank: held))?.tone, .good)
        // Greedy wants to be the only Pillar.
        XCTAssertEqual(c.storeFit(for: StoreSlot(kind: "pillar", id: "greedy"))?.tone, .good)
        // A card pack swaps: the deck stays its size.
        XCTAssertEqual(c.storeFit(for: StoreSlot(kind: "pack", id: "smallCardPack"))?.text, "DECK STAYS \(deck.count)")
    }

    // MARK: - 1F. Voices, records, the odds mode

    func testEveryDeckHasARuleCardAndAFullVoice() {
        let t = data.tutorial
        XCTAssertTrue(t.problems.isEmpty, "\(t.problems)")
        XCTAssertEqual(t.coach.count, 3, "three coached calls")
        for id in GameMeta.deckOrder {
            let v = try! XCTUnwrap(t.decks[id], "\(id) has a voice")
            XCTAssertFalse(v.start.isEmpty); XCTAssertFalse(v.twist.isEmpty)
            for key in TutorialData.voiceKeys { XCTAssertNotNil(v.line(key, salt: 3), "\(id).\(key)") }
            XCTAssertEqual(v.line("select", salt: 1), v.line("select", salt: 1), "a salt picks the same line")
        }
        for tier in DifficultyData.tierIds { XCTAssertNotNil(t.tierNotes[tier], "tier \(tier) explains itself") }
        XCTAssertEqual(TutorialData.fill("{call} on {card} is {p}", ["call": "▼ LOWER", "card": "7♥", "p": "56%"]),
                       "▼ LOWER on 7♥ is 56%")
        XCTAssertFalse(t.mapHints.contains { $0.contains("four stickers") }, "the cap is three")
    }

    func testDeckRecordsAndTheLifetimeTallyRoundTrip() {
        let store = MemoryStore()
        let stats = Stats(store: store)
        stats.bumpItemBought("tell", deck: "pink")
        stats.bumpItemBought("tell", deck: "pink")
        stats.bumpItemBought("anchor", deck: "pink")
        var s = stats.get()
        s.deckRecords["pink", default: DeckRecord()].climbs = 4
        s.deckRecords["pink", default: DeckRecord()].climbsWon = 1
        s.deckRecords["pink", default: DeckRecord()].furthestStage = 3
        var t = CallTally(); t.calls = 10; t.withOdds = 8; t.expected = 7.5; t.rawCorrect = 7; t.itemSaves = 1
        s.calls = t
        stats.put(s)
        let back = Stats(store: store).get()
        XCTAssertEqual(back.deckRecords["pink"]?.favouriteItem, "tell")
        XCTAssertEqual(back.deckRecords["pink"]?.climbs, 4)
        XCTAssertEqual(back.deckRecords["pink"]?.climbsWon, 1)
        XCTAssertEqual(back.deckRecords["pink"]?.furthestStage, 3)
        XCTAssertEqual(back.calls, t)
        XCTAssertEqual(back.itemsBought["tell"], 2, "the global tally still counts")
        XCTAssertNil(DeckRecord().favouriteItem)
    }

    func testOddsAssistIsOnUntilAWinThenAChoice() {
        let c = climb(seed: 2)
        XCTAssertFalse(c.oddsAssistIsChoice())
        XCTAssertEqual(c.oddsAssistMode(), .always, "on from the first climb")
        c.setOddsAssistMode(.off)
        XCTAssertEqual(c.oddsAssistMode(), .always, "not the player's to change yet")
        Tuning.shared.assistDefault = .onTap
        XCTAssertEqual(c.oddsAssistMode(), .onTap, "the switchboard's default governs until a win")
        var s = c.stats.get(); s.campaignsWon = 1; c.stats.put(s)
        XCTAssertTrue(c.oddsAssistIsChoice())
        XCTAssertEqual(c.oddsAssistMode(), .off, "after a win the stored choice is honoured")
        c.cycleOddsAssistMode()
        XCTAssertEqual(c.oddsAssistMode(), .always)
        // A veteran who had the old on/off pref keeps its meaning.
        let v = climb(seed: 2, wins: 1)
        v.saveStore.setPref("oddsAssist", "1")
        XCTAssertEqual(v.oddsAssistMode(), .always)
    }
}
