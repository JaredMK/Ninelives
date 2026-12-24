import Foundation

/// An ordered label→amount tally. The web keeps `run.bonusEvents` as a plain
/// object and itemizes it in insertion order; a Swift Dictionary would scramble
/// that, so this preserves first-seen order.
public struct OrderedTally: Sendable, Equatable {
    public private(set) var keys: [String] = []
    private var values: [String: Double] = [:]

    public init() {}
    public subscript(key: String) -> Double {
        get { values[key] ?? 0 }
        set {
            if values[key] == nil { keys.append(key) }
            values[key] = newValue
        }
    }
    public mutating func add(_ key: String, _ amount: Double) { self[key] = self[key] + amount }
    public var pairs: [(label: String, amount: Double)] { keys.map { ($0, values[$0]!) } }
    public var isEmpty: Bool { keys.isEmpty }
}

/// A queued paid-bury offer awaiting the player's Yes/No.
public struct TributeOffer: Sendable, Equatable {
    public var index: Int
    public var count: Int
    public var cost: Double
    public var label: String
    public var type: String
}

/// A queued optional post-landing action awaiting the player's Yes/No.
public struct PendingAction: Sendable, Equatable {
    public var kind: String   // "shuffle" | "donate"
    public var index: Int
    public var target: Int?
}

/// A Second Wind save roll that HIT, parked for the player's call (iOS
/// consent mode): save the pile (its top STAYS; the buried cards + the
/// killer shuffle back into the deck) or let it die. The killing card is
/// HELD here — out of deck and piles — until `answerSecondWind` settles it.
public struct PendingSecondWind {
    public var index: Int
    public var col: Int
    public var guess: Guess
    public var killingCard: LiveCard
    /// Cards the save would shuffle back into the deck (the pile's buried
    /// cards + the killer — the top stays) — the X the prompt states.
    public var recycleCount: Int
}

/// One debug-logbook entry — ground-truth, appended where effects execute.
public struct LogEntry: Sendable, Equatable {
    public var title: String
    public var lines: [String]
}

/// v7.33 DECISION QUALITY — one call's odds, as the player could have known
/// them: read off the same census the histogram draws, BEFORE the draw.
public struct CallRecord: Equatable, Sendable {
    public var pile: Int
    public var call: Guess
    /// The top card called on, and the card that came ("7♥").
    public var top: String
    public var drawn: String
    /// The chance of the call made.
    public var p: Double
    /// The best chance any legal call on the board offered, and where.
    public var bestP: Double
    public var bestPile: Int
    public var bestCall: Guess
    public var bestTop: String
    /// The call itself was right — the rule alone, no item's help (a ★ on
    /// either side counts: that is the rule, not an item).
    public var rawCorrect: Bool
    /// The call as the engine resolved it, item saves included.
    public var correct: Bool
    /// Was this the call the odds favoured (within `Tuning`'s tolerance)?
    public var withOdds: Bool

    public init(pile: Int, call: Guess, top: String, drawn: String, p: Double, bestP: Double,
                bestPile: Int, bestCall: Guess, bestTop: String, rawCorrect: Bool, correct: Bool,
                withOdds: Bool) {
        self.pile = pile; self.call = call; self.top = top; self.drawn = drawn
        self.p = p; self.bestP = bestP; self.bestPile = bestPile; self.bestCall = bestCall
        self.bestTop = bestTop; self.rawCorrect = rawCorrect; self.correct = correct
        self.withOdds = withOdds
    }
}

/// v7.33: the running decision tally — per deal on `RunState`, per climb on
/// `CampaignState`, lifetime on `StatsRecord`.
public struct CallTally: Equatable, Sendable {
    /// Calls whose odds were recorded (every higher / lower / same call the
    /// player makes on an ordinary deal).
    public var calls = 0
    /// …of which the player took the best odds on the board.
    public var withOdds = 0
    /// Σ chance of each call made — the calls a player "should" have won.
    public var expected = 0.0
    /// Calls right by the rule alone.
    public var rawCorrect = 0
    /// Calls an item turned from wrong to right (Wild Aces, Same-Safe, the
    /// tolerance family) — the gap between `rawCorrect` and the engine's
    /// `correctGuesses`.
    public var itemSaves = 0

