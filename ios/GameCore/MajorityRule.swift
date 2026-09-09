import Foundation

/// MAJORITY RULE (v7.13 redesign) — the pure rule, shared by the engine (the
/// landing save), the campaign (store / plaque readouts) and the tests.
///
/// A suit ENTIRELY missing from the full deck hands its same-colour partner
/// the save in the pillar's column: ♥ missing → ♦ safe, ♦ → ♥, ♣ → ♠, ♠ → ♣.
/// Read LIVE against the full deck's PRINTED suits (jokers/blanks are
/// suitless; a Wild Suit card counts as its printed suit — the composition
/// rule everywhere). Both colours short a suit → both partners safe. A
/// partner that is itself missing has nothing to protect → not in the set.
/// The v6.76 shop-rolled {suit} and the 50% majority threshold are retired.
public enum MajorityRule {
    /// Same-colour pairs, both ways.
    public static let partners: [String: String] = ["♥": "♦", "♦": "♥", "♣": "♠", "♠": "♣"]
    /// Stable display order.
    public static let order = ["♥", "♦", "♣", "♠"]

    public static func partner(of suit: String) -> String? { partners[suit] }

    /// The suits safe under the rule for these printed-suit counts, in
    /// `order`. Empty when no suit is missing — or when every missing suit's
    /// partner is missing too.
    public static func safeSuits(counts: [String: Int]) -> [String] {
        order.filter { s in
            guard let p = partner(of: s) else { return false }
            return (counts[p] ?? 0) == 0 && (counts[s] ?? 0) > 0
        }
    }

    /// The live one-liner the plaque's help and the store detail append
    /// (house style: a parenthetical after the description) — what is
    /// missing and what that protects, or why nothing is.
    public static func readout(counts: [String: Int]) -> String {
        let missing = order.filter { (counts[$0] ?? 0) == 0 }
        guard !missing.isEmpty else { return "(no suit missing from your full deck — nothing safe here yet)" }
        var parts: [String] = []
        var named = Set<String>()
        for s in missing {
            guard let p = partner(of: s), !named.contains(s) else { continue }
            if missing.contains(p) {
                parts.append("\(s) and \(p) both missing → nothing to protect")
                named.insert(s); named.insert(p)
            } else {
                parts.append("no \(s) → \(p) safe")
                named.insert(s)
            }
        }
        return "(" + parts.joined(separator: " · ") + ")"
    }
}
