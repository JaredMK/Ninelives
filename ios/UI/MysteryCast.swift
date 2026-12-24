import UIKit
import GameCore

/// WHO delivers a "?" node's news. The Old Joker deals; these two just hand
/// things over — THE BEHEADED QUEEN gives away everything good (she was
/// purged from a deck once, lost her head, and has nothing left to lose),
/// and JUST A TWO delivers everything bad (a two gets stepped on its whole
/// life, and it has decided that is everyone else's fault).
///
/// Kept beside OldJokerCopy for the same reason it is: voice lives apart
/// from logic, so the writing can be edited without touching a rule.
enum MysteryCast {

    struct Presenter {
        let name: String
        let art: UIImage
        let line: String
    }

    /// The presenter for a mystery outcome. (The Old Joker's own chained
    /// reveals bypass this — he stays the voice inside his frame.)
    ///
    /// The Windfall is the one boon the TWO hands over: more cards is deck
    /// bloat, and deck bloat is exactly the kind of thing a two would wish
    /// on you. (A Joker stays the Queen's — that card is strictly a gift.)
    static func presenter(for outcome: MysteryOutcome) -> Presenter? {
        // THE KOWBOY (v7.18) delivers exactly one thing: his game.
        if MysteryConfig.kowboyKeys.contains(outcome.key) {
            return Presenter(name: kowboyName, art: ItemArt.kowboy(scale: 4), line: kowboyLine)
        }
        return outcome.good && outcome.key != "cards"
            ? Presenter(name: "The Beheaded Queen",
                        art: ItemArt.beheadedQueen(scale: 4),
                        line: queenLine(outcome.key))
            : Presenter(name: "Just a Two",
                        art: ItemArt.justATwo(scale: 4),
                        line: twoLine(outcome.key))
    }

    /// Her house style: gentle, past-tense, generous. She never explains the
    /// mechanics (the outcome panel does that) and she never mourns out loud
    /// — the missing head does the talking.
    private static func queenLine(_ key: String) -> String {
        switch key {
        case "coinBonus":
            return "Take them. I stopped counting what I was owed a long time ago."
        case "joker":
            return "He never took sides when it mattered. Maybe he'll take yours."
        case "stickerPack":
            return "A little shine. It never saved me. May it fit you better."
        case "freeRemoval":
            return "Let one go. Kinder when it's your own choice. I would know."
        case "stickerStrip":
            return "Peel it off. Whatever they stuck to you, you don't have to keep."
        case "store":
            return "The shopkeep still owes me a kindness. Go in. I told them you'd come."
        case "priceOne":
            return "I told the shopkeep what a crown is worth. Everything's a coin until they restock."
        case "freeRefresh":
            return "Make them set the shelf again. Tell them the Queen is paying."
        case "freeRedeal":
            return "Take the hand back once, on me."
        case "shieldCharge":
            return "A shield. I'd have kept mine up, if I'd known which day to."
        case "coinDouble":
            return "Whatever you've saved, I'll match it. It was all going spare anyway."
        case "giftCard":
            return "I dressed this one myself. Give it a better life than mine."
        default:
            return "What's mine is yours. I can't hold onto anything anymore."
        }
    }

    /// Its house style: short, bitter, second person. It is never sorry.
    private static func twoLine(_ key: String) -> String {
        switch key {
        case "coinLoss":
            return "Everyone takes from a two. Today a two takes from you."
        case "cards":
            return "More cards. Congratulations. A fat deck never saved anyone."
        case "cursedSticker":
            return "You get stepped on your whole life, you start leaving marks."
        case "ambush":
            return "Nobody ever backs down from a two. Let's see how you do surrounded."
        case "stickerTheft":
            return "Shiny little things. You didn't earn them either."
        case "itemTheft":
            return "You'll do without. Twos always do."
        case "priceDouble":
            return "I had a word with the shop. For once the prices aren't my problem."
        case "shieldDrain":
            return "A shield. Must be nice. Was nice."
        case "mammaLie":
            return "You believed that? A two doesn't know anybody."
        case "twoGame":
            return "One card. One call. Twos always know."
        default:
            return "Don't look at me like that. The world started it."
        }
    }

