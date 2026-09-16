import Foundation

/// Applying the Old Joker's offers. Every mutation the player agreed to happens
/// here and nowhere else, so the UI is pure presentation.
extension CampaignState {

    /// Resolve `offer` with the player's `choice`. Returns what happened, or
    /// nil for a decline that changes nothing (the caller just closes).
    ///
    /// `nodeId` seeds any detail the CHOICE needs (which card he cuts, which
    /// leech targets) — same node, same result, so a refresh can't re-roll it.
    @discardableResult
    public func resolveOldJoker(_ offer: OldJoker.Offer, choice: OldJoker.Choice,
                                nodeId: Int) -> OldJoker.Result? {
        let rng = RNG(seed: mysterySeed(seed: runSeed, nodeId: nodeId, salt: oldJokerResolveSalt))
        let cfg = data.items.oldJoker

        // Declining is ALWAYS free and always changes nothing — except that he
        // never lets you decline a collection.
        if case .decline = choice, offer.key != "collect" {
            return OldJoker.Result(key: offer.key, headline: "You keep walking",
                                   detail: "He watches you go.", good: true)
        }

        switch offer {

        // ── 1. THE BUYOUT ────────────────────────────────────────────────────
        case .buyout(let cheap, let cheapCoins, let rich, let richCoins):
            let take: (OldJoker.Holding, Int)
            switch choice {
            case .takeCheap: take = (cheap, cheapCoins)
            case .takeRich:  take = (rich, richCoins)
            default: return nil
            }
            guard removeHolding(take.0) else { return nil }
            _ = earnCoins(take.1)
            return OldJoker.Result(
                key: "buyout", headline: "Sold",
                detail: "\(holdingLabel(take.0)) is his now.",
                coins: take.1, lost: take.0)

        // ── 2. THE SWAP ──────────────────────────────────────────────────────
        case .swap(let taken, let given):
            guard removeHolding(taken) else { return nil }
            placeHolding(kind: taken.kind, id: given, col: taken.col)
            return OldJoker.Result(
                key: "swap", headline: "Traded",
                detail: "\(holdingLabel(taken)) out, \(labelOf(kind: taken.kind, id: given)) in.",
                lost: taken, gained: given)

        // ── 3. THE PURGE ─────────────────────────────────────────────────────
        // The removal itself is a PICKER the UI drives; the leech lands after.
        case .purge(let removeCount, let curses):
            var r = OldJoker.Result(
                key: "purge", headline: "Pick your three",
                detail: "Then he takes his due.",
                removeCount: removeCount, leechCount: curses.count, good: false)
            r.curseStickers = curses
            return r

        // ── 4. THE RIDE ──────────────────────────────────────────────────────
        case .ride(let storeNodeId, let skipped, let cost):
            // The fare is charged HERE, not on arrival: a lift you couldn't
            // pay for must fail before the map starts moving.
            guard coins >= cost, spendCoins(cost) else { return nil }
            return OldJoker.Result(
                key: "ride", headline: "Get in",
                detail: skipped == 1 ? "One stop passes you by."
                                     : "\(skipped) stops pass you by.",
                coins: -cost, travelTo: storeNodeId)

        // ── 5. THE CUT ───────────────────────────────────────────────────────
        case .cut(let chooseCost):
            switch choice {
            case .accept:
                // He picks — free.
                let deck = getRunDeck()
                guard let victim = deck[safe: rng.index(max(1, deck.count))] else { return nil }
                _ = removeDeckCard(victim.id)
                var r = OldJoker.Result(
                    key: "cut", headline: "His pick",
                    detail: "\(cardName(victim)) purged.",
                    cardId: victim.id, good: false)
                r.cards = [victim]   // snapshotted — the card no longer exists to look up
                return r
            case .payToChoose:
                guard coins >= chooseCost else { return nil }
                _ = spendCoins(chooseCost)
                // removeCount 1 tells the UI to open the picker.
                return OldJoker.Result(
                    key: "cut", headline: "Your pick",
                    detail: "Choose the one that leaves.",
                    coins: -chooseCost, removeCount: 1)
            default: return nil
            }

        // ── 6. THE MARKER ────────────────────────────────────────────────────
        case .marker(let coinsGiven, let repay):
            _ = earnCoins(coinsGiven)
            jokerDebt = repay
            return OldJoker.Result(
                key: "marker", headline: "Take it",
                detail: "He'll want it back with interest. Sometime.",
                coins: coinsGiven)

        // ── 7. THE BLIND SWAP ────────────────────────────────────────────────
        case .blindSwap(let from, let to):
            guard removeHolding(from) else { return nil }
            placeHolding(kind: from.kind, id: to, col: from.col)
            return OldJoker.Result(
                key: "blindSwap", headline: "Done blind",
                detail: "\(holdingLabel(from)) for \(labelOf(kind: from.kind, id: to)).",
                lost: from, gained: to)

        // ── 8. TWO DOORS ─────────────────────────────────────────────────────
        case .twoDoors(let goodKey, let badKey, let goodIsLeft):
            let pickedLeft: Bool
            switch choice {
            case .left: pickedLeft = true
            case .right: pickedLeft = false
            default: return nil
            }
            let won = pickedLeft == goodIsLeft
            let key = won ? goodKey : badKey
            return OldJoker.Result(
                key: "twoDoors", headline: won ? "Good door" : "Wrong door",
                detail: won ? "This one was kind." : "This one was not.",
                chainedMysteryKey: key, good: won)

        // ── 9. INSURANCE ─────────────────────────────────────────────────────
        case .insurance(let cost):
            guard !sameCharge, coins >= cost else { return nil }
            _ = spendCoins(cost)
            sameCharge = true
            return OldJoker.Result(
                key: "insurance", headline: "Covered",
                detail: "The shield hums back to life.", coins: -cost)

        // ── 10. THE REFUND ───────────────────────────────────────────────────
        case .refund(let options, let values):
            guard case .pick(let i) = choice, let h = options[safe: i],
                  let value = values[safe: i] else { return nil }
            guard removeHolding(h) else { return nil }
            _ = earnCoins(value)
            return OldJoker.Result(
                key: "refund", headline: "Bought back",
                detail: "\(holdingLabel(h)) for \(value).",
                coins: value, lost: h)

        // ── COLLECTION ───────────────────────────────────────────────────────
        // Not an offer — he is here for the money. Never takes you below zero,
        // and the debt is settled either way.
        case .collect(let owed):
            let taken = min(coins, owed)
            if taken > 0 { _ = spendCoins(taken) }
            jokerDebt = 0
            return OldJoker.Result(
                key: "collect", headline: "Settled",
                detail: taken >= owed ? "He counts it twice and nods."
                                      : "You're short. He'll accept it this time. Debts are settled.",
                coins: -taken, good: false)

        // ── 12. THE FREE SHOP ────────────────────────────────────────────────
        // He names one slotted item. Hand it over and the NEXT shelf is his
        // treat; the Purge slot still charges, and a refresh ends the comp.
        case .freeShop(let taken, _):
            guard removeHolding(taken) else { return nil }
            freeShopPending = true
            return OldJoker.Result(
                key: "freeShop", headline: "On the house",
                detail: "All items in the next shop are free.",
                lost: taken)

        // ── 13. THE PURGE RESET ──────────────────────────────────────────────
        case .purgeReset(_, _, let cost):
            guard removalsBought > 0 else { return nil }
            guard cost <= 0 || spendCoins(cost) else { return nil }
            let step = cfg.int("purgeReset", "stepIncrease", 1)
            let (from, to) = applyPurgeHalving(stepIncrease: step)
            return OldJoker.Result(
                key: "purgeReset", headline: "Halved",
                detail: "Purge drops from \(from) to \(to). It climbs faster now.",
                coins: -cost)

        // ── 14. THE NEW SUIT (v7.23) ─────────────────────────────────────────
        // Every owned card of the rolled rank becomes the rolled suit. He pays
        // nothing — the recoloured deck IS the offer.
        case .rankToSuit(let rank, let suit, _):
            let ids = getRunDeck().filter {
                !$0.joker && !$0.blank && $0.currentRank == rank && $0.suit != suit
            }.map(\.id)
            let n = transmuteRankToSuit(rank, suit: suit)
            guard n > 0 else { return nil }
            var r = OldJoker.Result(
                key: "rankToSuit", headline: "New suits",
                detail: "\(n) card\(n == 1 ? "" : "s") turned \(suit).",
                good: true)
            r.cards = ids.compactMap { findById($0) }   // post-change snapshots
            return r

        // ── 15. THE NEW FACE (v7.23) ─────────────────────────────────────────
        // Every owned card of rank A becomes rank B (A ≠ B, rolled at offer
        // time). The "changeRank" modification history records each one.
        case .rankToRank(let from, let to, _):
            let ids = ownedCardsAtRank(from).map(\.id)
            let n = transmuteRankToRank(from, to: to)
            guard n > 0 else { return nil }
            var r = OldJoker.Result(
                key: "rankToRank", headline: "New faces",
                detail: "\(n) card\(n == 1 ? "" : "s") turned to \(to).",
                good: true)
            r.cards = ids.compactMap { findById($0) }
            return r

        // ── 16. MEET IN THE MIDDLE (v7.23) ───────────────────────────────────
        // Both rolled ranks collapse onto the middle one the offer already
        // showed. The two legs run through the same rank-to-rank chokepoint.
        case .meetMiddle(let low, let high, let middle, _):
            let ids = getRunDeck().filter {
                !$0.joker && !$0.blank && ($0.currentRank == low || $0.currentRank == high)
            }.map(\.id)
            let n = transmuteRankToRank(low, to: middle) + transmuteRankToRank(high, to: middle)
            guard n > 0 else { return nil }
            var r = OldJoker.Result(
                key: "meetMiddle", headline: "The middle",
                detail: "\(n) card\(n == 1 ? "" : "s") met at \(middle).",
                good: true)
            r.cards = ids.compactMap { findById($0) }
            return r

        // ── 17. THE BLESSING AND THE CURSE (v7.23) ───────────────────────────
        // Rank A takes one random UNCOMMON sticker per card, rank B one random
        // curse (path "blessing", severe band mirrored out) per card. Targets
        // are fixed BEFORE anything lands, so a mutating blessing can't move a
        // card into or out of the cursed rank mid-resolve. A card at the
        // sticker cap — or eligible for nothing — is SKIPPED, never replaced;
        // an already-cursed card can take another curse (they stack).
        case .blessingCurse(let blessed, let cursed, _, _):
            let blessIds = blessingTakers(atRank: blessed).map(\.id)
            let curseIds = blessingCurseTakers(atRank: cursed).map(\.id)
            let uncommons = blessingStickerPool()
            let curseDefs = blessingCursePool()
            var touched: [CardSpec] = []
            var blessN = 0, curseN = 0
            for id in blessIds {
                guard let i = baseDeck.firstIndex(where: { $0.id == id }) else { continue }
                let pool = uncommons.filter { CardRules.stickerEligible(baseDeck[i], $0.id, data: data) }
                guard !pool.isEmpty else { continue }
                let pick = pool[rng.index(pool.count)]
                if applyStickerToCard(&baseDeck[i], pick.id, rng: rng) {
                    blessN += 1
                    touched.append(baseDeck[i])
                    if !isExhibition() { stats.bump("stickersApplied") }
                    DebugEventLog.shared.add("blessing: \(pick.id) landed on card #\(id)")
                }
            }
            for id in curseIds {
                guard let i = baseDeck.firstIndex(where: { $0.id == id }) else { continue }
                let pool = curseDefs.filter { CardRules.stickerEligible(baseDeck[i], $0.id, data: data) }
                let total = pool.reduce(0.0) { $0 + $1.curseWeight }
                guard total > 0 else { continue }
                // One weighted draw PER card (the purge idiom) — v7.15 made
                // the weights flat, so this is uniform; only the eligibility
                // filter shapes it.
                var roll = rng.next() * total
                var pick = pool[pool.count - 1]
                for d in pool {
                    roll -= d.curseWeight
                    if roll < 0 { pick = d; break }
                }
                if applyStickerToCard(&baseDeck[i], pick.id, rng: rng) {
                    curseN += 1
                    touched.append(baseDeck[i])
                    if !isExhibition() { stats.bump("stickersApplied") }
                    DebugEventLog.shared.add("curse: \(pick.id) landed on card #\(id)")
                }
            }
            guard blessN > 0 || curseN > 0 else { return nil }
            var r = OldJoker.Result(
                key: "blessingCurse", headline: "Blessed and cursed",
                detail: "\(blessN) blessed, \(curseN) cursed.",
                good: true)
            r.cards = touched   // the marked cards, shown in the result container
            return r

        // ── 15. THIRSTY ──────────────────────────────────────────────────────
        // He asks for drink money. ANY amount is a legal answer, zero included,
        // and a zero from a purse that HAD coins is remembered — he comes back
        // (paid: the coat opens; stiffed: the ambush). But an EMPTY purse is a
        // different story (v6.81): you had nothing to give, so he takes it as
        // shared hard luck — "You look thirsty yourself" — hands YOU a few
        // coins (items.js thirsty.charity), and never returns about it. No
        // pending, no ambush.
        case .thirsty:
            guard case .give(let asked) = choice else { return nil }
            if coins == 0 {
                let charity = cfg.int("thirsty", "charity", 3)
                _ = earnCoins(charity)
                return OldJoker.Result(
                    key: "thirsty", headline: "On him",
                    detail: "\"You look thirsty yourself.\" He presses \(charity) coin\(charity == 1 ? "" : "s") into your hand and asks for nothing.",
                    coins: charity, good: true)
            }
            let given = max(0, min(asked, coins))
            if given > 0 { _ = spendCoins(given) }
            jokerThirstPending = true
            jokerThirstCoins = given
            return OldJoker.Result(
                key: "thirsty",
                headline: given > 0 ? "Bought" : "Refused",
                detail: given > 0
                    ? "\(given) coin\(given == 1 ? "" : "s") for his drink. He'll find you again."
                    : "You gave him nothing. He'll find you again.",
                coins: -given, good: given > 0)

        // ── 16. THE DRINK, RETURNED ──────────────────────────────────────────
        // Not an offer — a promise being kept. Paid: items worth twice the
        // drink, handed over one at a time. Stiffed: an ambush.
        case .thirstReturn(let paid, let reward):
            jokerThirstPending = false
            jokerThirstCoins = 0
            if paid > 0 {
                return OldJoker.Result(
                    key: "thirstReturn", headline: "Thanks for the drink",
                    detail: "He starts emptying his coat.",
                    giftBudget: reward, good: true)
            }
            return OldJoker.Result(
                key: "thirstReturn", headline: "About that drink",
                detail: "He is not asking this time.",
                good: false)

        // ── 18. A STAR FOR YOUR FLAGS ────────────────────────────────────────
        // Every equipped Pillar comes down; one ★ Joker joins the deck. The
        // eligibility gate (≥1 Pillar, joker-cap room) re-checks here so a
        // stale offer can never overfill the cap.
        case .jokerForPillars(let pillars):
            guard !pillars.isEmpty, jokersHeld() < jokerCapFor() else { return nil }
            var taken = 0
            for p in pillars where removeHolding(p) { taken += 1 }
            guard taken > 0 else { return nil }
            let jid = mintJokerId()
            ownedIds.append(jid)
            var r = OldJoker.Result(
                key: "jokerForPillars", headline: "A star for your flags",
                detail: "\(taken) Pillar\(taken == 1 ? "" : "s") lost; a ★ Joker joins your deck.",
                cardId: jid)
            r.lostMany = pillars   // the GAVE side of the closing trade row
            r.cards = findById(jid).map { [$0] } ?? []   // the star, in the result container
            return r

        // ── 19. THE STRIP ────────────────────────────────────────────────────
        // Every sticker on every card, curses included, at a per-sticker
        // price. The counts are re-read LIVE (the purgeReset idiom: the offer
        // carries them for display, the resolve never trusts a stale quote).
        case .stripStickers:
            let (total, cursed) = stripEveryStickerFromDeck()
            guard total > 0 else { return nil }   // a stale offer on a bare deck
            let paid = total * cfg.int("stripStickers", "perSticker", 3)
            _ = earnCoins(paid)
            let plain = total - cursed
            return OldJoker.Result(
                key: "stripStickers", headline: "Stripped clean",
                detail: cursed > 0
                    ? "\(total) stickers off your deck — \(plain) yours, \(cursed) curses. +\(paid) coins."
                    : "\(total) sticker\(total == 1 ? "" : "s") off your deck. +\(paid) coins.",
                coins: paid, good: true)

        // ── 17. THE DUPLICATE ────────────────────────────────────────────────
        // The copy is made by the UI's pickers (choose a card, then choose the
        // card it replaces); resolve only agrees to it.
        case .duplicate(let sticker):
            guard getRunDeck().contains(where: { !$0.joker && !$0.blank }) else { return nil }
            // No detail (v6.52): the offer already said a curse is coming; the
            // pickers carry their own single instruction each.
            return OldJoker.Result(
                key: "duplicate", headline: "Twice over",
                detail: "",
                leechSticker: sticker)
        }
    }

