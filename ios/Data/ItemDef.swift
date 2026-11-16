import Foundation

/// An item-unlock gate (`items.js` `unlock: { type, stat, count }`).
public struct UnlockGate: Equatable, Sendable {
    public let type: String   // "milestone" | "behavior" — documentary only
    public let stat: String   // one of GameMeta.itemUnlockStats
    public let count: Double
}

/// ONE entry from any items.js group (sticker / pillar / base / same-power / pack).
///
/// The typed fields mirror the shared shape the validator enforces; every OTHER
/// field stays reachable through `raw` / `num(_:_:)`, because items.js is
/// explicitly a file where "any other numeric field is an effect knob" and the
/// engine reads them by name (`itemNum(def, "digCount", 1)`).
public struct ItemDef: Equatable, Sendable {
    public let id: String
    public let label: String
    public let icon: String?
    /// "rank" | "behavior" (stickers), "scoring" | "guess" | "composition"
    /// (pillars), "active" (bases), pack kind. Absent on same-powers.
    public let kind: String?
    /// The behavior key GameEngine dispatches on (pillars / bases / same-powers).
    public let effect: String?
    /// The sticker behavior key GameEngine reads off a card.
    public let behavior: String?
    /// The registry this entry sits in — "sticker" | "pillar" | "base" |
    /// "samepower" | "pack" ("" for a def built outside a registry). It keys
    /// the runtime price / tier overrides (ids repeat across classes).
    public let klass: String
    /// The rarity tier as the data file wrote it.
    public let dataTier: String
    /// The price as the data file wrote it (the v7.33 spread ladder).
    public let dataPrice: Double
    /// The pre-v7.33 price (items.js `priceV1`) — what the debug
    /// "new price ladder" toggle falls back to. nil = never repriced.
    public let legacyPrice: Double?
    /// The tier the store rolls by: the debug editor's override, else the data's.
    public var tier: String { Tuning.shared.tier(klass: klass, id: id, data: dataTier) }
    /// The price the store charges before deck / mystery modifiers: the debug
    /// editor's override, else the ladder the switchboard selects.
    public var price: Double {
        Tuning.shared.price(klass: klass, id: id, data: dataPrice, legacy: legacyPrice)
    }
    /// The description as PLAIN prose — every `[[keyword]]` rendered by its
    /// display text. What a plain-text surface shows (the feed, telemetry,
    /// tests); the UI renders `descriptionMarkup` instead (v7.16).
    public let description: String
    /// The description as written in items.js, keyword markup intact —
    /// `[[id]]` / `[[id|display]]` (see Keywords). The UI's KeywordText
    /// turns the markup into bold, coloured, tappable terms.
    public let descriptionMarkup: String
    /// The description OUTSIDE a climb (the Collection), where a variant
    /// template ({suit} / {color}) has no run to resolve against: it reads
    /// generically instead of leaking the placeholder.
    public var genericDescription: String {
        description
            .replacingOccurrences(of: "{suit}", with: "rolled suit")
            .replacingOccurrences(of: "{color}", with: "rolled red-or-black")
    }
    /// Optional store-offer weight override (replaces the tier weight).
    public let weight: Double?
    /// The single suit an effect is keyed to (Suit Guard, Suit Bounty, …).
    public let suit: String?
    /// Optional sticker application restriction — printed suits it may attach to.
    public let suits: [String]?
    /// Cursed stickers never enter a grant pool (curses are inflicted).
    public let cursed: Bool
    /// RETIRED (v6.85): out of every acquisition pool, exactly like cursed —
    /// but still registered, so old saves keep resolving and firing it, and
    /// the Collection can show it greyed.
    public let inactive: Bool
    /// v6.86: identity-MUTATING stickers — suit changers, ±rank, random
    /// rank — never come PRE-ATTACHED on an acquired card (store card slot,
    /// bought card packs, sealed map packs): they exist only as standalone
    /// stickers the player places. Wild Suit stays grantable on cards — it
    /// widens identity rather than rewriting it. v7.29: the Commons pair
    /// joined — a carrier's rank / suit is now rewritten DURABLY the moment
    /// it joins the deck, so a map card wearing one would never be the card
    /// the map showed.
    public var mutatesCardIdentity: Bool {
        kind == "rank"
            || ["changeSuitTo", "changeSuitRandom", "randomFixedValue",
                "becomeCommonRank", "becomeCommonSuit"].contains(behavior ?? "")
    }
    /// The shared curse roll's weight (cursed stickers only; > 0 required).
    public let curseWeight: Double
    /// Pathways this curse may NOT come from ("mystery" / "purge" /
    /// "duplicate" / "doors").
    public let curseExclude: [String]
    /// "pile" when a Base needs the player to pick a pile in its column.
    public let target: String?
    public let unlock: UnlockGate?
    /// The whole decoded entry, key → value.
    public let raw: [String: JSONValue]

