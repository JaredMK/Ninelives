import UIKit
import GameCore

/// The card picker modal — the web's #stickerApplyModal, all six modes:
///   .applySticker(typeId)      — apply an owned sticker (inventory)
///   .buySticker(slot, typeId)  — store buy: place-then-confirm-THEN-pay
///   .removal(paid:)            — pick a card to permanently remove
///   .strip                     — mystery Cleanse: pick a stickered card, it
///                                comes back BARE (every sticker, v6.64)
///   .swap(trayIndex)           — swap a held pack card into the deck
///   .service(slot, serviceId)  — v7.22 store services: the Copier duplicates
///                                the pick (stickers and all), the Scrub
///                                strips it bare. Charged AT CONFIRM
///                                (buyService), exactly like the paid Purge —
///                                a cancelled pick costs nothing.
///
/// A BOTTOM SHEET over the dimmed store/map (the web's .deck-modal): header
/// row (title + Skip + ✕), the item row (icon + name + registry description),
/// the deck-composition strip (rank histogram + legend + BY SUIT counts), the
/// hint line, then the scrollable ascending card grid. Confirm rides the
/// shared prompt bar.
public final class CardPickerViewController: UIViewController {

    public enum Mode {
        case applySticker(typeId: String)
        case buySticker(slot: Int, typeId: String)
        case removal(price: Int)
        case strip
        case swap(trayIndex: Int, step: String?)
        /// v7.22 store SERVICES (Copier / Scrub): pick a deck card, the
        /// confirm charges the slot and applies the service to the pick.
        case service(slot: Int, serviceId: String)
        /// PICK ONLY — the picker reports the chosen card and changes NOTHING.
        /// The caller applies whatever the pick meant. Used by the Old Joker's
        /// Duplicate, which needs two picks (copy this / replace that) before
        /// anything can happen at all.
        case choose(title: String, verb: String, prompt: String, allowJokers: Bool,
                    subjectCardId: Int? = nil, subjectExtraSticker: String? = nil)
    }

    private let campaign: CampaignState
    private let mode: Mode
    /// (completedCardId or nil on skip/close)
    private let completion: (Int?) -> Void
    /// Forced flows (mystery strip/removal) hide ✕ — no dismiss without choosing.
    public var forced = false
    /// Show a Skip button (pack-keep walk: decline this card).
    public var showsSkip = false
    /// COMMITTED walks (a bought pack's placement, the Queen's gift): hide the
    /// ✕ so the confirmed Skip is the only way out. Softer than `forced` — the
    /// scrim still answers a tap, but it routes INTO the Skip confirmation
    /// (see scrimTapped) instead of silently dropping the flow.
    public var hidesClose = false
    /// CAST purge pickers ride `.removal(price: 0)` but drop the store's
    /// wording: the "permanent" subline goes, and the instruction is
    /// "Choose", not "Tap" (v6.62 the Old Joker's; v6.64 the Queen's Purge).
    /// THE QUEEN's keepsake swap (v6.64): the tiny "Swap in {card}" header
    /// becomes the one big bold banner heading, the "replaced card is purged"
    /// line goes, and the instruction reads "Tap the card to swap out".
    public var queenGiftCopy = false
    /// THE QUEEN's Imprint grant (v6.64): the instruction is "Choose a card to
    /// apply it." and a changeSuitTo sticker drops its "Change suit to {suit}"
    /// line — it only restated the label ("Change to {suit}").
    public var queenGrantCopy = false

    // Sheet chrome.
    private let scrim = UIControl()
    private let sheetShadow = UIView()
    private let sheet = PixelPanelView(face: CRT.feltMid, border: CRT.ink, shadowOffsetPx: 0)
    private let headerLabel = UILabel()
    private let closeButton = PixelButtonView("✕", role: .plain, fontSize: 16)
    private let skipButton = PixelButtonView("SKIP", role: .plain, fontSize: 14)
    // Item row.
    private let bannerIcon = UIImageView()
    /// The suit-restriction row, parked ABOVE the banner chip
    /// (ItemArt.suitCaption contract) — sticker modes only.
    private var bannerRestriction: UIImageView?
    private let bannerName = UILabel()
    private let bannerDesc = KeywordLabel()   // v7.16: keywords open their definition
    // Composition strip.
    private let histBars = UIView()
    private let legendRow = UIView()
    private let suitRow = UIView()
    private let hintLabel = UILabel()
    // Card grid.
    private let scroll = UIScrollView()
    private let grid = UIView()
    private let prompt = PromptBar()
    private var holdHelp = PixelPanelView()
    /// The composition strip in VIEW coords — prompts and help take it over.
    private var stripRect: CGRect = .zero
    private let crt = CRTOverlayUIView()
    private var cardViews: [Int: UIButton] = [:]
    private var selectedId: Int?
    private var busy = false
    /// Width the composition strip was last built for (rebuild guard).
    private var histWidth: CGFloat = -1

    /// The web strip picker is FORCED: no ✕, no backdrop dismiss — the only
    /// exit is a confirmed strip (no-stickers decks never see the modal).
    private var effectivelyForced: Bool {
        if case .strip = mode { return true }
        return forced
    }

