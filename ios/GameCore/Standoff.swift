import Foundation

/// THE KOWBOY's STANDOFF (v7.19) — his second minigame's one shape, in
/// GameCore so the flow, the deal controller and the tests all read the same
/// numbers. RedOrBlack's sibling: same bare loadout, same no-conversion rule,
/// same "not a real deal" contract with the flow.
///
/// THE GAME: `piles` piles dealt from the player's CURRENT deck (every owned
/// card, no subset). HIGHER/LOWER calls — v7.22: SAME is legal too (a
/// correct tie simply lands; the duel still has no Same Shield to bank and
/// no power to fire, so a tie only survives when actually called). Turns
/// ALTERNATE: the player calls a pile, then the Kowboy calls one
/// (`GameEngine.standoffKowboyChoice` picks his move: the best-survival pile
/// at `aiBestPile` odds, the correct-odds call at `aiCorrectCall` odds —
/// rogue otherwise, over all three calls). Every pile death is attributed
/// to whichever side made the killing call
/// (`RunState.standoffPlayerKills` / `standoffKowboyKills`).
///
/// THE END: the FIRST SIDE TO KILL `killLimit` PILES LOSES, the moment the
/// counter lands. If the piles or the deck run out before that, the side with
/// FEWER kills wins; a tie goes to the player (he's the guest — the house
/// loses ties). Either way the engine reports the end through the `.won`
/// seam — a completion, never a climb death — and `run.result` carries
/// "win"/"loss" from the PLAYER's side for the flow's result card.
///
/// THE PRIZE: a player win pays the MARGIN in free purges (v7.22: Z = his
/// kills − yours, `prizeMargin`), resolved by the flow through the existing
/// purge picker. No coins, no stats, no score, and no durable deck write —
/// the flow skips them all for a standoff plan, exactly as it does for Red
/// or Black.
public enum Standoff {

    /// WHOSE call killed a pile (the kill-attribution axis).
    public enum Side: String, Sendable {
        case player, kowboy
    }

    /// The pile count (items.js `mystery.standoff.piles`).
    public static func piles(_ data: GameData = .shared) -> Int {
        max(1, data.items.mystery.standoff.piles)
    }

    /// The kill count that LOSES the game for the side that reaches it.
    public static func killLimit(_ data: GameData = .shared) -> Int {
        max(1, data.items.mystery.standoff.killLimit)
    }

    /// THE PRIZE (v7.22 — the margin rule): a player win pays Z = his kills −
    /// your kills free purges (up to the kill limit), resolved by the flow
    /// through the existing purge picker. In GameCore so the flow and the
    /// tests read the same number.
    public static func prizeMargin(kowboyKills x: Int, playerKills y: Int) -> Int {
        max(0, x - y)
    }

    /// His AI: the odds he picks a BEST-survival pile…
    public static func aiBestPile(_ data: GameData = .shared) -> Double {
        data.items.mystery.standoff.aiBestPile
    }

    /// …and the odds he makes the correct-odds call on the pile he picked.
    public static func aiCorrectCall(_ data: GameData = .shared) -> Double {
        data.items.mystery.standoff.aiCorrectCall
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
    /// NO Same-Power, the deck's sticker rule, and the standoff flag that
    /// switches the engine's call set (higher/lower only), kill attribution
    /// and ending (killLimit / last pile / empty deck all complete the game).
    public static func runConfig(cols: [Int], noStickers: Bool) -> RunConfig {
        RunConfig(cols: cols, sameCharge: false, samePower: nil, samePowerVariant: nil,
                  pillarRankVariants: [:], shopRolls: [:],
                  noStickers: noStickers, isAmbush: false, isBoss: false, standoff: true)
    }

    /// WHO WON, from the final tallies. The kill limit decides first (the
    /// side that reached it lost); otherwise fewer kills wins and a tie goes
    /// to the player (the all-piles-dead / deck-exhausted ruling).
    public static func playerWon(playerKills: Int, kowboyKills: Int, limit: Int) -> Bool {
        let cap = max(1, limit)
        if playerKills >= cap { return false }   // the player killed his way out
        if kowboyKills >= cap { return true }    // the Kowboy shot himself out
        return playerKills <= kowboyKills        // attrition: fewer wins, ties to the player
    }
}
