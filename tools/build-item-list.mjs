#!/usr/bin/env node
/* ===========================================================================
   BUILD ITEM-LIST.HTML — the human-readable reference for every item in the
   game, generated FROM the item data so it can never drift.

       node tools/build-item-list.mjs        # writes item-list.html

   SOURCE OF TRUTH: `items.js` at the repo root — the hand-editable home for
   every item (AGENTS.md Convention 1). It is read directly (evaluated in a
   throwaway VM context), NOT via the exported ios/Resources/items.json, so
   the report is current the moment items.js is saved, with no `make data`
   step in between. The build version is lifted from BuildStamp in
   ios/UI/MenuScreens.swift so the title always names the build it describes.

   OUTPUT: a single self-contained HTML file — every byte of data is inlined
   at generation time, so it opens straight off the filesystem (file://)
   with no server and no fetch.

   IT ALSO LINTS. Four checks, rendered as tags on the offending row and
   collected in a summary box at the top:
     EMPTY     — missing/blank/placeholder help text.
     UNWIRED   — the text carries a {rank}/{suit}/{color} token but the item
                 has no substitution path, so players read generic filler.
                 The paths mirror CampaignState.itemDescription exactly (see
                 SUBSTITUTION below); a mismatch here means one of the two
                 drifted.
     "ROLLED"  — the retired v6.78 wording ("rolled rank/suit"). Player copy
                 names the actual value now; this should stay at zero.
     TEMPLATE  — informational, not an error: a token WITH a wired path,
                 substituted live before the player sees it.
   =========================================================================== */

import fs from "node:fs";
import path from "node:path";
import url from "node:url";
import vm from "node:vm";

const ROOT = path.resolve(path.dirname(url.fileURLToPath(import.meta.url)), "..");
const OUT = path.join(ROOT, "item-list.html");

// ── Load the data ──────────────────────────────────────────────────────────
const itemsSrc = fs.readFileSync(path.join(ROOT, "items.js"), "utf8");
// A `const` declaration is not a property of the VM context, so evaluate the
// file and then the bare identifier — the completion value IS the registry.
const ITEMS = vm.runInNewContext(itemsSrc + "\nNINELIVES_ITEMS");

// ── KEYWORDS (v7.16): the item-text vocabulary (items.js `keywords`) ───────
// Descriptions carry `[[id]]` / `[[id|display]]` markup; the page renders a
// keyword bold + gold with its definition as the hover title, the workbook
// gets the plain display text, and an id missing from the vocabulary is a
// lint error (the app's registry fails loud on the same thing).
const KEYWORDS = new Map((ITEMS.keywords ?? []).map((k) => [k.id, k]));
const KW_RE = /\[\[([A-Za-z0-9_]+)(?:\|([^\]]*))?\]\]/g;
const plainDesc = (s) => String(s ?? "").replace(KW_RE, (_, id, display) => display ?? KEYWORDS.get(id)?.term ?? id);
const unknownKeywords = (s) => [...String(s ?? "").matchAll(KW_RE)].map((m) => m[1]).filter((id) => !KEYWORDS.has(id));
function renderDesc(s) {
  // Escape first, then swap the (escape-safe) markup for the styled term.
  return esc(s).replace(KW_RE, (_, id, display) => {
    const k = KEYWORDS.get(id);
    const shown = esc(display ?? k?.term ?? id);
    return k ? `<b class="kw" title="${esc(k.definition)}">${shown}</b>` : `<b class="kw missing">${shown}</b>`;
  }).replace(/\n/g, "<br>");
}
// The vocabulary itself, as its own section (the terms every row's bold
// gold words point at).
function keywordsSection() {
  return `<h2 id="keywords">Keywords <span class="note">(${KEYWORDS.size})</span></h2>`
    + `<p class="note">The item-text vocabulary (items.js <code>keywords</code>). In the app a keyword renders bold + gold and a tap shows its definition; here, hover one in any description.</p>`
    + `<table class="kwtable"><tr><th>Term</th><th>id</th><th>Definition</th></tr>`
    + [...KEYWORDS.values()].map((k) => `<tr><td>${esc(k.term)}</td><td><span class="id">${esc(k.id)}</span></td><td>${esc(k.definition)}</td></tr>`).join("")
    + `</table>`;
}

// The build stamp, straight from the app's one version source.
const stampSrc = fs.readFileSync(path.join(ROOT, "ios/UI/MenuScreens.swift"), "utf8");
const VERSION = (stampSrc.match(/static let version = "([^"]+)"/) || [, "unknown"])[1];

// Is the game's exported copy in step with items.js? Purely informational —
// the report reads items.js either way, but a stale export means the running
// app does not yet show what is documented here.
let exportNote = "";
try {
  const jsMtime = fs.statSync(path.join(ROOT, "items.js")).mtimeMs;
  const jsonMtime = fs.statSync(path.join(ROOT, "ios/Resources/items.json")).mtimeMs;
  if (jsMtime > jsonMtime + 1000) {
    exportNote = "items.js is NEWER than ios/Resources/items.json — run <code>cd ios &amp;&amp; make data</code> "
      + "so the app ships what this page documents.";
  }
} catch { /* the export is optional for this report */ }

