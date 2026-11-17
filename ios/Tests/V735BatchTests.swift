import XCTest
@testable import GameCore

/// v7.35 — the v7.32 design review, phase 3 (the engine-side parts): the
/// Purge ladder resets at each boss, Slyrex's pickups arrive polar, and the
/// player-facing vocabulary says "shop".
final class V735BatchTests: XCTestCase {
    private let data = GameData.shared

    override func tearDown() {
        Tuning.shared.resetAll()
        super.tearDown()
    }

    private func climb(seed: UInt32, deck: String = "pink") -> CampaignState {
        let c = CampaignState(store: MemoryStore())
        c.setDeck(deck); c.setTier("regular"); c.setSeedOverride(seed); c.reset()
        return c
    }

    // MARK: - The Purge ladder resets at each boss

    func testThePurgeLadderResetsWhenABossFalls() {
        XCTAssertTrue(data.items.store.removal.resetAtBoss, "the data file switches the reset on")
        let c = climb(seed: 12)
        let base = c.removalPrice()
        c.removalsBought = 3
        c.purgesBought = 3
        XCTAssertGreaterThan(c.removalPrice(), base, "the ladder climbs within a stage")
        // An ordinary node clearing changes nothing.
        let deal = c.runMap!.nodes.first { $0.type == "deal" }!
        XCTAssertTrue(c.markNodeCleared(deal.id))
        XCTAssertEqual(c.removalsBought, 3)
        // The boss falling puts the next Purge back on the first rung…
        let boss = c.runMap!.nodes.first { $0.type == "boss" }!
        XCTAssertTrue(c.markNodeCleared(boss.id))
        XCTAssertEqual(c.removalsBought, 0)
        XCTAssertEqual(c.removalPrice(), base)
        // …and leaves Bulk Rate's paid-purge count alone.
        XCTAssertEqual(c.purgesBought, 3)
        XCTAssertTrue(data.items.store.removal.description.contains("resets at each boss"),
                      "the Purge's own text says so")
    }

    // MARK: - Slyrex's lasting rule

    private func lockedMapCards(_ c: CampaignState) -> [CardSpec] {
        let ids = Array(c.nodeCards.values) + c.packCards.values.flatMap { $0 }
        let byId = Dictionary(uniqueKeysWithValues: c.getDeck().map { ($0.id, $0) })
        return ids.compactMap { byId[$0] }.filter { !$0.joker && !$0.blank }
    }
    private func polar(_ card: CardSpec) -> Bool {
        card.modifications.contains { $0.op == "changeRank" }
    }

    func testSlyrexPickupsArriveAsTwosOrAcesAboutHalfTheTime() {
        let chance = data.items.decks.polarPickupChance("slyrex")
        XCTAssertGreaterThan(chance, 0)
        XCTAssertEqual(data.items.decks.polarPickupChance("pink"), 0, "no other deck has the rule")
        var total = 0, reranked = 0
        for seed: UInt32 in 1...24 {
            let c = climb(seed: seed, deck: "slyrex")
            let cards = lockedMapCards(c)
            total += cards.count
            for card in cards where polar(card) {
                reranked += 1
                XCTAssertTrue(card.currentRank == 2 || card.currentRank == 14,
                              "seed \(seed): a polar pickup is a 2 or an Ace, got \(card.currentRank)")
            }
            // The map shows what it hands over: a restore reads the same cards.
            let back = CampaignState(store: MemoryStore())
            XCTAssertTrue(back.restore(c.serialize()))
            XCTAssertEqual(lockedMapCards(back).map(\.currentRank).sorted(),
                           cards.map(\.currentRank).sorted(), "seed \(seed)")
        }
        XCTAssertGreaterThan(total, 100, "the sample locked real map cards")
        // A card already a 2 or an Ace re-ranks to itself about 1 time in 13
        // and records nothing, so the observed share sits a little under the knob.
        let share = Double(reranked) / Double(total)
        XCTAssertEqual(share, chance, accuracy: 0.15, "about \(Int(chance * 100))% of his pickups arrive polar")
        // Pinky's maps are untouched: no map card is ever re-ranked.
        for seed: UInt32 in 1...6 {
            XCTAssertFalse(lockedMapCards(climb(seed: seed)).contains(where: polar), "seed \(seed)")
        }
        XCTAssertTrue(data.tutorial.decks["slyrex"]?.twist.contains("2 or an Ace") == true,
                      "his rule card states the rule")
    }

    // MARK: - Vocabulary

    func testPlayerFacingItemTextSaysShopNeverStore() {
        let all = data.items.stickers + data.items.pillars + data.items.bases
            + data.items.samePowers + data.items.packs
        for d in all where !d.inactive {
            XCTAssertFalse(d.description.lowercased().contains("store"),
                           "\(d.id): the player-facing noun is the SHOP — \(d.description)")
        }
        XCTAssertFalse(data.tutorial.mapHints.contains { $0.lowercased().contains("reroll") },
                       "the player-facing verb is RESTOCK")
    }
}
