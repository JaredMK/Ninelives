import Foundation

/// One keyword of the item-text vocabulary (items.js `keywords`): the id the
/// markup names, the term the player reads, and the definition the tap popup
/// shows.
public struct KeywordDef: Sendable, Equatable {
    public let id: String
    public let term: String
    public let definition: String
    public init(id: String, term: String, definition: String) {
        self.id = id; self.term = term; self.definition = definition
    }
}

/// KEYWORDS (v7.16) — item descriptions compress their recurring concepts
/// into short bolded, coloured terms with a tap/hover definition. The
/// MARKUP lives in items.js: `[[id]]` renders the keyword's term, and
/// `[[id|display]]` renders `display` (an inflection — "buries", "cursed")
/// while still pointing at `id`. Everything else in a description is plain
/// prose. `plain(_:)` is what a surface that cannot render rich text shows
/// (the feed, telemetry, the plain `ItemDef.description`); the UI's
/// KeywordText builds the coloured runs from `parse(_:)`.
public enum Keywords {
    /// The vocabulary as loaded from items.js (`ItemData.decode` installs
    /// it before the item defs are built, so `plain` can resolve `[[id]]`).
    public private(set) static var vocabulary: [KeywordDef] = []
    private static var byId: [String: KeywordDef] = [:]

    public static func install(_ defs: [KeywordDef]) {
        vocabulary = defs
        byId = Dictionary(uniqueKeysWithValues: defs.map { ($0.id, $0) })
    }

    public static func entry(_ id: String) -> KeywordDef? { byId[id] }

    /// A description, split into prose and keyword runs.
    public enum Segment: Equatable {
        case text(String)
        case keyword(id: String, display: String)
    }

    /// `[[id]]` / `[[id|display]]` → segments. Malformed or unknown markup
    /// falls through as plain text (the validator flags it at load, so a
    /// shipped registry never has any).
    public static func parse(_ markup: String) -> [Segment] {
        var out: [Segment] = []
        var text = ""
        var rest = Substring(markup)
        while let open = rest.range(of: "[[") {
            text += rest[rest.startIndex..<open.lowerBound]
            let afterOpen = rest[open.upperBound...]
            guard let close = afterOpen.range(of: "]]") else {
                text += rest[open.lowerBound...]
                rest = ""
                break
            }
            let inner = afterOpen[afterOpen.startIndex..<close.lowerBound]
            let parts = inner.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)
            let id = String(parts[0])
            let display = parts.count > 1 ? String(parts[1]) : (byId[id]?.term ?? id)
            if !text.isEmpty { out.append(.text(text)); text = "" }
            out.append(.keyword(id: id, display: display))
            rest = afterOpen[close.upperBound...]
        }
        text += rest
        if !text.isEmpty { out.append(.text(text)) }
        return out
    }

    /// The markup rendered as plain prose — each keyword by its display text.
    public static func plain(_ markup: String) -> String {
        guard markup.contains("[[") else { return markup }
        return parse(markup).map {
            switch $0 {
            case .text(let t): return t
            case .keyword(_, let display): return display
            }
        }.joined()
    }

    /// Every keyword id the markup names, in order (duplicates kept).
    public static func ids(in markup: String) -> [String] {
        parse(markup).compactMap {
            if case .keyword(let id, _) = $0 { return id }
            return nil
        }
    }

    /// A curse description without its leading "Cursed. " — the overlays
    /// print the curse's name themselves. Works on markup and plain text.
    public static func stripCursedPrefix(_ text: String) -> String {
        for prefix in ["[[curse|Cursed]]. ", "Cursed. "] where text.hasPrefix(prefix) {
            return String(text.dropFirst(prefix.count))
        }
        return text
    }
}
