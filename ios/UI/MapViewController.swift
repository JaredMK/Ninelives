import UIKit
import GameCore

/// What the map hands back to the flow that owns it. The map renders, gates,
/// travels and reveals; the OWNER dispatches what a node actually does
/// (launch a deal, open the store, resolve a pickup…).
public protocol MapScreenDelegate: AnyObject {
    /// The marker has arrived on `node` (mystery reveal, if any, already played).
    func mapArrived(at node: MapNode, on map: MapViewController)
    /// The corner menu button.
    func mapWantsMenu(_ map: MapViewController)
    /// The bottom-left STORE return (standing on a store node).
    func mapWantsStoreReturn(_ map: MapViewController)
    /// The deck chip — open the deck inspection.
    func mapWantsDeckInspect(_ map: MapViewController)
}

public extension MapScreenDelegate {
    func mapWantsStoreReturn(_ map: MapViewController) {}
    func mapWantsDeckInspect(_ map: MapViewController) {}
}

/// The progression map — the climb. Ported surface-for-surface from the web:
/// suit-tinted stage bands, routed dashed trail edges (travelled = phosphor),
/// node plaques per type/state, one-stage-at-a-time scroll gating with the fog
/// veil, elastic overscroll with the bottom Easter egg, the parallax dot-field
/// background, the spotlight riding the character, and the travel animation
/// along the exact routed curves.
public final class MapViewController: UIViewController, UIScrollViewDelegate {

    // Layout constants, verbatim from the web.
    static let rowH: CGFloat = 104
    static let pad: CGFloat = 46
    static let mapW: CGFloat = 348
    static let minGap: CGFloat = 60
    /// Clearance below node row 0 down to the home plaque: ~rowH, so the
    /// home's phosphor here-ring never collides with the first row's gold
    /// legal rings (was 40 → ~61pt centres, rings ~79pt wide → overlap).
    static let homeGap: CGFloat = 88

    public let campaign: CampaignState
    public weak var delegate: MapScreenDelegate?
    private let runMap: RunMap
    private let economy = Economy()

    private let scroll = UIScrollView()
    private let track = UIView()          // the .phase-map — MAP_W wide, centred
    private let bgView = UIImageView()    // parallax dot field
    private let edgesView = UIImageView() // all trail edges, baked per render
    private let dimView = UIView()        // the map-wide dim above the nodes
    private let spotView = UIImageView()  // warm spotlight riding the character
    private let veilView = UIView()       // fog over not-yet-unlocked stages
    private let eggLabel = UILabel()      // the bottom-overscroll Easter egg
    private let avatar = MapAvatarView()
    /// THE OLD JOKER riding shotgun. Only on screen while he is driving you
    /// somewhere (his Ride offer); he leads the character up the map, then
    /// carries on out of frame while the shop opens behind him.
    private let escort = UIImageView()
    private var escorted = false
    private let crt = CRTOverlayUIView()
    private let tissue = TissueView()     // #tissue, visible at the scroll's bounce edges
    private var nodeViews: [Int: MapNodeView] = [:]
    private let keyButton = PixelButtonView("?", role: .plain, fontSize: 16)
    private let storeButton = PixelButtonView("STORE", role: .gold, fontSize: 14)
    private var keyPanel: UIView?
    private let shell = TopShellView()
    /// The shared bottom prompt bar — node hold-for-help rides it (Convention
    /// 3: help/confirmations never get a one-off dialog idiom).
    private let prompt = PromptBar()

    private var scrollLock: CGFloat = 0
    private var traveling = false
    private var layoutX: [Int: CGFloat] = [:]   // buildMapLayout cache
    /// ONE HINT PER CLIMB (v7.05): a persisted round-robin cursor
    /// (saveStore `mapHintCursor`/`mapHintSeed`) advances one line per climb,
    /// so the egg cycles through every hint before repeating, and stays put
    /// for the whole climb. See rollEggHint.
    /// The hint currently loaded into the egg label.
    private var eggHintIndex = -1
    /// True once the current rubber-band peek has fully shown the egg.
    private var eggShownThisPeek = false
    /// Debug: long-press any node to jump straight to it.
    public var debugJumpEnabled = false

    public init(campaign: CampaignState) {
        self.campaign = campaign
        self.runMap = RunMap(data: GameData.shared)
        runMap.setDifficultyTier(campaign.difficultyTier)
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not supported") }

    public override var prefersStatusBarHidden: Bool { true }

    // MARK: - View setup

    public override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = CRT.feltDeep

        tissue.frame = view.bounds
        tissue.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(tissue)

        scroll.delegate = self
        scroll.alwaysBounceVertical = true
        scroll.showsVerticalScrollIndicator = false
        scroll.contentInsetAdjustmentBehavior = .never
        view.addSubview(scroll)

        bgView.image = nil
        bgView.backgroundColor = UIColor(patternImage: MapArt.backgroundTile())
        scroll.addSubview(bgView)

        track.clipsToBounds = false
        scroll.addSubview(track)

        edgesView.contentMode = .topLeft
        edgesView.layer.magnificationFilter = .nearest
        track.addSubview(edgesView)

        // v7.08: 0.3 → 0.12. The map-wide ink dim (which makes the gold
        // spotlight pop) was the whole reason the map read darker than the
        // deal board — the dither tile underneath is already feltMid⊕feltDeep,
        // lighter than the board's flat feltDeep. The lighter dim keeps the
        // spotlight contrast and brings the map's average in line with the
        // rest of the game, all within the palette.
        dimView.backgroundColor = CRT.ink.withAlphaComponent(0.12)
        dimView.isUserInteractionEnabled = false
        spotView.isUserInteractionEnabled = false

        veilView.backgroundColor = CRT.feltDeep.withAlphaComponent(0.94)
        veilView.isUserInteractionEnabled = false

        eggLabel.font = CRT.Font.of(16)
        eggLabel.textColor = CRT.muted
        eggLabel.textAlignment = .center
        // The egg lines are full sentences — they wrap (web `.map-egg`:
        // max-width 92vw, white-space: normal), never tail-truncate.
        eggLabel.numberOfLines = 0
        eggLabel.lineBreakMode = .byWordWrapping
        eggLabel.alpha = 0   // easter egg: fades in only on bottom overscroll
        scroll.addSubview(eggLabel)

        // The persistent top shell: HUD line + deck/histogram band.
        shell.onMenu = { [weak self] in
            guard let self else { return }
            self.delegate?.mapWantsMenu(self)
        }
        shell.onDeckTap = { [weak self] in self?.deckTapped() }
        // The deck character rides the band here too, exactly as it does in a
        // deal and in the store — the map was the one screen without it.
        shell.showsDeckStack = true
        view.addSubview(shell)
        keyButton.onTap = { [weak self] in self?.toggleKey() }
        view.addSubview(keyButton)
        storeButton.isHidden = true
        storeButton.onTap = { [weak self] in
            guard let self else { return }
            self.delegate?.mapWantsStoreReturn(self)
        }
        view.addSubview(storeButton)

        crt.isUserInteractionEnabled = false
        view.addSubview(crt)
        view.addSubview(prompt)

        render()
    }

    @objc private func deckTapped() {
        delegate?.mapWantsDeckInspect(self)
    }