    public init() {}
    /// Calls won minus calls expected: above 0 ran hot, below ran cold.
    public var luck: Double { Double(rawCorrect) - expected }
    public static func + (a: CallTally, b: CallTally) -> CallTally {
        var o = a
        o.calls += b.calls; o.withOdds += b.withOdds; o.expected += b.expected
        o.rawCorrect += b.rawCorrect; o.itemSaves += b.itemSaves
        return o
    }
    public var json: JSONValue {
        .object(["n": .number(Double(calls)), "with": .number(Double(withOdds)),
                 "exp": .number(expected), "raw": .number(Double(rawCorrect)),
                 "saves": .number(Double(itemSaves))])
    }
    public init(json: JSONValue?) {
        guard let o = json?.asObject else { return }
        calls = Int(o["n"]?.asNumber ?? 0); withOdds = Int(o["with"]?.asNumber ?? 0)
        expected = o["exp"]?.asNumber ?? 0; rawCorrect = Int(o["raw"]?.asNumber ?? 0)
        itemSaves = Int(o["saves"]?.asNumber ?? 0)
    }
}

/// The formal run-state wrapper: phase, the run's seed, and summary stats.
public final class RunState {
    /// "start" | "active" | "ended"
    public var phase = "start"
    public var seed: UInt32
    /// "win" | "loss" once ended.
    public var result: String?
    public var correctGuesses = 0
    public var totalGuesses = 0
    /// v7.33: this deal's decision tally and its most recent call (the
    /// death screen's verdict reads `lastCall`; only the tally snapshots).
    public var calls = CallTally()
    public var lastCall: CallRecord?
    /// v7.33 PAUPER: the purse as the deal STARTED — the family's gate reads
    /// this snapshot, never the live purse (nil = unwired, never broke).
    public var purseAtStart: Int?
    /// Draws made by the initial deal, so "cards drawn during play" excludes them.
    public var dealDraws = 0
    public var cardsDrawn = 0
    /// The run deals into the STICKER phase: `started` false, sticker window open.
    public var started = false
    public var stickerWindow = true

    /// Column sizes (e.g. [3,4,3]); nil for column-agnostic legacy/test runs.
    public var cols: [Int]?
    /// pile index → its column index.
    public var pileColumns: [Int]?
    /// Per-column Pillar binding, locked at startRun.
    public var pillars: [String?]?
    /// The equipped Same-Power for this deal.
    public var samePower: String?
    /// The power's climb-fixed variant, when it rolls one (Burrow's suit —
    /// Second Sight's red/black roll retired in v6.78). Nil for the fixed
    /// powers.
    public var samePowerVariant: String?
    /// The rank-variant pillars' locked ranks, by pillar id.
    public var pillarRankVariants: [String: Int] = [:]
    /// SHOP-ROLLED pillar/base values (v6.76): item id → its climb-locked
    /// {rank}/{suit} (Rank Shield, Void Tribute, Majority Rule…). Threaded
    /// from the campaign at deal creation via RunConfig; round-trips the
    /// mid-deal snapshot.
    public var shopRolls: [String: ShopRoll] = [:]
    /// DAILY SUIT (v6.76): column → the suit its Daily Suit pillar shields
    /// THIS deal, rolled at Start Run off the deal's seeded stream. A redeal
    /// re-creates the engine with a fresh seed, which re-rolls it — no reset
    /// needed. Nil for column-agnostic legacy/test runs. Round-trips the
    /// mid-deal snapshot.
    public var dailySuits: [Int: String]?
    /// Synapse-link adjacency the UI pushes in (pile → directly linked piles).
    public var links: [Int: [Int]] = [:]

    public var suitBountyHits: [Int]?
    public var eightTributesUsed: [Int]?
    public var sameTributesUsed: [Int]?
    public var denseBuryUsed: [Int]?
    /// Revive (one-shot per deal, per column).
    public var reviveUsed: [Bool]?

