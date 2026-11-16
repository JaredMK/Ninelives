import SpriteKit
import GameCore

/// §4 Buttons — the pixel button recipe, every state.
///
/// Rest: 2px ink border + 4px hard shadow, face color per role.
/// Pressed: translate(2px, 2px) + shadow 2px — the button "sinks" one step.
/// Disabled: felt-mid face, 45% text, shadow 2px, no glow.
public final class PixelButton: SKNode {

    public enum Role {
        case cta            // phosphor fill, ink text — the loudest thing on screen
        case ctaOutline     // deep felt face, phosphor text + glow (Same, ready)
        case charged        // deep felt, phosphor border + text + glow (Same, charged)
        case gold           // deep felt face, gold text + border
        case danger         // suit-red face
        case plain          // felt mid face, cream text
        case ink            // ink face, cream text — the BLACK call (v7.18)
    }

    public let id: String
    public private(set) var isEnabled = true
    public private(set) var isPressed = false
    private var role: Role
    private var title: String
    private var boxSize: CGSize
    private let bg = SKSpriteNode()
    private var label: SKSpriteNode?
    private let fontSize: CGFloat
    /// CALL THE SUIT (v7.19): a per-button text colour that outranks the
    /// role's — the four suit slabs tint their glyph by suit (CRT.suitColor)
    /// on the shared plain face. Nil = the role's text colour, as ever.
    /// Ignored while disabled (a greyed-out slab reads disabled, not suited).
    public var titleColorOverride: UIColor? { didSet { if titleColorOverride !== oldValue { redraw() } } }
    /// v7.33 ODDS ON THE RAIL: a second line under the title (the call's
    /// chance, "56%"). nil = the title sits centred, as before.
    public var subtitle: String? { didSet { if subtitle != oldValue { redraw() } } }
    public var subtitleColor: UIColor? { didSet { if subtitleColor !== oldValue, subtitle != nil { redraw() } } }
    private var subLabel: SKSpriteNode?

