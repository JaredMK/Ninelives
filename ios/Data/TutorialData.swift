import Foundation

/// One coach-bubble step.
public struct TutorialStep: Sendable, Equatable {
    public let text: String
    /// Button label; nil = the group's default.
    public let button: String?
    /// WHICH on-screen element the bubble points at; nil = centered, arrow-less.
    public let anchor: String?
    /// HOW the step dismisses: "next" (button, the default), or a player
    /// action — "tapPile" / "higher" / "guess" / "swipe".
    public let advance: String
    /// Hold the bubble back until this many further guesses resolve.
    public let wait: Int
    /// With `wait`: the first WRONG guess also releases the bubble.
    public let orWrong: Bool

    public init(text: String, button: String?, anchor: String?,
                advance: String = "next", wait: Int = 0, orWrong: Bool = false) {
        self.text = text; self.button = button; self.anchor = anchor
        self.advance = advance; self.wait = wait; self.orWrong = orWrong
    }

    public static let advanceKeys = ["next", "tapPile", "higher", "guess", "swipe"]
}

/// The Swift twin of `TutorialData` — loads + VALIDATES tutorial.json.
///
/// Validation is deliberately SOFTER than items/difficulty (matching the web):
/// a missing FILE still throws (the loader broke), but a malformed group/step
/// only records a problem — the game must never brick on a copy typo, so the
/// tour bows out gracefully at runtime instead. `problems` carries what would
/// have been `console.error` lines.
public struct TutorialData: Sendable {
    /// The writer-owned groups and their EXACT step counts. The tour's
    /// choreography lives in code — tutorial.js may reword a bubble, never add
    /// or remove one without moving this pin. (v6.74: the "more guesses"
    /// filler retired — 12; v7.01: the pile-count step and the closing Go
    /// step retired — 10, the tour now ends on the swipe step's own advance.)
    public static let stepCounts: [(key: String, count: Int)] = [("deal", 10), ("zenEnd", 1)]
    /// The Zen-first tour carries no live placeholders: any {token} is an error.
    public static let placeholders: [String] = []

    public let groups: [String: [TutorialStep]]
    /// The map's bottom scroll-past lines (tutorial.js `mapHints`) — flavor
    /// and tips mixed, one shown per climb.
    public let mapHints: [String]
    public let problems: [String]
    /// v7.33 THE COACH: one (idle, selected) line pair per coached call.
    public let coach: [(idle: String, selected: String)]
    /// v7.33: the line under each tier button on deck select, by tier id.
    public let tierNotes: [String: String]
    /// v7.33: each deck's rule card and voice, by deck id.
    public let decks: [String: DeckVoice]

    /// The voice triggers every deck must cover.
    public static let voiceKeys = ["select", "dealStart", "sure", "longShot", "badCallWon", "badCallLost",
                                   "rightCallLost", "streak", "lastPile", "win", "loss", "lossUnlucky",
                                   "lossOther"]
    /// The live tokens a coach / voice line may carry.
    public static let voiceTokens = ["card", "lo", "hi", "call", "p", "best", "bestCall", "bestP"]

    /// One deck's rule card (`start`, `twist`) and its lines.
    public struct DeckVoice: Sendable {
        public let start: String
        public let twist: String
        public let lines: [String: [String]]
        /// One line for a trigger, picked by `salt` (stable, never the rng).
        public func line(_ key: String, salt: Int) -> String? {
            guard let list = lines[key], !list.isEmpty else { return nil }
            return list[abs(salt) % list.count]
        }
    }
    /// Fill a line's live tokens ({card}, {lo}, …).
    public static func fill(_ line: String, _ tokens: [String: String]) -> String {
        tokens.reduce(line) { $0.replacingOccurrences(of: "{\($1.key)}", with: $1.value) }
    }

    public func steps(_ key: String) -> [TutorialStep] { groups[key] ?? [] }

    /// Iterate every writer step (the Tutorial module audits anchor keys with this).
    public func eachStep(_ body: (TutorialStep, String) -> Void) {
        for (key, _) in Self.stepCounts {
            guard let list = groups[key] else { continue }
            for (i, s) in list.enumerated() { body(s, "groups.\(key)[\(i)]") }
        }
    }

