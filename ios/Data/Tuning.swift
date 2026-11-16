import Foundation

/// v7.33 THE REVIEW SWITCHBOARD — every change the v7.32 design review
/// shipped, and every CUT it proposed, reads ONE table here, so the debug
/// panel can flip any of them at runtime without a rebuild.
///
/// A FEATURE flag ON = the review's behaviour; OFF = the pre-review one.
/// A CUT flag ON = the thing is cut; OFF = it is back.
/// Every flag defaults ON: the shipped game IS the review.
public enum DesignFlag: String, CaseIterable, Sendable {
    // ── the five changes ────────────────────────────────────────────────
    /// Selecting a pile prints each call's chance on the rail slabs and
    /// keeps the histogram in view (card info rides the reward row).
    case oddsOnRail
    /// The death verdict, the "calls with the odds" rows and the luck figure.
    case decisionFeedback
    /// The first climb coaches its first three calls.
    case coachedFirstClimb
    /// Opening-row deals seat at least `Tuning.openingFloorPiles` piles
    /// until the first climb win.
    case openingFloor
    /// The store tile's computed fit line.
    case storeFitLines
    /// items.js `price` (the spread ladder) vs `priceV1` (the flat one).
    case newPriceLadder
    /// The deck character's one-line barks.
    case barks

    // ── the cuts ────────────────────────────────────────────────────────
    case cutBlackjack
    case cutFanReveal
    case cutBallast
    case cutDemolish
    case cutAnchor
    case cutSuitChangers
    case cutRetiredInCollection

    public var isCut: Bool { rawValue.hasPrefix("cut") }

    /// The plain label the debug panel prints.
    public var title: String {
        switch self {
        case .oddsOnRail: return "Odds on the rail"
        case .decisionFeedback: return "Decision-quality feedback"
        case .coachedFirstClimb: return "Coached first climb"
        case .openingFloor: return "Five-pile opening floor"
        case .storeFitLines: return "Store fit lines"
        case .newPriceLadder: return "New price ladder"
        case .barks: return "Barks"
        case .cutBlackjack: return "Cut: Blackjack"
        case .cutFanReveal: return "Cut: fan reveal on full-deck deals"
        case .cutBallast: return "Cut: Ballast"
        case .cutDemolish: return "Cut: Demolish"
        case .cutAnchor: return "Cut: Anchor"
        case .cutSuitChangers: return "Cut: Change to ♠ ♦ ♣ + Random Suit"
        case .cutRetiredInCollection: return "Cut: retired items in Collection"
        }
    }
}

/// How the Odds Assist shows before the player may choose for themselves.
public enum OddsAssistMode: String, CaseIterable, Sendable {
    /// Every pile's best call and its chance, always on the board.
    case always
    /// Only the selected pile's chances (the rail numbers).
    case onTap
    /// Nothing.
    case off
    public var title: String {
        switch self {
        case .always: return "ALWAYS"
        case .onTap: return "ON TAP"
        case .off: return "OFF"
        }
    }
}

/// The runtime tuning table: the review flags, the Odds Assist default, the
/// Kowboy node rate override, and the price / tier overrides the debug price
/// editor writes. ONE JSON blob persists the lot (the app injects `persist`
/// and calls `load` at boot); tests and bare engines see the defaults.
public final class Tuning: @unchecked Sendable {
    public static let shared = Tuning()

    private let lock = NSLock()
    private var flags: [String: Bool] = [:]
    private var prices: [String: Double] = [:]
    private var tiers: [String: String] = [:]
    private var kowboy: Double?
    private var assist: OddsAssistMode = .always
    private var floorAlways = false
    /// Item ids each CUT flag removes from every acquisition pool, keyed
    /// "class:id" — installed from items.js `reviewCuts` at data load.
    private var cutIds: [DesignFlag: Set<String>] = [:]
    /// Called with the serialized blob after every change.
    public var persist: ((String) -> Void)?
    /// Bumps on every change, so a cached read can notice.
    public private(set) var revision = 0

    /// The pile floor `openingFloor` enforces (items.js `review.openingFloorPiles`).
    public private(set) var openingFloorPiles = 5
    /// How far under the best chance still counts as "with the odds"
    /// (items.js `review.withOddsTolerance`).
    public private(set) var withOddsTolerance = 0.05

    public init() {}

    // MARK: Flags

