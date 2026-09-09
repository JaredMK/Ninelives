import Foundation

/// v7.12 — ONE path for every message the ENGINE raises during a deal: the
/// event feed's landing bursts, a MALFUNCTION, a Same-Power naming its
/// result. A notice queues behind whatever is showing, holds for a finite
/// time scaled to its length, and a tap anywhere ends it early. Nothing
/// engine-driven may sit on screen waiting for a touch.
///
/// Touch-driven HELP (a hold or tap on a pile, pillar, chip, button) is NOT
/// a notice: it lives and dies with the touch, on the scene's help panel.
/// The bug this replaces: Long Odds (and MALFUNCTION) drew their popups on
/// that help panel, which only hides on a touch — so they sat over the
/// histogram until the player happened to tap.
public struct DealNotice: Equatable {
    /// The headline (a power's name, "MALFUNCTION"); nil for a plain feed burst.
    public var title: String?
    /// Body lines, already one-per-line (the scene wraps long ones).
    public var lines: [String]
    /// A card to picture beside the text (Long Odds shows the purged card).
    public var card: CardSpec?

    public init(title: String? = nil, lines: [String], card: CardSpec? = nil) {
        self.title = title
        self.lines = lines
        self.card = card
    }

    /// The feed's cap (v7.01): four lines, the last folding the overflow.
    public static let feedMaxLines = 4

    /// A landing burst from the event feed, capped to `feedMaxLines`.
    public static func feed(_ lines: [String]) -> DealNotice {
        var body = lines
        if body.count > feedMaxLines {
            let extra = body.count - (feedMaxLines - 1)
            body = Array(body.prefix(feedMaxLines - 1)) + ["+\(extra) more…"]
        }
        return DealNotice(lines: body)
    }

    /// Seconds on screen before the auto-dismiss — the feed's v7.01 curve
    /// (1.3s + 0.4s a line), the title counting as a line. Always finite and
    /// bounded: a notice can never outstay `maxHold`.
    public static let maxHold: TimeInterval = 4.0
    public var hold: TimeInterval {
        let rows = lines.count + (title == nil ? 0 : 1)
        return min(DealNotice.maxHold, 1.3 + 0.4 * Double(rows))
    }
}

/// The scene's notice line: at most one showing, the rest waiting in order.
public struct NoticeQueue: Equatable {
    public private(set) var showing: DealNotice? = nil
    public private(set) var pending: [DealNotice] = []

    public init() {}

    /// Queue a notice. Returns the notice to put on screen NOW — nil when one
    /// is already showing (the new one follows it).
    @discardableResult
    public mutating func enqueue(_ n: DealNotice) -> DealNotice? {
        if showing == nil { showing = n; return n }
        pending.append(n)
        return nil
    }

    /// The showing notice ended — its hold ran out, or a tap cut it short.
    /// Returns the next notice to show, nil when the line is empty.
    @discardableResult
    public mutating func finish() -> DealNotice? {
        showing = pending.isEmpty ? nil : pending.removeFirst()
        return showing
    }

    /// Drop everything (a redeal / the deal ending).
    public mutating func clear() { showing = nil; pending.removeAll() }
}
