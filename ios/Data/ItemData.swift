import Foundation

/// Thrown when a bundled data file fails validation. Mirrors the web build's
/// contract: every problem is reported (naming the file, the group, the item id
/// and the field), then load throws — items are never silently dropped.
public struct DataValidationError: Error, CustomStringConvertible {
    public let file: String
    public let problems: [String]
    public var description: String {
        problems.joined(separator: "\n")
        + "\n\(file) validation FAILED — \(problems.count) problem\(problems.count == 1 ? "" : "s")"
    }
}

// MARK: - Store / mystery / economy config blocks

public struct RerollConfig: Sendable { public let baseCost: Double; public let step: Double }

public struct StoreCardConfig: Sendable {
    public let label: String, icon: String, description: String
    public let price: Double, jokerPrice: Double
    /// Added to `price` for EACH sticker the minted card carries.
    public let stickerStep: Double
    /// The card slot's own sticker distribution ([maxRoll, count] pairs, same
    /// shape as packStickerOdds) — store singles roll stickers on these odds,
    /// not the pack table.
    public let stickerOdds: [[Double]]
}

public struct StoreRemovalConfig: Sendable {
    public let id: String, label: String, icon: String, description: String
    public let price: Double
    /// Added to the price for each removal already bought this climb (0 = flat).
    public let priceStep: Double
    /// v7.35: a cleared boss puts the ladder back on its first rung.
    public var resetAtBoss = false
}

/// MYSTERY SAME-POWER (v6.51): the samepower shelf slot's fixed-price unknown
/// offer — the concrete Same-Power is rolled at buy time, then kept or
/// discarded. The class weight above is unchanged, so the shelf encounter
/// rate matches the old individual same-power rate.
public struct StoreMysterySamePowerConfig: Sendable {
    public let label: String, icon: String, description: String
    public let price: Double
}

/// A ONE-SHOT store SERVICE (v7.22): a rolled shelf slot (class "service")
/// whose purchase opens a choose-a-card picker and applies a deck operation
/// to the pick (the Copier duplicates a card, the Scrub strips it bare).
/// Charged AT CONFIRM, like the Purge — never through buyMixedSlot.
public struct StoreServiceDef: Sendable, Equatable {
    public let id: String, label: String, icon: String, description: String
    public let price: Double
}

public struct StoreConfig: Sendable {
    /// Shelf slot count.
    public let slots: Int
    /// Max slots of one item type per visit.
    public let typeCap: Int
    public let reroll: RerollConfig
    /// CLASS-FIRST store roll: every slot picks its class by these weights.
    public let classWeights: [String: Double]
    public let tierWeights: [String: Double]
    public let card: StoreCardConfig
    public let removal: StoreRemovalConfig
    public let mysterySamePower: StoreMysterySamePowerConfig
    /// The "service" class pool (v7.22) — `classWeights["service"]` is its
    /// shelf weight. Validated fail-loud: id/label non-empty, price > 0.
    public let services: [StoreServiceDef]
    public let raw: [String: JSONValue]

    /// The service def behind a "service" slot id (nil = unknown id).
    public func service(_ id: String) -> StoreServiceDef? {
        services.first { $0.id == id }
    }
}

public struct AmbushConfig: Sendable { public let cards: Double, piles: Double, bounty: Double }

/// v7.19 THE STANDOFF (`mystery.standoff`): the Kowboy's alternating-turns
/// duel. `killLimit` kills LOSES; `aiBestPile`/`aiCorrectCall` are his two
/// odds knobs (1 − each = how often he goes rogue). v7.22: the flat
/// `prizePurges` knob retired — the prize is the kill MARGIN
/// (`Standoff.prizeMargin`).
public struct StandoffConfig: Sendable {
    public let piles: Int
    public let killLimit: Int
    public let aiBestPile: Double
    public let aiCorrectCall: Double
}

/// v7.19 CALL THE SUIT (`mystery.callTheSuit`): the Kowboy's third game —
/// Red or Black's shape on the suit axis. `payoutMult` multiplies the
/// LARGEST pile's card count into the coin payout.
public struct CallTheSuitConfig: Sendable {
    public let piles: Int
    public let payoutMult: Int
}

/// THE OLD JOKER — every knob for the recurring "?"-node character. Nothing
/// about him is hardcoded in logic; this is the whole tuning surface.
public struct OldJokerConfig: Sendable {
    /// Relative odds per offer; only ELIGIBLE offers are rolled.
    /// (His SHARE of ? nodes lives in `mystery.characterWeights`.)
    public let weights: [String: Double]
    /// The whole decoded section — per-event knobs are read via `num`/`ints`.
    public let raw: [String: JSONValue]

    /// The offer keys, in the fixed order the weighted roll walks them.
    /// v7.23: EIGHTS retired into MEET IN THE MIDDLE (Ace+2 → 8 was the
    /// middle rule's edge case); the four rank reshapers took its slot.
    public static let offerKeys = [
        "buyout", "swap", "purge", "ride", "cut",
        "marker", "blindSwap", "twoDoors", "insurance", "refund",
        "freeShop", "purgeReset", "rankToSuit", "rankToRank", "meetMiddle",
        "blessingCurse", "thirsty", "duplicate",
        "jokerForPillars", "stripStickers",
    ]