    /// THE DUPLICATE, applied: copy `sourceId` (stickers and all), stamp the
    /// copy with `sticker`, and have it REPLACE `replaceId` in the deck. The
    /// deck's size never moves — this is a substitution, not a growth.
    /// Returns the new card's id.
    @discardableResult
    public func applyJokerDuplicate(sourceId: Int, replaceId: Int, sticker: String) -> Int? {
        guard let si = baseDeck.firstIndex(where: { $0.id == sourceId }),
              !baseDeck[si].joker, !baseDeck[si].blank,
              ownedIds.contains(sourceId), ownedIds.contains(replaceId) else { return nil }
        var copy = baseDeck[si]
        copy.id = nextCardId
        nextCardId += 1
        // The mark rides ON TOP of whatever the original was carrying — a
        // duplicate of a well-built card is strong, and this is its price.
        copy.stickers.append(StickerRecord(type: sticker))
        baseDeck.append(copy)
        guard let ri = ownedIds.firstIndex(of: replaceId) else { return nil }
        ownedIds[ri] = copy.id
        // The replaced card leaves the UNIVERSE too — same rule as every
        // removal: a card that left the run can never be re-offered by a
        // pack or +1 node (v6.49 bugfix).
        if let bi = baseDeck.firstIndex(where: { $0.id == replaceId }) { baseDeck.remove(at: bi) }
        return copy.id
    }

