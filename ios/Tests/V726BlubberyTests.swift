import XCTest
@testable import GameCore

/// v7.26 — BLUBBERY, the sixth deck: Pinky's rules with SUIT-SUBSET deals.
/// Pins the suit roll (2/3/4 a third each, never 1, bosses full deck, the
/// map indicator = the deal), the histogram/Odds Assist census (excluded
/// suits count as played), the pile solve off the ASSUMED deck (a thin suit
/// is a genuinely easier deal), and the sparse edge (nothing breaks).
final class V726BlubberyTests: XCTestCase {
    private let data = GameData.shared

    private func climb(seed: UInt32, deck: String = "blubbery") -> CampaignState {
        let c = CampaignState(store: MemoryStore())
        c.setDeck(deck); c.setTier("regular"); c.setSeedOverride(seed); c.reset()
        return c
    }
    private func spec(_ id: Int, _ rank: Int, _ suit: String = "♠") -> CardSpec { IV.spec(id, rank, suit) }

    // MARK: - The deck itself

    func testBlubberyIsPinkyExceptTheSuitDeals() {
        let b = data.meta.rules("blubbery"), p = data.meta.rules("pink")
        XCTAssertTrue(b.suitSubsetDeals)
        XCTAssertFalse(p.suitSubsetDeals, "Pinky keeps her card subset")
        XCTAssertEqual(b.altSuits, p.altSuits)
        XCTAssertEqual(b.priceMult, p.priceMult)
        XCTAssertEqual(b.startStickers, p.startStickers)
        XCTAssertEqual(b.noStickers, p.noStickers)
        XCTAssertEqual(b.preEquip, p.preEquip)
        XCTAssertEqual(b.stickerEverything, p.stickerEverything)
        XCTAssertEqual(b.noPillarsBases, p.noPillarsBases)
        XCTAssertEqual(b.startRanks, p.startRanks)
        // Same start deck shape as Pinky: 13 cards, one of each rank.
        let c = climb(seed: 7)
        XCTAssertEqual(c.getRunDeck().count, climb(seed: 7, deck: "pink").getRunDeck().count)
        XCTAssertEqual(Set(c.getRunDeck().map(\.currentRank)).count, 13)
        // The knob reads from items.js (an even third each by default).
        XCTAssertEqual(data.items.decks.suitCountWeights("blubbery"), [2: 1, 3: 1, 4: 1])
        XCTAssertEqual(GameMeta.deckOrder[2], "blubbery", "v7.27: third in the carousel, behind Mamma")
        XCTAssertNotNil(LeaderboardID.identifier(deck: "blubbery", tier: "regular"))
    }

    // MARK: - 3. The suit roll

    func testEveryRegularDealRollsTwoThreeOrFourSuitsAThirdEach() {
        var byCount: [Int: Int] = [:]
        var deals = 0
        for seed: UInt32 in 1...150 {
            let c = climb(seed: seed)
            guard let m = c.runMap else { return XCTFail("no map") }
            for n in m.nodes {
                switch n.type {
                case "deal":
                    guard let suits = n.dealSuits else { return XCTFail("seed \(seed) node \(n.id): a deal with no suit roll") }
                    XCTAssertTrue((2...4).contains(suits.count), "seed \(seed): \(suits) — never 1, never 0")
                    XCTAssertEqual(Set(suits).count, suits.count, "no suit twice")
                    XCTAssertEqual(suits, DeckManager.suits.map(\.symbol).filter { suits.contains($0) },
                                   "canonical order")
                    byCount[suits.count, default: 0] += 1
                    deals += 1
                case "boss":
                    XCTAssertNil(n.dealSuits, "seed \(seed): a boss plays the FULL deck")
                default:
                    XCTAssertNil(n.dealSuits, "seed \(seed): only deals roll suits (\(n.type))")
                }
            }
        }
        XCTAssertGreaterThan(deals, 800)
        for k in 2...4 {
            let share = Double(byCount[k] ?? 0) / Double(deals)
            XCTAssertEqual(share, 1.0 / 3.0, accuracy: 0.05, "\(k) suits: a third of deals (got \(share))")
        }
        XCTAssertNil(byCount[1]); XCTAssertNil(byCount[0])
    }

