import XCTest
@testable import GameCore

/// v7.19 — THE STANDOFF: the Kowboy's second game. Nine piles,
/// higher/lower (v7.22: SAME is a legal call too — a correct tie just
/// lands; the duel still banks no shield), ALTERNATING turns against his
/// seeded AI, every kill attributed to the side whose call made it, and the
/// FIRST SIDE TO KILL FIVE PILES LOSES (attrition ruling when the
/// piles/deck run out: fewer kills wins, ties to the player). The prize (3
/// free purges) is flow-side — the app target's picker chain — so what pins
/// here is the config knob the flow reads.
final class V719StandoffTests: XCTestCase {

    private let data = GameData.shared

    private func campaign(seed: UInt32 = 4242, deck: String = "pink") -> CampaignState {
        let c = CampaignState(store: MemoryStore())
        c.setDeck(deck); c.setTier("regular"); c.setSeedOverride(seed); c.reset()
        return c
    }

    private func live(_ id: Int, _ rank: Int, _ suit: String, stickers: [String] = []) -> LiveCard {
        var s = CardSpec(id: id, suit: suit, originalRank: rank, currentRank: rank)
        s.stickers = stickers.map { StickerRecord(type: $0) }
        return DeckManager.toCard(s, data: data)
    }

    /// The duel's engine: his config, his bare loadout, his pile count.
    private func standoffEngine(specs: [CardSpec]? = nil, seed: UInt32 = 12345,
                                data: GameData = .shared) -> GameEngine {
        let layout = Standoff.layout(data)
        let e = GameEngine(deckSpecs: specs ?? DeckManager.buildStandardDeck(), pileCount: layout.piles,
                           runConfig: Standoff.runConfig(cols: layout.cols, noStickers: false),
                           data: data)
        e.start(seedOverride: seed)
        e.startRun(pillars: Standoff.emptyLoadout(layout), bases: Standoff.emptyLoadout(layout),
                   samePower: .some(nil))
        return e
    }

    /// items.json with the Standoff's knobs retuned (the AI-odds and
    /// kill-limit tests run on the REAL config, edited).
    private func patchedData(bestPile: Double? = nil, correctCall: Double? = nil,
                             killLimit: Int? = nil) throws -> GameData {
        let url = GameData.resourceBundle.url(forResource: "items", withExtension: "json")
        guard let url else { throw DataValidationError(file: "items.json", problems: ["missing"]) }
        var root = try JSONDecoder().decode([String: JSONValue].self, from: Data(contentsOf: url))
        var mystery = root["mystery"]?.asObject ?? [:]
        var so = mystery["standoff"]?.asObject ?? [:]
        if let v = bestPile { so["aiBestPile"] = .number(v) }
        if let v = correctCall { so["aiCorrectCall"] = .number(v) }
        if let v = killLimit { so["killLimit"] = .number(Double(v)) }
        mystery["standoff"] = .object(so)
        root["mystery"] = .object(mystery)
        let items = try ItemData.decode(JSONEncoder().encode(root),
                                        unlockStats: GameData.shared.meta.itemUnlockStats)
        return GameData(items: items, difficulty: GameData.shared.difficulty,
                        tutorial: GameData.shared.tutorial, meta: GameData.shared.meta)
    }

    /// Kill a pile with a forced wrong draw, attributed to `actor`.
    /// (No Same Shield, no Guard: a plain wrong call always kills.)
    private func kill(_ e: GameEngine, pile: Int, id: Int, actor: Standoff.Side = .player) {
        guard let top = e.board.top(pile) else { return XCTFail("pile \(pile) has no top") }
        let wrongValue = top.value >= 8 ? 2 : 14
        let wrongCall: Guess = top.value >= 8 ? .higher : .lower   // 2 is not higher, 14 is not lower
        e.debug.setNextCardObj(live(id, wrongValue, "♠"))
        e.guess(pile, wrongCall, actor: actor)
        XCTAssertFalse(e.board.isActive(pile), "pile \(pile) should have died")
    }

    // MARK: - The config + the pool

