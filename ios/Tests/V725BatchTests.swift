import XCTest
@testable import GameCore

/// v7.25 — THE KOWBOY's TABLE GAMES rebuilt on the deal board (Blackjack
/// continuous with a reshuffling deck; Inside or Outside with the gap on
/// the outer piles and ties inside), the Odds Assist blackout across his
/// games, NO curse conversion in any of the five, Ward un-cursable, the
/// Commons pair's log + live render, and the Copier's replacement pick.
final class V725BatchTests: XCTestCase {
    private let data = GameData.shared

    private func spec(_ id: Int, _ rank: Int, _ suit: String = "♠",
                      _ stickers: [String] = []) -> CardSpec { IV.spec(id, rank, suit, stickers) }
    private func live(_ id: Int, _ rank: Int, _ suit: String = "♠", stickers: [String] = []) -> LiveCard {
        var s = spec(id, rank, suit)
        s.stickers = stickers.map { StickerRecord(type: $0) }
        return DeckManager.toCard(s, data: data)
    }
    private func campaign(seed: UInt32 = 4242) -> CampaignState {
        let c = CampaignState(store: MemoryStore())
        c.setDeck("pink"); c.setTier("regular"); c.setSeedOverride(seed); c.reset()
        return c
    }

    /// His blackjack table: the 5×2 slot board, his bare loadout.
    private func blackjackEngine(specs: [CardSpec]? = nil, seed: UInt32 = 12345) -> GameEngine {
        let layout = Blackjack.layout()
        let e = GameEngine(deckSpecs: specs ?? DeckManager.buildStandardDeck(), pileCount: layout.piles,
                           runConfig: Blackjack.runConfig(cols: layout.cols, noStickers: false))
        e.start(seedOverride: seed)
        e.startRun(pillars: Blackjack.emptyLoadout(layout), bases: Blackjack.emptyLoadout(layout),
                   samePower: .some(nil))
        return e
    }
    /// His gap table: lo · (empty) · hi.
    private func inOutEngine(specs: [CardSpec]? = nil, seed: UInt32 = 12345) -> GameEngine {
        let layout = InsideOutside.layout()
        let e = GameEngine(deckSpecs: specs ?? DeckManager.buildStandardDeck(), pileCount: layout.piles,
                           runConfig: InsideOutside.runConfig(cols: layout.cols, noStickers: false))
        e.start(seedOverride: seed)
        e.startRun(pillars: InsideOutside.emptyLoadout(layout), bases: InsideOutside.emptyLoadout(layout),
                   samePower: .some(nil))
        return e
    }
    /// Every card the engine holds anywhere — the "nothing leaves" ledger.
    private func cardsEverywhere(_ e: GameEngine) -> Int {
        e.deck.remaining() + e.board.piles.reduce(0) { $0 + $1.cards.count } + e.run.tableDiscard.count
    }
    /// The autopilot hand: hit under 17, stand, then walk his draws.
    private func playBlackjackHand(_ e: GameEngine) {
        while e.status == "playing", e.run.tablePhase == "player" {
            if e.blackjackPlayerValue < 17 { e.blackjackHit() } else { e.blackjackStand() }
        }
        while e.status == "playing", e.run.tablePhase == "dealer" { _ = e.blackjackDealerStep() }
    }

    // MARK: - 2/3. Blackjack on the board, continuous

    func testBlackjackOpensOnTheBoardWithAHoleCard() {
        let e = blackjackEngine()
        XCTAssertTrue(e.runConfig.blackjack)
        XCTAssertEqual(e.board.size, Blackjack.columns * 2, "five columns, his row and yours")
        XCTAssertEqual(e.blackjackPlayerHand.count, 2, "you: two up")
        XCTAssertEqual(e.blackjackDealerHand.count, 2, "him: one up, one hole")
        XCTAssertTrue(e.run.bjHoleHidden)
        XCTAssertEqual(e.blackjackDealerShownValue, Blackjack.handValue([e.blackjackDealerHand[0]]),
                       "his shown total counts the up card only")
        XCTAssertEqual(e.run.tablePhase, "player")
        XCTAssertEqual(e.deck.remaining(), 52 - 4, "the four cards came off the deck")
        // No bet anywhere: the engine has no stake to refuse.
        XCTAssertEqual(e.run.tableWins, 0)
        // Higher/Lower/Same are refused outright — the slabs are HIT / STAY.
        e.guess(1, .higher)
        XCTAssertEqual(e.run.totalGuesses, 0, "no ordinary calls at his table")
    }