    /// Its reaction to the call, win or lose — the Two's Game aftermath's
    /// spoken line (v6.65). The generic `twoLine` can't know how the call
    /// went, so the game flow asks here directly.
    static func twoGameResultLine(won: Bool) -> String {
        won ? "Hmm. Right." : "Ha! Wrong"
    }

    // MARK: - The Kowboy (v7.18)

    /// THE KOWBOY: a King who never grew out of playing cowboy — a fun-loving
    /// young adult in a hat two sizes too big. His house style: loud,
    /// delighted, "partner" in every other breath, cowboy words used slightly
    /// wrong, and never a hint of menace. He wants you to have a good time
    /// and he's having one regardless.
    static let kowboyName = "Kowboy"

    /// His header line on the reveal panels.
    static let kowboyLine = "Yeehaw! Step right up, partner — red or black, and the tallest stack wins!"

    /// His pitch, in person — the conversation card's spoken line.
    static let kowboyPitch = "Well HOWDY, partner! Fancy a game? Red or black — that's the whole rodeo. "
        + "Three piles, your very own deck, and your SECOND-tallest stack pays out in coin. Saddle up?"

    /// The terms under the pitch (the conversation card's offer text).
    static func kowboyTerms(piles: Int) -> String {
        "\(piles) piles dealt from your deck. Call RED or BLACK on every card until every pile is dead. "
        + "He pays 1 coin per card in your second-biggest pile."
    }

    /// His reaction to how the game went — sized to the stack.
    static func kowboyResultLine(largest: Int) -> String {
        switch largest {
        case ..<3:  return "Aw, shucks. Short stack, big heart! Come find me again, partner."
        case 3..<6: return "Whoo-ee! That's honest ridin', partner. Stack's got some height to it!"
        case 6..<10: return "YEE-HAW! Look at that tower! You're a natural, partner!"
        default:    return "WELL I'LL BE! Tallest stack I ever did see! Somebody get this partner a hat!"
        }
    }

    // MARK: - The Standoff (v7.19; the v7.22 win sequence + copy)

    /// His pitch for the duel, in person — the conversation card's line.
    static let kowboyStandoffPitch = "Well HOWDY, partner! Ever have a good old-fashioned standoff? "
        + "First to shoot five piles full of holes loses. Saddle up"

    /// The terms under the pitch (the conversation card's offer text).
    static func kowboyStandoffTerms(piles: Int, killLimit: Int) -> String {
        "Take turns calling \(piles) piles. First to kill \(killLimit) piles loses."
    }

    /// His bark when he makes his call — floated over the pile he picked.
    /// v7.22: Same is a legal call in the duel.
    static func kowboyCallBark(_ call: Guess) -> String {
        switch call {
        case .higher: return "HIGHER!"
        case .lower:  return "LOWER!"
        default:      return "SAME!"
        }
    }

    /// WIN SEQUENCE (v7.22), in order — the yelp, the tally, then the picks,
    /// then the summary card. The prize is the MARGIN: Z = his kills − yours.
    static let kowboyStandoffWinYelp = "YEE-HAW! I shot my own piles clean out from under me! "
        + "Fair's fair. Pick which to purge"
    static func kowboyStandoffTally(kowboyKills x: Int, playerKills y: Int, purges z: Int) -> String {
        "He gunned down \(x) piles to your \(y). Pick \(z) card\(z == 1 ? "" : "s") to purge"
    }

    /// His reaction to the duel's end — delighted either way, never menacing.
    static func kowboyStandoffResultLine(won: Bool, playerKills: Int, kowboyKills: Int) -> String {
        if won, kowboyKills <= playerKills {
            return "Well I'll be — dead even, partner! Nobody's buyin' today. Come back and we'll go again!"
        }
        if won { return "Fair's fair, partner — spend 'em well. Come back and we'll go again!" }
        return "HAW! Five piles full of holes, partner — table's mine this time! Come back and we'll go again!"
    }

    // MARK: - Call the Suit (v7.19)