// ── SUBSTITUTION: which template tokens each item can actually fill ────────
// Mirrors CampaignState.itemDescription (iOS). Keep the two in step: if a new
// live-substituted effect appears there, add it here or this page will call
// it UNWIRED.
const RANK_LIVE_EFFECTS = new Set(["transmute", "chorus",
  "heartZeroRanksCoin", "mostHeldRankBury", "mostHeldRankTell"]);   // composition-driven, per display (Rank Focus bench: v6.98; v7.15: Solo Shield carries no template)
const RANK_VARIANT_EFFECTS = new Set(["rankBury", "rankCoin"]);   // climb-locked pillarRankVariants
const SUIT_VARIANT_IDS = new Set(["linkBury"]);                   // samePowerVariant (suit)

function wiredTokens(item) {
  const wired = new Set();
  if (item.shopRoll === "rank" || item.shopRoll2 === "rank") wired.add("rank");
  if (item.shopRoll === "suit" || item.shopRoll2 === "suit") wired.add("suit");
  if (RANK_LIVE_EFFECTS.has(item.effect)) wired.add("rank");
  if (RANK_VARIANT_EFFECTS.has(item.effect)) wired.add("rank");
  if (SUIT_VARIANT_IDS.has(item.id)) { wired.add("suit"); wired.add("color"); }
  return wired;
}

function lint(item) {
  const flags = [];
  const desc = String(item.description ?? "").trim();
  if (!classify(item).ok)
    flags.push({ tag: "UNCLASSIFIED", kind: "err",
                 why: `effect "${item.behavior || item.effect || item.kind}" is not in the outcome taxonomy` });
  if (!desc) flags.push({ tag: "EMPTY", kind: "err", why: "no help text" });
  else if (/\b(TODO|TBD|placeholder|lorem|xxx)\b/i.test(desc))
    flags.push({ tag: "EMPTY", kind: "err", why: "placeholder help text" });
  if (/\broll(ed|s|ing)?\b/i.test(desc))
    flags.push({ tag: '"ROLLED"', kind: "err", why: "retired v6.78 wording — name the real value" });
  const badKw = unknownKeywords(desc);
  if (badKw.length)
    flags.push({ tag: "KEYWORD", kind: "err", why: `[[${badKw.join("]], [[")}]] is not in items.js keywords` });
  const tokens = [...desc.matchAll(/\{(rank|suit|color)\}/g)].map((m) => m[1]);
  if (tokens.length) {
    const wired = wiredTokens(item);
    const unwired = [...new Set(tokens)].filter((t) => !wired.has(t));
    if (unwired.length)
      flags.push({ tag: "UNWIRED", kind: "err", why: `{${unwired.join("}, {")}} has no substitution path` });
    const ok = [...new Set(tokens)].filter((t) => wired.has(t));
    if (ok.length)
      flags.push({ tag: "TEMPLATE", kind: "info", why: `{${ok.join("}, {")}} substituted live` });
  }
  return flags;
}

/* ── OUTCOME TAXONOMY ───────────────────────────────────────────────────────
   WHAT THE ITEM ACTUALLY DOES FOR YOU, keyed on the stable `behavior`/`effect`
   id (never on the label or the prose). This is the one place the grouping
   lives — the HTML page and the Excel workbook both read it, so they cannot
   disagree. Many items pay in two currencies; `primary` is the headline
   payoff you buy it for and `also` lists the rest.

   An effect missing from this table is flagged UNCLASSIFIED on the page and
   in the workbook, so a newly added item can never silently land in no group.
   ------------------------------------------------------------------------ */