    func testBlackjackPlaysHandAfterHandUntilTheFirstLossAndPaysOnePerWin() {
        var sawWin = false, sawPush = false, sawMultiHandGame = false
        for seed: UInt32 in 1...60 {
            let e = blackjackEngine(seed: seed)
            var wins = 0, pushes = 0, losses = 0
            e.on { ev in
                if case .tableHandOver(let r, _, _) = ev {
                    switch r { case .win: wins += 1; case .push: pushes += 1; case .lose: losses += 1 }
                }
            }
            var guard_ = 0
            while e.status == "playing", guard_ < 200 {
                guard_ += 1
                playBlackjackHand(e)
                if e.tableBetweenHands { e.tableNextHand() }
                XCTAssertEqual(cardsEverywhere(e), 52, "seed \(seed): no card ever leaves the shoe")
            }
            XCTAssertEqual(e.status, "won", "seed \(seed): the table ends as a completion")
            XCTAssertEqual(losses, 1, "seed \(seed): exactly one loss, and it is the last hand")
            XCTAssertEqual(e.run.tableWins, wins, "seed \(seed): the tally is the win count")
            XCTAssertEqual(Blackjack.payout(wins: wins), wins * Blackjack.payoutPerWin(),
                           "seed \(seed): +1 coin per hand won, nothing for pushes")
            XCTAssertEqual(e.run.tableHands, wins + pushes + 1, "seed \(seed): pushes deal on")
            XCTAssertEqual(e.run.result, wins > 0 ? "win" : "loss")
            XCTAssertNotEqual(e.run.tableEndReason, "the deck ran out",
                              "seed \(seed): blackjack never ends on a dry deck — it reshuffles")
            if wins > 0 { sawWin = true }
            if pushes > 0 { sawPush = true }
            if e.run.tableHands > 1 { sawMultiHandGame = true }
        }
        XCTAssertTrue(sawWin && sawPush && sawMultiHandGame, "the loop actually chains hands")
    }

    func testBlackjackBustEndsTheGameWithTheReason() {
        let e = blackjackEngine()
        var over: (TableResult, String)?
        e.on { if case .tableHandOver(let r, _, let reason) = $0 { over = (r, reason) } }
        // Force tens until the hand busts.
        var n = 0
        while e.status == "playing", n < 6 {
            _ = e.debug.setNextCardObj(live(700 + n, 10, "♣"))
            e.blackjackHit(); n += 1
        }
        XCTAssertEqual(e.status, "won")
        XCTAssertEqual(over?.0, .lose)
        XCTAssertEqual(over?.1, "bust")
        XCTAssertEqual(e.run.tableEndReason, "bust")
        XCTAssertEqual(e.run.result, "loss", "no hands won: the flow reads a loss, never +0")
        XCTAssertGreaterThan(e.blackjackPlayerValue, 21)
    }

