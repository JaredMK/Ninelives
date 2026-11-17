/* ============================================================================
   NINELIVES ITEM DATA — the single hand-editable source for EVERY shop item.

   Edit this file to tune the game: prices, rarities, store weights, the
   store shelf shape (slots / type cap / reroll cost), the pack-card
   sticker odds, descriptions, and every effect's numeric knobs live
   HERE. The game logic
   (in index.html) is keyed by item `id` and reads all of its numbers from
   this file — tweaking a value never requires touching logic code.

   Shape of an entry (shared by every group):
     id           stable key — NEVER change it (saves, offers and tests bind
                  to it); rename the player-facing `label` instead
     label        the player-facing name
     icon         emoji fallback; the game bakes its own SVG glyph over this
                  where one exists (ELEM_GLYPH in index.html)
     kind/effect  which engine hook runs the item — changing these changes
                  BEHAVIOR, not tuning; leave them alone
     tier         "common" | "uncommon" | "rare" — how often the store OFFERS
                  it (see store.tierWeights below); independent of price
     weight       OPTIONAL store-offer weight override; when set it replaces
                  the tier weight for this one item
     suits        OPTIONAL (stickers only): the suit symbols this sticker may
                  be applied to, e.g. suits: ["♥"] or suits: ["♥","♦"]. A
                  sticker carrying the field only ever attaches to cards of
                  those suits (matched against the card's printed suit at
                  apply time — pickers grey out other cards, and effects that
                  apply stickers pick only eligible targets). Omit the field
                  for an any-suit sticker. Jokers and Removal cards can NEVER
                  receive stickers from any source, regardless of this field.
     price        fixed store price in coins (no per-purchase escalation)
     description  the store/help popup text — the single source of truth
                  (the game never hardcodes effect text)
     …tunables    any other numeric field is an effect knob (value, step,
                  threshold, digCount, chance, …) — safe to hand-edit
     unlock       OPTIONAL item-unlock gate: { type, stat, count }. ABSENT = a
                  starting item, always available — the ship state: no entry
                  carries this field, so every roll pool is identical to the
                  pre-feature game. When set, the item stays out of every roll
                  pool (sticker grants, store classes, sticker packs, Lammy's
                  pre-equip) until the LIFETIME counter `stat` (the Stats
                  record, ninelives.stats.v1) reaches `count`. `type` is
                  documentary — "milestone" (progression counters) or
                  "behavior" (playstyle counters); both gate identically and
                  it only flavors the hint copy. `stat` is one of these 30:

                  PROGRESSION
                    dealsSurvived      runsPlayed        runsWon
                    bossesBeaten       endlessStagesReached
                  SPENDING + ECONOMY
                    coinsEarnedLifetime                  (lifetime total)
                    bestCoinsInClimb   (native) most coins EARNED in one climb
                    bestCampaignScore  (native) best campaign score reached
                  PLAYSTYLE
                    cardsBuried        samesCalled       correctSames
                    jokersPlayed       stickersApplied   pillarsPlaced
                    basesPlaced        removalsUsed      pilesLost
                  SUITS LANDED (native) — follows how the player really plays
                    heartsPlayed       diamondsPlayed
                    clubsPlayed        spadesPlayed
                  PRECISION + DIFFICULTY (native)
                    perfectDeals       (deals cleared with NO wrong guess)
                    dealsWonRegular    dealsWonMaster    dealsWonLegendary
                  CURIOSITY (native)
                    pinkyTipsSeen      (climbs in which the map's bottom tip
                                        was found — once per climb)
                  ZEN — reachable before ANY campaign progress, so these are
                  the early on-ramp for a brand-new player
                    zenGamesPlayed     zenEasyWon        zenMediumWon
                    zenHardWon
                  `count` is a positive finite number. A malformed gate fails
                  loudly at load (the validator names the item id).
                  Example (keep it COMMENTED — no live unlock field ships
                  without the full feature pass):
   // { id: "example", label: "…", tier: "rare", price: 10, description: "…",
   //   unlock: { type: "behavior", stat: "cardsBuried", count: 15 } },

   Malformed entries do NOT silently disappear: the game validates this file
   on load and fails loudly in the console with the offending item id.
============================================================================ */
"use strict";

