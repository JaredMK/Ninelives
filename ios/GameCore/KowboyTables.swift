import Foundation

/// THE KOWBOY's TABLE GAMES on the DEAL BOARD (v7.25) — BLACKJACK and INSIDE
/// OR OUTSIDE, rebuilt as engine modes so they play on the standard deal
/// screen with the histogram live (v7.23 had them on a separate table view).
/// Both share the Kowboy contract of his other games: the player's CURRENT
/// deck (every owned card, a shuffled COPY — nothing ever leaves it), a bare
/// loadout (no Pillar, Base, Same Shield or Same-Power), NO kill→curse
/// conversion, no Odds Assist, and no durable write of any kind; the flow
/// pays the coins when the game ends. The board is the table: hands and gaps
/// are PILES, one card per slot, so every card stays visible.
///
/// BLACKJACK — CONTINUOUS (v7.25): no bet. +1 coin per hand WON; a push
/// pays nothing and deals on; the first LOSS ends the game. The Kowboy
/// deals: you get two face-up, he gets one up and one hole. HIT or STAY; he
/// hits under 17 and stands on any 17+ (soft included) — one card at a time
/// (the UI puts a beat between each). Closest to 21 wins, over 21 busts,
/// a tie pushes. Aces (and ★ Jokers) count 11, dropping to 1 to dodge a
/// bust; J/Q/K count 10; a ∅ Blank counts 0. Cards draw from the deck;
/// when it runs dry, every card played so far reshuffles back in
/// (`GameEngine.tableReshuffle`) and play continues. Between hands the
/// board clears and the next hand deals.
///
/// INSIDE OR OUTSIDE (v7.25): the gap's two cards sit on the OUTER piles
/// (low left, high right) with an EMPTY pile between them; the player calls
/// INSIDE or OUTSIDE (no pile pick) and the drawn card lands on the middle
/// pile. Right → +`payout` coin and a fresh gap deals; wrong → the game
/// ends. TIES COUNT AS INSIDE. Adjacent ranks leave the two ends inside;
/// identical ends leave that one rank; a ★/∅ drawn is always OUTSIDE (it
/// has no rank); a ★/∅ as a GAP card sorts above the Ace, an open top end.
/// The deck running out (no room for the next gap + a draw) ends the game
/// as a completion — the chain so far still pays.
public enum Blackjack {
    /// Hand slots per row (his row on top, yours underneath). A 6th+ card
    /// stacks on the last slot (the pile shows its top and a count).
    public static let columns = 5
    /// Every column holds two piles: the TOP one is his, the BOTTOM yours.
    public static func layout() -> BoardLayout {
        let cols = Array(repeating: 2, count: columns)
        return BoardLayout(cols: cols, piles: columns * 2, rows: 2)
    }
    public static func dealerSlot(_ i: Int) -> Int { 2 * min(i, columns - 1) }
    public static func playerSlot(_ i: Int) -> Int { 2 * min(i, columns - 1) + 1 }
    public static var dealerSlots: [Int] { (0..<columns).map { 2 * $0 } }
    public static var playerSlots: [Int] { (0..<columns).map { 2 * $0 + 1 } }
    /// He stands on 17 or better, soft included.
    public static let dealerStands = 17
    /// The bare loadout: no Pillar and no Base in any column.
    public static func emptyLoadout(_ layout: BoardLayout) -> [String?] {
        Array(repeating: nil, count: layout.cols.count)
    }
    public static func runConfig(cols: [Int], noStickers: Bool) -> RunConfig {
        RunConfig(cols: cols, sameCharge: false, samePower: nil, samePowerVariant: nil,
                  pillarRankVariants: [:], shopRolls: [:],
                  noStickers: noStickers, isAmbush: false, isBoss: false, blackjack: true)
    }
    /// A card's points: faces 10, an Ace or a ★ 11 (soft), a ∅ 0.
    public static func cardPoints(_ c: LiveCard) -> Int {
        if c.blank { return 0 }
        if c.joker || c.value == 14 { return 11 }
        return min(10, c.value)
    }
    /// A hand's best total: every Ace/★ drops from 11 to 1 while it busts.
    public static func handValue(_ hand: [LiveCard]) -> Int {
        var total = hand.reduce(0) { $0 + cardPoints($1) }
        var softs = hand.filter { $0.joker || $0.value == 14 }.count
        while total > 21, softs > 0 { total -= 10; softs -= 1 }
        return total
    }
    /// Coins per hand won (items.js `mystery.blackjack.payout`, default 1).
    public static func payoutPerWin(_ data: GameData = .shared) -> Int {
        max(1, data.items.mystery.int("blackjack", "payout", 1))
    }
    public static func payout(wins: Int, _ data: GameData = .shared) -> Int { wins * payoutPerWin(data) }
}

