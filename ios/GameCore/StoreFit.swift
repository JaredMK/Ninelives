import Foundation

/// v7.33 THE STORE FIT LINE — one computed line per shelf tile, read off the
/// CURRENT deck and loadout: how many cards can wear a sticker, how much of
/// the deck an item's condition touches, whether it is inert right now.
/// The point is "good, but wrong for my build": the build has to be on the
/// shelf for that to be a thought the player can have.
///
/// Pure reads — no rng, no state. Every number comes from the live deck or
/// the item def; nothing here is a tunable.
public struct StoreFit: Equatable, Sendable {
    public enum Tone: Sendable { case good, neutral, inert }
    public var text: String
    public var tone: Tone
    public init(_ text: String, _ tone: Tone = .neutral) { self.text = text; self.tone = tone }
}

extension CampaignState {
    /// The fit line for one shelf slot, or nil when there is nothing true
    /// and useful to say (a line that always reads the same is noise).
    public func storeFit(for slot: StoreSlot) -> StoreFit? {
        let deck = getRunDeck()
        let cards = deck.filter { !$0.joker && !$0.blank }
        let n = cards.count
        switch slot.kind {
        case "removal":
            guard !deck.isEmpty else { return StoreFit("NO CARDS TO PURGE", .inert) }
            return StoreFit("\(deck.count) → \(deck.count - 1) CARDS")
        case "pack":
            guard let def = data.packTypes.get(slot.id) else { return nil }
            return def.kind == "card" ? StoreFit("DECK STAYS \(deck.count)") : nil
        case "samepower":
            if let cur = getSamePower(), let d = data.samePowerTypes.get(cur) {
                return StoreFit("REPLACES \(d.label.uppercased())")
            }
            return StoreFit("SAME SLOT OPEN", .good)
        case "sticker":
            guard let def = data.stickerTypes.get(slot.id) else { return nil }
            return stickerFit(def, cards: cards)
        case "pillar":
            guard let def = data.pillarTypes.get(slot.id) else { return nil }
            return equipFit(def, slot: slot, cards: cards, n: n, isPillar: true)
        case "base":
            guard let def = data.baseTypes.get(slot.id) else { return nil }
            return equipFit(def, slot: slot, cards: cards, n: n, isPillar: false)
        default:
            return nil
        }
    }

    // MARK: Deck facts

    private func rankCounts(_ cards: [CardSpec]) -> [Int: Int] {
        cards.reduce(into: [:]) { $0[$1.currentRank, default: 0] += 1 }
    }
    private func suitCounts(_ cards: [CardSpec]) -> [String: Int] {
        cards.reduce(into: [:]) { $0[$1.suit, default: 0] += 1 }
    }
    /// The most-held rank and its copies (ties → the lowest, the engine's rule).
    private func mostHeld(_ cards: [CardSpec]) -> (rank: Int, copies: Int)? {
        rankCounts(cards).max { ($0.value, -$0.key) < ($1.value, -$1.key) }.map { ($0.key, $0.value) }
    }
    private func emptyRanks(_ cards: [CardSpec]) -> Int {
        let held = Set(cards.map(\.currentRank))
        return (2...14).filter { !held.contains($0) }.count
    }
    private func cursedCount(_ cards: [CardSpec]) -> Int {
        cards.filter { c in c.stickers.contains(where: { data.stickerTypes.get($0.type)?.cursed == true }) }.count
    }
    public static func rankName(_ r: Int) -> String {
        switch r { case 11: return "J"; case 12: return "Q"; case 13: return "K"; case 14: return "A"; default: return String(r) }
    }
    private func pct(_ p: Double) -> String { "\(Int((p * 100).rounded()))%" }
    /// The chance two cards drawn from the deck share the property `key`.
    private func pairChance<K: Hashable>(_ cards: [CardSpec], _ key: (CardSpec) -> K) -> Double {
        let n = cards.count
        guard n > 1 else { return 0 }
        let groups = cards.reduce(into: [K: Int]()) { $0[key($1), default: 0] += 1 }
        let pairs = groups.values.reduce(0) { $0 + $1 * ($1 - 1) }
        return Double(pairs) / Double(n * (n - 1))
    }

    // MARK: Stickers

