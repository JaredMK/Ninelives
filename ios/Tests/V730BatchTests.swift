import XCTest
@testable import GameCore

/// v7.30 — the Blubbery histogram agrees with the deck at every point of a
/// suit-subset deal; Peek outranks Reveal on one landing.
final class V730BatchTests: XCTestCase {
    private let data = GameData.shared

    private func spec(_ id: Int, _ rank: Int, _ suit: String = "♠",
                      _ stickers: [String] = []) -> CardSpec { IV.spec(id, rank, suit, stickers) }
    private func climb(seed: UInt32, deck: String = "blubbery") -> CampaignState {
        let c = CampaignState(store: MemoryStore())
        c.setDeck(deck); c.setTier("regular"); c.setSeedOverride(seed); c.reset()
        return c
    }

    // MARK: - 1. The histogram IS the deck on a Blubbery deal

    /// A Blubbery deal wired exactly like DealController wires it: the
    /// in-play cards as the deal deck, the run deck as the full-deck hook,
    /// the node's suits as `inPlaySuits`. The player-visible census (the
    /// histogram's bars, the suit tallies and the Odds Assist's read) must
    /// equal the draw pile at every point, and both must reach zero together.
    private func blubberyDeal(seed: UInt32) -> (c: CampaignState, e: GameEngine, sd: CampaignState.SuitDeal)? {
        let c = climb(seed: seed)
        guard let deal = c.runMap!.nodes.first(where: { $0.type == "deal" && ($0.dealSuits?.count ?? 4) < 4 }),
              c.moveToNode(deal.id, teleport: true),
              let sd = c.suitSubsetDeal(for: deal) else { return nil }
        let e = GameEngine(deckSpecs: sd.cards, pileCount: sd.piles,
                           runConfig: RunConfig(cols: CampaignLayout.layoutForPiles(sd.piles).cols,
                                                inPlaySuits: sd.suits))
        e.fullDeckProvider = { [c] in c.getRunDeck().map { DeckManager.toCard($0, data: GameData.shared) } }
        e.start(seedOverride: seed)
        let cols = CampaignLayout.layoutForPiles(sd.piles).cols.count
        e.startRun(pillars: Array(repeating: nil, count: cols), bases: Array(repeating: nil, count: cols),
                   samePower: .some(nil))
        return (c, e, sd)
    }

    private func assertCensusIsTheDeck(_ e: GameEngine, _ ctx: String, file: StaticString = #filePath, line: UInt = #line) {
        let ranks = e.visibleRankCounts().values.reduce(0, +)
        XCTAssertEqual(ranks, e.deck.remaining(), "\(ctx): the rank census ≠ the draw pile", file: file, line: line)
        let suits = e.visibleSuitCounts().values.reduce(0, +)
        let nonJoker = e.deck.peekAll().filter { !$0.joker && !$0.blank }.count
        XCTAssertEqual(suits, nonJoker, "\(ctx): the suit tallies ≠ the draw pile's suited cards", file: file, line: line)
        // The Odds Assist reads the same census — never a card that can't come.
        for (v, n) in e.visibleRankCounts() where v > 0 {
            let inDeck = e.deck.peekAll().filter { !$0.joker && $0.value == v }.count
            XCTAssertEqual(n, inDeck, "\(ctx): rank \(v) census \(n) vs deck \(inDeck)", file: file, line: line)
        }
    }

