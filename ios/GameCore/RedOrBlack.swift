import Foundation

/// THE KOWBOY's RED OR BLACK (v7.18) — the minigame's one shape, in GameCore
/// so the flow, the deal controller and the tests all read the same numbers.
///
/// Deals out like an ordinary deal from the player's CURRENT deck (every
/// owned card, no subset) onto `piles` piles; every call is RED or BLACK
/// (`Guess.red` / `.black` — swipe UP = Red, DOWN = Black); play runs
/// until every pile is dead (or the deck empties first). PAYOUT: the card
/// count of the LARGEST pile — dead piles keep their cards, so the whole game
/// counts (`GameEngine.largestPileCount()`).
///
/// NOT in his game: Pillars, Bases, the Same Shield and the Same-Power (the
/// loadout below is bare and the config seeds no charge — Same can't even be
/// called), the kill→curse conversion (the engine's `redOrBlack` flag), and
/// every durable deck write the flow performs for a real deal (Compound /
/// Snowball tallies, Quick Bury peels, Peeler strips, the shield write-back —
/// the flow skips them all for a redOrBlack plan). Stickers otherwise fire as
/// they would in any deal.
public enum RedOrBlack {

    /// The pile count (items.js `mystery.redOrBlack.piles`).
    public static func piles(_ data: GameData = .shared) -> Int {
        max(1, data.items.mystery.redOrBlackPiles)
    }

    /// The board layout: one pile per column up to three columns, then the
    /// ordinary balanced split — the same solver every deal uses.
    public static func layout(_ data: GameData = .shared) -> BoardLayout {
        CampaignLayout.layoutForPiles(piles(data))
    }

    /// The bare loadout: no Pillar and no Base in any column.
    public static func emptyLoadout(_ layout: BoardLayout) -> [String?] {
        Array(repeating: nil, count: layout.cols.count)
    }

    /// The engine config for his game: the layout's columns, NO Same charge,
    /// NO Same-Power, the deck's sticker rule, and the redOrBlack flag that
    /// switches the engine's call set / ending / curse rule.
    public static func runConfig(cols: [Int], noStickers: Bool) -> RunConfig {
        RunConfig(cols: cols, sameCharge: false, samePower: nil, samePowerVariant: nil,
                  pillarRankVariants: [:], shopRolls: [:],
                  noStickers: noStickers, isAmbush: false, isBoss: false, redOrBlack: true)
    }

    /// The payout for a finished board — v7.32: the SECOND biggest pile's
    /// card count (was the biggest): one tall stack no longer carries the
    /// game; two have to hold. Fewer than two piles pay nothing.
    public static func payout(pileCardCounts: [Int]) -> Int {
        let sorted = pileCardCounts.sorted(by: >)
        return sorted.count >= 2 ? sorted[1] : 0
    }
}