    func testTheStandoffHasAWeightAConfigAndHisPool() {
        XCTAssertEqual(MysteryConfig.kowboyKeys, ["redOrBlack", "standoff", "callTheSuit", "blackjack", "insideOutside"])
        // v7.21: out of the mystery outcome pool; weighted in kowboy.games.
        XCTAssertFalse(MysteryConfig.outcomeKeys.contains("standoff"))
        XCTAssertGreaterThan(data.items.mystery.kowboyGames["standoff"] ?? 0, 0)
        let cfg = data.items.mystery.standoff
        XCTAssertEqual(cfg.piles, 9)
        XCTAssertEqual(cfg.killLimit, 5)
        XCTAssertEqual(cfg.aiBestPile, 0.9, accuracy: 1e-9)
        XCTAssertEqual(cfg.aiCorrectCall, 0.9, accuracy: 1e-9)
        XCTAssertEqual(Standoff.piles(), 9)
        XCTAssertEqual(Standoff.killLimit(), 5)
        // v7.22: the prize is the kill MARGIN — Z = his kills − yours.
        XCTAssertEqual(Standoff.prizeMargin(kowboyKills: 5, playerKills: 2), 3)
        XCTAssertEqual(Standoff.prizeMargin(kowboyKills: 5, playerKills: 0), 5, "up to the kill limit")
        XCTAssertEqual(Standoff.prizeMargin(kowboyKills: 3, playerKills: 3), 0, "a tied attrition pays nothing")
        XCTAssertEqual(Standoff.layout().cols, [3, 3, 3], "nine piles over three columns")
        XCTAssertEqual(CampaignState.characterForKey("standoff"), "kowboy")
    }

    func testHisOutcomeAppliesNothingUpFront() {
        let c = campaign()
        c.addCoins(9)
        let deckBefore = c.getRunDeck().map(\.id)
        let o = c.applyMysteryEvent("standoff", nodeId: 3)
        XCTAssertEqual(o?.key, "standoff")
        XCTAssertEqual(o?.title, "The Standoff")
        XCTAssertEqual(o?.ambushPiles, 9, "the invitation carries his pile count")
        XCTAssertEqual(o?.good, true, "his rim is the good one")
        XCTAssertEqual(c.getCoins(), 9, "no coins move until the game ends")
        XCTAssertEqual(c.getRunDeck().map(\.id), deckBefore, "the deck is untouched")
    }

    // MARK: - The rules switch

    func testColourCallsAreRefusedButSameResolvesInTheDuel() {
        let e = standoffEngine()
        let drawn = e.deck.drawn()
        e.guess(0, .red)
        e.guess(0, .black)
        XCTAssertEqual(e.run.totalGuesses, 0, "Red/Black do nothing in the Standoff")
        XCTAssertEqual(e.deck.drawn(), drawn, "…and consume no draw")
        // v7.22: SAME is a legal call in the duel. A correct tie LANDS and
        // banks no shield (the duel has none)…
        let top = e.board.top(0)!.value
        e.debug.setNextCard(top)
        e.guess(0, .same)
        XCTAssertEqual(e.run.totalGuesses, 1, "the Same call resolves")
        XCTAssertTrue(e.board.isActive(0), "a called tie lands")
        XCTAssertFalse(e.sameCharge, "…banking no shield in the duel")
        XCTAssertEqual(e.run.standoffPlayerKills, 0, "nothing died")
        // …and a missed Same kills like any miss, attributed to the caller.
        e.debug.setNextCard(top == 14 ? 2 : 14)
        e.guess(0, .same)
        XCTAssertFalse(e.board.isActive(0), "a missed Same kills")
        XCTAssertEqual(e.run.standoffPlayerKills, 1, "the kill is the player's")
    }

    func testHisConfigIsBareNoShieldNoPowerNoItems() {
        let cfg = Standoff.runConfig(cols: [3, 3, 3], noStickers: true)
        XCTAssertTrue(cfg.standoff)
        XCTAssertFalse(cfg.redOrBlack)
        XCTAssertFalse(cfg.sameCharge, "the Same Shield is INACTIVE in the duel")
        XCTAssertNil(cfg.samePower)
        XCTAssertTrue(cfg.noStickers, "the deck's own sticker rule still rides")
        let e = standoffEngine()
        XCTAssertFalse(e.sameCharge)
        XCTAssertNil(e.run.samePower)
        XCTAssertTrue((e.run.pillars ?? []).allSatisfy { $0 == nil })
        XCTAssertTrue((e.run.bases ?? []).allSatisfy { $0 == nil })
        XCTAssertEqual(e.run.standoffPlayerKills, 0)
        XCTAssertEqual(e.run.standoffKowboyKills, 0)
    }