    func testBlubberyHistogramMatchesTheDeckThroughoutAndEmptiesWithIt() {
        var dealsPlayed = 0
        for seed: UInt32 in 1...40 where dealsPlayed < 6 {
            guard let (_, e, sd) = blubberyDeal(seed: seed) else { continue }
            XCTAssertLessThan(sd.suits.count, 4)
            assertCensusIsTheDeck(e, "seed \(seed) deal start")
            // Play the whole deal, always right (the test peeks the real next
            // card), so the draw pile empties instead of the board dying.
            var step = 0
            while e.deck.remaining() > 0, e.board.aliveCount() > 0, step < 200 {
                step += 1
                guard let next = e.deck.peek(1).first,
                      let pile = (0..<e.board.size).first(where: { e.board.isActive($0) && e.board.top($0) != nil }),
                      let top = e.board.top(pile) else { break }
                var g: Guess = next.joker || top.joker ? .higher
                    : next.value > top.value ? .higher : next.value < top.value ? .lower : .same
                // Every fourth call is WRONG while more than one pile lives —
                // kills, deaths and dead piles are part of a real deal.
                if step % 4 == 0, e.board.aliveCount() > 1, !next.joker, !top.joker {
                    g = next.value > top.value ? .lower : .higher
                }
                e.guess(pile, g)
                assertCensusIsTheDeck(e, "seed \(seed) step \(step)")
            }
            XCTAssertEqual(e.deck.remaining(), 0, "seed \(seed): the deck emptied (\(step) steps)")
            XCTAssertEqual(e.visibleRankCounts().values.reduce(0, +), 0, "seed \(seed): …and the histogram reads empty with it")
            XCTAssertEqual(e.visibleSuitCounts().values.reduce(0, +), 0, "seed \(seed): …suit tallies too")
            dealsPlayed += 1
        }
        XCTAssertGreaterThanOrEqual(dealsPlayed, 3, "the seed sample played real suit-subset deals")
    }

    /// THE ROOT CAUSE, pinned: a card that leaves the deal WITHOUT a durable
    /// deck write (the debug panel's DECK → 1 / WIN NOW drains, Escape
    /// Hatch's `ambushWin`) used to re-enter the census as "still to come"
    /// — the deck read 0 under bars that did not. On a suit-subset deal the
    /// census is the draw pile, whatever left it.
    func testACardThatLeavesTheDealNeverReappearsInTheBlubberyCensus() {
        for seed: UInt32 in 1...40 {
            guard let (_, e, _) = blubberyDeal(seed: seed) else { continue }
            let before = e.deck.remaining()
            e.debug.trimDeck(to: 1)
            XCTAssertEqual(e.deck.remaining(), 1)
            assertCensusIsTheDeck(e, "seed \(seed) after the trim (\(before) → 1)")
            _ = e.debug.drainDeck()
            XCTAssertEqual(e.deck.remaining(), 0)
            XCTAssertEqual(e.visibleRankCounts().values.reduce(0, +), 0, "seed \(seed): the deck is empty, so is the histogram")
            XCTAssertEqual(e.visibleSuitCounts().values.reduce(0, +), 0)
            return
        }
        XCTFail("no suit-subset deal in the seed sample")
    }

    /// The fold still serves the RANDOM subset deals: a Pinky deal that
    /// plays part of the run deck folds the left-out cards in as unknowns
    /// (the v7.14 rule), and a full-deck deal folds nothing.
    func testRandomSubsetDealsStillFoldTheLeftOutCards() {
        let full = (1...12).map { spec($0, 2 + ($0 % 13), ["♠", "♥", "♦", "♣"][$0 % 4]) }
        let dealt = Array(full.prefix(8))
        let e = GameEngine(deckSpecs: dealt, pileCount: 3, runConfig: RunConfig(cols: [1, 1, 1]))
        e.fullDeckProvider = { full.map { DeckManager.toCard($0, data: GameData.shared) } }
        e.start(seedOverride: 3)
        e.startRun(pillars: [nil, nil, nil], bases: [nil, nil, nil], samePower: .some(nil))
        XCTAssertTrue(e.foldsSittingOutCards, "no suit subset → the v7.14 fold")
        XCTAssertEqual(e.visibleRankCounts().values.reduce(0, +), e.deck.remaining() + 4,
                       "the four left-out cards read as still to come")
    }

