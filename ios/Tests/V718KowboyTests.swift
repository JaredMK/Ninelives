import XCTest
@testable import GameCore

/// v7.18 — THE KOWBOY: his RED OR BLACK minigame as the engine plays it
/// (colour calls, the ending, the payout, the bare loadout, no curse
/// conversion) and the MYSTERY SIGHT pillar (every ? node revealed; +1 per
/// Just a Two resolved this climb). v7.21: he LEFT the mystery character
/// roll — he is a map-generation feature now (see V721BatchTests); the
/// character-roll tests here pin his absence from it.
final class V718KowboyTests: XCTestCase {

    private let data = GameData.shared

    private func campaign(seed: UInt32 = 4242, deck: String = "pink") -> CampaignState {
        let c = CampaignState(store: MemoryStore())
        c.setDeck(deck); c.setTier("regular"); c.setSeedOverride(seed); c.reset()
        return c
    }

    private func spec(_ id: Int, _ rank: Int, _ suit: String) -> CardSpec {
        CardSpec(id: id, suit: suit, originalRank: rank, currentRank: rank)
    }
    private func live(_ id: Int, _ rank: Int, _ suit: String, stickers: [String] = []) -> LiveCard {
        var s = spec(id, rank, suit)
        s.stickers = stickers.map { StickerRecord(type: $0) }
        return DeckManager.toCard(s, data: data)
    }

    /// The Kowboy's engine: his config, his bare loadout, his pile count.
    private func colorEngine(specs: [CardSpec]? = nil, seed: UInt32 = 12345) -> GameEngine {
        let layout = RedOrBlack.layout()
        let e = GameEngine(deckSpecs: specs ?? DeckManager.buildStandardDeck(), pileCount: layout.piles,
                           runConfig: RedOrBlack.runConfig(cols: layout.cols, noStickers: false))
        e.start(seedOverride: seed)
        e.startRun(pillars: RedOrBlack.emptyLoadout(layout), bases: RedOrBlack.emptyLoadout(layout),
                   samePower: .some(nil))
        return e
    }

    /// An ordinary three-pile deal, for the control cases.
    private func dealEngine() -> GameEngine {
        let e = GameEngine(deckSpecs: DeckManager.buildStandardDeck(), pileCount: 3,
                           runConfig: RunConfig(cols: [1, 1, 1]))
        e.start(seedOverride: 12345)
        e.startRun(pillars: [nil, nil, nil], bases: [nil, nil, nil], samePower: .some(nil))
        return e
    }

    // MARK: - The character roll (v7.21: he LEFT it — he is a map feature now)

    func testTheKowboyIsOutOfTheMysteryRoll() {
        XCTAssertEqual(MysteryConfig.characterKeys, ["oldJoker", "queen", "two"],
                       "v7.21: back to the pre-v7.18 three")
        XCTAssertNil(data.items.mystery.characterWeights["kowboy"])
        XCTAssertEqual(MysteryConfig.kowboyKeys, ["redOrBlack", "standoff", "callTheSuit", "blackjack", "insideOutside"],
                       "his games keep their canonical key list (the map node's roll)")
        for k in MysteryConfig.kowboyKeys {
            XCTAssertFalse(MysteryConfig.outcomeKeys.contains(k), "\(k) left the mystery outcome pool")
            XCTAssertNil(data.items.mystery.weights[k], "\(k) has no mystery weight")
            XCTAssertGreaterThan(data.items.mystery.kowboyGames[k] ?? 0, 0, "\(k) keeps a game weight")
        }
        let chance = data.items.mystery.kowboyDealChance
        XCTAssertGreaterThan(chance, 0); XCTAssertLessThan(chance, 1)
        XCTAssertEqual(data.items.mystery.redOrBlackPiles, 3)
        XCTAssertEqual(RedOrBlack.piles(), 3)
        XCTAssertEqual(RedOrBlack.layout().cols, [1, 1, 1], "one pile per column")
        // The key → character mapping survives (the map node's game roll, the
        // debug jumps and telemetry all read it).
        XCTAssertEqual(CampaignState.characterForKey("redOrBlack"), "kowboy")
        XCTAssertEqual(CampaignState.characterForKey("standoff"), "kowboy")
        XCTAssertEqual(CampaignState.characterForKey("callTheSuit"), "kowboy")
        XCTAssertEqual(CampaignState.characterForKey("coinBonus"), "queen")
        XCTAssertEqual(CampaignState.characterForKey("ambush"), "two")
    }