    /// His pitch for the suit game, in person — the conversation card's line.
    static let kowboySuitPitch = "Well HOWDY, partner! Reckon you can CALL THE SUIT? "
        + "Not just the colour — the whole dang suit, every single card. "
        + "Tall order, tall stacks, and the tallest one pays DOUBLE. Saddle up?"

    /// The terms under the pitch — they TEACH the swipe mapping (the rail
    /// slabs carry it too).
    static func kowboySuitTerms(piles: Int, payoutMult: Int) -> String {
        "\(piles) piles dealt from your deck. Name the EXACT suit of every card until every pile is dead — "
        + "swipe ▲ for ♥, ▼ for ♦, ◀ for ♠, ▶ for ♣, or just tap the slab. "
        + "He pays \(payoutMult) coins per card in your biggest pile."
    }

    /// His reaction to the payout — sized to the haul, delighted regardless.
    static func kowboySuitResultLine(payout: Int) -> String {
        switch payout {
        case ..<4:  return "Aw, shucks. Suit-callin' is hard ridin', partner — come find me again!"
        case 4..<12: return "Whoo-ee! You called them suits true, partner. That's honest coin!"
        case 12..<24: return "YEE-HAW! Readin' suits like a trail map! You're a natural, partner!"
        default:    return "WELL I'LL BE! Every suit tipped its hat to ya! Somebody get this partner a badge!"
        }
    }

    // MARK: - Blackjack (v7.23; v7.25 short pitch, the "?" carries the rules)

    static let kowboyBlackjackPitch = "Howdy, partner! Blackjack — beat my hand, win a coin, "
        + "keep goin' till you don't. Saddle up?"
    static let kowboyBlackjackTerms = "Your deck is the shoe. +1 coin per hand you win; the first hand you lose ends it."
    /// The "?" chip's rules (the deal-screen help panel).
    static let blackjackRules = "Closest to 21 wins the hand; over 21 busts.\n"
        + "Aces (and ★ Jokers) count 11, or 1 to dodge a bust. J, Q, K count 10.\n"
        + "HIT takes a card; STAY turns his hole card — he hits under 17.\n"
        + "A tie is a push: nothing changes, the next hand deals.\n"
        + "+1 coin per hand won. The first hand you lose ends the game.\n"
        + "Cards come from your deck and go back in when it runs dry. Nothing in your deck changes."
    static func kowboyBlackjackResultLine(wins: Int, bust: Bool) -> String {
        if wins == 0 {
            return bust ? "Whoa — one card too many, partner! Busted on the first hand. Come back and we'll go again!"
                        : "House takes the first one, partner! Them's the breaks."
        }
        if wins < 3 { return "\(wins) hand\(wins == 1 ? "" : "s") off the house — not bad ridin', partner!" }
        return "YEE-HAW! \(wins) hands off the house! You near broke the bank, partner!"
    }

    // MARK: - Inside or Outside (v7.23; v7.25 on the deal board)

    static let kowboyInOutPitch = "Howdy, partner! Two cards, a gap between 'em — "
        + "call the next one INSIDE or OUTSIDE. Right calls pay till you miss. Saddle up?"
    static func kowboyInOutTerms(payout: Int) -> String {
        "+\(payout) coin\(payout == 1 ? "" : "s") per right call; a miss ends the chain. Ties count inside."
    }
    /// The "?" chip's rules.
    static let insideOutsideRules = "Two cards set the gap; the next card lands between them.\n"
        + "Call INSIDE if it will fall between the two ranks, OUTSIDE if not.\n"
        + "TIES COUNT AS INSIDE — a card matching either end is in.\n"
        + "A ★ Joker or ∅ has no rank: drawn, it is always outside; as a gap card it opens the top end.\n"
        + "+1 coin per right call; a wrong call ends the chain, and so does the deck running out.\n"
        + "Nothing in your deck changes."
    static func kowboyInOutResultLine(earned: Int) -> String {
        if earned <= 0 { return "Aw, shucks — the gap gaped, partner. Come find me again!" }
        if earned < 4 { return "Nice ridin', partner — \(earned) honest coin\(earned == 1 ? "" : "s") for the gap-callin'!" }
        return "YEE-HAW! \(earned) coins on the chain! You call a gap like nobody's business!"
    }
}