    private func stickerFit(_ def: ItemDef, cards: [CardSpec]) -> StoreFit? {
        let cap = data.items.maxStickersPerCard
        let wearers = cards.filter { c in
            c.stickers.count < cap && (def.suits.map { $0.contains(c.suit) } ?? true)
        }
        if wearers.isEmpty { return StoreFit("FITS NO CARD", .inert) }
        if let suits = def.suits {
            return StoreFit("FITS \(wearers.count) \(suits.joined()) CARD\(wearers.count == 1 ? "" : "S")", .good)
        }
        switch def.behavior ?? "" {
        case "tieSafe":
            let ranks = rankCounts(cards)
            let shared = cards.filter { (ranks[$0.currentRank] ?? 0) > 1 }.count
            return shared == 0 ? StoreFit("NO RANK HELD ×2", .inert)
                               : StoreFit("\(shared) CARDS PAIRED", .good)
        case "suitImmunity", "heavy", "diamondSnob", "twinSpark", "networkBury", "networkCoins":
            return StoreFit("SUIT PAIRS ≈ \(pct(pairChance(cards) { $0.suit }))")
        case "becomeCommonRank":
            guard let m = mostHeld(cards) else { return nil }
            return m.copies < 2 ? StoreFit("NO RANK HELD ×2", .inert)
                                : StoreFit("MOST-HELD: \(Self.rankName(m.rank)) ×\(m.copies)", .good)
        case "becomeCommonSuit":
            guard let top = suitCounts(cards).max(by: { ($0.value, $1.key) < ($1.value, $0.key) }) else { return nil }
            return StoreFit("MOST COMMON: \(top.key) ×\(top.value)")
        case "changeSuitTo":
            guard let suit = def.suit else { return nil }
            return StoreFit("\(suitCounts(cards)[suit] ?? 0) \(suit) IN DECK NOW")
        case "pillarScout":
            let open = columnPillars.filter { $0 == nil }.count
            return open == 0 ? StoreFit("NO OPEN COLUMN", .inert) : StoreFit("\(open) COLUMNS OPEN", .good)
        case "baseScout":
            let open = columnBases.filter { $0 == nil }.count
            return open == 0 ? StoreFit("NO OPEN COLUMN", .inert) : StoreFit("\(open) COLUMNS OPEN", .good)
        case "activateSamePower":
            return getSamePower() == nil ? StoreFit("NO SAME-POWER", .inert) : nil
        case "stickerWard":
            let stickered = wearers.filter { !$0.stickers.isEmpty }.count
            return stickered == 0 ? StoreFit("NO STICKERS YET", .inert) : StoreFit("\(stickered) STICKERED CARDS")
        default:
            return StoreFit("FITS \(wearers.count) CARDS")
        }
    }

    // MARK: Pillars and Bases