    public static func decode(_ data: Data) throws -> TutorialData {
        let root: [String: JSONValue]
        do {
            root = try JSONDecoder().decode([String: JSONValue].self, from: data)
        } catch {
            // A file that won't parse is the loader-broke case → throw.
            throw DataValidationError(file: "tutorial.js", problems: ["[tutorial.js] not valid JSON: \(error)"])
        }
        var problems: [String] = []
        var groups: [String: [TutorialStep]] = [:]

        let placeholderPattern = try! NSRegularExpression(pattern: "\\{(\\w+)\\}")

        func checkStep(_ v: JSONValue?, _ label: String) -> TutorialStep {
            func bad(_ msg: String) { problems.append("[tutorial.js] \(label): \(msg)") }
            guard let d = v?.asObject else { bad("missing step"); return TutorialStep(text: "", button: nil, anchor: nil) }
            let text = d["text"]?.asString
            if (text ?? "").isEmpty {
                bad("missing/invalid `text` (string)")
            } else if let text {
                let ns = text as NSString
                for m in placeholderPattern.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
                    let token = ns.substring(with: m.range)
                    let inner = String(token.dropFirst().dropLast())
                    if !placeholders.contains(inner) {
                        bad("unknown placeholder \(token) (the Zen-first tour supports none)")
                    }
                }
            }
            if let b = d["button"], !b.isNull, (b.asString ?? "").isEmpty {
                bad("`button` must be a non-empty string when set")
            }
            if let a = d["anchor"], !a.isNull, (a.asString ?? "").isEmpty {
                bad("`anchor` must be an anchor-key string when set")
            }
            let advance = d["advance"]?.asString ?? "next"
            if !TutorialStep.advanceKeys.contains(advance) {
                bad("unknown `advance` '\(advance)' (one of \(TutorialStep.advanceKeys.joined(separator: "/")))")
            }
            let wait = Int(d["wait"]?.asNumber ?? 0)
            if wait < 0 { bad("`wait` must be ≥ 0") }
            return TutorialStep(text: text ?? "", button: d["button"]?.asString,
                                anchor: d["anchor"]?.asString,
                                advance: advance, wait: max(0, wait),
                                orWrong: d["orWrong"]?.asBool ?? false)
        }

        if let g = root["groups"]?.asObject {
            for (key, count) in stepCounts {
                guard let list = g[key]?.asArray, list.count == count else {
                    problems.append("[tutorial.js] groups.\(key): must be an array of exactly \(count) step\(count == 1 ? "" : "s")")
                    continue
                }
                groups[key] = list.enumerated().map { checkStep($1, "groups.\(key)[\($0)]") }
            }
        } else {
            problems.append("[tutorial.js] groups: missing object")
        }

        let hints = root["mapHints"]?.asArray?.compactMap(\.asString) ?? []
        if hints.isEmpty {
            problems.append("[tutorial.js] mapHints: must be a non-empty array of strings")
        }

        // ── v7.33: the coach, the tier notes and the deck voices ─────────────
        func checkTokens(_ text: String, _ label: String) {
            let ns = text as NSString
            for m in placeholderPattern.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
                let inner = String(ns.substring(with: m.range).dropFirst().dropLast())
                if !voiceTokens.contains(inner) {
                    problems.append("[tutorial.js] \(label): unknown token {\(inner)}")
                }
            }
        }
        var coach: [(idle: String, selected: String)] = []
        for (i, v) in (root["coach"]?.asArray ?? []).enumerated() {
            let idle = v.asObject?["idle"]?.asString ?? "", sel = v.asObject?["selected"]?.asString ?? ""
            if idle.isEmpty || sel.isEmpty {
                problems.append("[tutorial.js] coach[\(i)]: needs non-empty `idle` and `selected` lines")
            }
            checkTokens(idle, "coach[\(i)].idle"); checkTokens(sel, "coach[\(i)].selected")
            coach.append((idle, sel))
        }
        if coach.isEmpty { problems.append("[tutorial.js] coach: must list at least one coached call") }
        let tierNotes = (root["tiers"]?.asObject ?? [:]).compactMapValues(\.asString)
        var decks: [String: DeckVoice] = [:]
        for (id, v) in root["decks"]?.asObject ?? [:] {
            guard let o = v.asObject else { continue }
            let start = o["start"]?.asString ?? "", twist = o["twist"]?.asString ?? ""
            if start.isEmpty || twist.isEmpty {
                problems.append("[tutorial.js] decks.\(id): needs non-empty `start` and `twist`")
            }
            var lines: [String: [String]] = [:]
            let voice = o["voice"]?.asObject ?? [:]
            for key in voiceKeys {
                let list = voice[key]?.asArray?.compactMap(\.asString).filter { !$0.isEmpty } ?? []
                if list.isEmpty { problems.append("[tutorial.js] decks.\(id).voice.\(key): needs at least one line") }
                for (i, l) in list.enumerated() { checkTokens(l, "decks.\(id).voice.\(key)[\(i)]") }
                lines[key] = list
            }
            for key in voice.keys where !voiceKeys.contains(key) {
                problems.append("[tutorial.js] decks.\(id).voice: `\(key)` is not a voice trigger")
            }
            decks[id] = DeckVoice(start: start, twist: twist, lines: lines)
        }
        return TutorialData(groups: groups, mapHints: hints, problems: problems,
                            coach: coach, tierNotes: tierNotes, decks: decks)
    }
}