    public init(id: String, title: String, size: CGSize, role: Role = .plain, fontSize: CGFloat = 20) {
        self.id = id; self.title = title; self.boxSize = size; self.role = role; self.fontSize = fontSize
        super.init()
        bg.anchorPoint = CGPoint(x: 0, y: 1)
        bg.zPosition = 0
        addChild(bg)
        zPosition = Layer.chrome
        redraw()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not supported") }

    public var frameSize: CGSize { boxSize }
    public var currentRole: Role { role }

    public func setRole(_ r: Role) { guard r != role else { return }; role = r; redraw() }
    public func setTitle(_ t: String) { guard t != title else { return }; title = t; redraw() }
    public func setEnabled(_ on: Bool) { guard on != isEnabled else { return }; isEnabled = on; redraw() }
    public func resize(_ s: CGSize) { guard s != boxSize else { return }; boxSize = s; redraw() }

    public func setPressed(_ on: Bool) {
        guard on != isPressed, isEnabled else { return }
        isPressed = on
        redraw()
    }

    private func redraw() {
        var (face, text, border, glow): (UIColor, UIColor, UIColor, Bool)
        if !isEnabled {
            (face, text, border, glow) = (CRT.feltMid, CRT.disabledText, CRT.ink, false)
        } else {
            switch role {
            case .cta:        (face, text, border, glow) = (CRT.phosphor, CRT.ink, CRT.ink, false)
            case .ctaOutline: (face, text, border, glow) = (CRT.feltDeep, CRT.phosphor, CRT.ink, true)
            case .charged:    (face, text, border, glow) = (CRT.feltDeep, CRT.phosphor, CRT.phosphor, true)
            case .gold:       (face, text, border, glow) = (CRT.feltDeep, CRT.gold, CRT.gold, false)
            case .danger:     (face, text, border, glow) = (CRT.suitRed, CRT.cardFace, CRT.ink, false)
            case .plain:      (face, text, border, glow) = (CRT.feltMid, CRT.cardFace, CRT.ink, false)
            case .ink:        (face, text, border, glow) = (CRT.ink, CRT.cardFace, CRT.cardFace, false)
            }
            if let over = titleColorOverride { text = over }   // v7.19: the suit slabs
        }
        // Disabled and pressed both halve the shadow.
        let shadow: CGFloat = (!isEnabled || isPressed) ? CRT.pressSink : CRT.shadowOffset
        let tex = PixelTexture.panel(size: boxSize, face: face, border: border, shadowOffset: shadow)
        bg.texture = tex
        bg.size = tex.size()

        label?.removeFromParent()
        // v7.25: a title wider than the face steps down (INSIDE / OUTSIDE on
        // the narrow rail slabs) — never below the 14pt type floor.
        var fs = fontSize
        var l = PixelTexture.label(title, size: fs, color: text, glow: glow)
        while l.size.width > boxSize.width - 6, fs > 14 {
            fs = max(14, fs - 2)
            l = PixelTexture.label(title, size: fs, color: text, glow: glow)
        }
        l.zPosition = 1
        addChild(l)
        label = l

        // v7.33: the subtitle (a call's chance) — the title lifts to make room.
        subLabel?.removeFromParent(); subLabel = nil
        var titleY = -boxSize.height / 2
        var subY: CGFloat = 0
        if let subtitle {
            let sl = PixelTexture.label(subtitle, size: 18,
                                        color: isEnabled ? (subtitleColor ?? text) : CRT.disabledText)
            sl.zPosition = 1
            addChild(sl)
            subLabel = sl
            titleY = -boxSize.height / 2 + 13
            subY = -boxSize.height / 2 - 15
        }

        // Pressed sinks the whole button one pixel step (the shadow already halved).
        let sink: CGFloat = isPressed && isEnabled ? CRT.pressSink : 0
        bg.position = CGPoint(x: sink, y: -sink)
        label?.position = CGPoint(x: boxSize.width / 2 + sink, y: titleY - sink)
        subLabel?.position = CGPoint(x: boxSize.width / 2 + sink, y: subY - sink)
    }

    /// Hit box in this node's parent space.
    public func contains(scenePoint p: CGPoint) -> Bool {
        guard let parent else { return false }
        let local = parent.convert(p, from: scene ?? parent)
        let r = CGRect(x: position.x, y: position.y - boxSize.height,
                       width: boxSize.width, height: boxSize.height)
        return r.insetBy(dx: -6, dy: -6).contains(local)   // a forgiving thumb target
    }
}

/// The deal-status glance row, matching the web exactly:
/// `REWARD +N · SCORE A×B` — the reward's +N in PHOSPHOR, the score PRODUCT
/// (alive piles × smallest pile) in GOLD with the × form.
public final class RewardLine: SKNode {
    private var content = SKNode()
    public override init() { super.init(); addChild(content); zPosition = Layer.chrome }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("not supported") }

    public func sync(base: Double, bonus: Double, alive: Int, minAlive: Int, width: CGFloat) {
        content.removeAllChildren()
        // BASE + BONUS, shown apart. Summed into one number, the line couldn't
        // show a sticker or Pillar PAYING you — it just ticked up with no
        // visible cause. Split, the deal opens "4 + 0" and the second figure
        // is visibly what your build is earning you.
        var parts: [(String, UIColor, Bool)] = [
            ("REWARD ", CRT.muted, false),
            ("\(Int(base))", CRT.phosphor, true),
            (" + ", CRT.muted, false),
            ("\(Int(max(0, bonus)))", bonus > 0 ? CRT.gold : CRT.muted, bonus > 0),
        ]
        // A NEGATIVE bonus (a leech taking coins) is its own red term — it is
        // not a smaller bonus, it is money going the other way.
        if bonus < 0 { parts.append((" \(Int(bonus))", CRT.suitRed, false)) }
        parts.append(("  ·  SCORE ", CRT.muted, false))
        parts.append(("\(alive)×\(minAlive)", CRT.gold, false))
        var total: CGFloat = 0
        var nodes: [SKSpriteNode] = []
        for (t, c, glow) in parts where !t.isEmpty {
            // 15/18 → 18/22 (router batch 2): the two numbers the player
            // plays FOR were the smallest text over the board.
            let n = PixelTexture.label(t, size: t.contains("×") ? 22 : 18, color: c, glow: glow)
            n.anchorPoint = CGPoint(x: 0, y: 0.5)
            nodes.append(n); total += n.size.width
        }
        var x = (width - total) / 2
        for n in nodes { n.position = CGPoint(x: x, y: 0); content.addChild(n); x += n.size.width }
    }