    /// Per-column Base binding, locked at Start Run.
    public var bases: [String?]?
    /// `basesUsed[col]` — false means charged (ready), true means already fired.
    public var basesUsed: [Bool]?
    /// This deal's Base randomizers (Set Value's value, Suit Tally's suit).
    public var baseRandom: (value: Int, suit: String?)?

    /// How many of the NEXT draws still show the upcoming card on the deck.
    public var kamikazeRevealLeft = 0
    public var pendingActions: [PendingAction] = []
    public var pendingTributes: [TributeOffer] = []
    /// Opt-in Diamond Ripple consent (iOS UI): when true, a landing that would
    /// auto-shuffle every ♦-topped pile instead records `pendingRipple` and
    /// waits for `answerRipple`. DEFAULT FALSE — the web's auto-shuffle, and
    /// every fixture/trace runs with it unset.
    public var rippleNeedsConsent = false
    /// The ♦-top piles a consented Diamond Ripple would shuffle (captured at
    /// the landing) + the landing pile's column (for the fired pulse).
    public var pendingRipple: (piles: [Int], col: Int?)?
    /// Same consent discipline as `rippleNeedsConsent`, for the two effects
    /// v6.55 turns into player choices: Second Wind's save (save it or let it
    /// die) and the Link Shuffler Same-Power (shuffle or keep the order).
    /// DEFAULT FALSE — the web auto-applies both, and every fixture/trace runs
    /// with them unset.
    public var secondWindNeedsConsent = false
    public var samePowerNeedsConsent = false
    /// A Second Wind roll that hit, awaiting `answerSecondWind`.
    public var pendingSecondWind: PendingSecondWind?
    /// A correct Same with the Link Shuffler equipped, awaiting
    /// `answerPowerShuffle` — the value is the hub pile the Same was called on.
    public var pendingPowerShuffle: Int?

    /// Live DURING-DEAL bonus-coin tally + its itemization (v6.94). Only
    /// coins earned mid-deal land here (sticker payouts, live pillar coins,
    /// base effects, tribute costs). Deal-END awards never touch it — scoring
    /// pillars pay via `pillarPayout()` and Payout stickers via
    /// `board.extraCoinUnits()` at the scoring pass — so Devil's Deal and
    /// Bonus Reset (which double/zero THIS tally) can't touch money that
    /// hasn't been earned yet, and the in-deal tracker reads it directly.
    public var bonusCoins: Double = 0
    public var bonusEvents = OrderedTally()

    /// Per-column consecutive-correct-guess streak.
    public var colStreak: [Int]?
    public var secondWindUsed: [Bool]?
    /// Gambler: the deal-end coin flip is rolled ONCE per Gambler column at
    /// Start Run and memoized here (column → won), so every payout PROJECTION
    /// (the HUD re-reads `pillarPayout()` per render) shows the SAME result the
    /// deal end pays — no read ever consumes the action-stream rng. Nil for
    /// column-agnostic legacy/test runs. Round-trips the mid-deal snapshot.
    public var gamblerFlips: [Int: Bool]?

    /// Accrued this run, written back to the persistent card on a WIN.
    public var compoundUpdates: [Int: Int] = [:]
    public var snowballUpdates: [Int: Int] = [:]
    public var stickerPeels: [Int: Int] = [:]

    /// v6.85 FRESH CURSES — the deferred-activation ledger: curses a
    /// conversion appended DURING the current landing, so
    /// the later stages of the SAME landing must skip them (a converted
    /// Leech would otherwise toll immediately in maybeStickerTribute).
    /// TRANSIENT within one guess: cleared at every guess entry, so it is
    /// always empty between actions and never needs the snapshot.
    public var freshCurses: [(cardId: Int, type: String)] = []

    /// v7.19 TRAPDOOR is FIRST-LANDING-ONLY per deal: the card ids whose
    /// Trapdoor already opened. Without this ledger two Trapdoor carriers
    /// could bounce each other forever — each dropped card returns to the
    /// deck, lands again later, and its own Trapdoor fires again. A card in
    /// this set lands harmlessly (its Trapdoor reports itself "skipped").
    /// Per-deal and round-trips the mid-deal snapshot, or save/resume would
    /// re-arm the loop.
    public var trapdoorFired = Set<Int>()