    func testBlackjackReshufflesThePlayedCardsWhenTheDeckRunsDry() {
        // Ten fives: every hand goes 10 → 15 → 20 on both sides and pushes,
        // eating 8 cards — the second hand can only deal after a reshuffle.
        let fives = (1...10).map { spec($0, 5, ["♠", "♥", "♦", "♣"][$0 % 4]) }
        let e = blackjackEngine(specs: fives, seed: 3)
        var reshuffled: Int?
        var cleared = 0
        e.on { ev in
            if case .tableReshuffled(let n) = ev { reshuffled = n }
            if case .tableHandCleared = ev { cleared += 1 }
        }
        playBlackjackHand(e)
        XCTAssertTrue(e.tableBetweenHands, "a push: the hand is over, the game is not")
        XCTAssertEqual(e.deck.remaining(), 2)
        e.tableNextHand()
        XCTAssertEqual(cleared, 1, "the board cleared between hands")
        XCTAssertEqual(reshuffled, 8, "the eight played cards went back in")
        XCTAssertEqual(e.run.tableDiscard.count, 0)
        XCTAssertEqual(e.run.tableHands, 2, "…and the next hand dealt")
        XCTAssertEqual(e.deck.remaining(), 10 - 4)
        XCTAssertEqual(e.status, "playing")
        XCTAssertEqual(cardsEverywhere(e), 10)
    }

    func testBlackjackSnapshotRoundTripsMidHand() {
        let e = blackjackEngine(seed: 9)
        e.blackjackHit()
        guard e.status == "playing" else { return }   // (a bust on this seed would be a different test)
        let twin = blackjackEngine(seed: 9)
        XCTAssertTrue(twin.restoreSnapshot(e.snapshot()))
        XCTAssertEqual(twin.blackjackPlayerHand.map(\.id), e.blackjackPlayerHand.map(\.id))
        XCTAssertEqual(twin.blackjackDealerHand.map(\.id), e.blackjackDealerHand.map(\.id))
        XCTAssertEqual(twin.run.bjHoleHidden, e.run.bjHoleHidden)
        XCTAssertEqual(twin.run.tablePhase, e.run.tablePhase)
        XCTAssertEqual(twin.run.tableHands, e.run.tableHands)
        XCTAssertEqual(twin.deck.peekAll().map(\.id), e.deck.peekAll().map(\.id))
        // …and the twin plays on from there.
        twin.blackjackStand()
        while twin.status == "playing", twin.run.tablePhase == "dealer" { _ = twin.blackjackDealerStep() }
        XCTAssertTrue(twin.tableBetweenHands || twin.status == "won")
    }

    // MARK: - 9/10. Inside or Outside on the board

    func testInsideOutsideGapSitsOnTheOuterPilesAndTheDrawLandsInTheMiddle() {
        let e = inOutEngine()
        XCTAssertEqual(e.board.size, 3)
        guard let gap = e.insideOutsideGap else { return XCTFail("the gap deals at start") }
        XCTAssertNil(e.board.top(InsideOutside.midPile), "the middle pile waits empty")
        XCTAssertLessThanOrEqual(InsideOutside.rankKey(gap.lo), InsideOutside.rankKey(gap.hi),
                                 "low on the left, high on the right")
        // A TIE on the hi end, called INSIDE: right.
        let tie = live(800, gap.hi.value, gap.hi.suit == "♠" ? "♥" : "♠")
        _ = e.debug.setNextCardObj(tie)
        var over: (TableResult, Int, String)?
        e.on { if case .tableHandOver(let r, let w, let reason) = $0 { over = (r, w, reason) } }
        e.insideOutsideCall(inside: true)
        XCTAssertEqual(e.board.top(InsideOutside.midPile)?.id, 800, "the draw landed on the middle pile")
        XCTAssertEqual(over?.0, .win, "ties count as inside")
        XCTAssertEqual(over?.1, 1)
        XCTAssertEqual(over?.2, "inside")
        XCTAssertEqual(e.run.tableWins, 1)
        XCTAssertEqual(e.status, "playing", "a right call continues the chain")
        XCTAssertTrue(e.tableBetweenHands)
        // The next gap deals onto a cleared board.
        e.tableNextHand()
        XCTAssertNil(e.board.top(InsideOutside.midPile))
        XCTAssertNotNil(e.insideOutsideGap)
        XCTAssertEqual(e.run.tableHands, 2)
        // A rankless draw is ALWAYS outside — calling inside on it ends the chain.
        _ = e.debug.setNextCardObj(DeckManager.toCard(.joker(id: 801), data: data))
        e.insideOutsideCall(inside: true)
        XCTAssertEqual(over?.0, .lose)
        XCTAssertEqual(over?.2, "outside")
        XCTAssertEqual(e.status, "won", "a wrong call ends the game as a completion")
        XCTAssertEqual(e.run.tableWins, 1, "the chain so far still pays")
        XCTAssertEqual(InsideOutside.payout(wins: 1), InsideOutside.payoutPerWin())
        XCTAssertEqual(e.run.tableEndReason, "outside")
    }

