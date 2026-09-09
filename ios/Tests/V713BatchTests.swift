import XCTest
@testable import GameCore

/// v7.13 — MAJORITY RULE redesigned: a suit missing from the full deck makes
/// its same-colour partner safe in the column (no shop roll, no 50%
/// threshold), read live; and the deck-and-stage STORE GATE (its first user:
/// Mamma shelves the pillar only in the final stage).
final class V713BatchTests: XCTestCase {
    private let data = GameData.shared
    private var def: ItemDef { data.pillarTypes.get("suitMajoritySafe")! }

    /// A full deck holding EXACTLY `deckSuits` (three tops + two later draws);
    /// the first draw — a 9 of `suit` — is the landing under test, called
    /// LOWER onto pile 1's 5 (wrong) in the pillar's column.
    private func landing(_ suit: String, deckSuits s: [String], stickers: [String] = []) -> GameEngine {
        IV.engine(tops: [IV.spec(1, 5, s[0]), IV.spec(2, 6, s[1 % s.count]), IV.spec(3, 6, s[2 % s.count])],
                  deckOrder: [IV.spec(50, 9, suit, stickers), IV.spec(51, 3, s[0]), IV.spec(52, 4, s[1 % s.count])],
                  pillars: [def.id, nil, nil])
    }

    // MARK: - 1. The rule

    func testEachMissingSuitProtectsItsPartner() {
        for (missing, partner) in MajorityRule.partners {
            // The other three suits (the partner among them) fill the deck.
            let present = MajorityRule.order.filter { $0 != missing }
            let e = landing(partner, deckSuits: present)
            XCTAssertEqual(e.fullDeckSuitCounts()[missing] ?? 0, 0, "setup: no \(missing) anywhere")
            XCTAssertEqual(e.majorityRuleSafeSuits(), [partner], "\(missing) missing → \(partner) safe")
            e.guess(0, .lower)   // 9 on 5 called lower: wrong
            XCTAssertTrue(e.board.isActive(0), "\(missing) missing: the \(partner) landing is saved")
            XCTAssertEqual(e.board.top(0)?.id, 50, "\(missing) missing: the \(partner) landed")
        }
    }

    func testNoSuitMissingSavesNothing() {
        // All four suits on the board → the set is empty → a wrong ♠ landing dies.
        let e = IV.engine(tops: [IV.spec(1, 5, "♥"), IV.spec(2, 6, "♦"), IV.spec(3, 6, "♣")],
                          deckOrder: [IV.spec(50, 9, "♠"), IV.spec(51, 3, "♥"), IV.spec(52, 4, "♠")],
                          pillars: [def.id, nil, nil])
        XCTAssertEqual(e.majorityRuleSafeSuits(), [])
        e.guess(0, .lower)
        XCTAssertFalse(e.board.isActive(0), "nothing missing → nothing safe")
    }

    func testBothColoursShortASuitProtectBothPartners() {
        // ♥ and ♣ both missing → ♦ AND ♠ safe.
        for partner in ["♦", "♠"] {
            let e = landing(partner, deckSuits: ["♦", "♠"])
            XCTAssertEqual(e.majorityRuleSafeSuits(), ["♦", "♠"], "both partners in the set")
            e.guess(0, .lower)
            XCTAssertTrue(e.board.isActive(0), "\(partner) saved with ♥ and ♣ both missing")
            XCTAssertEqual(e.board.top(0)?.id, 50)
        }
    }

    func testAPartnerMissingTooProtectsNothing() {
        // No reds at all: ♥'s partner ♦ is gone and vice versa — nothing to
        // protect. A WILD SUIT landing (it matches every suit) would be
        // saved if ♦ or ♥ were in the set; it dies.
        let e = landing("♠", deckSuits: ["♣", "♠"], stickers: ["wildSuit"])
        XCTAssertTrue(CardRules.isWildSuit(e.deck.snapshotCards().first { $0.id == 50 }), "setup: the landing is wild")
        XCTAssertEqual(e.majorityRuleSafeSuits(), [], "both reds missing → nothing to protect")
        e.guess(0, .lower)
        XCTAssertFalse(e.board.isActive(0), "the Wild Suit landing died — no red partner to be")
    }