    public init(campaign: CampaignState, mode: Mode, completion: @escaping (Int?) -> Void) {
        self.campaign = campaign
        self.mode = mode
        self.completion = completion
        super.init(nibName: nil, bundle: nil)
        // Bottom sheet over the dimmed screen below — the presenter stays put.
        modalPresentationStyle = .overFullScreen
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not supported") }

    public override var prefersStatusBarHidden: Bool { true }

    public override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear

        // The web .deck-modal scrim: flat black at 0.7, tap = cancel (unless forced).
        scrim.backgroundColor = UIColor.black.withAlphaComponent(0.7)
        scrim.addTarget(self, action: #selector(scrimTapped), for: .touchUpInside)
        view.addSubview(scrim)

        // box-shadow: 0 -4px 0 shadow — the 4px strip above the sheet's top edge.
        sheetShadow.backgroundColor = CRT.shadow
        view.addSubview(sheetShadow)
        view.addSubview(sheet)

        headerLabel.attributedText = CRTKit.attributed(headerText(), size: 16, color: CRT.cardFace)
        sheet.addSubview(headerLabel)

        closeButton.onTap = { [weak self] in self?.closeTapped() }
        closeButton.isHidden = effectivelyForced || hidesClose
        sheet.addSubview(closeButton)
        skipButton.onTap = { [weak self] in self?.skipTapped() }
        skipButton.isHidden = !showsSkip
        sheet.addSubview(skipButton)

        bannerIcon.contentMode = .scaleAspectFit
        bannerIcon.layer.magnificationFilter = .nearest
        sheet.addSubview(bannerIcon)
        bannerName.numberOfLines = 0
        sheet.addSubview(bannerName)
        bannerDesc.numberOfLines = 0
        sheet.addSubview(bannerDesc)
        configureBanner()

        sheet.addSubview(histBars)
        sheet.addSubview(legendRow)
        sheet.addSubview(suitRow)

        hintLabel.numberOfLines = 0
        // The ONE instruction (v6.74): label size (16) in full cream — it was
        // the dimmest, smallest line on the sheet while being the only thing
        // telling you what to tap.
        hintLabel.attributedText = CRTKit.attributed(hintText(), size: 16, color: CRT.cardFace)
        sheet.addSubview(hintLabel)

        scroll.alwaysBounceVertical = true
        sheet.addSubview(scroll)
        scroll.addSubview(grid)

        crt.isUserInteractionEnabled = false
        view.addSubview(crt)
        view.addSubview(prompt)

        renderGrid()
    }

    // MARK: - Layout

    /// Grid metrics: a fixed 6-column mini-card grid (the web .sa-cards),
    /// cards shrinking only if the sheet is too narrow for 6×50pt.
    private func gridMetrics(width w: CGFloat) -> (cw: CGFloat, ch: CGFloat, cols: Int) {
        let cw = min(50, floor((w - 5 * 8) / 6))
        return (cw, round(cw * 82 / 50), 6)
    }

    private func gridContentHeight(width w: CGFloat) -> CGFloat {
        let m = gridMetrics(width: w)
        let rows = (deck.count + m.cols - 1) / m.cols
        return 16 + CGFloat(rows) * (m.ch + 6)
    }

    private func descHeight(width w: CGFloat) -> CGFloat {
        guard bannerDesc.attributedText != nil else { return 20 }
        // Measure the FULL text with sizeThatFits (boundingRect under-measures
        // VT323 and clips the last line — v6.20); the 80vh sheet cap below
        // already bounds the extreme.
        return ceil(bannerDesc.sizeThatFits(CGSize(width: w, height: 800)).height)
    }

    private func nameHeight(width w: CGFloat) -> CGFloat {
        guard bannerName.attributedText != nil else { return 20 }
        return ceil(bannerName.sizeThatFits(CGSize(width: w, height: 60)).height)
    }

    public override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let b = view.bounds
        scrim.frame = b

        let sheetW = min(b.width, 460)   // web: width min(100%, 460px)
        let sheetX = (b.width - sheetW) / 2
        let pad: CGFloat = 16
        let innerW = sheetW - pad * 2
        // The name+desc column beside the icon: the description runs DIRECTLY
        // under the name, left-aligned with it (v6.74).
        let textW = innerW - 54
        let nameH = nameHeight(width: textW)
        let descH = descHeight(width: textW)
        // The banner block is as tall as the taller of the icon (50+56=106)
        // and the name+desc stack.
        let bannerBottom = max(106, 52 + nameH + 4 + descH)

        // Fixed content above the scrollable grid (bars 64 + ticks 16 = 80).
        let fixedH: CGFloat = bannerBottom + 12 + 80 + 5 + 18 + 8 + 22 + 8 + 20 + 8
        let gridH = min(gridContentHeight(width: innerW), b.height * 0.5)   // web: .sa-cards max-height 50vh
        // safeB: the sheet runs to the screen's bottom edge, so reserve the
        // home-indicator zone INSIDE it — the grid viewport ends above it.
        let safeB = view.safeAreaInsets.bottom
        var sheetH = fixedH + gridH + 2 + safeB
        sheetH = min(sheetH, b.height * 0.8)   // web: .deck-modal-panel max-height 80vh

        // The sheet runs 4pt past the bottom edge so its bottom border/shadow
        // stay offscreen (the web panel has no bottom border).
        sheet.frame = CGRect(x: sheetX, y: b.height - sheetH, width: sheetW, height: sheetH + 4)
        sheetShadow.frame = CGRect(x: sheetX, y: sheet.frame.minY - 4, width: sheetW, height: 4)

        headerLabel.frame = CGRect(x: pad, y: 14, width: innerW - 120, height: 22)
        closeButton.frame = CGRect(x: sheetW - pad - 32, y: 12, width: 32, height: 30)
        skipButton.frame = CGRect(x: sheetW - pad - 32 - 8 - 64, y: 12, width: 64, height: 30)

        bannerIcon.frame = CGRect(x: pad, y: 50, width: 44, height: 56)
        // The chip aspect-fits SQUARE inside its frame; the restriction row
        // rides 2pt above the chip's drawn top, centred on it.
        if let cap = bannerRestriction, let img = bannerIcon.image {
            let fit = min(bannerIcon.frame.width / img.size.width,
                          bannerIcon.frame.height / img.size.height)
            let dw = img.size.width * fit, dh = img.size.height * fit
            let chipTop = bannerIcon.frame.minY + (bannerIcon.frame.height - dh) / 2
            cap.frame = CGRect(x: bannerIcon.frame.minX + (bannerIcon.frame.width - dw) / 2
                                   + (dw - cap.frame.width) / 2,
                               y: chipTop - 2 - cap.frame.height,
                               width: cap.frame.width, height: cap.frame.height)
        }
        bannerName.frame = CGRect(x: pad + 54, y: 52, width: textW, height: nameH)
        bannerDesc.frame = CGRect(x: pad + 54, y: 52 + nameH + 4, width: textW, height: descH)

        var y: CGFloat = bannerBottom + 12
        histBars.frame = CGRect(x: pad, y: y, width: innerW, height: 80)
        y += 80 + 5
        legendRow.frame = CGRect(x: pad, y: y, width: innerW, height: 18)
        y += 18 + 8
        suitRow.frame = CGRect(x: pad, y: y, width: innerW, height: 22)
        y += 22 + 8
        hintLabel.frame = CGRect(x: pad, y: y, width: innerW, height: 20)
        y += 20 + 8
        // The prompt and the hold-help panel both TAKE OVER the composition
        // strip — the histogram/legend/suit block — rather than floating at the
        // screen's top, which on this sheet is above the sheet itself.
        stripRect = sheet.convert(CGRect(x: pad, y: histBars.frame.minY,
                                         width: innerW,
                                         height: suitRow.frame.maxY - histBars.frame.minY),
                                  to: view)
        prompt.anchorRect = stripRect
        scroll.frame = CGRect(x: pad, y: y, width: innerW, height: sheetH - y - safeB)

        crt.frame = b
        prompt.frame = b
        // The strip builds off the laid-out widths — once per real width.
        if histWidth != innerW {
            histWidth = innerW
            buildHistogram()
        }
        layoutGrid()
    }

    // MARK: - Copy (web-verbatim)

    private func headerText() -> String {
        switch mode {
        case .applySticker, .buySticker, .removal, .strip, .service:
            // No header: the banner right below already carries the chip, the
            // name and the description — naming it here said it twice (v6.52
            // sweep: every pick flow states the name ONCE, the instruction
            // ONCE).
            return ""
        case .choose:
            // Same rule (v6.62): the banner's phosphor heading above the joker
            // card / the copy already states it — a second title above said
            // the same thing twice.
            return ""
        case .swap(let trayIndex, let step):
            // The Queen's keepsake: no tiny header — the banner carries the
            // one big "Swap in {card}" heading (v6.64).
            if queenGiftCopy { return "" }
            let tray = campaign.getPackTray()
            let name = trayIndex < tray.count ? trayCardName(tray[trayIndex]) : ""
            return "Swap in \(name)" + (step ?? "")
        }
    }

    private func trayCardName(_ c: CardSpec) -> String {
        c.joker ? "★ Joker" : (c.blank ? "∅ Purge" : "\(rankLabel(c)) \(c.suit)")
    }

    /// Hold-for-help on a card in the picker. The game's convention is that a
    /// long press ALWAYS explains what is under your finger — this screen was
    /// the one place it did nothing, which read as the hold being broken.
    @objc private func cardHeld(_ g: UILongPressGestureRecognizer) {
        guard let id = g.view?.tag else { return }
        switch g.state {
        case .began:
            guard let card = campaign.getRunDeck().first(where: { $0.id == id }) else { return }
            // THE SHARED CARD-INFO GRAMMAR (v6.74, CardInfoView): rank+suit
            // largest, then per sticker its bold name + registry description.
            // The LIVE card carries the ×N folds and state lines (compound
            // banked, snowball count) — same content as the pile hold.
            let live = DeckManager.toCard(card)
            if live.joker {
                showHoldHelp(title: "★ Joker", body: "Always safe on any guess", rows: [])
            } else {
                showHoldHelp(title: CardInfo.title(for: card),
                             body: card.stickers.isEmpty ? "No stickers on this card." : nil,
                             rows: CardInfo.rows(for: live))
            }
            Sound.shared.button()
        case .ended, .cancelled, .failed:
            // v7.32: a PINNED help (the purge tap's) outlives the gesture —
            // the tap that opened it also fails this recognizer.
            if !helpPinned { hideHoldHelp() }
        default: break
        }
    }
    private var helpPinned = false

