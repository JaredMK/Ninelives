import XCTest
@testable import GameCore

/// v7.16 — the item-text KEYWORD vocabulary: the markup, its plain
/// rendering, the registry's vocabulary and validation, and the sweep that
/// rewrote every active description onto it.
final class V716KeywordTests: XCTestCase {
    private let data = GameData.shared
    private var everyItem: [ItemDef] {
        data.stickerTypes.all() + data.pillarTypes.all() + data.baseTypes.all() + data.samePowerTypes.all()
    }

    func testVocabularyLoadsFromItemsAndInstalls() {
        let ids = data.items.keywords.map(\.id)
        XCTAssertEqual(ids, ["match", "cursable", "fullDeck", "tell", "peek", "bury", "purge", "mostHeld",
                             "emptyRank", "safe", "dealEnd", "broke", "flatBroke", "topCard", "curse",
                             "reveal"])   // v7.22: Reveal joins (Revealer / Diamond Reveal)
        XCTAssertEqual(Keywords.vocabulary.map(\.id), ids, "installed at decode")
        for k in data.items.keywords {
            XCTAssertFalse(k.term.isEmpty, k.id); XCTAssertFalse(k.definition.isEmpty, k.id)
            XCTAssertFalse(k.definition.hasSuffix("."), "\(k.id): house style — no trailing period")
        }
        XCTAssertEqual(Keywords.entry("bury")?.term, "Bury")
        XCTAssertNil(Keywords.entry("nope"))
    }

    func testMarkupParsesPlainsAndListsIds() {
        let m = "[[match|Rank match]] → [[safe]]\n[[cursable]]"
        XCTAssertEqual(Keywords.parse(m), [
            .keyword(id: "match", display: "Rank match"), .text(" → "),
            .keyword(id: "safe", display: "Safe"), .text("\n"),
            .keyword(id: "cursable", display: "Cursable"),
        ])
        XCTAssertEqual(Keywords.plain(m), "Rank match → Safe\nCursable")
        XCTAssertEqual(Keywords.ids(in: m), ["match", "safe", "cursable"])
        XCTAssertEqual(Keywords.plain("no markup here"), "no markup here")
        XCTAssertEqual(Keywords.plain("[[unknownId]] x"), "unknownId x", "an unknown bare id falls through as its id")
        XCTAssertEqual(Keywords.plain("broken [[tell"), "broken [[tell", "malformed markup is left alone")
        XCTAssertEqual(Keywords.stripCursedPrefix("[[curse|Cursed]]. −3 coins"), "−3 coins")
        XCTAssertEqual(Keywords.stripCursedPrefix("Cursed. −3 coins"), "−3 coins")
        XCTAssertEqual(Keywords.stripCursedPrefix("+1 coin"), "+1 coin")
    }

    func testItemDefCarriesPlainAndMarkup() {
        let t = data.stickerTypes.get("tieSafe")!
        XCTAssertEqual(t.descriptionMarkup, "[[match|Rank match]] → [[safe]]. [[cursable]]")
        XCTAssertEqual(t.description, "Rank match → Safe. Cursable")
        for def in everyItem {
            XCTAssertFalse(def.description.contains("[["), "\(def.id): the plain description never leaks markup")
            for id in Keywords.ids(in: def.descriptionMarkup) {
                XCTAssertNotNil(Keywords.entry(id), "\(def.id): [[\(id)]] is not in the vocabulary")
            }
        }
    }

    func testEveryKillCurseStickerCarriesTheCursableRowAndNoProse() {
        let flagged = data.stickerTypes.all().filter { $0.raw["killCurse"]?.asBool == true }
        XCTAssertGreaterThanOrEqual(flagged.count, 14)
        for def in flagged {
            // v7.29: ONE row — Cursable rides the effect sentence after a period.
            XCTAssertFalse(def.descriptionMarkup.contains("\n"), "\(def.id): one row, no Cursable line of its own")
            XCTAssertTrue(def.descriptionMarkup.hasSuffix(". [[cursable]]"), "\(def.id): \(def.descriptionMarkup)")
            XCTAssertFalse(def.description.contains("becomes a curse"), "\(def.id): the old prose is gone")
        }
        XCTAssertFalse(everyItem.contains { $0.descriptionMarkup.contains("kills its pile → this becomes a curse") })
    }

    func testTheSweepUsesTheKeywordsWhereTheConceptsRecur() {
        let active = everyItem.filter { !$0.inactive }
        func uses(_ id: String) -> Int { active.filter { Keywords.ids(in: $0.descriptionMarkup).contains(id) }.count }
        XCTAssertGreaterThanOrEqual(uses("bury"), 15)
        XCTAssertGreaterThanOrEqual(uses("peek"), 12)
        XCTAssertGreaterThanOrEqual(uses("tell"), 8)
        XCTAssertGreaterThanOrEqual(uses("dealEnd"), 11)
        XCTAssertGreaterThanOrEqual(uses("fullDeck"), 7)
        XCTAssertGreaterThanOrEqual(uses("safe"), 7)
        XCTAssertGreaterThanOrEqual(uses("purge"), 6)
        XCTAssertGreaterThanOrEqual(uses("curse"), 20)   // the 15 curses + the curse-handling items
        XCTAssertEqual(uses("cursable"), 19, "every active kill→curse sticker (v7.25: Ward is out, the Commons pair is in; v7.32: Scout joined)")
        // …and no active description spells a keyworded concept out in prose.
        for def in active {
            let prose = Keywords.parse(def.descriptionMarkup)
                .compactMap { if case .text(let t) = $0 { return t }; return nil }.joined(separator: " ")
            for phrase in ["full deck", "At deal end", "peek next card", "shows a tell", "becomes a curse", "Cursed."] {
                XCTAssertFalse(prose.contains(phrase), "\(def.id): '\(phrase)' should be a keyword")
            }
        }
    }

    func testCampaignSubstitutionKeepsMarkupAndPlainStripsIt() {
        let c = CampaignState(store: MemoryStore())
        c.setDeck("pink"); c.setTier("regular"); c.setSeedOverride(7); c.reset()
        let def = data.pillarTypes.get("mostHeldRankTell")!
        let markup = c.itemDescriptionMarkup(def)
        XCTAssertFalse(markup.contains("{rank}"), "the rank template resolves")
        XCTAssertTrue(markup.contains("[[mostHeld|most-held]]") && markup.contains("[[tell]]"), "the keywords stay: \(markup)")
        XCTAssertEqual(c.itemDescription(def), Keywords.plain(markup))
        XCTAssertFalse(c.itemDescription(def).contains("[["))
    }
}