public enum InsideOutside {
    public static let loPile = 0, midPile = 1, hiPile = 2
    public static func layout() -> BoardLayout { CampaignLayout.layoutForPiles(3) }   // [1,1,1]
    public static func emptyLoadout(_ layout: BoardLayout) -> [String?] {
        Array(repeating: nil, count: layout.cols.count)
    }
    public static func runConfig(cols: [Int], noStickers: Bool) -> RunConfig {
        RunConfig(cols: cols, sameCharge: false, samePower: nil, samePowerVariant: nil,
                  pillarRankVariants: [:], shopRolls: [:],
                  noStickers: noStickers, isAmbush: false, isBoss: false, insideOutside: true)
    }
    /// A card's place on the rank line — rankless cards (★/∅) sort ABOVE
    /// the Ace, so as a gap end they open the top of the range.
    public static func rankKey(_ c: LiveCard) -> Int { c.joker || c.blank ? 15 : c.value }
    /// Is `card` inside the gap? TIES COUNT AS INSIDE; a rankless draw never is.
    public static func isInside(_ card: LiveCard, lo: LiveCard, hi: LiveCard) -> Bool {
        if rankKey(card) >= 15 { return false }
        return rankKey(card) >= rankKey(lo) && rankKey(card) <= rankKey(hi)
    }
    /// Coins per right call (items.js `mystery.insideOutside.payout`).
    public static func payoutPerWin(_ data: GameData = .shared) -> Int {
        max(1, data.items.mystery.int("insideOutside", "payout", 1))
    }
    public static func payout(wins: Int, _ data: GameData = .shared) -> Int { wins * payoutPerWin(data) }
}

/// How one hand of a table game ended.
public enum TableResult: String, Sendable { case win, lose, push }

extension RunConfig {
    /// Any of the Kowboy's five games — the shared no-conversion rule.
    public var isKowboyGame: Bool { redOrBlack || standoff || callTheSuit || blackjack || insideOutside }
    /// His TABLE games (v7.25): no Higher/Lower/Same calls at all — the
    /// table methods drive every draw.
    public var isKowboyTable: Bool { blackjack || insideOutside }
    /// v7.25: the Odds Assist stays dark in EVERY Kowboy game except the
    /// higher/lower Standoff (the one game its odds mean anything in).
    public var assistSuppressed: Bool { redOrBlack || callTheSuit || blackjack || insideOutside }
}

extension GameEngine {

    // MARK: - Reads

    /// The cards on his slots / yours, in slot order (a stacked overflow slot
    /// contributes every card it holds).
    public var blackjackDealerHand: [LiveCard] { Blackjack.dealerSlots.flatMap { board.piles[$0].cards } }
    public var blackjackPlayerHand: [LiveCard] { Blackjack.playerSlots.flatMap { board.piles[$0].cards } }
    public var blackjackPlayerValue: Int { Blackjack.handValue(blackjackPlayerHand) }
    public var blackjackDealerValue: Int { Blackjack.handValue(blackjackDealerHand) }
    /// His visible total: the hole card counts only once it is turned.
    public var blackjackDealerShownValue: Int {
        run.bjHoleHidden ? Blackjack.handValue(Array(blackjackDealerHand.prefix(1))) : blackjackDealerValue
    }
    /// The pile the hole card sits on (face-down while `run.bjHoleHidden`).
    public var blackjackHolePile: Int { Blackjack.dealerSlot(1) }
    /// The gap on the table (nil while the middle draw is pending a redeal).
    public var insideOutsideGap: (lo: LiveCard, hi: LiveCard)? {
        guard let lo = board.top(InsideOutside.loPile), let hi = board.top(InsideOutside.hiPile) else { return nil }
        return (lo, hi)
    }
    /// The table game's running tally — hands won (blackjack) / right calls.
    public var tableWins: Int { run?.tableWins ?? 0 }
    /// True between hands: the board is waiting for `tableNextHand()`.
    public var tableBetweenHands: Bool { run?.tablePhase == "between" }
    public var tableIsOver: Bool { status != "playing" }