    /// Hold-help floats in its OWN panel at the top, over the composition
    /// strip — the standard everywhere else. Overwriting the banner meant the
    /// held card's info replaced the instruction telling you what to pick.
    private func showHoldHelp(title: String, body: String?, rows: [CardInfo.Row],
                              region override: CGRect? = nil, bottomAligned: Bool = false) {
        holdHelp.removeFromSuperview()
        holdHelp = PixelPanelView(face: CRT.feltDeep, border: CRT.phosphor)
        let info = CardInfoView(alignment: .center)
        info.show(title: title, titleGlow: true, body: body, rows: rows)
        let region = override ?? (stripRect.isEmpty
            ? CGRect(x: 14, y: view.safeAreaInsets.top + 8, width: view.bounds.width - 28, height: 0)
            : stripRect)
        let w = min(region.width, 400)
        let contentH = info.sizeThatFits(CGSize(width: w - 24, height: 600)).height
        let h = contentH + 26
        // v7.32 PURGE: bottom-aligned in its region, so it sits directly on
        // top of the confirm below it.
        let y = bottomAligned ? region.maxY - h : region.minY + max(0, (region.height - h) / 2)
        holdHelp.frame = CGRect(x: region.minX + (region.width - w) / 2,
                                y: y,
                                width: w, height: h)
        info.frame = CGRect(x: 12, y: 13, width: w - 24, height: contentH)
        holdHelp.addSubview(info)
        view.addSubview(holdHelp)
    }

    private func hideHoldHelp() { holdHelp.removeFromSuperview() }

    private func setBanner(name: String, desc: String,
                           nameColor: UIColor = CRT.phosphor, nameSize: CGFloat = 16,
                           glow: Bool = true) {
        bannerName.attributedText = CRTKit.attributed(name, size: nameSize, color: nameColor,
                                                      display: true, glow: glow)
        // The description is the thing being explained — label size (16) in
        // full cream, never the dim 14pt footnote it used to be (v6.74).
        bannerDesc.attributedText = KeywordText.attributed(desc, size: 16, color: CRT.cardFace)   // v7.16
    }

    private func configureBanner() {
        switch mode {
        case .applySticker(let t), .buySticker(_, let t):
            if let def = GameData.shared.stickerTypes.get(t) {
                bannerIcon.image = ItemArt.sticker(def)
                if let cap = ItemArt.suitCaptionView(def, width: 40) {
                    sheet.addSubview(cap)
                    bannerRestriction = cap
                }
                // The Queen's Imprint picker (v6.64): a "Change to {suit}"
                // sticker drops its "Change suit to {suit}" description —
                // it only restated the heading.
                let desc = queenGrantCopy && def.behavior == "changeSuitTo" ? "" : def.descriptionMarkup
                // CANONICAL STICKER NAME (v6.72/v6.74): description-sized
                // (16), BOLD (display face), gold — suit-red for a curse.
                // Never oversized.
                setBanner(name: def.label, desc: desc,
                          nameColor: def.cursed ? CRT.suitRed : CRT.phosphor,
                          nameSize: 16, glow: false)
            }
        case .removal(let price):
            // Effect + price only — the hint below is the ONE instruction
            // (v6.52 sweep). v6.86: EVERY free purge shows the corrected
            // cast copy (v6.62/v6.64) — the old "The purge is permanent."
            // fallback only survived on the map-blank pickup path, the one
            // free caller that never opted in.
            bannerIcon.image = ItemArt.removal()
            setBanner(name: "∅ Purge",
                      desc: price > 0 ? "◉ \(price) · permanent. The slot stays for more." : "")
        case .service(_, let serviceId):
            // v7.22 store services: the def's own art + label + registry
            // description (never re-typed). The price rides the confirm
            // prompt — the same resolved number the shelf tile quotes.
            if let def = GameData.shared.items.store.service(serviceId) {
                bannerIcon.image = ItemArt.service(serviceId)
                setBanner(name: def.label, desc: def.description)
            }
        case .choose(let title, _, let prompt, _, let subject, let extraSticker):
            // When the pick is ABOUT a specific card (the Old Joker's copy),
            // show that card in the banner — his own mark says nothing about
            // what you're actually holding. The card is drawn WITH its sticker
            // chips, plus `extraSticker` (the mark the copy will carry), so
            // the banner shows the exact card about to enter the deck.
            if let subject, let c = campaign.getRunDeck().first(where: { $0.id == subject }) {
                bannerIcon.image = Self.cardWithStickers(c, extra: extraSticker)
            } else {
                bannerIcon.image = ItemArt.oldJoker(scale: 2)
            }
            setBanner(name: title, desc: prompt)
        case .strip:
            bannerIcon.image = ItemArt.removal()
            // The heading carries it (v6.64): the "One random sticker is
            // stripped…" line is gone — the Cleanse strips the card BARE.
            setBanner(name: "Cleanse", desc: "")
        case .swap(let trayIndex, _):
            if queenGiftCopy {
                // The Queen's keepsake (v6.64): one big bold "Swap in {card}"
                // heading, no consequence line — the swap confirm says it.
                let tray = campaign.getPackTray()
                if trayIndex < tray.count {
                    let c = tray[trayIndex]
                    bannerIcon.image = CardArt.image(CardArt.Face(c), scale: .half)
                    setBanner(name: "Swap in \(trayCardName(c))", desc: "")
                }
                return
            }
            // The header already names the incoming card ("Swap in K ♥") and
            // the hint below carries the ONE instruction — the banner keeps
            // only what neither says: the consequence.
            let tray = campaign.getPackTray()
            if trayIndex < tray.count {
                let c = tray[trayIndex]
                bannerIcon.image = CardArt.image(CardArt.Face(c), scale: .half)
                if c.blank {
                    // v6.86: the "permanent" scare-line left every purge
                    // banner — the confirm prompt still says it where the
                    // decision happens.
                    setBanner(name: "∅ Purge", desc: "")
                } else {
                    setBanner(name: "", desc: "The replaced card is purged. The deck stays the same size.")
                }
            }
        }
    }

    private func hintText() -> String {
        // A grid where every card is greyed out reads as a broken screen unless
        // the hint says why. Never tell the player to tap what can't be tapped.
        // Reads the campaign deck, not `deck` — the hint is built before
        // `renderGrid()` fills that.
        if !campaign.getRunDeck().contains(where: { eligible($0) }) {
            switch mode {
            case .applySticker(let t), .buySticker(_, let t):
                let label = GameData.shared.stickerTypes.get(t)?.label ?? "This sticker"
                return "No card in your deck can take \(label) right now. Close to keep it."
            case .strip: return "No card is carrying a sticker to strip."
            case .service(_, let serviceId):
                return serviceId == "scrub"
                    ? "No card is carrying a sticker to scrub. Close to keep the slot."
                    : "No card can be copied. Close to keep the slot."
            default: break
            }
        }
        switch mode {
        case .applySticker, .buySticker:
            // The banner right above already names the sticker — repeating the
            // label here said it twice (v6.52 sweep).
            return queenGrantCopy ? "Choose a card to apply it." : "Tap a card to apply it."
        case .removal(let price): return price > 0 ? "Tap the card to purge." : "Choose a card to purge."
        case .service(_, let serviceId):
            return serviceId == "scrub" ? "Choose a card to scrub bare." : "Choose a card to copy."
        case .choose(_, let verb, _, _, _, _): return "Choose a card to \(verb.lowercased())."
        case .strip:
            // v6.64: the Cleanse strips the card bare; one instruction, no
            // "one random sticker" say-so (that line is gone with the old
            // behavior).
            return "Choose a card to strip its stickers"
        case .swap:
            if queenGiftCopy { return "Tap the card to swap out" }
            return showsSkip ? "Tap the card to replace, or Skip to decline this card." : "Tap the card to replace."
        }
    }

