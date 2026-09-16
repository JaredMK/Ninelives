import Foundation

/// IN-DEAL EVENT FEED (v7.01, debug-toggleable) — the recT stream's third
/// sink: short, scannable one-liners for the help-band area ("7♠ → pile
/// saved (Solo Shield)", "9♦ → Tell became a curse"; v7.29: the CARD leads).
/// The MAPPING and the per-deal scrollback live here in GameCore so the
/// tests exercise the real thing;
/// the UI only renders. No new emit points: everything derives from the
/// same recT entries telemetry and the debug log already consume.
public enum EventFeed {

    /// One feed line for a recT entry, or nil when the entry isn't
    /// feed-worthy (pure misses, bookkeeping-only fires). Priority order:
    /// the most player-meaningful key wins — an entry never yields two lines.
    /// v7.09: a suit SET as one number for the recT stream (values are
    /// Doubles) — bit i = DeckManager.suits[i] is in the set.
    /// v7.22: `detail` names the INVOLVED CARD ("7♥") on the card-centric
    /// lines — "7♥ purged by Long Odds", never a bare "Card purged".
    public static func suitMask(_ suits: String) -> Int {
        var mask = 0
        for (i, s) in DeckManager.suits.enumerated() where suits.contains(s.symbol) { mask |= 1 << i }
        return mask
    }
    static func suits(fromMask mask: Int) -> String {
        DeckManager.suits.enumerated().filter { mask & (1 << $0.offset) != 0 }.map(\.element.symbol).joined()
    }

    /// v7.29 THE GRAMMAR — "CARD → action (Item)": every line leads with
    /// the card whose landing (or accepted offer) triggered the action
    /// (`actor`), then states the action, then names the item in
    /// parentheses: "7♠ → buried 2 (Quick Bury)". With no card in flight
    /// (deal start, an offer with no card) the action stands alone:
    /// "buries for ♥♣ this deal (Scarce Suit)". `detail` still names a
    /// SECOND involved card where one exists (the purged / copied / cleansed
    /// card, the card a sticker stuck to).
    public static func message(klass: String, id: String, label: String,
                               values: [String: Double], detail: String? = nil,
                               actor: String? = nil) -> String? {
        func n(_ key: String) -> Int { Int(values[key] ?? 0) }
        func lead(_ card: String?, _ action: String) -> String {
            card.map { "\($0) → \(action) (\(label))" } ?? "\(action) (\(label))"
        }
        func line(_ action: String) -> String { lead(actor, action) }
        // Conversions outrank everything — the bet failed, the curse is news.
        // The involved card IS the carrier: "9♦ → Quick Bury became a curse";
        // a kill's batch (v7.29) arrives as one entry with the labels joined:
        // "9♦ → Tell, Quick Bury became curses".
        if let c = values["converted"] {
            let verb = c > 1 ? "became curses" : "became a curse"
            let card = detail ?? actor
            return card.map { "\($0) → \(label) \(verb)" } ?? "\(label) \(verb)"
        }
        // v7.19: a first-landing-only effect reporting it already spent its
        // one fire this deal (Trapdoor).
        if values["skipped"] != nil { return line("already triggered this deal") }
        // v7.09 SWEEP: outcomes that used to fall through to "X fired". The
        // feed states what an item DID, never that it fired.
        if let m = values["suits"], m > 0 { return line("buries for \(suits(fromMask: Int(m))) this deal") }
        if let r = values["rank"], r > 0 {
            let lbl = DeckManager.ranks.first { $0.value == Int(r) }?.label ?? "\(Int(r))"
            return line("will save \(lbl) this deal")
        }
        if let s = values["opensAt"], s > 0 { return line("opens piles at size \(Int(s))") }
        if values["drainedShield"] != nil { return line("Same Shield drained") }
        if values["drainedBase"] != nil { return line("Base spent") }
        if values["blocked"] != nil { return line("Pillar blocked") }
        if values["saves"] != nil {
            return line(values["revived"] != nil ? "pile revived" : "pile saved")
        }
        if values["warded"] != nil { return line("conversion blocked") }
        if let c = values["cleansed"] ?? values["peeled"], c > 0 {
            let what = "curse\(c > 1 ? "s" : "") removed"
            // The cleansed card is named when it isn't the actor itself.
            if let d = detail, d != actor { return line("\(what) from \(d)") }
            return line(what)
        }
        // The Same-charge family names its charge, not a generic fire.
        if id == "rechargeSameShield" || id == "rechargeSame" { return line("Same Shield charged") }
        if id == "activateSamePower" || id == "activateSame" { return line("Same-Power fired") }
        if let b = values["buried"], b > 0 { return line("buried \(n("buried"))") }
        if let c = values["coins"], c > 0 { return line("+\(n("coins"))◉") }
        if values["coinsLost"] != nil { return line("−\(n("coinsLost"))◉") }
        if values["peeks"] != nil { return line("peek") }
        if values["tells"] != nil || values["hints"] != nil { return line("tell") }
        if values["revealed"] != nil { return line("reveal") }
        if let a = values["applied"], a > 0 {
            return line(detail.map { "sticker on \($0)" } ?? "sticker added")
        }
        if values["purged"] != nil {
            // Long Odds purges the card BENEATH the landing: "7♠ → purged 5♥
            // (Long Odds)". With no landing in flight the purged card leads.
            if let d = detail { return actor != nil ? line("purged \(d)") : lead(d, "purged") }
            return line("card purged")
        }
        if values["kills"] != nil || values["killed"] != nil || values["destroyed"] != nil {
            return line("pile destroyed")
        }
        if values["revived"] != nil { return line("pile revived") }
        if let s = values["shuffled"], s > 0 { return line("shuffled") }
        if let m = values["moved"], m > 0 { return line("cards moved") }
        if let s = values["size"], s > 0 { return line("+\(n("size")) pile size") }
        if values["cards"] != nil { return line("cards returned") }
        if values["copies"] != nil { return line(detail.map { "copied \($0)" } ?? "card copied") }
        if values["charge"] != nil { return line("Same Shield charged") }
        // A bare {fires:1} with none of the above is bookkeeping — but a
        // named fire is still worth one quiet line.
        if values["fires"] != nil { return line("fired") }
        return nil
    }
}

