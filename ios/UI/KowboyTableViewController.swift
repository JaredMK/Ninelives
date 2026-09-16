import UIKit
import GameCore

/// THE KOWBOY's TABLE (v7.23) — BLACKJACK and INSIDE OR OUTSIDE play here,
/// not on the deal board: no piles, no rail, his portrait over the felt and
/// the cards between you. One shell, two games. The MODEL owns the rules
/// (GameCore); this drives it and reports the finish to the flow, which pays
/// out, clears the node and checkpoints (the finish* contract his deal-games
/// keep: nothing durable, no stats, no score).
final class KowboyTableViewController: UIViewController {
    enum Game {
        case blackjack(KowboyBlackjack)
        case inOut(KowboyInOut)
    }

    private let campaign: CampaignState
    private var game: Game
    /// Fires after every state change — the flow checkpoints the table.
    var onChange: (() -> Void)?
    /// Fires once when the game is over — the flow runs the finish contract.
    var onFinished: (() -> Void)?

    private let panel = PixelPanelView(face: CRT.feltMid, border: CRT.gold, shadowOffsetPx: 4)
    private let titleLabel = UILabel()
    private let purseLabel = UILabel()
    private let dealerRow = UIStackView()
    private let playerRow = UIStackView()
    private let readout = UILabel()
    private let buttonsRow = UIStackView()
    private var betDraft = 0
    private var busy = false

    init(campaign: CampaignState, game: Game) {
        self.campaign = campaign
        self.game = game
        if case .blackjack = game {
            betDraft = max(1, min(5, campaign.getCoins()))
        }
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .overFullScreen
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor.black.withAlphaComponent(0.55)
        let w: CGFloat = 340
        panel.frame = CGRect(x: (view.bounds.width - w) / 2, y: 0, width: w, height: 100)
        panel.frame.origin.y = max(view.safeAreaInsets.top + 40, (view.bounds.height - 430) / 2)
        view.addSubview(panel)

        let art = UIImageView(image: ItemArt.kowboy(scale: 4))
        art.contentMode = .scaleAspectFit
        art.layer.magnificationFilter = .nearest
        art.frame = CGRect(x: (w - 72) / 2, y: 10, width: 72, height: 72)
        panel.addSubview(art)

        titleLabel.frame = CGRect(x: 10, y: 84, width: w - 20, height: 22)
        titleLabel.textAlignment = .center
        panel.addSubview(titleLabel)

        purseLabel.frame = CGRect(x: 10, y: 108, width: w - 20, height: 18)
        purseLabel.textAlignment = .center
        panel.addSubview(purseLabel)

        for row in [dealerRow, playerRow] {
            row.axis = .horizontal
            row.alignment = .center
            row.spacing = -14   // the cards overlap like a hand
            row.distribution = .fill   // sized to the hand (centreHands), never spread edge to edge
            panel.addSubview(row)
        }
        dealerRow.frame = CGRect(x: 16, y: 132, width: w - 32, height: 100)
        playerRow.frame = CGRect(x: 16, y: 238, width: w - 32, height: 100)

        readout.frame = CGRect(x: 10, y: 344, width: w - 20, height: 20)
        readout.textAlignment = .center
        panel.addSubview(readout)

        buttonsRow.axis = .horizontal
        buttonsRow.spacing = 10
        buttonsRow.distribution = .fillEqually
        buttonsRow.frame = CGRect(x: 16, y: 372, width: w - 32, height: 44)
        panel.addSubview(buttonsRow)

        // Grow the panel to fit its content exactly (the fixed shell rule).
        panel.frame.size.height = 372 + 44 + 14
        render()
    }

    // MARK: - Rendering

    private func render() {
        titleLabel.attributedText = CRTKit.attributed(
            isBlackjack ? "BLACKJACK" : "INSIDE OR OUTSIDE",
            size: 16, color: CRT.gold, display: true)
        purseLabel.attributedText = CRTKit.attributed(purseText(), size: 14, color: CRT.cardFace)
        rebuildHands()
        rebuildButtons()
    }

    private var isBlackjack: Bool { if case .blackjack = game { return true }; return false }

