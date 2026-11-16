import UIKit
import GameCore

/// v7.33 DEBUG — THE PRICE EDITOR. Every ACTIVE item, grouped by class, with
/// its name, its current price on a stepper, and (for registry items) its
/// rarity tier on a cycling chip. An edit writes a `Tuning` override: it
/// applies to the very next price read (so the next store roll at the
/// latest), persists across launches, and is marked gold here. RESET ALL TO
/// DATA FILE drops every override. Nothing on this screen touches items.js.
final class PriceEditorViewController: UIViewController {

    private struct Entry {
        let klass: String
        let id: String
        let label: String
        /// The price with no override (the selected ladder's).
        let base: () -> Double
        /// The data file's tier; nil = this row has no tier (a service).
        let dataTier: String?
    }

    private let scroll = UIScrollView()
    private let content = UIView()
    private let titleLabel = CRTKit.label("PRICE EDITOR", size: 16, color: CRT.phosphor, display: true, glow: true)
    private let countLabel = UILabel()
    private let closeButton = PixelButtonView("X", role: .plain, fontSize: 16)
    private let resetButton = PixelButtonView("RESET ALL TO DATA FILE", role: .danger, fontSize: 14)
    private var builtWidth: CGFloat = 0
    /// Per-row repainters, so one edit redraws one row.
    private var repaint: [String: () -> Void] = [:]