const NINELIVES_ITEMS = {

  /* --------------------------------------------------------------------
     STORE CONFIG — shelf shape, offer weighting + the permanent Removal
     slot.
     slots/typeCap/reroll: the shelf holds `slots` slots per visit; at most
     `typeCap` slots of one item TYPE (card packs and sticker packs count
     as separate types; the permanent Removal slot, when on, occupies the
     last slot and the cap applies across just the rolled ones). A reroll
     replaces ALL slots for reroll.baseCost, climbing reroll.step per
     reroll within a visit.
     classWeights: CLASS-FIRST roll — each of the 5 rolled slots picks its
     item CLASS by these relative weights, THEN an item within that class
     (rarity-weighted by tierWeights; an item's own `weight` field, when
     present, overrides its tier's). "card" is a single playing card slot
     (see store.card below).
  -------------------------------------------------------------------- */
  // A card may never carry more than this many stickers. The pickers grey out
  // a full card and every grant path (packs, Wild Sticker, mystery, the Old
  // Joker's leech) checks it, so a card can't be stacked past readability.
  // v7.29: THREE. A save whose card wears more is trimmed on load — the
  // NEWEST sticker (the last applied) is the one dropped.
  maxStickersPerCard: 3,

  store: {
    slots: 6,
    typeCap: 3,
    reroll: { baseCost: 3, step: 1 },
    classWeights: { sticker: 40, pillar: 20, base: 15, card: 10, pack: 10, samepower: 5, service: 12 },
    tierWeights: { common: 100, uncommon: 50, rare: 20 },
    // ONE-SHOT SERVICES (v7.22): rolled shelf slots like any item class —
    // buy one and its deck-picker flow runs immediately; the slot depletes.
    // NOT items: no inventory, no Collection entry, nothing to equip (the
    // Purge slot's kin). The class weight puts a service on the shelf about
    // as often as a common sticker: sticker 40% × common share (100/170) ≈
    // 24% per slot for the TIER; at 12 the pair shows ~11% per slot, ~6%
    // each — tune here.
    services: [
      { id: "copier", label: "Copier", icon: "⧉", price: 5,
        description: "Choose a card to copy → choose a card the copy replaces" },
      { id: "scrub", label: "Scrub", icon: "🧽", price: 3,
        description: "Choose a card → remove all its stickers and curses" },
    ],
    // MYSTERY SAME-POWER: the samepower class no longer rolls a concrete
    // Same-Power onto the shelf. It yields ONE unknown slot at this fixed
    // price; the actual Same-Power is rolled (seeded) at buy time and the
    // player then keeps (equips) or discards it. The class weight above is
    // unchanged, so the shelf encounter rate matches the old individual
    // same-power rate.
    mysterySamePower: {
      label: "Mystery Same-Power", icon: "❓", price: 10,
      description: "Purchase to reveal",
    },
    // The INDIVIDUAL-CARD slot: one playing card, rolled with the same
    // odds it would have inside a card pack (suits in play, the same
    // chance of carrying stickers, Mr. Smith's rates where applicable).
    // Removal cards never appear here. A Joker may roll in at the plain
    // any-card rate (1/53) but costs jokerPrice instead of price; the
    // difficulty tier's joker cap applies (none on Legendary).
    card: {
      label: "Card", icon: "🂠", price: 3, jokerPrice: 25,
      // Each sticker the minted card carries adds `stickerStep` to the price,
      // and the card slot rolls its OWN sticker table (not packStickerOdds):
      // 1% → 3 stickers, 5% → 2, 25% → 1, else clean.
      stickerStep: 1,
      stickerOdds: [[0.01, 3], [0.06, 2], [0.31, 1]],
      description: "Swap into your deck, replacing a card you choose",
    },
    // The debug-toggleable permanent 6th store slot: fixed price, never
    // depletes, each purchase runs the choose-a-card-to-remove flow.
    // `priceStep` makes the slot climb: every removal bought in a climb adds
    // this much to the next one's price (0 = flat forever). The ladder resets
    // with each new climb, like the reroll ladder resets each shop visit.
    // v7.14: the step is back to +2 per Purge (Bulk Rate cuts it to +1).
    // v7.19: the base (and with it every purge-price floor) is 5, not 3.
    // v7.35: `resetAtBoss` — every cleared boss puts the ladder back on its
    // first rung (the Coupon's banked cut and Bulk Rate's paid-purge count
    // are untouched). A stage adds about fifteen cards and used to pay for
    // one or two purges on a ladder that only ever climbed; now each stage
    // opens with a cheap first cut, so shrinking the deck is a build.
    removal: {
      id: "removal", label: "Purge", icon: "∅", price: 5, priceStep: 2, resetAtBoss: true,
      description: "Permanently purge a card from your deck — the price climbs each use and resets at each boss",
    },
    // ITEM VALUE by tier. v7.02: selling equipped items for coins was
    // removed — this is no longer a store sell price. Its one remaining use
    // is the Old Joker's thirst-coat, which values the gifts it hands out
    // against its budget by these tiers. (His Refund/Buyout OFFERS price off
    // the item's `price`, not this table.) Kept as the coat's internal basis.
    sell: { common: 1, uncommon: 2, rare: 3 },
  },

  /* --------------------------------------------------------------------
     STICKERS — card-bound modifiers ("Imprints"). A card may hold any
     number of stickers, duplicates included. `rankDelta`, `tributeCount`,
     `coinCost`, `value`, `step`, `per`, `max`, `count` are
     effect knobs.
     PRICING (v6.98): flat by rarity — common 1, uncommon 3, rare 5. (The
     old suit-timing convention retired with the suit-locked stickers.)
  -------------------------------------------------------------------- */
  // ── KEYWORDS (v7.16) — the item-text vocabulary ────────────────────────
  // Every description compresses its recurring concepts into these terms.
  // MARKUP in a description: [[id]] renders the term; [[id|display]] renders
  // `display` (an inflection — "buries", "cursed") and still points at id.
  // The app renders them bold + gold with a tap-to-define popup; a
  // plain-text surface (the feed, tests) reads the display text. The
  // registry FAILS LOUD on a description naming an id that isn't here.
  // Definitions are house style: one or two terse sentences.
  keywords: [
    { id: "match",     term: "Match",      definition: "Another alive pile's top card shows this card's rank (a rank match) or suit (a suit match) at its landing" },
    { id: "cursable",  term: "Cursable",   definition: "If this card's landing kills its pile → the sticker turns into a random curse" },
    { id: "fullDeck",  term: "Full deck",  definition: "Every card you own: on the board, in the draw pile, and the cards this deal left out" },
    { id: "tell",      term: "Tell",       definition: "The pile shows whether the next card is higher, lower or the same. The next draw anywhere spends it" },
    { id: "peek",      term: "Peek",       definition: "The draw pile's next card turns face up until it is drawn" },
    { id: "bury",      term: "Bury",       definition: "Cards move from the bottom of the draw pile face down under the pile. They count toward pile size and never come up this deal" },
    { id: "purge",     term: "Purge",      definition: "Remove a card from your deck for the rest of the climb. The store's Purge slot sells one; its price climbs per use" },
    { id: "mostHeld",  term: "Most-held",  definition: "The rank your full deck has the most copies of (ties → the lowest rank)" },
    { id: "emptyRank", term: "Empty rank", definition: "A rank your full deck holds no copies of" },
    { id: "safe",      term: "Safe",       definition: "A wrong call on this landing does not kill the pile: the card lands and counts as correct" },
    { id: "dealEnd",   term: "Deal end",   definition: "Scored when the deal is over, from the piles still alive" },
    { id: "broke",     term: "Broke",      definition: "Your purse held fewer than 5 coins when the deal started" },
    { id: "flatBroke", term: "Flat broke", definition: "Your purse held exactly 0 coins when the deal started" },
    { id: "topCard",   term: "Top card",   definition: "The card showing on a pile — every on-card effect reads from there" },
    { id: "curse",     term: "Curse",      definition: "A sticker that hurts the card carrying it, rolled at random from the curse pool. A curse stays until it is cleansed or the card is purged" },
    { id: "reveal",    term: "Reveal",     definition: "Show 3 cards from the draw pile. One is the next card, the other two are random" },
  ],
  stickers: [
    /* ═══ THE KILL→CURSE MODEL (v7.07, replacing the v6.85 conditional bets) ══
       `killCurse: true` — the ONE conversion trigger. A sticker carrying the
       flag converts into a curse ONLY when its CARRIER CARD KILLS ITS PILE
       (a wrong guess whose pile dies, or a Malfunction self-destruct):
       uniform pool, the "sticker" pathway, Saboteur excluded, live from
       the card's NEXT landing. Failing a board condition converts NOTHING
       any more. Two kinds of flagged sticker:
         KEEPERS keep a board gate and simply don't fire when it fails —
           Same-Safe, Guard, Pillar Scout, Base Scout.
         DROPPERS lost their gate and fire on EVERY landing — Bonus Coin,
           Donate, Quick Bury, Ripple, Tell, Twin Spark, Recharge Shield,
           Tap Power, the two Snowballs.
       Rank/suit changers and every unflagged sticker never convert. Every
       flagged description ends with the [[cursable]] keyword on the SAME
       line as the effect, after a period (v7.29; AGENTS.md house style).
       Nineteen stickers are RETIRED (`inactive: true`): they stay registered —
       old saves keep resolving and firing them — but leave EVERY acquisition
       pool (grantableBase filters them like cursed); the retired conditionals
       (Massive, the per-suit Guards) carry the flag too so old-save carriers
       follow the model. v7.22 un-retired Heavy (now +2, ♦-only) and Scout
       (the plain peek, Twin Spark's old job). v6.95: the Payout/Anchor cover
       punish is gone — both are pure deal-end stickers. */
    { id: "rankUp",     label: "+1 Rank",     icon: "➕", kind: "rank",     rankDelta: 1,  tier: "common",   price: 2, priceV1: 1,
      description: "+1 rank (stops at Ace)"},
    { id: "rankDown",   label: "−1 Rank",     icon: "➖", kind: "rank",     rankDelta: -1, tier: "common",   price: 2, priceV1: 1,
      description: "-1 rank (stops at 2)" },
    { id: "rankUp2", unlock: { type: "milestone", stat: "dealsWonRegular", count: 4 }, label: "+2 Rank",     icon: "⏫", kind: "rank",     rankDelta: 2,  tier: "uncommon", price: 2, priceV1: 3,
      description: "+2 rank (stops at Ace)" },
    { id: "rankDown2", unlock: { type: "milestone", stat: "dealsSurvived", count: 12 }, label: "−2 Rank",     icon: "⏬", kind: "rank",     rankDelta: -2, tier: "uncommon", price: 2, priceV1: 3,
      description: "-2 rank (stops at 2)" },
    { id: "randomFixedValue", unlock: { type: "milestone", stat: "runsPlayed", count: 3 }, label: "Random Rank", icon: "🎰", kind: "behavior", behavior: "randomFixedValue", tier: "common", price: 1,
      description: "Randomize rank" },
    { id: "changeSuitRandom", label: "Random Suit", icon: "🎲", kind: "behavior", behavior: "changeSuitRandom", tier: "common", weight: 25, price: 1,
      description: "Randomize suit" },
    { id: "changeSuitSpade",  label: "Change to ♠", icon: "♠️", kind: "behavior", behavior: "changeSuitTo", suit: "♠", tier: "common", weight: 25, price: 1,
      description: "Change to ♠" },
    { id: "changeSuitHeart",  label: "Change to ♥", icon: "♥️", kind: "behavior", behavior: "changeSuitTo", suit: "♥", tier: "common", weight: 25, price: 1,
      description: "Change to ♥" },
    { id: "changeSuitDiamond", label: "Change to ♦", icon: "♦️", kind: "behavior", behavior: "changeSuitTo", suit: "♦", tier: "common", weight: 25, price: 1,
      description: "Change to ♦" },
    { id: "changeSuitClub",   label: "Change to ♣", icon: "♣️", kind: "behavior", behavior: "changeSuitTo", suit: "♣", tier: "common", weight: 25, price: 2, priceV1: 1,
      description: "Change to ♣" },
    // SAME-SAFE: a KEEPER — the tie save is gated on another alive pile's
    // top showing this rank; a missed bet saves nothing and converts nothing
    // (v7.07: only a kill converts).
    { id: "tieSafe",    label: "Same-Safe",   icon: "🛡️", kind: "behavior", behavior: "tieSafe", tier: "common", price: 4, priceV1: 1, killCurse: true,
      description: "[[match|Rank match]] → [[safe]]. [[cursable]]" },
    // GUARD (v6.85, was "Spade Guard" — id stays suitImmunity): suit-agnostic,
    // and a KEEPER — the save reads the CARRIER's own suit against the OTHER
    // pile tops at its landing; a missed bet saves nothing and converts
    // nothing (v7.07: only a kill converts).
    { id: "suitImmunity", unlock: { type: "behavior", stat: "spadesPlayed", count: 150 }, label: "Guard", icon: "🪬", kind: "behavior", behavior: "suitImmunity", tier: "rare", price: 5, priceV1: 3, killCurse: true,
      description: "[[match|Suit match]] → [[safe]]. [[cursable]]" },
    { id: "heartGuard", inactive: true, killCurse: true, unlock: { type: "milestone", stat: "dealsSurvived", count: 25 }, label: "Heart Guard", icon: "♥️🪬", kind: "behavior", behavior: "suitImmunity", suit: "♥", suits: ["♥"], tier: "uncommon", price: 5,
      description: "[[safe|Safe]] if this card lands on a ♥, or a ♥ lands on this card. [[cursable]]" },
    { id: "diamondGuard", inactive: true, killCurse: true, unlock: { type: "milestone", stat: "bestCoinsInClimb", count: 100 }, label: "Diamond Guard", icon: "♦️🪬", kind: "behavior", behavior: "suitImmunity", suit: "♦", suits: ["♦"], tier: "uncommon", price: 5,
      description: "[[safe|Safe]] if this card lands on a ♦, or a ♦ lands on this card. [[cursable]]" },
    { id: "clubGuard", inactive: true, killCurse: true, unlock: { type: "behavior", stat: "cardsBuried", count: 120 }, label: "Club Guard",  icon: "♣️🪬", kind: "behavior", behavior: "suitImmunity", suit: "♣", suits: ["♣"], tier: "uncommon", price: 5,
      description: "[[safe|Safe]] if this card lands on a ♣, or a ♣ lands on this card. [[cursable]]" },
    // value = coins per Extra Coin UNIT (units = stickers on the alive top card
    // × cards in that pile; Economy multiplies units by this value).
    // v6.95: the cover punish is GONE — Payout is a pure deal-end sticker.
    { id: "extraCoin",  unlock: { type: "behavior", stat: "perfectDeals", count: 1 }, label: "Payout",      icon: "💰", kind: "behavior", behavior: "extraCoin", value: 1, tier: "uncommon", price: 4, priceV1: 3,
      description: "[[dealEnd|At deal end]] → earn coins equal to the size of the pile this card tops" },
    { id: "gainCoin",   label: "Bonus Coin",  icon: "🍀", kind: "behavior", behavior: "gainCoin", value: 1, tier: "uncommon", price: 5, priceV1: 3, killCurse: true,
      description: "+1 coin. [[cursable]]" },
    { id: "anchor",     label: "Anchor",      icon: "⚓", kind: "behavior", behavior: "anchor", tier: "common", price: 1,
      description: "[[dealEnd|At deal end]] → the pile this card tops is left out of the smallest-pile size" },
    { id: "deathBounty", inactive: true, label: "Last Coin",  icon: "💀", kind: "behavior", behavior: "deathBounty", value: 3, tier: "common", price: 2,
      description: "+3 coins if it kills a pile", suits: ["♥"] },
    // v6.94: the flat pile-size family is RETIRED (inactive) — Heavy, Streak
    // Size, Massive Diamond, Empty Ranks Heavy, Crazy Eights, Diamond Echo,
    // Pauper's Diamond, Diamond Lifeline, Diamond Boost, Same Heavy. Effects
    // still resolve in old saves; redistribution (Ballast, Donate, Diamond
    // Distribution) and the Anchors stay LIVE — they change board decisions.
    // value = pile size added to each matching pile on a hit (v6.85: a
    // LANDING effect now, latched via sizeBonus — no longer a passive weight).
    { id: "heavy", label: "Heavy",       icon: "🧱", kind: "behavior", behavior: "heavy", value: 2, tier: "uncommon", price: 1, killCurse: true,
      description: "[[match|Suit match]] → +2 pile size to every matching pile, this one included. [[cursable]]", suits: ["♦"] },
     { id: "massive", inactive: true, unlock: { type: "behavior", stat: "stickersApplied", count: 10 }, label: "Massive",       icon: "🧱", kind: "behavior", behavior: "heavy", value: 2, tier: "uncommon", price: 2, killCurse: true,
      description: "If another pile shows this suit → +2 pile size to every pile whose top matches, including this one. [[cursable]]", suits: ["♦"] },
    { id: "collector", inactive: true, unlock: { type: "behavior", stat: "stickersApplied", count: 90 }, label: "Collector",   icon: "🧲", kind: "behavior", behavior: "collector", value: 1, tier: "uncommon", price: 1,
      description: "+1 coin per other sticker on this card", suits: ["♥"] },
    // step = coins the payout grows per correct placement (pays 0 on the first).
    { id: "compound", inactive: true, unlock: { type: "milestone", stat: "bestCampaignScore", count: 120 }, label: "Compound",    icon: "📈", kind: "behavior", behavior: "compound", step: 1, tier: "rare", price: 6,
      description: "+X coins. X starts at 0, grows by 1 each correct placement, resets to 0 on a wrong guess", suits: ["♥"] },
    // v7.32: cursable (killCurse) like the other landing stickers.
    { id: "revealNext", unlock: { type: "behavior", stat: "zenEasyWon", count: 2 }, label: "Scout",       icon: "👁️", kind: "behavior", behavior: "revealNext", tier: "rare", price: 6, priceV1: 10, killCurse: true,
      description: "[[peek|Peek]] the next card. [[cursable]]", suits: ["♠"]  },
    { id: "wildSuit", inactive: true,   label: "Wild Suit",   icon: "♠♥♦♣", kind: "behavior", behavior: "wildSuit", tier: "common", price: 1,
      description: "Counts as every suit" },
    { id: "shuffle", inactive: true, label: "Shuffle",     icon: "🔀", kind: "behavior", behavior: "shuffle", tier: "uncommon", price: 1,
      description: "Optionally shuffle the pile", suits: ["♦"]  },
    // A DROPPER (v7.07): equalises EVERY alive pile (board-wide) on every landing.
    { id: "donate",     label: "Donate",      icon: "🤝", kind: "behavior", behavior: "donate", count: 1, tier: "uncommon", price: 2, priceV1: 3, killCurse: true,
      description: "Make all pile sizes equal. [[cursable]]" },
    // UNGATED on purpose: with Bury 1 retired, Quick Bury is the cardsBuried
    // unlock ladder's only seed source (chicken-and-egg otherwise).
    // A DROPPER (v7.07): buries on every landing.
    // v7.32: suit-locked to ♣ again (the placement rule — the effect is unchanged).
    { id: "quickBury", label: "Quick Bury",  icon: "⚡", iconSuit: "♣", kind: "behavior", behavior: "quickBury", tier: "uncommon", price: 4, priceV1: 3, killCurse: true, suits: ["♣"],
      description: "[[bury|Bury]] 1 under this pile. [[cursable]]" },
    { id: "twinSpark", unlock: { type: "behavior", stat: "zenGamesPlayed", count: 4 }, label: "Twin Spark",  icon: "✨", kind: "behavior", behavior: "twinSpark", tier: "uncommon", price: 4, priceV1: 3, killCurse: true,
      description: "[[peek|Peek]] the next card, one draw at a time, X times — X = piles with a [[match|rank match]]. [[cursable]]" },
    // WARD (v7.22): the card's OTHER stickers are curse-proof — a kill
    // converts only the Ward itself.
    // v7.25: Ward is NOT cursable — the guard that stops conversions on a
    // card can't be the one thing on it that converts.
    { id: "stickerWard", label: "Ward", icon: "⚕️", kind: "behavior", behavior: "stickerWard", tier: "uncommon", price: 3,
      description: "Other stickers on this card cannot become [[curse|curses]]" },
    // REVEALER (v7.22): the reveal-3 on every landing (see the `reveal`
    // keyword).
    { id: "revealer", label: "Revealer", icon: "🎴", kind: "behavior", behavior: "revealer", tier: "uncommon", price: 3, priceV1: 4, killCurse: true,
      description: "When this card lands → [[reveal|Reveal]]. [[cursable]]" },
    // THE COMMONS PAIR (v7.23): re-evaluated at each deal's start from the
    // FULL deck — a DEAL-LOCAL override that rides over the card's own
    // rank/suit for the deal (permanent changers still write the card; this
    // re-reads the deck next deal). Not killCurse (no kill clause in the
    // supplied text).
    // v7.25: both cursable. v7.29: the carrier re-reads the deck the MOMENT
    // the deck changes (any card added, removed or rewritten — the
    // campaign's deck-change hook), not at deal start; the card renders as
    // its new rank/suit at once.
    { id: "becomeCommonRank", label: "Common Touch", icon: "📊", kind: "behavior", behavior: "becomeCommonRank", tier: "uncommon", price: 3, priceV1: 4, killCurse: true,
      description: "This card becomes your [[mostHeld|most-held]] rank. Updates whenever your deck changes. [[cursable]]" },
    { id: "becomeCommonSuit", label: "Common Thread", icon: "🧵", kind: "behavior", behavior: "becomeCommonSuit", tier: "uncommon", price: 3, priceV1: 4, killCurse: true,
      description: "This card becomes your most common suit. Updates whenever your deck changes. [[cursable]]" },
    // THE NETWORK PAIR (v7.19): the multi-pile twins of Quick Bury / Bonus
    // Coin — they hit every OTHER pile whose top matches the carrier's suit
    // (v7.27: the pile the carrier lands on never counts toward its own
    // total — a lone match on the board fires nothing).
    // Deliberately NOT killCurse (the supplied texts carry no cursable row).
    { id: "networkBury", label: "Network Bury", icon: "🕸️", kind: "behavior", behavior: "networkBury", tier: "uncommon", price: 4,
      description: "[[bury|Bury]] 1 card under each other pile whose top card matches this card's suit" },
    { id: "networkCoins", label: "Network Coins", icon: "📡", kind: "behavior", behavior: "networkCoins", tier: "uncommon", price: 2, priceV1: 4,
      description: "+1 coin per other pile whose top card matches this card's suit" },
    // max = the top of the random 0–max coin roll.
    { id: "looseChange", inactive: true, unlock: { type: "milestone", stat: "bestCoinsInClimb", count: 60 }, label: "Loose Change", icon: "🪙", kind: "behavior", behavior: "looseChange", max: 3, tier: "uncommon", price: 2,
      description: "+0–3 coins (random)", suits: ["♥"] },
    // SNOWBALLS (v7.07: Bury un-retired, suit lock dropped, uncommon/3 on the
    // flat scheme; Coins is its new twin). ONE per-card X shared by both:
    // this card's correct landings so far. step = how much X grows per
    // correct landing of the card; a wrong placement of the card resets it.
    { id: "snowball", unlock: { type: "behavior", stat: "perfectDeals", count: 6 }, label: "Snowball Bury", icon: "☃️", kind: "behavior", behavior: "snowball", step: 1, tier: "uncommon", price: 4, priceV1: 3, killCurse: true,
      description: "[[bury|Bury]] X, X = times this card has landed correctly. [[cursable]]" },
    { id: "snowballCoins", unlock: { type: "behavior", stat: "perfectDeals", count: 10 }, label: "Snowball Coins", icon: "❄️", kind: "behavior", behavior: "snowballCoins", step: 1, tier: "uncommon", price: 4, priceV1: 3, killCurse: true,
      description: "+X coins, X = times this card has landed correctly. [[cursable]]" },
    // per = deck cards per +1 coin (floor(deck remaining ÷ per)).
    { id: "deepPockets", inactive: true, unlock: { type: "milestone", stat: "bestCoinsInClimb", count: 140 }, label: "Deep Pockets", icon: "👛", kind: "behavior", behavior: "deepPockets", per: 10, tier: "uncommon", price: 3,
      description: "+1 coin per 10 cards left in the deck", suits: ["♥"]},
    { id: "pillarScout", unlock: { type: "behavior", stat: "pillarsPlaced", count: 12 }, label: "Pillar Scout", icon: "🔭", kind: "behavior", behavior: "pillarScout", tier: "uncommon", price: 3, killCurse: true,
      description: "If in column with no Pillar → [[peek]]. [[cursable]]" },
    { id: "baseScout", unlock: { type: "behavior", stat: "basesPlaced", count: 12 }, label: "Base Scout",  icon: "🔎", kind: "behavior", behavior: "baseScout", tier: "uncommon", price: 5, priceV1: 3, killCurse: true,
      description: "If in column with no Base → [[peek]]. [[cursable]]" },
    // ---- the Snob family: BIDIRECTIONAL — fires when a matching-suit card lands on
     // this card, AND when this card lands on a matching-suit pile top ----
    { id: "suitSnob", inactive: true, unlock: { type: "behavior", stat: "spadesPlayed", count: 60 }, label: "Spade Snob",  icon: "🧐", kind: "behavior", behavior: "suitSnob", tier: "uncommon", price: 4,
      description: "When a ♠ lands on this card, or this card lands on a ♠ → peek at the next card", suits: ["♠"] },
    // value = coins paid per Heart Snob on the landing card.
    { id: "heartSnob", inactive: true, unlock: { type: "behavior", stat: "heartsPlayed", count: 75 }, label: "Heart Snob",  icon: "💞", kind: "behavior", behavior: "heartSnob", value: 2, tier: "uncommon", price: 2,
      description: "When a ♥ lands on this card, or this card lands on a ♥ → +2 coins", suits: ["♥"] },
    // RIPPLE (v6.85, was "Diamond Snob" — id stays diamondSnob, ids are
    // stable keys): a DROPPER (v7.07) — the shuffle of every pile topped by
    // the carrier's suit is OFFERED on every landing.
    { id: "diamondSnob", unlock: { type: "behavior", stat: "removalsUsed", count: 18 }, label: "Ripple", icon: "🌊", kind: "behavior", behavior: "diamondSnob", tier: "uncommon", price: 2, priceV1: 3, killCurse: true,
      description: "Optionally shuffle every pile with a [[match|suit match]]. [[cursable]]" },
    // digCount = deck cards buried under the pile per Club Snob.
    { id: "clubSnob", inactive: true, unlock: { type: "behavior", stat: "pilesLost", count: 40 }, label: "Club Snob",   icon: "🍀", kind: "behavior", behavior: "clubSnob", digCount: 1, tier: "uncommon", price: 10,
      description: "When a ♣ lands on this card, or this card lands on a ♣ → bury 1 deck card under the pile", suits: ["♣"] },
    // ---- the suit-SYNERGY family: each fires when THIS card lands, scaling
    // by the number of OTHER piles topped by its suit (the landing pile
    // itself never counts). ----
    // value = coins per other ♥-topped pile.
    { id: "heartChoir", inactive: true, unlock: { type: "behavior", stat: "heartsPlayed", count: 200 }, label: "Heart Choir", icon: "💕", kind: "behavior", behavior: "heartChoir", value: 1, tier: "uncommon", price: 3,
      description: "+1 coin per each pile with a ♥ top card", suits: ["♥"] },
    { id: "diamondRipple", inactive: true, unlock: { type: "behavior", stat: "perfectDeals", count: 8 }, label: "Diamond Ripple", icon: "🌊", kind: "behavior", behavior: "diamondRipple", tier: "uncommon", price: 2,
      description: "Shuffle every other pile with a ♦ top card", suits: ["♦"] },
    // RANK ROOTS (renamed from Club Roots, v6.78 — same id, saves bind to
    // it): the trigger is now RANK-match, not ♣-tops. digCount = deck cards
    // buried under each OTHER pile whose top matches this card's rank when
    // it lands (the landing pile itself never counts — the synergy-family
    // rule).
    { id: "clubRoots", inactive: true, unlock: { type: "behavior", stat: "clubsPlayed", count: 120 }, label: "Rank Roots", icon: "🌱", kind: "behavior", behavior: "clubRoots", digCount: 1, tier: "rare", price: 8,
      description: "When this card lands → bury 1 card under each pile whose top card matches this card's rank", suits: ["♣"] },
    { id: "spadeWhispers", inactive: true, unlock: { type: "behavior", stat: "spadesPlayed", count: 200 }, label: "Spade Whispers", icon: "🌬️", kind: "behavior", behavior: "spadeWhispers", tier: "rare", price: 8,
      description: "The next X cards show a hint (higher/lower/same), where X = other piles with a ♠ top card", suits: ["♠"] },
    // step = coins X grows per correct placement (resets to 0 on a wrong one).
    { id: "tell", label: "Tell",        icon: "🔮", kind: "behavior", behavior: "tell", tier: "uncommon", price: 5, priceV1: 3, killCurse: true,
      description: "This card shows a [[tell]]. [[cursable]]" },
    // ---- Same-charge / Same-power stickers ---------------------------------
    // DROPPERS (v7.07): the v6.90 rank bet is gone — Recharge Shield banks
    // the Same Shield and Tap Power fires the equipped Same-Power on every
    // landing; only a kill converts them.
    { id: "rechargeSameShield", unlock: { type: "behavior", stat: "correctSames", count: 10 }, label: "Recharge Shield", icon: "🛡️", kind: "behavior", behavior: "rechargeSameShield", tier: "uncommon", price: 5, priceV1: 3, killCurse: true,
      description: "Charge Same Shield. [[cursable]]" },
    { id: "activateSamePower", unlock: { type: "behavior", stat: "correctSames", count: 34 }, label: "Tap Power", icon: "🔗", kind: "behavior", behavior: "activateSamePower", tier: "uncommon", price: 3, killCurse: true,
      description: "Fire Same-Power. [[cursable]]" },
    // ---- CURSED stickers -----------------------------------------------------
    // cursed: true keeps a sticker OUT of every normal grant pool (store offers,
    // sticker packs, pack-card generation, Mr. Smith's grants, Wild Sticker).
    // Curses are INFLICTED via four pathways, all drawing ONE weighted roll:
    // the mystery "?" node (Just a Two), the Old Joker's PURGE bargain, his
    // DUPLICATE, and the bad TWO DOORS door.
    //   curseWeight  — the roll weight. v7.15: FLAT — every curse is 1, so a
    //                  pool rolls uniformly; only curseExclude shapes a pathway
    //                  (the v6.48 mild/medium/severe bands are retired).
    //   curseExclude — pathways this curse can NOT come from:
    //                  "purge" (3 curses at once must not carry item loss),
    //                  "duplicate" (mild-only: the curse is a free card's price),
    //                  "mystery", "doors",
    //                  "sticker" (v7.07: a killCurse sticker's kill
    //                  conversion — Saboteur is excluded so a dead
    //                  pile can never also destroy a Pillar or Base).
    // price: 0 (never sold).
    { id: "leech",      label: "Leech",       icon: "🪱", kind: "behavior", behavior: "tributeCoin", value: 3, tier: "common", price: 0, cursed: true, curseWeight: 1,
      description: "[[curse|Cursed]]. −3 coins" },
    { id: "shrink",     label: "Shrink",      icon: "🪆", kind: "behavior", behavior: "shrink", value: 1, tier: "common", price: 0, cursed: true, curseWeight: 1,
      description: "[[curse|Cursed]]. Counts −1 toward pile size" },
    { id: "mute",       label: "Mute",        icon: "🤐", kind: "behavior", behavior: "mute", tier: "common", price: 0, cursed: true, curseWeight: 1,
      description: "[[curse|Cursed]]. Cannot call Same on this card" },
    // HIGHER / LOWER BLOCK (v7.14): Mute's directional siblings (v7.15: the
    // flat pool — every curse rolls at the same weight).
    // CALL-BLOCK CAP: at most TWO of {Mute, Higher Block, Lower Block}
    // ever hold on one card (CardRules.stickerEligible refuses the third at
    // every application path; a hand-built third is ignored in sticker
    // order) — one call always stays callable, a pile is never dead by curse.
    { id: "blockHigher", label: "Higher Block", icon: "⛔", kind: "behavior", behavior: "blockHigher", tier: "common", price: 0, cursed: true, curseWeight: 1,
      description: "[[curse|Cursed]]. Cannot call Higher on this card" },
    { id: "blockLower",  label: "Lower Block",  icon: "⛔", kind: "behavior", behavior: "blockLower", tier: "common", price: 0, cursed: true, curseWeight: 1,
      description: "[[curse|Cursed]]. Cannot call Lower on this card" },
    { id: "trapdoor",   label: "Trapdoor",    icon: "🕳", kind: "behavior", behavior: "trapdoor", tier: "common", price: 0, cursed: true, curseWeight: 1,
      description: "[[curse|Cursed]]. On landing → the pile's bottom card returns to the deck" },
    { id: "spoiler",    label: "Spoiler",     icon: "🍂", kind: "behavior", behavior: "spoiler", tier: "common", price: 0, cursed: true, curseWeight: 1,
      description: "[[curse|Cursed]]. Reset bonus coins earned this deal to 0" },
    { id: "drainShield", label: "Shield Drain", icon: "🫗", kind: "behavior", behavior: "drainShield", tier: "common", price: 0, cursed: true, curseWeight: 1,
      description: "[[curse|Cursed]]. Drain the Same Shield" },
    // ---- excluded from DUPLICATE by curseExclude (the copy's curse stays gentle) ----
    { id: "flatline",   label: "Flatline",    icon: "📉", kind: "behavior", behavior: "flatline", tier: "common", price: 0, cursed: true, curseWeight: 1, curseExclude: ["duplicate"],
      description: "[[curse|Cursed]]. This card's pile counts as size 1" },
    { id: "magnet",     label: "Magnet",      icon: "🧲", kind: "behavior", behavior: "magnet", tier: "common", price: 0, cursed: true, curseWeight: 1, curseExclude: ["duplicate"],
      description: "[[curse|Cursed]]. Your next guess must be played on this card" },
    { id: "jammer",     label: "Jammer",      icon: "🔇", kind: "behavior", behavior: "jammer", tier: "common", price: 0, cursed: true, curseWeight: 1, curseExclude: ["duplicate"],
      description: "[[curse|Cursed]]. Switches off this column's Pillar" },
    { id: "peeler",     label: "Peeler",      icon: "🥔", kind: "behavior", behavior: "peeler", tier: "common", price: 0, cursed: true, curseWeight: 1, curseExclude: ["duplicate"],
      description: "[[curse|Cursed]]. A card landing on this card loses its stickers" },
    { id: "drainBase",  label: "Base Drain",  icon: "🪫", kind: "behavior", behavior: "drainBase", tier: "common", price: 0, cursed: true, curseWeight: 1, curseExclude: ["duplicate"],
      description: "[[curse|Cursed]]. The column's Base is drained" },
    { id: "malfunction", label: "Malfunction", icon: "💥", kind: "behavior", behavior: "malfunction", chance: 0.1, tier: "common", price: 0, cursed: true, curseWeight: 1, curseExclude: ["duplicate"],
      description: "[[curse|Cursed]]. 10% chance to kill the pile even on a correct guess" },
    // ---- severe: item destruction. NEVER from Purge or Duplicate -----------
    { id: "saboteur",   label: "Saboteur",    icon: "🧨", kind: "behavior", behavior: "saboteur", chance: 0.1, tier: "common", price: 0, cursed: true, curseWeight: 1, curseExclude: ["purge", "duplicate", "sticker", "blessing"],
      description: "[[curse|Cursed]]. 10% chance to destroy the column's Base or Pillar" },
    // ---- v7.32 TOP-STATE curses: they act from a pile's TOP after every guess
    // (GameEngine.fireTopStateCurses), not at a landing. Flat weight like the
    // rest of the pool. REAPER is as severe as Saboteur — never from a Purge,
    // a Duplicate, a kill→curse conversion or a Blessing; it never kills the
    // last alive pile (a curse can't end a deal by itself) and never runs in
    // the Kowboy's games. THIEF steals ONE non-curse sticker from a random
    // top card — never a curse (so it can never strip a Reaper or Saboteur)
    // — and the steal is durable (.cursePeeled); its own carrier is a
    // candidate. Mild enough for every pathway but the Duplicate's.
    { id: "curseReaper", label: "Reaper",     icon: "💀", kind: "behavior", behavior: "reaper", chance: 0.25, tier: "common", price: 0, cursed: true, curseWeight: 1, curseExclude: ["purge", "duplicate", "sticker", "blessing"],
      description: "[[curse|Cursed]]. After each guess → 25% chance a random pile dies" },
    { id: "cursePeelRandom", label: "Thief",  icon: "🎭", kind: "behavior", behavior: "peelRandom", tier: "common", price: 0, cursed: true, curseWeight: 1, curseExclude: ["duplicate"],
      description: "[[curse|Cursed]]. After each guess → a random top card loses one sticker (never a curse)" },
  ],

  /* --------------------------------------------------------------------
     PILLARS — COLUMN modifiers bound to the TOP of a board column; their
     effect applies to every pile in that column, passively, all run.
     `value` is the coin/size coefficient; `threshold`/`trigger`/`digCount`/
     `minStickers`/`chance`/`selfDestruct` are effect knobs.
  -------------------------------------------------------------------- */
  pillars: [
    // +value per correct guess placing a matching-suit card in this column.
    { id: "heartBounty", label: "Heart Bonus", icon: "♥️",
      kind: "scoring", effect: "suitBounty", suit: "♥", value: 1, tier: "common", price: 4, priceV1: 6,
      description: "When a ♥ lands in this column → +1 coin" },
    { id: "columnTieSafe", unlock: { type: "behavior", stat: "samesCalled", count: 12 }, label: "Column Tie-Safe", icon: "🛡️",
      kind: "guess", effect: "columnTieSafe", tier: "uncommon", price: 8, priceV1: 6,
      description: "Any tie is [[safe]] in this column" },
    // value = coins paid when the column is completely WIPED OUT at deal end
    // (the mirror of Guardian). Pays nothing if a single pile survives.
    { id: "lastLicks", unlock: { type: "behavior", stat: "pilesLost", count: 18 }, label: "Last Licks", icon: "🪦",
      kind: "scoring", effect: "columnNoneAlive", value: 8, tier: "uncommon", price: 4, priceV1: 6,
      description: "[[dealEnd|At deal end]] if no pile in this column survived → +8 coins" },
    { id: "columnGuardian", label: "Guardian", icon: "🏛️",
      kind: "scoring", effect: "columnAllAlive", value: 4, tier: "uncommon", price: 10, priceV1: 6,
      description: "[[dealEnd|At deal end]] if every pile in this column survived → +4 coins" },
    // digCount = deck cards buried per qualifying (sticker-free ♣) landing.
    { id: "clubTribute", inactive: true, unlock: { type: "behavior", stat: "clubsPlayed", count: 150 }, label: "Clean Bury", icon: "🧹",
      kind: "composition", effect: "clubTribute", digCount: 1, tier: "rare", price: 10,
      description: "When a ♣ with no stickers lands in this column → bury 1 card under that pile" },
    { id: "allHeartsCoin", inactive: true, unlock: { type: "milestone", stat: "coinsEarnedLifetime", count: 60 }, label: "All Hearts", icon: "💗",
      kind: "scoring", effect: "allSuitTop", suit: "♥", value: 4, tier: "common", price: 4,
      description: "At deal end → +4 coins if every surviving pile in this column has a ♥ top card" },
    // value = coins per alive ♥-topped pile in this column at end of deal.
    { id: "envy", iconSuit: "♥", unlock: { type: "milestone", stat: "runsPlayed", count: 5 }, label: "Envy", icon: "💚",
      kind: "scoring", effect: "heartPiles", value: 4, tier: "uncommon", price: 5, priceV1: 6,
      description: "[[dealEnd|At deal end]] → +4 coins per pile in this column with a ♥" },
    // threshold = the in-column streak step the bonus starts at (+1 size per
    // step from there on; resets on a wrong guess or any other-column guess).
    { id: "streakBank", inactive: true, unlock: { type: "behavior", stat: "perfectDeals", count: 2 }, label: "Streak Size", icon: "🏦",
      kind: "modifier", effect: "streakSize", threshold: 3, tier: "rare", price: 4,
      description: "From the 3rd consecutive correct guess in this column → +1 pile size per guess. Resets on a wrong guess or any guess in another column" },
    // threshold = the streak step burials start at; digCount = cards buried
    // per correct in-column guess from that step onward (flat, no escalation).
    { id: "streakTribute", unlock: { type: "behavior", stat: "cardsBuried", count: 90 }, label: "Streak Bury", icon: "🔥",
      kind: "composition", effect: "streakTribute", threshold: 4, digCount: 1, tier: "uncommon", price: 7, priceV1: 6,
      description: "From the 4th consecutive correct guess in this column → [[bury]] 1 per guess — resets on a wrong guess or a guess in another column" },
    // STREAK COIN (v7.01): Streak Bury's coin twin — same threshold, same
    // resets, `value` coins per in-streak guess.
    { id: "streakCoin", label: "Streak Coin", icon: "🪙",
      kind: "scoring", effect: "streakCoin", threshold: 4, value: 1, tier: "uncommon", price: 7, priceV1: 6,
      description: "From the 4th consecutive correct guess in this column → +1 coin per guess\nResets on a wrong guess or a guess in another column" },
    // value = the CAP this column may be widened to. The board's normal 3-way
    // split runs first, then this column gains ONE seat, never past `value` —
    // so a 1-pile column opens with 2 and a column already at the cap is
    // untouched. Ditto mirroring this widens the mirroring column too.
    { id: "fourthSeat", unlock: { type: "milestone", stat: "endlessStagesReached", count: 1 }, label: "Fourth Seat", icon: "🪑",
      kind: "composition", effect: "columnPiles", value: 4, tier: "uncommon", price: 9, priceV1: 6,
      description: "This column starts each deal with 1 extra pile (max 4)" },
    { id: "secondWind", label: "Second Wind", icon: "🌬️",
      kind: "guess", effect: "secondWind", tier: "uncommon", price: 8, priceV1: 6, saveChance: 0.25,
      description: "When a pile in this column dies → 25% chance to save it: the top card stays, the buried cards shuffle back into the deck" },
    // GREEDY (v6.93 rework): the fat-deck / empty-loadout archetype piece —
    // it scales WITH deck size while the rest of the game punishes bloat,
    // and only pays while the board carries no other pillar. value = coins
    // per chunk; perCards = the deck-size chunk that pays one chunk.
    { id: "greedy", unlock: { type: "milestone", stat: "dealsSurvived", count: 6 }, label: "Greedy", icon: "🤑",
      kind: "scoring", effect: "greedy", value: 1, perCards: 5, tier: "uncommon", price: 5, priceV1: 6,
      description: "[[dealEnd|At deal end]] if only equipped pillar → +1 coin per 5 cards in your [[fullDeck|full deck]]" },
    { id: "highestEven", inactive: true, unlock: { type: "milestone", stat: "bestCampaignScore", count: 220 }, label: "Highest Heart", icon: "💗",
      kind: "scoring", effect: "highestHeart", tier: "rare", price: 8,
      description: "At deal end → earn coins equal to the highest numbered ♥ top card in this column (2–10 face value, Ace pays 1, royals pay 0)" },
    // minStickers = stickers a landing card must carry (v7.09: ANY suit, 2+ —
    // the ♣ gate is gone); digCount = cards buried.
    { id: "denseBury", unlock: { type: "behavior", stat: "stickersApplied", count: 140 }, label: "Dense Bury", icon: "🧊",
      kind: "composition", effect: "denseBury", minStickers: 2, digCount: 1, tier: "uncommon", price: 8, priceV1: 6,
      description: "When a card with 2+ stickers lands correctly in this column → [[bury]] 1 under that pile" },
    // trigger = the pile size (cards) that arms the one-shot revive offer.
    { id: "revive", unlock: { type: "milestone", stat: "dealsWonLegendary", count: 4 }, label: "Revive", icon: "♻️",
      kind: "guess", effect: "revive", trigger: 10, tier: "uncommon", price: 11, priceV1: 6,
      description: "When a pile in this column reaches 10 cards → revive one dead pile" },
    // BULK RATE (v6.98; v7.14): the store's Purge ladder climbs `value` less
    // per purchase while equipped — against the ladder's step of 2 that is
    // +1 a Purge (an Old Joker-steepened ladder creeps by one more). Pure
    // derived pricing — no saved state of its own. v7.14: the deal-end leg
    // pays the store's CURRENT Purge price (payoutPurge: "price"), the same
    // clause as Flat Purge — they differ in the ladder each one leaves.
    { id: "bulkRate", unlock: { type: "behavior", stat: "removalsUsed", count: 16 }, label: "Bulk Rate", icon: "🏷️",
      kind: "meta", effect: "purgeStepDiscount", value: 1, payoutPurge: "price", tier: "uncommon", price: 4, priceV1: 6,
      description: "The shop's [[purge|Purge]] price climbs +1 per Purge instead of +2\n[[dealEnd|At deal end]] → +X coins, X = the shop's current Purge price" },
    // FREEBIE: one random shelf item per store visit costs 0 — rolled from
    // the same seeded store stream, so a reload shows the same gift.
    // v7.08: meta items gain an IN-DEAL leg. stickerLandCoin = coins per
    // STICKERED card landing correctly in the column (Freebie's; Rare Hunter
    // moved to a deal-end per-sticker-bought leg in v7.09).
    { id: "freebie", unlock: { type: "behavior", stat: "pinkyTipsSeen", count: 2 }, label: "Freebie", icon: "🎁",
      kind: "meta", effect: "freebie", stickerLandCoin: 1, tier: "uncommon", price: 5, priceV1: 6,
      description: "One random item in every shop costs 0\nWhen a stickered card lands in this column → +1 coin" },
    // RARE HUNTER: the store's rare tier weight is multiplied by `value`
    // while equipped (20 → 40 against common 100 / uncommon 50).
    // v7.09: payoutStickersBought = coins per sticker BOUGHT in the shop this
    // climb, paid at deal end (standalone sticker purchases; packs don't count).
    { id: "rareHunter", unlock: { type: "behavior", stat: "pillarsPlaced", count: 25 }, label: "Rare Hunter", icon: "🦅",
      kind: "meta", effect: "rareHunter", value: 2, payoutStickersBought: 1, tier: "uncommon", price: 4, priceV1: 6,
      description: "Rare items appear in the shop twice as often\n[[dealEnd|At deal end]] → +1 coin per sticker bought in the shop this climb" },
    // BOUNCER: a campaign-level ward — 30% to turn JUST A TWO away at a ?
    // node; CERTAIN when the deck holds no 2s at all (v6.87 — reads the
    // full deck at the node). He still appears, says "Ah, nothing for you
    // today.", and takes nothing. No in-deal effect; the engine never sees it.
    // v7.01 HYBRID: the ward chance rises to 50% and a CURSED landing in
    // the column loses its curses permanently (the Cleanse contract —
    // .cursePeeled writes the campaign identity). A curse converted DURING
    // the landing is dormant (freshCurses) and survives it.
    { id: "twoWard", unlock: { type: "behavior", stat: "jokersPlayed", count: 4 }, label: "Bouncer", icon: "🚪",
      kind: "meta", effect: "twoWard", chance: 0.5, tier: "uncommon", price: 4, priceV1: 6,
      description: "50% chance to turn away a Just a Two mystery\n100% if your [[fullDeck|full deck]] has no 2s\nWhen a [[curse|cursed]] card lands in this column → remove that curse from the card" },
    // QUEEN-FINDER (v6.87): the Bouncer's twin on the QUEEN side of the
    // mystery split. Rolls ride their OWN salted substream (queenFinderSalt)
    // so the main mystery key stream never shifts; the 100% branch (Queens
    // STRICTLY the most common rank — a tie doesn't count) also outranks
    // the Old Joker's claim on the node. Cost/unlock proposed — STOP-FLAGGED
    // in the batch report.
    // v7.01 HYBRID: the finder chance rises to 50%, the 100% branch reads
    // the SHARED most-held rule (mostCommonRank, ties → lowest — the old
    // strictly-most-common rule retired with the wording), and a Queen
    // landing in the column pays `value` — the meta pillar earns its slot
    // in-deal too. The "(no effect during deal)" suffix retired with it.
    { id: "queenFinder", unlock: { type: "behavior", stat: "jokersPlayed", count: 6 }, label: "Queen-Finder", icon: "👑",
      kind: "meta", effect: "queenFinder", chance: 0.5, value: 1, tier: "uncommon", price: 6,
      description: "+50% chance to find a Beheaded Queen at a mystery node\n100% if Queens are your [[mostHeld|most-held]] rank\nWhen a Queen lands in this column → +1 coin" },
    // MYSTERY SIGHT (v7.18): the meta pillar for the ? nodes themselves.
    // While equipped EVERY mystery node on the map shows the card of the
    // character waiting there (Old Joker / Beheaded Queen / Just a Two /
    // Kowboy) instead of the "?" — it supersedes the debug 50% reveal. Its
    // deal-end leg pays `value` per Just a Two encounter RESOLVED this climb
    // (the Two's node cleared with him present; a Bouncer turn-away is not an
    // encounter). Uncommon at the flat 6 like every meta pillar; gated on
    // surviving a Two's ambush once — you've met his worst, now you see him
    // coming.
    { id: "mysterySight", unlock: { type: "milestone", stat: "ambushesWon", count: 1 }, label: "Mystery Sight", icon: "🔭",
      kind: "meta", effect: "mysterySight", value: 1, tier: "uncommon", price: 8, priceV1: 6,
      description: "See what each mystery node holds — the character's symbol shows on the map instead of a ?\n[[dealEnd|At deal end]] → +1 coin per Just a Two you engaged with this climb" },
    // FLYPAPER: sticky column — a small chance each landing picks up a
    // random sticker, permanently.
    { id: "flypaper", unlock: { type: "behavior", stat: "stickersApplied", count: 25 }, label: "Flypaper", icon: "🪤",
      kind: "live", effect: "flypaper", chance: 0.05, tier: "uncommon", price: 9, priceV1: 6,
      description: "When a card lands correctly in this column → 5% chance it gains a random sticker" },
    // {rank} pillars: the rank locks the FIRST time the pillar shows in a
    // shop this climb — Underdog reads your deck's SCARCEST rank, Crowd
    // Favorite its most common (random tiebreak) — and holds all climb.
    { id: "underdog", unlock: { type: "behavior", stat: "cardsBuried", count: 40 }, label: "Underdog", icon: "🐜",
      kind: "composition", effect: "rankBury", digCount: 1, tier: "uncommon", price: 4, priceV1: 6,
      description: "When a {rank} lands in this column → [[bury]] 1 under that pile" },
    { id: "crowdFavorite", unlock: { type: "milestone", stat: "dealsSurvived", count: 18 }, label: "Crowd Favorite", icon: "📣",
      kind: "live", effect: "rankCoin", value: 3, tier: "uncommon", price: 10, priceV1: 6,
      description: "When a {rank} lands correctly in this column → +3 coins" },
    // ---- expansion Pillars ------------------------------------------------
    { id: "insurance", unlock: { type: "behavior", stat: "pilesLost", count: 55 }, label: "Insurance", icon: "🛟",
      kind: "scoring", effect: "insurance", value: 8, tier: "uncommon", price: 4, priceV1: 6,
      description: "[[dealEnd|At deal end]] if only one pile is alive → +8 coins" },
    { id: "ditto", unlock: { type: "milestone", stat: "runsWon", count: 1 }, label: "Ditto", icon: "🪞",
      kind: "meta", effect: "ditto", tier: "uncommon", price: 5, priceV1: 6,
      description: "Mirror the center column's Pillar" },
    // value = extra pile size per ♦ card (top or buried) in the column.
    { id: "stickerCount", inactive: true, label: "Massive Diamond", icon: "🏷️",
      kind: "modifier", effect: "heavyDiamond", value: 2, tier: "uncommon", price: 4,
      description: "♦ cards in this column count as +2 toward pile size" },
    // value = coins per prime-rank (2/3/5/7) card landing correctly here.
    { id: "prime", inactive: true, unlock: { type: "milestone", stat: "bossesBeaten", count: 20 }, label: "Prime", icon: "🔢",
      kind: "live", effect: "prime", value: 1, tier: "rare", price: 3,
      description: "When a prime-rank card (2/3/5/7) lands correctly in this column → +1 coin" },
    { id: "queensEye", iconSuit: "♠", label: "Queen's Eye", icon: "👁️",
      kind: "live", effect: "queensEye", tier: "uncommon", price: 4, priceV1: 6,
      description: "When a royal ♠ (J/Q/K) lands in this column → [[peek]]" },
    // v6.99: shuffles EVERY pile in the column, the landing pile included
    // (was "the other piles"); still an offer — tap-away declines.
    { id: "royalCourt", iconSuit: "♦", label: "Shuffler", icon: "👑",
      kind: "guess", effect: "shuffler", tier: "uncommon", price: 4, priceV1: 6,
      description: "When a ♦ lands in this column → optionally shuffle this column's piles" },
    // value = coins per buried card in the largest ♥-topped alive pile.
    { id: "excavator", inactive: true, unlock: { type: "behavior", stat: "cardsBuried", count: 60 }, label: "Excavator", icon: "⛏️",
      kind: "scoring", effect: "excavator", value: 1, tier: "uncommon", price: 3,
      description: "At deal end → +1 coin per buried card in this column's largest pile with a ♥ top card" },
    // chance = probability (0–1) the flip pays `value` (no suit requirement).
    { id: "gambler", inactive: true, unlock: { type: "behavior", stat: "jokersPlayed", count: 12 }, label: "Gambler", icon: "🎲",
      kind: "scoring", effect: "gambler", value: 3, chance: 0.5, tier: "uncommon", price: 5,
      description: "At deal end → 50/50: +3 coins or nothing" },
    { id: "lastRites", unlock: { type: "behavior", stat: "dealsWonLegendary", count: 1 }, label: "Last Rites", icon: "🕯️",
      kind: "live", effect: "lastRites", tier: "uncommon", price: 11, priceV1: 6,
      description: "When a pile in this column dies → [[peek]]" },
    // selfDestruct = probability (0–1) the Pillar destroys itself each deal end.
    // chance = probability the ♠ landing actually fires the peek.
    { id: "static", inactive: true, unlock: { type: "behavior", stat: "zenMediumWon", count: 2 }, label: "Static", icon: "🔌",
      kind: "live", effect: "static", chance: 0.5, tier: "rare", price: 3,
      description: "When a ♠ lands in this column → 50% chance to peek at the next card" },
    { id: "wildAces", unlock: { type: "behavior", stat: "jokersPlayed", count: 8 }, label: "Wild Aces", icon: "🃏",
      kind: "guess", effect: "wildAces", tier: "uncommon", price: 8, priceV1: 6,
      description: "Aces count as high or low in this column" },
    { id: "diamondAnchor", iconSuit: "♦", unlock: { type: "behavior", stat: "diamondsPlayed", count: 200 }, label: "Diamond Anchor", icon: "⚓",
      kind: "modifier", effect: "diamondAnchor", tier: "uncommon", price: 5, priceV1: 6,
      description: "[[dealEnd|At deal end]] → exclude each ♦-topped pile in this column from the smallest-pile score" },
    { id: "diamondDistribution", iconSuit: "♦", unlock: { type: "behavior", stat: "removalsUsed", count: 10 }, label: "Diamond Distribution", icon: "⚖️",
      kind: "guess", effect: "diamondDistribution", tier: "uncommon", price: 4, priceV1: 6,
      description: "When a ♦ lands in this column → make this column's piles equal size" },
    // DIAMOND WEIGHT (v7.22): the landed ♦ counts double toward pile size
    // (one latched sizeBonus on top of the card itself).
    { id: "diamondDoubleSize", iconSuit: "♦", label: "Diamond Weight", icon: "🏋️",
      kind: "guess", effect: "diamondDoubleSize", tier: "uncommon", price: 5,
      description: "When a ♦ lands in this column → it counts as 2 toward pile size" },
    // DIAMOND REVEAL (v7.22): the Revealer sticker's reveal-3, column-scoped
    // (see the `reveal` keyword).
    { id: "diamondReveal", iconSuit: "♦", label: "Diamond Reveal", icon: "🔍",
      kind: "guess", effect: "diamondReveal", tier: "uncommon", price: 6,
      description: "When a ♦ lands in this column → [[reveal|Reveal]] 3 cards" },
    // SAME POWER MAGNET (v7.23): two meta legs — the Mystery Same-Power slot
    // is ALWAYS on the shelf, and every deal starts with the Same Shield
    // charged. RARE (two strong legs) at the flat pillar price of 6.
    { id: "samePowerMagnet", label: "Same-Power Magnet", icon: "🧲",
      kind: "meta", effect: "samePowerMagnet", tier: "rare", price: 9, priceV1: 6,
      description: "A Same-Power is always offered in the shop\nStart each deal with the Same Shield charged" },

    /* ====================== ARCHETYPE BATCH v6.76 =======================
       Engine-implemented since v6.76. GATING (v6.80, user-approved): the
       simple/early/mid items ship UNGATED as starting items; the mid-late
       and late ARCHETYPE ANCHORS carry `unlock` gates below. Every price
       is an R4 PROPOSAL, marked TUNE. */

    // ---- Deck-composition Pillars — every condition below evaluates against
    //      the FULL deck (board + buried + remaining), LIVE, at each landing.
    // EMPTY RANKS family (v6.87): three legs on ONE derived condition —
    // ranks with zero copies anywhere in the full deck — and NOTHING else
    // shared: three effect keys, three handlers (bury / coins / pile size).
    // The removalsUsed ladder (30/40/50/60 with Royal Sanctuary) is the
    // deck-shaping teaching gate. New gates/costs STOP-FLAGGED in the
    // batch report.
    { id: "zeroRanksBury", iconSuit: "♣", unlock: { type: "behavior", stat: "removalsUsed", count: 40 }, label: "Empty Ranks Bury", icon: "🈳",
      kind: "live", effect: "clubZeroRanksBury", tier: "uncommon", price: 10, priceV1: 6,
      description: "When a ♣ lands in this column → [[bury]] 1 under that pile per [[emptyRank|empty rank]]" },
    // v6.98 RETRIGGER: fires on the MOST-HELD rank (live, ties → lowest —
    // the Chorus rule), not on ♥ — the Rank Focus bench's coin leg. The
    // effect key is STABLE (the clubRoots rename precedent); {rank} names
    // the live leader wherever a deck exists.
    { id: "heartZeroRanksCoin", unlock: { type: "behavior", stat: "removalsUsed", count: 50 }, label: "Empty Ranks Coins", icon: "🉐",
      kind: "live", effect: "heartZeroRanksCoin", value: 4, tier: "uncommon", price: 4, priceV1: 6,
      description: "When your [[mostHeld|most-held]] rank ({rank}) lands in this column → +4 coins per [[emptyRank|empty rank]]" },

    /* ---- RANK FOCUS bench (v6.98) — the most-held-rank trigger family.
       The trigger rank is DERIVED LIVE at every landing (full owned deck,
       ties → the LOWEST rank, the shared mostCopiedRank rule) and the
       {rank} template names the current leader. Gates ride the
       removalsUsed deck-shaping ladder — proposals, STOP-FLAGGED in the
       batch report. */
    // Bury leg: scales by the SAME empty-rank count the coins leg pays on.
    // UNCAPPED — the scaling model is in the v6.98 batch report.
    { id: "mostHeldRankBury", unlock: { type: "behavior", stat: "removalsUsed", count: 45 }, label: "Most-Held Bury", icon: "🀄",
      kind: "composition", effect: "mostHeldRankBury", tier: "uncommon", price: 6,
      description: "When your [[mostHeld|most-held]] rank ({rank}) lands in this column → [[bury]] 1 under that pile per [[emptyRank|empty rank]]" },
    // Tell leg (v7.01: the 3+-missing peek clause retired — text and
    // behavior; rare now).
    { id: "mostHeldRankTell", unlock: { type: "behavior", stat: "removalsUsed", count: 25 }, label: "Most-Held Tell", icon: "🎴",
      kind: "live", effect: "mostHeldRankTell", tier: "rare", price: 9, priceV1: 6,
      description: "When your [[mostHeld|most-held]] rank ({rank}) lands in this column → it shows a [[tell]]" },
    // RANK GAP: a landing is safe when the full deck holds ZERO copies of a
    // NEIGHBOURING rank. EDGE RULE (v6.98, documented choice): the rank line
    // does NOT wrap and a non-existent neighbour is NOT "absent" — a 2
    // qualifies only via its 3s, an Ace only via its Kings. (Wrapping has no
    // precedent — Ace is high everywhere but Wild Aces; and counting the
    // missing boundary neighbour as absent would make every 2 and Ace
    // unconditionally safe, an unwritten freebie.)
    // v7.15: a BURY, not a shield — the same gap read, on a correct landing.
    // digCount = cards buried under the landing pile.
    { id: "rankGapSafe", unlock: { type: "behavior", stat: "removalsUsed", count: 20 }, label: "Rank Gap", icon: "🕳️",
      kind: "live", effect: "rankGapBury", digCount: 1, tier: "uncommon", price: 6,
      description: "If a card lands in this column and your [[fullDeck|full deck]] holds zero copies of the rank above or below it → [[bury]] 1 under that pile" },
    { id: "diamondZeroRanksSize", inactive: true, unlock: { type: "behavior", stat: "removalsUsed", count: 60 }, label: "Empty Ranks Heavy", icon: "🈵",
      kind: "live", effect: "diamondZeroRanksSize", value: 1, tier: "uncommon", price: 8,
      description: "When a ♦ lands in this column → +1 pile size per rank with zero copies in your full deck" },
    // CRAZY EIGHTS: a composition condition (8s the most common rank in the
    // full deck) changes the column's STARTING pile size. The target size 8
    // is the mechanic itself — no knob.
    // TUNE: price 10 proposed (R4); deliberately huge vs normal starting size — flagged for balance.
    { id: "eightStart", inactive: true, unlock: { type: "behavior", stat: "perfectDeals", count: 12 }, label: "Crazy Eights", icon: "8️⃣",
      kind: "composition", effect: "startPileSizeEight", tier: "rare", price: 10,
      description: "If 8s are the most common rank in your full deck → this column's piles start at pile size 8" },
    // ROYAL SANCTUARY (v7.15): composition-gated TELL — a royal (J/Q/K)
    // landing in the column arms a tell on its pile while the full deck holds
    // no 2s. The no-2s condition is the whole knob (the v6.76 landing shield
    // is retired with its key, royalSafeNoTwos).
    { id: "royalSanctuary", unlock: { type: "behavior", stat: "removalsUsed", count: 30 }, label: "Royal Sanctuary", icon: "🏰",
      kind: "live", effect: "royalTellNoTwos", tier: "uncommon", price: 4, priceV1: 6,
      description: "If your [[fullDeck|full deck]] has no 2s → when a royal (J/Q/K) lands in this column it shows a [[tell]]" },
    // VOID TRIBUTE: {suit} pillar — the suit locks the FIRST time the pillar
    // shows in a shop this climb and holds all climb (shopRoll: "suit").
    // buryCount = cards buried per qualifying ♣ landing.
    // TUNE: price 8 proposed (R4).
    { id: "absentSuitClubBury", inactive: true, unlock: { type: "behavior", stat: "clubsPlayed", count: 200 }, label: "Void Tribute", icon: "🌫️",
      kind: "live", effect: "absentSuitClubBury", shopRoll: "suit", buryCount: 2, tier: "rare", price: 8,
      description: "If your full deck contains no {suit} → when a ♣ lands in this column, bury 2 cards under that pile" },
    // MAJORITY RULE (v7.13 redesign): a suit ENTIRELY missing from the full
    // deck makes its same-colour partner safe here (♥↔♦, ♣↔♠), read live.
    // Both colours short a suit → both partners safe; a partner missing too
    // → nothing to protect. The v6.76 {suit} shop roll and the 50% majority
    // threshold are retired (no roll, no knob).
    // storeGate: deck id → the earliest stage (0-based phase index, or
    // "final") the item may shelve on that deck; decks not named are
    // ungated. Mamma's suit-phased climb makes an early-stage suit absence
    // the phase's doing, not the deck's — so she shelves it last stage only.
    { id: "suitMajoritySafe", unlock: { type: "milestone", stat: "bossesBeaten", count: 6 }, label: "Majority Rule", icon: "🗳️",
      kind: "guess", effect: "suitMajoritySafe", tier: "uncommon", price: 4, priceV1: 6,
      storeGate: { mamma: "final" },
      description: "If a suit is missing from your [[fullDeck|full deck]] → its same-color partner is [[safe]] when it lands in this column (♥↔♦, ♣↔♠)" },
    // DIAMOND ECHO: the size bonus is DERIVED — +1 per duplicate of the
    // landing card's rank in the full deck — so there is no count knob.
    // TUNE: price 6 proposed (R4).
    { id: "diamondDupeSize", inactive: true, unlock: { type: "behavior", stat: "diamondsPlayed", count: 150 }, label: "Diamond Echo", icon: "👯",
      kind: "live", effect: "diamondDupeSize", tier: "uncommon", price: 6,
      description: "When a ♦ lands in this column → +1 pile size per duplicate of that card's rank in your full deck" },

    // CURSE WARD (v6.88; v7.07 model): the curse archetype's COUNTER-piece —
    // in this column a carrier that KILLS its pile does NOT convert its
    // killCurse stickers: they stay put, buried with it. A Jammer blocking
    // the pillar re-opens conversions (the shared resolvePillarDef rule).
    // Rarity/cost/unlock proposed — STOP-FLAGGED in the batch report.
    { id: "stickerCurseWard", unlock: { type: "behavior", stat: "stickersApplied", count: 40 }, label: "Curse Ward", icon: "🧿",
      kind: "live", effect: "stickerCurseWard", tier: "uncommon", price: 4, priceV1: 6,
      description: "Stickers in this column never convert into [[curse|curses]]" },
    // FINAL CUT (v6.88): deck-shaping PAYOFF — when this column's LAST
    // alive pile falls, the killer is permanently purged from the deck
    // (removeDeckCard, so it also feeds the removalsUsed unlock ladder).
    // Jokers/Blanks can't be purged. Proposal STOP-FLAGGED in the report.
    { id: "finalPilePurge", unlock: { type: "behavior", stat: "pilesLost", count: 50 }, label: "Final Cut", icon: "🎬",
      kind: "live", effect: "finalPilePurge", tier: "uncommon", price: 10, priceV1: 6,
      description: "When the last pile in this column dies → [[purge]] the card that killed it" },

    // ---- SAME-TOLERANCE family (family: "sameTolerance") -----------------
    // Four relaxations of what survives a SAME call in this column; `tol`
    // selects the rule. ONE same-tolerance pillar per column MAX, enforced
    // at placement (engine work to come — the data carries the family tag
    // now). Every description states the family rule: a survived Same counts
    // as a FULL correct Same — it charges the Same Shield and fires the
    // equipped Same-Power.
    // TUNE: price 9 proposed (R4).
    { id: "sameTolNear", unlock: { type: "behavior", stat: "correctSames", count: 52 }, label: "Close Call", icon: "🤏",
      kind: "guess", effect: "sameTolerance", family: "sameTolerance", tol: "near", tier: "uncommon", price: 8, priceV1: 6,
      description: "Same calls are [[safe]] on cards ±1 in value in this column — a survived Same counts as a full correct Same (charges the Same Shield, fires your Same-Power)" },
    // TUNE: price 7 proposed (R4).
    { id: "sameTolRoyal", unlock: { type: "behavior", stat: "samesCalled", count: 40 }, label: "Royal Pair", icon: "🤴",
      kind: "guess", effect: "sameTolerance", family: "sameTolerance", tol: "royalPair", tier: "uncommon", price: 4, priceV1: 6,
      description: "A royal landing on a royal is [[safe]] on a Same call in this column" },
    // TUNE: price 7 proposed (R4).
    { id: "sameTolSum10", inactive: true, label: "Perfect Ten", icon: "🔟",
      kind: "guess", effect: "sameTolerance", family: "sameTolerance", tol: "sum10", tier: "uncommon", price: 7,
      description: "Ranks summing to 10 survive a Same call in this column. A survived Same counts as a full correct Same — charges the Same Shield and fires your Same-Power" },
    // SAME SUIT SAFE (v6.83): back to the SUIT match it always ran — a card
    // landing on its own suit is safe here, Same calls included. It briefly
    // became a rank match in v6.82; the suit version is the keeper, held in
    // check by the RARE tier instead (it was uncommon).
    // TUNE: price 6 proposed (R4).
    { id: "sameTolSuit", label: "Same Suit Safe", icon: "🧥",
      kind: "guess", effect: "sameTolerance", family: "sameTolerance", tol: "sameSuit", tier: "uncommon", price: 7, priceV1: 6,
      description: "A card landing on its own suit is [[safe]] in this column" },

    // ---- SHIELDS ----------------------------------------------------------
    // RANK SHIELD (dynamic, v6.78): at the START of each deal the shield
    // re-reads your FULL deck and protects its most common rank. Tie rule:
    // the INCUMBENT (the rank that's been most common longest) keeps the
    // shield until strictly surpassed; a tie with no incumbent picks
    // randomly (deal-seeded). The current rank shows on the plaque and in
    // the {rank} template below.
    // TUNE: price 5 proposed (R4).
    // SOLO SHIELD (v7.15, was Rank Shield — id and effect key unchanged): the
    // INVERSE read. A rank the full deck holds exactly ONE of is safe when it
    // lands here — scarcity, not density (the Rank Focus side). No deal-start
    // pick, no incumbent, no {rank} template: the full deck is read live at
    // the landing.
    { id: "rankShield", label: "Solo Shield", icon: "🔰",
      kind: "guess", effect: "rankShield", tier: "uncommon", price: 9, priceV1: 6,
      description: "If your [[fullDeck|full deck]] holds only 1 card of a rank → that rank is [[safe]] when it lands in this column" },
    // SCARCE SUIT (v6.81, was "Daily Suit"; v7.15 a BURY): each deal start
    // reads the FULL deck for the suit it holds the FEWEST of — a suit at
    // ZERO is the scarcest and IS chosen (v6.82); v7.07 ties → every tied
    // suit. A landing of that suit in the column buries digCount under its
    // pile (the v6.81 landing shield is retired with its key,
    // suitShieldDaily). The item id "suitShield" is STABLE (saves bind to
    // it); the plaque still shows the qualifying suit(s).
    { id: "suitShield", label: "Scarce Suit", icon: "📉",
      kind: "live", effect: "suitScarceBury", digCount: 1, tier: "uncommon", price: 6,
      description: "The suit your [[fullDeck|full deck]] holds the fewest of → [[bury|buries]] 1 under the pile it lands on in this column (ties → every tied suit)" },

    // ---- ECONOMY / STORE --------------------------------------------------
    // FLAT PURGE (v6.87 rework; repriced v7.22): an ON-PURCHASE one-shot —
    // the Purge ladder's CURRENT price drops to `fraction` of itself,
    // rounded up, NO floor (v7.22 dropped the value-floor: 5 → 3), and later
    // steps climb from the cut price (the Old Joker's purgeDiscount
    // mechanism, without his steeper-step clawback). STOP-FLAGGED in the
    // batch report: a one-shot on a permanent pillar slot.
    // v7.08: payoutPurge = the deal-end coin leg's source — "price" pays the
    // store's CURRENT Purge price, "count" the Purges bought this climb.
    { id: "purgeFlatFive", label: "Flat Purge", icon: "✋",
      kind: "meta", effect: "purgeHalve", fraction: 0.5, payoutPurge: "price", tier: "uncommon", price: 4, priceV1: 6,
      description: "On purchase → halve the shop's [[purge|Purge]] price\n[[dealEnd|At deal end]] → +X coins, X = the shop's current Purge price" },
    // ON THE HOUSE: covers the FIRST restock per store visit AND the FIRST
    // reshuffle per deal, and pays `value` coins at each cleared deal's end
    // (v7.05 — the coin leg is new; a flat deal-end bonus, no condition).
    { id: "firstFree", label: "On the House", icon: "🆓",
      kind: "meta", effect: "firstFree", value: 2, tier: "uncommon", price: 7, priceV1: 6,
      description: "First restock of each shop and first reshuffle of each deal are free\n[[dealEnd|At deal end]] → +2 coins" },
    // EIGHT BALL (v6.97): a TELL trigger on an 8 landing — the tell arms on
    // the landing pile, reading the next draw's direction. No knobs. The peek
    // retired with the old `eightPeek` effect key (the item id is STABLE —
    // saves and art bind to it; only the effect key moved).
    // TUNE: price 3 proposed (R4).
    { id: "eightPeek", label: "Eight Ball", icon: "🎱",
      kind: "live", effect: "eightTell", tier: "uncommon", price: 7, priceV1: 6,
      description: "When an 8 lands in this column → [[tell]] on that card" },

    // ---- PAUPER family -----------------------------------------------------
    // PAUPER: all four gate on a LIGHT purse — purseBelow = the exclusive
    // coin ceiling, read ONCE as the deal starts (v7.33: 5, down from 10,
    // and no longer live — the median purse leaving a shop is 3, so under
    // 10 at any landing was most players most of the time; walking into a
    // deal under 5 is a choice). Flat broke = exactly 0 at that same read.
    // PAUPER'S HEART (v7.15): a ♥ landing in the column arms a TELL on its
    // pile while the purse is under the ceiling, and a flat-broke purse
    // (exactly 0) ALSO peeks the next card on that landing. The v6.98 landing
    // shield is retired with its key (pauperHeartSafe).
    { id: "pauperHeart", iconSuit: "♥", label: "Pauper's Heart", icon: "❤️‍🩹",
      kind: "live", effect: "pauperHeartTell", purseBelow: 5, tier: "uncommon", price: 8, priceV1: 6,
      description: "If [[broke]] → when a ♥ lands in this column it shows a [[tell]]\nIf [[flatBroke|flat broke]] → [[peek]]" },
    // value = the pile size a ♦ counts toward (board-wide) while broke,
    // replacing the normal +1.
    // TUNE: price 3 proposed (R4).
    { id: "pauperDiamond", inactive: true, label: "Pauper's Diamond", icon: "💎",
      kind: "live", effect: "pauperDiamondSize", purseBelow: 5, value: 2, tier: "common", price: 3,
      description: "While your purse holds under 10 coins → a ♦ landing anywhere on the board counts +2 toward pile size instead of +1" },
    // No knobs — the tell (higher/lower/same) is the mechanic.
    // v6.93: cost 8 (was the family's flat 2 — the tell is the strongest
    // Pauper effect and priced like the weakest).
    { id: "pauperSpade", iconSuit: "♠", label: "Pauper's Spade", icon: "🥄",
      kind: "live", effect: "pauperSpadeTell", purseBelow: 5, tier: "uncommon", price: 6,
      description: "If [[broke]] → when a ♠ lands in this column it shows a [[tell]]\nIf [[flatBroke|flat broke]] → all piles show a [[tell]]" },
    // digCount = cards buried per qualifying ♣ landing while under the
    // purse ceiling; digCountBroke REPLACES it at exactly 0 coins (v6.98 —
    // the two-tier Pauper bench: broke is good, flat broke is better).
    { id: "pauperClub", iconSuit: "♣", label: "Pauper's Fattening", icon: "🍀",
      kind: "live", effect: "pauperClubBury", purseBelow: 5, digCount: 1, digCountBroke: 3, tier: "uncommon", price: 11, priceV1: 6,
      description: "If [[broke]] → when a ♣ lands in this column [[bury]] 1\nIf [[flatBroke|flat broke]] → [[bury]] 3" },

    // PAUPER'S DIAMOND (v6.98, id pauperDiamondEqualize): a NEW item — the
    // pile-size pauperDiamond retired in the v6.94 cull and stays retired.
    // While the purse is under the ceiling a ♦ landing in the column
    // equalises EVERY alive pile (Donate's board-wide walk); at exactly 0
    // coins the landing ALSO offers an optional purge — the player may tap
    // any alive pile board-wide and its top card leaves the deck for good
    // (decline is free; the card beneath becomes the new top, and a
    // one-card pile dies with its card).
    { id: "pauperDiamondEqualize", iconSuit: "♦", label: "Pauper's Diamond", icon: "💎",
      kind: "live", effect: "pauperDiamondEqualize", purseBelow: 5, tier: "uncommon", price: 4, priceV1: 6,
      description: "If [[broke]] → when a ♦ lands in this column make all piles the same size\nIf [[flatBroke|flat broke]] → optionally [[purge]] the top card of any pile board-wide" },

    // ---- CURSE + THINNING ---------------------------------------------------
    // CURSE HARVEST: turns a cursed landing into value. digCount = cards
    // buried per cursed landing; the peek after is fixed (the mechanic).
    // TUNE: price 7 proposed (R4).
    { id: "curseHarvest", label: "Curse Harvest", icon: "🧺",
      kind: "live", effect: "curseBuryPeek", digCount: 1, tier: "uncommon", price: 5, priceV1: 6,
      description: "When a [[curse|cursed]] card lands in this column → [[bury]] 1 under that pile, then [[peek]]" },
    // CLUB THIN: per = the deck-remaining step the bury scales on;
    // digCount = cards buried per full step.
    // TUNE: price 6 proposed (R4).
    { id: "clubThin", inactive: true, unlock: { type: "behavior", stat: "cardsBuried", count: 150 }, label: "Club Thin", icon: "✂️",
      kind: "live", effect: "clubThin", per: 25, digCount: 1, tier: "uncommon", price: 6,
      description: "When a ♣ lands in this column → bury 1 card per 25 cards remaining in the deck" },
    // RANK PURGE: an ON-PURCHASE purge — {rank} rolls the first time the
    // pillar shows in a shop this climb (shopRoll: "rank"), is shown before
    // purchase, and every copy leaves the deck at buy time. Fires once, at
    // the shop; nothing in-deal.
    // Price 10 is USER-SPECIFIED (not an R4 proposal).
    { id: "purgeRank", inactive: true, label: "Rank Purge", icon: "🗑️",
      kind: "meta", effect: "purgeRank", shopRoll: "rank", tier: "rare", price: 6,
      description: "On purchase → purge every {rank} from your deck (no effect during deal)" },

    // SIZE-ONE DIAMONDS (archetype batch v6.76 — ungated, data only):
    // value = the pile size a ♦ counts toward (board-wide) while the column
    // holds a size-1 pile, replacing the normal +1.
    // TUNE: price 5 proposed (R4).
    { id: "sizeOneDiamonds", inactive: true, label: "Diamond Lifeline", icon: "🔷",
      kind: "live", effect: "sizeOneDiamonds", value: 2, tier: "uncommon", price: 5,
      description: "While any pile in this column has pile size 1 → a ♦ landing anywhere on the board counts +2 toward pile size instead of +1" },
  ],

  /* --------------------------------------------------------------------
     BASES — column artifacts bound to the BOTTOM of a column. ACTIVE,
     once-per-deal powers: they charge each deal, fire once when tapped,
     and stay spent until the next deal. `target: "pile"` means
     the player picks a target pile. `digCount`/`peekCount`/`coinPerPile`/
     `coinPerCard`/`buryPerSticker`/`reward` are effect knobs.
  -------------------------------------------------------------------- */
  bases: [
    // peekCount = upcoming cards peeked after the sacrifice.
    { id: "kamikaze", iconSuit: "♠", unlock: { type: "milestone", stat: "dealsWonLegendary", count: 2 }, label: "Kamikaze", icon: "💥",
      kind: "active", effect: "kamikaze", peekCount: 2, tier: "uncommon", price: 6,
      description: "Kill a random ♠-topped pile in this column → [[peek]] the next 2 cards" },
    // v7.01: the all-♠ gate retired — X scales with the ♠ tops instead.
    { id: "spadePeek", iconSuit: "♠", unlock: { type: "behavior", stat: "zenHardWon", count: 1 }, label: "Spade Peeker", icon: "🔦",
      kind: "active", effect: "spadePeek", tier: "uncommon", price: 4, priceV1: 6,
      description: "[[peek|Peek]] the next X cards, X = piles in this column with a ♠ top card" },
    { id: "shuffleColumn", label: "Upheaval", icon: "🌀",
      kind: "active", effect: "shuffleColumn", tier: "uncommon", price: 6,
      description: "Shuffle every pile in this column" },
    { id: "revive", label: "Phoenix", icon: "🔥",
      kind: "active", effect: "reviveBase", tier: "uncommon", price: 9, priceV1: 6,
      description: "Revive a random dead pile in this column — buried cards return to the deck" },
    // MASS REVIVE (v7.23): one roll at `value`% + `perDiamond`% per ♦-topped
    // alive pile on the BOARD — revives every dead pile. RARE (board-wide) at
    // the flat Base price of 6; the other four v7.23 Bases are uncommon at 6.
    { id: "massRevive", label: "Mass Revive", icon: "🪦",
      kind: "active", effect: "massRevive", value: 10, perDiamond: 10, tier: "rare", price: 9, priceV1: 6,
      description: "10% chance → revive every dead pile (+10% per ♦-topped alive pile on the board)" },
    // DUPLICATOR (v7.23): copy one top card onto another (stickers ride).
    { id: "topCardDuplicate", label: "Duplicator", icon: "👥",
      kind: "active", effect: "topCardDuplicate", tier: "uncommon", price: 4, priceV1: 6,
      description: "Choose a [[topCard|top card]] to copy, then a different top card → the copy takes its place, stickers and all. The replaced card goes back into the deck" },
    // CURSE SIGHT (v7.23): peek X, X = the column's cursed tops.
    { id: "curseCountPeek", label: "Curse Sight", icon: "🧿",
      kind: "active", effect: "curseCountPeek", tier: "uncommon", price: 5, priceV1: 6,
      description: "[[peek|Peek]] the next X cards — X = cursed top cards in this column" },
    // CURSE DIG (v7.23): bury under each cursed-topped pile in the column.
    { id: "curseBury", label: "Curse Dig", icon: "🕳️",
      kind: "active", effect: "curseBury", tier: "uncommon", price: 5, priceV1: 6,
      description: "[[bury|Bury]] 1 under each pile with a cursed top card in this column" },
    // DEEP REVEAL (v7.23): the Revealer sticker's reveal-3 on a Base (see
    // the `reveal` keyword).
    { id: "revealThree", label: "Deep Reveal", icon: "🔎",
      kind: "active", effect: "revealThree", tier: "uncommon", price: 6,
      description: "[[reveal|Reveal]] 3 cards" },
    { id: "randomSticker", unlock: { type: "behavior", stat: "stickersApplied", count: 30 }, label: "Wild Sticker", icon: "🎲",
      kind: "active", effect: "randomSticker", tier: "uncommon", price: 9, priceV1: 6,
      description: "Apply a random sticker to a random top card in this column" },
    // BALLAST (v6.88): BOARD-WIDE now — the column walk retired with the
    // text. Same conserve-and-hand-down algorithm, every alive pile.
    { id: "evenOut", label: "Ballast", icon: "🪨",
      kind: "active", effect: "evenOut", tier: "uncommon", price: 4, priceV1: 6,
      description: "Make every pile on the board equal size" },
    { id: "setValue", unlock: { type: "milestone", stat: "runsWon", count: 2 }, label: "Rank Setter", icon: "🗿",
      kind: "active", effect: "setValue", tier: "uncommon", price: 8, priceV1: 6,
      description: "Permanently set this column's top cards to the bottom pile's rank" },
    { id: "setSuit", unlock: { type: "milestone", stat: "runsWon", count: 3 }, label: "Suit Setter", icon: "🎨",
      kind: "active", effect: "setSuit", tier: "uncommon", price: 4, priceV1: 6,
      description: "Permanently set this column's top cards to the bottom pile's suit" },
    // buryPerSticker = deck cards buried per sticker peeled off the pile card.
    { id: "stickerHarvest", unlock: { type: "behavior", stat: "stickersApplied", count: 115 }, label: "Sticker Harvest", icon: "🌾",
      kind: "active", effect: "stickerHarvest", target: "pile", buryPerSticker: 2, tier: "uncommon", price: 4, priceV1: 6,
      description: "Choose a pile → [[bury]] 2 per sticker on its top card, then peel all those stickers" },
    { id: "refreshBases", unlock: { type: "behavior", stat: "basesPlaced", count: 25 }, label: "Reactor", icon: "⚛️",
      kind: "active", effect: "refreshBases", tier: "uncommon", price: 4, priceV1: 6,
      description: "Recharge your other two Bases" },
    // ---- expansion Bases --------------------------------------------------
    // digCount = cards buried under each matching-suit-topped pile.
    { id: "clubDig", unlock: { type: "behavior", stat: "clubsPlayed", count: 250 }, label: "Club Dig", icon: "♣️",
      kind: "active", effect: "suitDig", suit: "♣", digCount: 1, tier: "uncommon", price: 4, priceV1: 6,
      description: "[[bury|Bury]] 1 under each ♣-topped pile in this column" },
    // peekCount = upcoming cards peeked after the demolition. Destroys THIS
    // column's pillar; with no pillar here the base stays yellow.
    { id: "demolish", unlock: { type: "behavior", stat: "pillarsPlaced", count: 18 }, label: "Demolish", icon: "🔨",
      kind: "active", effect: "demolish", peekCount: 3, tier: "uncommon", price: 4, priceV1: 6,
      description: "Permanently destroy this column's Pillar → [[peek]] the next 3 cards" },
    // coinPerPile = coins gained per ♥-topped pile destroyed.
    { id: "heartDemolish", iconSuit: "♥", unlock: { type: "behavior", stat: "heartsPlayed", count: 90 }, label: "Heart Demolish", icon: "💔",
      kind: "active", effect: "heartDemolish", coinPerPile: 4, tier: "uncommon", price: 4, priceV1: 6,
      description: "Destroy every ♥-topped pile in this column → +4 coins per pile" },
    // coinPerCard = coins gained per ♥ card counted in the column.
    { id: "tax", iconSuit: "♥", label: "Heart Tax", icon: "🧾",
      kind: "active", effect: "tax", suit: "♥", coinPerCard: 1, tier: "uncommon", price: 5, priceV1: 6,
      description: "+1 coin per ♥ card in this column's piles — every card, not just the tops" },
    // ---- Same-charge / Same-power bases (activated, once per deal) ----
    { id: "rechargeSame", unlock: { type: "milestone", stat: "correctSames", count: 28 }, label: "Recharge Cell", icon: "🔋",
      kind: "active", effect: "rechargeSameShield", tier: "uncommon", price: 8, priceV1: 6,
      description: "Charge the Same Shield" },
    { id: "activateSame", unlock: { type: "behavior", stat: "correctSames", count: 44 }, label: "Power Surge", icon: "⚡",
      kind: "active", effect: "activateSamePower", tier: "uncommon", price: 8, priceV1: 6,
      description: "Fire your Same-Power" },
    // LAST RESORT: the panic button — bury the WHOLE remaining deck under
    // one pile here and the deal ends as a win, scored normally. Never in a
    // boss deal. It blows itself up AND any base beside it on use.
    { id: "lastResort", unlock: { type: "behavior", stat: "pilesLost", count: 75 }, label: "Last Resort", icon: "🧨",
      kind: "active", effect: "lastResort", tier: "uncommon", price: 6,
      description: "If not a boss deal → [[bury]] the whole deck under a pile in this column and win instantly (destroys itself and any adjacent Base)" },
    // EMPTY PURSE (v7.01 rework): the spend BURIES now — 1 card per
    // `perCoins` spent, spread round-robin across this column's alive piles
    // (deck-limited), then one peek regardless of the spend.
    { id: "emptyPurse", unlock: { type: "milestone", stat: "coinsEarnedLifetime", count: 150 }, label: "Empty Purse", icon: "👛",
      kind: "active", effect: "emptyPurse", perCoins: 5, tier: "uncommon", price: 4, priceV1: 6,
      description: "Spend all your coins → [[bury]] 1 per 5 coins spent, then [[peek]]" },
    // SAME TELL: answers exactly one question — is the next card the same
    // rank as a top card ANYWHERE on the board? A match gets the = mark;
    // no match, no word. (v6.62: board-wide, was this-column-only.)
    { id: "sameTell", label: "Same Tell", icon: "🪞",
      kind: "active", effect: "sameTell", tier: "uncommon", price: 8, priceV1: 6,
      description: "If the next card matches a top card's rank anywhere on the board → that pile shows a [[tell]]" },
    // LONE EYE: a plain peek at the next card. (v7.06 — the old
    // "only while no Same-Power is equipped" condition was removed.)
    { id: "lonePeek", unlock: { type: "behavior", stat: "samesCalled", count: 8 }, label: "Lone Eye", icon: "👁",
      kind: "active", effect: "lonePeek", tier: "uncommon", price: 6,
      description: "[[peek|Peek]]" },
    // CLUB ORACLE: reads the next card against EVERY ♣ top in its column.
    { id: "clubOracle", iconSuit: "♣", unlock: { type: "behavior", stat: "clubsPlayed", count: 90 }, label: "Club Oracle", icon: "🔮",
      kind: "active", effect: "clubTell", tier: "uncommon", price: 7, priceV1: 6,
      description: "[[tell|Tell]] each ♣-topped pile in this column for the next draw" },
    // AMBUSH ONLY. Its light is green during an ambush and red every other
    // deal — it is a panic button you carry for the deals you did not choose.
    { id: "ambushOut", unlock: { type: "behavior", stat: "ambushesWon", count: 3 }, label: "Escape Hatch", icon: "🚪",
      kind: "active", effect: "ambushWin", tier: "uncommon", price: 8, priceV1: 6,
      description: "If in a Just a Two ambush → clear the deal instantly" },

    /* ====================== ARCHETYPE BATCH v6.76 =======================
       Engine-implemented since v6.76. GATING (v6.80): early/mid bases ship
       UNGATED except Purge Coupon; the anchors (Transmute, Chorus) gate.
       Every price is an R4 PROPOSAL, marked TUNE. */

    // PURGE COUPON (v6.93 rework): the cut is no longer flat — on fire the
    // store's Purge price drops by perDiamond for each ♦-TOPPED pile in this
    // column (a live board read, so it can't fire with none showing). The
    // cut only exists in-deal, so the live ladder preview (current → new
    // price) is COMPUTED at fire time by the deal UI — the data text stays
    // token-free and can never leak a raw {current}/{new} anywhere (the
    // Collection / post-fire popup leaks this replaces). min = the floor
    // the price never drops below. A store-side lever carried on a base.
    // TUNE: price 5 proposed (R4).
    { id: "purgeDiscount", iconSuit: "♦", unlock: { type: "behavior", stat: "removalsUsed", count: 3 }, label: "Purge Coupon", icon: "🎟️",
      kind: "active", effect: "purgeDiscount", perDiamond: 1, min: 5, tier: "uncommon", price: 10, priceV1: 6,
      description: "−1 to the shop's [[purge|Purge]] price per ♦-topped pile in this column (minimum 5)" },
    // BONUS RESET (v6.88): trade the deal's banked bonus coins for sight.
    // Only fireable while MORE than 1 bonus coin is banked and the deck
    // still holds a card to show. Rarity/cost/unlock proposed — STOP-FLAGGED
    // in the batch report.
    // perCoins = bonus coins per card buried (v7.09: the reset now BURIES —
    // floor(bonus ÷ perCoins) cards round-robin across the column's alive
    // piles — before the peek; the >1-coin gate is unchanged).
    { id: "bonusResetPeek", unlock: { type: "milestone", stat: "coinsEarnedLifetime", count: 80 }, label: "Bonus Reset", icon: "🔄",
      kind: "active", effect: "bonusResetPeek", perCoins: 3, tier: "uncommon", price: 4, priceV1: 6,
      description: "[[bury|Bury]] 1 per 3 bonus coins earned this deal, spread across this column's piles → [[peek]]\nBonus coins earned this deal reset to 0" },
    // TRANSMUTE: an ON-PURCHASE base — it fires at BUY time and never in a
    // deal. Its target {rank} is DERIVED LIVE — the rank your full deck
    // holds the most copies of at buy time (ties → lowest; recomputed for
    // every display, so the shelf always names the current leader). Only
    // the {suit} rolls at the store (shopRoll, first shelf appearance this
    // climb, shown before purchase).
    // TUNE: price 8 proposed (R4).
    { id: "transmute", inactive: true, unlock: { type: "milestone", stat: "bossesBeaten", count: 8 }, label: "Transmute", icon: "⚗️",
      kind: "active", effect: "transmute", shopRoll: "suit", tier: "rare", price: 8,
      description: "Change all {rank}s to {suit}" },
    // SACRIFICE: target: "pile" — the player picks the pile whose top card
    // is purged from the deck; the pile then dies. Thinning at a blood price.
    // TUNE: price 6 proposed (R4).
    { id: "sacrifice", label: "Sacrifice", icon: "🩸",
      kind: "active", effect: "sacrifice", target: "pile", tier: "uncommon", price: 8, priceV1: 6,
      description: "Choose a pile → [[purge]] its top card, then kill that pile" },
    // DEVIL'S DEAL: doubles run.bonusCoins (this deal's bonus tally), then
    // inflicts a curse on a top card in this column. No knobs — the trade is
    // the mechanic. Stays AMBER until at least 1 bonus coin is banked
    // (v6.93: it can't double a non-positive bonus — a 0×2 fire was a
    // wasted charge).
    // TUNE: price 8 proposed (R4).
    { id: "devilsDeal", label: "Devil's Deal", icon: "😈",
      kind: "active", effect: "devilsDeal", tier: "uncommon", price: 5, priceV1: 6,
      description: "Double bonus coins earned this deal → add a [[curse]] to a top card in this column" },
    // CLEANSE: strips every curse off this column's top cards. No knobs.
    // TUNE: price 5 proposed (R4).
    { id: "cleanseColumn", label: "Cleanse", icon: "🧼",
      kind: "active", effect: "cleanseColumn", tier: "uncommon", price: 6,
      description: "Remove all [[curse|curses]] from this column's top cards" },
    // CHORUS: the target rank is DERIVED — the rank your full deck holds the
    // most copies of — so there is no rank knob.
    // TUNE: price 8 proposed (R4).
    { id: "chorus", unlock: { type: "milestone", stat: "bestCampaignScore", count: 160 }, label: "Chorus", icon: "🎼",
      kind: "active", effect: "chorus", tier: "uncommon", price: 8, priceV1: 6,
      // v6.89: {rank} names the LIVE most-common rank wherever the player
      // can see it before firing (shelf, confirm prompt, hold-help) — the
      // generic fallback still reads "your deck's most common rank" where
      // no deck exists yet (unlock popup, Collection).
      description: "Set every top card in this column to the most common card rank ({rank})" },
    // MISSING RANK DIG (v7.04 NEIGHBOR rework): per pile in THIS column,
    // count how many of the pile top's two neighbour ranks (one above, one
    // below) hold zero copies in the full deck, and bury that many under it
    // — 0/1/2, capped by construction. Ace and 2 sit at the rank edges and
    // have ONE real neighbour (no wrap — the Rank Gap precedent): a 2 checks
    // only its 3, an Ace only its King, so an edge card buries at most 1.
    { id: "missingRankDig", unlock: { type: "behavior", stat: "removalsUsed", count: 35 }, label: "Missing Rank Dig", icon: "⛏️",
      kind: "active", effect: "missingRankDig", tier: "uncommon", price: 5, priceV1: 6,
      description: "For each pile in this column → [[bury]] 1 per neighbor rank of its top card that is an [[emptyRank|empty rank]]" },
    // DIAMOND BOOST (v6.78: column-wide, no target pick) — value = the pile
    // size added to EVERY ♦-topped pile in the column.
    // TUNE: price 3 proposed (R4).
    { id: "diamondBoost", inactive: true, label: "Diamond Boost", icon: "💠",
      kind: "active", effect: "diamondBoost", value: 3, tier: "common", price: 3,
      description: "Every pile with a ♦ top card in this column → +3 pile size" },
  ],

  /* --------------------------------------------------------------------
     SAME-POWERS — the artifact class a correct Same triggers. Exactly ONE
     is equipped at a time; every power acts on the piles DIRECTLY linked
     (via the synapse network) to the pile the Same was called on.
     `value` is the per-link coefficient (cards buried / coins / size).
  -------------------------------------------------------------------- */
  samePowers: [
    // value = cards buried under EACH directly-linked alive pile.
    // v7.07 EXPERIMENT — allPiles: true buries under EVERY alive pile. To
    // REVERT: set allPiles: false and restore the description
    // "Bury 1 card under every {suit}-topped pile" ({suit} is the climb-fixed
    // rolled suit; native substitutes it live).
    { id: "linkBury", unlock: { type: "behavior", stat: "samesCalled", count: 30 }, label: "Burrow", icon: "🦫",
      effect: "linkBury", value: 1, tier: "uncommon", price: 10, allPiles: true,
      description: "[[bury|Bury]] 1 under every pile" },
    { id: "linkRevive", unlock: { type: "behavior", stat: "correctSames", count: 24 }, label: "Rekindle", icon: "🌱",
      effect: "linkRevive", tier: "uncommon", price: 10,
      description: "Revive a dead pile" },
    // value = coins per alive pile on the board (board-wide, not just linked).
    { id: "linkCoins", label: "Dividend", icon: "💰",
      effect: "linkCoins", value: 1, tier: "uncommon", price: 10,
      description: "+1 coin per alive pile" },
    { id: "linkShuffle", label: "Link Shuffler", icon: "🔀",
      effect: "linkShuffle", tier: "uncommon", price: 10,
      description: "Shuffle every alive pile" },
    // CLEANSE ALL (v6.88): the Cleanse Base's board-wide, Same-gated
    // sibling — every correct Same strips every curse from every alive
    // top, durably (.cursePeeled). Distinctness vs the Base reported.
    { id: "sameCleanseAll", unlock: { type: "behavior", stat: "correctSames", count: 40 }, label: "Cleanse All", icon: "🫧",
      effect: "sameCleanseAll", tier: "uncommon", price: 10,
      description: "Clear all [[curse|curses]] from every top card on the board" },
    { id: "samePeek", label: "Same Peeker", icon: "👁️",
      effect: "samePeek", tier: "uncommon", price: 10,
      description: "[[peek|Peek]]" },
    // SECOND SIGHT (v6.78): ONE draw of total vision — every alive pile
    // shows its tell (higher/lower/same) for the next draw only, then the
    // draw consumes them all (the Club Oracle window mechanic, board-wide).
    { id: "linkTell", unlock: { type: "behavior", stat: "correctSames", count: 16 }, label: "Second Sight", icon: "🔮",
      effect: "linkTell", tier: "uncommon", price: 10,
      description: "Every alive pile gets a [[tell]] for the next draw" },
    // Sprays the CALLED pile's whole column. Each sticker is rolled from the
    // grantable pool and is PERMANENT — it stays on the card after the deal.
    // v7.07 EXPERIMENT — allPiles: true sprays EVERY top card on the board.
    // To REVERT: set allPiles: false and restore the description
    // "Apply a random sticker to every top card in this column".
    { id: "linkSticker", unlock: { type: "behavior", stat: "stickersApplied", count: 70 }, label: "Sticker Spray", icon: "🎨",
      effect: "linkSticker", tier: "uncommon", price: 10, allPiles: true,
      description: "Apply a random sticker to every top card on the board" },
    // LONG ODDS (v7.11): a correct Same collapses the pair — the card the
    // landed card lands ON is purged from the deck for good, immediately. No
    // roll, no picker (the v6.89 50% roll and the v7.07 deal-end grant are
    // both retired). A two-card pile survives as the landed card alone.
    // v7.20: a JOKER beneath IS cut (a Same on a Joker is always correct, so
    // an exempt Joker was a free permanent pile-shield); only a Blank stays
    // uncuttable.
    { id: "linkPurge", unlock: { type: "behavior", stat: "removalsUsed", count: 14 }, label: "Long Odds", icon: "🎯",
      effect: "linkPurge", tier: "uncommon", price: 10,
      description: "[[purge|Purge]] the card beneath the landed card" },
    { id: "linkHeavy", inactive: true, unlock: { type: "behavior", stat: "perfectDeals", count: 4 }, label: "Same Heavy", icon: "🧱",
      effect: "linkHeavy", value: 1, hubValue: 3, tier: "rare", price: 9,
      description: "Add +1 pile size to every pile, and +3 to the pile you called Same on" },

    /* ====================== ARCHETYPE BATCH v6.76 =======================
       Engine-implemented since v6.76; gated in v6.80 (a late anchor —
       samesCalled teaches the build). Price is an R4 PROPOSAL, marked TUNE. */
    // RANK FLOOD (v7.15: THIS COLUMN only, was board-wide): the hub's
    // column's alive tops take the called card's rank off a correct Same. No
    // knobs — the Joker edge cases (Joker on either side ranks piles by the
    // ranked card; Joker-on-Joker makes Aces) are the mechanic.
    { id: "rankFlood", unlock: { type: "behavior", stat: "samesCalled", count: 60 }, label: "Rank Flood", icon: "🌊",
      effect: "rankFlood", tier: "uncommon", price: 10,
      description: "Set this column's top cards to this card's rank — a Joker on either side ranks them by the ranked card; Joker-on-Joker makes Aces" },
  ],

  /* --------------------------------------------------------------------
     PACK-CARD STICKER ODDS — how many stickers one freshly granted card
     carries. [maxRoll, stickerCount] pairs, checked IN ORDER against a
     uniform 0..1 roll (a roll that passes every maxRoll gets 0 stickers);
     maxRoll must strictly ascend. ONE rule for every roll site: store
     card packs, the store's individual-card slot (genNormalCard) and
     Mr. Smith's map grants (+1 nodes / map packs).
  -------------------------------------------------------------------- */
  // v6.73: ONE pack distribution everywhere — 75% bare, 20% one sticker,
  // 4% two, 1% three (checked in order: roll < cap → that many stickers).
  // Sealed map packs roll THIS table in CampaignState.applyPackCardStickers
  // (v6.74 — no hardcoded copy), which also gives each rolled sticker a 5%
  // chance of being a curse.
  packStickerOdds: [[0.01, 3], [0.05, 2], [0.25, 1]],

  /* --------------------------------------------------------------------
     DECK KNOBS (v7.26) — per-deck tunables that live HERE (the one
     hand-editable data file); the deck RULES themselves (start deck,
     stickers, pre-equip…) stay in meta.json via export-data.mjs.
     blubbery.suitCountWeights: BLUBBERY deals by SUIT — every regular
                        deal rolls how many of the four suits it plays
                        (2 / 3 / 4, relative weights; a 1-suit deal is
                        never rolled) at map generation, so the map shows
                        the suits before you route there. Bosses always
                        play the full deck. The pile count derives from
                        the ASSUMED deck (25% per suit in play), never the
                        actual in-play count — a thin suit stays an easier
                        deal on purpose.
  -------------------------------------------------------------------- */
  decks: {
    blubbery: { suitCountWeights: { 2: 1, 3: 1, 4: 1 } },
    // v7.35 SLYREX's lasting rule: every card he takes off the map (a +1
    // pickup, a revealed pack card, a sealed pack's contents) has this
    // chance to arrive as a 2 or an Ace (even odds each), re-ranked for good
    // the moment the node locks it — so the map shows what it hands over.
    // His all-extremes start used to dissolve after one stage of pickups.
    slyrex: { polarPickupChance: 0.5 },
  },

  /* --------------------------------------------------------------------
     MAP CARDS (v7.27 — a DELIBERATE reversal of the v6.73/v6.89 "map cards
     ride bare" rule): every card shown face-up on the map (+1 pickups and
     revealed pack pairs) rolls ONE random eligible sticker at this chance
     when the node locks its card, on its own seeded stream — so the node
     always advertises exactly what it hands over. Never a curse, never an
     identity-changing sticker. Character rules outrank it: Mr. Garden's
     coat dresses every card regardless (skipped here), Rocko takes none.
     A sealed pack's contents roll the same chance as they are granted.
     v7.31 ENDLESS PICKUPS: `endlessPickupMultiplier` — every card node on an
     ENDLESS stage (stage 4+) hands over this many times its normal count
     (a +1 pickup → 2 cards, a +2 pack → 4, a +3 pack → 6), so the deck
     grows faster and keeping up gets harder. Stages 1–3 are untouched. The
     map shows the doubled count (a doubled pickup renders as a pair).
     1 = no change.
  -------------------------------------------------------------------- */
  mapCards: { stickerChance: 0.05, endlessPickupMultiplier: 2 },

  /* --------------------------------------------------------------------
     MYSTERY ("?") NODE EVENTS — arriving at a hidden map node rolls ONE of
     these outcomes (seeded by run seed + node id, so the same node always
     resolves the same way) and applies it on top of the underlying node.
     weights:           relative roll weight per outcome key. Boons:
                        coinBonus / cards / stickerPack / freeRemoval /
                        stickerStrip / joker / store; banes: cursedSticker /
                        coinLoss / ambush. The joker outcome folds to
                        coinBonus at apply time when the tier's jokerCap is
                        already full (deterministic, held-vs-cap).
     coinRangeByStage:  [min,max] coin amount for coinBonus/coinLoss, indexed
                        by stage (0-based; endless stages clamp to the last).
     cardGrantRange:    [min,max] how many cards the cards outcome grants
                        (suit-gated like a map pack: the current stage's suit,
                        all four suits for the alt decks).
     ambush:            the ambush deal — a subset of `cards` cards on `piles`
                        piles, paying `bounty` coins on a clear.
  -------------------------------------------------------------------- */
  mystery: {
    // WHO takes a ? node — the character rolls FIRST (Old Joker's promises,
    // a due marker or a pending drink, still pre-empt everything), THEN the
    // chosen character's own action rolls by the weights below, restricted
    // to that character's pool.
    // v7.21 THE KOWBOY LEFT THE MYSTERY ROLL: he is a MAP FEATURE now — at
    // generation each rolled deal node flips to a Kowboy node at
    // `kowboy.dealChance`. The mystery cast is back to the pre-v7.18 three:
    // the Old Joker headlining (40), the Queen and the Two splitting evenly
    // (30 each).
    characterWeights: { oldJoker: 40, queen: 30, two: 30 },
    weights: {
      coinBonus: 15, cards: 12, stickerPack: 10, freeRemoval: 8,
      stickerStrip: 7, joker: 5, store: 5, cursedSticker: 14,
      coinLoss: 12, ambush: 8,
      // THE CAST'S OWN TRICKS. Banes (Just a Two): stickerTheft strips a
      // random card bare, itemTheft repossesses an equipped Pillar/Base,
      // priceDouble marks the next shop up ×2 until a refresh. Boons (the
      // Beheaded Queen): priceOne flattens the next shop to 1 coin per item
      // until a refresh, freeRefresh comps the next shop's first REFRESH,
      // freeRedeal comps the next deal's first RESHUFFLE.
      stickerTheft: 6, itemTheft: 5, priceDouble: 6,
      priceOne: 6, freeRefresh: 6, freeRedeal: 6,
      // shieldDrain empties a charged Same shield (folds off when empty);
      // shieldCharge fills an empty one (folds off when charged); coinDouble
      // doubles the purse (folds off at 0); giftCard mints a 2–3-sticker
      // card into the tray to swap in.
      shieldDrain: 5, shieldCharge: 5, coinDouble: 4, giftCard: 5,
      // mammaLie: the Two's con — it claims it can take you to Mamma for all
      // your coins or a ★ Joker. It is LYING; it takes and gives nothing.
      // Only rolls to a real offer when a Joker is held (folds to a Toll).
      mammaLie: 4,
      // twoGame: the Two's card game — one red-or-black call against the
      // COLOR of its hidden card (♥♦ red, ♠♣ black; the hidden card is one of
      // the four standard suits, never a ★ Joker). Winning pays NOTHING;
      // losing drains the Same shield. Only rolls when the shield is
      // charged (folds to a Toll), so the stake is always real.
      twoGame: 5,
    },
    // THE KOWBOY (v7.21 — the MAP FEATURE): no longer a mystery character.
    // At MAP GENERATION each rolled deal node flips to a Kowboy node at
    // `dealChance` (never a boss, never the forced opening-row deals; the
    // symbol shows on the map before you route there). His node plays one of
    // his three games, rolled at arrival on its own seeded stream by
    // `games` weights. A Kowboy node is a deal the player doesn't play: no
    // deal payout, no deal-end item triggers — his own payouts are the
    // compensation.
    kowboy: {
      dealChance: 0.25,
      games: {
        // redOrBlack (v7.18): `redOrBlack.piles` piles dealt from the
        // player's CURRENT deck, every call RED or BLACK, played until every
        // pile is dead; the payout is the card count of the LARGEST pile.
        // No Pillars, Bases, Same Shield or Same-Power apply; stickers fire
        // but never convert to curses.
        redOrBlack: 1,
        // standoff (v7.19; v7.22: SAME is a legal call now, banking no
        // shield): `standoff.piles` piles, ALTERNATING turns with the
        // Kowboy (his AI picks the best pile at `aiBestPile` odds and the
        // correct-odds call at `aiCorrectCall` odds, rogue otherwise).
        // Every pile death is attributed; the FIRST SIDE TO KILL
        // `killLimit` PILES LOSES; attrition goes to the side with FEWER
        // kills (ties to the player). The prize for winning: the kill
        // MARGIN in free purges (Z = his kills − yours).
        standoff: 1,
        // callTheSuit (v7.19): Red or Black's exact shape on the SUIT axis —
        // `callTheSuit.piles` piles, every call naming the EXACT SUIT of the
        // next card; pays `payoutMult` × the LARGEST pile's card count.
        callTheSuit: 1,
        // blackjack (v7.25: on the DEAL BOARD, CONTINUOUS — the v7.23 bet
        // and table view are gone): he deals from the player's CURRENT deck
        // (nothing leaves it; the deck reshuffles when it runs dry),
        // +`blackjack.payout` per hand WON, a push deals on, the first LOSS
        // ends the game. Aces and Jokers count 11 soft (1 to dodge a bust),
        // faces 10, he hits under 17.
        blackjack: 1,
        // insideOutside (v7.25: on the DEAL BOARD): the gap's two cards on
        // the outer piles, the draw lands on the middle one. Call INSIDE or
        // OUTSIDE (ties count INSIDE — adjacent ranks leave the two end
        // ranks inside, identical cards one; no gap is unwinnable, no
        // redraw). +`insideOutside.payout` per right call, chain until a
        // miss or the deck runs out.
        insideOutside: 1,
      },
    },
    // [min,max] coin swing per stage — the stakes grow with the climb.
    // coinLoss at 0 coins flips to coinBonus (apply-time fold, deterministic).
    coinRangeByStage: [[3, 6], [6, 11], [10, 17]],
    cardGrantRange: [1, 3],
    ambush: { cards: 15, piles: 4, bounty: 15 },
    // THE KOWBOY's Red or Black (v7.18): the pile count of his game.
    redOrBlack: { piles: 3 },
    // THE STANDOFF (v7.19): his second game's shape — pile count, the kill
    // count that LOSES the game for whichever side reaches it first, and
    // his AI's two odds (best-pile pick / correct-odds call — 1 minus each
    // is how often he goes rogue). v7.22: the flat prizePurges knob
    // retired — the prize is the kill margin (Standoff.prizeMargin).
    standoff: { piles: 9, killLimit: 5, aiBestPile: 0.9, aiCorrectCall: 0.9 },
    // CALL THE SUIT (v7.19): his third game's shape — pile count (one more
    // than Red or Black: an exact-suit call is ~half a colour call's
    // survival) and the payout multiplier on the LARGEST pile's card count.
    callTheSuit: { piles: 4, payoutMult: 2 },
    // BLACKJACK (v7.25): coins per hand won (the continuous game's one knob).
    blackjack: { payout: 1 },
    // INSIDE OR OUTSIDE (v7.23): coins per correct call.
    insideOutside: { payout: 1 },
  },

  /* --------------------------------------------------------------------
     THE OLD JOKER — a recurring character who sometimes intercepts a
     mystery ("?") node instead of the plain outcome rolling. He always
     OFFERS; declining is always free, and is sometimes the right play.

     His SHARE of the ? nodes lives in mystery.characterWeights (the
     character roll happens FIRST — Old Joker vs Queen vs Two — then the
     action within the character rolls by its weight). His roll still runs
     on its OWN seeded substream, so retuning it never disturbs the
     ordinary mystery outcome stream.
     weights        relative odds per offer. ONLY offers that are currently
                    eligible are rolled (no equipped items → no Buyout), so
                    the effective mix shifts with the run's state.
     Every numeric below is a hand-tunable knob; nothing is hardcoded in
     logic.
  -------------------------------------------------------------------- */
  oldJoker: {
    weights: {
      buyout: 12, swap: 10, purge: 8, ride: 7, cut: 12,
      marker: 8, blindSwap: 9, twoDoors: 12, insurance: 10, refund: 8,
      freeShop: 8, purgeReset: 6, thirsty: 10, duplicate: 9,
      // v7.23 — four new offers. EIGHTS is RETIRED into MEET IN THE MIDDLE
      // (Ace+2 → 8 was the middle rule's edge case; its weight folds in).
      // rankToSuit: every card of a rolled rank becomes a rolled suit.
      // rankToRank: every card of rank A becomes rank B (A ≠ B).
      // meetMiddle: two rolled ranks with a gap; both become the middle
      //   (an even gap rolls one of the two middles — shown before you
      //   decide).
      // blessingCurse: rank A takes a random UNCOMMON sticker (the
      //   grantable pool; at-cap cards skip), rank B takes a random curse
      //   (path "blessing" — the severe band is excluded: the curse is a
      //   bundle's stated price, not a column trap; curses stack on an
      //   already-cursed card).
      rankToSuit: 6, rankToRank: 6, meetMiddle: 7, blessingCurse: 7,
      // A ★ Joker for EVERY equipped Pillar — only offered when at least one
      // Pillar is up and the tier's joker cap has room.
      jokerForPillars: 7,
      // STRIP (v7.19): he takes EVERY sticker off every card in your deck —
      // curses included — and pays `perSticker` coins for each one removed.
      // Only rolls while the deck actually carries a sticker.
      stripStickers: 8,
    },
    // BUYOUT: he names TWO of your equipped items and prices EACH with its
    // own independent roll (v6.80): premiumChance of a premium offer
    // (highMinMult..highMaxMult × the item's price), else a lowball
    // (lowMin..lowMaxMult × price). So mixed 50%, both lowball 25%, both
    // premium 25% at the default 0.5.
    buyout: { lowMin: 1, lowMaxMult: 1, highMinMult: 2, highMaxMult: 3, premiumChance: 0.5 },
    // PURGE: remove `removeCount` cards you choose, at the cost of a curse
    // landing on `leechCount` others. WHICH curse each card gets comes from
    // the shared weighted curse roll (curseWeight, path "purge").
    purge: { removeCount: 3, leechCount: 3 },
    // CUT: free when HE picks the card, `chooseCost` coins to pick it yourself.
    cut: { chooseCost: 4 },
    // RIDE: he drives you to the next shop this stage. `cost` coins for the
    // lift — the stops it skips are the real price, this is the fare.
    ride: { cost: 5 },
    // MARKER: a loan. `min`..`max` coins now; when he later collects he takes
    // `repayMult` × what he gave (floored at your purse — never below zero).
    // `collectChance` is the per-mystery odds he is waiting to collect. The
    // player is never told those odds.
    marker: { min: 12, max: 20, repayMult: 1.5, collectChance: 0.2 },
    // BLIND SWAP: one of your COMMON items for something better, unseen.
    blindSwap: { fromTier: "common", toTiers: ["uncommon", "rare"] },
    // TWO DOORS: one door is drawn from `good`, the other from `bad`; which
    // door hides which is seeded per node.
    twoDoors: {
      good: ["coinBonus", "cards", "stickerPack", "freeRemoval"],
      bad: ["coinLoss", "cursedSticker", "ambush"],
    },
    // INSURANCE: only offered with the Same Charge EMPTY.
    insurance: { cost: 2 },
    // REFUND: he points at ONE of your equipped items (rolled — v6.62: no
    // longer a choice of two) and pays `minMult`–`maxMult` × the item's OWN
    // price for it. Sell it to him, or walk.
    // (v6.50: the dead per-tier fields here were removed - they implied a
    // sell-value formula the code never used.)
    refund: { count: 1, minMult: 2, maxMult: 3 },
    // FREE SHOP: he NAMES one equipped item; hand it over and the next store
    // visit is on him. `freeKinds` is what the comp actually covers — the
    // Purge slot is deliberately excluded (a free repeatable card-delete would
    // let one visit strip the whole deck). The comp dies on the first REFRESH:
    // that shelf is his gift, the next one you pay for.
    freeShop: { freeKinds: ["sticker", "pillar", "base", "samepower", "pack", "card"] },
    // PURGE HALVING: he halves the Purge slot's CURRENT price on the spot —
    // but the ladder's step grows by `stepIncrease` for the rest of the climb
    // (2 → 3 → 4 …), so taking this repeatedly costs more each time. Only
    // offered once the ladder has actually climbed. `cost` is his fee.
    purgeReset: { cost: 0, stepIncrease: 1 },
    // THIRSTY: he asks for drink money, any amount, your call. Pay him and he
    // returns at the NEXT mystery node with items worth `rewardMult` × what
    // you gave. Stiff him and he returns for an ambush instead — `ambushCards`
    // over `ambushPiles` piles, paying `ambushBounty` if you clear it.
    // `returnChance`: once the drink is bought (or refused) he does NOT
    // promise the very next "?" — every mystery node rolls this chance until
    // the one where he turns up to settle it.
    // `charity`: what he hands a player whose purse is EMPTY when he asks
    // (v6.81) — shared hard luck, no return visit, no ambush. Only a refusal
    // from a purse that HAD coins arms the comeback.
    thirsty: { rewardMult: 2, ambushCards: 18, ambushPiles: 4, ambushBounty: 1, returnChance: 0.25, charity: 3 },
    // DUPLICATE: copy any non-Joker card in your deck, stickers and all, then
    // choose which card the copy REPLACES. The copy carries a curse from the
    // shared curse roll (path "duplicate" — its curseExclude set).
    duplicate: {},
    // JOKER FOR PILLARS: every equipped Pillar leaves, a ★ Joker joins the
    // deck. No knobs — the trade IS the knob — but the block stays so the
    // fail-loud "every offer has its block" rule holds.
    jokerForPillars: {},
    // STRIP STICKERS (v7.19): EVERY sticker on every deck card goes into his
    // coat — cursed ones too (a cleanse is part of the offer), and he pays
    // `perSticker` for each, curses included. Eligible only when the deck
    // carries at least one sticker.
    stripStickers: { perSticker: 3 },
  },

  /* --------------------------------------------------------------------
     ECONOMY — the flat deal payout (ECON2, v6.86). Coins paid on a cleared
     deal read straight off this ladder:
       dealPayouts[rating - 1]   (4 / 5 / 6 coins)
     rating = the deal's 1..3 stage-relative difficulty
              (RunMap.difficultyScore of the node's targetD). A BOSS deal
              pays the flat bossPayout (7) instead, whatever its rating.
     Ambush deals still pay NO flat base (their bounty is the reward).
     ENDLESS: ratings are computed against each endless phase's own lifted
     band, so endless deals keep paying these same flat rates forever — the
     old v6.78 stageCap freeze is subsumed (there is no stage term left to
     freeze; phase-3 rates ARE the rates).
     Item-driven bonuses (Payout stickers, pillar payouts, the in-run event
     tally) pay ON TOP, unchanged — the flat base is the guaranteed income;
     items are how you get rich.
  -------------------------------------------------------------------- */
  economy: {
    dealPayouts: [4, 5, 6],  // coins by difficulty rating 1 / 2 / 3
    bossPayout: 7,           // any cleared boss deal, flat
    // v7.33: both ladders × this by STAGE (1 / 2 / 3; endless reads the last
    // entry), rounded half up — income rises with the climb's danger.
    // Stage 2 pays 6/8/9 (boss 11), stage 3 pays 8/10/12 (boss 14).
    stageMultipliers: [1, 1.5, 2],
  },

  /* --------------------------------------------------------------------
     REVIEW (v7.33) — the knobs the v7.32 design review added, and the CUTS
     it proposed. Each `cuts` key is a debug-panel switch (Tuning /
     DesignFlag): ON removes the listed "class:id" items from every
     acquisition pool (shelf, packs, grants, Rocko's pre-equip, the Old
     Joker's pools) exactly like `inactive` — old saves keep firing them.
  -------------------------------------------------------------------- */
  review: {
    // The fewest piles an opening-row deal seats until the first climb win.
    openingFloorPiles: 5,
    // How far under the board's best chance a call may sit and still count
    // as "with the odds" (5 points: feeding a slightly worse pile to build
    // score is a decision, not a mistake).
    withOddsTolerance: 0.05,
    cuts: {
      cutBallast: ["base:evenOut"],
      cutDemolish: ["base:demolish"],
      cutAnchor: ["sticker:anchor"],
      // Change to ♥ stays: the one suit changer left on the shelf.
      cutSuitChangers: ["sticker:changeSuitSpade", "sticker:changeSuitDiamond",
                        "sticker:changeSuitClub", "sticker:changeSuitRandom"],
    },
  },

  /* --------------------------------------------------------------------
     PACKS — buying reveals `size` random items; the player keeps `keep`.
     Card-pack picks go to the pending pack tray (pre-run deck swap);
     sticker-pack picks go straight to the sticker inventory.
  -------------------------------------------------------------------- */
  packs: [
    { id: "cardPack", unlock: { type: "milestone", stat: "dealsWonRegular", count: 15 }, label: "Large Card Pack", icon: "🎴", kind: "card", tier: "uncommon",
      size: 5, keep: 2, price: 4,
      description: "Reveal 5 random cards — keep 2 to swap into your deck" },
    { id: "smallCardPack", label: "Small Card Pack", icon: "🎴", kind: "card", tier: "common",
      size: 3, keep: 1, price: 2,
      description: "Reveal 3 random cards — keep 1 to swap into your deck" },
    { id: "stickerPack", label: "Small Sticker Pack", icon: "📦", kind: "sticker", tier: "common",
      size: 3, keep: 1, price: 3,
      description: "Reveal 3 random stickers — keep 1" },
    { id: "largeStickerPack", unlock: { type: "behavior", stat: "stickersApplied", count: 50 }, label: "Large Sticker Pack", icon: "📦", kind: "sticker", tier: "common",
      size: 5, keep: 2, price: 6,
      description: "Reveal 5 random stickers — keep 2" }
  ],
};
