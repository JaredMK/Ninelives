import XCTest
@testable import GameCore

/// v7.21 — THE KOWBOY AS A MAP FEATURE: at generation each DEAL node flips
/// to a Kowboy node at `mystery.kowboy.dealChance` (genV ≥ 6, the post-pass
/// at the end of tryBuildStage; never a boss, never the forced opening-row
/// deals), the mystery cast is back to the pre-v7.18 three (his absence from
/// the mystery roll is pinned in V718KowboyTests), and a revealed mystery's
/// help NAMES its character.
final class V721BatchTests: XCTestCase {
    private let data = GameData.shared

    /// reset() already starts a run with the seed override (startNewRun
    /// inside reset); calling startNewRun() again would consume the one-shot
    /// override and re-seed RANDOMLY — never do it in a determinism test.
    private func campaign(seed: UInt32) -> CampaignState {
        let c = CampaignState(store: MemoryStore())
        c.setDeck("pink"); c.setTier("regular"); c.setSeedOverride(seed); c.reset()
        return c
    }

    // MARK: - 1. The deal-slot flip

    /// Real climb maps carry Kowboy nodes at the data's rate; bosses and the
    /// forced stage-0 opening row NEVER flip; generation's own validation
    /// gates every map (a route's deal-slot count includes his nodes).
    func testGeneratedMapsCarryHimButNeverOnBossesOrTheOpening() {
        let chance = data.items.mystery.kowboyDealChance
        XCTAssertEqual(chance, 0.25, accuracy: 0.001, "the data knob reads (items.js mystery.kowboy.dealChance)")
        var kowboyTotal = 0, dealTotal = 0, stages = 0
        for seed: UInt32 in [7, 11, 41, 909, 4242, 777777, 1_000_003] {
            let c = campaign(seed: seed)
            guard let map = c.runMap else { XCTFail("no map"); continue }
            for ph in map.phases {
                stages += 1
                for bid in (ph.bossIds.isEmpty ? [ph.bossId] : ph.bossIds) {
                    XCTAssertEqual(map.byId[bid]?.type, "boss", "seed \(seed): a boss never flips")
                }
            }
            for id in map.row0 {
                XCTAssertNotEqual(map.byId[id]?.type, "kowboy",
                                  "seed \(seed): the forced opening row never flips")
            }
            for n in map.nodes {
                if n.type == "kowboy" { kowboyTotal += 1 }
                if n.type == "deal" { dealTotal += 1 }
                if n.type == "kowboy" {
                    XCTAssertNil(n.piles, "a flipped node drops its deal params")
                    XCTAssertNil(n.targetD)
                }
            }
        }
        XCTAssertGreaterThan(stages, 0)
        XCTAssertGreaterThan(kowboyTotal, 0, "some deal node flipped")
        // The forced opening-row deals (and the rare repair-forced deal)
        // never flip, so the measured share lands a little under the knob.
        let share = Double(kowboyTotal) / Double(kowboyTotal + dealTotal)
        XCTAssertGreaterThan(share, 0.15, "flip share far under the knob: \(share)")
        XCTAssertLessThan(share, 0.30, "flip share far over the knob: \(share)")
    }

    /// genV gating: a genV-5 regeneration (an old save's map) stays
    /// kowboy-free even with the chance configured; the same seed at genV 6
    /// flips some. Chance 0 (the bare/test default) never flips.
    func testOldSavesRegenerateWithoutHim() {
        let m = RunMap()
        m.setDifficultyTier("regular")
        m.config.kowboyDealChance = data.items.mystery.kowboyDealChance
        let g5 = m.generateRun(seed: 4242, entryDecks: [13, 26, 39],
                               opts: RunMap.GenOptions(genVersion: 5))
        XCTAssertFalse(g5.nodes.contains { $0.type == "kowboy" }, "genV 5: the feature stays off")
        let g6 = m.generateRun(seed: 4242, entryDecks: [13, 26, 39],
                               opts: RunMap.GenOptions(genVersion: 6))
        XCTAssertTrue(g6.nodes.contains { $0.type == "kowboy" }, "genV 6 turns the feature on")
        let bare = RunMap()   // kowboyDealChance defaults to 0
        bare.setDifficultyTier("regular")
        let g0 = bare.generateRun(seed: 4242, entryDecks: [13, 26, 39],
                                  opts: RunMap.GenOptions(genVersion: 6))
        XCTAssertFalse(g0.nodes.contains { $0.type == "kowboy" }, "chance 0: never")
    }

    /// Seeded and stable: the same climb seed regenerates the SAME map,
    /// kowboy flips included.
    func testTheFlipIsSeededAndStable() {
        for seed: UInt32 in [11, 4242] {
            let a = campaign(seed: seed), b = campaign(seed: seed)
            XCTAssertEqual(a.runMap?.nodes.map(\.type), b.runMap?.nodes.map(\.type),
                           "seed \(seed): the map — flips included — regenerates identically")
            XCTAssertEqual(a.runMap?.nodes.map(\.piles), b.runMap?.nodes.map(\.piles))
        }
    }

    /// His node's game roll: seeded (same node, same game, always), every
    /// result one of his five games, and the equal weights split evenly.
    /// v7.25: BLACKJACK has no bet any more — no purse gate, ever.
    func testHisGameRollsSeededAndWeighted() {
        // v7.33: Blackjack is CUT by default (the review switchboard); this
        // test pins his full five-game pool, so it switches the cut off.
        Tuning.shared.set(.cutBlackjack, false)
        defer { Tuning.shared.resetAll() }
        let a = campaign(seed: 4242), b = campaign(seed: 4242)
        var counts: [String: Int] = [:]
        let n = 1500
        for node in 0..<n {
            let g = a.rollKowboyGame(node)
            XCTAssertEqual(g, b.rollKowboyGame(node), "node \(node): stable")
            XCTAssertTrue(MysteryConfig.kowboyKeys.contains(g))
            counts[g, default: 0] += 1
        }
        for k in MysteryConfig.kowboyKeys {
            XCTAssertEqual(Double(counts[k] ?? 0) / Double(n), 1.0 / 5.0, accuracy: 0.05,
                           "\(k): equal weights split evenly")
        }
        // Broke: the pool is the same five — blackjack needs no stake (v7.25).
        let broke = campaign(seed: 4242)
        XCTAssertEqual(broke.getCoins(), 0)
        XCTAssertTrue((0..<200).contains { broke.rollKowboyGame($0) == "blackjack" },
                      "a 0 purse still rolls blackjack")
    }

    // MARK: - 2. The revealed-character help text

    /// The map's node help NAMES a revealed character with the one-line read
    /// (source-text pin — the GameCore test target can't see the app module).
    func testRevealedCharacterHelpCopy() throws {
        let src = try V721Source.text("UI/MapViewController.swift")
        for needle: String in [
            "revealedCharacterHelp",
            "\"The Old Joker\", \"Sometimes good\"",
            "\"The Beheaded Queen\", \"Usually good\"",
            "\"Just a Two\", \"Usually bad\"",
            "\"Usually fun\"",
        ] {
            XCTAssertTrue(src.contains(needle), "MapViewController lost the revealed-character help: \(needle)")
        }
    }
}

/// Read an app-target source file (the StickerDisplayTests idiom).
private enum V721Source {
    static func text(_ rel: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()   // Tests/
            .deletingLastPathComponent()   // ios/
        return try String(contentsOf: root.appendingPathComponent(rel), encoding: .utf8)
    }
}