    func testTheRollIsSeededAndOtherDecksNeverRoll() {
        let a = climb(seed: 4242), b = climb(seed: 4242)
        XCTAssertEqual(a.runMap!.nodes.map { $0.dealSuits ?? [] }, b.runMap!.nodes.map { $0.dealSuits ?? [] },
                       "same seed, same suits")
        // A save round-trip regenerates the same rolls.
        let c = CampaignState(store: MemoryStore())
        XCTAssertTrue(c.restore(a.serialize()))
        XCTAssertEqual(c.runMap!.nodes.map { $0.dealSuits ?? [] }, a.runMap!.nodes.map { $0.dealSuits ?? [] })
        // Pinky's map for the same seed is the SAME map (the roll is a gated
        // last step) with no suits on it.
        let p = climb(seed: 4242, deck: "pink")
        XCTAssertEqual(p.runMap!.nodes.map(\.type), a.runMap!.nodes.map(\.type), "bit-identical structure")
        XCTAssertEqual(p.runMap!.nodes.map { $0.piles ?? -1 }, a.runMap!.nodes.map { $0.piles ?? -1 })
        XCTAssertTrue(p.runMap!.nodes.allSatisfy { $0.dealSuits == nil })
        XCTAssertNil(p.currentNode().flatMap { p.dealSuitsInPlay($0) })
    }

    func testTheWeightsAreAKnob() {
        // All the weight on 2: every roll is a 2-suit deal.
        let rng = RNG(seed: 99)
        for _ in 0..<50 { XCTAssertEqual(RunMap.rollDealSuits(rng, weights: [2: 1]).count, 2) }
        // A 1-suit entry is impossible to express: an empty/zero table reads as four.
        XCTAssertEqual(RunMap.rollDealSuits(rng, weights: [:]).count, 4)
        XCTAssertEqual(RunMap.rollDealSuits(rng, weights: [2: 0, 3: 0, 4: 0]).count, 4)
    }

    // MARK: - 3. The map indicator IS the deal

    func testMapIndicatorMatchesTheDealItPlays() {
        var checked = 0
        for seed: UInt32 in 1...40 {
            let c = climb(seed: seed)
            guard let m = c.runMap, let deal = m.nodes.first(where: { $0.type == "deal" && $0.dealSuits != nil }) else { continue }
            XCTAssertTrue(c.moveToNode(deal.id, teleport: true))
            let shown = c.dealSuitsInPlay(deal)!
            guard let plan = c.suitSubsetDeal(for: deal) else { return XCTFail("seed \(seed): no suit deal") }
            XCTAssertEqual(plan.suits, shown, "seed \(seed): the deal plays what the map shows")
            XCTAssertEqual(shown, deal.dealSuits!, "seed \(seed): a 13-card start never needs the sparse widening")
            // Every card of the shown suits is in — and nothing else but Jokers.
            let inPlay = Set(plan.cards.map { $0.id })
            for card in c.getRunDeck() {
                let should = card.joker || shown.contains(card.suit)
                XCTAssertEqual(inPlay.contains(card.id), should, "seed \(seed): \(card.currentRank)\(card.suit)")
            }
            XCTAssertLessThanOrEqual(plan.piles, plan.cards.count - 1)
            checked += 1
        }
        XCTAssertGreaterThan(checked, 20)
    }

    func testBossDealsPlayTheFullDeck() {
        for seed: UInt32 in 1...12 {
            let c = climb(seed: seed)
            guard let m = c.runMap, let boss = m.nodes.first(where: { $0.type == "boss" }) else { continue }
            XCTAssertTrue(c.moveToNode(boss.id, teleport: true))
            XCTAssertNil(c.dealSuitsInPlay(boss), "seed \(seed): a boss never deals by suit")
            XCTAssertNil(c.suitSubsetDeal(for: boss))
            XCTAssertNil(boss.dealSuits)
        }
    }

    // MARK: - 4. The census: excluded suits are already played

    /// An engine over a 3-suit "run deck" whose deal plays ♥♠ only, wired
    /// like a campaign deal (fullDeckProvider = the whole run deck).
    private func suitEngine(inPlay: [String], full: [CardSpec], piles: Int = 3, seed: UInt32 = 5) -> GameEngine {
        let dealSpecs = full.filter { $0.joker || inPlay.contains($0.suit) }
        let e = GameEngine(deckSpecs: dealSpecs, pileCount: piles,
                           runConfig: RunConfig(cols: Array(repeating: 1, count: piles), inPlaySuits: inPlay))
        let live = full.map { DeckManager.toCard($0, data: data) }
        e.fullDeckProvider = { live }
        e.start(seedOverride: seed)
        e.startRun(pillars: Array(repeating: nil, count: piles), bases: Array(repeating: nil, count: piles),
                   samePower: .some(nil))
        return e
    }