    private func rankLabel(_ c: CardSpec) -> String {
        DeckManager.ranks.first { $0.value == c.currentRank }?.label ?? "\(c.currentRank)"
    }

    private func eligible(_ c: CardSpec) -> Bool {
        switch mode {
        case .applySticker(let t), .buySticker(_, let t): return campaign.canApplySticker(c, t)
        case .removal: return true
        case .strip: return !c.stickers.isEmpty
        case .swap: return true
        // SERVICES (v7.22): the Scrub needs a card with something to strip
        // (curses ride the same list); the Copier refuses Jokers and Blanks
        // (a copied Joker would bypass the joker caps — the engine refuses
        // them too, so the grey here can never disagree with the register).
        case .service(_, let serviceId):
            return serviceId == "scrub" ? !c.stickers.isEmpty : (!c.joker && !c.blank)
        // PICK-ONLY: every card is a legal answer except a Joker when the
        // caller has excluded one (the Old Joker will not copy himself).
        case .choose(_, _, _, let allowJokers, _, _): return allowJokers || !c.joker
        }
    }

    // MARK: - Ineligibility reasons (v6.72)

    /// WHY a card can't take a sticker — the picker's greyed cells answer a
    /// tap with one of these through the shared PromptBar. The cases mirror
    /// `CampaignState.canApplySticker`'s gates IN ORDER (rules().noStickers,
    /// then CardRules.stickerEligible's joker/blank → full → duplicate →
    /// suit checks, then the rank-boundary rule), so the reported reason is
    /// always the first rule that actually failed.
    public enum StickerIneligibilityReason: Equatable {
        case deckNoStickers
        case joker
        case purgeCard
        case maxStickers(Int)
        case duplicate(String)          // the sticker's label
        case wrongSuit([String])        // the sticker's allowed printed suits
        case rankAtMax                  // +N Rank on an Ace
        case rankAtMin                  // −N Rank on a 2

        /// The player-facing one-liner. Suit symbols render as the game's
        /// pixel marks automatically (CRTKit.attributed substitutes them).
        public var message: String {
            switch self {
            case .deckNoStickers: return "This deck never takes stickers"
            case .joker: return "Jokers never take stickers"
            case .purgeCard: return "Purge cards never take stickers"
            case .maxStickers(let max): return "Card has max (\(max)) stickers"
            case .duplicate(let label): return "Card already has \(label)"
            case .wrongSuit(let suits):
                return "This sticker can only be applied to \(suits.joined(separator: "/")) cards"
            case .rankAtMax: return "Rank is already at the top (Ace)"
            case .rankAtMin: return "Rank is already at the bottom (2)"
            }
        }
    }

    /// PURE classifier: the first reason `card` refuses sticker `def`, or nil
    /// when the application is legal. Must stay in lockstep with
    /// `CampaignState.canApplySticker` / `CardRules.stickerEligible` —
    /// StickerDisplayTests pins both the ordering and the messages.
    public static func stickerIneligibilityReason(
        _ card: CardSpec, _ def: ItemDef, deckNoStickers: Bool,
        maxStickers: Int = GameData.shared.items.maxStickersPerCard
    ) -> StickerIneligibilityReason? {
        if deckNoStickers { return .deckNoStickers }
        if card.joker { return .joker }
        if card.blank { return .purgeCard }
        if card.stickers.count >= maxStickers { return .maxStickers(maxStickers) }
        if card.stickers.contains(where: { $0.type == def.id }) { return .duplicate(def.label) }
        if let suits = def.suits, !suits.isEmpty,
           !CardRules.isWildSuit(card), !suits.contains(card.suit) {
            return .wrongSuit(suits)
        }
        if def.kind == "rank" {
            let delta = def.num("rankDelta", 0)
            if delta > 0 && card.currentRank >= maxRank { return .rankAtMax }
            if delta < 0 && card.currentRank <= minRank { return .rankAtMin }
        }
        return nil
    }

    /// A tapped GREYED card explains itself through the shared PromptBar —
    /// the game's one popup idiom, never a one-off modal.
    private func explainIneligible(_ card: CardSpec) {
        let why: String
        switch mode {
        case .applySticker(let t), .buySticker(_, let t):
            guard let def = GameData.shared.stickerTypes.get(t) else { return }
            guard let reason = Self.stickerIneligibilityReason(
                card, def, deckNoStickers: campaign.stickersLocked) else { return }
            why = reason.message
        case .strip:
            why = "This card has no stickers to strip"
        case .service(_, let serviceId):
            why = serviceId == "scrub" ? "This card has no stickers to scrub"
                                       : "Jokers and Blanks can't be copied"
        case .choose:
            why = "A Joker can't be chosen here"
        case .removal, .swap:
            return   // never greyed in these modes
        }
        Sound.shared.button()
        prompt.show(why, actions: [
            .init("OK", role: .plain) { [weak self] in self?.prompt.hide() },
        ]) { [weak self] in self?.prompt.hide() }
    }

    // MARK: - Composition strip (histogram + legend + BY SUIT)