const OUTCOMES = {
  // Card Change — rewrites a card's rank or suit.
  rank: ["Card Change", [], "rank ±"], randomFixedValue: ["Card Change", [], "rank, random"],
  changeSuitTo: ["Card Change", [], "suit, chosen"], changeSuitRandom: ["Card Change", [], "suit, random"],
  wildSuit: ["Card Change", [], "counts as every suit"],
  setValue: ["Card Change", [], "column tops → one rank"], setSuit: ["Card Change", [], "column tops → one suit"],
  chorus: ["Card Change", [], "column tops → deck's commonest rank"],
  transmute: ["Card Change", ["Deck Shaping"], "whole rank → one suit, at purchase"],
  rankFlood: ["Card Change", [], "this column's tops → the called rank"],

  // Safety & Saves — makes a landing survivable, or brings a pile back.
  tieSafe: ["Safety & Saves", [], "rank-matched tie save; curse on kill"], suitImmunity: ["Safety & Saves", [], "carrier safe on a matched bet; curse on kill"],
  columnTieSafe: ["Safety & Saves", [], "any tie, in column"],
  sameTolerance: ["Safety & Saves", ["Same Shield & Power"], "relaxes what survives a Same"],
  rankShield: ["Safety & Saves", [], "a rank held exactly once"],
  suitScarceBury: ["Bury", [], "deck's scarcest suit"],
  royalTellNoTwos: ["Tell", [], "royals, if no 2s in deck"],
  suitMajoritySafe: ["Safety & Saves", [], "missing suit → same-color partner safe"],
  wildAces: ["Safety & Saves", [], "aces high or low"],
  secondWind: ["Safety & Saves", [], "chance to save a dying pile"],
  revive: ["Safety & Saves", [], "revive a dead pile"], reviveBase: ["Safety & Saves", [], "revive a dead pile"],
  linkRevive: ["Safety & Saves", [], "revive on a Same"],

  // Bury — shrinks the remaining deck mid-deal.
  quickBury: ["Bury", [], "on landing; curse on kill"], snowball: ["Bury", [], "per-card growth; curse on kill"],
  networkBury: ["Bury", [], "under every suit-matching top (v7.19)"],
  curseBury: ["Bury", ["Curse Payoff"], "one under each cursed-topped pile in the column (v7.23)"],
  // v7.22 / v7.23 — the reveal family, the ward, the commons pair.
  revealer: ["Peek", [], "reveal 3 on landing: one truly next, two decoys; curse on kill"],
  diamondReveal: ["Peek", [], "reveal 3 on a ♦ landing"],
  revealThree: ["Peek", [], "reveal 3 on demand (the Revealer's read, on a Base)"],
  curseCountPeek: ["Peek", ["Curse Payoff"], "X next cards, X = the column's cursed tops"],
  stickerWard: ["Curse Removal", [], "prevention: the card's other stickers never convert; curse on kill"],
  diamondDoubleSize: ["Pile Size & Score", [], "a ♦ landing counts 2 toward pile size"],
  becomeCommonRank: ["Card Change", [], "deal-local: takes the full deck's most-held rank each deal"],
  becomeCommonSuit: ["Card Change", [], "deal-local: takes the full deck's commonest suit each deal"],
  samePowerMagnet: ["Same Shield & Power", ["Store Economy"], "a Same-Power always on the shelf; every deal opens with the shield charged"],
  massRevive: ["Safety & Saves", [], "one roll revives every dead pile; +5% per ♦-topped alive pile"],
  topCardDuplicate: ["Card Change", [], "copy one top onto another (stickers ride); the replaced top returns to the deck"],
  rankBury: ["Bury", [], "on the locked rank"],
  clubSnob: ["Bury", [], "on ♣ contact"], clubRoots: ["Bury", [], "per rank-matching top"],
  clubTribute: ["Bury", [], "sticker-free ♣"], streakTribute: ["Bury", [], "streak-gated"],
  denseBury: ["Bury", [], "2+ stickers, any suit"], clubZeroRanksBury: ["Bury", ["Deck Shaping"], "per empty rank"],
  heartZeroRanksCoin: ["Coin Gain", ["Deck Shaping"], "per empty rank, most-held landing"],
  diamondZeroRanksSize: ["Pile Size & Score", ["Deck Shaping"], "per empty rank, ♦ landing"],
  absentSuitClubBury: ["Bury", ["Deck Shaping"], "if a suit is absent"],
  pauperClubBury: ["Bury", ["Pauper"], "while broke"], clubThin: ["Bury", [], "scales with deck left"],
  suitDig: ["Bury", [], "under each ♣ top"], linkBury: ["Bury", [], "under every pile (experiment)"],
  stickerHarvest: ["Bury", ["Sticker Removal"], "peels stickers to bury"],
  curseBuryPeek: ["Bury", ["Peek", "Curse Payoff"], "on a cursed landing"],
  // v6.98 — the Rank Focus bench + the new Pauper's Diamond.
  mostHeldRankBury: ["Bury", ["Deck Shaping"], "most-held rank, per empty rank"],
  mostHeldRankTell: ["Tell", ["Deck Shaping"], "most-held rank"],
  rankGapBury: ["Bury", ["Deck Shaping"], "neighbour rank at zero"],
  missingRankDig: ["Bury", ["Deck Shaping"], "per pile, its top's missing-neighbour ranks"],
  pauperDiamondEqualize: ["Pile Size & Score", ["Pauper", "Deck Removal"], "♦ while broke; flat broke may purge"],

  // Peek — see the next card.
  revealNext: ["Peek", [], "on landing"], twinSpark: ["Peek", [], "on landing; curse on kill"],
  pillarScout: ["Peek", [], "needs a pillar-free column"], baseScout: ["Peek", [], "needs a base-free column"],
  suitSnob: ["Peek", [], "on ♠ contact"], queensEye: ["Peek", [], "on a royal ♠"],
  static: ["Peek", [], "50% on a ♠"], lastRites: ["Peek", [], "on a pile death"],
  eightTell: ["Tell", [], "on an 8"], spadePeek: ["Peek", [], "needs an all-♠ column"],
  lonePeek: ["Peek", [], "peek the next card"],
  emptyPurse: ["Peek", [], "spends the whole purse"],
  kamikaze: ["Peek", ["Pile Destruction"], "kills a ♠ pile first"],
  demolish: ["Peek", ["Loadout"], "destroys this column's pillar"],
  samePeek: ["Peek", [], "on a Same"],

  // Tell — a higher/lower/same marker.
  tell: ["Tell", [], "this pile, next draw; curse on kill"], spadeWhispers: ["Tell", [], "scales with ♠ tops"],
  pauperSpadeTell: ["Tell", ["Pauper"], "while broke"], clubTell: ["Tell", [], "each ♣ top in column"],
  sameTell: ["Tell", [], "board-wide same-rank mark"], linkTell: ["Tell", [], "every alive pile, next draw"],

  // Coin Gain.
  extraCoin: ["Coin Gain", [], "deal-end payout"], streakCoin: ["Coin Gain", [], "streak-grown"], gainCoin: ["Coin Gain", [], "flat +1; curse on kill"], snowballCoins: ["Coin Gain", [], "per-card growth; curse on kill"],
  networkCoins: ["Coin Gain", [], "per suit-matching top (v7.19)"],
  deathBounty: ["Coin Gain", [], "on a kill"], collector: ["Coin Gain", [], "per other sticker"],
  compound: ["Coin Gain", [], "streak-grown"], looseChange: ["Coin Gain", [], "random"],
  deepPockets: ["Coin Gain", [], "per deck card left"], heartSnob: ["Coin Gain", [], "on ♥ contact"],
  heartChoir: ["Coin Gain", [], "per ♥ top"], suitBounty: ["Coin Gain", [], "per suit landing"],
  allSuitTop: ["Coin Gain", [], "if all column tops match"], heartPiles: ["Coin Gain", [], "per ♥ top at end"],
  highestHeart: ["Coin Gain", [], "highest ♥ top"], excavator: ["Coin Gain", [], "per buried card"],
  prime: ["Coin Gain", [], "on prime ranks"], rankCoin: ["Coin Gain", [], "on the locked rank"],
  gambler: ["Coin Gain", [], "coin flip"], insurance: ["Coin Gain", [], "if one pile survives"],
  columnAllAlive: ["Coin Gain", [], "if all survive"], columnNoneAlive: ["Coin Gain", [], "if none survive"],
  greedy: ["Coin Gain", ["Loadout"], "only pillar equipped"], tax: ["Coin Gain", [], "per ♥ in the column's piles, buried included"],
  heartDemolish: ["Coin Gain", ["Pile Destruction"], "kills ♥ piles for coins"],
  linkCoins: ["Coin Gain", [], "per alive pile"],
  pauperHeartTell: ["Tell", ["Pauper", "Peek"], "♥ while broke tells; flat broke peeks"],
  devilsDeal: ["Coin Gain", ["Curse Payoff"], "doubles bonus, adds a curse"],

  // Pile Size & Score.
  heavy: ["Pile Size & Score", [], "conditional: +size to matching piles"], anchor: ["Pile Size & Score", [], "score shelter"],
  heavyDiamond: ["Pile Size & Score", [], "♦ count more"], diamondAnchor: ["Pile Size & Score", [], "♦ tops excluded"],
  streakSize: ["Pile Size & Score", [], "streak-grown"], columnPiles: ["Pile Size & Score", [], "an extra pile"],
  diamondDupeSize: ["Pile Size & Score", [], "per rank duplicate"],
  sizeOneDiamonds: ["Pile Size & Score", [], "while a pile is size 1"],
  pauperDiamondSize: ["Pile Size & Score", ["Pauper"], "while broke"],
  linkHeavy: ["Pile Size & Score", [], "board-wide + hub"], diamondBoost: ["Pile Size & Score", [], "♦ piles in column"],
  evenOut: ["Pile Size & Score", [], "equalises the whole board"],
  bonusResetPeek: ["Bury", ["Peek", "Coin Loss"], "1 per 3 bonus coins, then peek; the bonus resets"],
  diamondDistribution: ["Pile Size & Score", [], "equalises on a ♦"],
  donate: ["Pile Size & Score", [], "equalises the board; curse on kill"],
  startPileSizeEight: ["Pile Size & Score", ["Deck Shaping"], "column opens at size 8"],

  // Shuffle.
  shuffle: ["Shuffle", [], "this pile, optional"], diamondSnob: ["Shuffle", [], "offered on landing; curse on kill"],
  diamondRipple: ["Shuffle", [], "every ♦-topped pile"], shuffler: ["Shuffle", [], "column, on a ♦"],
  shuffleColumn: ["Shuffle", [], "this column"], linkShuffle: ["Shuffle", [], "every alive pile"],

  // Same Shield & Power.
  rechargeSameShield: ["Same Shield & Power", [], "on landing; curse on kill"],
  activateSamePower: ["Same Shield & Power", [], "on landing; curse on kill"],

  // Sticker Grant.
  flypaper: ["Sticker Grant", [], "chance, on landing"], randomSticker: ["Sticker Grant", [], "one column top"],
  linkSticker: ["Sticker Grant", [], "every top on the board (experiment)"],

  // Deck Removal (permanent) + curse cleanup.
  purgeRank: ["Deck Removal", ["Deck Shaping"], "a whole rank, at purchase"],
  sacrifice: ["Deck Removal", ["Pile Destruction"], "the chosen top card"],
  linkPurge: ["Deck Removal", [], "the card beneath the landed card, on every Same"],
  cleanseColumn: ["Curse Removal", [], "strips curses in column"],
  stickerCurseWard: ["Curse Removal", [], "prevention: no conversions in column"],
  finalPilePurge: ["Deck Removal", ["Deck Shaping"], "the column's last death purges the killer"],
  sameCleanseAll: ["Curse Removal", ["Same Shield & Power"], "board-wide, every correct Same"],

  // Store Economy — shop-side value, nothing in-deal.
  purgeStepDiscount: ["Store Economy", ["Coin Gain"], "Purge ladder climbs slower; deal-end +purges bought this climb"],
  purgeHalve: ["Store Economy", ["Coin Gain"], "one-time Purge halving on purchase; deal-end +current Purge price"],
  purgeDiscount: ["Store Economy", [], "cuts the Purge price"],
  freebie: ["Store Economy", ["Coin Gain"], "one free shelf item; +1 per stickered landing"],
  rareHunter: ["Store Economy", ["Coin Gain"], "rares twice as often; deal-end +1 per sticker bought this climb"],
  firstFree: ["Store Economy", ["Coin Gain"], "first restock + reshuffle free; +coins at deal end"],

  // Loadout & Meta.
  ditto: ["Loadout & Meta", [], "mirrors the centre pillar"],
  refreshBases: ["Loadout & Meta", [], "recharges the other bases"],
  twoWard: ["Loadout & Meta", ["Curse Removal"], "wards a Two; cleanses cursed landings"],
  queenFinder: ["Loadout & Meta", ["Coin Gain"], "finds the Queen; Queens pay on landing"],
  mysterySight: ["Loadout & Meta", ["Coin Gain"], "every ? node shows its character; deal-end +1 per Just a Two resolved"],

  // Deal Control.
  lastResort: ["Deal Control", ["Bury"], "buries the deck, wins the deal"],
  ambushWin: ["Deal Control", [], "clears an ambush instantly"],

  // ── Curses (inflicted, never chosen) ────────────────────────────────────
  tributeCoin: ["Curse · Coin Loss", [], "takes coins"], spoiler: ["Curse · Coin Loss", [], "wipes bonus coins"],
  shrink: ["Curse · Size Penalty", [], "counts less"], flatline: ["Curse · Size Penalty", [], "pile size 1"],
  mute: ["Curse · Denial", [], "no Same here"], magnet: ["Curse · Denial", [], "forces your next guess"],
  blockHigher: ["Curse · Denial", [], "no Higher here"], blockLower: ["Curse · Denial", [], "no Lower here"],
  jammer: ["Curse · Denial", [], "disables the pillar"], drainBase: ["Curse · Denial", [], "drains the base"],
  drainShield: ["Curse · Denial", ["Same Shield & Power"], "empties the Same shield"],
  peeler: ["Curse · Sticker Removal", [], "strips stickers on contact"],
  trapdoor: ["Curse · Deck Return", [], "bottom card back to the deck"],
  malfunction: ["Curse · Destruction", ["Pile Destruction"], "chance to kill the pile anyway"],
  saboteur: ["Curse · Destruction", ["Loadout"], "chance to destroy the column's item"],
  // v7.32 top-state curses (after each guess, from a pile's top)
  reaper: ["Curse · Destruction", ["Pile Destruction"], "chance a random pile dies after each guess"],
  peelRandom: ["Curse · Sticker Removal", [], "steals a non-curse sticker from a random top after each guess"],

  // Packs.
  card: ["Pack", [], "playing cards"], sticker: ["Pack", [], "stickers"],
};

