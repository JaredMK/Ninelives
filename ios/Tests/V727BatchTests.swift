import XCTest
@testable import GameCore

/// v7.27 — the NETWORK pair counts OTHER piles only, face-up MAP CARDS roll
/// a sticker at `mapCards.stickerChance` (a deliberate reversal of the bare
/// rule; the character rules outrank it), the text sweep, and Blubbery's
/// place behind Mamma.
final class V727BatchTests: XCTestCase {
    private let data = GameData.shared

    private func spec(_ id: Int, _ rank: Int, _ suit: String = "♠",
                      _ stickers: [String] = []) -> CardSpec { IV.spec(id, rank, suit, stickers) }
    private func climb(seed: UInt32, deck: String) -> CampaignState {
        let c = CampaignState(store: MemoryStore())
        c.setDeck(deck); c.setTier("regular"); c.setSeedOverride(seed); c.reset()
        return c
    }

    // MARK: - 2. Network effects count OTHER piles only

    func testNetworkCoinsNeverCountTheCarriersOwnPile() {
        // Tops: 9♥ (the landing pile), 6♥, 5♥ — a ♥ carrier lands on pile 0
        // correctly (10 on 9 → higher). Two OTHER ♥ tops → +2, not +3.
        let e = IV.engine(tops: [spec(1, 9, "♥"), spec(2, 6, "♥"), spec(3, 5, "♥")],
                          deckOrder: [spec(50, 10, "♥", ["networkCoins"]), spec(51, 2)])
        let before = e.run.bonusCoins
        e.guess(0, .higher)
        XCTAssertTrue(e.board.isActive(0))
        XCTAssertEqual(e.run.bonusCoins - before, 2, "two OTHER matching piles — the carrier's own pile never counts")
        // A lone match on the board: nothing fires.
        let alone = IV.engine(tops: [spec(1, 9, "♥"), spec(2, 6, "♠"), spec(3, 5, "♣")],
                              deckOrder: [spec(50, 10, "♥", ["networkCoins"]), spec(51, 2)])
        let b2 = alone.run.bonusCoins
        alone.guess(0, .higher)
        XCTAssertEqual(alone.run.bonusCoins - b2, 0, "only its own pile matches → +0")
    }

    func testNetworkBuryBuriesUnderOtherPilesOnly() {
        let e = IV.engine(tops: [spec(1, 9, "♥"), spec(2, 6, "♥"), spec(3, 5, "♥")],
                          deckOrder: [spec(50, 10, "♥", ["networkBury"]), spec(51, 2), spec(52, 3), spec(53, 4), spec(54, 7)])
        e.guess(0, .higher)
        XCTAssertEqual(e.board.pileSize(0), 2, "the landing pile: base + the carrier, NO bury of its own")
        XCTAssertEqual(e.board.pileSize(1), 2, "one buried under pile 1")
        XCTAssertEqual(e.board.pileSize(2), 2, "one buried under pile 2")
        XCTAssertEqual(e.deck.remaining(), 5 - 1 - 2, "two cards left the deck for the two other piles")
        // The descriptions say so.
        for id in ["networkBury", "networkCoins"] {
            let d = Keywords.plain(data.stickerTypes.get(id)!.descriptionMarkup)
            XCTAssertTrue(d.contains("each other pile") || d.contains("per other pile"), "\(id): \(d)")
        }
    }

    // MARK: - 3. Map cards carry a sticker at the data-file chance

    /// Every face-up map card of a fresh climb: the +1 pickups and the
    /// revealed pack pairs (the debug small-packs flag off).
    private func mapCards(_ c: CampaignState) -> [CardSpec] {
        guard let m = c.runMap else { return [] }
        var out: [CardSpec] = []
        for n in m.nodes {
            if n.type == "pickup", let card = c.nodeCard(n), !card.joker, !card.blank { out.append(card) }
            if n.type == "pack" { out += c.packNodeCards(n).filter { !$0.joker && !$0.blank } }
        }
        return out
    }

