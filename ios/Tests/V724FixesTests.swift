import XCTest
@testable import GameCore

/// v7.24 — three fixes from play: Power Surge + Sticker Spray (the base
/// refuses, amber, when the spray has nothing to land on; the flow's durable
/// write no longer consumes inventory), Rocko never holds a power his deck
/// rule kills, and (Rendering, checked on device) Slyrex/Rocko draw at the
/// sheet decks' size.
final class V724FixesTests: XCTestCase {
    private let data = GameData.shared

    private func campaign(_ deck: String, seed: UInt32) -> CampaignState {
        let c = CampaignState(store: MemoryStore())
        c.setDeck(deck); c.setTier("regular"); c.setSeedOverride(seed); c.reset()
        return c
    }

    private func engine(noStickers: Bool, power: String?, tops: [CardSpec]? = nil) -> GameEngine {
        let deck = (tops ?? [IV.spec(1, 5), IV.spec(2, 6), IV.spec(3, 7)])
            + [IV.spec(50, 9), IV.spec(51, 10), IV.spec(52, 11)]
        let e = GameEngine(deckSpecs: deck, pileCount: 3,
                           runConfig: RunConfig(cols: [3], samePower: power, noStickers: noStickers))
        e.start(seedOverride: 5)
        e.startRun(pillars: [nil], bases: ["activateSame"], samePower: .some(power))
        return e
    }

    // MARK: - Power Surge × Sticker Spray

    func testPowerSurgeRefusesASprayThatCanLandNothing() {
        // Rocko's rule: no sticker may land — the base stays amber and says why.
        let rocko = engine(noStickers: true, power: "linkSticker")
        XCTAssertFalse(rocko.baseCanActivate(0), "no stickers on this deck — the surge would be a no-op")
        XCTAssertEqual(rocko.baseUnavailableReason(0)?.contains("takes no stickers"), true)
        XCTAssertNil(rocko.baseActivate(col: 0), "…and a refused fire keeps the charge")
        XCTAssertEqual(rocko.run.basesUsed?[0], false)
        // Any other power fires as before under the same rule.
        let coins = engine(noStickers: true, power: "linkCoins")
        XCTAssertTrue(coins.baseCanActivate(0))
        XCTAssertNotNil(coins.baseActivate(col: 0))
        // No power equipped: the old reason still leads.
        let bare = engine(noStickers: false, power: nil)
        XCTAssertFalse(bare.baseCanActivate(0))
        XCTAssertEqual(bare.baseUnavailableReason(0), "No Same-Power equipped.")
    }

    func testPowerSurgeSpraysWhenATopCanTakeASticker() {
        let e = engine(noStickers: false, power: "linkSticker")
        XCTAssertTrue(e.baseCanActivate(0))
        var applied: [(cardId: Int, typeId: String)] = []
        e.on { if case .samePower(let r) = $0 { applied = r.stickersApplied } }
        XCTAssertNotNil(e.baseActivate(col: 0))
        XCTAssertFalse(applied.isEmpty, "the spray landed on the board's tops")
        XCTAssertTrue((0..<3).allSatisfy { !(e.board.top($0)?.stickers.isEmpty ?? true) },
                      "every alive top wears one (allPiles: true)")
        XCTAssertNil(e.baseActivate(col: 0), "the charge is spent")
    }

    func testPowerSurgeRefusesWhenEveryTopIsAtTheStickerCap() {
        let cap = data.items.maxStickersPerCard
        let filler = data.stickerTypes.grantableBase().filter { $0.kind != "rank" && $0.suit == nil }
            .prefix(cap).map(\.id)
        guard filler.count == cap else { return XCTFail("setup: need \(cap) distinct plain stickers") }
        let tops = [IV.spec(1, 5, "♠", filler), IV.spec(2, 6, "♥", filler), IV.spec(3, 7, "♣", filler)]
        let e = engine(noStickers: false, power: "linkSticker", tops: tops)
        // The deal shuffles, so SEAT the full cards as the tops by hand (the
        // v7.23 Mass Revive test's idiom).
        for (i, c) in tops.enumerated() { e.board.piles[i].cards = [DeckManager.toCard(c, data: data)] }
        XCTAssertTrue((0..<3).allSatisfy { e.board.top($0)?.stickers.count == cap }, "setup: every top at the cap")
        XCTAssertFalse(e.baseCanActivate(0), "every top is full — nothing to spray")
        XCTAssertEqual(e.baseUnavailableReason(0), "No top card can take a sticker right now.")
    }

    // MARK: - Rocko never holds a dead power

    func testRockoNeverRollsStickerSprayIntoHisLoadout() {
        let spray = data.samePowerTypes.get("linkSticker")!
        XCTAssertTrue(spray.effect == "linkSticker")
        for seed: UInt32 in 1...200 {
            let c = campaign("rocko", seed: seed)
            XCTAssertNotEqual(c.getSamePower(), "linkSticker", "seed \(seed): Rocko can't use the Spray")
            XCTAssertNotNil(c.getSamePower(), "seed \(seed): the loadout still rolls a power")
        }
        XCTAssertFalse(campaign("rocko", seed: 1).samePowerUsable(spray))
        XCTAssertTrue(campaign("pink", seed: 1).samePowerUsable(spray))
        XCTAssertTrue(campaign("rocko", seed: 1).samePowerUsable(data.samePowerTypes.get("linkCoins")!))
    }
}