function classify(item) {
  const key = item.behavior || item.effect || item.kind || "";
  const hit = OUTCOMES[key];
  if (!hit) return { primary: "UNCLASSIFIED", also: [], detail: "", key, ok: false };
  return { primary: hit[0], also: hit[1], detail: hit[2], key, ok: true };
}

// ── Classes, in the order the page presents them ──────────────────────────
const CLASSES = [
  { key: "sticker", title: "Stickers", note: "Card-bound imprints. A sticker rides one card for the rest of the climb — WHICH card is the decision. The v6.85 conditionals are checked at the carrier's landing and convert into a curse on a missed bet.", items: ITEMS.stickers.filter((s) => !s.cursed && !s.inactive) },
  { key: "pillar", title: "Pillars", note: "Column modifiers bound to the top of a board column — passive, all deal, every pile in that column.", items: ITEMS.pillars.filter((p) => !p.inactive) },
  { key: "base", title: "Bases", note: "Column artifacts bound to the bottom. Active: they charge each deal and fire once when tapped.", items: ITEMS.bases.filter((b) => !b.inactive) },
  { key: "samepower", title: "Same-Powers", note: "Exactly one is equipped; a correct Same triggers it.", items: ITEMS.samePowers.filter((s) => !s.inactive) },
  { key: "curse", title: "Cursed Stickers", note: "Never sold and never chosen — inflicted by the mystery node, the Old Joker's bargains and the bad door. Price 0.", items: ITEMS.stickers.filter((s) => s.cursed) },
  { key: "pack", title: "Packs", note: "Buy to reveal N random items and keep some.", items: ITEMS.packs.filter((p) => !p.inactive) },
  { key: "retired", title: "Retired", note: "Out of EVERY acquisition pool (`inactive: true`) but still registered — an old save's copy keeps resolving and firing, and the Collection shows it greyed.", items: [...ITEMS.stickers, ...ITEMS.pillars, ...ITEMS.bases, ...ITEMS.samePowers, ...ITEMS.packs].filter((i) => i.inactive) },
];