    func testTheSplitFollowsTheCharacterWeights() {
        let c = campaign()
        let cw = data.items.mystery.characterWeights
        let total = cw.values.reduce(0, +)
        var counts: [String: Int] = [:]
        let n = 3000
        for node in 0..<n {
            let who = c.mysteryCharacter(node)
            counts[who, default: 0] += 1
        }
        // The Old Joker rolls first on his own stream at his share; the rest
        // split queen | two by weight on the key stream. v7.21: NEVER him.
        XCTAssertEqual(counts["kowboy"] ?? 0, 0, "the mystery roll never deals the Kowboy anymore")
        let jokerShare = Double(counts["joker"] ?? 0) / Double(n)
        XCTAssertEqual(jokerShare, (cw["oldJoker"] ?? 0) / total, accuracy: 0.04, "the Joker keeps his share")
        let rest = Double(n - (counts["joker"] ?? 0))
        let restW = (cw["queen"] ?? 0) + (cw["two"] ?? 0)
        for (who, key) in [("queen", "queen"), ("two", "two")] {
            XCTAssertEqual(Double(counts[who] ?? 0) / rest, (cw[key] ?? 0) / restW, accuracy: 0.04,
                           "\(who): the split follows characterWeights")
        }
    }

    func testTheRollIsDeterministicAndNeverHim() {
        let a = campaign(), b = campaign()
        for node in 0..<400 {
            XCTAssertEqual(a.rollMysteryEvent(node), b.rollMysteryEvent(node), "node \(node)")
            XCTAssertFalse(MysteryConfig.kowboyKeys.contains(a.rollMysteryEvent(node)),
                           "node \(node): his games never roll as mystery outcomes")
        }
        // A debug-armed key still names him (the debug jumps ride this).
        a.debugForceMystery("redOrBlack")
        XCTAssertEqual(a.mysteryCharacter(1), "kowboy")
        a.debugForceMystery(nil)
    }

    func testHisOutcomeAppliesNothingUpFront() {
        let c = campaign()
        c.addCoins(9)
        let deckBefore = c.getRunDeck().map(\.id)
        let o = c.applyMysteryEvent("redOrBlack", nodeId: 3)
        XCTAssertEqual(o?.key, "redOrBlack")
        XCTAssertEqual(o?.ambushPiles, 3, "the invitation carries his pile count")
        XCTAssertEqual(o?.good, true, "his rim is the good one — he only pays")
        XCTAssertEqual(c.getCoins(), 9, "no coins move until the game ends")
        XCTAssertEqual(c.getRunDeck().map(\.id), deckBefore, "the deck is untouched")
    }

    // MARK: - RED OR BLACK in the engine

    func testRedAndBlackResolveByTheDrawnCardsColour() {
        let e = colorEngine()
        e.debug.setNextCardObj(live(901, 7, "♥"))
        e.guess(0, .red)
        XCTAssertTrue(e.board.isActive(0), "a ♥ on RED survives")
        XCTAssertEqual(e.run.correctGuesses, 1)
        e.debug.setNextCardObj(live(902, 7, "♦"))
        e.guess(0, .black)
        XCTAssertFalse(e.board.isActive(0), "a ♦ on BLACK kills the pile")
        e.debug.setNextCardObj(live(903, 3, "♠"))
        e.guess(1, .black)
        XCTAssertTrue(e.board.isActive(1), "a ♠ on BLACK survives")
        e.debug.setNextCardObj(live(904, 12, "♣"))
        e.guess(1, .red)
        XCTAssertFalse(e.board.isActive(1), "a ♣ on RED kills the pile")
        XCTAssertEqual(e.run.totalGuesses, 4)
        XCTAssertEqual(e.run.correctGuesses, 2)
    }