    /// `itemNum(def, key, fallback)` — read a numeric effect tunable with an
    /// explicit fallback. 0 is a VALID hand-edited value, so this never treats
    /// it as "missing" (the web helper avoids `||` for exactly that reason).
    public func num(_ key: String, _ fallback: Double) -> Double {
        raw[key]?.asNumber ?? fallback
    }
    /// Integer flavour of `num` (JS knobs are whole numbers wherever the engine
    /// uses them as counts). Truncates toward zero like `|0` would.
    public func int(_ key: String, _ fallback: Int) -> Int {
        guard let d = raw[key]?.asNumber else { return fallback }
        return Int(d)
    }
    /// The `value` coefficient, defaulting to 0 — the web reads `t.value || 0`
    /// in payout sites and `def.value || 1` in Echo/Same-Power sites, so callers
    /// pick the fallback explicitly.
    public var value: Double { raw["value"]?.asNumber ?? 0 }

    public init(raw: [String: JSONValue], klass: String = "") {
        self.raw = raw
        self.klass = klass
        self.id = raw["id"]?.asString ?? ""
        self.label = raw["label"]?.asString ?? ""
        self.icon = raw["icon"]?.asString
        self.kind = raw["kind"]?.asString
        self.effect = raw["effect"]?.asString
        self.behavior = raw["behavior"]?.asString
        self.dataTier = raw["tier"]?.asString ?? ""
        self.dataPrice = raw["price"]?.asNumber ?? 0
        self.legacyPrice = raw["priceV1"]?.asNumber
        self.descriptionMarkup = raw["description"]?.asString ?? ""
        self.description = Keywords.plain(self.descriptionMarkup)
        self.weight = raw["weight"]?.asNumber
        self.suit = raw["suit"]?.asString
        self.suits = raw["suits"]?.asArray?.compactMap(\.asString)
        self.cursed = raw["cursed"]?.asBool ?? false
        self.inactive = raw["inactive"]?.asBool ?? false
        self.curseWeight = raw["curseWeight"]?.asNumber ?? 0
        self.curseExclude = raw["curseExclude"]?.asArray?.compactMap(\.asString) ?? []
        self.target = raw["target"]?.asString
        if let u = raw["unlock"]?.asObject {
            self.unlock = UnlockGate(
                type: u["type"]?.asString ?? "",
                stat: u["stat"]?.asString ?? "",
                count: u["count"]?.asNumber ?? 0
            )
        } else {
            self.unlock = nil
        }
    }
}

extension ItemDef: Codable {
    public init(from decoder: Decoder) throws {
        let dict = try decoder.singleValueContainer().decode([String: JSONValue].self)
        self.init(raw: dict)
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(raw)
    }
}

/// The standard registry API over one items.js group — the Swift twin of
/// `makeRegistry(list)`. Order is the items.js order (it drives `ids`, the store
/// roll, and every "all()" walk), so this keeps the array and indexes beside it.
public struct ItemRegistry: Sendable {
    public let ids: [String]
    private let byId: [String: ItemDef]
    private let ordered: [ItemDef]

    public init(_ list: [ItemDef]) {
        self.ordered = list
        self.ids = list.map(\.id)
        self.byId = Dictionary(list.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }
    public func get(_ id: String?) -> ItemDef? {
        guard let id else { return nil }
        return byId[id]
    }
    public func all() -> [ItemDef] { ordered }
    /// Cursed entries never enter the normal grant pools. `get(id)` still finds
    /// them and the apply path accepts them (the mystery cursedSticker event
    /// applies one directly). Item-unlock gating is layered on by the caller,
    /// which reads the LIVE unlock record — see `CampaignEnvironment.grantable`.
    /// v7.33: an item a review CUT removes (Tuning) leaves the pools the same
    /// way — still registered, still firing where already owned.
    public func grantableBase() -> [ItemDef] {
        ordered.filter { !$0.cursed && !$0.inactive && !Tuning.shared.isCut(klass: $0.klass, id: $0.id) }
    }

    /// THE shared curse pool for one inflicting pathway — every cursed
    /// sticker whose `curseExclude` doesn't name it, with its hand-tuned
    /// weight. All four cursing pathways (mystery, purge, duplicate, doors)
    /// pick from this via `rollCurse`.
    public func cursePool(path: String) -> [ItemDef] {
        ordered.filter { $0.cursed && $0.curseWeight > 0 && !$0.curseExclude.contains(path) }
    }

    /// One weighted pick from `cursePool(path:)`. `roll` is a uniform [0,1)
    /// draw from the CALLER's rng — the registry stays deterministic and
    /// side-effect free, so offer pre-rolls replay exactly.
    public func rollCurse(path: String, roll: Double) -> ItemDef? {
        let pool = cursePool(path: path)
        guard !pool.isEmpty else { return nil }
        let total = pool.reduce(0) { $0 + $1.curseWeight }
        var t = roll * total
        for def in pool {
            t -= def.curseWeight
            if t < 0 { return def }
        }
        return pool.last
    }
}