    /// RED OR BLACK (v7.18): `PAYOUT N · LARGEST PILE` — the one figure the
    /// Kowboy's game pays, in phosphor; no bonus term, no score product.
    public func syncRedOrBlack(largest: Int, width: CGFloat) {
        content.removeAllChildren()
        let parts: [(String, UIColor, Bool)] = [
            ("PAYOUT ", CRT.muted, false),
            ("\(largest)", CRT.phosphor, true),
            ("  ·  2ND BIGGEST PILE", CRT.muted, false),   // v7.32
        ]
        var total: CGFloat = 0
        var nodes: [SKSpriteNode] = []
        for (t, c, glow) in parts {
            let n = PixelTexture.label(t, size: 18, color: c, glow: glow)
            n.anchorPoint = CGPoint(x: 0, y: 0.5)
            nodes.append(n); total += n.size.width
        }
        var x = (width - total) / 2
        for n in nodes { n.position = CGPoint(x: x, y: 0); content.addChild(n); x += n.size.width }
    }

    /// THE KOWBOY's TABLE GAMES (v7.25): `WON N · +N COINS` — the running
    /// tally is the whole scoreboard (hands won / right calls).
    public func syncTable(wins: Int, unit: String, coins: Int, width: CGFloat) {
        content.removeAllChildren()
        let parts: [(String, UIColor, Bool)] = [
            ("\(unit) ", CRT.muted, false),
            ("\(wins)", CRT.phosphor, true),
            ("  ·  +\(coins) COINS", coins > 0 ? CRT.gold : CRT.muted, coins > 0),
        ]
        var total: CGFloat = 0
        var nodes: [SKSpriteNode] = []
        for (t, c, glow) in parts {
            let n = PixelTexture.label(t, size: 18, color: c, glow: glow)
            n.anchorPoint = CGPoint(x: 0, y: 0.5)
            nodes.append(n); total += n.size.width
        }
        var x = (width - total) / 2
        for n in nodes { n.position = CGPoint(x: x, y: 0); content.addChild(n); x += n.size.width }
    }

    /// THE STANDOFF (v7.19): `KILLS — YOU N · KOWBOY M (FIRST TO L LOSES)` —
    /// the duel's scoreboard; the side nearing the limit reads in red.
    public func syncStandoff(player: Int, kowboy: Int, limit: Int, width: CGFloat) {
        content.removeAllChildren()
        let parts: [(String, UIColor, Bool)] = [
            ("KILLS  YOU ", CRT.muted, false),
            ("\(player)", player >= limit - 1 ? CRT.suitRed : CRT.phosphor, true),
            ("  ·  KOWBOY ", CRT.muted, false),
            ("\(kowboy)", kowboy >= limit - 1 ? CRT.suitRed : CRT.gold, true),
            ("  ·  FIRST TO \(limit) LOSES", CRT.muted, false),
        ]
        var total: CGFloat = 0
        var nodes: [SKSpriteNode] = []
        for (t, c, glow) in parts {
            let n = PixelTexture.label(t, size: 18, color: c, glow: glow)
            n.anchorPoint = CGPoint(x: 0, y: 0.5)
            nodes.append(n); total += n.size.width
        }
        var x = (width - total) / 2
        for n in nodes { n.position = CGPoint(x: x, y: 0); content.addChild(n); x += n.size.width }
    }

    /// CALL THE SUIT (v7.19): `PAYOUT N · M× LARGEST PILE` — Red or Black's
    /// one figure with the multiplier named; no bonus term, no score product.
    public func syncCallTheSuit(payout: Int, mult: Int, width: CGFloat) {
        content.removeAllChildren()
        let parts: [(String, UIColor, Bool)] = [
            ("PAYOUT ", CRT.muted, false),
            ("\(payout)", CRT.phosphor, true),
            ("  ·  \(mult)× LARGEST PILE", CRT.muted, false),
        ]
        var total: CGFloat = 0
        var nodes: [SKSpriteNode] = []
        for (t, c, glow) in parts {
            let n = PixelTexture.label(t, size: 18, color: c, glow: glow)
            n.anchorPoint = CGPoint(x: 0, y: 0.5)
            nodes.append(n); total += n.size.width
        }
        var x = (width - total) / 2
        for n in nodes { n.position = CGPoint(x: x, y: 0); content.addChild(n); x += n.size.width }
    }
}