    /// THE DRINK, RETURNED: roll a random assortment of items whose combined
    /// SELL value comes to `budget` (what you gave him, doubled). He pays in
    /// things, not coins, so the budget is spent in item tiers — cheapest tier
    /// last, so a small drink still buys something rather than rounding to
    /// nothing. Seeded per node: a refresh mid-delivery replays the same gifts.
    public func rollThirstGifts(budget: Int, nodeId: Int) -> [OldJoker.Holding] {
        guard budget > 0 else { return [] }
        let rng = RNG(seed: mysterySeed(seed: runSeed, nodeId: nodeId, salt: oldJokerLeechSalt))
        // ANYTHING he could plausibly be carrying — Pillars, Bases and
        // Stickers alike, minus whatever is already on the board.
        var pool: [(OldJoker.Holding, Int)] = []
        // MR. GARDEN (v6.67): Pillars and Bases don't exist for this deck —
        // the coat carries stickers only. (Rocko's noStickers mirror below.)
        // v6.87: `!d.inactive` on every leg — his gifts were the one pool
        // the v6.85 retirement sweep missed.
        if !rules().noPillarsBases {
            for d in data.items.pillars where !d.inactive && itemUnlocks.isUnlocked(d)
                    && !isEquipped(kind: "pillar", id: d.id) {
                let h = OldJoker.Holding(kind: .pillar, id: d.id)
                pool.append((h, jokerRefundValue(h)))
            }
            for d in data.items.bases where !d.inactive && itemUnlocks.isUnlocked(d)
                    && !isEquipped(kind: "base", id: d.id) {
                let h = OldJoker.Holding(kind: .base, id: d.id)
                pool.append((h, jokerRefundValue(h)))
            }
        }
        if !rules().noStickers {
            for d in data.items.stickers where !d.cursed && !d.inactive && itemUnlocks.isUnlocked(d) {
                let h = OldJoker.Holding(kind: .sticker, id: d.id)
                pool.append((h, jokerRefundValue(h)))
            }
        }
        // v6.99: the FULL variety — the debt can also settle in Same-Powers
        // (never the one equipped), packs, and a plain playing card, each at
        // its own reward value (sell table; the card at the store's card
        // price knob). The coat was pillar/base/sticker only before.
        for d in data.items.samePowers where !d.inactive && itemUnlocks.isUnlocked(d)
                && !isEquipped(kind: "samepower", id: d.id) {
            let h = OldJoker.Holding(kind: .samepower, id: d.id)
            pool.append((h, jokerRefundValue(h)))
        }
        for d in data.items.packs where !d.inactive && itemUnlocks.isUnlocked(d) {
            let h = OldJoker.Holding(kind: .pack, id: d.id)
            pool.append((h, jokerRefundValue(h)))
        }
        let cardGift = OldJoker.Holding(kind: .card, id: "card")
        pool.append((cardGift, jokerRefundValue(cardGift)))
        guard !pool.isEmpty else { return [] }

        // THE SHELF IS 1–6 ITEMS, never more. A bigger debt buys a WIDER shelf
        // first: he keeps adding rows (reaching for a dearer item on each) until
        // he hits six or runs out of budget. Under-spending is fine and expected
        // — he pays in what he happens to carry.
        let maxRows = min(6, max(1, Int((Double(budget) / 2.0).rounded(.up))))

        // v7.06: NO tier floor. The old floor ("a big debt skips commons",
        // rising to tier-3 at budget 12+) predates v6.98's flat rarity: once
        // every pillar/base flattened to uncommon, the only value-3 items left
        // were the deck's one or two RARE items — nearly always pillars — so a
        // heavy debt's coat collapsed to pillars alone (the "only pillars" the
        // player kept seeing). Generosity now reads as a WIDER, more VARIED
        // shelf, not a costlier-but-narrower one.
        var left = budget
        var out: [OldJoker.Holding] = []
        var seen = Set<String>()
        while out.count < maxRows {
            let affordable = pool.filter {
                $0.1 <= left && !seen.contains("\($0.0.kind.rawValue).\($0.0.id)")
            }
            guard !affordable.isEmpty else { break }
            // SPREAD ACROSS CLASSES. Pillars outnumber every other class in the
            // pool, so a value-only pick lands on a pillar ~80% of the time and
            // a multi-row coat stacks pillars. Prefer a class NOT yet on the
            // shelf, so the debt settles in a mix — a pillar, then a base, a
            // sticker, a Same-Power, a pack, the card — the way the fiction reads.
            let shown = Set(out.map { $0.kind })
            let fresh = affordable.filter { !shown.contains($0.0.kind) }
            let candidates = fresh.isEmpty ? affordable : fresh
            // Within the candidate class(es), still reach for the DEARER thing
            // most of the time, so each row feels like a real gift.
            let sorted = candidates.sorted { $0.1 > $1.1 }
            let topSlice = sorted.prefix(max(1, sorted.count / 3))
            let pick = rng.next() < 0.7
                ? Array(topSlice)[rng.index(topSlice.count)]
                : sorted[rng.index(sorted.count)]
            out.append(pick.0)
            seen.insert("\(pick.0.kind.rawValue).\(pick.0.id)")
            left -= pick.1
        }
        return out
    }