    func testATieKillsNoShieldCatchesIt() {
        let e = standoffEngine()
        let top = e.board.top(0)!
        e.debug.setNextCardObj(live(901, top.value, "♥"))
        e.guess(0, .higher)
        XCTAssertFalse(e.board.isActive(0), "a tie on a directional call kills — no Same Shield exists here")
        XCTAssertEqual(e.run.standoffPlayerKills, 1)
    }

    // MARK: - Kill attribution + alternation

    func testEveryKillLandsOnTheCallersLedger() {
        let e = standoffEngine()
        var kills: [(index: Int, by: Standoff.Side)] = []
        e.on { ev in if case .standoffKill(let i, let s) = ev { kills.append((i, s)) } }
        kill(e, pile: 0, id: 910, actor: .player)
        kill(e, pile: 1, id: 911, actor: .kowboy)
        kill(e, pile: 2, id: 912, actor: .player)
        XCTAssertEqual(e.run.standoffPlayerKills, 2)
        XCTAssertEqual(e.run.standoffKowboyKills, 1)
        XCTAssertEqual(kills.map { $0.index }, [0, 1, 2])
        XCTAssertEqual(kills.map { $0.by }, [.player, .kowboy, .player],
                       "the attribution event rides every death, in order")
        // A correct call changes no ledger (skip the tie — a tie kills).
        let next = e.deck.peekAll().first!
        if let safe = (3..<9).first(where: { e.board.isActive($0) && e.board.top($0) != nil
                && e.board.top($0)!.value != next.value }), let top = e.board.top(safe) {
            e.guess(safe, next.value > top.value ? .higher : .lower, actor: .kowboy)
            XCTAssertTrue(e.board.isActive(safe))
            XCTAssertEqual(e.run.standoffPlayerKills, 2)
            XCTAssertEqual(e.run.standoffKowboyKills, 1)
            XCTAssertEqual(e.run.totalGuesses, 4, "the duel alternates: player, Kowboy, player, Kowboy")
        }
    }

    // MARK: - The ending

    func testTheFifthPlayerKillEndsItImmediatelyAsALoss() {
        let e = standoffEngine()
        var won = 0, lost = 0
        e.on { ev in
            if case .won = ev { won += 1 }
            if case .lost = ev { lost += 1 }
        }
        for i in 0..<4 {
            kill(e, pile: i, id: 920 + i)
            XCTAssertEqual(e.status, "playing", "four kills: the duel goes on")
        }
        kill(e, pile: 4, id: 924)
        XCTAssertEqual(e.run.standoffPlayerKills, 5)
        XCTAssertEqual(e.status, "won", "five kills ends the game AT ONCE — through the completion seam, never the climb-death path")
        XCTAssertEqual(e.run.result, "loss", "…and the side that reached the limit LOST")
        XCTAssertEqual(won, 1); XCTAssertEqual(lost, 0)
        // Nothing more is accepted.
        let guesses = e.run.totalGuesses
        e.guess(5, .higher)
        XCTAssertEqual(e.run.totalGuesses, guesses)
        XCTAssertFalse(Standoff.playerWon(playerKills: 5, kowboyKills: 0, limit: 5))
    }

    func testTheFifthKowboyKillEndsItAsThePlayersWin() {
        let e = standoffEngine()
        for i in 0..<4 { kill(e, pile: i, id: 930 + i, actor: .kowboy) }
        XCTAssertEqual(e.status, "playing")
        kill(e, pile: 4, id: 934, actor: .kowboy)
        XCTAssertEqual(e.run.standoffKowboyKills, 5)
        XCTAssertEqual(e.status, "won")
        XCTAssertEqual(e.run.result, "win", "the Kowboy shot himself out — the player wins")
        XCTAssertTrue(Standoff.playerWon(playerKills: 0, kowboyKills: 5, limit: 5))
    }

    func testTheLimitOutranksAnEmptyBoardOnTheSameKill() {
        // 4 player + 4 Kowboy kills, then the player kills the LAST pile:
        // the limit and the empty board land on the same guess — the limit
        // decides (the player killed his way out).
        let e = standoffEngine()
        for i in 0..<4 { kill(e, pile: i, id: 940 + i, actor: .player) }
        for i in 4..<8 { kill(e, pile: i, id: 950 + i, actor: .kowboy) }
        XCTAssertEqual(e.status, "playing", "4–4 with a pile left: still duelling")
        kill(e, pile: 8, id: 958, actor: .player)
        XCTAssertEqual(e.board.aliveCount(), 0)
        XCTAssertEqual(e.run.result, "loss", "5 player kills is a loss even though the board emptied too")
    }

