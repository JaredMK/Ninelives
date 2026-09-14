import XCTest
@testable import GameCore

/// v7.20 — the LANDING-RESOLUTION ORDER, pinned (batch items 1–2):
///
/// 1. RECHARGE SHIELD charges the Same Shield only AFTER its card has landed
///    and the landing has resolved:
///    • shield NOT charged + the card lands wrong → the pile DIES (the sticker
///      doesn't retroactively save it; it converts under the kill→curse rule);
///    • shield charged + the card lands wrong → the shield DRAINS to save the
///    pile, the card lands as the new top, and THEN the sticker recharges it.
///
/// 2. LONG ODDS × JOKER: see V711BatchTests.testEdgeAJokerBeneathIsCut —
///    the purge path no longer exempts Jokers.
final class V720BatchTests: XCTestCase {

    /// Case 1: shield NOT charged before the landing + a wrong landing → the
    /// pile dies. The Recharge Shield sticker never banks a charge that could
    /// retroactively save it — landing stickers are correct/saved-only, and a
    /// fatal landing resolves through applyPileDeath (where the killCurse
    /// sticker converts instead).
    func testRechargeShieldDoesNotRetroactivelySave() {
        let e = IV.engine(tops: [IV.spec(1, 9), IV.spec(2, 6), IV.spec(3, 5)],
                          deckOrder: [IV.spec(50, 10, "♥", ["rechargeSameShield"]), IV.spec(51, 2)],
                          sameCharge: false)
        var converted = false
        e.on { ev in
            if case .stickerConverted(_, _, let from, _) = ev, from == "rechargeSameShield" { converted = true }
        }
        e.guess(0, .lower)   // 10♥ onto 9♠ calling lower: WRONG
        XCTAssertFalse(e.board.isActive(0), "no shield banked → the pile dies")
        XCTAssertFalse(e.sameCharge, "the sticker never banks retroactively")
        XCTAssertTrue(converted, "the killCurse sticker converts under the kill→curse rule")
    }

    /// Case 2: shield charged before the landing + a wrong landing → the
    /// shield DRAINS to save the pile (the card lands as the new top), and
    /// THEN the sticker recharges it — the landing ends with the shield
    /// charged again.
    func testRechargeShieldRechargesAfterTheDrain() {
        let e = IV.engine(tops: [IV.spec(1, 9), IV.spec(2, 6), IV.spec(3, 5)],
                          deckOrder: [IV.spec(50, 10, "♥", ["rechargeSameShield"]), IV.spec(51, 2)],
                          sameCharge: true)
        var sawSaved = false
        var sawRebank = false
        e.on { ev in
            switch ev {
            case .sameSaved:
                sawSaved = true
            case .sameBanked(_, let charged) where charged:
                sawRebank = true
            default: break
            }
        }
        e.guess(0, .lower)   // 10♥ onto 9♠ calling lower: WRONG — shield saves
        XCTAssertTrue(sawSaved, "the charged shield drained to save the pile")
        XCTAssertTrue(e.board.isActive(0), "the pile survives")
        XCTAssertEqual(e.board.top(0)?.id, 50, "the landed card is the new top")
        XCTAssertTrue(sawRebank, "the recharge fired as part of the saved landing")
        XCTAssertTrue(e.sameCharge, "…and re-banked the shield it just drained")
    }
}
