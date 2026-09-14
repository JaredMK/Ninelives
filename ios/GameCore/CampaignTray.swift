import Foundation

/// The pending pack tray + permanent deck surgery — ported verbatim from the
/// web campaign's tray block. Store card buys and pack picks HOLD their cards
/// here; each is then swapped into the deck (replacing a card of the player's
/// choice), or declined. The tray cap is infinite, like the web's.
extension CampaignState {

    // MARK: - Pack tray

    public func packTrayCount() -> Int { packTray.count }

    public func getPackTray() -> [CardSpec] { packTray }

    /// Hold a revealed card-pack pick. Mirrors `addPackCard` (cap = ∞).
    @discardableResult
    public func addPackCard(_ card: CardSpec) -> Bool {
        packTray.append(card)
        return true
    }

    /// Decline a held pack card (no refund — the pack was already paid for).
    @discardableResult
    public func discardPackCard(_ index: Int) -> Bool {
        guard index >= 0, index < packTray.count else { return false }
        packTray.remove(at: index)
        return true
    }

    /// Take a held pack card OUT of the tray (pre-run replacement).
    public func takePackCard(_ index: Int) -> CardSpec? {
        guard index >= 0, index < packTray.count else { return nil }
        return packTray.remove(at: index)
    }

    /// PERMANENT deck replacement: remove `dealtId` from the campaign deck (its
    /// stickers gone forever) and put the tray card in its place. A BLANK tray
    /// card is a removal tool — it removes the chosen card and adds nothing, so
    /// the deck shrinks by one. Returns the inserted card, or nil on failure.
    @discardableResult
    public func replaceDeckCard(_ dealtId: Int, trayIndex: Int) -> CardSpec? {
        guard let di = baseDeck.firstIndex(where: { $0.id == dealtId }) else { return nil }
        guard trayIndex >= 0, trayIndex < packTray.count else { return nil }
        let packCard = packTray.remove(at: trayIndex)
        baseDeck.remove(at: di)
        if packCard.blank {
            if let oi = ownedIds.firstIndex(of: dealtId) { ownedIds.remove(at: oi) }
            return packCard
        }
        // The catalog holds the card exactly once (a store card buy may have
        // pre-registered it at purchase time).
        if !baseDeck.contains(where: { $0.id == packCard.id }) { baseDeck.append(packCard) }
        // The OWNED set follows the swap IN PLACE, so the deck view and the
        // count agree (the web's #1 bugfix).
        if let oi = ownedIds.firstIndex(of: dealtId) { ownedIds[oi] = packCard.id }
        else if !ownedIds.contains(packCard.id) { ownedIds.append(packCard.id) }
        return packCard
    }

    // MARK: - Sticker inventory grants + strips

    /// Keep a revealed STICKER-pack pick: straight into the normal inventory
    /// (no cost — the pack was already paid for).
    @discardableResult
    public func addStickerToInventory(_ id: String) -> Bool {
        guard data.stickerTypes.get(id) != nil else { return false }
        stickerInventory[id, default: 0] += 1
        PlacementLog.noteOrigin(id, "pack")
        return true
    }

    /// Remove ONE random sticker instance from a card. Serves the Two's
    /// stickerTheft (its caller loops until the card is bare); the Queen's
    /// Cleanse picker uses stripAllStickersFrom instead (v6.64). Randomness
    /// defaults to the ACTION stream (SEED1 — a refresh can't fish for a
    /// different sticker). Returns the removed type id, or nil when the card
    /// carries none.
    @discardableResult
    public func removeRandomStickerFrom(_ cardId: Int, rng: RNG? = nil) -> String? {
        let r = rng ?? actRng()
        guard let ci = baseDeck.firstIndex(where: { $0.id == cardId }),
              !baseDeck[ci].stickers.isEmpty else { return nil }
        let at = r.index(baseDeck[ci].stickers.count)
        let typeId = baseDeck[ci].stickers[at].type
        baseDeck[ci].stickers.remove(at: at)
        return typeId
    }

    /// THE QUEEN'S CLEANSE (v6.64): strip EVERY sticker from the chosen card —
    /// it used to remove ONE random sticker while the reveal said "strip the
    /// stickers", so the card now comes back bare. No randomness, so nothing
    /// to seed. Returns the removed type ids (the debug log names them), or
    /// [] when the card carries none.
    @discardableResult
    public func stripAllStickersFrom(_ cardId: Int) -> [String] {
        guard let ci = baseDeck.firstIndex(where: { $0.id == cardId }),
              !baseDeck[ci].stickers.isEmpty else { return [] }
        let removed = baseDeck[ci].stickers.map { $0.type }
        baseDeck[ci].stickers.removeAll()
        let names = removed.map { data.stickerTypes.get($0)?.label ?? $0 }
        DebugEventLog.shared.add("mystery: Cleanse stripped \(names.joined(separator: " + ")) from card \(cardId)")
        return removed
    }