// ── Helpers ────────────────────────────────────────────────────────────────
const esc = (s) => String(s ?? "").replace(/[&<>"]/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" }[c]));
const RARITY_ORDER = { common: 0, uncommon: 1, rare: 2 };

function unlockCell(item) {
  const u = item.unlock;
  if (!u) return '<span class="start">starting</span>';
  return `<span class="gate">${esc(u.type)}</span> <code>${esc(u.stat)}</code> ≥ ${esc(u.count)}`;
}

function priceCell(item) {
  if (item.kind === "card" || item.kind === "sticker") {
    // packs carry size/keep alongside price
    if (item.size != null) return `${esc(item.price)} <span class="dim">(${esc(item.size)}→keep ${esc(item.keep)})</span>`;
  }
  return item.price === 0 ? '<span class="dim">—</span>' : esc(item.price);
}

function suitChip(item) {
  if (!Array.isArray(item.suits) || !item.suits.length) return "";
  return ` <span class="suits" title="may only be applied to these suits">${esc(item.suits.join(""))}</span>`;
}

// ── Build ──────────────────────────────────────────────────────────────────
const allFlagged = [];
let body = "";

// Summary — the shape of the pool at a glance.
let summary = `<table class="summary"><tr><th>Class</th><th class="num">Total</th>`
  + `<th class="num">common</th><th class="num">uncommon</th><th class="num">rare</th>`
  + `<th class="num">starting</th><th class="num">gated</th></tr>`;