    /// The picker's composition view (the web's DeckInspector.renderCompositionInto):
    /// opened from the store/map, never mid-deal, so every card is "remaining"
    /// (the web's not-playing rule: remaining == full). Counts only, live from
    /// the campaign deck — never hardcoded.
    private func buildHistogram() {
        histBars.subviews.forEach { $0.removeFromSuperview() }
        legendRow.subviews.forEach { $0.removeFromSuperview() }
        suitRow.subviews.forEach { $0.removeFromSuperview() }

        var counts: [Int: Int] = [:]
        var suitCounts: [String: Int] = [:]
        for c in deck where !c.joker && !c.blank {
            counts[c.currentRank, default: 0] += 1
            suitCounts[c.suit, default: 0] += 1
        }
        let scaleMax = max(1, counts.values.max() ?? 1)

        // Rank bars 2..A: feltDeep track = total this stage, cardFace fill = remaining.
        let barH: CGFloat = 64
        let barW = (histBars.bounds.width - CGFloat(DeckManager.ranks.count - 1) * 3)
            / CGFloat(DeckManager.ranks.count)
        for (i, r) in DeckManager.ranks.enumerated() {
            let n = counts[r.value] ?? 0
            let x = CGFloat(i) * (barW + 3)
            if n > 0 {
                let totalH = max(4, CGFloat(n) / CGFloat(scaleMax) * barH)
                let track = UIView(frame: CGRect(x: x, y: barH - totalH, width: barW, height: totalH))
                track.backgroundColor = CRT.feltDeep
                histBars.addSubview(track)
                // remaining == total here, so the fill covers the track.
                let fill = UIView(frame: track.bounds)
                fill.backgroundColor = CRT.cardFace
                track.addSubview(fill)
            }
            let tick = CRTKit.label(r.label, size: 14, color: CRT.muted)
            tick.textAlignment = .center
            tick.frame = CGRect(x: x, y: barH + 2, width: barW, height: 14)
            histBars.addSubview(tick)
        }

        // Legend: cream swatch "remaining", deep swatch "total this stage".
        let remText = CRTKit.attributed("remaining", size: 14, color: CRT.muted)
        let allText = CRTKit.attributed("total this stage", size: 14, color: CRT.muted)
        let remW = ceil(remText.size().width), allW = ceil(allText.size().width)
        let totalW = 9 + 5 + remW + 8 + 9 + 5 + allW
        var lx = (legendRow.bounds.width - totalW) / 2
        func swatch(_ color: UIColor, _ y: CGFloat) -> UIView {
            let v = UIView(frame: CGRect(x: lx, y: y, width: 9, height: 9))
            v.backgroundColor = color
            return v
        }
        legendRow.addSubview(swatch(CRT.cardFace, 4)); lx += 9 + 5
        let remL = UILabel(frame: CGRect(x: lx, y: 0, width: remW, height: 18))
        remL.attributedText = remText
        legendRow.addSubview(remL); lx += remW + 8
        legendRow.addSubview(swatch(CRT.feltDeep, 4)); lx += 9 + 5
        let allL = UILabel(frame: CGRect(x: lx, y: 0, width: allW, height: 18))
        allL.attributedText = allText
        legendRow.addSubview(allL)

        // BY SUIT: feltDeep chips, suit-entry order (♦ ♥ ♣ ♠), each suit its
        // own colour (v6.96: the Colorful Cards scheme applies here too).
        // remaining == total here, so each chip reads N/N.
        let bySuitText = CRTKit.attributed("BY SUIT", size: 14, color: CRT.muted)
        let bySuitW = ceil(bySuitText.size().width)
        var chips: [(label: UILabel, w: CGFloat)] = []
        for s in DeckManager.suits {
            let n = suitCounts[s.symbol] ?? 0
            let str = NSMutableAttributedString()
            str.append(CRTKit.attributed(s.symbol, size: 14,
                                         color: CRT.suitColor(s.symbol, onFelt: true)))
            str.append(CRTKit.attributed(" \(n)", size: 14, color: CRT.cardFace))
            str.append(CRTKit.attributed("/\(n)", size: 14, color: CRT.muted))
            let l = UILabel()
            l.attributedText = str
            chips.append((l, ceil(str.size().width) + 18))   // 9px padding each side
        }
        let chipsW = chips.reduce(0) { $0 + $1.w } + CGFloat(chips.count - 1) * 6
        var sx = (suitRow.bounds.width - bySuitW - 2 - 6 - chipsW) / 2
        let bySuitL = UILabel(frame: CGRect(x: sx, y: 0, width: bySuitW, height: 22))
        bySuitL.attributedText = bySuitText
        suitRow.addSubview(bySuitL)
        sx += bySuitW + 2 + 6
        for (l, w) in chips {
            let chip = UIView(frame: CGRect(x: sx, y: 0, width: w, height: 22))
            chip.backgroundColor = CRT.feltDeep
            l.frame = CGRect(x: 9, y: 0, width: w - 18, height: 22)
            chip.addSubview(l)
            suitRow.addSubview(chip)
            sx += w + 6
        }
    }

    // MARK: - Grid

    private var deck: [CardSpec] = []