    /// v7.19 THE STANDOFF — the kill ledger: piles killed by the PLAYER's
    /// calls vs the KOWBOY's. First side to `Standoff.killLimit` LOSES.
    /// Per-deal and round-trips the mid-deal snapshot, or a kill mid-game
    /// would restart the duel at love-all.
    public var standoffPlayerKills = 0
    public var standoffKowboyKills = 0
    /// THE STANDOFF — whose call is next: true from the moment the player's
    /// call resolves until the Kowboy's does. Set by `GameEngine.guess`, and
    /// it round-trips the mid-deal snapshot: a kill during his beat resumes
    /// ON his beat. (It used to live in the deal controller, unsaved, so a
    /// resume skipped his move and handed the player two calls in a row.)
    public var standoffKowboyTurn = false

    /// v7.25 THE KOWBOY's TABLE GAMES: the running tally (hands won / right
    /// calls), the hand count, the hand phase ("player" / "dealer" /
    /// "between" / "over"), the blackjack hole card's face-down state, and
    /// blackjack's spent cards awaiting the reshuffle. All round-trip the
    /// mid-deal snapshot.
    public var tableWins = 0
    public var tableHands = 0
    public var tablePhase = "player"
    public var bjHoleHidden = false
    public var tableDiscard: [LiveCard] = []
    /// Why the table game ended ("bust" / "closest to 21" / "outside" / "the
    /// deck ran out" …) — the result card's wording. nil while it plays.
    public var tableEndReason: String?

    /// Display-only: the next deck card(s) are revealed — `peekNextCount`
    /// upcoming draws run face-up (v7.22: Twin Spark's X-peek made it a
    /// count; the bool API stays for every arming site).
    public var peekNextCount = 0
    public var revealNextActive: Bool {
        get { peekNextCount > 0 }
        set { peekNextCount = newValue ? max(1, peekNextCount) : 0 }
    }
    /// REVEAL (v7.22): the Revealer sticker / Diamond Reveal pillar's three
    /// deck cards — one IS the next draw, two are random, display order
    /// shuffled (the player never learns which). Card ids; the next draw
    /// clears it, like a peek.
    public var revealCards: [Int] = []
    /// Pile indices with an active directional hint (display only).
    public var tellPiles = Set<Int>()
    /// Piles armed by SPADE WHISPERS. Kept apart from `tellPiles` because a
    /// Tell hint is spent by the very next draw, while a whisper lasts for
    /// `tellDrawsLeft` draws — on ITS OWN pile, never board-wide.
    public var whisperPiles = Set<Int>()
    /// How many upcoming DRAWS still carry a whole-board Tell-style hint.
    public var tellDrawsLeft = 0
    /// Debug logbook — dev tooling only, never read by game logic.
    public var log: [LogEntry] = []

    init(seed: UInt32, cols: [Int]?, pileColumns: [Int]?, pileCount: Int, samePower: String?) {
        self.seed = seed
        self.cols = cols
        self.pileColumns = pileColumns
        self.samePower = samePower
        if let cols {
            let n = cols.count
            suitBountyHits = Array(repeating: 0, count: n)
            eightTributesUsed = Array(repeating: 0, count: n)
            sameTributesUsed = Array(repeating: 0, count: n)
            denseBuryUsed = Array(repeating: 0, count: n)
            reviveUsed = Array(repeating: false, count: n)
            basesUsed = Array(repeating: false, count: n)
            colStreak = Array(repeating: 0, count: n)
            secondWindUsed = Array(repeating: false, count: n)
            gamblerFlips = [:]
            dailySuits = [:]
        }
    }
}