    private func purseText() -> String {
        switch game {
        case .blackjack(let g):
            switch g.phase {
            case .betting: return "Purse ◉\(campaign.getCoins()) — your bet: ◉\(betDraft)"
            case .player, .dealer:
                return "Bet ◉\(g.bet) · You: \(g.playerValue) · Him: \(g.dealerVisibleValue)\(g.holeRevealed ? "" : " +?")"
            case .done:
                switch g.result {
                case .win: return "You take ◉\(g.bet)"
                case .push: return "Push — ◉\(g.bet) rides back"
                case .lose: return "He takes ◉\(g.bet)"
                case nil: return ""
                }
            }
        case .inOut(let g):
            return "Purse ◉\(campaign.getCoins()) · the chain pays ◉\(g.earned)"
        }
    }

    private func cardImage(_ spec: CardSpec) -> UIImage {
        CardArt.image(CardArt.Face(spec), scale: .three)
    }

    /// A hand sits CENTRED: the row shrinks to its cards (overlap included)
    /// and re-centres in the panel, so two cards read as a pair, not as two
    /// posts at the panel's edges.
    private func centreHands() {
        let w = panel.frame.width
        for (row, y) in [(dealerRow, CGFloat(132)), (playerRow, CGFloat(238))] {
            let widths = row.arrangedSubviews.map { $0.frame.width }
            let total = widths.reduce(0, +) + row.spacing * CGFloat(max(0, widths.count - 1))
            let rw = max(0, min(w - 32, total))
            row.frame = CGRect(x: ((w - rw) / 2).rounded(), y: y, width: rw, height: 100)
        }
    }

    private func rebuildHands() {
        for row in [dealerRow, playerRow] { row.arrangedSubviews.forEach { $0.removeFromSuperview() } }
        defer { centreHands() }
        switch game {
        case .blackjack(let g):
            // His hand first (the hole card face-down until the player stands).
            for (i, c) in g.dealerHand.enumerated() {
                let down = i == 1 && !g.holeRevealed
                dealerRow.addArrangedSubview(cardView(down
                    ? CardArt.image(CardArt.Face(label: "", suit: "", kind: .back(deckId: campaign.deckId)), scale: .three)
                    : cardImage(c)))
            }
            for c in g.playerHand { playerRow.addArrangedSubview(cardView(cardImage(c))) }
            readout.attributedText = CRTKit.attributed(
                g.phase == .betting ? "His hole card stays down till you stand." : "",
                size: 13, color: CRT.cardFace.withAlphaComponent(0.75))
        case .inOut(let g):
            if let gap = g.gap {
                playerRow.addArrangedSubview(cardView(cardImage(gap.lo)))
                // The chain's LAST called card shows in the middle once the
                // run is over (the gap cards moved on mid-chain).
                if g.over, let d = g.lastDrawn {
                    playerRow.addArrangedSubview(cardView(cardImage(d)))
                }
                playerRow.addArrangedSubview(cardView(cardImage(gap.hi)))
            }
            let note: String
            if g.over, let d = g.lastDrawn, let inside = g.lastWasInside {
                note = "\(CardInfo.title(for: d)) fell \(inside ? "INSIDE" : "OUTSIDE") — the chain is done."
            } else if let gap = g.gap {
                note = "Between \(CardInfo.title(for: gap.lo)) and \(CardInfo.title(for: gap.hi))? Ties count inside."
            } else { note = "" }
            readout.attributedText = CRTKit.attributed(note, size: 13, color: CRT.cardFace.withAlphaComponent(0.75))
            readout.numberOfLines = 2
        }
    }

    private func cardView(_ img: UIImage) -> UIImageView {
        let iv = UIImageView(image: img)
        iv.contentMode = .scaleAspectFit
        iv.layer.magnificationFilter = .nearest
        iv.frame.size = img.size
        return iv
    }

    private func actionButton(_ title: String, _ role: PixelButtonView.Role = .plain,
                              _ action: @escaping () -> Void) -> PixelButtonView {
        let b = PixelButtonView(title, role: role, fontSize: 16)
        b.onTap = action
        return b
    }