    func testTheRuleTable() {
        let all = ["♥": 1, "♦": 1, "♣": 1, "♠": 1]
        XCTAssertEqual(MajorityRule.safeSuits(counts: all), [])
        XCTAssertEqual(MajorityRule.safeSuits(counts: ["♦": 1, "♣": 1, "♠": 1]), ["♦"])
        XCTAssertEqual(MajorityRule.safeSuits(counts: ["♥": 1, "♣": 1, "♠": 1]), ["♥"])
        XCTAssertEqual(MajorityRule.safeSuits(counts: ["♥": 1, "♦": 1, "♠": 1]), ["♠"])
        XCTAssertEqual(MajorityRule.safeSuits(counts: ["♥": 1, "♦": 1, "♣": 1]), ["♣"])
        XCTAssertEqual(MajorityRule.safeSuits(counts: ["♦": 1, "♠": 1]), ["♦", "♠"], "both colours short → both partners")
        XCTAssertEqual(MajorityRule.safeSuits(counts: ["♣": 1, "♠": 1]), [], "both reds gone → nothing to protect")
        XCTAssertEqual(MajorityRule.safeSuits(counts: ["♠": 1]), ["♠"],
                       "only ♠: ♣'s absence protects it; the reds protect nothing")
        XCTAssertEqual(MajorityRule.safeSuits(counts: [:]), [])
        // The live readout names the reason.
        XCTAssertEqual(MajorityRule.readout(counts: all), "(no suit missing from your full deck — nothing safe here yet)")
        XCTAssertEqual(MajorityRule.readout(counts: ["♦": 1, "♣": 1, "♠": 1]), "(no ♥ → ♦ safe)")
        XCTAssertEqual(MajorityRule.readout(counts: ["♣": 1, "♠": 1]), "(♥ and ♦ both missing → nothing to protect)")
        XCTAssertEqual(MajorityRule.readout(counts: ["♦": 1, "♠": 1]), "(no ♥ → ♦ safe · no ♣ → ♠ safe)")
    }

    func testDataHasNoShopRollAndAMammaFinalStageGate() {
        XCTAssertNil(def.shopRoll, "no {suit} roll at the store any more")
        XCTAssertNil(def.shopRoll2)
        XCTAssertEqual(def.storeGate?["mamma"]?.asString, "final")
        XCTAssertTrue(def.description.hasPrefix("If a suit is missing from your full deck →"), def.description)
        XCTAssertFalse(def.description.contains("{suit}"), "no template left")
        XCTAssertTrue(data.pillarTypes.all().filter { !$0.inactive }.allSatisfy { $0.shopRoll == nil },
                      "no ACTIVE pillar rolls at the shop after this")
    }

    // MARK: - 2. The deck-and-stage store gate

    private func climb(_ deck: String, seed: UInt32 = 7) -> CampaignState {
        let c = CampaignState(store: MemoryStore())
        c.setDeck(deck); c.setTier("regular"); c.setSeedOverride(seed); c.reset()
        c.stats.bump("bossesBeaten", 6)   // the pillar's unlock
        _ = c.addCoins(500)
        return c
    }
    private func shelves(_ c: CampaignState, seeds: Range<UInt32> = 1..<200) -> Bool {
        for s in seeds where c.openStore(rng: RNG(seed: s)).slots.contains(where: { $0?.id == def.id }) {
            return true
        }
        return false
    }

    func testMammaShelvesMajorityRuleOnlyInTheFinalStage() {
        let c = climb("mamma")
        XCTAssertEqual(c.phaseIndex, 0)
        XCTAssertFalse(c.storeGateAllows(def), "stage 1: held back")
        XCTAssertTrue(c.storeSlotExcluded(kind: "pillar", id: def.id))
        XCTAssertFalse(shelves(c), "stage 1: never on Mamma's shelf")
        c.phaseIndex = 1
        XCTAssertFalse(c.storeGateAllows(def), "stage 2: still held back")
        XCTAssertFalse(shelves(c))
        c.phaseIndex = c.phasesTotal() - 1
        XCTAssertTrue(c.storeGateAllows(def), "the final stage opens it")
        XCTAssertFalse(c.storeSlotExcluded(kind: "pillar", id: def.id))
        XCTAssertTrue(shelves(c), "final stage: it shelves")
        // Endless (past the last stage) keeps it open.
        c.phaseIndex = c.phasesTotal()
        XCTAssertTrue(c.storeGateAllows(def))
        // The gate is a SHELF rule: the pillar itself still places and fires.
        c.phaseIndex = 0
        c.pillarInventory[def.id] = 1
        XCTAssertTrue(c.placePillar(def.id, col: 0), "a held copy still equips at any stage")
    }

    func testOtherDecksShelveItFromTheStart() {
        for deck in ["pink", "slyrex"] {
            let c = climb(deck)
            XCTAssertEqual(c.phaseIndex, 0)
            XCTAssertTrue(c.storeGateAllows(def), "\(deck): ungated")
            XCTAssertFalse(c.storeSlotExcluded(kind: "pillar", id: def.id), "\(deck)")
            XCTAssertTrue(shelves(c), "\(deck): stage 1 shelves it")
        }
    }

    func testTheGateIsDataDrivenForAnyItem() {
        // The mechanism reads items.js `storeGate: { <deck>: <stage> }` —
        // a numeric stage or "final"; decks it doesn't name are ungated.
        let c = climb("mamma")
        func gated(_ gate: [String: JSONValue]) -> ItemDef {
            var raw = def.raw
            raw["storeGate"] = .object(gate)
            return ItemDef(raw: raw)
        }
        XCTAssertFalse(c.storeGateAllows(gated(["mamma": .number(1)])), "stage index 1 on stage 0")
        c.phaseIndex = 1
        XCTAssertTrue(c.storeGateAllows(gated(["mamma": .number(1)])), "…opens at stage 1")
        XCTAssertTrue(c.storeGateAllows(gated(["pink": .string("final")])), "another deck's gate never binds")
        XCTAssertTrue(c.storeGateAllows(gated([:])), "an empty gate binds nothing")
    }
}