/// Per-run layout/modifier data handed to `GameEngine.create`.
public struct RunConfig {
    /// The column-size array (e.g. [3,4,3]) — teaches the otherwise
    /// column-agnostic engine which piles belong to which COLUMN. Omitted/empty
    /// → no column info and no Pillar effects.
    public var cols: [Int]?
    /// Same Charge, seeded from the campaign (it persists across deals).
    public var sameCharge = false
    /// The equipped Same-Power id.
    public var samePower: String?
    /// Its climb-fixed variant (Burrow's suit / Second Sight's colour).
    public var samePowerVariant: String?
    /// The rank-variant pillars' locked ranks, by pillar id.
    public var pillarRankVariants: [String: Int] = [:]
    /// The shop-rolled items' climb-locked {rank}/{suit}, by item id (v6.76).
    public var shopRolls: [String: ShopRoll] = [:]
    /// Rocko: stickers unusable — no effect may sticker a card.
    public var noStickers = false
    /// This deal is an AMBUSH. The engine is otherwise blind to it (an ambush
    /// is a flow-level shape), but a Base can now gate on it.
    public var isAmbush = false
    /// This deal is a BOSS. Last Resort seals itself during one.
    public var isBoss = false
    /// v7.18 THE KOWBOY's RED OR BLACK: every call is a colour call (`.red` /
    /// `.black`; Higher/Lower/Same are refused), a pile's death is never a
    /// loss (the game simply ENDS when the last pile dies — `evaluateEnd`
    /// reports it as the deal's completion), and a killing carrier's
    /// killCurse stickers do NOT convert (convertKillCurses is a no-op).
    /// The flow keeps Pillars/Bases/Same-Power out of the config and skips
    /// every durable write-back; the engine only owns the three rules above.
    public var redOrBlack = false
    /// v7.19 THE KOWBOY's STANDOFF: Higher/Lower only (Same is refused, no
    /// Same Shield exists), every pile death is attributed to the side whose
    /// call killed it (`run.standoffPlayerKills` / `standoffKowboyKills`),
    /// the game ENDS as a completion the moment a side reaches the kill
    /// limit (that side LOSES) or the piles/deck run out, and a killing
    /// carrier's killCurse stickers do NOT convert (same no-op as his other
    /// game). The flow alternates the turns and skips every durable write.
    public var standoff = false
    /// v7.19 THE KOWBOY's CALL THE SUIT: every call is an exact-SUIT call
    /// (`.spades` / `.hearts` / `.diamonds` / `.clubs`; Higher/Lower/Same and
    /// the colour calls are refused), a pile's death is never a loss (the
    /// game ENDS when the last pile dies — the same completion seam as Red or
    /// Black), and a killing carrier's killCurse stickers do NOT convert.
    /// The flow keeps Pillars/Bases/Same-Power out of the config and skips
    /// every durable write-back; the engine only owns the three rules above.
    public var callTheSuit = false
    /// v7.25 THE KOWBOY's TABLE GAMES on the deal board: BLACKJACK (hands as
    /// piles, HIT/STAY, continuous +1 per hand won) and INSIDE OR OUTSIDE
    /// (the gap on the outer piles, the draw on the middle one). Every
    /// Higher/Lower/Same/colour/suit call is refused; the table methods in
    /// KowboyTables.swift drive every draw; the game ends itself (never a
    /// climb death); no kill→curse conversion; no Odds Assist.
    public var blackjack = false
    public var insideOutside = false
    /// v7.26 BLUBBERY: the suits this deal plays. The player KNOWS the
    /// excluded suits sit out, so the player-visible census (the histogram
    /// and the Odds Assist) counts them as already played — never folded in
    /// as unknowns the way Pinky's secret card subset is. nil = every suit.
    public var inPlaySuits: [String]?
    public init(cols: [Int]? = nil, sameCharge: Bool = false, samePower: String? = nil,
                samePowerVariant: String? = nil, pillarRankVariants: [String: Int] = [:],
                shopRolls: [String: ShopRoll] = [:],
                noStickers: Bool = false, isAmbush: Bool = false, isBoss: Bool = false,
                redOrBlack: Bool = false, standoff: Bool = false, callTheSuit: Bool = false,
                blackjack: Bool = false, insideOutside: Bool = false, inPlaySuits: [String]? = nil) {
        self.inPlaySuits = inPlaySuits
        self.cols = cols; self.sameCharge = sameCharge
        self.samePower = samePower; self.samePowerVariant = samePowerVariant
        self.pillarRankVariants = pillarRankVariants
        self.shopRolls = shopRolls
        self.noStickers = noStickers
        self.isAmbush = isAmbush
        self.isBoss = isBoss
        self.redOrBlack = redOrBlack
        self.standoff = standoff
        self.callTheSuit = callTheSuit
        self.blackjack = blackjack
        self.insideOutside = insideOutside
    }
}