    func testInsideOutsideEdgeRulesAndTheDryDeck() {
        // Adjacent gap (5·6): only the end ranks are inside. Identical (8·8): that one rank.
        let five = live(1, 5), six = live(2, 6), eight = live(3, 8, "♥"), eight2 = live(4, 8, "♦")
        XCTAssertTrue(InsideOutside.isInside(live(10, 5, "♦"), lo: five, hi: six))
        XCTAssertTrue(InsideOutside.isInside(live(11, 6, "♦"), lo: five, hi: six))
        XCTAssertFalse(InsideOutside.isInside(live(12, 7, "♦"), lo: five, hi: six))
        XCTAssertTrue(InsideOutside.isInside(live(13, 8, "♣"), lo: eight, hi: eight2))
        XCTAssertFalse(InsideOutside.isInside(live(14, 9, "♣"), lo: eight, hi: eight2))
        // A ★ gap end opens the top: a King is inside 9·★; a ★ drawn never is.
        let joker = DeckManager.toCard(.joker(id: 5), data: data)
        XCTAssertTrue(InsideOutside.isInside(live(15, 13), lo: live(6, 9), hi: joker))
        XCTAssertFalse(InsideOutside.isInside(joker, lo: live(6, 2), hi: live(7, 14)))
        // Five cards: a gap + a draw, then no room for the next gap → the
        // deck-dry completion keeps the chain's pay.
        let e = inOutEngine(specs: (1...5).map { spec($0, 7) }, seed: 1)
        e.insideOutsideCall(inside: true)   // 7 inside 7·7
        XCTAssertEqual(e.run.tableWins, 1)
        e.tableNextHand()
        XCTAssertEqual(e.status, "won")
        XCTAssertEqual(e.run.tableEndReason, "the deck ran out")
        XCTAssertEqual(e.run.tableWins, 1)
    }

    // MARK: - 12. Odds Assist: dark in every game but the Standoff

    func testOddsAssistIsSuppressedInEveryKowboyGameButTheStandoff() {
        XCTAssertTrue(RedOrBlack.runConfig(cols: [1, 1, 1], noStickers: false).assistSuppressed)
        XCTAssertTrue(CallTheSuit.runConfig(cols: [1, 1, 1, 1], noStickers: false).assistSuppressed)
        XCTAssertTrue(Blackjack.runConfig(cols: Blackjack.layout().cols, noStickers: false).assistSuppressed)
        XCTAssertTrue(InsideOutside.runConfig(cols: [1, 1, 1], noStickers: false).assistSuppressed)
        XCTAssertFalse(Standoff.runConfig(cols: [3, 3, 3], noStickers: false).assistSuppressed,
                       "the higher/lower duel is the one game the odds mean something in")
        XCTAssertFalse(RunConfig(cols: [1, 1, 1]).assistSuppressed, "an ordinary deal keeps it")
        // …and the engine actually answers with nothing on the tables.
        XCTAssertTrue(blackjackEngine().assistRecommendations().isEmpty)
        XCTAssertTrue(inOutEngine().assistRecommendations().isEmpty)
    }

    // MARK: - 14. No curse conversion in ANY of his games