    private var didInitialCenter = false
    public override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let b = view.bounds
        let shellH = TopShellView.height(safeTop: view.safeAreaInsets.top)
        shell.frame = CGRect(x: 0, y: 0, width: b.width, height: shellH)
        scroll.frame = CGRect(x: 0, y: shellH, width: b.width, height: b.height - shellH)
        crt.frame = b
        prompt.frame = b
        keyButton.frame = CGRect(x: b.width - 48, y: shellH + 8, width: 40, height: 34)
        storeButton.frame = CGRect(x: 10, y: b.height - max(view.safeAreaInsets.bottom, 12) - 46,
                                   width: 86, height: 38)
        layoutContent()
        if !didInitialCenter, campaign.runMap != nil {
            didInitialCenter = true
            centerOnAvatar(animated: false)
            // FIRST-EVER climb: open the map key by default so the node shapes
            // are explained up front — once only, pref-stamped even if closed
            // instantly (web index.html:28090-28095).
            if campaign.saveStore.pref("mapKeySeen") != "1" {
                campaign.saveStore.setPref("mapKeySeen", "1")
                toggleKey()
            }
        }
    }

    private func layoutContent() {
        guard let map = campaign.runMap else { return }
        let height = MapViewController.mapHeight(rows: map.totalRows)
        let x = (view.bounds.width - MapViewController.mapW) / 2
        track.frame = CGRect(x: x, y: 0, width: MapViewController.mapW, height: height)
        scroll.contentSize = CGSize(width: view.bounds.width, height: height)
        bgView.frame = CGRect(x: 0, y: -480, width: view.bounds.width, height: height + 960)
        frameEggLabel()
        // One-stage-at-a-time: the minimum offset is the lock line, and the
        // native rubber band operates AT it (fog shows above during the pull).
        // Bottom: a generous gap below the home row — the avatar must start
        // well clear of the home-indicator zone, never clamped against the
        // screen edge (the safe-area inset is 0 on some devices).
        scroll.contentInset = UIEdgeInsets(top: -scrollLock, left: 0,
                                           bottom: max(view.safeAreaInsets.bottom, 20) + 84,
                                           right: 0)
    }

    /// 92% of the width (web `.map-egg`), height measured so long lines wrap
    /// instead of truncating. It sits BELOW contentSize and is revealed by
    /// the rubber band, so growing it needs no contentSize change.
    private func frameEggLabel() {
        guard let map = campaign.runMap else { return }
        let height = MapViewController.mapHeight(rows: map.totalRows)
        let eggW = (view.bounds.width * 0.92).rounded(.down)
        let eggH = max(22, ceil(eggLabel.sizeThatFits(CGSize(width: eggW,
                                                             height: .greatestFiniteMagnitude)).height))
        eggLabel.frame = CGRect(x: ((view.bounds.width - eggW) / 2).rounded(),
                                y: height + 16, width: eggW, height: eggH)
    }

    /// Load this climb's egg hint. ONE per climb, stable for the whole climb
    /// (every rubber-band peek shows the same line), and a fresh climb
    /// advances a persisted ROUND-ROBIN cursor so every hint is shown in turn
    /// before any repeats — v7.05: the old `runSeed % count` clustered to the
    /// same value across climbs, so the anti-repeat bump only ever toggled
    /// between two lines. The cursor is keyed to the run seed so re-showing
    /// the map mid-climb never advances it; only a NEW seed does.
    private func rollEggHint() {
        let hints = GameData.shared.tutorial.mapHints
        guard !hints.isEmpty else { eggLabel.text = ""; return }
        let seedKey = String(campaign.runSeed)
        var cursor = Int(campaign.saveStore.pref("mapHintCursor") ?? "") ?? -1
        if campaign.saveStore.pref("mapHintSeed") != seedKey {
            // A new climb — step to the next line and remember it for the run.
            cursor = (cursor + 1) % hints.count
            campaign.saveStore.setPref("mapHintCursor", String(cursor))
            campaign.saveStore.setPref("mapHintSeed", seedKey)
        }
        if cursor < 0 || cursor >= hints.count { cursor = 0 }
        eggHintIndex = cursor
        eggLabel.text = hints[cursor]
        frameEggLabel()
    }

    // MARK: - Layout math (ported verbatim)

    public static func mapHeight(rows R: Int) -> CGFloat {
        pad * 2 + CGFloat(R - 1) * rowH + homeGap
    }
    public static func homeXY(rows R: Int) -> CGPoint {
        CGPoint(x: mapW / 2, y: mapHeight(rows: R) - pad * 0.55)
    }

    /// Per-row spacing: push same-row nodes to MIN_GAP apart, re-centre.
    static func buildLayout(_ map: RunMapGraph) -> [Int: CGFloat] {
        let usable = mapW - 2 * pad, lo = pad, hi = mapW - pad
        var byRow: [Int: [MapNode]] = [:]
        for n in map.nodes { byRow[n.row, default: []].append(n) }
        var xById: [Int: CGFloat] = [:]
        for (_, rowNodes) in byRow {
            let row = rowNodes.sorted { $0.x < $1.x }
            var px = row.map { lo + CGFloat($0.x) * usable }
            for i in 1..<max(1, px.count) where px[i] < px[i - 1] + minGap { px[i] = px[i - 1] + minGap }
            let span = (px.last ?? lo) - (px.first ?? lo)
            var shift = (lo + hi) / 2 - ((px.first ?? lo) + span / 2)
            if let f = px.first, f + shift < lo { shift = lo - f }
            if let l = px.last, l + shift > hi { shift = hi - l }
            for (i, n) in row.enumerated() { xById[n.id] = px[i] + shift }
        }
        return xById
    }

    func nodeXY(_ n: MapNode, rows R: Int) -> CGPoint {
        let x = layoutX[n.id] ?? (MapViewController.pad + CGFloat(n.x) * (MapViewController.mapW - 2 * MapViewController.pad))
        return CGPoint(x: x, y: MapViewController.pad + CGFloat(R - 1 - n.row) * MapViewController.rowH)
    }

    /// The control point of every drawn edge, keyed by its two node ids
    /// (`Int.min` = the home hut). Routing an edge tests it against every
    /// node on the map, and the answer only moves when a node's position or
    /// footprint does — so it is worked out once per map, not once per
    /// render. `routeSignature` is what the cache was built against.
    /// Static: the flow builds a fresh map screen after every deal and shop,
    /// and the map it shows is still the same map.
    private static var routeCache: [[Int]: CGPoint] = [:]
    private static var routeSignature = 0
    /// What the edge image on screen was baked from — an identical render
    /// (same map, same cleared set, same position) keeps the image.
    private var edgesBakeKey: [Int] = []

    /// Everything `routeControl` reads: each node's id, position and
    /// footprint (its type).
    private func mapRouteSignature(_ map: RunMapGraph) -> Int {
        var h = Hasher()
        h.combine(map.totalRows)
        for n in map.nodes {
            h.combine(n.id); h.combine(n.type); h.combine(n.row); h.combine(n.x)
            h.combine(layoutX[n.id])
        }
        return h.finalize()
    }

    private func cachedRouteControl(_ A: CGPoint, _ B: CGPoint, fromId: Int?, toId: Int?) -> CGPoint {
        let key = [fromId ?? Int.min, toId ?? Int.min]
        if let q = Self.routeCache[key] { return q }
        let q = routeControl(A, B, fromId: fromId, toId: toId)
        Self.routeCache[key] = q
        return q
    }

    /// Edge routing: quadratic control point clear of every non-endpoint node.
    func routeControl(_ A: CGPoint, _ B: CGPoint, fromId: Int?, toId: Int?) -> CGPoint {
        guard let map = campaign.runMap else { return CGPoint(x: (A.x + B.x) / 2, y: (A.y + B.y) / 2) }
        let R = map.totalRows
        let avoid = map.nodes.filter { $0.id != fromId && $0.id != toId }.map { n -> (CGPoint, CGFloat, CGFloat) in
            let h = MapArt.nodeHalf(n.type)
            return (nodeXY(n, rows: R), h.w, h.h)
        }
        func hits(_ Q: CGPoint) -> Bool {
            for i in 1..<24 {
                let t = CGFloat(i) / 24, it = 1 - t
                let px = it * it * A.x + 2 * it * t * Q.x + t * t * B.x
                let py = it * it * A.y + 2 * it * t * Q.y + t * t * B.y
                for (o, hw, hh) in avoid where abs(px - o.x) < hw && abs(py - o.y) < hh { return true }
            }
            return false
        }
        let mx = (A.x + B.x) / 2, my = (A.y + B.y) / 2
        let dx = B.x - A.x, dy = B.y - A.y
        let len = max(1, hypot(dx, dy))
        let nx = -dy / len, ny = dx / len
        let sign: CGFloat = ((Int(A.x) + Int(A.y)) % 2 != 0) ? 1 : -1
        var cands: [CGFloat] = [min(13, len * 0.12) * sign]
        var mag: CGFloat = 26
        while mag <= 175 { cands.append(mag * sign); cands.append(-mag * sign); mag += 16 }
        for c in cands {
            let Q = CGPoint(x: mx + nx * c, y: my + ny * c)
            if !hits(Q) { return Q }
        }
        return CGPoint(x: mx + nx * 175 * sign, y: my + ny * 175 * sign)
    }

    // MARK: - Render

    public func render(arrivedAt: Int? = nil) {
        guard isViewLoaded, let map = campaign.runMap else { return }
        layoutX = MapViewController.buildLayout(map)
        let R = map.totalRows
        let height = MapViewController.mapHeight(rows: R)
        let cleared = Set(campaign.clearedNodes)
        let legal = Set(campaign.legalNextNodes().map(\.id))
        let pos = campaign.nodePos

        // ---- stage bands ----
        track.subviews.filter { $0.tag == 901 }.forEach { $0.removeFromSuperview() }
        for ph in map.phases {
            let topRow = ph.rowStart + ph.rows - 1, botRow = ph.rowStart
            let yTop = MapViewController.pad + CGFloat(R - 1 - topRow) * MapViewController.rowH - MapViewController.rowH * 0.5
            let yBot = MapViewController.pad + CGFloat(R - 1 - botRow) * MapViewController.rowH + MapViewController.rowH * 0.55
            let top = max(0, yTop), h = min(height, yBot) - top
            let band = UIView(frame: CGRect(x: 0, y: top, width: MapViewController.mapW, height: h))
            band.tag = 901
            band.isUserInteractionEnabled = false
            // Flat felt-mid lifts, alpha stepping up the climb (♦ .14 → ♣ .24 → ♠ .34).
            band.backgroundColor = CRT.feltMid.withAlphaComponent(MapViewController.bandFillAlpha(ph.suit))
            track.insertSubview(band, at: 0)
            // The hand-off label: LEFT-pinned, uppercase, in the phase's suit colour.
            let label = CRTKit.label(MapViewController.bandLabel(campaign: campaign, ph: ph).uppercased(),
                                     size: 14, color: MapViewController.bandLabelColor(ph.suit))
            label.tag = 901
            label.alpha = 0.8
            label.sizeToFit()
            label.frame.origin = CGPoint(x: 10, y: min(height, yBot) - 24)
            track.addSubview(label)
        }

        // ---- edges (one baked image) ----
        edgesView.frame = CGRect(x: 0, y: 0, width: MapViewController.mapW, height: height)
        let signature = mapRouteSignature(map)
        if signature != Self.routeSignature { Self.routeSignature = signature; Self.routeCache = [:] }
        // The edge image is a pure function of the map, the cleared set and
        // the position — most renders (a pickup, a settings change, a
        // refresh after an overlay) change none of them.
        let bakeKey = [signature, pos ?? Int.min, Int(height)] + cleared.sorted()
        if bakeKey != edgesBakeKey || edgesView.image == nil {
            edgesBakeKey = bakeKey
            edgesView.image = bakeEdges(map: map, cleared: cleared, pos: pos, R: R, height: height)
        }

        // ---- nodes ----
        var seen = Set<Int>()
        for n in map.nodes {
            seen.insert(n.id)
            let p = nodeXY(n, rows: R)
            let state: MapNodeView.State = cleared.contains(n.id) ? .done
                : (n.id == pos ? .here : (legal.contains(n.id) ? .legal : .far))
            let v = nodeViews[n.id] ?? {
                let v = MapNodeView(id: n.id)
                v.onTap = { [weak self] id in self?.nodeTapped(id) }
                v.onLongPress = { [weak self] id in self?.nodeLongPressed(id) }
                v.onLongPressEnded = { [weak self] in self?.shell.hideHelp() }
                nodeViews[n.id] = v
                track.addSubview(v)
                return v
            }()
            v.center = p
            // Every node is interactive: taps self-gate to legal moves
            // (nodeTapped), and HOLD-FOR-HELP works on any node (the web's
            // hold handler never checked state either).
            v.configure(art: artFor(node: n, state: state), state: state,
                        hidden: campaign.nodeHidden(n.id),
                        interactive: true)
            if arrivedAt == n.id { v.playArrive() }
        }
        // The HOME/origin node.
        let homeId = -9999
        seen.insert(homeId)
        let home = nodeViews[homeId] ?? {
            let v = MapNodeView(id: homeId)
            nodeViews[homeId] = v
            track.addSubview(v)
            return v
        }()
        home.center = MapViewController.homeXY(rows: R)
        home.configure(art: MapArt.homeHut(mama: false), state: pos == nil ? .here : .done,
                       hidden: false, interactive: false)
        // Drop views for nodes that vanished (endless regeneration).
        for (id, v) in nodeViews where !seen.contains(id) {
            v.removeFromSuperview()
            nodeViews.removeValue(forKey: id)
        }

        // ---- dim + spotlight + avatar (persistent, re-attached on top) ----
        dimView.frame = CGRect(x: 0, y: 0, width: MapViewController.mapW, height: height)
        track.addSubview(dimView)
        let spotD: CGFloat = 240
        spotView.image = MapArt.spotlight(diameter: spotD)
        spotView.bounds = CGRect(x: 0, y: 0, width: spotD, height: spotD)
        track.addSubview(spotView)
        // Pinky walks the map SAD until he has met Mamma (a climb won with
        // him — the same win that unlocks her deck). The other characters
        // never carry this; their stories aren't about finding her.
        avatar.configure(deckId: campaign.deckId, tier: campaign.difficultyTier,
                         melancholy: campaign.deckId == "pink"
                             && !campaign.deckUnlocks.wonWithTier("pink", campaign.difficultyTier))
        avatar.setCount(campaign.deckSize())
        avatar.setWorried(reachIsThreatening())
        track.addSubview(avatar)
        if !traveling {
            let xy = avatarXY()
            avatar.center = xy
            spotView.center = xy
        }

        // ---- stage gating + fog veil ----
        // ONE STAGE AT A TIME: scroll is clamped so nothing above the current
        // stage can be brought into view; the boss falling unlocks the next
        // stage's range. Applies from the very start (phase 0) — only standing
        // ON a home node (post-win wander) lifts it.
        scrollLock = 0
        let curNode = pos.flatMap { map.byId[$0] }
        if curNode?.type != "home" {
            let curPhase = curNode?.phase ?? 0
            let curMeta = map.phases.first { $0.phase == curPhase }
            let bossDown = (curMeta?.bossIds.isEmpty == false)
                && curMeta!.bossIds.allSatisfy { cleared.contains($0) }
            let unlockPhase = (bossDown && map.phases.contains { $0.phase == curPhase + 1 })
                ? curPhase + 1 : curPhase
            if let ph = map.phases.first(where: { $0.phase == unlockPhase }) {
                let topRow = ph.rowStart + ph.rows - 1
                var lockY = MapViewController.pad + CGFloat(R - 1 - topRow) * MapViewController.rowH - MapViewController.rowH * 0.55
                for id in legal {
                    guard let n = map.byId[id] else { continue }
                    lockY = min(lockY, nodeXY(n, rows: R).y - 52)
                }
                scrollLock = max(0, lockY.rounded())
            }
        }
        veilView.removeFromSuperview()
        if scrollLock > 0 {
            veilView.frame = CGRect(x: -60, y: -600, width: MapViewController.mapW + 120, height: scrollLock + 600)
            track.addSubview(veilView)
        }

        // ---- shell + egg + the store-return button ----
        storeButton.isHidden = campaign.currentNode()?.type != "store"
        shell.sync(campaign: campaign)
        rollEggHint()

        layoutContent()
        if scroll.contentOffset.y < scrollLock {
            scroll.contentOffset.y = scrollLock
        }
    }

    static func bandLabel(campaign: CampaignState, ph: PhaseMeta) -> String {
        if campaign.rules().altSuits {
            return ph.phase >= campaign.phasesTotal() ? "Endless ★" : "Stage \(ph.phase + 1)"
        }
        return "\(suitName(ph.suit)) \(ph.suit)"
    }

    static func suitName(_ s: String) -> String {
        switch s {
        case "♦": return "Diamonds"; case "♣": return "Clubs"
        case "♠": return "Spades"; case "♥": return "Hearts"
        default: return "Endless"
        }
    }
    /// Web `.pm-band` fills: felt-mid at .14/.24/.34, stepping up the climb.
    static func bandFillAlpha(_ s: String) -> CGFloat {
        switch s {
        case "♣": return 0.24
        case "♠": return 0.34
        default: return 0.14
        }
    }
    /// Web `.pm-band-label` colours: ♦ suit-red · ♣ card-face · ♠ gold.
    static func bandLabelColor(_ s: String) -> UIColor {
        switch s {
        case "♣": return CRT.cardFace
        case "♠": return CRT.gold
        case "♥": return CRT.cardFace
        default: return CRT.suitRed
        }
    }

    private func reachIsThreatening() -> Bool {
        campaign.legalNextNodes().contains { n in
            !campaign.nodeHidden(n.id)
                && (n.type == "boss" || (n.type == "deal" && (n.piles ?? 99) <= 4))
        }
    }

    // MARK: - Node art

    private func artFor(node n: MapNode, state: MapNodeView.State) -> UIImage {
        // v7.15 DEBUG (mystery reveal): a revealed "?" wears the character's
        // own card over the question mark — Just a Two / the Old Joker / the
        // Beheaded Queen — half the nodes, seeded per node.
        if n.type == "mystery", let who = campaign.mysteryRevealCharacter(n) {
            return MapArt.mysteryCardRevealed(open: state == .here, character: who)
        }
        if campaign.nodeHidden(n.id) || n.type == "mystery" {
            return MapArt.mysteryCard(open: state == .here)
        }
        switch n.type {
        case "boss": return composeDeal(n, big: true)
        case "deal": return composeDeal(n, big: false)
        // v7.21: THE KOWBOY's node is NEVER hidden — his face IS the symbol
        // (the same framed portrait a revealed mystery wears), so you know
        // before you route there.
        case "kowboy": return MapArt.mysteryCardRevealed(open: state == .here, character: "kowboy")
        case "store": return MapArt.shopStall()
        case "home": return MapArt.homeHut(mama: true)
        case "pass": return MapArt.passDot(done: campaign.nodeCleared(n.id))
        case "pack":
            let cards = campaign.packNodeCards(n)
            if cards.count == 2 { return composePack2(cards) }
            // v7.07 DEBUG (small revealed packs): a committed +3 shows all three.
            if cards.count >= 3 { return composePackFan(cards) }
            return composePackStack(n)
        default:
            if let card = campaign.nodeCard(n) ?? campaign.previewPickupCard(n) {
                // A Blank pickup IS a Purge — draw the same torn card the
                // store and pickers use (v6.52); the transparent ?-card here
                // read as a different, unexplained object.
                if card.blank { return ItemArt.removal(width: 48, height: 67) }
                // v7.31 ENDLESS: a doubled pickup shows every card it hands over.
                let all = campaign.pickupNodeCards(n)
                if all.count == 2 { return composePack2(all) }
                if all.count >= 3 { return composePackFan(all) }
                return composeCardFace(card)
            }
            return MapArt.packStack(deckId: campaign.deckId)
        }
    }

    /// The pile count a deal node will actually seat, when the map can know
    /// it (v7.35): a boss and any full-deck deal seat the node's own count.
    /// A deal that will play a SUBSET (the deck is past the subset threshold,
    /// or Blubbery's suit deals) solves its piles when it is dealt — nil, so
    /// the chip never promises a number the deal may not keep.
    private func knownPiles(_ n: MapNode) -> Int? {
        guard let p = n.piles else { return nil }
        if n.type == "boss" { return p }
        if campaign.dealSuitsInPlay(n) != nil { return nil }
        return campaign.deckSize() > runMap.subset.threshold ? nil : p
    }

    private func composeDeal(_ n: MapNode, big: Bool) -> UIImage {
        let cluster = MapArt.synapseCluster(big: big)
        let stage = (n.phase ?? 0) + 1
        let rating = big ? 3 : runMap.difficultyScore(targetD: n.targetD ?? 0, phaseIndex: n.phase, isBoss: false)
        // v7.35: the chip says what the deal IS — reward, danger, piles.
        let chip = MapArt.dealChip(reward: Int(economy.dealFlat(stage: stage, rating: rating, isBoss: big)),
                                   danger: max(1, min(3, rating)), piles: knownPiles(n))
        // v7.26 BLUBBERY: the suits the deal plays, under the reward chip —
        // the SAME read the deal plan makes (dealSuitsInPlay), so the badge
        // can never promise suits the deal doesn't play.
        let suits = big ? nil : campaign.dealSuitsInPlay(n)
        let badge = suits.map { MapArt.suitBadge(suits: $0) }
        let w = max(cluster.size.width, max(chip.size.width, badge?.size.width ?? 0))
        let h = cluster.size.height + chip.size.height - 6 + (badge.map { $0.size.height - 2 } ?? 0)
        let fmt = UIGraphicsImageRendererFormat(); fmt.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: w, height: h), format: fmt).image { _ in
            cluster.draw(at: CGPoint(x: (w - cluster.size.width) / 2, y: 0))
            chip.draw(at: CGPoint(x: (w - chip.size.width) / 2, y: cluster.size.height - 6))
            if let badge {
                badge.draw(at: CGPoint(x: (w - badge.size.width) / 2,
                                       y: cluster.size.height - 6 + chip.size.height - 2))
            }
        }
    }

    /// A face-up +3 (the small-revealed-packs debug flag). v7.08: a straight
    /// HAND, not a fan — three upright 26×36 cards drawn left→right, each
    /// overlapped by its right neighbour by 7pt, so every card's centred
    /// numeral + suit stays fully readable (the rotated fan buried the back
    /// two under the front one). Same 64×62 canvas, so node gaps never widen.
    private func composePackFan(_ cards: [CardSpec]) -> UIImage {
        let fmt = UIGraphicsImageRendererFormat(); fmt.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: 64, height: 62), format: fmt).image { ctx in
            let cg = ctx.cgContext
            let cw: CGFloat = 26, ch: CGFloat = 36
            let n = max(1, cards.count)
            let step = n > 1 ? (64 - cw) / CGFloat(n - 1) : 0      // 19pt for three
            let y = ((62 - ch) / 2).rounded()
            for (i, card) in cards.enumerated() {
                let x = (CGFloat(i) * step).rounded()
                let img = CardArt.image(CardArt.Face(card), scale: .half)
                img.draw(in: CGRect(x: x, y: y, width: cw, height: ch))
                drawStickerChips(cg, card: card, cardTopRight: CGPoint(x: x + cw, y: y),
                                 chip: 9, cardWidth: cw)
            }
        }
    }

    private func composePackStack(_ n: MapNode) -> UIImage {
        let stack = MapArt.packStack(deckId: campaign.deckId)
        // v6.61: the badge names the suits ACTUALLY in the pack —
        // `packSuits(for:)` replays the seeded resolution stream, so the
        // badge always equals the contents' suit set (never the draw pool,
        // which printed all four for every endless/alt pack). v6.68: the
        // badge is two rows (count over suit marks) so it can never grow
        // past the 60pt minimum node gap — see MapArt.lootBadgeMaxWidth.
        let badge = MapArt.lootBadge(count: (n.packCount ?? 3) * campaign.mapCardMultiplier(n),   // v7.31: endless doubles
                                     suits: campaign.packSuits(for: n))
        let w = max(stack.size.width, badge.size.width)
        // +20 (was +8): the taller two-row badge keeps the SAME stack overlap
        // the old 28pt badge canvas had — only the canvas grows downward.
        let h = stack.size.height + 20
        let fmt = UIGraphicsImageRendererFormat(); fmt.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: w, height: h), format: fmt).image { _ in
            stack.draw(at: CGPoint(x: (w - stack.size.width) / 2, y: 0))
            badge.draw(at: CGPoint(x: (w - badge.size.width) / 2, y: h - badge.size.height))
        }
    }

    /// Sticker chips on a baked map card face — the CANONICAL STICKER CHIP
    /// LAYOUT (v6.72, master comment in PileNode.swift's StickerChipLayout):
    /// fan from the top-right, -11° + idx·8° lean, first sticker outermost,
    /// step TIGHTENED so every chip up to `maxStickersPerCard` stays on the
    /// card. ONE sanctioned deviation: chips are pulled fully INSIDE the
    /// card's canvas (2pt inset instead of the fan's overhang/raise) so the
    /// node art keeps the bare card's exact footprint — map rings are sized
    /// snug to the plaque and adjacent nodes can sit at the 60pt minimum gap,
    /// so the canvas must not grow. Curses carry their corruption art via
    /// ItemArt.sticker.
    private func drawStickerChips(_ cg: CGContext, card: CardSpec,
                                  cardTopRight: CGPoint, chip stk: CGFloat,
                                  cardWidth: CGFloat) {
        let worn = card.stickers.compactMap { GameData.shared.stickerTypes.get($0.type) }
        guard !worn.isEmpty else { return }
        let shown = Array(worn.prefix(GameData.shared.items.maxStickersPerCard))
        // The resting overlap, tightened so the LAST chip's left edge stays
        // inside the card (2pt inset both sides — the inside-canvas twin of
        // StickerChipLayout.step).
        let step = shown.count > 1
            ? min(stk * StickerChipLayout.overlapFactor,
                  max(1, (cardWidth - 4 - stk) / CGFloat(shown.count - 1)))
            : stk * StickerChipLayout.overlapFactor
        // First sticker outermost AND on top — back-to-front for a CG bake.
        for (s, def) in shown.enumerated().reversed() {
            let img = ItemArt.sticker(def, size: stk)
            let cx = cardTopRight.x - 2 - stk / 2 - CGFloat(s) * step
            let cy = cardTopRight.y + 2 + stk / 2
            let deg = StickerChipLayout.leanDegrees(s)
            cg.saveGState()
            cg.translateBy(x: cx, y: cy)
            cg.rotate(by: deg * .pi / 180)
            cg.interpolationQuality = .none
            img.draw(in: CGRect(x: -stk / 2, y: -stk / 2, width: stk, height: stk))
            cg.restoreGState()
        }
    }

    /// A +1 node's card face WITH its sticker chips (v6.68 — map cards used
    /// to bake from CardArt.Face alone, which carries label/suit only, so
    /// even a stickered card rendered bare on the map).
    private func composeCardFace(_ card: CardSpec) -> UIImage {
        let face = CardArt.image(CardArt.Face(card), scale: .half)
        guard !card.stickers.isEmpty else { return face }
        let fmt = UIGraphicsImageRendererFormat(); fmt.scale = 1
        return UIGraphicsImageRenderer(size: face.size, format: fmt).image { ctx in
            face.draw(at: .zero)
            // The card box is the canvas minus the 2px baked shadow. Chip
            // size is the canonical rule for this width (≈20 on a half face).
            let w = face.size.width - 2
            drawStickerChips(ctx.cgContext, card: card,
                             cardTopRight: CGPoint(x: w, y: 0),
                             chip: StickerChipLayout.chipSize(forCardWidth: w),
                             cardWidth: w)
        }
    }

    private func composePack2(_ pair: [CardSpec]) -> UIImage {
        let a = CardArt.image(CardArt.Face(pair[0]), scale: .half)
        let b = CardArt.image(CardArt.Face(pair[1]), scale: .half)
        let fmt = UIGraphicsImageRendererFormat(); fmt.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: 64, height: 62), format: fmt).image { ctx in
            let cg = ctx.cgContext
            // Chips draw inside each card's rotated frame so they lean with
            // the card and the 64×62 canvas never widens (adjacent revealed
            // packs already sit close at the 60pt minimum gap).
            cg.saveGState()
            cg.translateBy(x: 20, y: 31); cg.rotate(by: -9 * .pi / 180)
            a.draw(in: CGRect(x: -19, y: -27, width: 38, height: 54))
            drawStickerChips(cg, card: pair[0], cardTopRight: CGPoint(x: 19, y: -27),
                             chip: 14, cardWidth: 38)
            cg.restoreGState()
            cg.saveGState()
            cg.translateBy(x: 44, y: 31); cg.rotate(by: 9 * .pi / 180)
            b.draw(in: CGRect(x: -19, y: -27, width: 38, height: 54))
            drawStickerChips(cg, card: pair[1], cardTopRight: CGPoint(x: 19, y: -27),
                             chip: 14, cardWidth: 38)
            cg.restoreGState()
        }
    }

    // MARK: - Edges

    private func bakeEdges(map: RunMapGraph, cleared: Set<Int>, pos: Int?, R: Int, height: CGFloat) -> UIImage {
        PixelTexture.image(size: CGSize(width: MapViewController.mapW, height: height)) { cg in
            func draw(_ a: CGPoint, _ b: CGPoint, active: Bool, done: Bool, fromId: Int?, toId: Int?) {
                let Q = cachedRouteControl(a, b, fromId: fromId, toId: toId)
                // Web .map-edge: base cream 0.3 < active cream 0.55 < done
                // phosphor 1; the signal dot (.map-dot) runs 0.3 / 0.7 / 1.
                let color = done ? CRT.phosphor
                    : CRT.cardFace.withAlphaComponent(active ? 0.55 : 0.3)
                cg.setStrokeColor(color.cgColor)
                cg.setLineWidth(4)
                cg.setLineDash(phase: 0, lengths: [8, 6])
                cg.move(to: a)
                cg.addQuadCurve(to: b, control: Q)
                cg.strokePath()
                // The small square signal dot at the curve's midpoint.
                cg.setLineDash(phase: 0, lengths: [])
                cg.setFillColor((done ? CRT.phosphor
                    : CRT.cardFace.withAlphaComponent(active ? 0.7 : 0.3)).cgColor)
                let dx = 0.25 * a.x + 0.5 * Q.x + 0.25 * b.x
                let dy = 0.25 * a.y + 0.5 * Q.y + 0.25 * b.y
                cg.fill(CGRect(x: dx - 2, y: dy - 2, width: 4, height: 4))
            }
            for n in map.nodes {
                let a = nodeXY(n, rows: R)
                for mid in n.next {
                    guard let m = map.byId[mid] else { continue }
                    draw(a, nodeXY(m, rows: R), active: n.id == pos,
                         done: cleared.contains(n.id) && cleared.contains(mid),
                         fromId: n.id, toId: mid)
                }
            }
            let homeXY = MapViewController.homeXY(rows: R)
            for id in map.row0 {
                guard let m = map.byId[id] else { continue }
                draw(homeXY, nodeXY(m, rows: R), active: pos == nil,
                     done: cleared.contains(id), fromId: nil, toId: id)
            }
        }
    }

    // MARK: - Position + camera

    private func avatarXY() -> CGPoint {
        guard let map = campaign.runMap else { return .zero }
        let R = map.totalRows
        guard let pos = campaign.nodePos, let n = map.byId[pos] else {
            return MapViewController.homeXY(rows: R)
        }
        return nodeXY(n, rows: R)
    }

    public func centerOnAvatar(animated: Bool) {
        let y = avatar.center.y - scroll.bounds.height / 2
        // The clamp includes the bottom inset, so at the home row the avatar
        // floats above the screen's bottom edge instead of pinning to it.
        let maxY = max(scrollLock,
                       scroll.contentSize.height + scroll.contentInset.bottom - scroll.bounds.height)
        scroll.setContentOffset(CGPoint(x: 0, y: min(maxY, max(scrollLock, y))), animated: animated)
    }

    /// One Pinky-tip credit per climb (see scrollViewDidScroll). The map view
    /// is rebuilt per run, so this resets exactly when a new climb starts.
    private var tipCountedThisRun = false

    public func scrollViewDidScroll(_ s: UIScrollView) {
        // One-speed parallax: the dot field trails the scroll.
        bgView.transform = CGAffineTransform(translationX: 0, y: s.contentOffset.y * 0.35)
        // The bottom quip is an EASTER EGG: invisible at the resting bottom,
        // fading in only as the player rubber-bands PAST it (v5.81).
        let restMax = s.contentSize.height + s.contentInset.bottom - s.bounds.height
        let over = s.contentOffset.y - max(0, restMax)
        eggLabel.alpha = min(1, max(0, over / 36))
        // UNLOCK2: finding the tip counts — but ONCE per climb, so the gate
        // rewards looking again on a new run rather than one long rubber-band.
        if eggLabel.alpha >= 1 {
            // ONE HINT PER CLIMB (v7.05): the round-robin cursor in
            // rollEggHint owns the sequencing now — nothing to remember here.
            eggShownThisPeek = true
            if !tipCountedThisRun {
                tipCountedThisRun = true
                if !campaign.isExhibition() { campaign.stats.bump("pinkyTipsSeen") }
            }
        } else if over <= 0, eggShownThisPeek {
            // The peek ended (egg fully hidden again): reload while nobody's
            // looking — the seeded roll returns this climb's SAME line.
            eggShownThisPeek = false
            rollEggHint()
        }
    }

    // MARK: - Node interaction

    /// LOOK, DON'T MOVE. Set while an offer is peeking the map behind itself:
    /// the map still scrolls (its touches pass through), but a node tap must
    /// not commit a move with a decision still open.
    public var travelBlocked = false

    private func nodeTapped(_ id: Int) {
        guard !traveling else { return }
        // v7.12: a tap answers with the node's help wherever it can't step —
        // a far/done/current node, or any node while an offer holds the map
        // — the deal board's and the fan view's tap/hold parity. The shell's
        // catcher dismisses it on the next tap anywhere. A LEGAL step still
        // commits on the first tap (its help stays a hold away).
        guard !travelBlocked, campaign.legalNextNodes().contains(where: { $0.id == id }) else {
            showNodeHelp(id)
            return
        }
        shell.hideHelp()
        Sound.shared.mapSelect()
        travel(to: id)
    }

    private func nodeLongPressed(_ id: Int) {
        guard !traveling else { return }
        // The DEBUG JUMP yields to help: it only fires with the debug flag on;
        // otherwise a hold shows the node's help (the web's 350ms hold →
        // mapNodeLabel, index.html:22513-22544).
        if debugJumpEnabled {
            _ = campaign.moveToNode(id)
            campaign.revealNode(id)
            render()
            centerOnAvatar(animated: true)
            return
        }
        showNodeHelp(id)
    }

    /// Hold-for-help on a node: the label from the same source the key rows
    /// use (the web's mapNodeLabel, index.html:27434-27455); a concealed
    /// mystery stays ???.
    private func showNodeHelp(_ id: Int) {
        guard let n = campaign.getNode(id) else { return }
        // The title NAMES the node — "Map node" said nothing you couldn't see
        // by looking at it, on every node type.
        let title: String
        switch n.type {
        case "mystery": title = "Mystery"
        case "boss":    title = "Boss"
        case "store":   title = "Shop"
        case "deal":    title = "Deal"
        case "pack":    title = "Pack"
        case "home":    title = "Home"
        case "pass":    title = "Trail"
        case "kowboy":  title = MysteryCast.kowboyName
        default:        title = "Card"
        }
        // A mystery says ONE thing: you don't know — unless Mystery Sight (or
        // the debug reveal) has already shown WHO is waiting (v7.18). v7.21:
        // a revealed character is NAMED, with a one-line read on the visit.
        let concealed = n.type == "mystery" || campaign.nodeHidden(n.id)
        if concealed, let who = campaign.mysteryRevealCharacter(n) {
            let help = Self.revealedCharacterHelp(who)
            shell.showHelp(title: help.title, body: help.body)
            return
        }
        // v7.20: a REVEALED pack whose cards carry stickers details them —
        // one CardInfo row per sticker, the same source the pile hold-help
        // and the pack reveal read. Generic: gated on the cards actually
        // carrying stickers, never on WHOSE pack it is.
        // v7.32: a +1 pickup (or an endless pair) whose card carries a
        // sticker details it the same way — icon, name, description per row.
        if !concealed, n.type == "pack" || n.type == "pickup" || n.type == "card",
           let rich = packStickerHelp(n) {
            shell.showHelp(title: title, attributedBody: rich)
            return
        }
        let body = concealed ? "Anything could be waiting" : nodeLabel(n)
        // Takes over the histogram band: a hold keeps it while the finger is
        // down, a tap (v7.12) keeps it until the next tap anywhere — the
        // same idiom as the deal board.
        shell.showHelp(title: title, body: body)
    }

    /// v7.21: a revealed mystery NAMES its character — the title is who is
    /// waiting, the body a one-line read on the visit. (Unrevealed mysteries
    /// keep "Anything could be waiting".)
    static func revealedCharacterHelp(_ who: String) -> (title: String, body: String) {
        switch who {
        case "joker":  return ("The Old Joker", "Sometimes good")
        case "queen":  return ("The Beheaded Queen", "Usually good")
        case "kowboy": return (MysteryCast.kowboyName, "Usually fun")
        default:       return ("Just a Two", "Usually bad")
        }
    }

    /// The node's one-line label, ported verbatim from the web's mapNodeLabel.
    private func nodeLabel(_ n: MapNode) -> String {
        switch n.type {
        case "pass": return "The trail passes through"
        case "mystery": return "Anything could be waiting"
        case "boss":
            let reward = Int(economy.dealFlat(stage: (n.phase ?? 0) + 1, rating: 3, isBoss: true))
            return "BOSS · full deck\(n.piles.map { " · \($0) piles" } ?? "") · reward \(reward) coins"
        case "deal":
            let rating = runMap.difficultyScore(targetD: n.targetD ?? 0, phaseIndex: n.phase, isBoss: false)
            let reward = Int(economy.dealFlat(stage: (n.phase ?? 0) + 1, rating: rating, isBoss: false))
            // v7.26 BLUBBERY: name the suits in play.
            // v7.35: the label says what the chip says — piles and danger.
            let danger = ["easy", "middling", "hard"][max(1, min(3, rating)) - 1]
            let piles = knownPiles(n).map { " · \($0) piles" } ?? ""
            if let suits = campaign.dealSuitsInPlay(n) {
                return "Deal · \(suits.joined()) in play · \(danger) · reward \(reward) coins"
            }
            return "Deal\(piles) · \(danger) · reward \(reward) coins"
        case "store": return "Shop"
        case "home": return "Home · mama ♥ is waiting"
        case "kowboy": return "Usually fun"
        case "pack":
            // A revealed +2 pack names its two exact cards (a Blank slot is a
            // Removal); sealed packs keep the hidden count.
            let cards = campaign.packNodeCards(n)
            if cards.count >= 2 {   // a revealed pair — or, under the v7.07 debug flag, a revealed +3
                return "\(cards.count) cards: " + cards.map(nodeCardName).joined(separator: " + ")
            }
            return "Pack · \((n.packCount ?? 3) * campaign.mapCardMultiplier(n)) cards · \(campaign.packSuits(for: n).joined()) (hidden)"
        default:
            if let card = campaign.nodeCard(n) ?? campaign.previewPickupCard(n) {
                if card.joker { return "★ Joker. Never a wrong guess" }
                if card.blank { return "∅ Purge. Purge a card from your deck" }
                // v7.31 ENDLESS: the doubled pickup names every card.
                let all = campaign.pickupNodeCards(n)
                if all.count >= 2 { return "\(all.count) cards: " + all.map(nodeCardName).joined(separator: " + ") }
            }
            return "A single card"
        }
    }

    private func nodeCardName(_ c: CardSpec) -> String {
        if c.blank { return "∅ Purge" }
        if c.joker { return "★ Joker" }
        let rank = DeckManager.ranks.first { $0.value == c.currentRank }?.label ?? "\(c.currentRank)"
        return "\(rank)\(c.suit)"
    }

    /// v7.20: the stickered-pack help body. Nil unless the pack is REVEALED
    /// (the same `count >= 2` gate `nodeLabel` uses — a sealed pack leaks
    /// nothing) AND at least one card carries a sticker (a stickerless pack
    /// keeps the one-line label). Each stickered card contributes one
    /// CardInfo row per worn sticker — `"7♥ — Quick Bury"` in the row's bold
    /// gold, then the registry descriptionMarkup (keywords stay tappable).
    /// Reuses CardInfo.rows verbatim, so previews/provenance and the name/
    /// description typography can never drift from the in-deal pile help.
    private func packStickerHelp(_ n: MapNode) -> NSAttributedString? {
        // v7.32: pickups read their own card set (one card, or the endless pair).
        let cards = n.type == "pack" ? campaign.packNodeCards(n) : campaign.pickupNodeCards(n)
        guard !cards.isEmpty, cards.contains(where: { !$0.stickers.isEmpty }) else { return nil }
        if n.type == "pack" { guard cards.count >= 2 else { return nil } }
        var rows: [CardInfo.Row] = []
        for c in cards {
            for r in CardInfo.rows(for: c) {
                // v7.30: the card leads, then the sticker's icon, then its name.
                rows.append(CardInfo.Row(name: r.name, color: r.color, desc: r.desc,
                                         icon: r.icon, prefix: "\(nodeCardName(c)) — "))
            }
        }
        return CardInfo.attributed(body: nodeLabel(n), rows: rows, alignment: .left)
    }

    /// Tap a legal node → glide over any pass points, ride each routed edge,
    /// then reveal (mystery) and hand arrival to the delegate.
    public func travel(to id: Int, escortedByOldJoker: Bool = false) {
        guard let map = campaign.runMap, let node = campaign.getNode(id) else { return }
        if escortedByOldJoker { beginEscort() }
        let fromId = campaign.nodePos
        let fromXY = avatarXY()
        let glide = passPath(to: id, from: fromId)
        let wasHidden = campaign.nodeHidden(id)
        // An escorted RIDE jumps several stops; every other move is a step.
        guard campaign.moveToNode(id, teleport: escortedByOldJoker) else {
            if escortedByOldJoker { endEscort {} }
            return
        }
        if wasHidden { campaign.revealNode(id) }
        for pid in glide { _ = campaign.markNodeCleared(pid) }
        let R = map.totalRows
        var legs: [(id: Int, xy: CGPoint)] = glide.compactMap { pid in
            map.byId[pid].map { (pid, nodeXY($0, rows: R)) }
        }
        legs.append((id, nodeXY(node, rows: R)))

        traveling = true
        var idx = 0
        var curId = fromId
        var curXY = fromXY
        func next() {
            if idx >= legs.count {
                traveling = false
                if self.escorted {
                    // He drops you at the door and keeps going.
                    self.endEscort { [weak self] in
                        guard let self else { return }
                        self.render(arrivedAt: id)
                        self.delegate?.mapArrived(at: node, on: self)
                    }
                    return
                }
                if wasHidden {
                    playMysteryReveal(id) { [weak self] in
                        guard let self else { return }
                        self.delegate?.mapArrived(at: node, on: self)
                    }
                } else {
                    render(arrivedAt: id)
                    delegate?.mapArrived(at: node, on: self)
                }
                return
            }
            let leg = legs[idx]; idx += 1
            let pId = curId, pXY = curXY
            curId = leg.id; curXY = leg.xy
            animateTravel(from: pXY, to: leg.xy, fromId: pId, toId: leg.id, completion: next)
        }
        next()
    }

    // MARK: - The Old Joker's ride

    /// He pulls up beside the character and leads from a step ahead.
    private func beginEscort() {
        escorted = true
        escort.image = ItemArt.oldJoker(scale: 3)
        escort.layer.magnificationFilter = .nearest
        escort.layer.minificationFilter = .nearest
        escort.sizeToFit()
        escort.bounds = CGRect(x: 0, y: 0, width: 42, height: 60)
        escort.center = CGPoint(x: avatar.center.x - 26, y: avatar.center.y - 10)
        escort.alpha = 0
        escort.transform = CGAffineTransform(translationX: -20, y: 0)
        avatar.superview?.insertSubview(escort, belowSubview: avatar)
        UIView.animate(withDuration: 0.28, delay: 0, options: [.curveEaseOut]) {
            self.escort.alpha = 1
            self.escort.transform = .identity
        }
        Sound.shared.mapHop()
    }

    /// Journey's end: he carries on off the top of the map, the character stays.
    private func endEscort(_ done: @escaping () -> Void) {
        escorted = false
        UIView.animate(withDuration: 0.42, delay: 0.10, options: [.curveEaseIn]) {
            self.escort.center = CGPoint(x: self.escort.center.x - 90,
                                         y: self.escort.center.y - 140)
            self.escort.alpha = 0
        } completion: { _ in
            self.escort.removeFromSuperview()
            self.escort.transform = .identity
            done()
        }
    }

    /// Ride the escort along with the character, one leg at a time.
    private func animateEscort(to point: CGPoint, over duration: TimeInterval) {
        guard escorted, escort.superview != nil else { return }
        UIView.animate(withDuration: duration, delay: 0, options: [.curveEaseInOut]) {
            // A step ahead and a little above — he is leading, not following.
            self.escort.center = CGPoint(x: point.x - 26, y: point.y - 10)
        }
    }

    private func passPath(to targetId: Int, from fromId: Int?) -> [Int] {
        guard let map = campaign.runMap else { return [] }
        let startIds = fromId == nil ? map.row0 : (map.byId[fromId!]?.next ?? [])
        if startIds.contains(targetId) { return [] }
        for pid in startIds {
            var path: [Int] = []
            var cur = map.byId[pid]
            while let c = cur, c.type == "pass" {
                path.append(c.id)
                if c.next.contains(targetId) { return path }
                cur = c.next.count == 1 ? map.byId[c.next[0]] : nil
            }
        }
        return []
    }

    /// The 420ms hop along the routed curve; the spotlight glides the same
    /// curve without the hop.
    private func animateTravel(from: CGPoint, to: CGPoint, fromId: Int?, toId: Int?,
                               completion: @escaping () -> Void) {
        let Q = routeControl(from, to, fromId: fromId, toId: toId)
        var hopPts: [CGPoint] = []
        var glidePts: [CGPoint] = []
        for i in 0...12 {
            let t = CGFloat(i) / 12, it = 1 - t
            let px = it * it * from.x + 2 * it * t * Q.x + t * t * to.x
            let py = it * it * from.y + 2 * it * t * Q.y + t * t * to.y
            hopPts.append(CGPoint(x: px, y: py - sin(t * .pi) * 4))
            glidePts.append(CGPoint(x: px, y: py))
        }
        avatar.walkBounce(on: true)
        Sound.shared.mapHop()   // one small footstep per leg
        let anim = CAKeyframeAnimation(keyPath: "position")
        anim.values = hopPts.map { NSValue(cgPoint: $0) }
        anim.duration = 0.42
        anim.timingFunction = CAMediaTimingFunction(controlPoints: 0.4, 0.05, 0.3, 1)
        avatar.layer.add(anim, forKey: "travel")
        let spotAnim = CAKeyframeAnimation(keyPath: "position")
        spotAnim.values = glidePts.map { NSValue(cgPoint: $0) }
        spotAnim.duration = 0.42
        spotAnim.timingFunction = anim.timingFunction
        spotView.layer.add(spotAnim, forKey: "travel")
        avatar.center = to
        spotView.center = to
        animateEscort(to: to, over: 0.42)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.44) { [weak self] in
            self?.avatar.walkBounce(on: false)
            completion()
        }
        // Keep the camera with the character ONLY when it climbs near the top
        // of the viewport — mid-screen hops leave the scroll where it is, so
        // the map doesn't lurch under the player's finger every step (v5.82).
        let margin = scroll.bounds.height * 0.42
        let screenY = to.y - scroll.contentOffset.y
        if screenY < margin {
            let targetY = to.y - margin
            let maxY = max(scrollLock, scroll.contentSize.height - scroll.bounds.height)
            let clamped = min(maxY, max(scrollLock, targetY))
            scroll.setContentOffset(CGPoint(x: 0, y: clamped), animated: true)
        } else if screenY > scroll.bounds.height - 60 {
            // Fell out of view at the bottom (can happen on a restore) —
            // bring it back just inside.
            let targetY = to.y - scroll.bounds.height + 60
            let clamped = min(max(scrollLock, scroll.contentSize.height - scroll.bounds.height),
                              max(scrollLock, targetY))
            scroll.setContentOffset(CGPoint(x: 0, y: clamped), animated: true)
        }
    }

    /// The mystery reveal pop: the "?" flips in from small + tilted, holds a
    /// beat so the surprise reads, then continues.
    private func playMysteryReveal(_ id: Int, completion: @escaping () -> Void) {
        render()
        guard let v = nodeViews[id] else { completion(); return }
        v.transform = CGAffineTransform(scaleX: 0.3, y: 0.3).rotated(by: -12 * .pi / 180)
        UIView.animate(withDuration: 0.36, delay: 0, usingSpringWithDamping: 0.6,
                       initialSpringVelocity: 0.4) {
            v.transform = .identity
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.72, execute: completion)
    }

    /// Fly collected card(s) into the character: bounce, tick the badge up.
    public func collectCards(_ cards: [CardSpec], completion: (() -> Void)? = nil) {
        let total = campaign.deckSize()
        var shown = max(0, total - cards.count)
        avatar.setCount(shown)
        avatar.collectBounce()
        if !cards.isEmpty { Sound.shared.mapCollect(); Feel.impact(.light) }   // v7.35: a pickup is felt
        let toPt = avatar.center
        for (i, card) in cards.prefix(5).enumerated() {
            let img = UIImageView(image: CardArt.image(CardArt.Face(card), scale: .half))
            img.bounds = CGRect(x: 0, y: 0, width: 24, height: 33)
            img.contentMode = .scaleAspectFit
            UIFly.fly(img, in: track, from: CGPoint(x: toPt.x, y: toPt.y + 18), to: toPt,
                      duration: 0.3, delay: Double(i) * 0.07, startScale: 0.65) { [weak self] in
                shown = min(total, shown + 1)
                self?.avatar.setCount(shown)
                self?.avatar.bumpBadge()
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3 + Double(min(cards.count, 5)) * 0.07 + 0.2) {
            completion?()
        }
    }

    // MARK: - Map key

    private func toggleKey() {
        if let k = keyPanel { k.removeFromSuperview(); keyPanel = nil; return }
        let panel = PixelPanelView(face: CRT.feltMid, border: CRT.ink)
        // LIVE rows (web renderMapKey, index.html:27467-27493): real nodes from
        // this run's map where it has them — the deal/boss art then carries the
        // true reward chip and the pack its real count. Stand-ins only when a
        // type is absent from this run.
        let nodes = campaign.runMap?.nodes ?? []
        let dealNode = nodes.first { $0.type == "deal" }
        let bossNode = nodes.first { $0.type == "boss" }
        // The Pack row teaches SEALED packs — a genuine 3+ (a live 2-pack
        // renders two faces, not the stack art).
        let packNode = nodes.first { $0.type == "pack" && ($0.packCount ?? 3) >= 3 }
        let cardNode = nodes.first {
            $0.type == "pickup" && (campaign.nodeCard($0).map { !$0.joker && !$0.blank } ?? false)
        }
        // COMPACT: icon + name only, hugging the RIGHT edge under the ?
        // button — the old centred 300pt panel with two-line blurbs sat on
        // top of the map it was meant to explain.
        let rows: [(UIImage, String)] = [
            (dealNode.map { composeDeal($0, big: false) } ?? MapArt.synapseCluster(big: false), "Deal"),
            (bossNode.map { composeDeal($0, big: true) } ?? MapArt.synapseCluster(big: true), "Boss"),
            (MapArt.shopStall(), "Shop"),
            (packNode.map { composePackStack($0) } ?? MapArt.packStack(deckId: campaign.deckId), "Pack"),
            (cardNode.flatMap { campaign.nodeCard($0) }.map { CardArt.image(CardArt.Face($0), scale: .half) }
                ?? CardArt.image(CardArt.Face(label: "7", suit: "♦", kind: .normal), scale: .half),
             "Card"),
            (MapArt.mysteryCard(open: false), "Mystery"),
            (MapArt.homeHut(mama: true), "Home"),
        ]
        let panelW: CGFloat = 128
        var y: CGFloat = 10
        for (img, name) in rows {
            let iv = UIImageView(image: img)
            iv.contentMode = .scaleAspectFit
            iv.layer.magnificationFilter = .nearest
            // The key rows are SHRUNK into a fixed box, so it is the
            // MINification filter that matters here — the default trilinear
            // blurred the "?" glyph and every other node icon in the legend.
            iv.layer.minificationFilter = .nearest
            iv.frame = CGRect(x: 10, y: y, width: 34, height: 32)
            panel.addSubview(iv)
            let nameL = CRTKit.label(name, size: 16, color: CRT.cardFace)
            nameL.frame = CGRect(x: 52, y: y + 7, width: panelW - 58, height: 18)
            panel.addSubview(nameL)
            y += 38
        }
        panel.frame = CGRect(x: view.bounds.width - panelW - 8,
                             y: TopShellView.height(safeTop: view.safeAreaInsets.top) + 46,
                             width: panelW, height: y + 6)
        view.insertSubview(panel, belowSubview: crt)
        keyPanel = panel
        let tap = UITapGestureRecognizer(target: self, action: #selector(closeKey))
        panel.addGestureRecognizer(tap)
    }

    @objc private func closeKey() {
        keyPanel?.removeFromSuperview()
        keyPanel = nil
    }

    // MARK: - Egg lines (verbatim)

    // The hint lines moved to tutorial.js `mapHints` (v6.40) — edit them there.
}

// MARK: - Node view

/// One node plaque: baked art + the state chrome (gold legal ring with its
/// compositor-only pulse, phosphor here ring + glow, the done ✓, far/done dim).
final class MapNodeView: UIView {
    enum State { case far, legal, here, done }

    let id: Int
    private let art = UIImageView()
    private let ringDim = CALayer()
    private let ringBright = CALayer()
    private var check: UILabel?
    var onTap: ((Int) -> Void)?
    var onLongPress: ((Int) -> Void)?
    var onLongPressEnded: (() -> Void)?
    private var state: State = .far

    init(id: Int) {
        self.id = id
        super.init(frame: CGRect(x: 0, y: 0, width: 60, height: 60))
        art.contentMode = .center
        art.layer.magnificationFilter = .nearest
        addSubview(art)
        ringDim.borderColor = CRT.gold.cgColor
        ringBright.borderColor = CRT.gold.cgColor
        ringDim.isHidden = true
        ringBright.isHidden = true
        layer.addSublayer(ringDim)
        layer.addSublayer(ringBright)
        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped))
        addGestureRecognizer(tap)
        let long = UILongPressGestureRecognizer(target: self, action: #selector(pressed(_:)))
        long.minimumPressDuration = 0.5
        addGestureRecognizer(long)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not supported") }

    @objc private func tapped() { onTap?(id) }
    @objc private func pressed(_ g: UILongPressGestureRecognizer) {
        switch g.state {
        case .began: onLongPress?(id)
        case .ended, .cancelled, .failed: onLongPressEnded?()
        default: break
        }
    }

    func configure(art image: UIImage, state: State, hidden: Bool, interactive: Bool) {
        self.state = state
        let size = image.size
        bounds = CGRect(x: 0, y: 0, width: max(44, size.width), height: max(44, size.height))
        art.image = image
        art.frame = bounds
        isUserInteractionEnabled = interactive

        // far/done recede; here pops.
        switch state {
        case .far, .done: alpha = 0.5
        case .legal: alpha = 1
        case .here: alpha = 1
        }
        transform = state == .here ? CGAffineTransform(scaleX: 1.1, y: 1.1) : .identity

        // Rings — kept snug to the plaque so neighbours' rings keep clear air.
        let inset: CGFloat = state == .here ? -6 : -5
        let color = state == .here ? CRT.phosphor : CRT.gold
        ringDim.frame = bounds.insetBy(dx: inset, dy: inset)
        ringBright.frame = bounds.insetBy(dx: inset, dy: inset)
        ringDim.borderColor = color.withAlphaComponent(state == .here ? 1 : 0.5).cgColor
        ringBright.borderColor = color.cgColor
        ringDim.borderWidth = state == .here ? 3 : 2
        ringBright.borderWidth = state == .here ? 4 : 3
        let showRing = state == .legal || state == .here
        ringDim.isHidden = !showRing
        ringBright.isHidden = !showRing
        ringBright.removeAnimation(forKey: "pulse")
        if showRing {
            // The web's pmPulseFade: opacity 0↔1, compositor-only.
            let a = CABasicAnimation(keyPath: "opacity")
            a.fromValue = 0; a.toValue = 1
            a.duration = state == .here ? 0.8 : 0.7
            a.autoreverses = true
            a.repeatCount = .infinity
            a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            ringBright.add(a, forKey: "pulse")
        }

        // Done ✓ chip.
        if state == .done {
            if check == nil {
                let c = CRTKit.label("✓", size: 16, color: CRT.phosphor)
                c.backgroundColor = CRT.ink
                c.textAlignment = .center
                addSubview(c)
                check = c
            }
            check?.frame = CGRect(x: bounds.width - 12, y: -8, width: 18, height: 18)
            check?.isHidden = false
        } else {
            check?.isHidden = true
        }
    }

    /// The arrival pop: the marker "lands" on the node it just travelled to.
    func playArrive() {
        Sound.shared.mapArrive()
        transform = CGAffineTransform(translationX: 0, y: 22).scaledBy(x: 0.7, y: 0.7)
        alpha = 0.6
        UIView.animate(withDuration: 0.42, delay: 0, usingSpringWithDamping: 0.55,
                       initialSpringVelocity: 0.5) {
            self.transform = CGAffineTransform(scaleX: 1.1, y: 1.1)
            self.alpha = 1
        }
    }
}

// MARK: - Avatar

/// The traveling character box: the deck character sprite + the live deck-count
/// badge, with blink, worried/happy moods, the walk bounce and collect pop.
final class MapAvatarView: UIView {
    private let sprite = UIImageView()
    private let badge = UILabel()
    private var deckId = "pink"
    private var tier = "regular"
    private var worried = false
    /// Pinky BEFORE his first won climb: he hasn't found Mamma yet, and it
    /// shows. Sad replaces idle on the walk until a climb is won with him.
    private var melancholy = false
    private var blinkTimer: Timer?

    init() {
        super.init(frame: CGRect(x: 0, y: 0, width: 44, height: 48))
        sprite.contentMode = .scaleAspectFit
        sprite.layer.magnificationFilter = .nearest
        // v6.68: 32→40pt (+25%) so the traveller reads at a glance. Grown
        // UPWARD only — the foot line stays at y 32, so the bigger sprite
        // covers no more of the node badge below than the old one did.
        sprite.frame = CGRect(x: 2, y: -8, width: 40, height: 40)
        addSubview(sprite)
        badge.font = CRT.Font.of(16)
        badge.textColor = CRT.ink
        badge.backgroundColor = CRT.gold
        badge.textAlignment = .center
        badge.layer.borderColor = CRT.ink.cgColor
        badge.layer.borderWidth = 2
        badge.frame = CGRect(x: 8, y: 32, width: 28, height: 16)
        // v6.52: the walking Pinky carries NO deck count — the top-right
        // shell Pinky already shows it, and two counts read as two numbers.
        // The badge stays wired (collect pops still bump it) but hidden.
        badge.isHidden = true
        addSubview(badge)
        isUserInteractionEnabled = false
        let t = Timer.scheduledTimer(withTimeInterval: 4.2, repeats: true) { [weak self] _ in
            self?.blink()
        }
        blinkTimer = t
        t.tolerance = 1.5
        // IDLE SWAY (v6.52): a slow compositor-only bob so the traveller
        // draws the eye — one CABasicAnimation, zero per-frame work (§10).
        let bob = CABasicAnimation(keyPath: "transform.translation.y")
        bob.fromValue = 0; bob.toValue = -3
        bob.duration = 1.4
        bob.autoreverses = true
        bob.repeatCount = .infinity
        bob.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        sprite.layer.add(bob, forKey: "idleBob")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not supported") }

    deinit { blinkTimer?.invalidate() }

    func configure(deckId: String, tier: String, melancholy: Bool = false) {
        self.deckId = deckId
        self.tier = tier
        self.melancholy = melancholy
        refresh()
    }

    func setCount(_ n: Int) { badge.text = "\(n)" }

    func setWorried(_ w: Bool) {
        guard w != worried else { return }
        worried = w
        refresh()
    }

    private func refresh() {
        sprite.image = DeckCharacter.image(deckId: deckId,
                                           mood: (worried || melancholy) ? .sad : .idle,
                                           scale: 2, tier: tier)
    }

    private func blink() {
        sprite.image = DeckCharacter.image(deckId: deckId, mood: .blink, scale: 2, tier: tier)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in self?.refresh() }
    }

    func bumpBadge() {
        badge.transform = CGAffineTransform(scaleX: 1.3, y: 1.3)
        UIView.animate(withDuration: 0.18) { self.badge.transform = .identity }
    }

    func collectBounce() {
        sprite.image = DeckCharacter.image(deckId: deckId, mood: .happy, scale: 2, tier: tier)
        transform = CGAffineTransform(scaleX: 1.15, y: 1.15)
        UIView.animate(withDuration: 0.3, delay: 0, usingSpringWithDamping: 0.5,
                       initialSpringVelocity: 0.4) { self.transform = .identity }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.88) { [weak self] in self?.refresh() }
    }

    func walkBounce(on: Bool) {
        if on {
            let a = CABasicAnimation(keyPath: "transform.rotation.z")
            a.fromValue = -0.06; a.toValue = 0.06
            a.duration = 0.12
            a.autoreverses = true
            a.repeatCount = .infinity
            sprite.layer.add(a, forKey: "walk")
        } else {
            sprite.layer.removeAnimation(forKey: "walk")
        }
    }
}