    private func rebuildButtons() {
        buttonsRow.arrangedSubviews.forEach { $0.removeFromSuperview() }
        switch game {
        case .blackjack(let g):
            switch g.phase {
            case .betting:
                buttonsRow.addArrangedSubview(actionButton("−", .plain) { [weak self] in self?.betDown() })
                buttonsRow.addArrangedSubview(actionButton("BET ◉\(betDraft)", .cta) { [weak self] in self?.placeBet() })
                buttonsRow.addArrangedSubview(actionButton("+", .plain) { [weak self] in self?.betUp() })
            case .player:
                buttonsRow.addArrangedSubview(actionButton("HIT", .cta) { [weak self] in self?.act { $0.hit() } })
                buttonsRow.addArrangedSubview(actionButton("STAY", .plain) { [weak self] in self?.stay() })
            case .dealer, .done:
                buttonsRow.addArrangedSubview(actionButton("COLLECT", .cta) { [weak self] in self?.finish() })
            }
        case .inOut(let g):
            if g.over {
                buttonsRow.addArrangedSubview(actionButton("COLLECT", .cta) { [weak self] in self?.finish() })
            } else {
                buttonsRow.addArrangedSubview(actionButton("◀ INSIDE", .cta) { [weak self] in self?.call(true) })
                buttonsRow.addArrangedSubview(actionButton("OUTSIDE ▶", .plain) { [weak self] in self?.call(false) })
            }
        }
    }

    // MARK: - Actions

    private func betUp() {
        guard case .blackjack(let g) = game, g.phase == .betting else { return }
        betDraft = min(campaign.getCoins(), betDraft + 1)
        Sound.shared.tap(); render()
    }
    private func betDown() {
        guard case .blackjack(let g) = game, g.phase == .betting else { return }
        betDraft = max(1, betDraft - 1)
        Sound.shared.tap(); render()
    }
    private func placeBet() {
        guard case .blackjack(let g) = game, !busy else { return }
        guard g.placeBet(betDraft, purse: campaign.getCoins()) else {
            // A shoe too thin to deal the opening four pushed the round out
            // (no bet charged) — show it and collect, never a dead BET button.
            if g.phase == .done { busy = true; render(); onChange?(); finishLater() }
            return
        }
        busy = true
        // The bet is charged NOW — a kill mid-round never double-charges (the
        // checkpoint carries the spent bet).
        _ = campaign.spendCoins(g.bet)
        Sound.shared.deal()
        render(); onChange?()
        if g.phase == .done { finishLater() }   // a sham shoe pushed out
    }
    private func act(_ f: (KowboyBlackjack) -> Void) {
        guard case .blackjack(let g) = game, g.phase == .player else { return }
        f(g)   // hit
        Sound.shared.tap()
        render(); onChange?()
        if g.phase == .done { finishLater() }
    }
    private func stay() {
        guard case .blackjack(let g) = game, g.phase == .player else { return }
        g.stay()
        Sound.shared.tap()
        render(); onChange?()
        finishLater()
    }
    private func call(_ inside: Bool) {
        guard case .inOut(let g) = game, !g.over else { return }
        let right = g.call(inside ? .inside : .outside)
        right ? Sound.shared.coinBonus() : Sound.shared.bad()
        render(); onChange?()
        if g.over { finishLater() }
    }

    private func finishLater() {
        // Let the last card land visually before the result card.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { [weak self] in self?.finish() }
    }
    private func finish() {
        onFinished?()
    }

    // MARK: - Flow reads

    /// The checkpoint payload the flow persists (the model's own state).
    func tableState() -> [String: JSONValue] {
        switch game {
        case .blackjack(let g): var d = g.serialize(); d["game"] = .string("blackjack"); return d
        case .inOut(let g):     var d = g.serialize(); d["game"] = .string("insideOutside"); return d
        }
    }
    /// What the finish pays: blackjack's payout (bet included) or the chain's earnings.
    var payout: Int {
        switch game {
        case .blackjack(let g): return g.payout()
        case .inOut(let g):     return g.earned
        }
    }
    var resultLine: String {
        switch game {
        case .blackjack(let g):
            return MysteryCast.kowboyBlackjackResultLine(won: g.result == .win,
                                                         push: g.result == .push,
                                                         bust: g.playerBust, bet: g.bet)
        case .inOut(let g):
            return MysteryCast.kowboyInOutResultLine(earned: g.earned)
        }
    }
    var resultTitle: String { isBlackjack ? "Blackjack" : "Inside or Outside" }
}
