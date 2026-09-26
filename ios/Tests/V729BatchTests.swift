import XCTest
@testable import GameCore

/// v7.29 — Envy +4; the sticker cap at THREE (and the 4-sticker save
/// migration); the Commons pair on the campaign's DECK-CHANGE hook; peeks
/// one card at a time; the card-first feed grammar with batched
/// conversions; the assist glow's own layer; Cursable on the same line.
final class V729BatchTests: XCTestCase {
    private let data = GameData.shared

    private func spec(_ id: Int, _ rank: Int, _ suit: String = "♠",
                      _ stickers: [String] = []) -> CardSpec { IV.spec(id, rank, suit, stickers) }
    private func climb(seed: UInt32 = 7, deck: String = "pink") -> CampaignState {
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
    /// Every feed line an engine produces, rendered through the real grammar.
    private func feedLines(_ e: GameEngine) -> () -> [String] {
        var lines: [String] = []
        e.feed = { klass, id, label, values, detail, actor in
            if let l = EventFeed.message(klass: klass, id: id, label: label, values: values,
                                         detail: detail, actor: actor) { lines.append(l) }
        }
        return { lines }
    }
    private func logLines(_ e: GameEngine) -> [String] { e.run.log.flatMap { [$0.title] + $0.lines } }

    // MARK: - 1. Envy → +4 per ♥-topped pile

    func testEnvyPaysFourPerHeartToppedPile() {
        let def = data.pillarTypes.get("envy")!
        XCTAssertEqual(def.num("value", 0), 4, "items.js: value 4 (was 2)")
        XCTAssertEqual(Keywords.plain(def.descriptionMarkup),
                       "At deal end → +4 coins per pile in this column with a ♥")
        // One column of three piles, two of them ♥-topped → 2 × 4.
        let e = IV.engine(tops: [spec(1, 5, "♥"), spec(2, 6, "♥"), spec(3, 6, "♣")],
                          deckOrder: [spec(50, 9)], cols: [3], pillars: ["envy"])
        let line = e.computePillarPayout().lines.first { $0.id == "envy" || $0.label == "Envy" }
        XCTAssertEqual(line?.amount, 8, "two ♥-topped piles × 4")
    }

    // MARK: - 2. The sticker cap is THREE, on every path

    func testStickerCapIsThreeOnEveryPath() {
        XCTAssertEqual(data.items.maxStickersPerCard, 3, "items.js: three (was four)")
        // THE SHARED RULE — every picker, pack, grant, Wild Sticker, Flypaper,
        // mystery grant and Old Joker path asks CardRules.stickerEligible.
        // (v7.32: Quick Bury went ♣-only — Donate stands in as the unrestricted third.)
        let full = spec(1, 9, "♠", ["gainCoin", "tell", "donate"])
        XCTAssertFalse(CardRules.stickerEligible(full, "revealer", data: data), "a 3-stack takes no fourth (spec)")
        XCTAssertFalse(CardRules.stickerEligible(DeckManager.toCard(full, data: data), "revealer", data: data),
                       "a 3-stack takes no fourth (live card)")
        XCTAssertTrue(CardRules.stickerEligible(spec(2, 9, "♠", ["gainCoin", "tell"]), "donate", data: data),
                      "a 2-stack still takes its third")
        // The campaign write (store buy, inventory, the Old Joker's stickers,
        // Wild Sticker, mystery grants → applyStickerToCard).
        let c = climb()
        let id = c.getRunDeck().first { !$0.joker && !$0.blank }!.id
        for t in ["gainCoin", "tell", "donate"] { XCTAssertTrue(c.applyStickerDirect(id, t), t) }
        XCTAssertFalse(c.canApplyStickerById(id, "revealer"), "the picker greys the fourth out")
        XCTAssertFalse(c.applyStickerDirect(id, "revealer"), "…and the write refuses it")
        XCTAssertEqual(c.findById(id)!.stickers.count, 3)
        // The in-deal grant (Flypaper / Sticker Spray → projectStickerOntoCard).
        let e = IV.engine(tops: [full, spec(2, 6), spec(3, 7)], deckOrder: [spec(50, 9)])
        XCTAssertFalse(e.projectStickerOntoCard(e.board.top(0), "revealer"))
        XCTAssertEqual(e.board.top(0)!.stickers.count, 3)
        // A conversion swaps one for one — a full card still converts.
        XCTAssertNotNil(e.rollStickerPathCurse(for: DeckManager.toCard(spec(4, 9, "♠", ["gainCoin", "tell"]), data: data)))
    }

    /// THE MIGRATION: a saved card wearing four keeps its first three — the
    /// array is in application order, so the dropped one is the NEWEST.
    func testASavedFourStackDropsItsNewestStickerOnLoad() {
        let c = climb()
        let id = c.getRunDeck().first { !$0.joker && !$0.blank }!.id
        let i = c.baseDeck.firstIndex { $0.id == id }!
        c.baseDeck[i].stickers = ["gainCoin", "tell", "quickBury", "donate"].map { StickerRecord(type: $0) }
        let blob = c.serialize()
        DebugEventLog.shared.clear()
        defer { DebugEventLog.shared.clear() }
        let r = CampaignState(store: MemoryStore())
        XCTAssertTrue(r.restore(blob))
        XCTAssertEqual(r.findById(id)!.stickers.map(\.type), ["gainCoin", "tell", "quickBury"],
                       "the fourth — the most recently added — is the one dropped")
        XCTAssertTrue(DebugEventLog.shared.lines.contains { $0.contains("save migration") && $0.contains("dropped donate") },
                      "the trim is logged: \(DebugEventLog.shared.lines)")
        // A card AT the cap is untouched, order intact.
        c.baseDeck[i].stickers = ["quickBury", "tell", "gainCoin"].map { StickerRecord(type: $0) }
        let r2 = CampaignState(store: MemoryStore())
        XCTAssertTrue(r2.restore(c.serialize()))
        XCTAssertEqual(r2.findById(id)!.stickers.map(\.type), ["quickBury", "tell", "gainCoin"])
        // The decoder itself, with a convertedFrom on the kept tail.
        var four = spec(9, 9, "♥", ["gainCoin", "tell"])
        four.stickers.append(StickerRecord(type: "mute", convertedFrom: "quickBury"))
        four.stickers.append(StickerRecord(type: "donate"))
        let decoded = CampaignState.decodeCard(CampaignState.encodeCard(four))!
        XCTAssertEqual(decoded.stickers.map(\.type), ["gainCoin", "tell", "mute"])
        XCTAssertEqual(decoded.stickers[2].convertedFrom, "quickBury", "the kept records keep their provenance")
    }

    func testAMidDealSnapshotTrimsAFourStackTheSameWay() {
        let specs: [CardSpec?] = [spec(1, 9, "♠", ["gainCoin", "tell", "quickBury"]), spec(2, 6), spec(3, 7)]
        let e = IV.engine(tops: specs, deckOrder: [spec(50, 9), spec(51, 4)])
        e.board.top(0)!.stickers.append(StickerRecord(type: "donate"))   // an old snapshot's four
        XCTAssertEqual(e.board.top(0)!.stickers.count, 4)
        let twin = IV.engine(tops: specs, deckOrder: [spec(50, 9), spec(51, 4)])
        XCTAssertTrue(twin.restoreSnapshot(e.snapshot()))
        XCTAssertEqual(twin.board.top(0)!.stickers.map(\.type), ["gainCoin", "tell", "quickBury"],
                       "the newest (donate) is dropped on the mid-deal restore too")
    }

    // MARK: - 3. The Commons pair re-evaluate on EVERY deck change

    /// The start deck is a seeded SUBSET of the 52, so every expectation
    /// here is read off `commonsCensus()` rather than assumed. The carriers
    /// start off-census (a rank that isn't most-held, a suit that isn't most
    /// common) so the apply itself is a visible rewrite.
    private func commonsClimb() -> (c: CampaignState, rankId: Int, suitId: Int) {
        let c = climb()
        let census = c.commonsCensus()
        let deck = c.getRunDeck().filter { !$0.joker && !$0.blank }
        let r = deck.first { $0.currentRank != census.rank }!.id
        let s = deck.first { $0.suit != census.suit && $0.id != r }!.id
        XCTAssertTrue(c.applyStickerDirect(r, "becomeCommonRank"))
        XCTAssertTrue(c.applyStickerDirect(s, "becomeCommonSuit"))
        return (c, r, s)
    }
    private func assertFollows(_ c: CampaignState, _ rankId: Int, _ suitId: Int,
                               _ path: String, file: StaticString = #filePath, line: UInt = #line) {
        let census = c.commonsCensus()
        XCTAssertEqual(c.findById(rankId)!.currentRank, census.rank!, "\(path): the rank carrier IS the most-held rank",
                       file: file, line: line)
        XCTAssertEqual(c.findById(suitId)!.suit, census.suit!, "\(path): the suit carrier IS the most common suit",
                       file: file, line: line)
    }
    /// An owned, ordinary, non-carrier card matching `where`.
    private func pick(_ c: CampaignState, not: Set<Int>, _ ok: (CardSpec) -> Bool = { _ in true }) -> CardSpec {
        c.getRunDeck().first { !$0.joker && !$0.blank && !not.contains($0.id) && ok($0) }!
    }

    func testCarriersTakeTheCensusTheMomentTheStickerLands() {
        let c = climb()
        let census = c.commonsCensus()
        let (_, r, s) = { () -> (CampaignState, Int, Int) in
            let deck = c.getRunDeck().filter { !$0.joker && !$0.blank }
            let r = deck.first { $0.currentRank != census.rank }!.id
            let s = deck.first { $0.suit != census.suit && $0.id != r }!.id
            return (c, r, s)
        }()
        let rankBefore = c.findById(r)!.currentRank, suitBefore = c.findById(s)!.suit
        XCTAssertTrue(c.applyStickerDirect(r, "becomeCommonRank"))
        XCTAssertTrue(c.applyStickerDirect(s, "becomeCommonSuit"))
        XCTAssertNotEqual(c.findById(r)!.currentRank, rankBefore, "the apply itself rewrote the rank")
        XCTAssertEqual(c.findById(r)!.currentRank, census.rank)
        XCTAssertNotEqual(c.findById(s)!.suit, suitBefore, "…and the suit")
        XCTAssertEqual(c.findById(s)!.suit, census.suit)
        assertFollows(c, r, s, "apply")
    }

    func testEveryDeckChangePathReEvaluatesTheCarriers() {
        let (c, r, s) = commonsClimb()
        var pings = 0
        c.onDeckChanged = { pings += 1 }
        let carriers: Set<Int> = [r, s]

        // COPIER (copyDeckCard): six copies of one off-census card make its
        // rank most-held (no rank holds more than four in a fresh deck).
        let target = pick(c, not: carriers) { $0.currentRank != c.commonsCensus().rank }
        for _ in 0..<6 { XCTAssertNotNil(c.copyDeckCard(target.id)) }
        XCTAssertEqual(c.findById(r)!.currentRank, target.currentRank, "copyDeckCard: the carrier took the new majority")
        assertFollows(c, r, s, "copyDeckCard")
        XCTAssertGreaterThan(pings, 0, "the live deal is pinged")

        // COPIER, REPLACING (copyDeckCard(_:replacing:)).
        let other = pick(c, not: carriers) { $0.currentRank != target.currentRank }
        let aCopy = pick(c, not: carriers) { $0.currentRank == target.currentRank && $0.id != target.id }
        XCTAssertNotNil(c.copyDeckCard(other.id, replacing: aCopy.id))
        assertFollows(c, r, s, "copyDeckCard(replacing:)")

        // PURGE (removeDeckCard): cut the majority rank down until it is gone.
        var before = pings
        while let victim = c.getRunDeck().first(where: { $0.currentRank == target.currentRank && !carriers.contains($0.id) && !$0.joker }) {
            XCTAssertTrue(c.removeDeckCard(victim.id))
        }
        XCTAssertNotEqual(c.findById(r)!.currentRank, target.currentRank, "the majority is gone — the carrier moved")
        assertFollows(c, r, s, "removeDeckCard")
        XCTAssertGreaterThan(pings, before)

        // GRANTS (mint + ownedIds append — the draft / windfall path).
        before = pings
        _ = c.debugAddRandomCards(6)
        assertFollows(c, r, s, "grant")
        XCTAssertGreaterThan(pings, before)

        // PACK (resolvePack) and the +1 PICKUP (resolvePickup).
        if let pack = c.runMap?.nodes.first(where: { $0.type == "pack" }) {
            before = pings
            XCTAssertFalse(c.resolvePack(pack).isEmpty)
            assertFollows(c, r, s, "resolvePack")
            XCTAssertGreaterThan(pings, before)
        } else { XCTFail("no pack node on the map") }
        if let pickup = c.runMap?.nodes.first(where: { $0.type == "pickup" }) {
            before = pings
            XCTAssertNotNil(c.resolvePickup(pickup))
            assertFollows(c, r, s, "resolvePickup")
            XCTAssertGreaterThan(pings, before)
        } else { XCTFail("no pickup node on the map") }

        // THE OLD JOKER's rank / suit offers and the Transmute-style rewrites.
        for _ in 0..<6 { XCTAssertTrue(c.setCardRank(pick(c, not: carriers) { $0.currentRank != 12 }.id, to: 12)) }
        XCTAssertEqual(c.findById(r)!.currentRank, 12, "setCardRank: Q became most-held")
        assertFollows(c, r, s, "setCardRank")
        var guardCount = 0
        while c.commonsCensus().suit != "♥", guardCount < 60 {
            XCTAssertTrue(c.setCardSuit(pick(c, not: carriers) { $0.suit != "♥" }.id, to: "♥"))
            guardCount += 1
        }
        XCTAssertEqual(c.findById(s)!.suit, "♥", "setCardSuit: ♥ became most common")
        assertFollows(c, r, s, "setCardSuit")
        _ = c.transmuteRankToRank(12, to: 3)
        assertFollows(c, r, s, "transmuteRankToRank")
        _ = c.transmuteRankToSuit(3, suit: "♣")
        assertFollows(c, r, s, "transmuteRankToSuit")

        // THE OLD JOKER's DUPLICATE (applyJokerDuplicate).
        let src = pick(c, not: carriers)
        let gone = pick(c, not: carriers.union([src.id]))
        XCTAssertNotNil(c.applyJokerDuplicate(sourceId: src.id, replaceId: gone.id, sticker: "gainCoin"))
        assertFollows(c, r, s, "applyJokerDuplicate")

        // A STICKER on some OTHER card that rewrites its rank (a deck change too).
        XCTAssertTrue(c.applyStickerDirect(pick(c, not: carriers) { $0.currentRank < 14 && $0.stickers.isEmpty }.id, "rankUp"))
        assertFollows(c, r, s, "applyStickerDirect")

        // SCRUB (scrubDeckCard) on a carrier: the sticker leaves, the card
        // keeps the face it has and stops following.
        let held = c.findById(r)!.currentRank
        XCTAssertTrue(c.scrubDeckCard(r))
        XCTAssertTrue(c.findById(r)!.stickers.isEmpty)
        XCTAssertEqual(c.findById(r)!.currentRank, held, "no revert — the rewrite was durable")
        let shift = pick(c, not: carriers) { $0.currentRank != held }
        var copies = 0
        while c.commonsCensus().rank != shift.currentRank, copies < 40 {
            XCTAssertNotNil(c.copyDeckCard(shift.id)); copies += 1
        }
        XCTAssertEqual(c.commonsCensus().rank, shift.currentRank, "the census moved to \(shift.currentRank)")
        XCTAssertEqual(c.findById(r)!.currentRank, held, "…and a scrubbed card no longer follows the census")
        XCTAssertEqual(c.findById(s)!.suit, c.commonsCensus().suit!, "the suit carrier still does")
    }

    func testTheDealtCardReadsTheRewrite() {
        // The dealt LiveCard is built off the campaign spec — so a deal
        // started after a change shows the new face (label + colour).
        let (c, r, s) = commonsClimb()
        let target = pick(c, not: [r, s]) { $0.currentRank != c.commonsCensus().rank }
        for _ in 0..<6 { XCTAssertNotNil(c.copyDeckCard(target.id)) }
        let live = DeckManager.toCard(c.findById(r)!, data: data)
        XCTAssertEqual(live.value, target.currentRank)
        XCTAssertEqual(live.label, DeckManager.ranks.first { $0.value == target.currentRank }!.label)
        let liveS = DeckManager.toCard(c.findById(s)!, data: data)
        XCTAssertEqual(liveS.suit, c.commonsCensus().suit)
        XCTAssertEqual(liveS.red, liveS.suit == "♥" || liveS.suit == "♦")
    }

    func testRestoreReEvaluatesAStaleCarrierAndRoundTrips() {
        let (c, r, s) = commonsClimb()
        let target = pick(c, not: [r, s]) { $0.currentRank != c.commonsCensus().rank }
        for _ in 0..<6 { XCTAssertNotNil(c.copyDeckCard(target.id)) }
        let census = c.commonsCensus()
        var blob = c.serialize()
        // A pre-v7.29 save: the carriers were written at deal start, so a
        // deck change after the last deal left them stale. Fake it: the rank
        // carrier saved one rank off, the suit carrier on another suit.
        let staleRank = census.rank == 14 ? 2 : 14
        let staleSuit = census.suit == "♠" ? "♣" : "♠"
        let deckArr = blob["baseDeck"]!.asArray!.map { card -> JSONValue in
            guard var o = card.asObject, let cid = o["id"]?.asNumber else { return card }
            if Int(cid) == r { o["currentRank"] = .number(Double(staleRank)) }
            if Int(cid) == s { o["suit"] = .string(staleSuit) }
            return .object(o)
        }
        blob["baseDeck"] = .array(deckArr)
        let restored = CampaignState(store: MemoryStore())
        XCTAssertTrue(restored.restore(blob))
        XCTAssertEqual(restored.findById(r)!.currentRank, census.rank, "restore is a deck write — the carrier re-reads")
        XCTAssertEqual(restored.findById(s)!.suit, census.suit)
        // And an already-consistent save round-trips unchanged.
        let again = CampaignState(store: MemoryStore())
        XCTAssertTrue(again.restore(restored.serialize()))
        XCTAssertEqual(again.baseDeck.map { "\($0.id):\($0.currentRank)\($0.suit)" },
                       restored.baseDeck.map { "\($0.id):\($0.currentRank)\($0.suit)" })
    }

    func testNoDealStartFireAnyMore() {
        // A bare engine deals the specs it is given — no rewrite at deal start.
        let e = IV.engine(tops: [spec(1, 9), spec(2, 9), spec(3, 5)],
                          deckOrder: [spec(50, 2, "♥", ["becomeCommonRank"]), spec(51, 3, "♦", ["becomeCommonSuit"]),
                                      spec(52, 9), spec(53, 9)])
        let cards = e.deck.peekAll()
        XCTAssertEqual(cards.first { $0.id == 50 }?.value, 2, "the engine never rewrites a carrier")
        XCTAssertEqual(cards.first { $0.id == 51 }?.suit, "♦")
        XCTAssertFalse(logLines(e).contains { $0.contains("Common Touch fired") })
        XCTAssertFalse(logLines(e).contains { $0.contains("Common Thread fired") })
        XCTAssertEqual(Keywords.plain(data.stickerTypes.get("becomeCommonRank")!.descriptionMarkup),
                       "This card becomes your most-held rank. Updates whenever your deck changes. Cursable")
    }

    // MARK: - 4. Peeks show ONE card at a time

    func testTwinSparkPeeksOneCardPerDraw() {
        let e = IV.engine(tops: [spec(1, 9), spec(2, 7, "♦"), spec(3, 7, "♣"), spec(4, 5)],
                          deckOrder: [spec(50, 7, "♥", ["twinSpark"]), spec(51, 2), spec(52, 3), spec(53, 4)])
        e.guess(0, .lower)
        XCTAssertEqual(e.run.peekNextCount, 2, "two rank twins → two peeks armed")
        XCTAssertEqual(e.peekedCards().map(\.id), [51], "only the NEXT card shows")
        e.guess(1, .lower)   // 2 on 7: correct — spends a peek
        XCTAssertEqual(e.run.peekNextCount, 1)
        XCTAssertEqual(e.peekedCards().map(\.id), [52], "the second peek shows the new next card")
        e.guess(2, .lower)   // 3 on 7: correct — the last peek
        XCTAssertEqual(e.run.peekNextCount, 0)
        XCTAssertEqual(e.peekedCards().map(\.id), [], "nothing left to show")
        XCTAssertEqual(Keywords.plain(data.stickerTypes.get("twinSpark")!.descriptionMarkup),
                       "Peek the next card, one draw at a time, X times — X = piles with a rank match. Cursable")
    }

    // MARK: - 5. The feed leads with the card; 6. conversions batch

    func testFeedGrammarLeadsWithTheTriggeringCard() {
        func msg(_ klass: String, _ id: String, _ label: String, _ v: [String: Double],
                 detail: String? = nil, actor: String? = nil) -> String? {
            EventFeed.message(klass: klass, id: id, label: label, values: v, detail: detail, actor: actor)
        }
        XCTAssertEqual(msg("sticker", "quickBury", "Quick Bury", ["buried": 2], actor: "7♠"), "7♠ → buried 2 (Quick Bury)")
        XCTAssertEqual(msg("pillar", "rankShield", "Solo Shield", ["saves": 1], actor: "7♠"), "7♠ → pile saved (Solo Shield)")
        XCTAssertEqual(msg("pillar", "envy", "Envy", ["coins": 4], actor: "7♠"), "7♠ → +4◉ (Envy)")
        XCTAssertEqual(msg("samePower", "linkPurge", "Long Odds", ["purged": 1], detail: "5♥", actor: "7♠"),
                       "7♠ → purged 5♥ (Long Odds)")
        XCTAssertEqual(msg("pillar", "flypaper", "Flypaper", ["applied": 1], detail: "K♠", actor: "7♠"),
                       "7♠ → sticker on K♠ (Flypaper)")
        XCTAssertEqual(msg("pillar", "twoWard", "Bouncer", ["cleansed": 1], detail: "7♠", actor: "7♠"),
                       "7♠ → curse removed (Bouncer)", "the cleansed card is the actor — not repeated")
        XCTAssertEqual(msg("base", "cleanseColumn", "Cleanse", ["peeled": 2], detail: "K♠", actor: "7♠"),
                       "7♠ → curses removed from K♠ (Cleanse)")
        XCTAssertEqual(msg("sticker", "tell", "Tell", ["converted": 1], detail: "9♦", actor: "9♦"),
                       "9♦ → Tell became a curse")
        XCTAssertEqual(msg("sticker", "converted", "Tell, Quick Bury, Bonus Coin", ["converted": 3], detail: "9♦", actor: "9♦"),
                       "9♦ → Tell, Quick Bury, Bonus Coin became curses")
        // No card in flight (deal start): the action stands alone, item last.
        XCTAssertEqual(msg("pillar", "suitShield", "Scarce Suit", ["fires": 1, "suits": Double(EventFeed.suitMask("♥♣"))]),
                       "buries for ♥♣ this deal (Scarce Suit)")
        // The log records the actor form.
        let log = EventFeedLog()
        log.enabled = true
        log.post(klass: "sticker", id: "quickBury", label: "Quick Bury", values: ["buried": 1], actor: "10♠")
        XCTAssertEqual(log.drainPending(), ["10♠ → buried 1 (Quick Bury)"])
    }

    func testTheEngineNamesTheLandingCardOnFeedAndLogbook() {
        let e = IV.engine(tops: [spec(1, 9), spec(2, 6), spec(3, 5)],
                          deckOrder: [spec(50, 10, "♠", ["quickBury"]), spec(51, 2), spec(52, 3)])
        let lines = feedLines(e)
        e.guess(0, .higher)   // 10♠ on 9: correct, Quick Bury buries 1
        XCTAssertTrue(lines().contains("10♠ → buried 1 (Quick Bury)"), "\(lines())")
        XCTAssertTrue(logLines(e).contains { $0.hasPrefix("⚡ 10♠ → buried 1 (Quick Bury [sticker])") },
                      "the ⚡ logbook line leads with the card too — got:\n\(logLines(e).joined(separator: "\n"))")
        // Deal-start fires carry no card: the item leads the logbook line.
        let d = IV.engine(tops: [spec(1, 9, "♠"), spec(2, 6, "♠"), spec(3, 7, "♥")],
                          deckOrder: [spec(50, 2, "♣"), spec(51, 3)], pillars: ["suitShield", nil, nil])
        XCTAssertTrue(logLines(d).contains { $0.hasPrefix("⚡ Scarce Suit [pillar] — ") }, "\(logLines(d))")
    }

    func testAKillsSeveralConversionsReadAsOneFeedLine() {
        let e = IV.engine(tops: [spec(1, 5), spec(2, 6), spec(3, 7)],
                          deckOrder: [spec(50, 3, "♠", ["tell", "quickBury", "gainCoin"]),
                                      spec(51, 4), spec(52, 4), spec(53, 4), spec(54, 4)])
        var telemetryConversions = 0
        e.telemetry = { _, _, _, values, _ in if values["converted"] != nil { telemetryConversions += 1 } }
        let lines = feedLines(e)
        e.guess(0, .higher)   // 3 on 5, higher: wrong — the carrier kills its pile
        XCTAssertFalse(e.board.isActive(0))
        let dead = e.board.piles[0].cards.last!
        let converted = 3 - dead.stickers.filter { ["tell", "quickBury", "gainCoin"].contains($0.type) }.count
        XCTAssertEqual(converted, 3, "all three flagged stickers converted")
        let conv = lines().filter { $0.contains("became") }
        XCTAssertEqual(conv.count, 1, "ONE line for the batch — got \(lines())")
        XCTAssertTrue(conv[0].hasPrefix("3♠ → "), conv[0])
        XCTAssertTrue(conv[0].hasSuffix(" became curses"), conv[0])
        for label in ["Tell", "Quick Bury", "Bonus Coin"] { XCTAssertTrue(conv[0].contains(label), conv[0]) }
        XCTAssertEqual(telemetryConversions, 3, "telemetry still counts each sticker")
        // A single conversion keeps the singular line.
        let one = IV.engine(tops: [spec(1, 5), spec(2, 6), spec(3, 7)],
                            deckOrder: [spec(50, 3, "♠", ["tell"]), spec(51, 4), spec(52, 4)])
        let l1 = feedLines(one)
        one.guess(0, .higher)
        XCTAssertEqual(l1().filter { $0.contains("became") }, ["3♠ → Tell became a curse"])
    }

    // MARK: - 7. The assist glow's own layer

    func testTheAssistGlowDrawsAboveEveryChipOnItsOwnLayer() throws {
        let layer = try source("Rendering/CRTOverlay.swift")
        XCTAssertTrue(layer.contains("static let assist: CGFloat    = 37"), "Layer.assist = card + 7")
        let pile = try source("Rendering/PileNode.swift")
        XCTAssertTrue(pile.contains("n.zPosition = Layer.assist"), "the bars sit on Layer.assist")
        // Every other on-face offset the pile uses stays below it — the chips
        // (badge row at +3, children at −idx), plaque +2, ring +4, tell +5, tag +6.
        let re = try NSRegularExpression(pattern: "Layer\\.card \\+ (\\d+)")
        let ns = pile as NSString
        var offsets: [Int] = []
        for m in re.matches(in: pile, range: NSRange(location: 0, length: ns.length)) {
            offsets.append(Int(ns.substring(with: m.range(at: 1)))!)
        }
        XCTAssertFalse(offsets.isEmpty)
        XCTAssertLessThan(30 + offsets.max()!, 37, "nothing on a pile draws at or above the assist layer")
        XCTAssertFalse(pile.contains("Layer.card + 2   // on the face, under chips/text"), "the old straddling z is gone")
    }

    // MARK: - 8. Cursable rides the effect sentence

    func testCursableIsNeverOnItsOwnLine() {
        let flagged = data.stickerTypes.all().filter { $0.raw["killCurse"]?.asBool == true }
        XCTAssertGreaterThanOrEqual(flagged.count, 14)
        for def in flagged {
            XCTAssertFalse(def.descriptionMarkup.contains("\n"), "\(def.id): no line of its own")
            XCTAssertTrue(def.descriptionMarkup.hasSuffix(". [[cursable]]"), "\(def.id): \(def.descriptionMarkup)")
            XCTAssertTrue(def.description.hasSuffix(". Cursable"), "\(def.id): \(def.description)")
            XCTAssertFalse(def.description.contains(".."), "\(def.id): no doubled period")
        }
        let all = data.stickerTypes.all() + data.pillarTypes.all() + data.baseTypes.all() + data.samePowerTypes.all()
        XCTAssertFalse(all.contains { $0.descriptionMarkup.contains("\n[[cursable]]") }, "the sweep is complete")
    }
}