    private var iosRoot: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    }
    private func source(_ relative: String) throws -> String {
        try String(contentsOf: iosRoot.appendingPathComponent(relative), encoding: .utf8)
    }

    // MARK: - 2. Peek outranks Reveal

    func testPeekWinsWhenBothTriggerOnOneLanding() {
        // A Scout (peek) AND a Revealer (reveal 3) on the same landing card.
        let e = IV.engine(tops: [spec(1, 9), spec(2, 6), spec(3, 5)],
                          deckOrder: [spec(50, 10, "♥", ["revealNext", "revealer"]), spec(51, 3), spec(52, 4),
                                      spec(53, 5), spec(54, 6), spec(55, 7)])
        e.guess(0, .higher)
        XCTAssertEqual(e.peekedCards().map(\.id), [51], "the peek shows the next card")
        XCTAssertTrue(e.revealedDeckCards().isEmpty, "…and the reveal is NOT shown — Peek takes precedence")
        XCTAssertTrue(e.run.revealCards.isEmpty, "the reveal never armed")
        // The other order: a Diamond Reveal pillar (fires first) with a Scout on the card.
        let d = IV.engine(tops: [spec(1, 9, "♦"), spec(2, 6), spec(3, 5)],
                          deckOrder: [spec(50, 10, "♦", ["revealNext"]), spec(51, 3), spec(52, 4),
                                      spec(53, 5), spec(54, 6), spec(55, 7)],
                          pillars: ["diamondReveal", nil, nil])
        d.guess(0, .higher)
        XCTAssertEqual(d.peekedCards().map(\.id), [51])
        XCTAssertTrue(d.revealedDeckCards().isEmpty, "the pillar's reveal yields to the card's peek")
        // A reveal alone still shows.
        let r = IV.engine(tops: [spec(1, 9), spec(2, 6), spec(3, 5)],
                          deckOrder: [spec(50, 10, "♥", ["revealer"]), spec(51, 3), spec(52, 4),
                                      spec(53, 5), spec(54, 6), spec(55, 7)])
        r.guess(0, .higher)
        XCTAssertEqual(r.revealedDeckCards().count, 3)
        XCTAssertTrue(r.peekedCards().isEmpty)
    }

    // MARK: - 3. Card help shows each sticker's icon before its name

    func testCardHelpRowsLeadWithTheStickerIcon() throws {
        let info = try source("UI/CardInfoView.swift")
        XCTAssertTrue(info.contains("var icon: UIImage? = nil"), "CardInfo.Row carries the chip")
        XCTAssertTrue(info.contains("static func iconAttachment("), "…rendered as an inline attachment")
        // Both row builders (the campaign card and the live card) attach the baked chip.
        XCTAssertEqual(info.components(separatedBy: "icon: ItemArt.sticker(").count - 1, 2,
                       "CardInfo.rows(for:) — both overloads — pass the sticker's chip")
        // The renderer draws the icon BEFORE the name.
        let render = info.range(of: "if let icon = r.icon")!.lowerBound
        let name = info.range(of: "row.append(CRTKit.attributed(r.name")!.lowerBound
        XCTAssertLessThan(render, name, "the icon leads the name")
        // The surfaces with their own composition carry it too.
        let phase = try source("UI/PhaseOverlayView.swift")
        XCTAssertEqual(phase.components(separatedBy: "CardInfo.iconAttachment(ItemArt.sticker(").count - 1, 2,
                       "the mystery curse captions lead with the chip")
        XCTAssertTrue(phase.contains("icon: ItemArt.sticker(def, size: 32)"), "the curse cell help rows too")
        let map = try source("UI/MapViewController.swift")
        XCTAssertTrue(map.contains("icon: r.icon, prefix:"), "the pack help keeps the card first, then the chip, then the name")
        let fan = try source("UI/PileFanOverlayView.swift")
        XCTAssertTrue(fan.contains("CardInfo.attributed(rows: rows"), "the pile fan renders the shared rows")
    }
}