    func testNoKillCurseConversionInAnyKowboyGame() {
        let flagged = "quickBury"
        XCTAssertEqual(data.stickerTypes.get(flagged)?.raw["killCurse"]?.asBool, true)
        func assertNoConversion(_ e: GameEngine, _ name: String, play: (GameEngine) -> Void) {
            var conversions = 0
            e.on { if case .stickerConverted = $0 { conversions += 1 } }
            play(e)
            XCTAssertEqual(conversions, 0, "\(name): no conversion event")
            let everyCard = e.deck.peekAll() + e.board.piles.flatMap(\.cards) + e.run.tableDiscard
            for c in everyCard where !c.stickers.isEmpty {
                XCTAssertEqual(c.stickers.map(\.type), [flagged], "\(name): \(c.label)\(c.suit) kept its sticker")
            }
        }
        // The three deal games: a stickered carrier kills pile 0.
        let carrierSpec = spec(1001, 6, "♠", [flagged])
        let rob = { () -> GameEngine in
            let l = RedOrBlack.layout()
            let e = GameEngine(deckSpecs: DeckManager.buildStandardDeck(), pileCount: l.piles,
                               runConfig: RedOrBlack.runConfig(cols: l.cols, noStickers: false))
            e.start(seedOverride: 5); e.startRun(pillars: RedOrBlack.emptyLoadout(l), bases: RedOrBlack.emptyLoadout(l), samePower: .some(nil))
            return e
        }()
        assertNoConversion(rob, "Red or Black") { e in
            _ = e.debug.setNextCardObj(DeckManager.toCard(carrierSpec, data: data)); e.guess(0, .red)
            XCTAssertFalse(e.board.isActive(0))
        }
        let cts = { () -> GameEngine in
            let l = CallTheSuit.layout()
            let e = GameEngine(deckSpecs: DeckManager.buildStandardDeck(), pileCount: l.piles,
                               runConfig: CallTheSuit.runConfig(cols: l.cols, noStickers: false))
            e.start(seedOverride: 5); e.startRun(pillars: CallTheSuit.emptyLoadout(l), bases: CallTheSuit.emptyLoadout(l), samePower: .some(nil))
            return e
        }()
        assertNoConversion(cts, "Call the Suit") { e in
            _ = e.debug.setNextCardObj(DeckManager.toCard(carrierSpec, data: data)); e.guess(0, .hearts)
            XCTAssertFalse(e.board.isActive(0))
        }
        let so = { () -> GameEngine in
            let l = Standoff.layout()
            let e = GameEngine(deckSpecs: DeckManager.buildStandardDeck(), pileCount: l.piles,
                               runConfig: Standoff.runConfig(cols: l.cols, noStickers: false))
            e.start(seedOverride: 5); e.startRun(pillars: Standoff.emptyLoadout(l), bases: Standoff.emptyLoadout(l), samePower: .some(nil))
            return e
        }()
        assertNoConversion(so, "Standoff") { e in
            let top = e.board.top(0)!
            let k = DeckManager.toCard(spec(1002, top.value == 14 ? 13 : 14, "♠", [flagged]), data: data)
            _ = e.debug.setNextCardObj(k)
            e.guess(0, top.value == 14 ? .higher : .lower)
            XCTAssertFalse(e.board.isActive(0))
        }
        // The two tables: a whole game over a deck where EVERY card carries it.
        let stickered = DeckManager.buildStandardDeck().map { s -> CardSpec in
            var c = s; c.stickers = [StickerRecord(type: flagged)]; return c
        }
        assertNoConversion(blackjackEngine(specs: stickered, seed: 21), "Blackjack") { e in
            var n = 0
            while e.status == "playing", n < 100 {
                n += 1; playBlackjackHand(e); if e.tableBetweenHands { e.tableNextHand() }
            }
            XCTAssertEqual(e.status, "won")
        }
        assertNoConversion(inOutEngine(specs: stickered, seed: 21), "Inside or Outside") { e in
            var n = 0
            while e.status == "playing", n < 100 {
                n += 1
                e.insideOutsideCall(inside: n % 2 == 0)
                if e.tableBetweenHands { e.tableNextHand() }
            }
            XCTAssertEqual(e.status, "won")
        }
    }