    func testAttritionRulingWhenThePilesRunOut() {
        // killLimit past the pile count: all nine die without a limit hit —
        // FEWER kills wins.
        let d = try! patchedData(killLimit: 10)
        let e = standoffEngine(data: d)
        for i in 0..<4 { kill(e, pile: i, id: 960 + i, actor: .player) }
        for i in 4..<9 { kill(e, pile: i, id: 970 + i, actor: .kowboy) }
        XCTAssertEqual(e.board.aliveCount(), 0)
        XCTAssertEqual(e.status, "won")
        XCTAssertEqual(e.run.result, "win", "the Kowboy killed MORE (5 vs 4) — the player wins the attrition")
        XCTAssertTrue(Standoff.playerWon(playerKills: 4, kowboyKills: 5, limit: 10))
        XCTAssertFalse(Standoff.playerWon(playerKills: 5, kowboyKills: 4, limit: 10))
    }

    func testDeckExhaustedEndsItTiesToThePlayer() {
        // An 11-card deck on nine piles: two draws, then the deck is out.
        // DISTINCT ranks — no tie can kill a pile mid-test.
        let specs = (0..<11).map { i in
            CardSpec(id: i, suit: "♠", originalRank: 2 + i, currentRank: 2 + i)
        }
        let e = standoffEngine(specs: specs)
        XCTAssertEqual(e.board.aliveCount(), 9)
        // Two correct calls (no kills), then the deck is empty → game over.
        for pile in 0..<2 {
            let next = e.deck.peekAll().first!
            let top = e.board.top(pile)!
            e.guess(pile, next.value > top.value ? .higher : .lower)
        }
        XCTAssertTrue(e.deck.isEmpty)
        XCTAssertEqual(e.status, "won")
        XCTAssertEqual(e.run.result, "win", "0–0 when the deck runs out: the tie goes to the player")
        XCTAssertTrue(Standoff.playerWon(playerKills: 0, kowboyKills: 0, limit: 5))
        XCTAssertTrue(Standoff.playerWon(playerKills: 2, kowboyKills: 2, limit: 5))
    }

    // MARK: - The Kowboy's AI

    func testAtFullOddsHeAlwaysPicksTheBestPileAndTheCorrectCall() throws {
        let d = try patchedData(bestPile: 1.0, correctCall: 1.0)
        var checked = 0
        for seed: UInt32 in [11, 42, 777, 9001, 123_456] {
            let e = standoffEngine(seed: seed, data: d)
            for _ in 0..<3 {
                // The board moves with every resolved call — re-read the odds.
                let table = e.standoffOdds()
                guard !table.isEmpty else { break }
                // v7.22: three legal calls — the best pile/read spans Same too.
                let perPile = table.map { ($0.pile, max($0.higher, $0.lower, $0.same)) }
                let bestP = perPile.map(\.1).max() ?? 0
                let bestPiles = Set(perPile.filter { abs($0.1 - bestP) <= 1e-9 }.map(\.0))
                guard let move = e.standoffKowboyChoice() else { break }
                XCTAssertTrue(bestPiles.contains(move.pile), "seed \(seed): at aiBestPile 1.0 he never picks a suboptimal pile")
                let t = table.first { $0.pile == move.pile }!
                let correctCall: Guess = t.same > max(t.higher, t.lower) ? .same
                    : (t.higher >= t.lower ? .higher : .lower)
                XCTAssertEqual(move.call, correctCall, "seed \(seed): at aiCorrectCall 1.0 he never makes the wrong-odds call")
                e.guess(move.pile, move.call, actor: .kowboy)   // resolve it; the loop re-reads
                checked += 1
                guard e.status == "playing", !e.deck.isEmpty else { break }
            }
        }
        XCTAssertGreaterThan(checked, 10, "the seeds produced moves to check")
    }

