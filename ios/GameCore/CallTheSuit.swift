import Foundation

/// THE KOWBOY's CALL THE SUIT (v7.19) — his third minigame's one shape, in
/// GameCore so the flow, the deal controller and the tests all read the same
/// numbers. RedOrBlack's twin on the SUIT axis: same bare loadout, same
/// no-conversion rule, same "not a real deal" contract with the flow.
///
/// Deals out like an ordinary deal from the player's CURRENT deck (every
/// owned card, no subset) onto `piles` piles; every call names the EXACT SUIT
/// of the next card (`Guess.spades` / `.hearts` / `.diamonds` / `.clubs` —
/// swipe UP = ♥, DOWN = ♦, LEFT = ♠, RIGHT = ♣); play runs until every pile
/// is dead (or the deck empties first). PAYOUT: `payoutMult` × the card count
/// of the LARGEST pile — dead piles keep their cards, so the whole game
/// counts (`GameEngine.largestPileCount()`). An exact-suit call is ~half a
/// colour call's survival, hence the extra pile and the multiplier over Red
/// or Black's flat rate.
///
/// NOT in his game: Pillars, Bases, the Same Shield and the Same-Power (the
/// loadout below is bare and the config seeds no charge), the kill→curse
/// conversion (the engine's `callTheSuit` flag), and every durable deck write
/// the flow performs for a real deal. Stickers otherwise fire as they would
/// in any deal. Unlike Red or Black the cards keep the player's Colorful
/// Cards scheme — this game is about suit IDENTITY, not colour.
public enum CallTheSuit {

    /// The pile count (items.js `mystery.callTheSuit.piles`).
    public static func piles(_ data: GameData = .shared) -> Int {
        max(1, data.items.mystery.callTheSuit.piles)
    }

    /// The payout multiplier (items.js `mystery.callTheSuit.payoutMult`).
    public static func payoutMult(_ data: GameData = .shared) -> Int {
        max(1, data.items.mystery.callTheSuit.payoutMult)
    }

    /// The board layout: the ordinary balanced split every deal uses.
    public static func layout(_ data: GameData = .shared) -> BoardLayout {
        CampaignLayout.layoutForPiles(piles(data))
    }

    /// The bare loadout: no Pillar and no Base in any column.
    public static func emptyLoadout(_ layout: BoardLayout) -> [String?] {
        Array(repeating: nil, count: layout.cols.count)
    }

    /// The engine config for his game: the layout's columns, NO Same charge,
    /// NO Same-Power, the deck's sticker rule, and the callTheSuit flag that
    /// switches the engine's call set / ending / curse rule.
    public static func runConfig(cols: [Int], noStickers: Bool) -> RunConfig {
        RunConfig(cols: cols, sameCharge: false, samePower: nil, samePowerVariant: nil,
                  pillarRankVariants: [:], shopRolls: [:],
                  noStickers: noStickers, isAmbush: false, isBoss: false, callTheSuit: true)
    }

    /// The payout for a finished board: `payoutMult` × the largest pile's
    /// card count.
    public static func payout(pileCardCounts: [Int], _ data: GameData = .shared) -> Int {
        payoutMult(data) * (pileCardCounts.max() ?? 0)
    }
}