    private func equipFit(_ def: ItemDef, slot: StoreSlot, cards: [CardSpec], n: Int, isPillar: Bool) -> StoreFit? {
        let markup = def.descriptionMarkup
        let suits = suitCounts(cards)
        let ranks = rankCounts(cards)

        // The build-defining gates first: these are what make an item wrong for a deck.
        if def.raw["purseBelow"] != nil {
            let ceiling = def.int("purseBelow", 0)
            let after = getCoins() - Int(priceOfPillar(def.id).isFinite ? priceOfPillar(def.id) : 0)
            return after < ceiling ? StoreFit("BROKE AFTER THIS", .good)
                                   : StoreFit("NOT BROKE: ◉\(after)", .inert)
        }
        if def.effect == "greedy" {
            return columnPillars.contains { $0 != nil } ? StoreFit("NOT ONLY PILLAR", .inert)
                                                        : StoreFit("ONLY PILLAR: \(n)", .good)
        }
        if def.effect == "ditto" {
            let centre = columnPillars.count > 1 ? columnPillars[1] : nil
            return centre == nil ? StoreFit("CENTRE IS EMPTY", .inert) : nil
        }
        if def.effect == "activateSamePower", getSamePower() == nil {
            return StoreFit("NO SAME-POWER", .inert)
        }
        if def.effect == "suitMajoritySafe" {
            let missing = ["♠", "♥", "♦", "♣"].filter { (suits[$0] ?? 0) == 0 }
            return missing.isEmpty ? StoreFit("NO SUIT MISSING", .inert)
                                   : StoreFit("\(missing.joined()) MISSING", .good)
        }
        if def.effect == "royalTellNoTwos" {
            let twos = ranks[2] ?? 0
            return twos > 0 ? StoreFit("\(twos) 2\(twos == 1 ? "" : "s") IN DECK", .inert) : StoreFit("NO 2s IN DECK", .good)
        }
        if markup.contains("[[mostHeld") {
            guard let m = mostHeld(cards) else { return nil }
            let short = "\(Self.rankName(m.rank)) ×\(m.copies)"
            let line = "MOST-HELD: \(short)"
            if markup.contains("[[emptyRank") {
                let e = emptyRanks(cards)
                return e == 0 ? StoreFit("NO EMPTY RANKS", .inert) : StoreFit("\(short) · \(e) EMPTY", .good)
            }
            return StoreFit(line, m.copies > 1 ? .good : .neutral)
        }
        if markup.contains("[[emptyRank") {
            let e = emptyRanks(cards)
            return e == 0 ? StoreFit("NO EMPTY RANKS", .inert) : StoreFit("\(e) EMPTY RANKS", .good)
        }
        if markup.contains("[[curse") && def.effect != "devilsDeal" && def.effect != "stickerCurseWard" {
            let c = cursedCount(cards)
            return c == 0 ? StoreFit("NO CURSED CARDS", .inert) : StoreFit("\(c) CURSED CARDS", .good)
        }
        if def.effect == "denseBury" {
            let dense = cards.filter { $0.stickers.count >= 2 }.count
            return dense == 0 ? StoreFit("NO 2-STICKER CARD", .inert) : StoreFit("\(dense) 2-STICKER CARDS", .good)
        }
        if def.effect == "sameTolerance" {
            switch def.raw["tol"]?.asString ?? "" {
            case "sameSuit": return StoreFit("≈ \(pct(pairChance(cards) { $0.suit })) OF LANDINGS")
            case "royalPair":
                let r = cards.filter { (11...13).contains($0.currentRank) }.count
                return r < 2 ? StoreFit("UNDER 2 ROYALS", .inert) : StoreFit("\(r) ROYALS IN DECK")
            default: return nil
            }
        }
        if def.effect == "rankShield" {
            let solo = ranks.values.filter { $0 == 1 }.count
            return solo == 0 ? StoreFit("NO RANK HELD ONCE", .inert) : StoreFit("\(solo) RANKS HELD ONCE", .good)
        }
        if def.effect == "suitScarceBury" {
            guard let low = ["♠", "♥", "♦", "♣"].map({ ($0, suits[$0] ?? 0) }).min(by: { $0.1 < $1.1 }) else { return nil }
            return StoreFit("FEWEST: \(low.0) ×\(low.1)")
        }
        if def.effect == "wildAces" {
            let a = ranks[14] ?? 0
            return a == 0 ? StoreFit("NO ACES IN DECK", .inert) : StoreFit("\(a) ACE\(a == 1 ? "" : "S") IN DECK", .good)
        }
        if def.effect == "eightTell" {
            let e = ranks[8] ?? 0
            return e == 0 ? StoreFit("NO 8s IN DECK", .inert) : StoreFit("\(e) 8\(e == 1 ? "" : "s") IN DECK", .good)
        }
        if def.effect == "queensEye" {
            let r = cards.filter { $0.suit == "♠" && (11...13).contains($0.currentRank) }.count
            return r == 0 ? StoreFit("NO ROYAL ♠", .inert) : StoreFit("\(r) ROYAL ♠ IN DECK", .good)
        }
        // A shop-rolled rank ({rank} items that are not the live most-held).
        if let r = slot.rollRank {
            let k = ranks[r] ?? 0
            return k == 0 ? StoreFit("NO \(Self.rankName(r))s IN DECK", .inert)
                          : StoreFit("\(k) × \(Self.rankName(r)) IN DECK", .good)
        }
        // A suit-keyed effect: how much of the deck it touches.
        if let suit = def.suit ?? def.raw["iconSuit"]?.asString {
            let k = suits[suit] ?? 0
            return k == 0 ? StoreFit("NO \(suit) IN DECK", .inert)
                          : StoreFit("\(k) \(suit) OF \(n) CARDS", Double(k) / Double(max(1, n)) >= 0.3 ? .good : .neutral)
        }
        // Nothing deck-specific to say: say what the purchase costs in slots.
        let column = isPillar ? columnPillars : columnBases
        let open = column.filter { $0 == nil }.count
        return open == 0 ? StoreFit("REPLACES A \(isPillar ? "PILLAR" : "BASE")", .neutral) : nil
    }
}