    func testRankIsIrrelevantToAColourCall() {
        // Same rank, same suit as the top: RED on a red card is simply correct.
        let e = colorEngine()
        let top = e.board.top(2)!
        e.debug.setNextCardObj(live(905, top.value, top.red ? "♥" : "♠"))
        e.guess(2, top.red ? .red : .black)
        XCTAssertTrue(e.board.isActive(2), "the colour matched — rank never enters it")
    }

    func testAJokerIsSafeOnEitherColour() {
        let e = colorEngine()
        e.debug.setNextCardObj(DeckManager.toCard(CardSpec.joker(id: 950), data: data))
        e.guess(0, .black)
        XCTAssertTrue(e.board.isActive(0), "a ★ has no colour — never wrong")
        e.debug.setNextCardObj(DeckManager.toCard(CardSpec.joker(id: 951), data: data))
        e.guess(0, .red)
        XCTAssertTrue(e.board.isActive(0))
        XCTAssertEqual(e.run.correctGuesses, 2)
    }

    func testDirectionalCallsAreRefusedInHisGameAndColourCallsInADeal() {
        let e = colorEngine()
        let drawn = e.deck.drawn()
        for g in [Guess.higher, .lower, .same] { e.guess(0, g) }
        XCTAssertEqual(e.run.totalGuesses, 0, "Higher/Lower/Same do nothing in RED OR BLACK")
        XCTAssertEqual(e.deck.drawn(), drawn, "…and consume no draw")
        XCTAssertTrue(e.board.isActive(0))

        let d = dealEngine()
        let dDrawn = d.deck.drawn()
        d.guess(0, .red); d.guess(0, .black)
        XCTAssertEqual(d.run.totalGuesses, 0, "a colour call does nothing in an ordinary deal")
        XCTAssertEqual(d.deck.drawn(), dDrawn)
        XCTAssertFalse(Guess.higher.isColorCall); XCTAssertTrue(Guess.red.isColorCall)
    }

    func testTheLastPileDyingEndsTheGameAsACompletionNotALoss() {
        let e = colorEngine()
        var won = 0, lost = 0
        e.on { ev in
            if case .won = ev { won += 1 }
            if case .lost = ev { lost += 1 }
        }
        // Three deaths: a black card called RED on every pile.
        for i in 0..<3 {
            XCTAssertEqual(e.status, "playing")
            e.debug.setNextCardObj(live(960 + i, 9, "♠"))
            e.guess(i, .red)
            XCTAssertFalse(e.board.isActive(i))
        }
        XCTAssertEqual(e.board.aliveCount(), 0)
        XCTAssertEqual(e.status, "won", "all three dead = the game is OVER, reported as a completion")
        XCTAssertEqual(e.run.result, "win")
        XCTAssertEqual(won, 1); XCTAssertEqual(lost, 0)
        // Every pile kept its two cards (the deal's top + its killer).
        XCTAssertEqual(e.pileCardCounts(), [2, 2, 2])
        XCTAssertEqual(e.largestPileCount(), 2)

        // Control: the same three deaths in an ordinary deal ARE a loss.
        let d = dealEngine()
        var dLost = 0
        d.on { if case .lost = $0 { dLost += 1 } }
        for i in 0..<3 {
            let top = d.board.top(i)!
            d.debug.setNextCardObj(live(970 + i, top.value == 14 ? 13 : 14, "♠"))
            d.guess(i, top.value == 14 ? .higher : .lower)
        }
        XCTAssertEqual(d.status, "lost"); XCTAssertEqual(dLost, 1)
    }

    func testAnEmptyDeckAlsoEndsTheGame() {
        let e = colorEngine()
        e.debug.trimDeck(to: 1)
        let next = e.deck.peekAll().first!
        e.guess(0, next.red ? .red : .black)
        XCTAssertTrue(e.board.isActive(0))
        XCTAssertTrue(e.deck.isEmpty)
        XCTAssertEqual(e.status, "won", "the deck ran out with piles alive — the game ends")
    }

