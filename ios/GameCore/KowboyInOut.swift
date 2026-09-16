import Foundation

/// THE KOWBOY's INSIDE OR OUTSIDE (v7.23) — the gap game, his table. The
/// player's CURRENT deck is the shoe (a shuffled COPY: nothing leaves it).
///
/// THE RULES (pinned): two cards draw face up — the GAP (ranked low/high).
/// Call whether the NEXT card falls INSIDE (between them) or OUTSIDE.
/// TIES COUNT AS INSIDE (a card matching either end is in). Correct →
/// +`payout` coins and the chain continues: two NEW gap cards draw. A wrong
/// call — or a shoe that can't deal the next three — ends the game.
///
/// THE EDGE RULE (decided, documented): with ties inside, NO gap is
/// unwinnable, so nothing redraws. Adjacent ranks (7·8) leave the two END
/// ranks inside; identical cards (7·7) leave that ONE rank inside. A ★
/// Joker (or ∅ Blank) as a GAP card is rankless and sorts above the Ace, so
/// it is an open top end: with a 7 and a ★ the gap runs 7…Ace and every
/// rank from 7 up is inside (two rankless gap cards leave nothing inside —
/// OUTSIDE is then the sure call). A DRAWN Joker is always OUTSIDE (it can't
/// sit between anything).
public final class KowboyInOut {
    public enum Call { case inside, outside }

    private var rng: RNG
    private var shoe: [CardSpec]
    private var drawn = 0
    /// The current gap (lo ≤ hi by rank; jokers/blanks sit last).
    public private(set) var gap: (lo: CardSpec, hi: CardSpec)?
    /// The card just called on (for the UI's reveal beat).
    public private(set) var lastDrawn: CardSpec?
    public private(set) var lastWasInside: Bool?
    public private(set) var streak = 0
    public private(set) var over = false

    public init(deck: [CardSpec], seed: UInt32, shuffle: Bool = true) {
        rng = RNG(seed: seed)
        shoe = deck
        // `shuffle: false` is the TEST seam — a scripted shoe order.
        if shuffle {
            for i in stride(from: shoe.count - 1, through: 1, by: -1) {
                shoe.swapAt(i, rng.index(i + 1))
            }
        }
        dealGap()
    }

    public var earned: Int { streak * Self.payout() }
    public static func payout(_ data: GameData = .shared) -> Int {
        max(1, Int(data.items.mystery.raw["insideOutside"]?.asObject?["payout"]?.asNumber ?? 1))
    }

    /// A card's place on the rank line. Rankless cards (★/∅) sort ABOVE the
    /// Ace — outside every gap.
    private static func rankKey(_ c: CardSpec) -> Int {
        c.joker || c.blank ? 15 : c.currentRank
    }

    private func draw() -> CardSpec { let c = shoe[drawn]; drawn += 1; return c }

    private func dealGap() {
        guard shoe.count - drawn >= 2 else { over = true; return }
        let a = draw(), b = draw()
        gap = Self.rankKey(a) <= Self.rankKey(b) ? (a, b) : (b, a)
    }

    /// Is `card` inside the current gap? Ties count as inside. A rankless
    /// draw is NEVER inside (it sorts outside every gap).
    public static func isInside(_ card: CardSpec, gap g: (lo: CardSpec, hi: CardSpec)) -> Bool {
        if Self.rankKey(card) >= 15 { return false }
        return Self.rankKey(card) >= Self.rankKey(g.lo) && Self.rankKey(card) <= Self.rankKey(g.hi)
    }

    /// Call the next card. Returns whether the call was RIGHT; the chain
    /// continues on a right call and ends on a wrong one or a dry shoe.
    @discardableResult
    public func call(_ c: Call) -> Bool {
        guard !over, let g = gap else { return false }
        guard shoe.count - drawn >= 1 else { over = true; return false }
        let next = draw()
        lastDrawn = next
        let inside = Self.isInside(next, gap: g)
        lastWasInside = inside
        let right = (c == .inside) == inside
        if right {
            streak += 1
            dealGap()   // ends itself if the shoe can't deal the next pair
        } else {
            over = true
        }
        return right
    }

    // MARK: - Checkpoint (a kill mid-chain resumes the same chain)

    public func serialize() -> [String: JSONValue] {
        var d: [String: JSONValue] = [
            "shoe": .array(shoe.map { .number(Double($0.id)) }),
            "drawn": .number(Double(drawn)),
            "streak": .number(Double(streak)),
            "over": .bool(over),
        ]
        if let gap { d["gap"] = .array([.number(Double(gap.lo.id)), .number(Double(gap.hi.id))]) }
        return d
    }

    public static func restore(_ d: [String: JSONValue], deck: [CardSpec], seed: UInt32)
        -> KowboyInOut? {
        guard let shoeIds = d["shoe"]?.asArray?.compactMap({ $0.asNumber }).map(Int.init)
        else { return nil }
        var shoe: [CardSpec] = []
        for id in shoeIds {
            guard let c = deck.first(where: { $0.id == id }) else { return nil }
            shoe.append(c)
        }
        let g = KowboyInOut(deck: [], seed: seed)
        g.shoe = shoe
        g.drawn = Int(d["drawn"]?.asNumber ?? 0)
        g.streak = Int(d["streak"]?.asNumber ?? 0)
        g.over = d["over"]?.asBool ?? false
        if let gp = d["gap"]?.asArray, gp.count == 2,
           let lo = deck.first(where: { $0.id == Int(gp[0].asNumber ?? -1) }),
           let hi = deck.first(where: { $0.id == Int(gp[1].asNumber ?? -1) }) {
            g.gap = (lo, hi)
        }
        return g
    }
}
