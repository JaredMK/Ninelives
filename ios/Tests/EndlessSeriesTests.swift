import XCTest
@testable import GameCore

/// v7.28 — ENDLESS stages generate from the PREDICTED entry-deck series
/// (`entry0 + N × predictedRouteCards`), never the live deck size: the
/// series holds whatever the real deck did, endless never dead-ends, and a
/// mid-endless save restores the same map.
final class EndlessSeriesTests: XCTestCase {

    private func climb(seed: UInt32, deck: String = "pink") -> CampaignState {
        let c = CampaignState(store: MemoryStore())
        c.setDeck(deck); c.setTier("regular"); c.setSeedOverride(seed); c.reset()
        return c
    }

    private func expectedSeries(_ c: CampaignState, count: Int) -> [Int] {
        let e0 = c.stageEntryDecks[0]!
        let prc = c.map.config.predictedRouteCards
        return (0..<count).map { e0 + $0 * prc }
    }

    // MARK: - 1. The series holds regardless of the real deck

    func testEndlessAppendsTheNextTermOfTheSeriesWhateverTheDeckHolds() {
        // PURGED well below the projection.
        let purged = climb(seed: 11)
        let e0 = purged.stageEntryDecks[0]!
        XCTAssertEqual(purged.stageEntryDecks.compactMap { $0 }, expectedSeries(purged, count: 3), "stages 1–3: the projection")
        for card in purged.getRunDeck().filter({ !$0.joker }).dropFirst(3) { _ = purged.removeDeckCard(card.id) }
        XCTAssertLessThan(purged.getRunDeck().count, e0, "the real deck is far below the series")
        purged.startEndless()
        for _ in 0..<4 { purged.extendEndless() }
        XCTAssertEqual(purged.stageEntryDecks.compactMap { $0 }, expectedSeries(purged, count: 8),
                       "purged: [e0, e0+13, e0+26, e0+39, …] — never the live count")
        XCTAssertEqual(purged.stageEntryDecks[3], e0 + 3 * purged.map.config.predictedRouteCards,
                       "the first endless stage is N = 3")

        // INFLATED well above it.
        let fat = climb(seed: 11)
        _ = fat.debugAddRandomCards(60)
        XCTAssertGreaterThan(fat.getRunDeck().count, fat.stageEntryDecks[2]! + 20, "the real deck is far above the series")
        fat.startEndless()
        for _ in 0..<4 { fat.extendEndless() }
        XCTAssertEqual(fat.stageEntryDecks.compactMap { $0 }, expectedSeries(fat, count: 8),
                       "inflated: the same series")
        XCTAssertEqual(fat.stageEntryDecks, purged.stageEntryDecks, "the deck's size never enters the series")
        XCTAssertEqual(fat.endlessStagesReached(), 5, "the count reads stageEntryDecks.count, unchanged")
    }

    func testEntry0FallsBackToTheRunStartSizeWhenMissing() {
        let c = climb(seed: 3)
        // A save with no series at all (element 0 nil) reads the run-start size.
        c.stageEntryDecks = [nil, nil, nil]
        c.startEndless()
        let e0 = c.runStartSize(c.deckId, c.difficultyTier)
        XCTAssertEqual(c.stageEntryDecks[3], e0 + 3 * c.map.config.predictedRouteCards)
    }

    // MARK: - 2. Endless never dead-ends

    func testEndlessKeepsGrowingToStageFifteenAcrossSeeds() {
        for seed: UInt32 in [1, 7, 42, 4242, 987_654] {
            let c = climb(seed: seed)
            var phases = c.runMap!.phases.count
            XCTAssertEqual(phases, 3)
            c.startEndless()
            XCTAssertEqual(c.runMap!.phases.count, phases + 1, "seed \(seed): the first endless stage built")
            phases = c.runMap!.phases.count
            while c.stageEntryDecks.count < 16 {   // through stage index 15
                c.extendEndless()
                XCTAssertEqual(c.runMap!.phases.count, phases + 1,
                               "seed \(seed): stage \(c.stageEntryDecks.count - 1) failed to build (entry \(c.stageEntryDecks.last! ?? -1))")
                phases = c.runMap!.phases.count
            }
            XCTAssertGreaterThanOrEqual(c.runMap!.phases.count, 16)
            // Every generated stage's deals sit inside the pile clamp.
            for n in c.runMap!.nodes where n.type == "deal" || n.type == "boss" {
                if let p = n.piles {
                    XCTAssertTrue((c.map.config.minPiles...c.map.config.maxPiles).contains(p), "seed \(seed) node \(n.id): \(p) piles")
                }
            }
        }
    }

    // MARK: - 4. A mid-endless save restores the same map

    func testRestoreMidEndlessRebuildsTheSameMap() {
        let c = climb(seed: 99)
        c.startEndless()
        c.extendEndless()
        c.extendEndless()
        let before = c.runMap!.nodes.map { "\($0.id):\($0.type):\($0.piles ?? -1):\($0.targetD ?? -1)" }
        let series = c.stageEntryDecks
        let r = CampaignState(store: MemoryStore())
        XCTAssertTrue(r.restore(c.serialize()))
        XCTAssertEqual(r.stageEntryDecks, series, "the persisted series round-trips unchanged")
        XCTAssertEqual(r.runMap!.nodes.map { "\($0.id):\($0.type):\($0.piles ?? -1):\($0.targetD ?? -1)" }, before,
                       "the same map, node for node")
        // …and the NEXT extension continues the series from the restored one.
        r.extendEndless()
        XCTAssertEqual(r.stageEntryDecks.last!, series[0]! + (series.count) * r.map.config.predictedRouteCards)
    }

    /// A pre-v7.28 save mid-endless carries real-deck values; its generated
    /// stages regenerate identically and only NEW stages follow the series
    /// (decision (a): no generator-version bump — the generator is unchanged).
    func testLegacyRealDeckSeriesKeepsItsStagesAndContinuesFromEntry0() {
        let c = climb(seed: 5)
        c.startEndless()
        // Fake a legacy save: the endless term was the real deck (say 31).
        c.stageEntryDecks[3] = 31
        let blob = c.serialize()
        let r = CampaignState(store: MemoryStore())
        XCTAssertTrue(r.restore(blob))
        XCTAssertEqual(r.stageEntryDecks[3], 31, "already-generated stages keep their saved input")
        XCTAssertEqual(r.runMap!.phases.count, 4)
        r.extendEndless()
        XCTAssertEqual(r.stageEntryDecks[4], r.stageEntryDecks[0]! + 4 * r.map.config.predictedRouteCards,
                       "the appended stage follows the series (a one-time discontinuity, accepted)")
        XCTAssertEqual(r.runMap!.phases.count, 5)
    }
}