/// The structured outcome of one item's %-CHANCE roll (v6.57 probability
/// feedback). Emitted at the moment the roll is made — BEFORE the effect's
/// own events on a hit — so the UI can show the roll and then its verdict.
/// A roll that never happens (its precondition failed, e.g. Saboteur with no
/// Pillar/Base left to destroy) emits NOTHING: only real draws are reported.
public struct RollResult: Sendable, Equatable {
    /// The item's registry id ("saboteur", "secondWind", "linkPurge", …).
    public var id: String
    /// Its player-facing label (from the item def).
    public var label: String
    /// "sticker" | "pillar" | "samePower" — the telemetry class.
    public var klass: String
    /// The probability the roll was made against (0–1), read live from the def.
    public var chance: Double
    public var hit: Bool
    /// The pile the roll concerns, when pile-scoped.
    public var index: Int?
    /// The column the roll concerns, when column-scoped.
    public var col: Int?
    public init(id: String, label: String, klass: String, chance: Double, hit: Bool,
                index: Int? = nil, col: Int? = nil) {
        self.id = id; self.label = label; self.klass = klass
        self.chance = chance; self.hit = hit; self.index = index; self.col = col
    }
}

/// What the engine emits. The renderer subscribes; the engine never touches it.
public enum EngineEvent {
    case dealt
    case runStarted
    case resolved(index: Int, guess: Guess, current: LiveCard, drawn: LiveCard, correct: Bool)
    case guarded(index: Int, guess: Guess, current: LiveCard, drawn: LiveCard)
    /// v6.85 CONDITIONAL STICKERS: a failed bet — `from` was removed and
    /// `to` (nil when nothing could stick) took its place on the card.
    case stickerConverted(index: Int, cardId: Int, from: String, to: String?)
    case secondWind(index: Int, guess: Guess, current: LiveCard)
    case sameSaved(index: Int, guess: Guess, current: LiveCard, drawn: LiveCard, sameCharge: Bool)
    case sameBanked(index: Int, sameCharge: Bool)
    case pileKilled(index: Int)
    /// v7.19 THE STANDOFF: a pile died and the kill is ATTRIBUTED — emitted
    /// alongside `.pileKilled`, only in a standoff deal, so the UI can say
    /// WHOSE call did it (and mark the dead pile lastingly).
    case standoffKill(index: Int, by: Standoff.Side)
    /// v7.25 THE KOWBOY's TABLE GAMES: a card landed on a slot (deck → pile
    /// flight; `faceDown` for the blackjack hole card), the hole card turned,
    /// one hand settled (the UI's per-hand popup), the table cleared for the
    /// next hand, and the spent cards shuffled back into the deck.
    case tableDealt(index: Int, faceDown: Bool)
    case tableHoleRevealed(index: Int)
    case tableHandOver(result: TableResult, wins: Int, reason: String)
    case tableHandCleared
    case tableReshuffled(count: Int)
    case buried(index: Int, count: Int, source: String)
    case stickerCoins(index: Int, label: String, amount: Double)
    case pillarFired(col: Int, effect: String, label: String, amount: Double, moves: [(from: Int, to: Int)])
    case cardDuplicated(cardId: Int, index: Int)
    case tributeOffer(TributeOffer)
    case tributeResolved(index: Int, accepted: Bool)
    case actionOffer(PendingAction)
    case actionResolved(kind: String, index: Int, target: Int?, accepted: Bool)
    /// Donate's board-wide equalize (v6.86): the net pile→pile motion for
    /// the travel animation — presentation data only, identities hidden.
    case donateEqualized(index: Int, moves: [(from: Int, to: Int)])
    /// Trapdoor's drop (v6.86): `count` bottom cards slipped from the pile
    /// back into the deck at the carrier's landing.
    case trapdoorDropped(index: Int, count: Int)
    /// Final Cut (v6.88): the column's LAST pile fell — the killing card is
    /// purged from the campaign deck (the flow commits the durable write).
    case finalCutPurged(col: Int, cardId: Int)
    /// PAUPER'S DIAMOND (v6.98): the accepted flat-broke purge — the picked
    /// pile's top card leaves the campaign deck for good (the flow commits
    /// it on the event; the engine only reports — the Final Cut contract).
    case pauperPurged(index: Int, cardId: Int)
    case reviveOffer(col: Int, dead: [Int])
    case revived(col: Int, index: Int)
    case baseFired(BaseResult)
    case samePower(SamePowerResult)
    /// Second Wind rolled on a dying pile in its column and did NOT save it.
    case secondWindMiss(index: Int, col: Int)
    /// An item's %-chance roll was made — the structured HIT/MISS the UI
    /// renders as a roll indicator (v6.57). Emitted at roll time; on a hit the
    /// effect's own events follow.
    case rollResult(RollResult)
    /// Second Wind's save roll HIT in consent mode and the choice is parked
    /// (v6.56 sequencing): the killing card was drawn and is HELD OUT of the
    /// deck; the pile is untouched. The UI shows the drawn card and the dying
    /// moment FIRST, then asks save-or-die; `answerSecondWind` produces the
    /// `.secondWind` (accept) or `.pileKilled` + `.resolved` (decline) events.
    case secondWindOffer(index: Int, col: Int, guess: Guess, current: LiveCard, drawn: LiveCard, recycleCount: Int)
    /// Flypaper stuck a random sticker to the card that just landed.
    case pillarSticker(col: Int, pileIndex: Int, cardId: Int, typeId: String)
    /// A Tie-Safe STICKER turned a directional tie into a save (v6.50: it
    /// used to land silently — the one save in the game with no cue).
    case tieSafeSaved(index: Int)
    /// Wild Aces played an Ace LOW to make this guess correct (v6.50: the
    /// flip looked like a rules glitch without a cue).
    case wildAceFlipped(index: Int, col: Int)
    /// A landing-time curse fired (Shield Drain / Base Drain / Spoiler).
    /// `detail` is the ready-made float text.
    case curseFired(index: Int, curse: String, label: String, detail: String)
    /// MALFUNCTION: a correct guess against the cursed top killed the pile.
    case malfunction(index: Int, cardLabel: String)
    /// JAMMER: the column's pillar would have mattered on this landing but a
    /// jammer top is blocking it.
    case pillarBlocked(col: Int)
    /// PEELER tore every sticker off a touched card — the flow must remove
    /// the same stickers from the campaign identity.
    case cursePeeled(index: Int, cardId: Int, types: [String])
    /// SABOTEUR destroyed a column item — the flow must remove it from the
    /// campaign loadout (the engine already cleared its own copy).
    case sabotaged(col: Int, kind: String, itemId: String)
    case won(pillarPayout: PillarPayout)
    case lost
}