    private func renderGrid() {
        // Ascending 2→A, ties by the web picker's SUIT_ORDER (♠ ♥ ♣ ♦).
        deck = campaign.getRunDeck().sorted { a, b in
            if a.currentRank != b.currentRank { return a.currentRank < b.currentRank }
            let order: [String: Int] = ["♠": 0, "♥": 1, "♣": 2, "♦": 3]
            return (order[a.suit] ?? 4) < (order[b.suit] ?? 4)
        }
        grid.subviews.forEach { $0.removeFromSuperview() }
        cardViews.removeAll()
        for c in deck {
            let b = UIButton(type: .custom)
            b.setImage(CardArt.image(CardArt.Face(c), scale: .half), for: .normal)
            b.imageView?.layer.magnificationFilter = .nearest
            b.adjustsImageWhenHighlighted = false
            b.tag = c.id
            b.addTarget(self, action: #selector(cardTapped(_:)), for: .touchUpInside)
            // HOLD-FOR-HELP, same 500ms as every other screen: the banner
            // takes over with this card's own info while the finger is down.
            let hold = UILongPressGestureRecognizer(target: self, action: #selector(cardHeld(_:)))
            hold.minimumPressDuration = 0.5
            b.addGestureRecognizer(hold)
            let ok = eligible(c)
            b.alpha = ok ? 1 : 0.35
            // GREYED cards still answer a tap (v6.72): the tap explains WHY
            // the card can't take the pick (see ineligibleTapped) instead of
            // dead-ending — a no-op grey grid reads as a broken screen.
            b.isEnabled = true
            // The card's real stickers — the canonical top-right corner fan.
            if let row = stickerChipOverlay(for: c) {
                row.tag = 909
                b.addSubview(row)
            }
            grid.addSubview(b)
            cardViews[c.id] = b
        }
        layoutGrid()
    }

    /// The subject card COMPOSITED with its sticker chips (plus `extra`, a
    /// mark it is about to gain) — the banner's one image. CANONICAL STICKER
    /// CHIP LAYOUT (v6.72): the chips fan from the card's TOP-RIGHT corner
    /// (StickerChipLayout — master comment in PileNode.swift); the canvas
    /// grows by the fan's overhang/raise so nothing clips. Shared by the pack
    /// reveal and the store's card tiles too: a card face is never shown
    /// WITHOUT the chips it carries (a card that "has stickers" but shows
    /// none reads as a bug, and did).
    static func cardWithStickers(_ c: CardSpec, extra: String?,
                                 scale: CardArt.Scale = .half) -> UIImage {
        // The implementation moved to CardComposite (v6.81) — the ONE UIKit
        // card+chips renderer; this forwarder keeps the old call sites.
        CardComposite.image(c, extra: extra, scale: scale)
    }

    /// The card's ACTUAL stickers, not an anonymous count of pips — you cannot
    /// choose which card to replace without knowing what is on it. CANONICAL
    /// STICKER CHIP LAYOUT (v6.72): the top-right corner fan, tightened so
    /// all `maxStickersPerCard` chips stay on the cell's card (they used to
    /// sit in a row along the bottom edge here — the one surface that did).
    private func stickerChipOverlay(for card: CardSpec) -> UIView? {
        guard !card.stickers.isEmpty else { return nil }
        let defs = Array(card.stickers.prefix(GameData.shared.items.maxStickersPerCard))
            .compactMap { GameData.shared.stickerTypes.get($0.type) }
        guard !defs.isEmpty else { return nil }
        // The cell shows the .half face UNSCALED and centred (gridMetrics'
        // 50×82 cell); the card box is the canvas minus the 2px baked shadow.
        let img = CardArt.image(CardArt.Face(card), scale: .half)
        let m = gridMetrics(width: max(1, view.bounds.width - 32))
        let origin = CGPoint(x: (m.cw - img.size.width) / 2, y: (m.ch - img.size.height) / 2)
        let cardW = CardArt.Scale.half.size.width
        let holder = UIView(frame: CGRect(x: 0, y: 0, width: m.cw, height: m.ch))
        holder.isUserInteractionEnabled = false
        let placed = StickerChipLayout.frames(count: defs.count, cardWidth: cardW)
        for (i, def) in defs.enumerated() {
            let (rect, deg) = placed[i]
            let iv = UIImageView(image: ItemArt.sticker(def, size: rect.width))
            iv.contentMode = .scaleAspectFit
            iv.layer.magnificationFilter = .nearest
            iv.layer.minificationFilter = .nearest
            iv.frame = rect.offsetBy(dx: origin.x, dy: origin.y)
            iv.transform = CGAffineTransform(rotationAngle: deg * .pi / 180)
            // Negative zPositions are safe ONLY because this holder contains
            // nothing but chips — z competes among siblings, and a card face
            // sharing the container would sink chips 2…4 beneath it (the
            // deck-view bug; see CardComposite's header). Don't add non-chip
            // subviews here.
            iv.layer.zPosition = CGFloat(-i)   // first sticker outermost/on top
            holder.addSubview(iv)
        }
        return holder
    }

    private func layoutGrid() {
        let gw = scroll.bounds.width
        guard gw > 0 else { return }
        let m = gridMetrics(width: gw)
        let rowW = CGFloat(m.cols) * (m.cw + 8) - 8
        let x0 = (gw - rowW) / 2
        for (i, c) in deck.enumerated() {
            guard let b = cardViews[c.id] else { continue }
            let row = i / m.cols, col = i % m.cols
            b.frame = CGRect(x: x0 + CGFloat(col) * (m.cw + 8), y: 8 + CGFloat(row) * (m.ch + 6),
                             width: m.cw, height: m.ch)
        }
        let rows = (deck.count + m.cols - 1) / m.cols
        let h = 16 + CGFloat(rows) * (m.ch + 6)
        grid.frame = CGRect(x: 0, y: 0, width: gw, height: h)
        scroll.contentSize = CGSize(width: gw,
                                    height: h + (view.safeAreaInsets.bottom + 20))
    }

    // MARK: - Selection + confirm

    /// Card name as the web prompt bars print it: "2 ♥", "★ Joker".
    private func cardName(_ c: CardSpec) -> String {
        c.joker ? "★ Joker" : "\(rankLabel(c)) \(c.suit)"
    }

    @objc private func cardTapped(_ b: UIButton) {
        guard !busy else { return }
        let id = b.tag
        guard let card = deck.first(where: { $0.id == id }) else { return }
        // A GREYED card answers with its REASON (v6.72), never a silent no-op.
        guard eligible(card) else { explainIneligible(card); return }
        selectedId = id
        highlight(id)
        let name = cardName(card)
        switch mode {
        case .applySticker(let t), .buySticker(_, let t):
            let label = GameData.shared.stickerTypes.get(t)?.label ?? t
            var text = "Add \(label) to \(name)?"
            var applyLabel = "Apply"
            if case .buySticker(let slot, _) = mode {
                // When buying, the confirm is also the PURCHASE — name it so,
                // at the SLOT's resolved price (Freebie/comp included), the
                // same number the shelf displayed.
                text += " (◉ \(Int(campaign.priceOfMixed(slot))))"
                applyLabel = "Buy & Apply"
            }
            prompt.show(text, actions: [
                .init("Back", role: .plain) { [weak self] in self?.cancelChoice() },
                .init(applyLabel, role: .cta) { [weak self] in self?.confirm() },
            ]) { [weak self] in self?.cancelChoice() }
        case .removal(let price):
            // v6.94: ONE unified purge confirm for every entry point (store,
            // map pickup, item-granted) — no sticker-warning follow-on.
            var text = "Permanently purge from your deck?"
            if price > 0 { text += " (◉ \(price))" }
            // v7.32: the confirm hugs the TOP of the grid and the card's help
            // sits directly above it — both above the deck view, neither
            // over the other or a card.
            let confirmH: CGFloat = 76
            prompt.anchorRect = CGRect(x: stripRect.minX, y: stripRect.maxY - confirmH,
                                       width: stripRect.width, height: confirmH)
            prompt.show(text, actions: [
                .init("Back", role: .plain) { [weak self] in self?.cancelChoice() },
                .init("Purge", role: .danger) { [weak self] in self?.confirm() },
            ]) { [weak self] in self?.cancelChoice() }
            showPurgeHelp(for: card, above: stripRect.maxY - confirmH - 6)
        case .service(let slot, let serviceId):
            // v7.22 SERVICES: the confirm is also the PURCHASE (the buySticker
            // idiom) — the charge lands at this tap, at the slot's price.
            let verb = serviceId == "scrub" ? "Scrub" : "Copy"
            prompt.show("\(verb) \(name)? (◉ \(Int(campaign.priceOfMixed(slot))))", actions: [
                .init("Back", role: .plain) { [weak self] in self?.cancelChoice() },
                .init("Buy & \(verb)", role: .cta) { [weak self] in self?.confirm() },
            ]) { [weak self] in self?.cancelChoice() }
        case .choose(_, let verb, _, _, _, _):
            prompt.show("\(verb) \(name)?", actions: [
                .init("Back", role: .plain) { [weak self] in self?.cancelChoice() },
                .init(verb, role: .cta) { [weak self] in self?.confirm() },
            ]) { [weak self] in self?.cancelChoice() }
        case .strip:
            // v6.64: the Cleanse strips the card BARE — every sticker goes.
            let n = card.stickers.count
            prompt.show(n == 1
                        ? "Strip the sticker from \(name)? It is destroyed."
                        : "Strip all \(n) stickers from \(name)? They are destroyed.",
                        actions: [
                .init("Back", role: .plain) { [weak self] in self?.cancelChoice() },
                .init("Strip", role: .cta) { [weak self] in self?.confirm() },
            ]) { [weak self] in self?.cancelChoice() }
        case .swap(let trayIndex, _):
            let tray = campaign.getPackTray()
            guard trayIndex < tray.count else { return }
            let tc = tray[trayIndex]
            if tc.blank {
                prompt.show("Permanently purge from your deck?", actions: [
                    .init("Back", role: .plain) { [weak self] in self?.cancelChoice() },
                    .init("Purge", role: .danger) { [weak self] in self?.confirm() },
                ]) { [weak self] in self?.cancelChoice() }
            } else {
                prompt.show("Replace \(name) with \(cardName(tc))?", actions: [
                    .init("Back", role: .plain) { [weak self] in self?.cancelChoice() },
                    .init("Swap", role: .danger) { [weak self] in self?.confirm() },
                ]) { [weak self] in self?.cancelChoice() }
            }
        }
    }

    private func highlight(_ id: Int?) {
        for (cid, b) in cardViews {
            b.layer.borderWidth = cid == id ? 3 : 0
            b.layer.borderColor = CRT.phosphor.cgColor
        }
    }

    /// v7.32 PURGE: the tapped card's info (the pile hold's grammar — title,
    /// then one icon + name + description row per sticker) in the space
    /// between the sheet's header and the confirm, bottom-aligned onto it.
    private func showPurgeHelp(for card: CardSpec, above bottom: CGFloat) {
        let top = sheet.frame.minY + 46
        guard bottom - top > 40 else { return }
        helpPinned = true
        let region = CGRect(x: stripRect.minX, y: top, width: stripRect.width, height: bottom - top)
        let live = DeckManager.toCard(card)
        if live.joker {
            showHoldHelp(title: "★ Joker", body: "Always safe on any guess", rows: [],
                         region: region, bottomAligned: true)
        } else {
            showHoldHelp(title: CardInfo.title(for: card),
                         body: card.stickers.isEmpty ? "No stickers on this card." : nil,
                         rows: CardInfo.rows(for: live), region: region, bottomAligned: true)
        }
    }

    private func cancelChoice() {
        selectedId = nil
        highlight(nil)
        prompt.hide()
        helpPinned = false
        hideHoldHelp()
        prompt.anchorRect = stripRect
    }

    private func confirm() {
        guard let id = selectedId, !busy else { return }
        prompt.hide()
        helpPinned = false
        hideHoldHelp()
        prompt.anchorRect = stripRect
        busy = true
        var ok = false
        switch mode {
        case .applySticker(let t):
            // applySticker consumes the inventory copy itself. Source nil:
            // the PlacementLog falls back to its own origin notes (pack /
            // mystery / joker / an earlier store buy).
            ok = campaign.applySticker(id, t)
        case .buySticker(let slot, let t):
            // Place-then-confirm-THEN-pay: buyOfferedSticker charges + banks
            // one to inventory; applySticker consumes that one.
            if campaign.buyOfferedSticker(slot) {
                ok = campaign.applySticker(id, t, source: "store")
            }
        case .removal(let price):
            ok = price > 0 ? campaign.buyRemoval(id) : campaign.removeDeckCard(id)
        case .service(let slot, _):
            // v7.22: the buy applies AT the confirm (buyService charges and
            // runs the effect; a refused pick never charges).
            ok = campaign.buyService(slot: slot, cardId: id)
        case .strip:
            // v6.64: strips EVERY sticker on the card (was: one random one).
            ok = !campaign.stripAllStickersFrom(id).isEmpty
        case .swap(let trayIndex, _):
            ok = campaign.replaceDeckCard(id, trayIndex: trayIndex) != nil
        case .choose:
            ok = true      // reporting a choice, not making a change
        }
        guard ok else { busy = false; return }
        // Each outcome gets its OWN cue — a card leaving the deck for good must
        // never sound like a shop purchase.
        switch mode {
        case .applySticker, .buySticker: Sound.shared.sticker()
        case .removal: Sound.shared.removeCard()
        case .strip: Sound.shared.stripSticker()
        case .service(_, let serviceId):
            serviceId == "scrub" ? Sound.shared.stripSticker() : Sound.shared.swapCard()
        case .swap: Sound.shared.swapCard()
        case .choose: Sound.shared.continueTap()
        }
        PersistenceHolder.shared?.checkpoint(campaign)
        // The chosen card plays its web animation, then the picker closes.
        let cardBtn = cardViews[id]
        switch mode {
        case .applySticker, .buySticker:
            flyStickerThenPop(onto: cardBtn, cardId: id)
        case .removal, .swap:
            crumpleThenClose(cardBtn, cardId: id)
        case .strip:
            // The CARD stays; its stickers are torn off it. Crumpling the
            // whole card said "removed", which is the Purge animation and the
            // exact wrong story for a Cleanse.
            peelStickerThenClose(cardBtn, cardId: id)
        case .service(_, let serviceId):
            // v7.25: the Scrub flings the card's OWN chips off it, one by one
            // (the stickers and curses visibly leave); the Copier's pick is
            // NAMED, not changed — the choose idiom.
            if serviceId == "scrub" { flingChipsThenClose(cardBtn, cardId: id) }
            else { close(after: 0.12, cardId: id) }
        case .choose:
            // Nothing happened TO the card — it was named, not changed. The
            // crumple would read as "this card is gone", which is the exact
            // opposite of what a Duplicate source pick means.
            close(after: 0.12, cardId: id)
        }
    }

    /// Web `flyStickerToCard` + `saFlash`/`saSpark`: the banner's sticker chip
    /// flies to the chosen card (0.45s, straight line, shrink to 0.55), the
    /// card repaints with its new badge and pops (1 → 1.22 → 1.08 → 1 over
    /// 0.85s) with a rising ✨, and the picker closes 0.4s after landing.
    private func flyStickerThenPop(onto btn: UIButton?, cardId id: Int) {
        guard let btn else { close(after: 0.4, cardId: id); return }
        let start = bannerIcon.convert(bannerIcon.bounds, to: view)
        let ghost = UIImageView(image: bannerIcon.image)
        ghost.frame = start
        ghost.contentMode = .scaleAspectFit
        ghost.layer.magnificationFilter = .nearest
        view.addSubview(ghost)
        let target = btn.convert(btn.bounds, to: view)
        let fly = UIViewPropertyAnimator(duration: 0.45,
                                         controlPoint1: CGPoint(x: 0.3, y: 0.7),
                                         controlPoint2: CGPoint(x: 0.3, y: 1)) {
            ghost.center = CGPoint(x: target.midX, y: target.midY)
            ghost.transform = CGAffineTransform(scaleX: 0.55, y: 0.55)
            ghost.alpha = 0.85
        }
        fly.addCompletion { [weak self] _ in
            guard let self else { return }
            ghost.removeFromSuperview()
            self.repaintCard(id)
            self.popCard(btn)
            self.close(after: 0.4, cardId: id)
        }
        fly.startAnimation()
    }

    /// Re-show the card with its just-applied sticker (fresh face + icons) so
    /// the player SEES the sticker land before the picker drops.
    private func repaintCard(_ id: Int) {
        guard let btn = cardViews[id],
              let fresh = campaign.getRunDeck().first(where: { $0.id == id }) else { return }
        btn.setImage(CardArt.image(CardArt.Face(fresh), scale: .half), for: .normal)
        btn.subviews.filter { $0 is UILabel || $0.tag == 909 }.forEach { $0.removeFromSuperview() }
        if let row = stickerChipOverlay(for: fresh) {
            row.tag = 909
            btn.addSubview(row)
        }
    }

    /// `saFlash` + `saSpark`: the landing pop and a drifting sparkle.
    private func popCard(_ btn: UIButton) {
        UIView.animateKeyframes(withDuration: 0.85, delay: 0, options: [.calculationModeCubic]) {
            UIView.addKeyframe(withRelativeStartTime: 0, relativeDuration: 0.22) {
                btn.transform = CGAffineTransform(scaleX: 1.22, y: 1.22)
            }
            UIView.addKeyframe(withRelativeStartTime: 0.22, relativeDuration: 0.33) {
                btn.transform = CGAffineTransform(scaleX: 1.08, y: 1.08)
            }
            UIView.addKeyframe(withRelativeStartTime: 0.55, relativeDuration: 0.45) {
                btn.transform = .identity
            }
        }
        let spark = CRTKit.label("✨", size: 18, color: CRT.gold)
        spark.frame = CGRect(x: btn.bounds.width - 18, y: -6, width: 24, height: 24)
        btn.addSubview(spark)
        UIView.animate(withDuration: 0.85, delay: 0, options: [.curveEaseOut]) {
            spark.transform = CGAffineTransform(translationX: 4, y: -20)
            spark.alpha = 0
        } completion: { _ in spark.removeFromSuperview() }
    }

    /// Web `saRemove`: a brief grow+tilt, then the crumple — scale 0.2,
    /// rotate −10°, fade — over 0.72s, then close.
    /// CLEANSE: the sticker peels OFF and flutters away while the card gives
    /// one relieved shake and stays exactly where it is. The opposite reading
    /// of the crumple — nothing is lost but the mark.
    private func peelStickerThenClose(_ btn: UIButton?, cardId id: Int) {
        guard let btn else { close(after: 0.4, cardId: id); return }
        // A scrap torn off the card's face, flicked away and spun off.
        let scrap = UIView(frame: CGRect(x: 0, y: 0, width: 18, height: 18))
        scrap.center = CGPoint(x: btn.frame.midX, y: btn.frame.midY - btn.frame.height * 0.18)
        scrap.backgroundColor = CRT.cardFace
        scrap.layer.borderWidth = 1
        scrap.layer.borderColor = CRT.ink.cgColor
        view.addSubview(scrap)
        UIView.animate(withDuration: 0.42, delay: 0, options: [.curveEaseIn]) {
            scrap.center = CGPoint(x: scrap.center.x + 34, y: scrap.center.y - 54)
            scrap.transform = CGAffineTransform(rotationAngle: .pi / 3).scaledBy(x: 0.5, y: 0.5)
            scrap.alpha = 0
        } completion: { _ in scrap.removeFromSuperview() }
        // …and the card itself shakes off what was stuck to it.
        UIView.animateKeyframes(withDuration: 0.44, delay: 0, options: [.calculationModeCubic]) {
            UIView.addKeyframe(withRelativeStartTime: 0, relativeDuration: 0.34) {
                btn.transform = CGAffineTransform(rotationAngle: -.pi / 90).scaledBy(x: 1.06, y: 1.06)
            }
            UIView.addKeyframe(withRelativeStartTime: 0.34, relativeDuration: 0.33) {
                btn.transform = CGAffineTransform(rotationAngle: .pi / 90)
            }
            UIView.addKeyframe(withRelativeStartTime: 0.67, relativeDuration: 0.33) {
                btn.transform = .identity
            }
        }
        close(after: 0.6, cardId: id)
    }

    /// SCRUB (v7.25): every sticker chip on the chosen card lifts off it in
    /// turn — up and away, spinning, fading — then the card gives a small
    /// shake and the picker closes on a bare card. The chips animated are the
    /// card's REAL chip overlay (tag 909), so what leaves is exactly what was
    /// on it; the underlying image is the bare face already (the scrub ran at
    /// confirm), so nothing snaps back.
    private func flingChipsThenClose(_ btn: UIButton?, cardId id: Int) {
        guard let btn, let row = btn.viewWithTag(909) else { peelStickerThenClose(btn, cardId: id); return }
        let chips = row.subviews
        guard !chips.isEmpty else { peelStickerThenClose(btn, cardId: id); return }
        // Lift each chip into the picker's own coordinate space so the flight
        // isn't clipped by the card button.
        for (i, chip) in chips.enumerated() {
            let frame = chip.convert(chip.bounds, to: view)
            guard let snap = chip.snapshotView(afterScreenUpdates: false) else { continue }
            snap.frame = frame
            view.addSubview(snap)
            chip.isHidden = true
            let dx: CGFloat = i % 2 == 0 ? 26 : -22
            UIView.animate(withDuration: 0.5, delay: 0.09 * Double(i), options: [.curveEaseIn]) {
                snap.center = CGPoint(x: frame.midX + dx, y: frame.midY - 64 - CGFloat(i) * 6)
                snap.transform = CGAffineTransform(rotationAngle: i % 2 == 0 ? .pi / 3 : -.pi / 3)
                    .scaledBy(x: 0.5, y: 0.5)
                snap.alpha = 0
            } completion: { _ in snap.removeFromSuperview() }
        }
        Sound.shared.stripSticker()
        let shakeDelay = 0.09 * Double(chips.count)
        UIView.animateKeyframes(withDuration: 0.4, delay: shakeDelay, options: [.calculationModeCubic]) {
            UIView.addKeyframe(withRelativeStartTime: 0, relativeDuration: 0.34) {
                btn.transform = CGAffineTransform(rotationAngle: -.pi / 90).scaledBy(x: 1.06, y: 1.06)
            }
            UIView.addKeyframe(withRelativeStartTime: 0.34, relativeDuration: 0.33) {
                btn.transform = CGAffineTransform(rotationAngle: .pi / 90)
            }
            UIView.addKeyframe(withRelativeStartTime: 0.67, relativeDuration: 0.33) {
                btn.transform = .identity
            }
        }
        close(after: shakeDelay + 0.7, cardId: id)
    }

    private func crumpleThenClose(_ btn: UIButton?, cardId id: Int) {
        UIView.animateKeyframes(withDuration: 0.72, delay: 0, options: [.calculationModeCubic]) {
            UIView.addKeyframe(withRelativeStartTime: 0, relativeDuration: 0.28) {
                btn?.transform = CGAffineTransform(scaleX: 1.12, y: 1.12).rotated(by: .pi / 60)
            }
            UIView.addKeyframe(withRelativeStartTime: 0.28, relativeDuration: 0.72) {
                btn?.transform = CGAffineTransform(scaleX: 0.2, y: 0.2).rotated(by: -.pi / 18)
                btn?.alpha = 0
            }
        } completion: { [weak self] _ in
            self?.close(after: 0, cardId: id)
        }
    }

    private func close(after delay: TimeInterval, cardId id: Int) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self else { return }
            // Report only once this modal is GONE — the completion often
            // presents the next picker in a walk, and UIKit silently drops a
            // present() issued while a dismissal is still in flight.
            let done = self.completion
            self.dismiss(animated: false) { done(id) }
        }
    }