    /// THE OLD JOKER's strip-everything offer (v7.19): strip EVERY sticker from
    /// every OWNED card — curses included; he takes those too at the same
    /// per-sticker price. Only ever runs between deals (a mystery-node offer),
    /// so no live board can be holding one of these cards. baseDeck stays the
    /// one source of truth (ownedIds untouched — the cards remain, just bare).
    /// Returns (total, curses) removed.
    @discardableResult
    public func stripEveryStickerFromDeck() -> (total: Int, curses: Int) {
        var total = 0, curses = 0
        for i in baseDeck.indices where ownedIds.contains(baseDeck[i].id) {
            for s in baseDeck[i].stickers {
                total += 1
                if data.stickerTypes.get(s.type)?.cursed == true { curses += 1 }
            }
            baseDeck[i].stickers.removeAll()
        }
        if total > 0 {
            DebugEventLog.shared.add("joker: stripped \(total) sticker\(total == 1 ? "" : "s") (\(curses) cursed) off the deck")
        }
        return (total, curses)
    }

    /// Duplicate sticker: deep-copy a persistent card into the pack tray with
    /// a fresh id, fully independent of the source. Returns the copy.
    @discardableResult
    public func duplicateCard(_ cardId: Int) -> CardSpec? {
        guard let src = findById(cardId) else { return nil }
        var copy = src
        copy.id = nextCardId
        nextCardId += 1
        packTray.append(copy)
        return copy
    }

    /// SEED1: a player-seeded run plays normally but banks NO progression.
    public func isExhibition() -> Bool { exhibition }

    /// The ACTION stream (persisted counter): player-choice randomness replays
    /// per action sequence — a refresh can never fish for a different roll.
    public func actionRng() -> RNG { actRng() }

    /// Drop the saved offer so the next store visit rolls fresh.
    public func discardStoreOffer() { storeOffer = nil }

    /// Compound: persist a card's lifetime correct-guess count on its identity.
    public func setCompoundHits(_ id: Int, _ n: Int) {
        guard let i = baseDeck.firstIndex(where: { $0.id == id }) else { return }
        baseDeck[i].compoundHits = n
    }

    /// Snowball Bury: the same win-only write-back contract.
    public func setSnowball(_ id: Int, _ n: Int) {
        guard let i = baseDeck.firstIndex(where: { $0.id == id }) else { return }
        baseDeck[i].snowball = n
    }

    /// v6.85 CONVERSION durability: remove one `from` instance (when given)
    /// and append `to` (when given) on the persistent card. Validation
    /// happened engine-side at the roll — this is the write, not a gate.
    @discardableResult
    public func convertStickerOnCard(_ id: Int, from: String?, to: String?) -> Bool {
        guard let i = baseDeck.firstIndex(where: { $0.id == id }) else { return false }
        if let from {
            guard let at = baseDeck[i].stickers.firstIndex(where: { $0.type == from }) else { return false }
            baseDeck[i].stickers.remove(at: at)
        }
        if let to, data.stickerTypes.get(to) != nil {
            // v6.91: the conversion's provenance rides the durable record.
            baseDeck[i].stickers.append(StickerRecord(type: to, convertedFrom: from))
        }
        return true
    }

    /// Destroy `count` instances of one sticker type on a card (peels).
    @discardableResult
    public func removeStickerInstances(_ id: Int, _ typeId: String, _ count: Int) -> Int {
        guard let i = baseDeck.firstIndex(where: { $0.id == id }) else { return 0 }
        var removed = 0
        for _ in 0..<count {
            guard let at = baseDeck[i].stickers.firstIndex(where: { $0.type == typeId }) else { break }
            baseDeck[i].stickers.remove(at: at)
            removed += 1
        }
        return removed
    }

    /// Durable value change (Rank Setter's setValue): write the new rank onto the
    /// persistent card so it survives every redeal this run.
    @discardableResult
    public func randomizeCard(_ id: Int, to value: Int) -> Bool {
        guard let i = baseDeck.firstIndex(where: { $0.id == id }) else { return false }
        baseDeck[i].currentRank = max(minRank, min(maxRank, value))
        return true
    }

    // MARK: - Sell-and-destroy (the store's SELL1 rule)

    /// A sold item never returns to the player: these drop one inventory copy
    /// for good (the displaced-item destroy the buy-replace flow needs).
    @discardableResult
    public func discardPillarFromInventory(_ id: String) -> Bool {
        guard (pillarInventory[id] ?? 0) > 0 else { return false }
        pillarInventory[id]! -= 1
        if pillarInventory[id] == 0 { pillarInventory[id] = nil }
        return true
    }

    @discardableResult
    public func discardBaseFromInventory(_ id: String) -> Bool {
        guard (baseInventory[id] ?? 0) > 0 else { return false }
        baseInventory[id]! -= 1
        if baseInventory[id] == 0 { baseInventory[id] = nil }
        return true
    }

    @discardableResult
    public func discardSamePowerFromInventory(_ id: String) -> Bool {
        guard (samePowerInventory[id] ?? 0) > 0 else { return false }
        samePowerInventory[id]! -= 1
        if samePowerInventory[id] == 0 { samePowerInventory[id] = nil }
        return true
    }
}