/// The three calls.
public enum Guess: String, Sendable, CaseIterable {
    case higher, lower, same
    /// v7.18 THE KOWBOY's Red or Black: the COLOR calls. Only a `redOrBlack`
    /// deal accepts them (and accepts nothing else) — see GameEngine.guess.
    case red, black
    /// v7.19 THE KOWBOY's Call the Suit: the four EXACT-SUIT calls. Only a
    /// `callTheSuit` deal accepts them (and accepts nothing else).
    case spades, hearts, diamonds, clubs

    /// The two colour calls, the two directional calls, and Same.
    public var isColorCall: Bool { self == .red || self == .black }
    /// The four suit calls — the `isColorCall` counterpart (v7.19).
    public var isSuitCall: Bool {
        self == .spades || self == .hearts || self == .diamonds || self == .clubs
    }
}

/// The itemized Pillar payout for the current board state.
public struct PillarPayout: Sendable, Equatable {
    public var bonus: Double
    public var lines: [PayoutLine]
}

/// What a Base activation did (for the UI + tests).
public struct BaseResult {
    public var col: Int
    public var effect: String
    public var label: String
    public var index: Int?
    public var hub: Int?
    public var cards: [LiveCard]?
    public var peekCount: Int?
    public var shuffled: Int?
    public var moves: Int?
    /// Ballast's board-wide walk (v6.88): pile→pile motion for the travel
    /// animation — presentation data only, identities stay hidden.
    public var movedCards: [(from: Int, to: Int)]?
    public var harvested: Int?
    public var buried: Int?
    public var refreshed: [Int]?
    public var piles: Int?
    public var destroyedPiles: [Int]?
    /// Diamond Boost (v6.78, column-wide): every ♦-topped pile that gained size.
    public var boostedPiles: [Int]?
    public var demolishedCol: Int?
    public var demolishedPillar: String?
    public var gained: Double?
    public var returnedCount: Int?
    public var sameCharge: Bool?
    public var stickerApplied: (pileIndex: Int, cardId: Int, typeId: String)?
    /// MASS REVIVE (v7.23): the piles that rose.
    public var revived: [Int]?
    public var valueApplied: [(cardId: Int, value: Int)]?
    public var suitApplied: [(cardId: Int, suit: String)]?
    public var sourceValue: Int?
    public var sourceSuit: String?
    /// Same Tell: the pile it read, and the next card's direction vs it.
    public var tellPile: Int?
    public var tellDirection: Guess?
    /// Club Oracle (v6.51): one tell per alive ♣-topped pile in the column —
    /// (pile, the next card's direction vs that pile's top). No random pick.
    public var tells: [(pile: Int, direction: Guess)]?
    /// Net coins this Base moved (for the UI float).
    public var coins: Double = 0
    /// EMPTY PURSE (v6.74): the purse size the activation counted with — the
    /// caller drains EXACTLY this from the campaign purse, so the spend can
    /// never disagree with the peek count.
    public var purseSpent: Int?
    /// SACRIFICE (v6.76): the purged top card's identity — the flow removes
    /// it from the campaign deck permanently (removeDeckCard).
    public var purgedCardId: Int?
    /// PURGE COUPON (v6.76): the store Purge price cut (and its floor) the
    /// flow applies via `CampaignState.addPurgeDiscount` — the engine never
    /// touches the campaign purse/pricing itself.
    public var purgePriceCut: Int?
    public var purgePriceFloor: Int?
    /// CLEANSE (v6.76): how many curses came off the column's top cards.
    public var cleansed: Int?
}