    func testAtZeroOddsHeGoesRogue() throws {
        let d = try patchedData(bestPile: 0.0, correctCall: 0.0)
        var roguePiles = 0, rogueCalls = 0
        for seed: UInt32 in [11, 42, 777, 9001, 123_456] {
            let e = standoffEngine(seed: seed, data: d)
            let table = e.standoffOdds()
            guard !table.isEmpty else { continue }
            let perPile = table.map { ($0.pile, max($0.higher, $0.lower, $0.same)) }
            let bestP = perPile.map(\.1).max() ?? 0
            let suboptimal = Set(perPile.filter { $0.1 < bestP - 1e-9 }.map(\.0))
            guard let move = e.standoffKowboyChoice() else { continue }
            if !suboptimal.isEmpty {
                XCTAssertTrue(suboptimal.contains(move.pile),
                              "seed \(seed): at aiBestPile 0.0 he must pick a SUBOPTIMAL pile when one exists")
                roguePiles += 1
            }
            // The wrong-odds call: any legal call strictly worse than the
            // pile's best (v7.22: Same is one of the three).
            let t = table.first { $0.pile == move.pile }!
            let bestCall: Guess = t.same > max(t.higher, t.lower) ? .same
                : (t.higher >= t.lower ? .higher : .lower)
            let bestCallP = max(t.higher, t.lower, t.same)
            let hasWorse = [t.higher, t.lower, t.same].contains { $0 >= 0 && $0 < bestCallP - 1e-9 }
            if hasWorse {
                XCTAssertNotEqual(move.call, bestCall,
                                  "seed \(seed): at aiCorrectCall 0.0 he must make the wrong-odds call when one exists")
                rogueCalls += 1
            }
        }
        XCTAssertGreaterThan(roguePiles, 0, "some seed offered a suboptimal pile to take")
        XCTAssertGreaterThan(rogueCalls, 0, "some seed offered a wrong-odds call to make")
    }

    func testHisChoiceComputesWithoutResolving() {
        let e = standoffEngine()
        let drawn = e.deck.drawn()
        let guesses = e.run.totalGuesses
        let move = e.standoffKowboyChoice()
        XCTAssertNotNil(move)
        XCTAssertEqual(e.deck.drawn(), drawn, "his choice draws no card")
        XCTAssertEqual(e.run.totalGuesses, guesses, "his choice resolves nothing")
        // …and resolving it lands on HIS ledger when it kills.
        if let move, let top = e.board.top(move.pile) {
            e.debug.setNextCardObj(live(990, top.value >= 8 ? 2 : 14, "♣"))
            e.guess(move.pile, top.value >= 8 ? .higher : .lower, actor: .kowboy)
            XCTAssertEqual(e.run.standoffKowboyKills, 1)
            XCTAssertEqual(e.run.standoffPlayerKills, 0)
        }
    }

    func testHisChoiceIsNilOutsideTheDuel() {
        let e = GameEngine(deckSpecs: DeckManager.buildStandardDeck(), pileCount: 3,
                           runConfig: RunConfig(cols: [1, 1, 1]))
        e.start(seedOverride: 12345)
        e.startRun(pillars: [nil, nil, nil], bases: [nil, nil, nil], samePower: .some(nil))
        XCTAssertNil(e.standoffKowboyChoice(), "an ordinary deal has no Kowboy turn")
    }

    // MARK: - The Kowboy's no-conversion rule

    func testAKillingCarrierNeverConvertsToACurseInTheDuel() {
        guard let flagged = data.stickerTypes.all().first(where: {
            $0.raw["killCurse"]?.asBool == true && !$0.cursed && !$0.inactive
        }) else { return XCTFail("no killCurse sticker in the registry") }
        let e = standoffEngine()
        let top = e.board.top(0)!
        let carrier = live(1001, top.value >= 8 ? 2 : 14, "♠", stickers: [flagged.id])
        e.debug.setNextCardObj(carrier)
        e.guess(0, top.value >= 8 ? .higher : .lower)
        XCTAssertFalse(e.board.isActive(0), "the carrier killed its pile")
        XCTAssertEqual(carrier.stickers.map(\.type), [flagged.id],
                       "\(flagged.id) is still \(flagged.id) — no conversion in the Standoff")
        XCTAssertFalse(carrier.stickers.contains { data.stickerTypes.get($0.type)?.cursed == true })
    }

    // MARK: - The snapshot

    func testTheKillLedgerRoundTripsTheMidDealSnapshot() {
        let a = standoffEngine()
        kill(a, pile: 0, id: 980, actor: .player)
        kill(a, pile: 1, id: 981, actor: .kowboy)
        kill(a, pile: 2, id: 982, actor: .kowboy)
        guard a.status == "playing" else { return XCTFail("three kills ended the duel; pick another seed") }
        let blob = a.snapshot()
        let b = standoffEngine()
        XCTAssertTrue(b.restoreSnapshot(blob))
        XCTAssertEqual(b.run.standoffPlayerKills, 1)
        XCTAssertEqual(b.run.standoffKowboyKills, 2)
        // …and the resumed duel keeps counting from there.
        kill(b, pile: 3, id: 983, actor: .player)
        XCTAssertEqual(b.run.standoffPlayerKills, 2)
        XCTAssertEqual(b.run.standoffKowboyKills, 2)
    }