    // MARK: - The opening deal (from `start`)

    /// The table's opening deal — called by `start()` in place of the
    /// one-card-per-pile deal.
    func tableOpeningDeal() {
        if runConfig.blackjack {
            tableDealBlackjackHand()
        } else if runConfig.insideOutside {
            tableDealGap()
        }
    }

    private func tableDealBlackjackHand() {
        // You: two up. Him: one up, one hole.
        if let c = tableDraw() { board.push(Blackjack.playerSlot(0), c) }
        if let c = tableDraw() { board.push(Blackjack.dealerSlot(0), c) }
        if let c = tableDraw() { board.push(Blackjack.playerSlot(1), c) }
        if let c = tableDraw() { board.push(Blackjack.dealerSlot(1), c) }
        run.bjHoleHidden = true
        run.tablePhase = "player"
        run.tableHands += 1
        logAction("BLACKJACK hand \(run.tableHands) — you \(blackjackPlayerValue), he shows \(blackjackDealerShownValue)")
    }

    private func tableDealGap() {
        guard deck.remaining() >= 3, let a = deck.draw(), let b = deck.draw() else {
            tableGameOver(reason: "the deck ran out")
            return
        }
        let (lo, hi) = InsideOutside.rankKey(a) <= InsideOutside.rankKey(b) ? (a, b) : (b, a)
        board.push(InsideOutside.loPile, lo)
        board.push(InsideOutside.hiPile, hi)
        run.tablePhase = "player"
        run.tableHands += 1
        logAction("INSIDE OR OUTSIDE gap \(run.tableHands) — \(cardName(lo)) · \(cardName(hi))")
    }

    /// A draw for the table: an empty deck reshuffles the spent cards first
    /// (blackjack); nil only when there is truly nothing left anywhere.
    private func tableDraw() -> LiveCard? {
        if deck.isEmpty, runConfig.blackjack { tableReshuffle() }
        return deck.draw()
    }

    /// BLACKJACK: every card played so far goes back into the deck, shuffled.
    @discardableResult
    public func tableReshuffle() -> Int {
        guard !run.tableDiscard.isEmpty else { return 0 }
        let n = run.tableDiscard.count
        deck.inject(run.tableDiscard)
        run.tableDiscard = []
        logLine("the deck ran dry — \(n) played cards shuffled back in")
        recT("kowboy", "tableReshuffle", "Reshuffle", ["cards": Double(n)])
        emit(.tableReshuffled(count: n))
        return n
    }

    // MARK: - Blackjack

    /// HIT: one card onto your next slot. A bust ends the game.
    public func blackjackHit() {
        guard runConfig.blackjack, status == "playing", run.tablePhase == "player" else { return }
        guard let c = tableDraw() else { blackjackStand(); return }   // nothing anywhere: stand
        let slot = Blackjack.playerSlot(blackjackPlayerHand.count)
        board.push(slot, c)
        logLine("HIT — \(cardName(c)) · you \(blackjackPlayerValue)")
        emit(.tableDealt(index: slot, faceDown: false))
        if blackjackPlayerValue > 21 {
            logLine("BUST at \(blackjackPlayerValue)")
            tableHandOver(.lose, reason: "bust")
        }
    }

    /// STAY: the hole card turns; the dealer's draws follow one step at a
    /// time (`blackjackDealerStep`), so the UI can pace them.
    public func blackjackStand() {
        guard runConfig.blackjack, status == "playing", run.tablePhase == "player" else { return }
        run.bjHoleHidden = false
        run.tablePhase = "dealer"
        logLine("STAY at \(blackjackPlayerValue) — his hole card turns: he has \(blackjackDealerValue)")
        emit(.tableHoleRevealed(index: blackjackHolePile))
    }