    // MARK: - 15. Ward is not cursable

    func testWardNeverConvertsAndStillShieldsTheRest() {
        let def = data.stickerTypes.get("stickerWard")!
        XCTAssertNotEqual(def.raw["killCurse"]?.asBool, true, "not cursable")
        XCTAssertFalse(Keywords.ids(in: def.descriptionMarkup).contains("cursable"),
                       "the description drops the Cursable line")
        let e = IV.engine(tops: [IV.spec(1, 9), IV.spec(2, 6), IV.spec(3, 5)],
                          deckOrder: [spec(50, 10, "♥", ["stickerWard", "quickBury"]), spec(51, 2)])
        e.guess(0, .lower)   // wrong — the carrier kills pile 0
        let types = e.board.piles[0].cards.last!.stickers.map(\.type)
        XCTAssertEqual(Set(types), ["stickerWard", "quickBury"], "the Ward AND its ward survive the kill")
        XCTAssertFalse(e.board.piles[0].cards.last!.stickers.contains {
            data.stickerTypes.get($0.type)?.cursed == true }, "no curse minted")
    }

    // MARK: - 16-19. The Commons pair: log line + live render, both cursable

    func testCommonsLogTheirPickAndTheCardRendersAsIt() {
        for id in ["becomeCommonRank", "becomeCommonSuit"] {
            let def = data.stickerTypes.get(id)!
            XCTAssertEqual(def.raw["killCurse"]?.asBool, true, "\(id) is cursable")
            XCTAssertTrue(Keywords.ids(in: def.descriptionMarkup).contains("cursable"))
        }
        XCTAssertEqual(Keywords.plain(data.stickerTypes.get("becomeCommonSuit")!.descriptionMarkup),
                       "This card becomes your most common suit. Updates whenever your deck changes. Cursable")
        // v7.29: the pick is written on the CAMPAIGN card the moment the deck
        // changes, and the dealt card renders as it (DeckManager.toCard reads
        // currentRank / suit). The start deck is a seeded subset of the 52,
        // so the carriers and the target are chosen off the census.
        let c = CampaignState(store: MemoryStore())
        c.setDeck("pink"); c.setTier("regular"); c.setSeedOverride(7); c.reset()
        let census = c.commonsCensus()
        let deck = c.getRunDeck().filter { !$0.joker && !$0.blank }
        let rankCarrier = deck.first { $0.currentRank != census.rank }!.id
        let suitCarrier = deck.first { $0.suit != census.suit && $0.id != rankCarrier }!.id
        DebugEventLog.shared.clear()
        defer { DebugEventLog.shared.clear() }
        XCTAssertTrue(c.applyStickerDirect(rankCarrier, "becomeCommonRank"))
        XCTAssertTrue(c.applyStickerDirect(suitCarrier, "becomeCommonSuit"))
        XCTAssertEqual(c.findById(rankCarrier)!.currentRank, census.rank, "the most-held rank, at once")
        XCTAssertEqual(c.findById(suitCarrier)!.suit, census.suit, "the most common suit, at once")
        // Six copies of one card (the Copier): its rank is now most-held.
        let target = deck.first { $0.currentRank != c.commonsCensus().rank && $0.id != rankCarrier && $0.id != suitCarrier }!
        for _ in 0..<6 { XCTAssertNotNil(c.copyDeckCard(target.id)) }
        let rankCard = DeckManager.toCard(c.findById(rankCarrier)!, data: data)
        XCTAssertEqual(rankCard.value, target.currentRank)
        XCTAssertEqual(rankCard.label, DeckManager.ranks.first { $0.value == target.currentRank }!.label,
                       "the live label is what the face draws")
        let suitCard = DeckManager.toCard(c.findById(suitCarrier)!, data: data)
        XCTAssertEqual(suitCard.suit, c.commonsCensus().suit)
        XCTAssertEqual(suitCard.red, suitCard.suit == "♥" || suitCard.suit == "♦", "…and its colour follows")
        // The debug logbook names the rewrite.
        XCTAssertTrue(DebugEventLog.shared.lines.contains { $0.contains("Common Touch:") && $0.contains("(most-held)") },
                      "\(DebugEventLog.shared.lines)")
        XCTAssertTrue(DebugEventLog.shared.lines.contains { $0.contains("Common Thread:") && $0.contains("(most common)") })
    }