    /// A numeric knob inside one offer's block, e.g. `num("marker", "repayMult", 1.5)`.
    public func num(_ event: String, _ key: String, _ fallback: Double) -> Double {
        raw[event]?.asObject?[key]?.asNumber ?? fallback
    }
    public func int(_ event: String, _ key: String, _ fallback: Int) -> Int {
        Int(num(event, key, Double(fallback)))
    }
    public func string(_ event: String, _ key: String, _ fallback: String) -> String {
        raw[event]?.asObject?[key]?.asString ?? fallback
    }
    public func strings(_ event: String, _ key: String) -> [String] {
        raw[event]?.asObject?[key]?.asArray?.compactMap(\.asString) ?? []
    }
}

/// v7.27: face-up MAP CARDS' sticker roll (items.js `mapCards`): the chance a
/// +1 pickup or a revealed pack card carries ONE random sticker, rolled when
/// the node locks its card. 0 = the old bare rule.
public struct MapCardsConfig: Sendable {
    public let stickerChance: Double
    /// v7.31: how many times its normal count a card node on an ENDLESS
    /// stage (stage 4+) hands over — 1 = no change.
    public let endlessPickupMultiplier: Int
    public init(stickerChance: Double, endlessPickupMultiplier: Int = 1) {
        self.stickerChance = stickerChance
        self.endlessPickupMultiplier = endlessPickupMultiplier
    }
}

/// v7.26: per-deck knobs that live in items.js (`decks.<id>`) — the one
/// hand-editable data file. The deck RULES (start deck, stickers, pre-equip,
/// the suit-subset flag itself) stay in meta.json.
public struct DecksConfig: Sendable {
    public let raw: [String: JSONValue]
    public init(raw: [String: JSONValue]) { self.raw = raw }
    /// BLUBBERY's suit-count roll: how many suits a regular deal plays
    /// (2 / 3 / 4) by relative weight. Missing → an even third each. A
    /// 1-suit deal is never rolled (keys outside 2…4 are ignored).
    public func suitCountWeights(_ deckId: String) -> [Int: Double] {
        var out: [Int: Double] = [:]
        if let w = raw[deckId]?.asObject?["suitCountWeights"]?.asObject {
            for (k, v) in w { if let n = Int(k), (2...4).contains(n), let d = v.asNumber, d > 0 { out[n] = d } }
        }
        return out.isEmpty ? [2: 1, 3: 1, 4: 1] : out
    }
    /// v7.35 SLYREX: the chance a card taken off the map arrives as a 2 or
    /// an Ace (`decks.<id>.polarPickupChance`; 0 = the deck has no such rule).
    public func polarPickupChance(_ deckId: String) -> Double {
        min(1, max(0, raw[deckId]?.asObject?["polarPickupChance"]?.asNumber ?? 0))
    }
}

public struct MysteryConfig: Sendable {
    public let weights: [String: Double]
    /// WHO takes a ? node — the character rolls FIRST (oldJoker / queen /
    /// two), then the winner's own pool rolls by `weights`.
    public let characterWeights: [String: Double]
    /// [min,max] coin bonus per stage index.
    public let coinRangeByStage: [[Double]]
    /// [min,max] integer card grant.
    public let cardGrantRange: [Int]
    public let ambush: AmbushConfig
    /// v7.18 THE KOWBOY's Red or Black: how many piles his game deals
    /// (`mystery.redOrBlack.piles`).
    public let redOrBlackPiles: Int
    /// v7.19 THE STANDOFF: the Kowboy's second game (`mystery.standoff`).
    public let standoff: StandoffConfig
    /// v7.19 CALL THE SUIT: the Kowboy's third game (`mystery.callTheSuit`).
    public let callTheSuit: CallTheSuitConfig
    /// v7.21 THE KOWBOY AS A MAP FEATURE (`mystery.kowboy`): at generation
    /// each rolled deal node flips to a Kowboy node at `kowboyDealChance`;
    /// `kowboyGames` weights roll which of his games the node plays.
    public let kowboyDealChance: Double
    public let kowboyGames: [String: Double]
    public let raw: [String: JSONValue]
    /// The mystery outcome keys, in the fixed order the validator enforces —
    /// which is also the order the weighted roll walks them in.
    /// v7.21: the Kowboy's games LEFT the pool (he is a map feature now).
    public static let outcomeKeys = [
        "coinBonus", "cards", "stickerPack", "freeRemoval", "stickerStrip",
        "joker", "store", "cursedSticker", "coinLoss", "ambush",
        "stickerTheft", "itemTheft", "priceDouble", "shieldDrain",
        "priceOne", "freeRefresh", "freeRedeal", "shieldCharge",
        "coinDouble", "giftCard", "mammaLie", "twoGame",
    ]
    /// The characterWeights keys, in the fixed order the character roll
    /// walks them. v7.21: back to the pre-v7.18 three — the Kowboy is a map
    /// feature, never a mystery roll.
    public static let characterKeys = ["oldJoker", "queen", "two"]
    /// THE KOWBOY's games (v7.18; the Standoff and Call the Suit joined in
    /// v7.19, Blackjack and Inside or Outside in v7.23). v7.21: no longer a
    /// mystery pool — the canonical key list for his map node's game roll
    /// (`mystery.kowboy.games`), the debug jumps and `characterForKey`.
    public static let kowboyKeys = ["redOrBlack", "standoff", "callTheSuit",
                                    "blackjack", "insideOutside"]
    /// THE BEHEADED QUEEN's pool — every boon except the Windfall.
    public static let queenKeys = [
        "coinBonus", "stickerPack", "freeRemoval", "stickerStrip",
        "joker", "store", "priceOne", "freeRefresh", "freeRedeal",
        "shieldCharge", "coinDouble", "giftCard",
    ]
    /// JUST A TWO's pool — every bane, plus the Windfall (deck bloat is
    /// exactly the gift a two would give).
    public static let twoKeys = [
        "cards", "cursedSticker", "coinLoss", "ambush", "stickerTheft",
        "itemTheft", "priceDouble", "shieldDrain", "mammaLie", "twoGame",
    ]
    /// A numeric knob inside one game's block, e.g. `int("insideOutside",
    /// "payout", 1)` — the OldJokerConfig accessor's shape (v7.23).
    public func num(_ event: String, _ key: String, _ fallback: Double) -> Double {
        raw[event]?.asObject?[key]?.asNumber ?? fallback
    }
    public func int(_ event: String, _ key: String, _ fallback: Int) -> Int {
        Int(num(event, key, Double(fallback)))
    }
}