    func testThePayoutIsTheLargestPileDeadOrAlive() {
        let e = colorEngine()
        // Pile 0 grows to 5 cards (1 dealt + 4 red landings), then dies (6).
        for i in 0..<4 {
            e.debug.setNextCardObj(live(980 + i, 5 + i, "♦"))
            e.guess(0, .red)
        }
        XCTAssertEqual(e.pileCardCounts()[0], 5)
        e.debug.setNextCardObj(live(990, 8, "♣"))
        e.guess(0, .red)
        XCTAssertFalse(e.board.isActive(0))
        XCTAssertEqual(e.pileCardCounts()[0], 6, "the dead pile keeps its cards, killer included")
        // Pile 1 grows to 3 and stays alive; pile 2 dies at 2.
        for i in 0..<2 {
            e.debug.setNextCardObj(live(991 + i, 4, "♠"))
            e.guess(1, .black)
        }
        e.debug.setNextCardObj(live(995, 4, "♥"))
        e.guess(2, .black)
        XCTAssertEqual(e.pileCardCounts(), [6, 3, 2])
        XCTAssertEqual(e.largestPileCount(), 6)
        // v7.32: the SECOND biggest pile pays — dead or alive, never the sum.
        XCTAssertEqual(e.secondLargestPileCount(), 3)
        XCTAssertEqual(RedOrBlack.payout(pileCardCounts: e.pileCardCounts()), 3,
                       "the SECOND biggest pile — not the biggest, not the alive one, not the sum")
        XCTAssertEqual(RedOrBlack.payout(pileCardCounts: []), 0)
    }

    func testHisConfigIsBareNoShieldNoPowerNoItems() {
        let cfg = RedOrBlack.runConfig(cols: [1, 1, 1], noStickers: true)
        XCTAssertTrue(cfg.redOrBlack)
        XCTAssertFalse(cfg.sameCharge, "the Same Shield is INACTIVE in his game")
        XCTAssertNil(cfg.samePower, "no Same-Power")
        XCTAssertTrue(cfg.noStickers, "the deck's own sticker rule still rides")
        XCTAssertFalse(cfg.isAmbush); XCTAssertFalse(cfg.isBoss)
        XCTAssertTrue(cfg.shopRolls.isEmpty); XCTAssertTrue(cfg.pillarRankVariants.isEmpty)
        let layout = RedOrBlack.layout()
        XCTAssertEqual(RedOrBlack.emptyLoadout(layout).count, layout.cols.count)
        XCTAssertTrue(RedOrBlack.emptyLoadout(layout).allSatisfy { $0 == nil }, "no Pillar, no Base")
        let e = colorEngine()
        XCTAssertFalse(e.sameCharge)
        XCTAssertNil(e.run.samePower)
        XCTAssertTrue((e.run.pillars ?? []).allSatisfy { $0 == nil })
        XCTAssertTrue((e.run.bases ?? []).allSatisfy { $0 == nil })
        XCTAssertEqual(e.pillarPayout().bonus, 0, "nothing pays at the end but the pile")
        // Same can't even be called, so the shield can never charge mid-game.
        e.guess(0, .same)
        XCTAssertFalse(e.sameCharge)
    }