    public func isOn(_ f: DesignFlag) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return flags[f.rawValue] ?? true
    }
    public func set(_ f: DesignFlag, _ on: Bool) {
        mutate { flags[f.rawValue] = on }
    }

    public var assistDefault: OddsAssistMode {
        get { lock.lock(); defer { lock.unlock() }; return assist }
        set { mutate { assist = newValue } }
    }

    /// DEBUG: apply the opening floor to EVERY new climb, not only until the
    /// first climb win — so a player who has already won can still see it.
    public var openingFloorAlways: Bool {
        get { lock.lock(); defer { lock.unlock() }; return floorAlways }
        set { mutate { floorAlways = newValue } }
    }

    /// The Kowboy's deal-slot chance override (nil = the data file's).
    public var kowboyRate: Double? {
        get { lock.lock(); defer { lock.unlock() }; return kowboy }
        set { mutate { kowboy = newValue.map { min(1, max(0, $0)) } } }
    }

    // MARK: Cuts

    public func installCuts(_ map: [DesignFlag: Set<String>], openingFloorPiles: Int,
                            withOddsTolerance: Double) {
        lock.lock()
        cutIds = map
        self.openingFloorPiles = max(1, openingFloorPiles)
        self.withOddsTolerance = max(0, withOddsTolerance)
        lock.unlock()
    }
    /// Is this item cut from every acquisition pool right now?
    public func isCut(klass: String, id: String) -> Bool {
        lock.lock(); defer { lock.unlock() }
        let key = Self.key(klass, id)
        for (flag, ids) in cutIds where ids.contains(key) {
            if flags[flag.rawValue] ?? true { return true }
        }
        return false
    }
    /// Every "class:id" a cut flag governs, cut or not (the debug list).
    public func cutItems(_ f: DesignFlag) -> Set<String> {
        lock.lock(); defer { lock.unlock() }
        return cutIds[f] ?? []
    }

    // MARK: Prices and tiers

    public static func key(_ klass: String, _ id: String) -> String { "\(klass):\(id)" }

    /// The price an item sells at: the editor's override, else the data
    /// file's ladder (`price`, or `priceV1` with the new ladder switched off).
    public func price(klass: String, id: String, data: Double, legacy: Double?) -> Double {
        lock.lock(); defer { lock.unlock() }
        if let o = prices[Self.key(klass, id)] { return o }
        if !(flags[DesignFlag.newPriceLadder.rawValue] ?? true), let legacy { return legacy }
        return data
    }
    public func priceOverride(klass: String, id: String) -> Double? {
        lock.lock(); defer { lock.unlock() }
        return prices[Self.key(klass, id)]
    }
    public func setPrice(klass: String, id: String, _ value: Double?) {
        mutate { prices[Self.key(klass, id)] = value.map { max(0, $0) } }
    }
    public func tier(klass: String, id: String, data: String) -> String {
        lock.lock(); defer { lock.unlock() }
        return tiers[Self.key(klass, id)] ?? data
    }
    public func tierOverride(klass: String, id: String) -> String? {
        lock.lock(); defer { lock.unlock() }
        return tiers[Self.key(klass, id)]
    }
    public func setTier(klass: String, id: String, _ value: String?) {
        mutate { tiers[Self.key(klass, id)] = value }
    }
    public var overriddenKeys: Set<String> {
        lock.lock(); defer { lock.unlock() }
        return Set(prices.keys).union(tiers.keys)
    }
    /// "Reset all to data file": every price and tier override goes.
    public func resetPricesAndTiers() {
        mutate { prices = [:]; tiers = [:] }
    }
    /// Everything back to the shipped defaults.
    public func resetAll() {
        mutate { flags = [:]; prices = [:]; tiers = [:]; kowboy = nil; assist = .always; floorAlways = false }
    }

    // MARK: Persistence

    private func mutate(_ body: () -> Void) {
        lock.lock()
        body()
        revision += 1
        let blob = serializeLocked()
        lock.unlock()
        persist?(blob)
    }

    private func serializeLocked() -> String {
        var o: [String: Any] = ["flags": flags, "prices": prices, "tiers": tiers, "assist": assist.rawValue,
                                "floorAlways": floorAlways]
        if let kowboy { o["kowboy"] = kowboy }
        guard let d = try? JSONSerialization.data(withJSONObject: o, options: [.sortedKeys]),
              let s = String(data: d, encoding: .utf8) else { return "{}" }
        return s
    }
    public func serialize() -> String {
        lock.lock(); defer { lock.unlock() }
        return serializeLocked()
    }
    /// Adopt a persisted blob (nil / malformed = the defaults). Never persists.
    public func load(_ json: String?) {
        lock.lock(); defer { lock.unlock() }
        flags = [:]; prices = [:]; tiers = [:]; kowboy = nil; assist = .always; floorAlways = false
        revision += 1
        guard let json, let d = json.data(using: .utf8),
              let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] else { return }
        if let f = o["flags"] as? [String: Bool] { flags = f }
        if let p = o["prices"] as? [String: Double] { prices = p }
        if let t = o["tiers"] as? [String: String] { tiers = t }
        if let k = o["kowboy"] as? Double { kowboy = k }
        if let a = (o["assist"] as? String).flatMap(OddsAssistMode.init(rawValue:)) { assist = a }
        if let f = o["floorAlways"] as? Bool { floorAlways = f }
    }
}
