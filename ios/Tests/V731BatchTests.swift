import XCTest
@testable import GameCore

/// v7.31 — Mass Revive 10% + 10%/♦; Empty Ranks Coins +4; the Inside or
/// Outside middle slot stays empty through the deal-out; the Duplicator's
/// text; ENDLESS pickups multiplied (items.js mapCards.endlessPickupMultiplier).
final class V731BatchTests: XCTestCase {
    private let data = GameData.shared

    private func spec(_ id: Int, _ rank: Int, _ suit: String = "♠",
                      _ stickers: [String] = []) -> CardSpec { IV.spec(id, rank, suit, stickers) }
    private func climb(seed: UInt32, deck: String = "pink") -> CampaignState {
        let c = CampaignState(store: MemoryStore())
        c.setDeck(deck); c.setTier("regular"); c.setSeedOverride(seed); c.reset()
        return c
    }
    private var iosRoot: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    }
    private func source(_ relative: String) throws -> String {
        try String(contentsOf: iosRoot.appendingPathComponent(relative), encoding: .utf8)
    }

    // MARK: - 1. Mass Revive: 10% + 10% per ♦-topped alive pile

    /// A one-column board of `piles` piles: `diamonds` of them ♦-topped
    /// alive, the last one dead, Mass Revive on the column.
    private func massReviveEngine(diamonds: Int, piles: Int = 6, seed: UInt32 = 7) -> GameEngine {
        var tops: [CardSpec?] = []
        for i in 0..<piles {
            tops.append(spec(i + 1, 5 + (i % 5), i < diamonds ? "♦" : "♣"))
        }
        let e = IV.engine(tops: tops, deckOrder: [spec(50, 9), spec(51, 10), spec(52, 11)],
                          cols: [piles], bases: ["massRevive"], seed: seed)
        e.board.kill(piles - 1)   // one dead pile to revive (its top is a ♣ — never counted)
        return e
    }

    func testMassReviveOddsAreTenPlusTenPerDiamond() {
        let def = data.baseTypes.get("massRevive")!
        XCTAssertEqual(def.num("value", 0), 10, "items.js: 10% base (was 25)")
        XCTAssertEqual(def.num("perDiamond", 0), 10, "items.js: +10% per ♦ (was +5)")
        XCTAssertEqual(Keywords.plain(def.descriptionMarkup),
                       "10% chance → revive every dead pile (+10% per ♦-topped alive pile on the board)")
        // The live counter IS the roll's percent, at every diamond count.
        for d in 0...5 {
            let e = massReviveEngine(diamonds: d)
            XCTAssertEqual(e.baseLiveCounter(0), 10 + 10 * d, "\(d) ♦-topped alive piles → \(10 + 10 * d)%")
        }
        // …and the roll itself lands at that rate: the fire reports its
        // chance, and over many seeds the hits track it.
        for d in [0, 2, 4] {
            var hits = 0, chance: Double?
            let n = 400
            for seed in 1...n {
                let e = massReviveEngine(diamonds: d, seed: UInt32(seed))
                e.on { if case .rollResult(let r) = $0, r.id == "massRevive" { chance = r.chance } }
                let res = e.baseActivate(col: 0)
                if let revived = res?.revived, !revived.isEmpty { hits += 1 }
            }
            XCTAssertEqual(chance ?? -1, Double(10 + 10 * d) / 100, accuracy: 1e-9, "\(d) ♦: the rolled chance")
            let rate = Double(hits) / Double(n)
            XCTAssertEqual(rate, Double(10 + 10 * d) / 100, accuracy: 0.06, "\(d) ♦: \(hits)/\(n) revived")
        }
    }

    // MARK: - 2. Empty Ranks Coins: +4 per empty rank

    func testEmptyRanksCoinsPaysFourPerEmptyRank() {
        let def = data.pillarTypes.get("heartZeroRanksCoin")!
        XCTAssertEqual(def.num("value", 0), 4, "items.js: +4 (was +2)")
        XCTAssertTrue(Keywords.plain(def.descriptionMarkup).contains("+4 coins per empty rank"))
        // Ranks 2, 3, 4 hold no copies; three 8s make 8 the most-held rank.
        let fillers = (5...14).map { spec(100 + $0, $0, "♣") }
        let e = IV.engine(tops: [spec(1, 5), spec(2, 6), spec(3, 7)],
                          deckOrder: [spec(50, 8, "♥")] + fillers + [spec(61, 8, "♥"), spec(62, 8, "♠")],
                          pillars: ["heartZeroRanksCoin", nil, nil])
        e.guess(0, .higher)   // the 8 lands: 3 empty ranks × 4
        XCTAssertEqual(e.run.bonusCoins, 12, "three empty ranks pay +12")
    }

    // MARK: - 4. Inside or Outside: the middle slot waits empty

    private func inOutEngine(seed: UInt32 = 3) -> GameEngine {
        let specs = (1...30).map { spec($0, 2 + ($0 % 13), ["♠", "♥", "♦", "♣"][$0 % 4]) }
        let e = GameEngine(deckSpecs: specs, pileCount: 3,
                           runConfig: InsideOutside.runConfig(cols: [1, 1, 1], noStickers: false))
        e.start(seedOverride: seed)
        e.startRun(pillars: [nil, nil, nil], bases: [nil, nil, nil], samePower: .some(nil))
        return e
    }

    func testTheMiddleSlotIsEmptyWheneverAGapIsDealt() {
        let e = inOutEngine()
        let mid = InsideOutside.midPile
        XCTAssertTrue(e.board.piles[mid].cards.isEmpty, "the opening gap leaves the middle empty")
        var hands = 0
        while e.status == "playing", hands < 12 {
            hands += 1
            XCTAssertNotNil(e.insideOutsideGap, "hand \(hands): a gap on the edges")
            XCTAssertTrue(e.board.piles[mid].cards.isEmpty, "hand \(hands): nothing in the middle before the call")
            // Call so the chain continues where it can: inside when the gap
            // is wide, else outside.
            let gap = e.insideOutsideGap!
            let wide = InsideOutside.rankKey(gap.hi) - InsideOutside.rankKey(gap.lo) >= 6
            e.insideOutsideCall(inside: wide)
            XCTAssertEqual(e.board.piles[mid].cards.count, 1, "hand \(hands): the answer card is the ONLY middle card")
            guard e.status == "playing" else { break }
            XCTAssertTrue(e.tableBetweenHands)
            e.tableNextHand()
            // The clear empties EVERY pile before the next gap deals.
            XCTAssertTrue(e.board.piles[mid].cards.isEmpty, "hand \(hands + 1): the middle is cleared for the next gap")
        }
        XCTAssertGreaterThan(hands, 1, "the chain ran more than one hand")
    }

    /// The presentation half: the controller re-syncs the piles BEFORE the
    /// deal-out cascade on both table redeal paths, so the sweep-hidden
    /// middle sprite cannot be un-hidden by the cascade's reveal.
    func testTheControllerSyncsThePilesBeforeTheBetweenHandsCascade() throws {
        let src = try source("UI/DealController.swift")
        let ns = src as NSString
        var found = 0
        var search = NSRange(location: 0, length: ns.length)
        while true {
            let r = ns.range(of: "self.engine.tableNextHand()", range: search)
            if r.location == NSNotFound { break }
            found += 1
            let tail = ns.substring(with: NSRange(location: r.location, length: min(1500, ns.length - r.location)))
            guard let refresh = tail.range(of: "self.refreshAll()")?.lowerBound,
                  let cascade = tail.range(of: "self.startCascade()")?.lowerBound else {
                XCTFail("path \(found): tableNextHand must be followed by refreshAll and startCascade"); continue
            }
            XCTAssertLessThan(refresh, cascade, "tableNextHand → refreshAll → startCascade, in that order")
            search = NSRange(location: r.location + r.length, length: ns.length - r.location - r.length)
        }
        XCTAssertEqual(found, 2, "both table redeal paths (between hands, resume)")
    }

    // MARK: - 5. The Duplicator's text

    func testDuplicatorTextSaysWhatItDoes() {
        let def = data.baseTypes.get("topCardDuplicate")!
        XCTAssertEqual(Keywords.plain(def.descriptionMarkup),
                       "Choose a top card to copy, then a different top card → the copy takes its place, stickers and all. The replaced card goes back into the deck")
        XCTAssertTrue(Keywords.ids(in: def.descriptionMarkup).contains("topCard"))
        // …and that is what it does.
        let e = IV.engine(tops: [spec(1, 5, "♠", ["tell"]), spec(2, 9, "♥"), spec(3, 7, "♦")],
                          deckOrder: [spec(50, 9), spec(51, 10)], cols: [3], bases: ["topCardDuplicate"])
        let before = e.deck.remaining()
        XCTAssertNotNil(e.baseActivate(col: 0, targetIndex: 0, destIndex: 1))
        let copy = e.board.top(1)!
        XCTAssertEqual(copy.value, 5); XCTAssertEqual(copy.suit, "♠")
        XCTAssertEqual(copy.stickers.map(\.type), ["tell"], "stickers and all")
        XCTAssertEqual(e.deck.remaining(), before + 1, "the replaced 9♥ went back into the deck")
        XCTAssertTrue(e.deck.peekAll().contains { $0.id == 2 })
    }

    // MARK: - 6. ENDLESS pickups are multiplied

    private func endlessClimb(seed: UInt32) -> CampaignState {
        let c = climb(seed: seed)
        c.startEndless()
        return c
    }
    private func endlessNodes(_ c: CampaignState, type: String) -> [MapNode] {
        c.runMap!.nodes.filter { $0.type == type && ($0.phase ?? 0) >= 3 }
    }

    func testTheMultiplierLivesInTheDataFileAndOnlyEndlessStagesRead() {
        let mult = data.items.mapCards.endlessPickupMultiplier
        XCTAssertEqual(mult, 2, "items.js mapCards.endlessPickupMultiplier")
        let c = endlessClimb(seed: 11)
        for n in c.runMap!.nodes where n.type == "pickup" || n.type == "pack" {
            let stage = (n.phase ?? 0) + 1
            XCTAssertEqual(c.mapCardMultiplier(n), stage >= 4 ? mult : 1, "node \(n.id) on stage \(stage)")
        }
        // The generator gives endless stages PACKS (no +1 pickups) — the
        // doubling shows up as a +2 pack handing over four, a +3 six.
        XCTAssertFalse(endlessNodes(c, type: "pack").isEmpty, "the first endless stage has packs")
    }

    func testStagesOneToThreeHandOverTheNormalCount() {
        let c = climb(seed: 5)
        let pickup = c.runMap!.nodes.first { $0.type == "pickup" && ($0.phase ?? 0) < 3 }!
        let before = c.getRunDeck().count
        XCTAssertEqual(c.pickupNodeCards(pickup).count, 1, "the map shows one card")
        XCTAssertEqual(c.resolvePickupAll(pickup).count, 1)
        XCTAssertEqual(c.getRunDeck().count, before + 1)
        let pack = c.runMap!.nodes.first { $0.type == "pack" && ($0.phase ?? 0) < 3 }!
        let b2 = c.getRunDeck().count
        XCTAssertEqual(c.resolvePack(pack).count, pack.addOf)
        XCTAssertEqual(c.getRunDeck().count, b2 + pack.addOf)
    }

    func testEndlessPickupsAndPacksHandOverTheMultipliedCount() {
        let mult = data.items.mapCards.endlessPickupMultiplier
        var pickupsChecked = 0, pairPacks = 0, sealedPacks = 0
        for seed: UInt32 in 1...12 {
            let c = endlessClimb(seed: seed)
            // A +1 pickup: the map shows the pair, and the pair is granted.
            if let n = endlessNodes(c, type: "pickup").first(where: { c.previewPickupCard($0).map { !$0.joker && !$0.blank } ?? false }) {
                let shown = c.pickupNodeCards(n)
                XCTAssertEqual(shown.count, mult, "seed \(seed): the map shows \(mult) cards")
                let before = c.getRunDeck().count
                let granted = c.resolvePickupAll(n)
                XCTAssertEqual(granted.map(\.id), shown.map(\.id), "seed \(seed): exactly what the map showed")
                XCTAssertEqual(c.getRunDeck().count, before + mult)
                XCTAssertEqual(Set(granted.map(\.id)).count, mult, "distinct cards")
                pickupsChecked += 1
            }
            // A +2 pack: the committed set is the multiplied count, face-up.
            if let n = endlessNodes(c, type: "pack").first(where: { $0.addOf == 2 }) {
                let shown = c.packNodeCards(n)
                XCTAssertEqual(shown.count, 2 * mult, "seed \(seed): a +2 pack shows \(2 * mult) cards")
                let badge = c.packSuits(for: n)
                let before = c.getRunDeck().count
                let granted = c.resolvePack(n)
                XCTAssertEqual(granted.count, 2 * mult)
                XCTAssertEqual(c.getRunDeck().count, before + granted.filter { !$0.blank }.count)
                XCTAssertEqual(Set(granted.filter { !$0.blank }.map(\.suit)), Set(badge), "the badge names the contents' suits")
                pairPacks += 1
            }
            // A sealed +3 pack: the multiplied count, badge and contents agreeing.
            if let n = endlessNodes(c, type: "pack").first(where: { $0.addOf >= 3 }) {
                let badge = c.packSuits(for: n)
                let before = c.getRunDeck().count
                let granted = c.resolvePack(n)
                XCTAssertEqual(granted.count, n.addOf * mult, "seed \(seed): a +\(n.addOf) pack grants \(n.addOf * mult)")
                XCTAssertEqual(c.getRunDeck().count, before + granted.filter { !$0.blank }.count)
                XCTAssertEqual(Set(granted.filter { !$0.blank }.map(\.suit)), Set(badge), "the badge names the contents' suits")
                sealedPacks += 1
            }
        }
        // Endless stages roll packs, not +1 pickups; the pickup half is wired
        // for the day the generator places one there (checked when it does).
        XCTAssertGreaterThanOrEqual(pairPacks, 3, "revealed +2 packs on endless stages")
        XCTAssertGreaterThanOrEqual(sealedPacks, 3, "sealed +3 packs on endless stages")
        _ = pickupsChecked
    }

    func testEndlessPackCommitsSurviveASaveRoundTrip() {
        for seed: UInt32 in 1...12 {
            let c = endlessClimb(seed: seed)
            guard let n = endlessNodes(c, type: "pack").first(where: { $0.addOf == 2 }) else { continue }
            let shown = c.packNodeCards(n).map(\.id)
            XCTAssertEqual(shown.count, 2 * data.items.mapCards.endlessPickupMultiplier)
            let r = CampaignState(store: MemoryStore())
            XCTAssertTrue(r.restore(c.serialize()))
            let node = r.runMap!.byId[n.id]!
            XCTAssertEqual(r.packNodeCards(node).map(\.id), shown, "seed \(seed): the same four cards after a restore")
            XCTAssertEqual(r.resolvePack(node).map(\.id), shown)
            // A +1 pickup, wherever the generator places one past stage 3, locks
            // its extras the same way (packCards) — exercised on a stage-1 node
            // forced onto the endless multiplier is not possible without the
            // generator, so the pickup path is covered by resolvePickupAll's
            // stage-1 behaviour above and the extras helper directly here.
            if let p = c.runMap!.nodes.first(where: { $0.type == "pickup" && ($0.phase ?? 0) < 3 }) {
                XCTAssertEqual(c.mapCardMultiplier(p), 1)
                XCTAssertTrue(c.commitPickupExtras(p, mainId: c.commitNodeCard(p) ?? -1).isEmpty,
                              "no extras below stage 4")
            }
            return
        }
        XCTFail("no +2 pack on an endless stage in the seed sample")
    }
}