public struct EconomyConfig: Sendable {
    /// Coins for a cleared deal by its 1..3 difficulty rating (index r-1).
    public let dealPayouts: [Double]
    /// Coins for any cleared boss deal, flat.
    public let bossPayout: Double
    /// v7.33: the flat ladder × this, by stage (index stage-1; a later stage
    /// reads the last entry). Empty = no scaling.
    public let stageMultipliers: [Double]
    public let raw: [String: JSONValue]
    public func num(_ key: String, _ fallback: Double) -> Double { raw[key]?.asNumber ?? fallback }
    /// The multiplier a deal on `stage` (1-based) pays at.
    public func stageMultiplier(_ stage: Int) -> Double {
        guard stage > 0, !stageMultipliers.isEmpty else { return 1 }
        return stageMultipliers[min(stage, stageMultipliers.count) - 1]
    }
}

// MARK: - ItemData

/// The Swift twin of `ItemData` — loads + VALIDATES items.json (the JSON mirror
/// of items.js, produced by `ios/Tools/export-data.mjs`). Every registry and the
/// store's weights/prices source from here.
public struct ItemData: Sendable {
    public let stickers: [ItemDef]
    public let pillars: [ItemDef]
    public let bases: [ItemDef]
    public let samePowers: [ItemDef]
    public let packs: [ItemDef]
    public let store: StoreConfig
    /// [maxRoll, stickerCount] pairs, checked in order against a uniform 0..1
    /// roll; maxRoll strictly ascends.
    public let packStickerOdds: [[Double]]
    public let mystery: MysteryConfig
    public let oldJoker: OldJokerConfig
    public let economy: EconomyConfig
    /// v7.26: per-deck knobs (items.js `decks.<id>`).
    public let decks: DecksConfig
    /// v7.27: face-up map cards' sticker chance (items.js `mapCards`).
    public let mapCards: MapCardsConfig
    /// The hard ceiling on stickers per card (items.js `maxStickersPerCard`).
    /// Every grant path checks it; the pickers grey out a full card.
    public let maxStickersPerCard: Int
    /// v7.16: the item-text keyword vocabulary (items.js `keywords`), also
    /// installed into `Keywords` at decode.
    public let keywords: [KeywordDef]

    public static let tiers = ["common", "uncommon", "rare"]
    static let suitSymbols = ["♠", "♥", "♦", "♣"]

    // MARK: Validation