    private func closeTapped() {
        guard !busy else { return }
        let done = completion
        dismiss(animated: false) { done(nil) }
    }

    /// Backdrop tap = cancel, exactly like ✕ (never when forced) — EXCEPT when
    /// a Skip exists: the tap off the sheet must never be a softer exit than
    /// the buttons offer, so it routes into the same confirmed-skip path
    /// instead of silently closing (the Queen's gift used to lose its confirm
    /// this way). With ✕ hidden and no Skip there is no tap-out at all.
    @objc private func scrimTapped() {
        guard !effectivelyForced, !busy, !prompt.isShowing else { return }
        if showsSkip { skipTapped(); return }
        guard !hidesClose else { return }
        closeTapped()
    }

    /// Autopilot: select the first eligible card and confirm straight through.
    func autopilotConfirm() {
        guard !busy else { return }
        guard let card = deck.first(where: { eligible($0) }) else {
            let done = completion
            dismiss(animated: false) { done(nil) }
            return
        }
        selectedId = card.id
        prompt.hide()
        confirm()
    }

    private func skipTapped() {
        guard !busy, !prompt.isShowing else { return }
        // Use-or-confirmed-skip: declining a held item is destructive (no
        // refund), so it rides the shared bottom prompt bar like every other
        // confirmation — never a one-tap dismiss. The copy NAMES what is lost:
        // "Skip" alone read as "decide later", and the item is gone for good.
        let what: String
        switch mode {
        case .applySticker(let t):
            let label = GameData.shared.stickerTypes.get(t)?.label ?? "this sticker"
            what = "Discard \(label)? It is gone for good."
        case .swap(let trayIndex, _):
            let tray = campaign.getPackTray()
            let name = trayIndex < tray.count ? trayCardName(tray[trayIndex]) : "this card"
            what = "Discard \(name)? It is gone for good."
        default:
            what = "Skip this card?"
        }
        prompt.show(what, actions: [
            .init("Back", role: .plain) { [weak self] in self?.prompt.hide() },
            .init(what.hasPrefix("Discard") ? "Discard" : "Skip", role: .danger) { [weak self] in self?.confirmSkip() },
        ]) { [weak self] in self?.prompt.hide() }
    }

    private func confirmSkip() {
        guard !busy else { return }
        prompt.hide()
        // A confirmed skip is a real DISCARD, not a deferral: the held tray
        // card / inventory sticker is dropped for good (no refund), so a
        // committed walk can move on and nothing lingers to re-gate GO TO MAP.
        var mutated = false
        switch mode {
        case .swap(let trayIndex, _): mutated = campaign.discardPackCard(trayIndex)
        case .applySticker(let t): mutated = campaign.useStickerFromInventory(t)
        default: break
        }
        if mutated { PersistenceHolder.shared?.checkpoint(campaign) }
        // Report after the dismissal lands — the completion often presents the
        // walk's NEXT picker, and UIKit drops a present() mid-dismissal.
        let done = completion
        dismiss(animated: false) { done(nil) }
    }
}

/// A hook the flows use to checkpoint after a mutation. Chunk D's campaign
/// shell installs the real persistence; screens call through this so they
/// never need to know whether a save layer exists yet.
public protocol CampaignCheckpointing: AnyObject {
    func checkpoint(_ campaign: CampaignState)
}
public enum PersistenceHolder {
    public static weak var shared: CampaignCheckpointing?
}