    // MARK: - Whose call is next (the turn rides the snapshot)

    /// A call that cannot kill: the next card ties the pile's top and the
    /// call is SAME (legal in the duel since v7.22).
    private func safeCall(_ e: GameEngine, pile: Int, id: Int, actor: Standoff.Side) {
        guard let top = e.board.top(pile) else { return XCTFail("pile \(pile) has no top") }
        e.debug.setNextCardObj(live(id, top.value, "♣"))
        e.guess(pile, .same, actor: actor)
    }

    func testTheTurnPassesToTheKowboyAfterThePlayersCallAndBack() {
        let e = standoffEngine()
        XCTAssertFalse(e.run.standoffKowboyTurn, "the player opens the duel")
        safeCall(e, pile: 0, id: 970, actor: .player)
        XCTAssertTrue(e.run.standoffKowboyTurn, "the player's call resolved — he is up")
        safeCall(e, pile: 1, id: 971, actor: .kowboy)
        XCTAssertFalse(e.run.standoffKowboyTurn, "his call resolved — the player is up")
    }

    func testARefusedCallDoesNotPassTheTurn() {
        let e = standoffEngine()
        let drawn = e.deck.drawn()
        e.guess(0, .red)   // a colour call is refused in the duel
        XCTAssertEqual(e.deck.drawn(), drawn, "a refused call draws nothing")
        XCTAssertFalse(e.run.standoffKowboyTurn, "…and the turn stays with the player")
    }

    func testTheCallThatEndsTheDuelLeavesHimNoTurn() throws {
        let e = standoffEngine(data: try patchedData(killLimit: 1))
        kill(e, pile: 0, id: 972, actor: .player)
        XCTAssertNotEqual(e.status, "playing", "the limit ended the duel")
        XCTAssertFalse(e.run.standoffKowboyTurn, "no turn follows the end")
    }

    /// THE RESUME BUG: the app killed during the Kowboy's beat used to come
    /// back on the PLAYER's call — his move skipped, the player drawing
    /// twice in a row. The turn now restores with the rest of the deal, and
    /// his seeded choice replays identically.
    func testAKillDuringHisBeatResumesOnHisBeatWithTheSameMove() {
        let a = standoffEngine()
        safeCall(a, pile: 0, id: 973, actor: .player)
        guard a.status == "playing", a.run.standoffKowboyTurn else { return XCTFail("setup") }
        let blob = a.snapshot()          // what the save holds while he thinks
        let his = a.standoffKowboyChoice()

        let b = standoffEngine()
        XCTAssertTrue(b.restoreSnapshot(blob))
        XCTAssertTrue(b.run.standoffKowboyTurn, "the resumed duel is still waiting on him")
        let again = b.standoffKowboyChoice()
        XCTAssertEqual(his?.pile, again?.pile, "his pick replays from the saved RNG position")
        XCTAssertEqual(his?.call, again?.call)
    }

    func testAnOlderBlobWithoutTheTurnResumesOnThePlayersCall() {
        let a = standoffEngine()
        safeCall(a, pile: 0, id: 974, actor: .player)
        var blob = a.snapshot()
        guard var run = blob["run"]?.asObject else { return XCTFail("no run in the blob") }
        run["standoffKowboyTurn"] = nil
        blob["run"] = .object(run)
        let b = standoffEngine()
        XCTAssertTrue(b.restoreSnapshot(blob))
        XCTAssertFalse(b.run.standoffKowboyTurn)
    }

    func testAnOrdinaryDealNeverHandsTheKowboyATurn() {
        let e = GameEngine(deckSpecs: DeckManager.buildStandardDeck(), pileCount: 3,
                           runConfig: RunConfig(cols: [1, 1, 1]))
        e.start(seedOverride: 12345)
        e.startRun(pillars: [nil, nil, nil], bases: [nil, nil, nil], samePower: .some(nil))
        let top = e.board.top(0)!
        e.guess(0, top.value >= 8 ? .lower : .higher)
        XCTAssertFalse(e.run.standoffKowboyTurn)
    }
}