    func testHistogramCountsOnlyTheCardsInPlay() {
        // ♥ 2…7, ♠ 2…7 in play; ♦ 8…K and ♣ 8…K sit out (all the HIGH cards).
        var full: [CardSpec] = []
        var id = 1
        for r in 2...7 { full.append(spec(id, r, "♥")); id += 1; full.append(spec(id, r, "♠")); id += 1 }
        for r in 8...13 { full.append(spec(id, r, "♦")); id += 1; full.append(spec(id, r, "♣")); id += 1 }
        let e = suitEngine(inPlay: ["♥", "♠"], full: full)
        let ranks = e.visibleRankCounts()
        XCTAssertEqual(ranks, e.deck.remainingCounts(), "the census is the draw pile alone — nothing folds in")
        XCTAssertTrue(ranks.keys.allSatisfy { $0 <= 7 }, "no excluded high card shows as remaining: \(ranks)")
        let suits = e.visibleSuitCounts()
        XCTAssertEqual(suits["♦"] ?? 0, 0); XCTAssertEqual(suits["♣"] ?? 0, 0)
        XCTAssertEqual((suits["♥"] ?? 0) + (suits["♠"] ?? 0), e.deck.remaining())
        // The FULL-deck reads (Majority Rule, the Commons, missing ranks)
        // still see the whole run deck — only the census filters.
        XCTAssertEqual(e.fullDeckSuitCounts()["♦"], 6)
        XCTAssertEqual(e.fullDeckSuitCounts()["♣"], 6)
        XCTAssertEqual(e.fullDeckRankCounts()[13], 2, "the Kings are still in the full deck")
        // Control: Pinky's card subset folds the left-out cards in as unknowns.
        let pinky = GameEngine(deckSpecs: full.filter { ["♥", "♠"].contains($0.suit) }, pileCount: 3,
                               runConfig: RunConfig(cols: [1, 1, 1]))
        pinky.fullDeckProvider = { full.map { DeckManager.toCard($0, data: self.data) } }
        pinky.start(seedOverride: 5)
        pinky.startRun(pillars: [nil, nil, nil], bases: [nil, nil, nil], samePower: .some(nil))
        XCTAssertEqual(pinky.visibleRankCounts()[13], 2, "Pinky: the sitting-out Kings still count as unseen")
    }

    func testOddsAssistReasonsFromTheInPlayCardsOnly() {
        // Every in-play card is LOW (♥/♠ 2…6); the excluded suits hold every
        // high card. Seat 7s on the piles: against the in-play deck LOWER is
        // certain; folded with the full deck, HIGHER would look better.
        var full: [CardSpec] = []
        var id = 1
        for r in 2...6 { full.append(spec(id, r, "♥")); id += 1; full.append(spec(id, r, "♠")); id += 1 }
        for r in 9...14 { for s in ["♦", "♣"] { full.append(spec(id, r, s)); id += 1 } }
        let tops = [spec(90, 7, "♥"), spec(91, 7, "♠"), spec(92, 7, "♥")]
        // The tops are seated DIRECTLY (the harness idiom): they belong to
        // the full deck, never to the draw pile.
        func seat(_ e: GameEngine) {
            for (i, t) in tops.enumerated() {
                e.board.piles[i].cards = [DeckManager.toCard(t, data: data)]
                e.board.piles[i].dead = false
            }
        }
        let e = GameEngine(deckSpecs: full.filter { ["♥", "♠"].contains($0.suit) }, pileCount: 3,
                           runConfig: RunConfig(cols: [1, 1, 1], inPlaySuits: ["♥", "♠"]))
        e.fullDeckProvider = { (full + tops).map { DeckManager.toCard($0, data: self.data) } }
        e.start(seedOverride: 5)
        e.startRun(pillars: [nil, nil, nil], bases: [nil, nil, nil], samePower: .some(nil))
        seat(e)
        let recs = e.assistRecommendations()
        XCTAssertFalse(recs.isEmpty)
        XCTAssertTrue(recs.allSatisfy { $0.call == .lower }, "every glow says LOWER: \(recs)")
        // Same board, Pinky's fold: the twelve excluded high cards tip it to HIGHER.
        let pinky = GameEngine(deckSpecs: full.filter { ["♥", "♠"].contains($0.suit) }, pileCount: 3,
                               runConfig: RunConfig(cols: [1, 1, 1]))
        pinky.fullDeckProvider = { (full + tops).map { DeckManager.toCard($0, data: self.data) } }
        pinky.start(seedOverride: 5)
        pinky.startRun(pillars: [nil, nil, nil], bases: [nil, nil, nil], samePower: .some(nil))
        seat(pinky)
        XCTAssertTrue(pinky.assistRecommendations().contains { $0.call == .higher },
                      "control: the unknown high cards pull Pinky's assist to HIGHER")
    }