/// The per-deal scrollback + the display queue's source. `enabled` is the
/// debug toggle — disabled, nothing records at all (the toggle test's pin).
public final class EventFeedLog {
    public static let shared = EventFeedLog()
    public init() {}

    /// The debug-menu switch (UI reads/writes the pref; this is the gate).
    public var enabled = false

    /// The current deal's lines, oldest first, capped.
    public private(set) var lines: [String] = []
    /// Lines not yet shown by the UI — drained per display beat, which is
    /// what coalesces one landing's burst into one card.
    private var pending: [String] = []
    private let cap = 60
    private let lock = NSLock()

    /// Map + record one recT entry. No-op while disabled.
    public func post(klass: String, id: String, label: String,
                     values: [String: Double], detail: String? = nil, actor: String? = nil) {
        guard enabled,
              let line = EventFeed.message(klass: klass, id: id, label: label,
                                           values: values, detail: detail, actor: actor) else { return }
        lock.lock()
        lines.append(line)
        if lines.count > cap { lines.removeFirst(lines.count - cap) }
        pending.append(line)
        lock.unlock()
    }

    /// Everything posted since the last drain — the UI shows one batch per
    /// beat, so a single landing's burst reads as one card.
    public func drainPending() -> [String] {
        lock.lock(); defer { lock.unlock() }
        let out = pending
        pending.removeAll()
        return out
    }

    /// A new deal starts its scrollback fresh.
    public func reset() {
        lock.lock()
        lines.removeAll()
        pending.removeAll()
        lock.unlock()
    }
}