    /// The second half of a PURGE: the player has removed their cards, now the
    /// leech lands on `count` others. Seeded per node, so it replays.
    @discardableResult
    /// PURGE's other half: each pre-rolled curse lands on a DISTINCT random
    /// card that can take it. Node-seeded, so a refresh replays the exact
    /// same afflictions. Returns (cardId, curseId) pairs, in land order.
    public func applyJokerCurses(_ curses: [String], nodeId: Int) -> [(cardId: Int, curse: String)] {
        let rng = RNG(seed: mysterySeed(seed: runSeed, nodeId: nodeId, salt: oldJokerLeechSalt))
        var taken = Set<Int>()
        var hit: [(cardId: Int, curse: String)] = []
        for curse in curses {
            let pool = getRunDeck().filter { !taken.contains($0.id) && canApplySticker($0, curse) }
            guard !pool.isEmpty else { continue }
            let card = pool[rng.index(pool.count)]
            if applyStickerDirect(card.id, curse) {
                taken.insert(card.id)
                hit.append((card.id, curse))
                DebugEventLog.shared.add("curse: \(curse) landed on card #\(card.id)")
            }
        }
        return hit
    }

    // MARK: - Holding mutation

    /// Remove an equipped holding from wherever it sits. False = it moved.
    @discardableResult
    func removeHolding(_ h: OldJoker.Holding) -> Bool {
        switch h.kind {
        case .pillar:
            guard let c = h.col, columnPillars[safe: c] ?? nil == h.id else { return false }
            columnPillars[c] = nil
            return true
        case .base:
            guard let c = h.col, columnBases[safe: c] ?? nil == h.id else { return false }
            columnBases[c] = nil
            return true
        case .sticker:
            guard (stickerInventory[h.id] ?? 0) > 0 else { return false }
            stickerInventory[h.id]! -= 1
            if stickerInventory[h.id] == 0 { stickerInventory[h.id] = nil }
            return true
        case .samepower, .pack, .card:
            // The v6.99 gift-only kinds: the player never HOLDS these as a
            // named equipped holding he could take — nothing to remove.
            return false
        }
    }

    public func placeHolding(kind: OldJoker.Holding.Kind, id: String, col: Int?) {
        switch kind {
        case .pillar: if let c = col, c < columnPillars.count { columnPillars[c] = id }
        case .base:   if let c = col, c < columnBases.count { columnBases[c] = id }
        case .sticker:
            stickerInventory[id, default: 0] += 1
            PlacementLog.noteOrigin(id, "joker")
        case .samepower:
            samePowerInventory[id, default: 0] += 1
        case .pack, .card:
            // Gift-only kinds resolve through the gift SHELF's buy flow
            // (pack reveal, card swap) — never a direct placement.
            break
        }
    }

    public func holdingLabel(_ h: OldJoker.Holding) -> String { holdingDef(h)?.label ?? h.id }

    public func labelOf(kind: OldJoker.Holding.Kind, id: String) -> String {
        holdingLabel(OldJoker.Holding(kind: kind, id: id))
    }

}