public struct SamePowerResult: Sendable, Equatable {
    public var power: String
    public var label: String
    public var hub: Int
    public var effect: String
    public var targets: [Int] = []
    public var amount: Int = 0
    /// Stickers this power put on BOARD cards, as (cardId, typeId). The
    /// engine only ever marks the live card; the campaign copy is written by
    /// the flow, exactly as a Base's `stickerApplied` is — without this the
    /// stickers vanished the moment the deal ended.
    public var stickersApplied: [(cardId: Int, typeId: String)] = []
    /// RANK FLOOD (v6.76): the permanent rank rewrites, as (cardId, value) —
    /// same durable-write contract as a Base's `valueApplied`: the flow
    /// writes them onto the campaign cards.
    public var rankApplied: [(cardId: Int, value: Int)] = []
    /// LONG ODDS (v6.99): the deal-deck card the hit removed — the popup
    /// names the power and SHOWS this card. nil on a miss (and for every
    /// other power). Deal-scoped: the campaign copy is untouched.
    public var purgedCardId: Int? = nil

    public static func == (a: SamePowerResult, b: SamePowerResult) -> Bool {
        a.power == b.power && a.label == b.label && a.hub == b.hub && a.effect == b.effect
            && a.targets == b.targets && a.amount == b.amount
            && a.stickersApplied.map(\.cardId) == b.stickersApplied.map(\.cardId)
            && a.stickersApplied.map(\.typeId) == b.stickersApplied.map(\.typeId)
            && a.rankApplied.map(\.cardId) == b.rankApplied.map(\.cardId)
            && a.rankApplied.map(\.value) == b.rankApplied.map(\.value)
            && a.purgedCardId == b.purgedCardId
    }
}