    func testAKillingCarrierNeverConvertsToACurseInHisGame() {
        guard let flagged = data.stickerTypes.all().first(where: {
            $0.raw["killCurse"]?.asBool == true && !$0.cursed && !$0.inactive
        }) else { return XCTFail("no killCurse sticker in the registry") }
        // His game: a stickered black card called RED kills pile 0.
        let e = colorEngine()
        let carrier = live(1001, 6, "♠", stickers: [flagged.id])
        e.debug.setNextCardObj(carrier)
        e.guess(0, .red)
        XCTAssertFalse(e.board.isActive(0), "the carrier killed its pile")
        XCTAssertEqual(carrier.stickers.map(\.type), [flagged.id],
                       "\(flagged.id) is still \(flagged.id) — no conversion in RED OR BLACK")
        XCTAssertFalse(carrier.stickers.contains { data.stickerTypes.get($0.type)?.cursed == true })

        // Control: the same kill in an ordinary deal converts it.
        let d = dealEngine()
        let top = d.board.top(0)!
        let control = live(1002, top.value == 14 ? 13 : 14, "♠", stickers: [flagged.id])
        d.debug.setNextCardObj(control)
        d.guess(0, top.value == 14 ? .higher : .lower)
        XCTAssertFalse(d.board.isActive(0), "control: the carrier killed its pile")
        XCTAssertTrue(control.stickers.contains { data.stickerTypes.get($0.type)?.cursed == true },
                      "control: an ordinary deal converts the kill")
    }

    // MARK: - MYSTERY SIGHT

    private var sight: ItemDef { data.pillarTypes.get("mysterySight")! }

    func testMysterySightValidatesAsAMetaPillarOnTheFlatScheme() {
        XCTAssertEqual(sight.kind, "meta")
        XCTAssertEqual(sight.effect, "mysterySight")
        XCTAssertEqual(sight.tier, "uncommon")
        XCTAssertEqual(sight.legacyPrice ?? sight.price, 6, "the flat scheme's price rides priceV1 since v7.33")
        XCTAssertEqual(sight.value, 1)
        XCTAssertFalse(sight.inactive)
        XCTAssertTrue(sight.descriptionMarkup.contains("[[dealEnd|At deal end]]"), "house style: the deal-end keyword")
        XCTAssertTrue(sight.description.contains("Just a Two"))
        XCTAssertEqual(sight.descriptionMarkup.components(separatedBy: "\n").count, 2, "two rows: the reveal, the payout")
    }

    func testMysterySightRevealsEveryMysteryNodeAndSupersedesTheDebugRoll() {
        var checkedNodes = 0
        var debugHidden = 0, debugShown = 0
        for seed: UInt32 in [7, 41, 909, 4242, 1_000_003] {
            let c = campaign(seed: seed)
            c.startNewRun()
            let mysteries = (c.runMap?.nodes ?? []).filter { $0.type == "mystery" }
            guard !mysteries.isEmpty else { continue }
            // Bare: nothing reveals.
            XCTAssertTrue(mysteries.allSatisfy { c.mysteryRevealCharacter($0) == nil }, "seed \(seed): bare map keeps every secret")
            // The debug experiment alone: SOME reveal (seeded), not all.
            c.setDebugMysteryReveal(true)
            for n in mysteries { if c.mysteryRevealCharacter(n) == nil { debugHidden += 1 } else { debugShown += 1 } }
            c.setDebugMysteryReveal(false)
            // The pillar: EVERY mystery node names its character, and it is
            // exactly who would take the node.
            c.pillarInventory["mysterySight", default: 0] += 1
            c.setColumnPillar(col: 1, typeId: "mysterySight")
            XCTAssertTrue(c.mysterySightEquipped())
            for n in mysteries {
                let who = c.mysteryRevealCharacter(n)
                XCTAssertNotNil(who, "seed \(seed) node \(n.id): the pillar reveals every ? node")
                XCTAssertTrue(["joker", "queen", "two", "kowboy"].contains(who ?? ""), "seed \(seed): \(who ?? "nil")")
                XCTAssertEqual(who, c.mysteryCharacter(n.id), "seed \(seed) node \(n.id): the reveal IS the arrival's roll")
                checkedNodes += 1
            }
            // Pillar + debug toggle: still every node (the pillar supersedes).
            c.setDebugMysteryReveal(true)
            XCTAssertTrue(mysteries.allSatisfy { c.mysteryRevealCharacter($0) != nil }, "seed \(seed): the pillar outranks the 50% roll")
            c.setDebugMysteryReveal(false)
            // A non-mystery node never reveals anything, pillar or not.
            if let deal = c.runMap?.nodes.first(where: { $0.type == "deal" }) {
                XCTAssertNil(c.mysteryRevealCharacter(deal))
            }
        }
        XCTAssertGreaterThan(checkedNodes, 5, "the seeds produced mystery nodes to check")
        XCTAssertGreaterThan(debugHidden, 0, "the debug roll alone still hides some")
        XCTAssertGreaterThan(debugShown, 0, "…and shows some")
    }