    func testCommonsConvertToACurseWhenTheirCarrierKillsThePile() {
        for id in ["becomeCommonRank", "becomeCommonSuit"] {
            // Most-held rank 3 / most common suit ♠ — the carrier stays a 3♠
            // and its "higher" on a 5 is still the kill.
            let e = IV.engine(tops: [spec(1, 5, "♠"), spec(2, 6, "♥"), spec(3, 7, "♦")],
                              deckOrder: [spec(50, 3, "♠", [id]), spec(51, 3, "♠"), spec(52, 3, "♠"), spec(53, 4, "♥")])
            e.guess(0, .higher)
            XCTAssertFalse(e.board.isActive(0), "\(id): the carrier killed its pile")
            let buried = e.board.piles[0].cards.last!
            XCTAssertFalse(buried.stickers.contains { $0.type == id }, "\(id): converted on the kill")
            XCTAssertEqual(buried.stickers.filter { data.stickerTypes.get($0.type)?.cursed == true }.count, 1)
        }
    }

    // MARK: - 20/21. Reveal + Revealer copy

    func testRevealKeywordAndRevealerCopy() {
        let def = data.stickerTypes.get("revealer")!
        XCTAssertEqual(Keywords.plain(def.descriptionMarkup), "When this card lands → Reveal. Cursable")
        XCTAssertEqual(def.raw["killCurse"]?.asBool, true)
        XCTAssertEqual(Keywords.entry("reveal")?.definition,
                       "Show 3 cards from the draw pile. One is the next card, the other two are random")
    }

    // MARK: - 24. The Copier asks which card the copy replaces

    func testCopierPurchaseNeedsAReplacementTargetAndKeepsTheDeckSize() {
        let c = campaign()
        _ = c.addCoins(500)
        _ = c.openStore()
        c.storeOffer = StoreOffer(slots: [StoreSlot(kind: "service", id: "copier")], rerollCost: 0)
        let deck = c.getRunDeck().filter { !$0.joker && !$0.blank }
        let src = deck[0], victim = deck[1]
        let before = c.getRunDeck().count
        let coins = c.getCoins()
        XCTAssertFalse(c.buyService(slot: 0, cardId: src.id), "no replacement target → no sale")
        XCTAssertFalse(c.buyService(slot: 0, cardId: src.id, replacing: src.id), "a card can't replace itself")
        XCTAssertEqual(c.getCoins(), coins, "a refused buy never charges")
        XCTAssertTrue(c.buyService(slot: 0, cardId: src.id, replacing: victim.id))
        XCTAssertEqual(c.getRunDeck().count, before, "the copy REPLACES — the deck size holds")
        XCTAssertNil(c.getRunDeck().first { $0.id == victim.id }, "the replaced card is gone")
        XCTAssertNotNil(c.getRunDeck().first { $0.id == src.id }, "the source stays")
        let knownIds = Set(deck.map(\.id))
        let copy = c.getRunDeck().first { card in
            card.id != src.id && card.currentRank == src.currentRank && card.suit == src.suit
                && !knownIds.contains(card.id)
        }
        XCTAssertNotNil(copy, "a fresh card wearing the source's face")
        XCTAssertLessThan(c.getCoins(), coins, "the second confirm charged")
        XCTAssertFalse(c.buyService(slot: 0, cardId: src.id, replacing: deck[2].id), "a spent slot refuses")
    }
}
