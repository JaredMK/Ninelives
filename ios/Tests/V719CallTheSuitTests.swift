import XCTest
@testable import GameCore

/// v7.19 — CALL THE SUIT: the Kowboy's third game. Four piles, every call
/// names the EXACT SUIT of the next card (♠♥♦♣), played until every pile is
/// dead — Red or Black's shape on the suit axis, paying `payoutMult` × the
/// LARGEST pile's card count. Same bare-loadout / no-curse-conversion /
/// no-durable-write contract as his other games (the flow's half of that
/// contract is app-target code; what pins here is the engine's).
final class V719CallTheSuitTests: XCTestCase {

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

    /// His game's engine: his config, his bare loadout, his pile count.
    private func suitEngine(specs: [CardSpec]? = nil, seed: UInt32 = 12345) -> GameEngine {
        let layout = CallTheSuit.layout()
        let e = GameEngine(deckSpecs: specs ?? DeckManager.buildStandardDeck(), pileCount: layout.piles,
                           runConfig: CallTheSuit.runConfig(cols: layout.cols, noStickers: false))
        e.start(seedOverride: seed)
        e.startRun(pillars: CallTheSuit.emptyLoadout(layout), bases: CallTheSuit.emptyLoadout(layout),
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

    // MARK: - The config + the pool

    func testCallTheSuitHasAWeightAConfigAndHisPool() {
        XCTAssertEqual(MysteryConfig.kowboyKeys, ["redOrBlack", "standoff", "callTheSuit", "blackjack", "insideOutside"])
        // v7.21: his games left the mystery outcome pool — the weight lives
        // in mystery.kowboy.games now (the map node's game roll).
        XCTAssertFalse(MysteryConfig.outcomeKeys.contains("callTheSuit"))
        XCTAssertGreaterThan(data.items.mystery.kowboyGames["callTheSuit"] ?? 0, 0)
        let cfg = data.items.mystery.callTheSuit
        XCTAssertEqual(cfg.piles, 4)
        XCTAssertEqual(cfg.payoutMult, 2)
        XCTAssertEqual(CallTheSuit.piles(), 4)
        XCTAssertEqual(CallTheSuit.payoutMult(), 2)
        XCTAssertEqual(CallTheSuit.layout().piles, 4)
        XCTAssertEqual(CallTheSuit.layout().cols, [1, 2, 1], "four piles over the balanced split")
        XCTAssertEqual(CampaignState.characterForKey("callTheSuit"), "kowboy")
    }

    func testHisOutcomeAppliesNothingUpFront() {
        let c = campaign()
        c.addCoins(9)
        let deckBefore = c.getRunDeck().map(\.id)
        let o = c.applyMysteryEvent("callTheSuit", nodeId: 3)
        XCTAssertEqual(o?.key, "callTheSuit")
        XCTAssertEqual(o?.title, "Call the Suit")
        XCTAssertEqual(o?.ambushPiles, 4, "the invitation carries his pile count")
        XCTAssertEqual(o?.good, true, "his rim is the good one — he only pays")
        XCTAssertEqual(c.getCoins(), 9, "no coins move until the game ends")
        XCTAssertEqual(c.getRunDeck().map(\.id), deckBefore, "the deck is untouched")
    }

    // MARK: - The rules switch

    func testAllFourSuitCallsResolveByTheDrawnCardsSuit() {
        let e = suitEngine()
        let calls: [(String, Guess)] = [("♠", .spades), ("♥", .hearts), ("♦", .diamonds), ("♣", .clubs)]
        // Each suit, called right, survives its pile.
        for (i, (suit, call)) in calls.enumerated() {
            e.debug.setNextCardObj(live(900 + i, 5 + i, suit))
            e.guess(i, call)
            XCTAssertTrue(e.board.isActive(i), "a \(suit) on the \(call.rawValue) call survives")
        }
        XCTAssertEqual(e.run.correctGuesses, 4)
        // …and called WRONG, kills it.
        for (i, (suit, _)) in calls.enumerated() {
            let wrong = calls.first { $0.0 != suit }!.1
            e.debug.setNextCardObj(live(910 + i, 9, suit))
            e.guess(i, wrong)
            XCTAssertFalse(e.board.isActive(i), "a \(suit) on the \(wrong.rawValue) call kills the pile")
        }
        XCTAssertEqual(e.run.totalGuesses, 8)
        XCTAssertEqual(e.run.correctGuesses, 4)
    }

    func testRankAndColourAreIrrelevantToASuitCall() {
        // A ♥ the same rank as the top, called HEARTS: simply correct — the
        // rank never enters it, and the OTHER red suit would have killed.
        let e = suitEngine()
        let top = e.board.top(0)!
        e.debug.setNextCardObj(live(920, top.value, "♥"))
        e.guess(0, .hearts)
        XCTAssertTrue(e.board.isActive(0), "the suit matched — rank never enters it")
        e.debug.setNextCardObj(live(921, top.value, "♦"))
        e.guess(0, .hearts)
        XCTAssertFalse(e.board.isActive(0), "same colour, wrong suit — dead")
    }

    func testAJokerOrBlankIsSafeOnEverySuitCall() {
        let e = suitEngine()
        e.debug.setNextCardObj(DeckManager.toCard(CardSpec.joker(id: 950), data: data))
        e.guess(0, .spades)
        XCTAssertTrue(e.board.isActive(0), "a ★ has no suit — never wrong")
        e.debug.setNextCardObj(DeckManager.toCard(CardSpec.blank(id: 951), data: data))
        e.guess(0, .clubs)
        XCTAssertTrue(e.board.isActive(0), "a ∅ has no suit — never wrong")
        e.debug.setNextCardObj(DeckManager.toCard(CardSpec.joker(id: 952), data: data))
        e.guess(0, .diamonds)
        XCTAssertTrue(e.board.isActive(0))
        e.debug.setNextCardObj(DeckManager.toCard(CardSpec.blank(id: 953), data: data))
        e.guess(0, .hearts)
        XCTAssertTrue(e.board.isActive(0))
        XCTAssertEqual(e.run.correctGuesses, 4)
    }

    func testOnlySuitCallsAreLegalInHisGameAndSuitCallsOnlyThere() {
        let e = suitEngine()
        let drawn = e.deck.drawn()
        for g in [Guess.higher, .lower, .same, .red, .black] { e.guess(0, g) }
        XCTAssertEqual(e.run.totalGuesses, 0, "Higher/Lower/Same/Red/Black do nothing in CALL THE SUIT")
        XCTAssertEqual(e.deck.drawn(), drawn, "…and consume no draw")
        XCTAssertTrue(e.board.isActive(0))

        let d = dealEngine()
        let dDrawn = d.deck.drawn()
        for g in [Guess.spades, .hearts, .diamonds, .clubs] { d.guess(0, g) }
        XCTAssertEqual(d.run.totalGuesses, 0, "a suit call does nothing in an ordinary deal")
        XCTAssertEqual(d.deck.drawn(), dDrawn)
        XCTAssertFalse(Guess.higher.isSuitCall); XCTAssertTrue(Guess.spades.isSuitCall)
        XCTAssertFalse(Guess.red.isSuitCall); XCTAssertFalse(Guess.spades.isColorCall)
    }

    // MARK: - The ending + the payout

    func testTheLastPileDyingEndsTheGameAsACompletionNotALoss() {
        let e = suitEngine()
        var won = 0, lost = 0
        e.on { ev in
            if case .won = ev { won += 1 }
            if case .lost = ev { lost += 1 }
        }
        // Four deaths: a ♦ called SPADES on every pile.
        for i in 0..<4 {
            XCTAssertEqual(e.status, "playing")
            e.debug.setNextCardObj(live(960 + i, 9, "♦"))
            e.guess(i, .spades)
            XCTAssertFalse(e.board.isActive(i))
        }
        XCTAssertEqual(e.board.aliveCount(), 0)
        XCTAssertEqual(e.status, "won", "all four dead = the game is OVER, reported as a completion")
        XCTAssertEqual(e.run.result, "win")
        XCTAssertEqual(won, 1); XCTAssertEqual(lost, 0)
        // Every pile kept its two cards (the deal's top + its killer), and the
        // payout reads the data knobs: payoutMult × the largest pile.
        XCTAssertEqual(e.pileCardCounts(), [2, 2, 2, 2])
        XCTAssertEqual(e.largestPileCount(), 2)
        let cfg = data.items.mystery.callTheSuit
        XCTAssertEqual(CallTheSuit.payout(pileCardCounts: e.pileCardCounts()),
                       cfg.payoutMult * e.largestPileCount())
        XCTAssertEqual(CallTheSuit.payout(pileCardCounts: e.pileCardCounts()), 4,
                       "2 coins per card × the 2-card largest pile")
        XCTAssertEqual(CallTheSuit.payout(pileCardCounts: []), 0)

        // Control: the same four deaths in an ordinary deal ARE a loss.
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

    func testThePayoutIsTheMultiplierTimesTheLargestPileDeadOrAlive() {
        let e = suitEngine()
        // Pile 0 grows to 5 cards (1 dealt + 4 ♥ landings), then dies (6).
        for i in 0..<4 {
            e.debug.setNextCardObj(live(980 + i, 5 + i, "♥"))
            e.guess(0, .hearts)
        }
        XCTAssertEqual(e.pileCardCounts()[0], 5)
        e.debug.setNextCardObj(live(990, 8, "♣"))
        e.guess(0, .hearts)
        XCTAssertFalse(e.board.isActive(0))
        XCTAssertEqual(e.pileCardCounts()[0], 6, "the dead pile keeps its cards, killer included")
        XCTAssertEqual(CallTheSuit.payout(pileCardCounts: e.pileCardCounts()),
                       CallTheSuit.payoutMult() * 6,
                       "the LARGEST pile × the multiplier — not the alive one, not the sum")
    }

    func testAnEmptyDeckAlsoEndsTheGame() {
        let e = suitEngine()
        e.debug.trimDeck(to: 1)
        let next = e.deck.peekAll().first!
        let call: Guess = next.suit == "♠" ? .spades
            : next.suit == "♥" ? .hearts
            : next.suit == "♦" ? .diamonds : .clubs
        e.guess(0, next.joker || next.blank ? .spades : call)
        XCTAssertTrue(e.board.isActive(0))
        XCTAssertTrue(e.deck.isEmpty)
        XCTAssertEqual(e.status, "won", "the deck ran out with piles alive — the game ends")
    }

    // MARK: - The Kowboy's rules of the table

    func testHisConfigIsBareNoShieldNoPowerNoItems() {
        let cfg = CallTheSuit.runConfig(cols: [2, 2], noStickers: true)
        XCTAssertTrue(cfg.callTheSuit)
        XCTAssertFalse(cfg.redOrBlack); XCTAssertFalse(cfg.standoff)
        XCTAssertFalse(cfg.sameCharge, "the Same Shield is INACTIVE in his game")
        XCTAssertNil(cfg.samePower, "no Same-Power")
        XCTAssertTrue(cfg.noStickers, "the deck's own sticker rule still rides")
        XCTAssertFalse(cfg.isAmbush); XCTAssertFalse(cfg.isBoss)
        XCTAssertTrue(cfg.shopRolls.isEmpty); XCTAssertTrue(cfg.pillarRankVariants.isEmpty)
        let layout = CallTheSuit.layout()
        XCTAssertEqual(CallTheSuit.emptyLoadout(layout).count, layout.cols.count)
        XCTAssertTrue(CallTheSuit.emptyLoadout(layout).allSatisfy { $0 == nil }, "no Pillar, no Base")
        let e = suitEngine()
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
        // His game: a stickered ♠ called HEARTS kills pile 0.
        let e = suitEngine()
        var conversions = 0
        e.on { if case .stickerConverted = $0 { conversions += 1 } }
        let carrier = live(1001, 6, "♠", stickers: [flagged.id])
        e.debug.setNextCardObj(carrier)
        e.guess(0, .hearts)
        XCTAssertFalse(e.board.isActive(0), "the carrier killed its pile")
        XCTAssertEqual(conversions, 0, "no conversion EVENT in CALL THE SUIT — no durable write to ride")
        XCTAssertEqual(carrier.stickers.map(\.type), [flagged.id],
                       "\(flagged.id) is still \(flagged.id) — no conversion in CALL THE SUIT")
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

    // MARK: - The swipe mapping (the app rule, restated independently)

    /// Re-implements the APP rule so the test states it independently of the
    /// app-target code it checks (`DealViewController.suitCallDirection`,
    /// outside this bundle). dy UP-positive, same dead-zone and dominant-axis
    /// grammar as the deal's `direction`:
    ///   max(|dx|,|dy|) < 26 → nil · |dx| > |dy| → right = ♣ / left = ♠
    ///   · else dy > 0 → ♥ / else ♦ (an exact diagonal resolves VERTICAL)
    private func suitSwipe(dx: CGFloat, dy: CGFloat) -> Guess? {
        let adx = abs(dx), ady = abs(dy)
        if max(adx, ady) < 26 { return nil }
        if adx > ady { return dx > 0 ? .clubs : .spades }
        return dy > 0 ? .hearts : .diamonds
    }

    func testSuitSwipeMappingUpHeartsDownDiamondsLeftSpadesRightClubs() {
        XCTAssertEqual(suitSwipe(dx: 0, dy: 40), .hearts, "up = ♥")
        XCTAssertEqual(suitSwipe(dx: 0, dy: -40), .diamonds, "down = ♦")
        XCTAssertEqual(suitSwipe(dx: -40, dy: 0), .spades, "left = ♠")
        XCTAssertEqual(suitSwipe(dx: 40, dy: 0), .clubs, "right = ♣")
        XCTAssertEqual(suitSwipe(dx: 30, dy: 40), .hearts, "mostly-up arms ♥")
        XCTAssertEqual(suitSwipe(dx: 30, dy: -40), .diamonds, "mostly-down arms ♦")
        XCTAssertEqual(suitSwipe(dx: -40, dy: 30), .spades, "mostly-left arms ♠")
        XCTAssertEqual(suitSwipe(dx: 40, dy: -30), .clubs, "mostly-right arms ♣")
    }

    func testSuitSwipeKeepsTheDealGrammar() {
        XCTAssertNil(suitSwipe(dx: 0, dy: 25.9), "the 26pt dead-zone still cancels")
        XCTAssertNil(suitSwipe(dx: 25.9, dy: 0), "…on both axes")
        XCTAssertEqual(suitSwipe(dx: 0, dy: 26), .hearts, "26 arms; 25.9 does not")
        XCTAssertEqual(suitSwipe(dx: 26, dy: 0), .clubs)
        // A perfect diagonal falls through to VERTICAL, exactly like the deal
        // (and like the colour deal): |dx| > |dy| fails, the vertical arm wins.
        XCTAssertEqual(suitSwipe(dx: 40, dy: 40), .hearts, "an exact diagonal is vertical")
        XCTAssertEqual(suitSwipe(dx: -40, dy: -40), .diamonds)
    }
}