    public static func decode(_ data: Data, unlockStats: [String]) throws -> ItemData {
        let root: [String: JSONValue]
        do {
            root = try JSONDecoder().decode([String: JSONValue].self, from: data)
        } catch {
            throw DataValidationError(file: "[items.js]", problems: ["[items.js] not valid JSON: \(error)"])
        }
        var problems: [String] = []

        // ── keywords (v7.16) — the item-text vocabulary. Installed FIRST so
        // an ItemDef's plain `description` can resolve a bare `[[id]]` to
        // its term while the groups below are built.
        var keywordDefs: [KeywordDef] = []
        if let list = root["keywords"]?.asArray {
            var seenKeywords = Set<String>()
            for (i, v) in list.enumerated() {
                guard let o = v.asObject,
                      let id = o["id"]?.asString, !id.isEmpty,
                      let term = o["term"]?.asString, !term.isEmpty,
                      let definition = o["definition"]?.asString, !definition.isEmpty else {
                    problems.append("[items.js] keywords[\(i)]: needs `id`, `term` and `definition` strings")
                    continue
                }
                if !seenKeywords.insert(id).inserted { problems.append("[items.js] keywords '\(id)': duplicate id") }
                keywordDefs.append(KeywordDef(id: id, term: term, definition: definition))
            }
        } else {
            problems.append("[items.js] keywords: must be an array (the item-text vocabulary)")
        }
        Keywords.install(keywordDefs)

        // ── group validation (the shared entry shape + per-group `required`) ──
        func checkGroup(_ name: String, _ value: JSONValue?, required: [String]) -> [ItemDef] {
            guard let list = value?.asArray else {
                problems.append("[items.js] \(name): must be an array")
                return []
            }
            var seen = Set<String>()
            var defs: [ItemDef] = []
            // v7.33: the registry class each def carries (Tuning's override key).
            let klass = ["stickers": "sticker", "pillars": "pillar", "bases": "base",
                         "samePowers": "samepower", "packs": "pack"][name] ?? name
            for (i, entryValue) in list.enumerated() {
                guard let entry = entryValue.asObject else {
                    problems.append("[items.js] \(name) '\(name)[\(i)]': entry is not an object")
                    continue
                }
                let idField = entry["id"]?.asString
                let id = (idField?.isEmpty == false) ? idField! : "\(name)[\(i)]"
                func bad(_ msg: String) { problems.append("[items.js] \(name) '\(id)': \(msg)") }

                if idField == nil || idField!.isEmpty { bad("missing/invalid `id` (string)") }
                else if seen.contains(idField!) { bad("duplicate id") }
                else { seen.insert(idField!) }

                if (entry["label"]?.asString ?? "").isEmpty { bad("missing/invalid `label` (string)") }
                let tier = entry["tier"] ?? .null
                if !tiers.contains(tier.asString ?? "") {
                    bad("`tier` must be one of \(tiers.joined(separator: "|")) (got \(tier.jsDescription))")
                }
                let price = entry["price"] ?? .null
                if !(price.asNumber.map { $0 >= 0 } ?? false) {
                    bad("`price` must be a non-negative number (got \(price.jsDescription))")
                }
                if let v1 = entry["priceV1"], !v1.isNull, !(v1.asNumber.map { $0 >= 0 } ?? false) {
                    bad("`priceV1` must be a non-negative number when set (got \(v1.jsDescription))")
                }
                if (entry["description"]?.asString ?? "").isEmpty { bad("missing/invalid `description` (string)") }
                // v7.16: every keyword the markup names must be in the vocabulary.
                for kid in Keywords.ids(in: entry["description"]?.asString ?? "") where Keywords.entry(kid) == nil {
                    bad("description names an unknown keyword [[\(kid)]] — add it to items.js `keywords`")
                }
                if let w = entry["weight"], !w.isNull, !(w.asNumber.map { $0 > 0 } ?? false) {
                    bad("`weight` must be a positive number when set")
                }
                // UNLOCK1: optional item-unlock gate — a fully formed { type, stat, count }.
                if let u = entry["unlock"], !u.isNull {
                    guard let uo = u.asObject else {
                        bad("`unlock` must be an object { type, stat, count }")
                        defs.append(ItemDef(raw: entry, klass: klass)); continue
                    }
                    let t = uo["type"] ?? .null
                    if t.asString != "milestone" && t.asString != "behavior" {
                        bad("`unlock.type` must be \"milestone\" or \"behavior\" (got \(t.jsDescription))")
                    }
                    let s = uo["stat"] ?? .null
                    if !unlockStats.contains(s.asString ?? "") {
                        bad("`unlock.stat` must be one of \(unlockStats.joined(separator: " | ")) (got \(s.jsDescription))")
                    }
                    let c = uo["count"] ?? .null
                    if !(c.asNumber.map { $0 > 0 } ?? false) {
                        bad("`unlock.count` must be a positive finite number (got \(c.jsDescription))")
                    }
                }
                if let s = entry["suits"], !s.isNull {
                    guard let arr = s.asArray, !arr.isEmpty else {
                        bad("`suits` must be a non-empty array of suit symbols when set")
                        defs.append(ItemDef(raw: entry, klass: klass)); continue
                    }
                    for sym in arr where !suitSymbols.contains(sym.asString ?? "") {
                        bad("`suits` entry \(sym.jsDescription) is not one of \(suitSymbols.joined(separator: " "))")
                    }
                }
                for f in required where (entry[f]?.asString ?? "").isEmpty {
                    bad("missing/invalid `\(f)` (string)")
                }
                defs.append(ItemDef(raw: entry, klass: klass))
            }
            return defs
        }

        let stickers = checkGroup("stickers", root["stickers"], required: ["kind"])
        let pillars = checkGroup("pillars", root["pillars"], required: ["kind", "effect"])
        let bases = checkGroup("bases", root["bases"], required: ["kind", "effect"])
        let samePowers = checkGroup("samePowers", root["samePowers"], required: ["effect"])
        let packs = checkGroup("packs", root["packs"], required: ["kind"])

        // A [maxRoll, stickerCount] odds table — shared shape between
        // packStickerOdds and store.card.stickerOdds.
        func parseOddsTable(_ v: JSONValue?, _ label: String) -> [[Double]] {
            var out: [[Double]] = []
            guard let rows = v?.asArray, !rows.isEmpty else {
                problems.append("[items.js] \(label): must be a non-empty array of [maxRoll, stickerCount] pairs")
                return out
            }
            var prevCap = -Double.infinity
            for (i, pair) in rows.enumerated() {
                func bad(_ msg: String) { problems.append("[items.js] \(label)[\(i)]: \(msg)") }
                guard let p = pair.asArray, p.count == 2,
                      let maxRoll = p[0].asNumber, maxRoll > 0, maxRoll <= 1,
                      let count = p[1].asNumber, count >= 0, count.rounded(.down) == count
                else {
                    bad("must be a [maxRoll, stickerCount] pair — maxRoll in (0,1], stickerCount an integer ≥ 0")
                    continue
                }
                if maxRoll <= prevCap { bad("maxRoll must strictly ascend through the table") }
                prevCap = maxRoll
                out.append([maxRoll, count])
            }
            return out
        }

        // ── store ────────────────────────────────────────────────────────────
        var store = StoreConfig(
            slots: 0, typeCap: 0, reroll: RerollConfig(baseCost: 0, step: 0),
            classWeights: [:], tierWeights: [:],
            card: StoreCardConfig(label: "", icon: "", description: "", price: 0, jokerPrice: 0,
                                  stickerStep: 0, stickerOdds: []),
            removal: StoreRemovalConfig(id: "", label: "", icon: "", description: "", price: 0, priceStep: 0),
            mysterySamePower: StoreMysterySamePowerConfig(label: "", icon: "", description: "", price: 0),
            services: [],
            raw: [:]
        )
        if let s = root["store"]?.asObject {
            func posInt(_ v: JSONValue?) -> Bool {
                guard let n = v?.asNumber else { return false }
                return n.rounded(.down) == n && n > 0
            }
            if !posInt(s["slots"]) { problems.append("[items.js] store.slots: must be a positive integer (shelf slot count)") }
            if !posInt(s["typeCap"]) { problems.append("[items.js] store.typeCap: must be a positive integer (max slots of one item type per visit)") }
            let rr = s["reroll"]?.asObject
            let rrBase = rr?["baseCost"]?.asNumber, rrStep = rr?["step"]?.asNumber
            if rr == nil || !((rrBase ?? -1) >= 0) || !((rrStep ?? -1) >= 0) {
                problems.append("[items.js] store.reroll: needs numeric `baseCost` and `step` (≥ 0)")
            }
            let tw = s["tierWeights"]?.asObject ?? [:]
            for t in tiers where !((tw[t]?.asNumber ?? 0) > 0) {
                problems.append("[items.js] store.tierWeights.\(t): must be a positive number")
            }
            let rm = s["removal"]?.asObject
            if rm == nil || !((rm?["price"]?.asNumber ?? -1) >= 0) || rm?["description"]?.asString == nil {
                problems.append("[items.js] store.removal: needs a numeric `price` and a `description`")
            }
            let ms = s["mysterySamePower"]?.asObject
            if ms == nil || !((ms?["price"]?.asNumber ?? -1) >= 0) || (ms?["description"]?.asString ?? "").isEmpty {
                problems.append("[items.js] store.mysterySamePower: needs a numeric `price` and a `description`")
            }
            let cw = s["classWeights"]?.asObject ?? [:]
            for k in ["sticker", "pillar", "base", "pack", "card", "samepower", "service"] where !((cw[k]?.asNumber ?? -1) >= 0) {
                problems.append("[items.js] store.classWeights.\(k): must be a number ≥ 0")
            }
            // ONE-SHOT SERVICES (v7.22): the "service" class pool. Every entry
            // needs a stable id, a player-facing label and a price > 0.
            var services: [StoreServiceDef] = []
            for (idx, e) in (s["services"]?.asArray ?? []).enumerated() {
                let o = e.asObject
                let sid = o?["id"]?.asString ?? ""
                let slabel = o?["label"]?.asString ?? ""
                let sprice = o?["price"]?.asNumber ?? -1
                if o == nil || sid.isEmpty || slabel.isEmpty || !(sprice > 0) {
                    problems.append("[items.js] store.services[\(idx)]: needs a non-empty `id` and `label` and a numeric `price` > 0")
                }
                services.append(StoreServiceDef(id: sid, label: slabel,
                                                icon: o?["icon"]?.asString ?? "",
                                                description: o?["description"]?.asString ?? "",
                                                price: max(0, sprice)))
            }
            if (cw["service"]?.asNumber ?? 0) > 0 && services.isEmpty {
                problems.append("[items.js] store.classWeights.service is non-zero but store.services is empty (the class would roll dead)")
            }
            let cd = s["card"]?.asObject
            if cd == nil || !((cd?["price"]?.asNumber ?? -1) >= 0) || !((cd?["jokerPrice"]?.asNumber ?? -1) >= 0) {
                problems.append("[items.js] store.card: needs numeric `price` and `jokerPrice`")
            }
            if !((cd?["stickerStep"]?.asNumber ?? -1) >= 0) {
                problems.append("[items.js] store.card: needs numeric `stickerStep` (≥ 0, added to price per sticker)")
            }
            let cardOdds = parseOddsTable(cd?["stickerOdds"], "store.card.stickerOdds")
            store = StoreConfig(
                slots: Int(s["slots"]?.asNumber ?? 0),
                typeCap: Int(s["typeCap"]?.asNumber ?? 0),
                reroll: RerollConfig(baseCost: rrBase ?? 0, step: rrStep ?? 0),
                classWeights: cw.compactMapValues(\.asNumber),
                tierWeights: tw.compactMapValues(\.asNumber),
                card: StoreCardConfig(
                    label: cd?["label"]?.asString ?? "Card", icon: cd?["icon"]?.asString ?? "",
                    description: cd?["description"]?.asString ?? "",
                    price: cd?["price"]?.asNumber ?? 0, jokerPrice: cd?["jokerPrice"]?.asNumber ?? 0,
                    stickerStep: cd?["stickerStep"]?.asNumber ?? 0, stickerOdds: cardOdds),
                removal: StoreRemovalConfig(
                    id: rm?["id"]?.asString ?? "removal", label: rm?["label"]?.asString ?? "Removal",
                    icon: rm?["icon"]?.asString ?? "", description: rm?["description"]?.asString ?? "",
                    price: rm?["price"]?.asNumber ?? 0,
                    priceStep: rm?["priceStep"]?.asNumber ?? 0,
                    resetAtBoss: rm?["resetAtBoss"]?.asBool ?? false),
                mysterySamePower: StoreMysterySamePowerConfig(
                    label: ms?["label"]?.asString ?? "Mystery Same-Power",
                    icon: ms?["icon"]?.asString ?? "",
                    description: ms?["description"]?.asString ?? "",
                    price: ms?["price"]?.asNumber ?? 0),
                services: services,
                raw: s
            )
        } else {
            problems.append("[items.js] store: missing config object")
        }

        // ── packStickerOdds ──────────────────────────────────────────────────
        let packStickerOdds = parseOddsTable(root["packStickerOdds"], "packStickerOdds")

        // ── mystery ──────────────────────────────────────────────────────────
        var mystery = MysteryConfig(weights: [:], characterWeights: [:],
                                    coinRangeByStage: [], cardGrantRange: [1, 1],
                                    ambush: AmbushConfig(cards: 0, piles: 0, bounty: 0),
                                    redOrBlackPiles: 3,
                                    standoff: StandoffConfig(piles: 9, killLimit: 5,
                                                             aiBestPile: 0.9, aiCorrectCall: 0.9),
                                    callTheSuit: CallTheSuitConfig(piles: 4, payoutMult: 2),
                                    kowboyDealChance: 0, kowboyGames: [:],
                                    raw: [:])
        if let my = root["mystery"]?.asObject {
            let mw = my["weights"]?.asObject ?? [:]
            for k in MysteryConfig.outcomeKeys where !((mw[k]?.asNumber ?? 0) > 0) {
                problems.append("[items.js] mystery.weights.\(k): must be a positive number")
            }
            let cw = my["characterWeights"]?.asObject ?? [:]
            for k in MysteryConfig.characterKeys where !((cw[k]?.asNumber ?? 0) > 0) {
                problems.append("[items.js] mystery.characterWeights.\(k): must be a positive number")
            }
            // The two character pools must partition outcomeKeys exactly — a
            // key in neither pool would be unrollable, a key in both double-
            // counted. Checked here so a future outcome can't be added to
            // outcomeKeys without being assigned a deliverer.
            // v7.21: two pools again — the Kowboy's games left the mystery
            // roll for his own map node (`mystery.kowboy`).
            let pooled = Set(MysteryConfig.queenKeys + MysteryConfig.twoKeys)
            if pooled.count != MysteryConfig.queenKeys.count + MysteryConfig.twoKeys.count
                || pooled != Set(MysteryConfig.outcomeKeys) {
                problems.append("[ItemData] mystery pools: queenKeys + twoKeys must partition outcomeKeys exactly")
            }
            // v7.21 THE KOWBOY's map feature: a deal-replacement chance in
            // (0,1), and every one of his games carrying a positive weight in
            // `kowboy.games` (no extras — a typo'd game key must fail loud).
            let kw = my["kowboy"]?.asObject ?? [:]
            let kchance = kw["dealChance"]?.asNumber ?? -1
            if !(kchance > 0 && kchance < 1) {
                problems.append("[items.js] mystery.kowboy.dealChance: must be a probability in (0,1)")
            }
            let kg = kw["games"]?.asObject ?? [:]
            for k in MysteryConfig.kowboyKeys where !((kg[k]?.asNumber ?? 0) > 0) {
                problems.append("[items.js] mystery.kowboy.games.\(k): must be a positive number")
            }
            for k in kg.keys where !MysteryConfig.kowboyKeys.contains(k) {
                problems.append("[items.js] mystery.kowboy.games.\(k): not a Kowboy game (\(MysteryConfig.kowboyKeys.joined(separator: "/")))")
            }
            var coinRange: [[Double]] = []
            if let cr = my["coinRangeByStage"]?.asArray, !cr.isEmpty {
                for (i, pair) in cr.enumerated() {
                    guard let p = pair.asArray, p.count == 2,
                          let lo = p[0].asNumber, lo >= 0,
                          let hi = p[1].asNumber, hi >= lo else {
                        problems.append("[items.js] mystery.coinRangeByStage[\(i)]: must be a [min,max] pair of numbers with 0 ≤ min ≤ max")
                        continue
                    }
                    coinRange.append([lo, hi])
                }
            } else {
                problems.append("[items.js] mystery.coinRangeByStage: must be a non-empty array of [min,max] pairs")
            }
            var cardGrant = [1, 1]
            if let cg = my["cardGrantRange"]?.asArray, cg.count == 2,
               let lo = cg[0].asNumber, lo.rounded(.down) == lo, lo >= 1,
               let hi = cg[1].asNumber, hi.rounded(.down) == hi, hi >= lo {
                cardGrant = [Int(lo), Int(hi)]
            } else {
                problems.append("[items.js] mystery.cardGrantRange: must be a [min,max] pair of integers with 1 ≤ min ≤ max")
            }
            let am = my["ambush"]?.asObject ?? [:]
            for k in ["cards", "piles", "bounty"] where !((am[k]?.asNumber ?? 0) > 0) {
                problems.append("[items.js] mystery.ambush.\(k): must be a positive number")
            }
            // v7.18 THE KOWBOY's game shape: a whole positive pile count.
            let rob = my["redOrBlack"]?.asObject ?? [:]
            let robPiles = rob["piles"]?.asNumber ?? 0
            if !(robPiles >= 1 && robPiles.rounded(.down) == robPiles) {
                problems.append("[items.js] mystery.redOrBlack.piles: must be a positive integer")
            }
            // v7.19 THE STANDOFF: whole positive piles/killLimit, and the
            // two AI odds are probabilities (0…1). (v7.22: `prizePurges`
            // retired — the prize is the kill margin.)
            let so = my["standoff"]?.asObject ?? [:]
            let soPiles = so["piles"]?.asNumber ?? 0
            let soLimit = so["killLimit"]?.asNumber ?? 0
            for (k, v) in [("piles", soPiles), ("killLimit", soLimit)]
            where !(v >= 1 && v.rounded(.down) == v) {
                problems.append("[items.js] mystery.standoff.\(k): must be a positive integer")
            }
            let soBest = so["aiBestPile"]?.asNumber ?? -1
            let soCall = so["aiCorrectCall"]?.asNumber ?? -1
            for (k, v) in [("aiBestPile", soBest), ("aiCorrectCall", soCall)] where !(v >= 0 && v <= 1) {
                problems.append("[items.js] mystery.standoff.\(k): must be a probability (0…1)")
            }
            // v7.19 CALL THE SUIT: whole positive piles and a positive whole
            // payout multiplier.
            let cs = my["callTheSuit"]?.asObject ?? [:]
            let csPiles = cs["piles"]?.asNumber ?? 0
            let csMult = cs["payoutMult"]?.asNumber ?? 0
            for (k, v) in [("piles", csPiles), ("payoutMult", csMult)]
            where !(v >= 1 && v.rounded(.down) == v) {
                problems.append("[items.js] mystery.callTheSuit.\(k): must be a positive integer")
            }
            // The shared curse roll draws from the stickers flagged `cursed:
            // true`. Fail loud on a malformed pool: every curse needs a
            // positive hand-tuned weight, exclusions must name real pathways,
            // and every pathway must have at least one curse left to roll.
            if !stickers.contains(where: { $0.cursed }) {
                problems.append("[items.js] stickers: at least one entry must carry `cursed: true` (the curse roll's pool)")
            }
            // "sticker" (v6.85): a conditional sticker's failed-bet conversion.
            // "blessing" (v7.23): the Old Joker's BLESSING & CURSE curse leg —
            // the severe band opts out in the data (Saboteur's curseExclude
            // names it), like every other pathway.
            let cursePaths = ["mystery", "purge", "duplicate", "doors", "sticker", "blessing"]
            for s in stickers where s.cursed {
                if !(s.curseWeight > 0) {
                    problems.append("[items.js] stickers.\(s.id): cursed entries need `curseWeight` > 0")
                }
                for p in s.curseExclude where !cursePaths.contains(p) {
                    problems.append("[items.js] stickers.\(s.id): curseExclude '\(p)' is not a pathway (\(cursePaths.joined(separator: "/")))")
                }
            }
            for p in cursePaths where !stickers.contains(where: {
                $0.cursed && $0.curseWeight > 0 && !$0.curseExclude.contains(p)
            }) {
                problems.append("[items.js] stickers: the curse pool for pathway '\(p)' is empty")
            }
            mystery = MysteryConfig(
                weights: mw.compactMapValues(\.asNumber),
                characterWeights: cw.compactMapValues(\.asNumber),
                coinRangeByStage: coinRange, cardGrantRange: cardGrant,
                ambush: AmbushConfig(cards: am["cards"]?.asNumber ?? 0,
                                     piles: am["piles"]?.asNumber ?? 0,
                                     bounty: am["bounty"]?.asNumber ?? 0),
                redOrBlackPiles: max(1, Int(robPiles)),
                standoff: StandoffConfig(piles: max(1, Int(soPiles)),
                                         killLimit: max(1, Int(soLimit)),
                                         aiBestPile: min(1, max(0, soBest)),
                                         aiCorrectCall: min(1, max(0, soCall))),
                callTheSuit: CallTheSuitConfig(piles: max(1, Int(csPiles)),
                                               payoutMult: max(1, Int(csMult))),
                kowboyDealChance: kchance > 0 ? kchance : 0,
                kowboyGames: kg.compactMapValues(\.asNumber),
                raw: my)
        } else {
            problems.append("[items.js] mystery: missing config object")
        }

        // ── oldJoker ─────────────────────────────────────────────────────────
        var oldJoker = OldJokerConfig(weights: [:], raw: [:])
        if let oj = root["oldJoker"]?.asObject {
            let ow = oj["weights"]?.asObject ?? [:]
            for k in OldJokerConfig.offerKeys where !((ow[k]?.asNumber ?? 0) > 0) {
                problems.append("[items.js] oldJoker.weights.\(k): must be a positive number")
            }
            // Every offer needs its own knob block — a missing one would
            // silently fall back to a hardcoded default, which is exactly what
            // the data-file convention forbids. The knobless offers (swap/ride
            // read other sections; the v7.23 rank reshapers roll plain ranges)
            // are exempt by name.
            let knobless: Set<String> = ["swap", "ride", "rankToSuit", "rankToRank",
                                         "meetMiddle", "blessingCurse"]
            for k in OldJokerConfig.offerKeys where !knobless.contains(k) {
                if oj[k]?.asObject == nil {
                    problems.append("[items.js] oldJoker.\(k): missing its knob block")
                }
            }
            if let sid = oj["purge"]?.asObject?["leechSticker"]?.asString,
               !stickers.contains(where: { $0.id == sid }) {
                problems.append("[items.js] oldJoker.purge.leechSticker: no sticker with id `\(sid)`")
            }
            for side in ["good", "bad"] {
                let keys = oj["twoDoors"]?.asObject?[side]?.asArray?.compactMap(\.asString) ?? []
                if keys.isEmpty {
                    problems.append("[items.js] oldJoker.twoDoors.\(side): must be a non-empty array of mystery outcome keys")
                }
                for k in keys where !MysteryConfig.outcomeKeys.contains(k) {
                    problems.append("[items.js] oldJoker.twoDoors.\(side): `\(k)` is not a mystery outcome key")
                }
            }
            oldJoker = OldJokerConfig(weights: ow.compactMapValues(\.asNumber), raw: oj)
        } else {
            problems.append("[items.js] oldJoker: missing config object")
        }

        // ── economy ──────────────────────────────────────────────────────────
        var economy = EconomyConfig(dealPayouts: [], bossPayout: 0, stageMultipliers: [], raw: [:])
        if let eco = root["economy"]?.asObject {
            let ladder = eco["dealPayouts"]?.asArray?.compactMap(\.asNumber) ?? []
            if ladder.count != 3 || ladder.contains(where: { !($0 > 0) }) {
                problems.append("[items.js] economy.dealPayouts: must be exactly 3 positive numbers (rating 1..3)")
            }
            if !((eco["bossPayout"]?.asNumber ?? 0) > 0) {
                problems.append("[items.js] economy.bossPayout: must be a positive finite number")
            }
            let mults = eco["stageMultipliers"]?.asArray?.compactMap(\.asNumber) ?? []
            if mults.contains(where: { !($0 > 0) }) {
                problems.append("[items.js] economy.stageMultipliers: every entry must be a positive number")
            }
            economy = EconomyConfig(dealPayouts: ladder,
                                    bossPayout: eco["bossPayout"]?.asNumber ?? 0,
                                    stageMultipliers: mults, raw: eco)
        } else {
            problems.append("[items.js] economy: missing config object")
        }

        // ── review (v7.33): the cut table the switchboard governs ────────────
        // `review.cuts.<flag>` lists "class:id" keys; every one must name a
        // registered item, and every key must be a DesignFlag cut.
        var reviewCuts: [DesignFlag: Set<String>] = [:]
        let review = root["review"]?.asObject ?? [:]
        let registries: [String: [ItemDef]] = ["sticker": stickers, "pillar": pillars, "base": bases,
                                               "samepower": samePowers, "pack": packs]
        for (flagName, list) in review["cuts"]?.asObject ?? [:] {
            guard let flag = DesignFlag(rawValue: flagName), flag.isCut else {
                problems.append("[items.js] review.cuts: `\(flagName)` is not a cut flag")
                continue
            }
            var keys = Set<String>()
            for k in list.asArray?.compactMap(\.asString) ?? [] {
                let parts = k.split(separator: ":").map(String.init)
                if parts.count == 2, registries[parts[0]]?.contains(where: { $0.id == parts[1] }) == true {
                    keys.insert(k)
                } else {
                    problems.append("[items.js] review.cuts.\(flagName): `\(k)` is not a registered class:id")
                }
            }
            reviewCuts[flag] = keys
        }
        let floorPiles = Int(review["openingFloorPiles"]?.asNumber ?? 5)
        if floorPiles < 1 { problems.append("[items.js] review.openingFloorPiles: must be 1 or more") }

        if !problems.isEmpty { throw DataValidationError(file: "items.js", problems: problems) }
        Tuning.shared.installCuts(reviewCuts, openingFloorPiles: floorPiles,
                                  withOddsTolerance: review["withOddsTolerance"]?.asNumber ?? 0.05)
        // ── decks (v7.26) ────────────────────────────────────────────────────
        let decks = DecksConfig(raw: root["decks"]?.asObject ?? [:])
        for (id, cfg) in decks.raw {
            if let w = cfg.asObject?["suitCountWeights"]?.asObject {
                for (k, v) in w {
                    guard let n = Int(k), (2...4).contains(n) else {
                        problems.append("decks.\(id).suitCountWeights: key \(k) must be 2, 3 or 4 (a 1-suit deal is never dealt)"); continue
                    }
                    if !((v.asNumber ?? -1) >= 0) { problems.append("decks.\(id).suitCountWeights.\(n): must be a number ≥ 0") }
                }
                if decks.suitCountWeights(id).values.reduce(0, +) <= 0 {
                    problems.append("decks.\(id).suitCountWeights: at least one positive weight")
                }
            }
        }
        // ── map cards (v7.27) ────────────────────────────────────────────────
        let mapChance = root["mapCards"]?.asObject?["stickerChance"]?.asNumber ?? 0
        if !(mapChance >= 0 && mapChance <= 1) { problems.append("mapCards.stickerChance: must be 0…1") }
        let endlessMult = Int(root["mapCards"]?.asObject?["endlessPickupMultiplier"]?.asNumber ?? 1)
        if endlessMult < 1 { problems.append("mapCards.endlessPickupMultiplier: must be ≥ 1") }
        let mapCards = MapCardsConfig(stickerChance: max(0, min(1, mapChance)),
                                      endlessPickupMultiplier: max(1, endlessMult))
        return ItemData(stickers: stickers, pillars: pillars, bases: bases,
                        samePowers: samePowers, packs: packs, store: store,
                        packStickerOdds: packStickerOdds, mystery: mystery,
                        oldJoker: oldJoker, economy: economy, decks: decks, mapCards: mapCards,
                        maxStickersPerCard: Int(root["maxStickersPerCard"]?.asNumber ?? 4),
                        keywords: keywordDefs)
    }
}