    func testTheTwoCounterCountsOnlyResolvedTwoNodes() {
        let c = campaign()
        c.startNewRun()
        XCTAssertEqual(c.twosResolved, 0)
        // A Two takes node 5: nothing counts until that node CLEARS.
        c.noteTwoEncounter(5)
        XCTAssertEqual(c.twosResolved, 0, "an encounter in progress is not resolved")
        XCTAssertTrue(c.markNodeCleared(7))
        XCTAssertEqual(c.twosResolved, 0, "some other node clearing counts nothing")
        XCTAssertTrue(c.markNodeCleared(5))
        XCTAssertEqual(c.twosResolved, 1, "his node cleared — resolved")
        XCTAssertFalse(c.markNodeCleared(5))
        XCTAssertEqual(c.twosResolved, 1, "a re-clear never double counts")
        XCTAssertNil(c.twoEncounterNodeId)
        // A node the Two never took (a Queen, the Kowboy, a Bouncer turn-away
        // — none of them call noteTwoEncounter) clears without counting.
        XCTAssertTrue(c.markNodeCleared(8))
        XCTAssertEqual(c.twosResolved, 1)
        // An encounter survives a save mid-way (an ambush killed and resumed)
        // and resolves on the restored side.
        c.noteTwoEncounter(9)
        let c2 = CampaignState(store: MemoryStore())
        XCTAssertTrue(c2.restore(c.serialize()))
        XCTAssertEqual(c2.twosResolved, 1)
        XCTAssertEqual(c2.twoEncounterNodeId, 9)
        XCTAssertTrue(c2.markNodeCleared(9))
        XCTAssertEqual(c2.twosResolved, 2)
        // A new climb starts the count over.
        c2.startNewRun()
        XCTAssertEqual(c2.twosResolved, 0)
        XCTAssertNil(c2.twoEncounterNodeId)
    }

    func testMysterySightPaysPerResolvedTwoAtDealEnd() {
        func engine(twos: Int?) -> GameEngine {
            let e = GameEngine(deckSpecs: DeckManager.buildStandardDeck(), pileCount: 9,
                               runConfig: RunConfig(cols: [3, 3, 3]))
            e.start(seedOverride: 12345)
            e.startRun(pillars: ["mysterySight", nil, nil], bases: [nil, nil, nil], samePower: .some(nil))
            if let twos { e.twosResolvedProvider = { twos } }
            return e
        }
        let three = engine(twos: 3).pillarPayout()
        XCTAssertEqual(three.bonus, 3, "+1 per resolved Two")
        XCTAssertEqual(three.lines.count, 1)
        XCTAssertEqual(three.lines.first?.label, sight.label)
        XCTAssertEqual(three.lines.first?.amount, 3)
        XCTAssertEqual(three.lines.first?.col, 0)
        XCTAssertEqual(engine(twos: 1).pillarPayout().lines.first?.detail, "1 Just a Two resolved")
        XCTAssertEqual(engine(twos: 0).pillarPayout().bonus, 0, "nothing resolved — no line")
        XCTAssertTrue(engine(twos: 0).pillarPayout().lines.isEmpty)
        XCTAssertEqual(engine(twos: nil).pillarPayout().bonus, 0, "unwired (bare engine, Zen) pays nothing")
        // …and the campaign's own counter is what the flow wires in.
        let c = campaign(); c.startNewRun()
        c.noteTwoEncounter(3); _ = c.markNodeCleared(3)
        c.noteTwoEncounter(4); _ = c.markNodeCleared(4)
        let wired = engine(twos: nil)
        wired.twosResolvedProvider = { [c] in c.twosResolved }
        XCTAssertEqual(wired.pillarPayout().bonus, 2)
    }
}