let grand = 0;
for (const cls of CLASSES) {
  const n = cls.items.length;
  if (cls.key !== "retired") grand += n;
  const by = (t) => cls.items.filter((i) => i.tier === t).length;
  const starting = cls.items.filter((i) => !i.unlock).length;
  summary += `<tr><td><a href="#${cls.key}">${esc(cls.title)}</a></td><td class="num">${n}</td>`
    + `<td class="num">${by("common")}</td><td class="num">${by("uncommon")}</td><td class="num">${by("rare")}</td>`
    + `<td class="num">${starting}</td><td class="num">${n - starting}</td></tr>`;
}
summary += `<tr class="total"><td>All ACTIVE items</td><td class="num">${grand}</td>`
  + `<td class="num" colspan="4"></td><td class="num"></td></tr></table>`;

// THE OUTCOME MATRIX — what the pool pays in, and from which class.
const activeClasses = CLASSES.filter((c) => c.key !== "retired");
const outcomeNames = [...new Set(activeClasses.flatMap((c) => c.items.map((i) => classify(i).primary)))]
  .sort((a, b) => (a.startsWith("Curse") - b.startsWith("Curse")) || a.localeCompare(b));
let matrix = `<h2 id="outcomes">Outcomes <span class="note">(${outcomeNames.length} groups)</span></h2>`
  + `<p class="note">What the item actually pays you in, keyed on its stable effect id — the same grouping the
     Excel workbook uses. An item can pay in more than one currency; the matrix counts its PRIMARY outcome, and
     each row's Outcome cell lists the secondary ones after a "+".</p>`
  + `<table class="summary"><tr><th>Outcome</th>`
  + activeClasses.map((c) => `<th class="num">${esc(c.title)}</th>`).join("")
  + `<th class="num">Total</th></tr>`;
