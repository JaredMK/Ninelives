import Foundation

/// THE KOWBOY's BLACKJACK (v7.23) — one round, he deals, the player's
/// CURRENT deck is the shoe (a shuffled COPY: nothing leaves the deck, no
/// durable consequence). NOT a pile deal — its own table.
///
/// THE RULES (pinned): bet 1…purse up front (the game never rolls at a 0
/// purse — the Kowboy's game roll skips it). Player two face-up, Kowboy one
/// up + one down. Player hits or stays; he hits below 17 and stands on ANY
/// 17+ (soft included). Closest to 21 wins, over 21 busts, a tie PUSHES
/// (the bet returns). Aces count 11, dropping to 1 to dodge a bust (soft
/// handling); J/Q/K count 10; a ★ Joker counts as an Ace; a ∅ Blank counts
/// 0 (it is nothing). Payout 1:1. If the shoe can't finish the round it
/// ends in a push (a 3-card deck can't be fleeced).
public final class KowboyBlackjack {
    public enum Phase: String { case betting, player, dealer, done }
    public enum Result: String { case win, lose, push }

    private var rng: RNG
    private var shoe: [CardSpec]
    private var drawn = 0
    public private(set) var bet = 0
    public private(set) var playerHand: [CardSpec] = []
    public private(set) var dealerHand: [CardSpec] = []
    /// The hole card stays face-down until the player stands.
    public private(set) var holeRevealed = false
    public private(set) var phase: Phase = .betting
    public private(set) var result: Result?

    public init(deck: [CardSpec], seed: UInt32, shuffle: Bool = true) {
        rng = RNG(seed: seed)
        shoe = deck
        // Fisher–Yates on the shoe, off the node's stream. `shuffle: false`
        // is the TEST seam — a scripted shoe order.
        if shuffle {
            for i in stride(from: shoe.count - 1, through: 1, by: -1) {
                shoe.swapAt(i, rng.index(i + 1))
            }
        }
    }

    /// The round's value rules. ★ = the soft Ace's twin; ∅ = 0.
    public static func cardPoints(_ c: CardSpec) -> Int {
        if c.blank { return 0 }
        if c.joker || c.currentRank == 14 { return 11 }   // soft for now
        return min(10, c.currentRank)
    }

    /// A hand's best total: faces 10, aces/jokers soft 11→1.
    public static func handValue(_ hand: [CardSpec]) -> Int {
        var total = hand.reduce(0) { $0 + cardPoints($1) }
        var softs = hand.filter { $0.joker || $0.currentRank == 14 }.count
        while total > 21, softs > 0 { total -= 10; softs -= 1 }
        return total
    }
    public var playerValue: Int { Self.handValue(playerHand) }
    public var dealerValue: Int { Self.handValue(dealerHand) }
    public var dealerVisibleValue: Int { holeRevealed ? dealerValue : Self.handValue(Array(dealerHand.prefix(1))) }
    public var playerBust: Bool { playerValue > 21 }

    /// Bet and deal. Refuses an out-of-purse or sub-1 bet, and a shoe that
    /// can't deal the opening four (the round would be a sham — push out).
    @discardableResult
    public func placeBet(_ n: Int, purse: Int) -> Bool {
        guard phase == .betting, n >= 1, n <= purse else { return false }
        guard shoe.count - drawn >= 4 else { phase = .done; result = .push; return false }
        bet = n
        playerHand = [draw(), draw()]
        dealerHand = [draw(), draw()]
        phase = .player
        if playerBust { settle() }    // two 11s is the only instant bust path
        return true
    }

    private func draw() -> CardSpec { let c = shoe[drawn]; drawn += 1; return c }

    /// Player takes a card. A bust settles immediately.
    public func hit() {
        guard phase == .player else { return }
        if shoe.count - drawn < 1 { settle(); return }   // shoe ran dry: push out
        playerHand.append(draw())
        if playerBust { settle() }
    }

    /// Player stands: the hole card turns and he plays his rule.
    public func stay() {
        guard phase == .player else { return }
        holeRevealed = true
        phase = .dealer
        while Self.handValue(dealerHand) < 17, shoe.count - drawn >= 1 {
            dealerHand.append(draw())
        }
        settle()
    }

    private func settle() {
        holeRevealed = true
        phase = .done
        let p = playerValue, d = dealerValue
        if p > 21 { result = .lose; return }
        if d > 21 { result = .win; return }
        result = p > d ? .win : p < d ? .lose : .push
    }

    /// Coins the flow pays at the end (the bet was charged at bet time;
    /// a push returns it).
    public func payout() -> Int {
        switch result {
        case .win: return bet * 2
        case .push: return bet
        case .lose, nil: return 0
        }
    }

    // MARK: - Checkpoint (a kill mid-round resumes the same round)

    public func serialize() -> [String: JSONValue] {
        [
            "shoe": .array(shoe.map { .number(Double($0.id)) }),
            "drawn": .number(Double(drawn)),
            "bet": .number(Double(bet)),
            "player": .array(playerHand.map { .number(Double($0.id)) }),
            "dealer": .array(dealerHand.map { .number(Double($0.id)) }),
            "hole": .bool(holeRevealed),
            "phase": .string(phase.rawValue),
            "result": result.map { JSONValue.string($0.rawValue) } ?? .null,
        ]
    }

    /// Rebuild the round from the checkpoint. `deck` is the CURRENT deck —
    /// the ids resolve against it (cards never left it, so they all do).
    public static func restore(_ d: [String: JSONValue], deck: [CardSpec], seed: UInt32)
        -> KowboyBlackjack? {
        guard let shoeIds = d["shoe"]?.asArray?.compactMap({ $0.asNumber }).map(Int.init),
              let playerIds = d["player"]?.asArray?.compactMap({ $0.asNumber }).map(Int.init),
              let dealerIds = d["dealer"]?.asArray?.compactMap({ $0.asNumber }).map(Int.init),
              let phase = Phase(rawValue: d["phase"]?.asString ?? "")
        else { return nil }
        func cards(_ ids: [Int]) -> [CardSpec]? {
            // The cards never left the deck, so every id resolves. Any miss
            // means the checkpoint is stale — the flow drops the round.
            var out: [CardSpec] = []
            for id in ids {
                guard let c = deck.first(where: { $0.id == id }) else { return nil }
                out.append(c)
            }
            return out
        }
        guard let shoe = cards(shoeIds), let player = cards(playerIds), let dealer = cards(dealerIds)
        else { return nil }
        let g = KowboyBlackjack(deck: [], seed: seed)   // fresh rng; the shoe is restored
        g.shoe = shoe
        g.drawn = Int(d["drawn"]?.asNumber ?? 0)
        g.bet = Int(d["bet"]?.asNumber ?? 0)
        g.playerHand = player
        g.dealerHand = dealer
        g.holeRevealed = d["hole"]?.asBool ?? false
        g.phase = phase
        g.result = d["result"]?.asString.flatMap(Result.init(rawValue:))
        return g
    }
}