    // MARK: - 5. Piles from the ASSUMED deck, inside the band

    func testPileCountSolvesOffTheAssumedDeckInsideTheStageBand() {
        let c = climb(seed: 11)
        let m = c.map
        let band = m.bandsFor(0).stage
        // The user's example: ~20 cards, 2 suits → 10 assumed; 4 piles = 1.5.
        let p = m.solveSuitSubsetPiles(assumedCards: 10, targetD: 1.5, phaseIndex: 0)
        XCTAssertEqual(p, 4)
        XCTAssertEqual((10 - Double(p)) / Double(p), 1.5, accuracy: 1e-9)
        // Any assumed count that CAN land inside the band does.
        for assumed in stride(from: 8.0, through: 60.0, by: 1.0) {
            let mid = (band[0] + band[1]) / 2
            let piles = m.solveSuitSubsetPiles(assumedCards: assumed, targetD: mid, phaseIndex: 0)
            XCTAssertTrue((m.config.minPiles...m.config.maxPiles).contains(piles))
            let d = (assumed - Double(piles)) / Double(piles)
            let anyInside = (m.config.minPiles...m.config.maxPiles).contains {
                let dd = (assumed - Double($0)) / Double($0); return dd >= band[0] && dd <= band[1]
            }
            if anyInside {
                XCTAssertTrue(d >= band[0] - 1e-9 && d <= band[1] + 1e-9,
                              "assumed \(assumed): \(piles) piles → D \(d) outside \(band)")
            }
        }
        // Every generated deal lands its ASSUMED danger inside its stage band.
        for seed: UInt32 in 1...30 {
            let cc = climb(seed: seed)
            for n in cc.runMap!.nodes where n.type == "deal" {
                guard let suits = n.dealSuits, let piles = n.piles, let t = n.targetD, let ph = n.phase else { continue }
                let expected = (t + 1) * Double(piles)
                let assumed = expected * 0.25 * Double(suits.count)
                let b = cc.map.dealBand(for: n)
                let solved = cc.map.solveSuitSubsetPiles(assumedCards: assumed, targetD: t, phaseIndex: ph, band: b)
                let d = (assumed - Double(solved)) / Double(solved)
                let anyInside = (cc.map.config.minPiles...cc.map.config.maxPiles).contains {
                    let dd = (assumed - Double($0)) / Double($0); return dd >= b[0] && dd <= b[1]
                }
                if anyInside {
                    XCTAssertTrue(d >= b[0] - 1e-9 && d <= b[1] + 1e-9, "seed \(seed) node \(n.id): D \(d) outside \(b)")
                }
                if suits.count == 4 { XCTAssertEqual(solved, piles, "four suits = the full deck at the node's own piles") }
            }
        }
    }

    func testAThinSuitPlaysAGenuinelyEasierDeal() {
        // Find a 2-suit deal, then PURGE one of its suits from the deck: the
        // pile count must not move (it reads the assumed deck), so the actual
        // danger drops well under the assumed one.
        for seed: UInt32 in 1...60 {
            let c = climb(seed: seed)
            guard let deal = c.runMap!.nodes.first(where: { $0.type == "deal" && $0.dealSuits?.count == 2 }) else { continue }
            XCTAssertTrue(c.moveToNode(deal.id, teleport: true))
            guard let before = c.suitSubsetDeal(for: deal) else { continue }
            let suits = before.suits
            // Purge every card of the first in-play suit but one.
            let victims = c.getRunDeck().filter { $0.suit == suits[0] && !$0.joker }.dropFirst()
            guard !victims.isEmpty else { continue }
            for v in victims { XCTAssertTrue(c.removeDeckCard(v.id)) }
            guard let after = c.suitSubsetDeal(for: deal) else { return XCTFail() }
            XCTAssertEqual(after.suits, suits, "the map's suits still stand")
            XCTAssertEqual(after.assumedCards, before.assumedCards, "the assumed deck ignores the purge")
            XCTAssertEqual(after.solvedPiles, before.solvedPiles,
                           "seed \(seed): the solve never rebalances against the thin suit")
            XCTAssertEqual(after.piles, min(after.solvedPiles, after.cards.count - 1), "only the sparse floor moves it")
            XCTAssertLessThan(after.cards.count, before.cards.count)
            // Easier: fewer draws to survive (never more), and the actual
            // danger is BELOW what the assumed deck was solved for.
            XCTAssertLessThanOrEqual(after.cards.count - after.piles, before.cards.count - before.piles,
                                     "seed \(seed): no more draws to survive than before")
            let dAssumed = (after.assumedCards - Double(after.solvedPiles)) / Double(after.solvedPiles)
            let dActual = Double(after.cards.count - after.piles) / Double(after.piles)
            XCTAssertLessThan(dActual, dAssumed, "seed \(seed): the thin suit plays under the assumed danger")
            // …and the deal still deals: every pile seated, the rest to draw.
            let e = GameEngine(deckSpecs: after.cards, pileCount: after.piles,
                               runConfig: RunConfig(cols: CampaignLayout.layoutForPiles(after.piles).cols,
                                                    inPlaySuits: after.suits))
            e.start(seedOverride: 9)
            XCTAssertEqual(e.board.aliveCount(), after.piles)
            XCTAssertEqual(e.deck.remaining(), after.cards.count - after.piles)
            return
        }
        XCTFail("no seed in 1...60 offered a 2-suit deal")
    }

