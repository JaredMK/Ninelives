import UIKit
import GameCore

extension NSAttributedString.Key {
    /// The keyword id a run belongs to (v7.16) — what a tap looks up.
    static let keywordId = NSAttributedString.Key("ninelives.keywordId")
}

/// KEYWORD TEXT (v7.16) — the ONE way item copy reaches the screen. Markup
/// (`[[id]]` / `[[id|display]]`, see GameCore.Keywords) becomes prose runs in
/// the caller's colour with each keyword BOLD and GOLD (the tutorial's
/// emphasis colour — the phosphor glow stays reserved for live values),
/// tagged with `.keywordId` so a tap can find it. `KeywordLabel` renders and
/// hit-tests one on UIKit; DealScene does the same for its baked SpriteKit
/// help; `KeywordPopup` is the shared definition card either one opens.
enum KeywordText {
    /// The keyword colour (styleguide: gold is the emphasis accent).
    static let color = CRT.gold

    static func attributed(_ markup: String, size: CGFloat, color: UIColor,
                           display: Bool = false, glow: Bool = false) -> NSAttributedString {
        let out = NSMutableAttributedString()
        for seg in Keywords.parse(markup) {
            switch seg {
            case .text(let t):
                out.append(CRTKit.attributed(t, size: size, color: color, display: display, glow: glow))
            case .keyword(let id, let shown):
                let run = NSMutableAttributedString(
                    attributedString: CRTKit.attributed(shown, size: size, color: KeywordText.color,
                                                        display: display, glow: glow, bold: true))
                run.addAttribute(.keywordId, value: id, range: NSRange(location: 0, length: run.length))
                out.append(run)
            }
        }
        return out
    }

    /// A ready label for a markup string — tappable when it holds a keyword.
    static func label(_ markup: String, size: CGFloat, color: UIColor = CRT.cardFace,
                      display: Bool = false, glow: Bool = false) -> KeywordLabel {
        let l = KeywordLabel()
        l.attributedText = attributed(markup, size: size, color: color, display: display, glow: glow)
        l.numberOfLines = 0
        l.lineBreakMode = .byWordWrapping
        return l
    }

    /// The keyword run under character `index`, if any.
    static func keyword(at index: Int, in text: NSAttributedString) -> (id: String, range: NSRange)? {
        guard index >= 0, index < text.length else { return nil }
        var range = NSRange(location: 0, length: 0)
        guard let id = text.attribute(.keywordId, at: index, effectiveRange: &range) as? String else { return nil }
        return (id, range)
    }

    static func containsKeyword(_ text: NSAttributedString?) -> Bool {
        guard let text, text.length > 0 else { return false }
        var found = false
        text.enumerateAttribute(.keywordId, in: NSRange(location: 0, length: text.length)) { v, _, stop in
            if v != nil { found = true; stop.pointee = true }
        }
        return found
    }

    /// TextKit twin of a label's layout: the character under `point` and the
    /// rect of a character range, for hit-testing an attributed block laid
    /// out at `width` (line fragment padding 0, like UILabel / draw(with:)).
    final class Layout {
        private let storage: NSTextStorage
        private let manager = NSLayoutManager()
        private let container: NSTextContainer
        init(_ text: NSAttributedString, width: CGFloat, alignment: NSTextAlignment = .natural,
             maxLines: Int = 0) {
            let m = NSMutableAttributedString(attributedString: text)
            if alignment != .natural {
                // A label's own alignment lives outside the string — fold it
                // in so the twin wraps the same lines at the same x.
                m.enumerateAttribute(.paragraphStyle, in: NSRange(location: 0, length: m.length)) { v, r, _ in
                    let p = (v as? NSParagraphStyle)?.mutableCopy() as? NSMutableParagraphStyle ?? NSMutableParagraphStyle()
                    p.alignment = alignment
                    m.addAttribute(.paragraphStyle, value: p, range: r)
                }
            }
            storage = NSTextStorage(attributedString: m)
            container = NSTextContainer(size: CGSize(width: width, height: .greatestFiniteMagnitude))
            container.lineFragmentPadding = 0
            container.maximumNumberOfLines = maxLines
            manager.addTextContainer(container)
            storage.addLayoutManager(manager)
        }
        var usedHeight: CGFloat { manager.usedRect(for: container).height }
        func characterIndex(at p: CGPoint) -> Int? {
            let glyph = manager.glyphIndex(for: p, in: container, fractionOfDistanceThroughGlyph: nil)
            guard glyph < manager.numberOfGlyphs else { return nil }
            let rect = manager.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: container)
            guard rect.insetBy(dx: -2, dy: -2).contains(p) else { return nil }
            return manager.characterIndexForGlyph(at: glyph)
        }
        func rect(for chars: NSRange) -> CGRect {
            let glyphs = manager.glyphRange(forCharacterRange: chars, actualCharacterRange: nil)
            return manager.boundingRect(forGlyphRange: glyphs, in: container)
        }
    }
}