    func testMapCardsRollTheStickerChanceOverASeededSample() {
        XCTAssertEqual(data.items.mapCards.stickerChance, 0.05, accuracy: 1e-9, "the items.js knob")
        var total = 0, stickered = 0
        for seed: UInt32 in 1...120 {
            let c = climb(seed: seed, deck: "pink")
            let cards = mapCards(c)
            total += cards.count
            stickered += cards.filter { !$0.stickers.isEmpty }.count
            // Never a curse, never an identity changer, never two.
            for card in cards where !card.stickers.isEmpty {
                XCTAssertEqual(card.stickers.count, 1, "seed \(seed): ONE sticker")
                let def = data.stickerTypes.get(card.stickers[0].type)!
                XCTAssertFalse(def.cursed, "seed \(seed): never a curse on the map")
                XCTAssertFalse(def.mutatesCardIdentity, "seed \(seed): never a suit/rank changer")
            }
        }
        XCTAssertGreaterThan(total, 1500)
        let rate = Double(stickered) / Double(total)
        XCTAssertEqual(rate, 0.05, accuracy: 0.02, "\(stickered)/\(total) map cards stickered — the 5% roll")
        XCTAssertGreaterThan(stickered, 0, "the reversal is live")
    }

    func testMapCardStickersAreSeededAndTheMapShowsWhatItHandsOver() {
        let a = climb(seed: 77, deck: "pink"), b = climb(seed: 77, deck: "pink")
        XCTAssertEqual(mapCards(a).map { $0.stickers.map(\.type) }, mapCards(b).map { $0.stickers.map(\.type) },
                       "same seed, same faces")
        // A save round-trip keeps the faces (the sticker lives on the pool card).
        let c = CampaignState(store: MemoryStore())
        XCTAssertTrue(c.restore(a.serialize()))
        XCTAssertEqual(mapCards(c).map { $0.stickers.map(\.type) }, mapCards(a).map { $0.stickers.map(\.type) })
    }

    func testCharacterRulesOutrankTheMapRoll() {
        // MR. GARDEN: every map card wears his coat — nothing bare, ever.
        var gardenCards = 0
        for seed: UInt32 in 1...30 {
            let g = climb(seed: seed, deck: "garden")
            for card in mapCards(g) {
                gardenCards += 1
                XCTAssertFalse(card.stickers.isEmpty, "garden seed \(seed): his coat dresses every card")
            }
        }
        XCTAssertGreaterThan(gardenCards, 200)
        // ROCKO: no sticker anywhere on the map.
        var rockoCards = 0
        for seed: UInt32 in 1...60 {
            let r = climb(seed: seed, deck: "rocko")
            for card in mapCards(r) {
                rockoCards += 1
                XCTAssertTrue(card.stickers.isEmpty, "rocko seed \(seed): stickers don't stick")
            }
        }
        XCTAssertGreaterThan(rockoCards, 400)
    }

    // MARK: - 1. The text sweep

    func testNoDescriptionFramesItselfAsTopCardAnyMore() {
        let all = data.stickerTypes.all() + data.pillarTypes.all() + data.baseTypes.all() + data.samePowerTypes.all()
        for def in all {
            let plain = Keywords.plain(def.descriptionMarkup).lowercased()
            XCTAssertFalse(plain.contains("while top card") || plain.contains("while this is a pile's top")
                           || plain.contains("if top card") || plain.contains("[[topcard"),
                           "\(def.id): \(plain)")
        }
        XCTAssertEqual(Keywords.plain(data.stickerTypes.get("blockLower")!.descriptionMarkup),
                       "Cursed. Cannot call Lower on this card")
        XCTAssertEqual(Keywords.plain(data.stickerTypes.get("mute")!.descriptionMarkup),
                       "Cursed. Cannot call Same on this card")
    }

    // MARK: - Blubbery behind Mamma

    func testBlubberyForksOffMammaAndSlyrexKeepsItsGate() {
        let decks = GameMeta.deckOrder
        XCTAssertEqual(decks, ["pink", "mamma", "blubbery", "slyrex", "garden", "rocko"])
    }
}