    func testTheSparseEdgeFloorsPilesAndWidensAtNothing() {
        for seed: UInt32 in 1...60 {
            let c = climb(seed: seed)
            guard let deal = c.runMap!.nodes.first(where: { $0.type == "deal" && $0.dealSuits?.count == 2 }) else { continue }
            XCTAssertTrue(c.moveToNode(deal.id, teleport: true))
            let suits = deal.dealSuits!
            // Purge down to exactly TWO in-play cards: piles floor to 1.
            let inPlay = c.getRunDeck().filter { !$0.joker && suits.contains($0.suit) }
            for v in inPlay.dropFirst(2) { XCTAssertTrue(c.removeDeckCard(v.id)) }
            guard let two = c.suitSubsetDeal(for: deal) else { return XCTFail() }
            XCTAssertEqual(two.suits, suits, "two cards is enough: no widening")
            XCTAssertEqual(two.cards.count, 2)
            XCTAssertEqual(two.piles, 1, "never more piles than cards − 1")
            let e = GameEngine(deckSpecs: two.cards, pileCount: two.piles,
                               runConfig: RunConfig(cols: [1], inPlaySuits: two.suits))
            e.start(seedOverride: 9)
            let none: String? = nil
            e.startRun(pillars: [nil], bases: [nil], samePower: .some(none))
            XCTAssertEqual(e.deck.remaining(), 1, "one draw to survive")
            // Purge ONE more: a single card can't deal — the suits WIDEN by
            // the excluded suit the deck holds the most of, and the map
            // indicator (the same read) follows.
            let last = c.getRunDeck().filter { !$0.joker && suits.contains($0.suit) }
            XCTAssertTrue(c.removeDeckCard(last[0].id))
            let widened = c.dealSuitsInPlay(deal)!
            XCTAssertGreaterThan(widened.count, suits.count, "seed \(seed): widened")
            XCTAssertTrue(suits.allSatisfy { widened.contains($0) })
            guard let one = c.suitSubsetDeal(for: deal) else { return XCTFail() }
            XCTAssertEqual(one.suits, widened)
            XCTAssertGreaterThanOrEqual(one.cards.count, 2)
            XCTAssertLessThanOrEqual(one.piles, one.cards.count - 1)
            return
        }
        XCTFail("no seed in 1...60 offered a 2-suit deal")
    }

    func testTheSuitDealIsAPureReadOfNodeAndDeck() {
        // Two reads agree exactly (a resume replans from the same node and
        // deck), and a save round-trip lands on the same cards and piles.
        let c = climb(seed: 21)
        guard let deal = c.runMap!.nodes.first(where: { $0.type == "deal" && $0.dealSuits != nil }) else { return XCTFail() }
        XCTAssertTrue(c.moveToNode(deal.id, teleport: true))
        let fresh = c.suitSubsetDeal(for: deal)
        XCTAssertEqual(c.suitSubsetDeal(for: deal), fresh)
        let c2 = CampaignState(store: MemoryStore())
        XCTAssertTrue(c2.restore(c.serialize()))
        let again = c2.suitSubsetDeal(for: c2.runMap!.byId[deal.id]!)
        XCTAssertEqual(again?.suits, fresh?.suits)
        XCTAssertEqual(again?.piles, fresh?.piles)
        XCTAssertEqual(again?.cards.map { $0.id }, fresh?.cards.map { $0.id })
    }
}