    /// One dealer draw while he sits under 17. Returns the pile the card
    /// landed on, or nil when he stands (the hand then settles).
    @discardableResult
    public func blackjackDealerStep() -> Int? {
        guard runConfig.blackjack, status == "playing", run.tablePhase == "dealer" else { return nil }
        if blackjackDealerValue < Blackjack.dealerStands, let c = tableDraw() {
            let slot = Blackjack.dealerSlot(blackjackDealerHand.count)
            board.push(slot, c)
            logLine("he hits — \(cardName(c)) · he has \(blackjackDealerValue)")
            emit(.tableDealt(index: slot, faceDown: false))
            return slot
        }
        blackjackSettle()
        return nil
    }

    private func blackjackSettle() {
        let you = blackjackPlayerValue, him = blackjackDealerValue
        let result: TableResult
        if you > 21 { result = .lose }
        else if him > 21 { result = .win }
        else { result = you > him ? .win : (you < him ? .lose : .push) }
        logLine("SETTLE — you \(you), he \(him): \(result.rawValue)")
        tableHandOver(result, reason: him > 21 ? "he busts" : (result == .push ? "push" : "closest to 21"))
    }

    // MARK: - Inside or Outside

    /// The call: the next card lands on the middle pile and resolves.
    public func insideOutsideCall(inside: Bool) {
        guard runConfig.insideOutside, status == "playing", run.tablePhase == "player",
              let gap = insideOutsideGap else { return }
        guard let c = deck.draw() else { tableGameOver(reason: "the deck ran out"); return }
        board.push(InsideOutside.midPile, c)
        let landedInside = InsideOutside.isInside(c, lo: gap.lo, hi: gap.hi)
        let right = landedInside == inside
        logLine("\(inside ? "INSIDE" : "OUTSIDE") — \(cardName(c)) fell \(landedInside ? "INSIDE" : "OUTSIDE") \(cardName(gap.lo))…\(cardName(gap.hi))")
        emit(.tableDealt(index: InsideOutside.midPile, faceDown: false))
        tableHandOver(right ? .win : .lose, reason: landedInside ? "inside" : "outside")
    }

    // MARK: - Hands

    private func tableHandOver(_ result: TableResult, reason: String) {
        if result == .win { run.tableWins += 1 }
        let name = runConfig.blackjack ? "Blackjack" : "Inside or Outside"
        recT("kowboy", runConfig.blackjack ? "blackjackHand" : "insideOutsideCall", name,
             [result.rawValue: 1], detail: reason)
        emit(.tableHandOver(result: result, wins: run.tableWins, reason: reason))
        if result == .lose {
            tableGameOver(reason: reason)
        } else {
            run.tablePhase = "between"
        }
    }

    /// Clear the table and deal the next hand / gap. Blackjack keeps the
    /// spent cards for the reshuffle; Inside or Outside consumes them.
    public func tableNextHand() {
        guard runConfig.isKowboyTable, status == "playing", run.tablePhase == "between" else { return }
        var spent: [LiveCard] = []
        for i in 0..<board.size { spent += board.drain(i) }
        if runConfig.blackjack { run.tableDiscard += spent }
        emit(.tableHandCleared)
        if runConfig.blackjack {
            if deck.remaining() < 4 { tableReshuffle() }
            tableDealBlackjackHand()
        } else {
            tableDealGap()   // ends the game itself when the deck can't seat a gap + a draw
        }
    }

    /// DEBUG (the panel's WIN NOW / LOSE NOW): end the table game where it
    /// stands — the tally pays as usual.
    public func tableDebugEnd() { tableGameOver(reason: "ended from the debug panel") }

    /// The table game ENDS — always a completion through the `.won` seam
    /// (never a climb death); `run.result` carries whether the tally paid.
    private func tableGameOver(reason: String) {
        guard status == "playing" else { return }
        run.tablePhase = "over"
        run.bjHoleHidden = false
        run.tableEndReason = reason
        status = "won"
        run.phase = "ended"
        run.result = run.tableWins > 0 ? "win" : "loss"
        let name = runConfig.blackjack ? "BLACKJACK" : "INSIDE OR OUTSIDE"
        logAction("\(name) OVER — \(reason); \(run.tableWins) \(runConfig.blackjack ? "hand" : "call")\(run.tableWins == 1 ? "" : "s") won")
        emit(.won(pillarPayout: PillarPayout(bonus: 0, lines: [])))
    }
}