for (const name of outcomeNames) {
  const cells = activeClasses.map((c) => c.items.filter((i) => classify(i).primary === name).length);
  matrix += `<tr><td>${esc(name)}</td>`
    + cells.map((n) => `<td class="num">${n || '<span class="dim">·</span>'}</td>`).join("")
    + `<td class="num"><b>${cells.reduce((a, b) => a + b, 0)}</b></td></tr>`;
}
matrix += `</table>`;

for (const cls of CLASSES) {
  const rows = [...cls.items].sort((a, b) => {
    const r = (RARITY_ORDER[a.tier] ?? 9) - (RARITY_ORDER[b.tier] ?? 9);
    if (r) return r;
    return String(a.label).localeCompare(String(b.label));
  });
  body += `<h2 id="${cls.key}">${esc(cls.title)} <span class="note">(${rows.length})</span></h2>`;
  body += `<p class="note">${cls.note} Sorted by rarity, then name.</p>`;
  body += `<table><tr><th>Item</th><th>Outcome</th><th>Rarity</th><th class="num">Cost</th><th>Unlock</th><th>In-game help text</th><th>Lint</th></tr>`;
  for (const item of rows) {
    const flags = lint(item);
    if (flags.some((f) => f.kind === "err" || f.tag === "TEMPLATE"))
      allFlagged.push({ cls: cls.title, item, flags });
    let tags = flags.map((f) => `<span class="tag ${f.kind}" title="${esc(f.why)}">${esc(f.tag)}</span>`).join(" ");
    if (item.inactive) tags = `<span class="tag retired">RETIRED</span> ` + tags;
    const desc = String(item.description ?? "").trim();
    const oc = classify(item);
    body += `<tr id="i-${esc(item.id)}">`
      + `<td><b>${esc(item.label)}</b>${suitChip(item)}<br><span class="id">${esc(item.id)}</span></td>`
      + `<td class="outcome"><b>${esc(oc.primary)}</b>`
      + (oc.detail ? `<br><span class="note">${esc(oc.detail)}</span>` : "")
      + (oc.also.length ? `<br><span class="also">+ ${esc(oc.also.join(", "))}</span>` : "")
      + `</td>`
      + `<td class="${esc(item.tier || "")}">${esc(item.tier || "—")}</td>`
      + `<td class="num">${priceCell(item)}</td>`
      + `<td class="unlock">${unlockCell(item)}</td>`
      + `<td>${desc ? renderDesc(desc) : '<span class="missing">(none)</span>'}</td>`
      + `<td>${tags}</td></tr>`;
  }
  body += `</table>`;
}

// The lint summary box.
const errs = allFlagged.filter((f) => f.flags.some((x) => x.kind === "err"));
const infos = allFlagged.filter((f) => f.flags.every((x) => x.kind === "info"));
let lintBox = `<div class="lintbox"><h3>Lint — ${errs.length} problem${errs.length === 1 ? "" : "s"}, ${infos.length} informational</h3>`;
if (!errs.length) lintBox += `<p class="ok">✔ No empty help text, no unwired template tokens, no retired "rolled" wording.</p>`;
else {
  lintBox += `<ul>`;
  for (const f of errs)
    for (const x of f.flags.filter((x) => x.kind === "err"))
      lintBox += `<li><span class="tag err">${esc(x.tag)}</span> <a href="#i-${esc(f.item.id)}">${esc(f.item.label)}</a> <span class="id">${esc(f.item.id)}</span> — ${esc(x.why)}</li>`;
  lintBox += `</ul>`;
}
if (infos.length) {
  lintBox += `<p class="note"><b>Templates (expected):</b> these carry a token that is filled in before the player
    reads it — the shop's rolled value, the climb-locked variant, or a live deck reading.</p><ul class="dim">`;
  for (const f of infos)
    lintBox += `<li><a href="#i-${esc(f.item.id)}">${esc(f.item.label)}</a> <span class="id">${esc(f.item.id)}</span> — ${esc(f.flags[0].why)}</li>`;
  lintBox += `</ul>`;
}
lintBox += `</div>`;