    override var prefersStatusBarHidden: Bool { true }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = CRT.feltDeep
        view.addSubview(titleLabel)
        view.addSubview(countLabel)
        closeButton.onTap = { [weak self] in self?.dismiss(animated: false) }
        view.addSubview(closeButton)
        resetButton.onTap = { [weak self] in
            Tuning.shared.resetPricesAndTiers()
            self?.repaint.values.forEach { $0() }
            self?.refreshCount()
        }
        view.addSubview(resetButton)
        view.addSubview(scroll)
        scroll.addSubview(content)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let b = view.bounds, top = view.safeAreaInsets.top + 10
        titleLabel.frame = CGRect(x: 16, y: top, width: b.width - 80, height: 22)
        closeButton.frame = CGRect(x: b.width - 52, y: top - 4, width: 36, height: 34)
        countLabel.frame = CGRect(x: 16, y: top + 26, width: b.width - 32, height: 18)
        resetButton.frame = CGRect(x: 16, y: top + 50, width: b.width - 32, height: 36)
        scroll.frame = CGRect(x: 0, y: top + 96, width: b.width,
                              height: b.height - top - 96 - view.safeAreaInsets.bottom)
        if builtWidth != b.width { builtWidth = b.width; build() }
    }

    // MARK: - Entries

    private func entries() -> [(String, [Entry])] {
        let data = GameData.shared
        func defs(_ list: [ItemDef], _ klass: String) -> [Entry] {
            list.filter { !$0.cursed && !$0.inactive }.map { d in
                Entry(klass: klass, id: d.id, label: d.label,
                      base: { Tuning.shared.isOn(.newPriceLadder) ? d.dataPrice : (d.legacyPrice ?? d.dataPrice) },
                      dataTier: d.dataTier)
            }
        }
        let store = data.items.store
        func fixed(_ id: String, _ label: String, _ price: Double) -> Entry {
            Entry(klass: "service", id: id, label: label, base: { price }, dataTier: nil)
        }
        return [
            ("STICKERS", defs(data.items.stickers, "sticker")),
            ("PILLARS", defs(data.items.pillars, "pillar")),
            ("BASES", defs(data.items.bases, "base")),
            // Same-Powers sell only as the Mystery slot: one price for the class.
            ("SAME-POWER", [fixed("mysterySamePower", store.mysterySamePower.label, store.mysterySamePower.price)]),
            ("PACKS", defs(data.items.packs, "pack")),
            ("SERVICES", [fixed("removal", "\(store.removal.label) · first use", store.removal.price),
                          fixed("card", "\(store.card.label) · single", store.card.price)]
                         + store.services.map { fixed($0.id, $0.label, $0.price) }),
        ]
    }

    private func refreshCount() {
        let n = Tuning.shared.overriddenKeys.count
        countLabel.attributedText = CRTKit.attributed(
            n == 0 ? "Every price and tier is the data file's." : "\(n) item\(n == 1 ? "" : "s") overridden (gold).",
            size: 14, color: n == 0 ? CRT.muted : CRT.gold)
        resetButton.isEnabled = n > 0
    }

    // MARK: - Build

    private func build() {
        content.subviews.forEach { $0.removeFromSuperview() }
        repaint.removeAll()
        let w = builtWidth - 32
        var y: CGFloat = 4
        for (title, list) in entries() {
            let h = CRTKit.label(title, size: 14, color: CRT.gold, display: true)
            h.frame = CGRect(x: 16, y: y, width: w, height: 18)
            content.addSubview(h)
            y += 24
            for e in list {
                content.addSubview(row(e, width: w, y: y))
                y += 38
            }
            y += 10
        }
        content.frame = CGRect(x: 0, y: 0, width: builtWidth, height: y)
        scroll.contentSize = CGSize(width: builtWidth, height: y)
        refreshCount()
    }

    private func row(_ e: Entry, width w: CGFloat, y: CGFloat) -> UIView {
        let row = UIView(frame: CGRect(x: 16, y: y, width: w, height: 34))
        let name = UILabel()
        name.lineBreakMode = .byTruncatingTail
        let hasTier = e.dataTier != nil
        // name | [tier] | − | price | +
        let stepW: CGFloat = 32, priceW: CGFloat = 62, tierW: CGFloat = hasTier ? 44 : 0
        let controls = stepW * 2 + priceW + tierW + (hasTier ? 6 : 0) + 8
        name.frame = CGRect(x: 0, y: 0, width: w - controls - 4, height: 34)
        row.addSubview(name)
        var x = w - controls + 4
        let tier = PixelButtonView("", role: .plain, fontSize: 14)
        if hasTier {
            tier.frame = CGRect(x: x, y: 1, width: tierW, height: 32)
            row.addSubview(tier)
            x += tierW + 6
        }
        let minus = PixelButtonView("−", role: .plain, fontSize: 18)
        minus.frame = CGRect(x: x, y: 1, width: stepW, height: 32)
        row.addSubview(minus)
        x += stepW + 2
        let price = UILabel()
        price.textAlignment = .center
        price.frame = CGRect(x: x, y: 0, width: priceW, height: 34)
        row.addSubview(price)
        x += priceW + 2
        let plus = PixelButtonView("+", role: .plain, fontSize: 18)
        plus.frame = CGRect(x: x, y: 1, width: stepW, height: 32)
        row.addSubview(plus)

        func current() -> Double { Tuning.shared.priceOverride(klass: e.klass, id: e.id) ?? e.base() }
        let paint = { [weak self] in
            let pOver = Tuning.shared.priceOverride(klass: e.klass, id: e.id)
            let tOver = Tuning.shared.tierOverride(klass: e.klass, id: e.id)
            let over = pOver != nil || tOver != nil
            name.attributedText = CRTKit.attributed(e.label, size: 16, color: over ? CRT.gold : CRT.cardFace)
            let text = NSMutableAttributedString(attributedString:
                CRTKit.attributed("◉\(Int(current()))", size: 18, color: pOver != nil ? CRT.gold : CRT.cardFace))
            if pOver != nil {
                text.append(CRTKit.attributed(" \(Int(e.base()))", size: 14, color: CRT.muted))
            }
            price.attributedText = text
            if let data = e.dataTier {
                let t = tOver ?? data
                tier.setTitle(t == "rare" ? "RARE" : (t == "uncommon" ? "UNC" : "COM"))
                tier.setRole(tOver != nil ? .gold : .plain)
            }
            self?.refreshCount()
        }
        func set(_ v: Double) {
            let clamped = min(99, max(0, v))
            // Back on the data value = no override at all.
            Tuning.shared.setPrice(klass: e.klass, id: e.id, clamped == e.base() ? nil : clamped)
            paint()
        }
        minus.onTap = { set(current() - 1) }
        plus.onTap = { set(current() + 1) }
        tier.onTap = {
            guard let data = e.dataTier else { return }
            let order = ItemData.tiers
            let now = Tuning.shared.tierOverride(klass: e.klass, id: e.id) ?? data
            let next = order[((order.firstIndex(of: now) ?? 0) + 1) % order.count]
            Tuning.shared.setTier(klass: e.klass, id: e.id, next == data ? nil : next)
            paint()
        }
        repaint[Tuning.key(e.klass, e.id)] = paint
        paint()
        return row
    }
}