/// A UILabel that opens the keyword definition popup for the keyword under
/// a tap. Drop-in for any label showing item copy (the CardInfo block, the
/// store detail, the map shell's help, the overlays' captions).
final class KeywordLabel: UILabel {
    private lazy var tap = UITapGestureRecognizer(target: self, action: #selector(tapped(_:)))

    override init(frame: CGRect) {
        super.init(frame: frame)
        addGestureRecognizer(tap)
    }
    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not supported") }

    override var attributedText: NSAttributedString? {
        didSet { isUserInteractionEnabled = KeywordText.containsKeyword(attributedText) }
    }

    @objc private func tapped(_ g: UITapGestureRecognizer) {
        guard let text = attributedText else { return }
        let layout = KeywordText.Layout(text, width: bounds.width, alignment: textAlignment,
                                        maxLines: numberOfLines)
        // UILabel centres its text vertically inside its bounds.
        let yOff = max(0, (bounds.height - layout.usedHeight) / 2)
        var p = g.location(in: self)
        p.y -= yOff
        guard let idx = layout.characterIndex(at: p),
              let hit = KeywordText.keyword(at: idx, in: text) else { return }
        var r = layout.rect(for: hit.range)
        r.origin.y += yOff
        KeywordPopup.show(hit.id, from: self, rect: r)
    }
}

/// THE DEFINITION CARD (v7.16): the keyword's term over its definition, on
/// the standard pixel panel, seated under (or over) the tapped word. One at
/// a time; a transparent catcher over the whole window dismisses it on the
/// next tap anywhere and swallows that tap — the standard scrim rule.
final class KeywordPopup: UIView {
    private static weak var current: KeywordPopup?

    /// `rect` is the tapped keyword's frame in `view`'s coordinates.
    static func show(_ id: String, from view: UIView, rect: CGRect) {
        guard let def = Keywords.entry(id), let window = view.window else { return }
        dismissCurrent()
        let anchor = view.convert(rect, to: window)
        let popup = KeywordPopup(def: def, anchor: anchor, in: window)
        window.addSubview(popup)
        current = popup
        popup.alpha = 0
        UIView.animate(withDuration: 0.12) { popup.alpha = 1 }
    }

    static func dismissCurrent() {
        current?.removeFromSuperview()
        current = nil
    }

    private init(def: KeywordDef, anchor: CGRect, in window: UIView) {
        super.init(frame: window.bounds)
        autoresizingMask = [.flexibleWidth, .flexibleHeight]
        backgroundColor = .clear
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(awayTapped)))

        let panel = PixelPanelView(face: CRT.feltDeep, border: CRT.gold)
        let w = min(300, window.bounds.width - 24)
        let title = CRTKit.label(def.term, size: 16, color: KeywordText.color, display: true)
        let body = CRTKit.label(def.definition, size: 16, color: CRT.cardFace)
        body.numberOfLines = 0
        body.lineBreakMode = .byWordWrapping
        let titleH = ceil(title.sizeThatFits(CGSize(width: w - 24, height: 60)).height)
        let bodyH = ceil(body.sizeThatFits(CGSize(width: w - 24, height: 400)).height)
        let h = 10 + titleH + 6 + bodyH + 12
        title.frame = CGRect(x: 12, y: 10, width: w - 24, height: titleH)
        body.frame = CGRect(x: 12, y: 10 + titleH + 6, width: w - 24, height: bodyH)
        panel.addSubview(title)
        panel.addSubview(body)
        // Under the word when it fits, over it otherwise; clamped to the
        // window's sides and the safe area.
        let safe = window.safeAreaInsets
        var x = anchor.midX - w / 2
        x = min(max(x, 12), window.bounds.width - w - 12)
        var y = anchor.maxY + 8
        if y + h > window.bounds.height - safe.bottom - 12 {
            y = max(safe.top + 12, anchor.minY - h - 8)
        }
        panel.frame = CGRect(x: x.rounded(), y: y.rounded(), width: w, height: h)
        addSubview(panel)
    }
    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not supported") }

    @objc private func awayTapped() { KeywordPopup.dismissCurrent() }
}