const generatedAt = new Date().toISOString().replace("T", " ").slice(0, 16);
const html = `<!doctype html><html><head><meta charset="utf-8">
<title>Ninelives — Item List (${esc(VERSION)})</title>
<style>
body{background:#101410;color:#e8e4d5;font:15px/1.5 ui-monospace,Menlo,monospace;max-width:1180px;margin:24px auto;padding:0 16px}
h1{color:#ffd23f;font-size:22px;margin-bottom:2px}
h2{color:#4ef08a;font-size:18px;margin:32px 0 6px;border-bottom:1px solid #2c3a2c;padding-bottom:4px}
.kw{color:#ffd23f;font-weight:bold;cursor:help;border-bottom:1px dotted #8a7220}
.kw.missing{color:#ff5d5d}
table.kwtable td:first-child{color:#ffd23f;font-weight:bold;white-space:nowrap}
h3{color:#ffd23f;font-size:15px;margin:0 0 8px}
a{color:#8ecae6}
table{border-collapse:collapse;width:100%;margin:6px 0 14px}
td,th{border:1px solid #2c3a2c;padding:5px 8px;text-align:left;vertical-align:top}
th{color:#ffd23f;background:#18201a;position:sticky;top:0}
.num{text-align:right;white-space:nowrap}
.id{color:#5a6b5a;font-size:12px}
.dim{color:#8a9a8a}
.common{color:#e8e4d5}.uncommon{color:#8ecae6}.rare{color:#ffd23f}
.note{color:#8a9a8a;font-size:13px}
code{color:#4ef08a}
.start{color:#4ef08a}
.gate{color:#8a9a8a;font-size:12px}
.unlock{font-size:13px;white-space:nowrap}
.suits{color:#ffd23f;font-size:13px}
.missing{color:#ff6b6b;font-style:italic}
.tag{display:inline-block;padding:1px 5px;border-radius:2px;font-size:11px;font-weight:bold;white-space:nowrap}
.tag.err{background:#5c1f22;color:#ff8b8b;border:1px solid #ff6b6b}
.tag.info{background:#4a3c14;color:#ffd23f;border:1px solid #a8862c}
.tag.retired{background:#2c3a2c;color:#8a9a8a;border:1px solid #5a6b5a}
.lintbox{border:1px solid #2c3a2c;background:#151b15;padding:10px 14px;margin:14px 0 6px}
.lintbox ul{margin:4px 0 8px;padding-left:20px}
.ok{color:#4ef08a;margin:4px 0}
.summary td,.summary th{padding:4px 10px}
.outcome{white-space:nowrap;font-size:13px}
.also{color:#8ecae6;font-size:12px}
.summary tr.total td{color:#ffd23f;font-weight:bold;border-top:2px solid #2c3a2c}
.stale{border:1px solid #a8862c;background:#4a3c14;color:#ffd23f;padding:8px 12px;margin:10px 0}
</style></head><body>
<h1>NINELIVES — every item (${esc(VERSION)})</h1>
<p class="note">Generated from <code>items.js</code> — the hand-editable source of truth — by
<code>node tools/build-item-list.mjs</code> on ${esc(generatedAt)}. Every value below (name, rarity, cost,
unlock gate, help text) is read straight from the data, so this page cannot drift from the game.
Re-run the command after any items.js edit. Help text is the EXACT string the store, collection and
hold-help show.</p>
${exportNote ? `<div class="stale">⚠ ${exportNote}</div>` : ""}
${summary}
${lintBox}
${keywordsSection()}
${matrix}
${body}
<p class="note">Store config (shelf slots, class weights, the Purge slot, the Mystery Same-Power slot and the
single-card slot) lives in <code>items.js</code> under <code>store</code> and is deliberately not itemised here —
those are shelf mechanics, not items.</p>
</body></html>
`;

fs.writeFileSync(OUT, html);

// THE MACHINE-READABLE TWIN. tools/build-item-workbook.py reads this to build
// the Excel file, so the workbook's grouping is this page's grouping — one
// taxonomy, two renderings, no chance of drift.
const exportRows = [];
for (const cls of CLASSES) {
  for (const item of cls.items) {
    const oc = classify(item);
    const flags = lint(item);
    exportRows.push({
      cls: cls.title,
      inactive: !!item.inactive,
      outcome: oc.primary,
      outcomeDetail: oc.detail,
      outcomeAlso: oc.also,
      effectKey: oc.key,
      id: item.id,
      label: item.label,
      tier: item.tier ?? "",
      price: item.price ?? null,
      unlockType: item.unlock?.type ?? "",
      unlockStat: item.unlock?.stat ?? "",
      unlockCount: item.unlock?.count ?? null,
      gated: !!item.unlock,
      suits: Array.isArray(item.suits) ? item.suits.join("") : "",
      cursed: !!item.cursed,
      packSize: item.size ?? null,
      packKeep: item.keep ?? null,
      description: plainDesc(String(item.description ?? "").trim()),
      flags: flags.map((f) => f.tag).join(" "),
      flagNotes: flags.map((f) => `${f.tag}: ${f.why}`).join(" | "),
    });
  }
}
fs.writeFileSync(path.join(ROOT, "tools/items-export.json"),
                 JSON.stringify({ version: VERSION, generatedAt, rows: exportRows }, null, 1));
console.log(`item-list.html written — ${grand} items across ${CLASSES.length} classes (${VERSION})`);
for (const cls of CLASSES) console.log(`  ${String(cls.items.length).padStart(3)}  ${cls.title}`);
console.log(errs.length ? `  LINT: ${errs.length} problem(s)` : "  LINT: clean");
if (exportNote) console.log("  NOTE: ios/Resources/items.json is older than items.js — run `cd ios && make data`");
