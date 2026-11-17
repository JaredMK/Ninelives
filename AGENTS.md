# AGENTS.md — Ninelives

Mobile-first card game. The SHIPPING build is the native Swift app in `ios/`.
The original single-file web build (`index.html`) is a **FROZEN REFERENCE**
as of v6.78 — no longer maintained, never a required mirror (see "The iOS
engine is the source of truth" below). A Capacitor wrapper lives in `app/`.

## Layout

- `index.html` — the entire game: all logic in one inline `<script>`, all
  styles in one `<style>`. ~27k lines; navigate it via the module map in
  `README.md` and grep, never by scrolling.
- `items.js` — `NINELIVES_ITEMS`: every shop item (stickers, pillars, bases,
  same-powers, packs) + store config.
- `difficulty.js` — `NINELIVES_DIFFICULTY`: tier bands, joker caps, zen config.
- `tutorial.js` — `NINELIVES_TUTORIAL`: all first-run tutorial copy.
- `tests/` — Node test suite, no browser needed (see Testing).
- `ios/` — the native port (SpriteKit + UIKit, no web view). `GameCore/` is a
  pure Swift engine and must stay free of UIKit/SpriteKit imports;
  `Rendering/` is the SpriteKit board, `UI/` the UIKit shell.
  See `ios/README.md`; build/test with `make` in `ios/`.

### The iOS engine is the source of truth (v6.79 — the web is CUT OUT)

- `index.html`'s engine is FROZEN at v6.78. **No change needs a web
  counterpart, ever.** Do not edit `index.html` or `tests/*.mjs`; the web
  suite (`node tests/all.mjs`) is no longer a commit gate — it simply
  documents the frozen build.
- The three data files are still shared history and remain THE hand-editable
  data home: `ios/Tools/export-data.mjs` (`make data`) regenerates
  `ios/Resources/*.json` from `items.js` / `difficulty.js` / `tutorial.js`.
  **Edit the `.js` files, never the exported JSON**, then re-export.
- `ios/Fixtures/*.json` is the **GOLDEN BASELINE** — captured from GameCore
  ITSELF by `ios/Tests/GoldenRecorder.swift` (`make golden`), replayed by the
  fixture suites on every `make test`. An INTENTIONAL engine change
  re-records the baseline in the same commit (`make golden`, review the
  diff, `make test` green); an unintentional diff is a caught regression.
  The save blob's key set is pinned EXACTLY by the golden round-trips — a
  new persisted field is a deliberate act made by re-recording.
- NEW gameplay is tested with Swift-native XCTest against GameCore directly
  (rules, boundaries, invariants — see `ios/Fixtures/README.md`); the golden
  layer is the regression net underneath, not a substitute.
- `make test` in `ios/` must be green before any commit.

## Convention 1: data files are the source of truth

`items.js`, `difficulty.js` (and `tutorial.js` for copy) are the ONLY
hand-editable homes for item and difficulty data. Game logic reads from them
and NEVER hardcodes a value that lives there:

- Effect knobs (coin values, bury counts, thresholds, chances, prices,
  descriptions) are read via `ItemData` / `itemNum(def, key, fallback)` or the
  item def fields. Tuning a number means editing `items.js`, never logic.
- Difficulty bands, joker caps, endless step, zen suit/pile counts are read
  live from `DifficultyData`. Tuning difficulty means editing `difficulty.js`.
- UI text for items comes from the registry `description` — never re-type
  effect text into UI code. Live counters/badges must derive their numbers
  from the item def too (a counter that hardcodes a number desyncs the moment
  someone retunes the item).
- Item `id`s are stable keys: saves, offers and tests bind to them. Never
  rename an `id`; rename the player-facing `label` instead.
- Malformed data must fail loudly at load (the validators do this) — never
  swallow a bad entry silently.
- If a genuinely NEW tunable appears, put it in the data file with a comment
  naming what it does; do not bury it in `index.html`.

### ITEM TEXT HOUSE STYLE (v6.97 — non-negotiable, every item description)

Every `description` in items.js ships in ONE voice. Any new item and any
text edit follows these rules — no more sweeps:

- Lead with the condition or timing, then "→", then the effect. No filler
  words; drop articles where the meaning survives ("+1 rank (stops at Ace)",
  not "Adds +1 to the card's rank").
- KILL→CURSE stickers (v7.07 — every sticker flagged `killCurse: true`)
  end with the `[[cursable]]` keyword ON THE SAME LINE as the effect, after
  a period: `"{effect}. [[cursable]]"` (v7.29 — the two-row form is
  retired). The effect is either a bare effect ("+1 coin") or a gate +
  effect ("[[match|Rank match]] → [[safe]]"). Never prose for the row. (The
  pre-v7.07 "Otherwise → this becomes a curse" row is retired: failing a
  board condition no longer converts anything.)
- Deal-end effects: "At deal end [if condition] → {effect}".
- Column-scoped triggers: "When a {X} lands in this column → {effect}".
- Gates state the condition plainly: "If purse <10 coins →", "If in column
  with no Base →", "If only equipped pillar →".
- Say "full deck" when the condition reads the whole deck, to distinguish
  from board state.
- Meta (store-side, non-deal) items end with "(no effect during deal)".
- Class names are capitalized: Pillar, Base, Same Shield, Same-Power.
- Curses lead with `[[curse|Cursed]]. ` then the same terse shape.
- No trailing periods on single-clause descriptions.

#### KEYWORDS (v7.16 — the item-text vocabulary)

Recurring concepts are KEYWORDS: short terms the UI renders bold + gold
with a tap-to-define popup (KeywordText / KeywordLabel / KeywordPopup;
DealScene hit-tests its baked help the same way). The vocabulary lives in
items.js `keywords` (id, term, definition) — the registry fails loud on a
description naming an id that isn't there. MARKUP: `[[id]]` renders the
term; `[[id|display]]` renders `display` (an inflection: "buries",
"cursed", "Rank match") and still points at `id`. `ItemDef.description`
is the PLAIN rendering (tests, the feed); `descriptionMarkup` is what the
UI shows through `campaign.itemDescriptionMarkup(def)`. USE THE KEYWORD
whenever the concept appears — never spell it out in prose again:

| id | term | means |
|---|---|---|
| match | Match | another alive pile's top shows this card's rank (rank match) or suit (suit match) |
| cursable | Cursable | the kill→curse row: this card killing its pile turns the sticker into a curse |
| fullDeck | Full deck | every card you own: board, draw pile, and the cards this deal left out |
| tell | Tell | the pile shows higher/lower/same for the next card; any draw spends it |
| peek | Peek | the draw pile's next card turns face up until drawn |
| reveal | Reveal | show 3 cards from the draw pile — one is genuinely next, two are random, which is which stays hidden |
| bury | Bury | cards from the draw pile's bottom go face down under the pile |
| purge | Purge | remove a card from the deck for the climb |
| mostHeld | Most-held | the rank the full deck has most copies of (ties → lowest) |
| emptyRank | Empty rank | a rank the full deck holds none of |
| safe | Safe | a wrong call on this landing doesn't kill the pile |
| dealEnd | Deal end | scored when the deal ends, from the alive piles |
| broke / flatBroke | Broke / Flat broke | purse under 5 coins / exactly 0, read as the deal starts |
| topCard | Top card | while this card is its pile's top |
| curse | Curse | a sticker that hurts its carrier, rolled from the curse pool |

A new concept that three or more items share earns a new keyword: add it
to items.js `keywords`, use it, and extend this table.

## Convention 2: performance invariants

The game targets phones. Four invariants, all currently enforced — keep them:

1. **No per-frame layout reads.** rAF callbacks do pure math and write
   `transform` only. `getBoundingClientRect`/`offset*`/`getComputedStyle` are
   read once and cached (`pileGeomCache`, `fitEnvCache`), invalidated on real
   layout changes (build/resize), never per frame.
2. **One animation clock.** A single drift rAF drives board motion; tweens are
   short-lived self-terminating rAFs. No `setInterval` anywhere; no
   re-arming `setTimeout` chains except the guarded blink/autopilot timers.
   Don't add a second ticker — hook into the existing one.
3. **No accumulating listeners/DOM across screens.** Input is attached ONCE at
   boot (`attachInput`) to persistent containers via event delegation. Screen
   re-renders rebuild into those containers (`innerHTML = ""` then fill);
   per-element listeners are attached at creation and die with the element.
   Never `addEventListener` inside a render/show function that runs per visit.
4. **Board pauses behind overlays.** `boardVisible()` gates the drift loop and
   motion classes; every screen show/hide path calls `updateBoardMotion()`.
   Any new overlay must hook into this — no animation or input may run under
   an open overlay.

## Convention 3: UX

- **Player-facing noun is "climb", never "run" (v5.72).** A campaign attempt is
  a **climb** in every string a player can read — buttons ("Start Climb", "New
  Climb", "START CLIMB"), stats labels ("Climbs played", "Climbs won", the
  "Climbs" section head), unlock hints (`HINTS.runsPlayed` → "Play 3 climbs"),
  help/tutorial copy, deck unlock notes, map tooltips, and the debug logbook.
  **The code keeps `run`**: identifiers (`run`, `runSeed`, `startRun()`,
  `isRunStarted()`, `RunMap`), CSS classes (`.run-stat`, `.run-map`,
  `.stats-runs-head`), telemetry stat keys (`runsPlayed`, `runsWon`) and every
  localStorage key are UNCHANGED — renaming stat keys or storage keys would
  silently wipe player progress. So: `run` in code, "climb" on screen. When you
  add copy, say climb; when you add a field, `run` still matches its neighbours.
  Note "run" as a *verb* stays ("later deals run longer and harder").
- **The deck characters speak (v7.33).** Copy lives in tutorial.js: `coach`
  (the first climb's three coached calls), `tiers` (the line under each
  tier chip) and `decks.<id>` (`start` / `twist` for the rule card, and a
  `voice` table — every trigger in `TutorialData.voiceKeys` needs a line,
  the loader fails loud otherwise). Lines are picked by a salt, never the
  rng. A bark rides the reward row for a couple of seconds and NEVER
  blocks input; the coach panel takes the reward row and grows down over
  the Pillar row — neither may cover the histogram or a pile.
- **Player-facing nouns (v7.35): SHOP, PURGE, RESTOCK, RESHUFFLE,
  SAME-POWER.** Never "store", "removal", "reroll", "redeal" or "Same
  Power" in a string a player reads (item text included — V735BatchTests
  pins it). The code keeps `store` / `removal` / `reroll` / `redeal`,
  exactly as it keeps `run` for a climb.
- **A deal node says what it is (v7.35).** `MapArt.dealChip` carries the
  reward, the danger (1–3 pips: the rating the reward ladder reads) and
  the pile count — only when the deal will seat exactly that many
  (`MapViewController.knownPiles`: a subset deal solves its piles when it
  is dealt, so its chip shows danger alone rather than promise a number).
- **Hold-for-help everywhere.** Every meaningful interactive element (store
  tiles, pillars, bases, stickers, HUD chips, map nodes, cards) shows its help
  on press-and-hold. New UI elements need a hold-help path; copy comes from
  the registry description, never hand-written duplicates.
- **Informational layers never eat a control's touch (iOS, v6.93).** The
  "cancelsTouchesInView lesson" applies to the SCENE tap router too: with
  the card-info help panel up, a tap on empty felt collapses it — but a tap
  on a pile, a call button, or a charged Base plaque FIRES on the first tap
  (the gate exempts live controls; the fire clears the panel), and the first
  swipe after info tracks instead of dying as a dismiss. Any new collapse-
  on-next-tap surface must exempt actionable targets the same way.
- **Bottom prompt bar for all confirmations.** Confirmations (buy, sell,
  remove, destructive choices) go through the shared bottom prompt bar
  (`showActionBar` on `#actionPrompt`) — never browser `confirm()`/`alert()`,
  never a new one-off dialog idiom. Picker/detail modals' *confirm step*
  rides the bar too (`body.modal-prompt` lifts it over the deck-modals);
  `#storeDetail`/`#packReveal` are detail/picker views (the store idiom),
  not one-off confirms.
- **One-screen store.** The store is a single fixed screen with one unified
  shelf; no tabs, no paging. Sub-flows open as overlays above it and return
  to the same screen.
- **12px font floor.** No text in the game renders below 12px (player
  report: smaller was unreadable). When something no longer fits at 12px,
  give the CONTAINER room (drop tracking, widen, or drop redundant
  decoration — e.g. map node-cards dropped their corner indices, keeping the
  numeral-first centre rank); never shrink back under the floor. Guarded by
  tests/fontfloor.test.mjs.
- **Stable containers.** A container's size must NOT change when its CONTENT
  swaps. Hold-for-help takes over the histogram band by OVERLAYING it (the
  band's children go `visibility:hidden`, never `display:none`) so the band —
  and the board below it — never move; the Collection detail runs at ONE
  fixed height for every item so its ◀ ▶ pager never shifts under the thumb.
  New swap-in-place UI follows the same rule: fixed shell, content scrolls
  inside it, nothing ever exceeds its container.
- **Phone-first.** Touch/pointer input first (swipe to guess, hold to peek,
  no hover-dependent UI), safe-area insets on every fixed element, layouts
  must fit ~390px-wide phones (fluid `clamp()`/vw/svh + `fitBoard`, not media
  queries). Desktop affordances (`title=`, keyboard) are optional extras,
  never the only path.

## Convention 4: tests gate every commit

```sh
cd ios && make test   # must be 100% green before ANY commit
```

*(The web-suite gate `node tests/all.mjs` retired with the v6.79 web freeze —
the notes below describe the frozen web build.)*

- `_harness.mjs` extracts the game `<script>` from `index.html` and evaluates
  it with a stubbed DOM — engine modules are testable in Node BECAUSE they
  never touch the DOM. Keep engine modules (`DeckManager`, `BoardState`,
  `GameEngine`, `CampaignState`, `RunMap`, `Economy`, registries) DOM-free.
- Each `*.test.mjs` exports `run() -> { pass, fail, fails }`; register new
  suites in `tests/all.mjs`.
- Tests pin RULES and behavior, never tunable numbers — read expected values
  from `ItemData`/`DifficultyData` so a data retune doesn't break the suite.

## Workflow

The multi-agent pipeline (spec/meta/reviewer/security/UX subagents) is
RETIRED. Kimi's own reasoning, Plan mode, the conventions checklist, and the
test gate provide the safety instead.

### 1. Prompt refinement — ALWAYS, for every user request

Before doing anything, restate the request as a refined spec: what you
understand the user wants, the concrete changes you'll make, ambiguities
resolved (state your assumption) or asked (only if genuinely blocking), and
anything the request touches that the user may not have considered (affected
systems, conventions, edge cases). Keep it brief — a tight spec, not an
essay; one or two lines for trivial changes. Then PROCEED — don't wait for
approval unless you asked a blocking question.

### 2. Execution by size

- **Trivial** (copy, data values, one-liners): refine → do it directly →
  test → ship.
- **Features / reworks / multi-file changes**: refine → enter Plan mode →
  present the plan for the user's approval → implement only after approval →
  test → ship.

No separate reviewer/meta/security/UX agents. Before shipping, self-review
the diff against every convention in this file: data files as source of
truth, the four perf invariants, the UX conventions, engine DOM-freedom.
That checklist replaces the retired reviewer agents.

### 3. Version + push protocol

- **One version source.** The build version lives ONLY in `APP_VERSION`
  (index.html, `"vX.YZ · one-line footer note"`). The footer (`build vX.YZ`)
  and the console log read it there — never hardcode the version anywhere
  else.
- **Bump on behavior.** Every commit that changes game behavior or UI bumps
  the version by 0.01 and rewrites the footer note to describe the change.
  Docs/test-only/no-behavior refactors don't need a bump.
- **Sync first.** If the working tree holds someone else's uncommitted or
  unpushed work, or the remote has commits you lack: `git pull --rebase`
  (`--autostash` for foreign WIP — never commit what isn't yours) BEFORE
  committing. Never force-push. Take the next version number AFTER syncing —
  two agents must never claim the same version.
- **Ship.** After any completed task: commit → push to `neural-redesign` →
  confirm the Pages deploy triggers (`gh run list`) → report: the new
  version, the commit hash, and "live once deploy is green — verify the
  footer shows vX.YZ".
- **iOS.** The Capacitor app in dev mode (`server.url` in
  `app/capacitor.config.json`) loads the deployed `/neural/` URL — web
  deploys reach it on kill + reopen, no rebuild. Native-shell changes
  (plugins, capacitor config, icons, the Xcode project) require an Xcode
  rebuild — flag that loudly in the report whenever a change needs it.
- **Always-report rule.** End every task report with the version line:
  `Latest: vX.YZ (commit abc1234) — deployed to GitHub Pages` (or
  `requires Xcode rebuild`).

## Standing rules — hard-won, still binding

*(Distilled from the per-version handoff log. These are RULES, not history:
every line is a constraint that still applies. When a change alters shared
structure — generator, save format, caches, the visual law — update the rule
here rather than appending a new changelog entry. `git log` is the history.)*

### Rendering & performance — the bans

These came from on-device Web Inspector timelines (the app webview, not
Safari: iOS gives third-party webviews lower memory priority, so the shell
purges and re-rasters where Safari never does). Every one is load-bearing.

- **Always-on animations may animate `transform`/`opacity` ONLY.** Animating
  `box-shadow` or `filter` repaints the element every frame — paint-level
  power draw, device heat, then iOS throttling and multi-second stalls.
  One-shot entrance tweens may still ease whatever they need.
- **`backdrop-filter` is BANNED on any full-viewport element**, and `blur()`
  is banned game-wide. Small-area blurs (chips, bars) are fine. A 72-card
  picker behind a full-screen blur produced 2.9s and 15s main-thread freezes.
- **The `body:has(.deck-modal:not(.hidden))` pause contract**: while any
  deck-modal is open, background animators get `animation-play-state: paused`,
  and the background flattens (`box-shadow`/`filter` killed outside the modal
  subtree). ANY new always-on animation that can sit behind a deck-modal MUST
  join that list. Keep the `:has()` selector — it self-syncs across every
  open/close path; a JS hook would strand state.
- **Picker FX are transform/opacity only** and picker tiles stay FLAT at any
  size (`SA_XLITE_DECK` gates `sa-xlite`, dropping tile shadow/border and the
  disabled-card grayscale filter). `content-visibility` windowing in the
  picker grid stays BANNED — it caused the iOS blank-cards stall.
- **Don't pre-promote layers.** No blanket `will-change` — it holds GPU
  memory; opacity animations composite on demand. Standing layer footprint,
  not raster cost, is what hits the backing-store cliff.
- **Diagnosing the next stall**: Xcode-run the app → Safari → Develop →
  iPhone → the app webview → Timelines. Composite-dominated long frames mean
  layer pressure; long frames with ~zero recorded work mean the main thread is
  waiting on the compositor; JS records mean actual code (never the case yet).
  If pressure persists, layer COUNT is the next target (map node pulses,
  character idle parts, board card faces).

### The Perf module

- Ring-CAPPED: never push to `entries` directly, go through `pushEntry`.
- Capture is **memory-only — never route it through localStorage**; the
  Capacitor shim posts a native message per `ninelives.*` setItem.
- The frame-gap sampler self-terminates on the first frame the picker modal is
  hidden (covers every close path — don't add per-close disarm calls). It is
  measurement-only and dies with the modal; it is NOT a second animation clock.
- `tests/stkrb1.test.mjs` re-evaluates picker internals with a no-op Perf stub
  — new in-body `Perf.mark` calls must keep that stub shape working.

### The visual law (CRT CASINO)

`/styleguide.html` is the visual CONTRACT — read it before ANY visual change.

- **Palette lives in `:root` tokens** (`--felt-deep`/`--felt-mid`/
  `--card-face`/`--suit-red`/`--ink`/`--gold`/`--phosphor`/`--shadow`). New UI
  uses tokens, never hex. Only `--phosphor` may glow. Shadows are hard 4px/2px
  offsets, corners are square, texture is baked dither tiles — never
  gradients, never blur.
- **Fonts**: VT323 body + Press Start 2P display (≥11px), self-hosted in
  `app/assets/fonts/`, loaded in BOTH the online link block and offline
  `fonts.css` — build-www pattern-matches that head block; keep both paths.
- `#crtOverlay` is ONE static scanline+vignette layer, topmost and
  pointer-inert. Don't add layers or filters to it.
- The `PixelArt` module renders its matrices ONCE at boot to data-URIs on
  `:root` vars, fail-loud validated. Art changes = edit the matrices.
- **Cursed reads as phosphor bit-rot, NOT violet.** The surviving
  `CURSE_VIOLET`/`STICKER_FACE`/`STICKER_EDGE` constants are pinned on purpose
  as debug chrome / dead underlay — changing that is a spec decision, so
  update the pins with it.
- Suites crt2–crt5 (~420 checks) pin the aesthetic structurally. Update them
  WITH deliberate visual changes; never delete around them. `backdrop-filter`
  and `feTurbulence` are gone game-wide — do not reintroduce either.
- `app/www` is stale build output; `npm run build` in `app/` refreshes it.
- **iOS suit color is SINGLE-SOURCE (v6.96):** every suit-colored pixel
  resolves through `CRT.suitColor(_:onFelt:)` (context-known surfaces) or
  `CRT.forcedSuitColor(_:) ?? callerColor` (inline glyphs that must keep the
  surrounding run's ink). The COLORFUL CARDS setting (default OFF; ON = ♦
  `suitBlue`, ♣ `suitGreen`, ♥/♠ unchanged) flips them both, and
  `CRT.setColorfulCards` flushes the bake caches (CardArt, ItemArt, MapArt,
  PixelTexture text caches — PixelGlyph's cache is color-keyed and
  self-heals). Any NEW suit-colored surface must route through the helpers;
  a suit blue on the card but red in the histogram is the failure mode.
  Map phase bands are phase chrome (♣ phosphor), NOT suit color.
- **iOS: "Same Charge" is now "Same Shield" player-facing (v6.96)** — the
  code keeps `sameCharge` (the run/climb rule's twin); its chip answers TAP
  as well as hold, and an empty Same-Power slot (help: "None equipped")
  shows beside it when no power is equipped. v6.97: the map/store top shell
  (`TopShellView`) mirrors the deal's top bar — Same-Power slot and
  empty-slot placeholder included; both Same chips answer tap with the
  band-takeover help there.
- **iOS coin glyph is ONE mark (v6.97):** the ◉ text glyph everywhere —
  toolbars, the deal HUD, the shop, reward rows, compare views. The
  `pxi-coin` pixel art is retired (never reintroduce a second coin mark).
- **iOS card titles carry NO space before the suit (v6.97):**
  `CardInfo.title` is "7♥", and `PixelGlyph.substituteSuits` centres the
  inline suit mark on the RUN's own font cap band (read the `.font`
  attribute at the suit char — display-face runs measured against the body
  face park the mark low).

### Economy & score

- Deal coin reward is a LADDER × the STAGE (v7.33):
  `Economy.dealFlat(stage, rating, isBoss)` = `economy.dealPayouts[rating-1]`
  (boss: `bossPayout`) × `economy.stageMultipliers[stage-1]` (×1 / ×1.5 / ×2),
  whole coins, half up. Stage = node phase+1; endless reads the LAST
  multiplier, so stage-3 rates are the rates forever. Ambush pays no flat
  base — its bounty IS the reward.
- The piles×smallest PRODUCT is the **SCORE**, never coins. `runScore` folds
  it per clear; `scoreBanked` stamps at the ♠ boss. Item-driven bonuses
  (Payout stickers, pillar payouts, `run.bonusCoins`) pay coins on top.
- **The bonus tally is DURING-DEAL only (v6.94).** `run.bonusCoins` holds
  just the coins items pay mid-deal; deal-END awards (scoring pillars via
  `pillarPayout()`, Payout sticker units via `board.extraCoinUnits()`)
  land at the scoring pass and never enter the tally. The in-deal reward
  tracker's bonus term reads the tally alone (`Economy.liveBonus`), so
  Devil's Deal and Bonus Reset can only double/zero money already earned.
  Never feed a projected deal-end award into the live tracker.
- Score bests are EXHIBITION-GATED, like `runCleared`.
- The deal-cleared summary keeps Score in its OWN plaque — the coin list must
  never re-grow a score line (pinned in `score.test.mjs`).

### Item unlocks

- items.js entries may carry `unlock: {type:"milestone"|"behavior", stat,
  count}`; validators fail loud on malformed shapes. `ItemUnlocks.isUnlocked`
  derives LIVE from Stats (stats only grow, so derivation is stable); the
  persisted known-set exists ONLY to detect NEW unlocks for toasts.
- **`quickBury` must stay UNGATED** — since Bury 1/Bury 2 were retired
  (v6.51), it is the cardsBuried ladder's only seed source
  (chicken-and-egg). **Every class keeps ≥2 starting items** or
  the store class roll starves.
- **`checkNewUnlocks()` fires at run termination and Zen end ONLY.** It STAMPS
  the known-set, so calling it without a screen to show the pops on silently
  swallows them — never re-add a mid-run or per-deal call.
- `ItemUnlocks.primeKnown()` runs at boot (otherwise first-session unlocks are
  swallowed by the lazy known-set init) — do not remove.
- Gating is **PRE-FILTER, never in-loop reroll**: `StickerTypes.grantable()`,
  `rollUnifiedSlots`' per-class `w: 0` for an empty class, Lammy's preEquip
  filter. Any NEW random-item path must draw from those or locks leak.
  Deliberately ungated: the cursed-sticker bane pool and debug grants.
- **Same-Powers sell ONLY as the Mystery Same-Power slot** (v6.51). The
  samepower class (weight unchanged in `store.classWeights`) yields
  `{kind:"samepower", mystery:true}` — no concrete id on the shelf, at most
  ONE per shelf (dedupe, like a typeCap), priced from
  `store.mysterySamePower` (never hardcode it). The concrete power is rolled
  at BUY time — one uniform draw over unlocked-AND-unequipped powers keyed
  `runRng("mysterysamepower", nodePos, slot)` — then the player keeps
  (equips) or discards (no refund) from the reveal overlay. Legacy concrete
  same-power slots in old saves stay buyable; the save serializes
  `"mystery":true` only when set, and the parity key-set comparison pins it.
- Every Stats increment gates on `!campaign.isExhibition()` at the call site.

### Seeds & determinism

- `SeedCode` is 7-char **base-31** (`ABCDEFGHJKMNPQRSTUVWXYZ23456789` — not
  base-32; decode rejects overflow). Share string: `DECK-TIER-CODE`.
- **`CampaignState.runRng(...keys)` is THE substream helper.** Every content
  RNG derives from runSeed keyed by stable ids: start rolls, store offers,
  rerolls, store packs, sealed packs, grant stickers, deal seeds,
  player-choice randoms (`"act"`, actionCounter++). `Math.random` survives
  ONLY as the default param for id-less QA/test paths — **never add a bare
  `Math.random` to a campaign content path; key it.**
- **Exhibition runs** (player-entered seed) checkpoint normally but bank
  NOTHING: Stats, the whole win-bank block, deck unlocks, and purchase
  telemetry all gate on it. `track()` analytics are deliberately ungated.
- Deal-seed identity includes `reshuffleIndex`, persisted in the save blob;
  resume replays the persisted deal seed.

### Blubbery — the suit-dealing deck (v7.26)

- **The sixth deck** (`blubbery`, the blue whale): `meta.json` rules are
  Pinky's verbatim plus `suitSubsetDeals: true` and `difficultyAs: "pink"`
  (difficulty.js's per-deck tables — the fixed post-boss Joker corridors,
  startJokers — read as Pinky's, so a Blubbery map IS Pinky's map for the
  seed; set in `ios/Tools/export-data.mjs`'s `nativeDeckRules` —
  index.html is frozen and knows nothing of it). Roster/unlock chain: `GameFlowController.decks` +
  `GameMeta.deckOrder`; PLACEHOLDER gate = behind Rocko until the placement
  is decided. Art: `DeckCharacter.drawBlubberyFine` (the fine 32-grid path
  with Slyrex/Rocko; no baked sheet), body dither suitBlue⊕feltMid, card
  back / pack dither suitBlue⊕cardFace, its own idle swell, breach win,
  sink loss and heave emote in DeckPanel. Straight tier = the gold
  captain's cap; Jokers tier bare (the convention).
- **Suit-subset deals**: every regular DEAL node rolls its suits at map
  generation — `RunMap.rollDealSuits` (2/3/4 by `items.js
  decks.blubbery.suitCountWeights`, a third each by default, never 1) as
  the LAST step of `tryBuildStage`, gated on `GenOptions.suitSubsetDeals`
  so other decks' maps stay bit-identical; stored on `MapNode.dealSuits`
  (regenerated on restore like the rest of the map, via `runGenOpts`).
  Bosses (and ambushes) play the full deck. `CampaignState.dealSuitsInPlay`
  is THE read both the map badge/label and `DealPlanner.plan` make — the
  node's suits, widened only at the sparse edge (fewer than
  `suitDealMinCards` = 2 in-play cards → the excluded suit the deck holds
  the most of joins) — so the map can never promise suits the deal doesn't
  play. The deal = every card of those suits + every Joker
  (`cardsInPlay`), `DealPlan.inPlaySuits` → `RunConfig.inPlaySuits`.
- **Census**: the player KNOWS the excluded suits sit out, so
  `sittingOutRankCounts`/`SuitCounts` skip them (`censusInPlay`) — the
  histogram and the Odds Assist read the draw pile alone; the grey totals
  still show the full deck, so an excluded suit reads as already played.
  Every FULL-deck read (Majority Rule, the Commons, Scarce Suit, Solo
  Shield, missing ranks) is untouched — it goes through `fullDeckCards()`.
- **Piles**: `RunMap.solveSuitSubsetPiles(assumedCards:targetD:phaseIndex:)`
  — assumed = the node's expected deck ((targetD + 1) × node.piles) × 25%
  per suit in play, NEVER the actual in-play count (deliberate: a suit
  kept thin is a genuinely easier deal); the pile count whose danger lands
  inside the stage band nearest the node's target (nearest the band if
  none fits). The only floor: a deal never seats more piles than cards − 1.

### Map cards carry a sticker (v7.27 — a deliberate reversal)

- v6.73/v6.89 made face-up map cards ride BARE; v7.27 reverses that on
  purpose: `CampaignState.rollMapCardSticker` rolls ONE random eligible,
  non-mutating, never-cursed sticker at `items.js mapCards.stickerChance`
  (5%) when a +1 pickup (`commitNodeCard`) or a revealed pack card
  (`commitPackCards`) LOCKS, on its own keyed substream
  (`mapsticker`, nodeId[, slot]) — so the node shows exactly what it hands
  over and a reload agrees; a sealed pack's contents roll the same chance
  as they are granted (`resolvePack`).
  Character rules outrank it: Rocko (`noStickers`) takes none, Mr. Garden
  (`stickerEverything`) is skipped — his coat already dressed the pool.
- NETWORK BURY / NETWORK COINS (v7.27): OTHER piles only — the carrier's
  own pile never counts (`maybeExpansionStickers`, `i != index`).
- SNOWBALL BURY's ×N never draws on the card face (PileNode's badge
  counter is Compound's only); the value reads in the sticker's help.

### Map generation & mystery nodes

- `RunMap.makeRunStepper` builds one stage per `step()`. Deck-select pregen
  caches per `runGenKey`; **consumption DELETES the cache entry** — run maps
  are mutated in play, so a consumed map must never be reused.
- The save format carries `genV` (generator version) — this is the
  save-compat gate. Never remove it, and thread the RUN's own
  `runGenVersion` (not the global default) into every `generateRun` call site.
- `tryBuildStage` repair loops maintain incremental per-route sums: ANY new
  mutation of a node's `type`/`add`/`packCount` between index arming and the
  final validation read MUST go through `noteChange`, or the sums desync. Do
  not reintroduce full route re-walks in repairs.
- If you change generator OUTPUT intentionally, bump the genV scheme and gate
  it the same way.
- **Mystery is a first-class node type** (genV≥3), rolled inside the type
  table so mysteries carve out of deals/packs/pickups naturally.
  **`nodeHidden` is TYPE-based** — any new hidden-ness test must use
  `nodeHidden`, never `n.mystery` (that flag only exists on genV<3 maps).
- Arrival: the seeded event IS the node's entire content. **`completeMystery(id)`
  is the SINGLE exit** for every continuation — passive, pickers, store hook,
  ambush aftermath, impossible outcome. A revealed mystery re-tap completes,
  never re-rolls.
- **The cast (v7.21: three mystery characters + the Kowboy as a MAP
  FEATURE).** The Old Joker rolls FIRST on his own salted stream at his
  `characterWeights` share; the ONE key-stream draw in `rollMysteryEvent`
  then carves queen | two bands by weight (`MysteryConfig.queenKeys` /
  `twoKeys` partition `outcomeKeys` — ItemData fails loud otherwise;
  `CampaignState.characterForKey` names the pool). **THE KOWBOY** (a King
  playing cowboy — loud, delighted, "partner", never menacing; voice in
  `MysteryCast`) LEFT the mystery roll in v7.21: genV ≥ 6 flips each ROLLED
  deal node to a `"kowboy"` node at `mystery.kowboy.dealChance` (items.js;
  forced opening-row deals and quota-repair deals never flip, bosses never).
  A Kowboy node is NEVER hidden (his framed portrait is the map symbol),
  counts as a DEAL SLOT in every route quota (`dealSlot(...)` in
  `tryBuildStage`, the validation counts, the store-gap rule), and on
  arrival rolls one of his games on his own salted stream
  (`rollKowboyGame`, `kowboyGameSalt`, weights in `mystery.kowboy.games` —
  `MysteryConfig.kowboyKeys` is the canonical game list, no longer a
  mystery pool). It is a deal the player doesn't play: no deal payout, no
  deal-end item triggers, no deck progress. v7.23: his pool is FIVE — three
  deal games (below) plus TWO TABLE GAMES, which since v7.25 play ON THE
  DEAL BOARD too (`GameCore/KowboyTables.swift`; the v7.23 separate table
  view, its bet and its `kowboyTable` checkpoint are gone — they resume
  through the deal subset like his other games, `DealPlanner.BlackjackSpec`
  / `InsideOutsideSpec`, `RunConfig.blackjack` / `.insideOutside`):
  **BLACKJACK** (`blackjack`: CONTINUOUS, no bet — +`mystery.blackjack.payout`
  (1) per hand WON, a push deals on, the first LOSS ends the game; the
  board is 5 columns × 2 piles (his row on top, yours below, one card per
  slot, the hole card face-down until STAY); he hits under 17, soft aces,
  faces 10, jokers-as-aces; cards draw from the deck and every played card
  reshuffles back in when it runs dry (`tableReshuffle`), so the game can
  only end on a loss; his draws step one card per `blackjackDealerStep`
  with a UI beat between each) and **INSIDE OR OUTSIDE** (`insideOutside`:
  three piles — the gap's low card left, high card right, an EMPTY middle
  pile the draw lands on; the INSIDE / OUTSIDE slabs need no pile pick;
  +`payout` per right call until a miss or the deck can't seat a gap plus a
  draw; TIES COUNT INSIDE — adjacent ranks leave the two ends inside,
  identical ends the one rank, a ★/∅ drawn is always outside and as a gap
  end sorts above the Ace). Both: the Kowboy contract (bare loadout, no
  curse minting, no Odds Assist — `RunConfig.assistSuppressed` is true in
  every game but the Standoff — nothing durable), `guess()` refuses every
  call, `evaluateEnd` is skipped (the table ends ITSELF through `.won` with
  `run.result` win/loss by the tally and `run.tableEndReason` naming why),
  a "?" chip on the rail opens the rules (`MysteryCast.blackjackRules` /
  `insideOutsideRules`). Finish contract unchanged (pay → clear →
  checkpoint AFTER → telemetry → result card — never "+0": no well at 0
  wins, the line states the loss → map). Debug jumps for both (nodeId −1
  clears nothing). His games stay real deals the
  flow starts (e.g. `DealPlanner.RedOrBlackSpec` → `redOrBlackPlan`, whole
  current deck, `mystery.redOrBlack.piles` piles, its own `redorblack` seed
  stream). The
  engine's `RunConfig.redOrBlack` switches THREE rules — only `Guess.red` /
  `.black` are accepted (v7.19: swipe UP = red, DOWN = black — the ▲/▼
  grammar; the ▲/▼ slabs re-style to RED/BLACK, Same hides), the last pile
  dying is a COMPLETION (`.won`, never `.lost`), and `convertKillCurses` is a
  no-op. v7.19: his games are MANDATORY — `presentKowboy` offers only SADDLE
  UP (the NOT TODAY walk-away is gone), and RED OR BLACK card faces bake in
  the CLASSIC red/black scheme even under Colorful Cards — scoped per face
  via `CardArt.Face.standardColors` (board tops, the fan, the deck peek,
  flying cards, the pile-fan overlay, the mid-deal deck inspect), never the
  global `CRT.colorfulCards` (the suit-identity games keep the player's
  scheme). `RedOrBlack`
  (GameCore) owns the bare loadout/config (no Pillar, Base, Same charge or
  Same-Power) and the payout = the LARGEST pile's card count
  (`GameEngine.largestPileCount()`, dead piles included). The flow's
  `finishRedOrBlack` pays, clears the node and returns to the map BEFORE any
  deal fold — no stats, no score, no durable write-back (Compound/Snowball
  tallies, Quick Bury peels, Peeler strips, the shield); DealController also
  skips the `.stickerConverted` / `.cursePeeled` campaign writes while
  `isRedOrBlack`. Debug: "▶ red or black now" (nodeId −1 → nothing clears).
  v7.19: his pool's three DEAL games (equal weights), each with its own spec,
  seed substream, finish path and debug jump — **THE STANDOFF** (`standoff`:
  9 piles, Higher/Lower only, Same refused game-wide; alternating turns with
  the Kowboy — he acts after a beat via `standoffKowboyChoice`, seeded
  `aiBestPile`/`aiCorrectCall` odds from the data file; kills are ATTRIBUTED
  (`run.standoffPlayerKills`/`standoffKowboyKills`, snapshot-carried;
  `.standoffKill` event, "YOURS"/"KOWBOY'S" pile tags, the reward-band
  scoreboard); first to `killLimit` (5) kills LOSES, ending immediately;
  attrition ruling: fewer kills wins, ties to the player; reshuffle is
  BANNED in the duel; the win pays `prizePurges` (3) through the Old Joker
  purge-picker chain) and **CALL THE SUIT** (`callTheSuit`: 4 piles, exact-
  suit calls — `Guess.spades/.hearts/.diamonds/.clubs` + `isSuitCall`,
  Joker/Blank never wrong; swipe UP = ♥, DOWN = ♦, LEFT = ♠, RIGHT = ♣,
  printed on the rail's four suit slabs; payout = `payoutMult` (2) × the
  largest pile; reshuffle stays available). `finishStandoff` /
  `finishCallTheSuit` follow the finishRedOrBlack contract (pay → clear →
  checkpoint AFTER, telemetry, result card, nothing durable).
- **MYSTERY SIGHT** (`mysterySight`, meta pillar): `mysteryRevealCharacter`
  reveals EVERY mystery node while it is equipped (superseding the debug 50%
  roll, which still runs alone). Its deal-end leg reads
  `CampaignState.twosResolved` through `GameEngine.twosResolvedProvider`:
  the flow calls `noteTwoEncounter(nodeId)` when a Two's key lands (after the
  Bouncer check — a turn-away is not an encounter), and `markNodeCleared`
  of that node is the RESOLVED moment, so every continuation (reveal, picker,
  the con, his game, a won ambush after a relaunch) counts exactly once.
  Both fields are per climb and serialized.
- Cursed CARDS are retired (restore strips them). Cursed STICKERS remain and
  must route through the shared chip path in any new chip-rendering code.
- The joker mystery outcome gates on **held-vs-cap**, not `jokersAllowed()` —
  the blanket-false would bar Pinky Regular, an authorized source. At cap the
  roll folds deterministically to coinBonus.

### Decision quality (v7.33)

- Every recorded call is a `CallRecord` (p, bestP and where, rawCorrect,
  correct, withOdds); the tally is a `CallTally` (calls, withOdds, expected
  = Σp, rawCorrect, itemSaves; `luck` = rawCorrect − expected). It lives per
  deal on `RunState.calls` (snapshot key `calls`), per climb on
  `CampaignState.callTally` (save key `callTally`), lifetime on
  `StatsRecord.calls`. "With the odds" = within
  `review.withOddsTolerance` (items.js, 0.05) of the board's best chance.
- `run.correctGuesses` is the ENGINE's count (item saves included — tests
  pin it). Anything the PLAYER reads as "correct" comes from
  `calls.rawCorrect`: an item save is not the player being right.
- `engine.callSink` (never the event stream — traces and fixtures must not
  see it) feeds telemetry (`call`: p, best, with_odds, right, survived)
  and the flow's barks. `deal_end` is unchanged.
- The death screen's verdict reads `DealOutcome.fatalCall` — the last
  recorded call when it was the one that went wrong; nil when the deal
  died another way (no verdict is invented).

### The review switchboard (v7.33)

- `Tuning.shared` (ios/Data/Tuning.swift) holds every `DesignFlag` — the
  review's features AND its proposed cuts — plus the Odds Assist default,
  the Kowboy rate override and the debug price / tier overrides. Every
  flag defaults ON (the shipped game IS the review); a CUT flag ON = cut.
  The app persists ONE blob (`ninelives.tuning.v1`, which RESET PROGRESS spares); tests see defaults
  and must leave them so (`Tuning.shared.resetAll()` in tearDown).
- **Cuts are data** (`items.js review.cuts.<flag>` = "class:id" keys) and
  ride `ItemRegistry.grantableBase()` — the same single chokepoint
  `inactive` uses, so every acquisition pool inherits them and old saves
  keep firing what they own.
- **Prices**: `ItemDef.price` is COMPUTED — the editor's override, else
  `price` (the v7.33 spread ladder), else `priceV1` when the new ladder is
  switched off. `dataPrice` / `legacyPrice` / `dataTier` are the file's own
  values. Never read `raw["price"]`.
- **Anything a flag changes about MAP GENERATION is captured per climb and
  persisted** (`openingFloor`, `kowboyChanceRun`) — the map regenerates on
  restore, and a slider moved mid-climb must not move a node. New
  generation-affecting toggles follow the same rule.
- **The Purge ladder resets at each boss (v7.35)** — `store.removal
  .resetAtBoss`; `markNodeCleared` zeroes `removalsBought` for a boss node
  (the Coupon's `purgePriceCut` and Bulk Rate's `purgesBought` are separate
  and stay).
- **Slyrex's lasting rule (v7.35)**: `decks.slyrex.polarPickupChance` —
  every map card is dressed through `dressMapCard` as its node LOCKS it
  (the deck's re-rank, then the v7.27 sticker roll); a new lock site calls
  `dressMapCard`, never `rollMapCardSticker` directly.
- **The opening floor**: until a climb is won, stage-1 opening-row deals
  seat at least `review.openingFloorPiles` (5). `applyOpeningFloor()` runs
  after EVERY generation (fresh / next stage / restore) and lowers the
  node's `targetD` with its pile count, so the reward chip stays honest.

### The save path

- **Fossils ride their own sidecar** (`ninelives.fossils.v1`), written only
  when a fossil changes — not the campaign blob. Restore adopts inline fossils
  from old saves; clearSave clears the sidecar too.
- **Stats writes are coalesced**: bump/bumpAll dirty-mark in memory and the
  trailing write rides `flushCampaignSave`, the single durability chokepoint.
  Never add a synchronous Stats write to a tap path.
- The campaign save is TWO-STAGE: `persistCampaign` arms a 300ms trailing
  timer that hands serialize+write to `requestIdleCallback`, so it never lands
  inside a tap animation. `flushCampaignSave()` stays the synchronous write at
  transitions/pagehide.
- `getCardById(id)` and `getRunDeckLive()` return **LIVE objects — never
  mutate them**; mutations go through the mutator methods.
- **v7.33 persisted keys**: the campaign blob gained `callTally` and
  `openingFloor` (always written) and `kowboyChance` (ONLY when the climb
  was rolled under the debug slider); the mid-deal snapshot gained `calls`
  and `purseAtStart` (only when set). Stats gained `calls` and
  `deckRecords` (per-deck climbs / won / furthest stage / items bought).
- **v6.76 persisted keys** (the iOS snapshot key-set parity pins these):
  `shopRolls` (climb-locked shop-rolled item values, R2 — see below) and
  `purgePriceCut` (Purge Coupon's accumulated climb-permanent cut) ride
  `campaign.serialize()`; store-offer slots may carry `shopRolled`/
  `shopRolled2`, and the offer carries `freeReroll` (On the House's free
  first restock). Engine run state gained `pillarRolls` (col → {roll,roll2})
  and the Daily Suit per-deal roll — `run.dailySuits` on iOS (snapshot
  round-tripped), `run.suitShieldSuits` on the frozen web build.
- **Restore accepts removal-shrunk decks** (v6.76 bugfix): the old
  `baseDeck.length < 52` floor rejected EVERY save made after a store Purge
  (a refresh wiped the climb). The floor is now relative
  (`baseDeck.length >= ownedIds.length`); poisoned decks still reach the
  rebuild and throw (the preserved-save path resume1 pins).

### Archetype batch v6.76 — the mechanics contracts

- **Same-tolerance = full Same (R1).** ONE shared resolution in `guess()`
  (`pillar.effect === "sameTolerance"`, `tol` ∈ near/royalPair/sum10/sameRank)
  flips a would-be-wrong Same to correct; the ordinary correct branch then
  banks the charge + fires the Same-Power + bumps stats. Never branch around
  it. `sameSuit` ("Same Suit Safe") also makes NON-Same calls safe on a
  same-suit landing; the other three tolerate Same calls only. It is the
  family's strongest reach (~1 in 4 landings), held in check by the RARE
  tier (v6.83) rather than by weakening the rule. **One per column, engine-enforced**:
  `placePillar`/`buyPillar` reject a family member onto a column already
  holding one (no in-family swap — pick up first).
- **Shop-rolled values (R2).** Items with `shopRoll:"rank"|"suit"` (+
  `shopRoll2`) roll at OFFER time inside `rollUnifiedSlots` off the seeded
  store stream (one extra draw per roll, in slot order), lock climb-wide in
  the campaign's persisted `shopRolls` map, ride the slot (`shopRolled`/
  `shopRolled2`), and transfer to the equipped item via
  `getColumnPillarRolls()` → `engine.startRun`'s 4th arg (`run.pillarRolls`).
  v6.78: TRANSMUTE rolls only its SUIT (its rank is the live most-common —
  see below) and RANK SHIELD left the shopRoll system entirely (dynamic,
  below); `shopRolls["rankShield"]` now stores the shield's INCUMBENT rank,
  not a shop roll.
- **Rank Shield is DYNAMIC (v6.78).** At Start Run the engine re-reads the
  FULL deck and protects its most common rank, writing the pick into
  `run.shopRolls["rankShield"]` / the rankShield columns' `pillarRolls`
  (the read `landingSave`/the web landing branch already had). TIE RULE:
  the incumbent (the campaign's previous pick, threaded in) keeps the
  shield until STRICTLY surpassed; a tie with no surviving incumbent picks
  among the leaders off the deal's seeded rng (only then is a draw
  consumed). The controller adopts the pick back
  (`campaign.adoptRankShieldPick` / web `adoptRankShieldPick`) so the
  incumbency persists across deals; the iOS plaque + {rank} template show
  the current rank.
- **Transmute targets the LIVE most common rank (v6.78)** — computed at
  buy time (and per display) from the full owned deck, ties → lowest (the
  Chorus rule, `mostCommonRank()` both sides); only the suit shop-rolls.
- **Quick Bury is LANDING-FIRED (v6.78, reversing v6.75):** it buries when
  its CARRIER lands (saved landings included — they land); a card landing
  ON a Quick Bury top fires nothing. **Rank Roots** (id `clubRoots`,
  relabeled) buries under each OTHER pile whose top matches the landing
  card's RANK — the ♣-tops trigger is retired. **Second Sight** (`linkTell`)
  arms a tell on EVERY alive pile for the NEXT DRAW ONLY via the shared
  `tellPiles` window (the X-draws window and the {color} climb roll are
  retired; iOS keeps `sightDrawsLeft` reads alive only so old mid-deal
  saves drain their window). **Diamond Boost** is column-wide (no target
  pick): +value to every alive ♦-topped pile in its column.
- **Endless payouts FREEZE (v6.78):** `Economy.dealFlat` clamps its stage
  term to items.js `economy.stageCap` (3) — endless deals pay phase-3
  rates forever. The clamp lives in dealFlat itself so every reader agrees.
- **Retired items strip on restore (v6.78, the Fibonacci removal):** both
  restore paths drop unknown item ids from inventories, column slots and
  the equipped Same-Power (registry-driven — a future retirement rides the
  same path). Never re-use a retired id.
- **Conditional stickers (v6.85) — the shared contract.** Twenty-one stickers
  are RETIRED via `inactive: true` (data-driven: `grantableBase()` filters
  them like cursed, so EVERY acquisition pool inherits the exclusion; old
  saves keep resolving and firing them; the Collection shows them greyed
  RETIRED; never delete the entries). v6.87 widened the rule to EVERY
  registry — pillars/bases/packs/same-powers pool through
  `grantableBase()` too (shelf classes, Rocko's pre-equip, the Old Joker's
  swap/blind-swap/thirst pools, the mystery same-power reveal) — and
  retired ten pillars. v6.94 retired the FLAT PILE-SIZE family: the Heavy
  sticker, seven pillars (Streak Size, Massive Diamond, Empty Ranks Heavy,
  Crazy Eights, Diamond Echo, Pauper's Diamond, Diamond Lifeline), the
  Diamond Boost base and the Same Heavy same-power — redistribution
  (Ballast, Donate, Diamond Distribution) and the Anchors stay LIVE. The
  surviving suit stickers (Quick
  Bury, Bonus Coin, Donate, Ripple/`diamondSnob`, Tell,
  Guard/`suitImmunity`) are suit-AGNOSTIC conditionals resolved through
  `conditionalSuitMatches` at the CARRIER's landing: nil = EXEMPT (no other
  alive pile — neither fires nor converts), empty = the bet failed →
  `convertStickerToCurse` (one weighted draw off the action rng via the
  "sticker" pathway — `cursePool(path:)`, Saboteur excluded by its own
  curseExclude; v7.15: every curse carries the same `curseWeight`, so a
  pathway's pool rolls uniformly — only `curseExclude` shapes it), else
  the effect fires. Pillar/Base Scout keep
  their column condition with the same conversion on failure (exempt in
  column-agnostic runs). v6.95: the Payout/Anchor COVER PUNISH is REMOVED —
  both are pure deal-end stickers; a card landing on them gains nothing
  (the `maybeCoverPunish` path and the `.coverCursed` event are deleted).
  ALL new curses are DORMANT for
  the landing that created them — `run.freshCurses` (transient, cleared at
  each guess entry, never snapshotted) makes later same-landing stages
  (Leech's toll, Trapdoor's drop) skip them; a state curse (Mute, Flatline)
  still acts as top-state immediately, the documented nuance. Durable
  campaign writes ride `.stickerConverted` →
  `convertStickerOnCard`. Heavy's old passive pile-size weight is RETIRED
  (Shrink keeps its) — Heavy is a latched sizeBonus landing effect now
  (v7.22: UN-RETIRED at +2, ♦-only — `suits: ["♦"]`).
  SAME-SAFE went LIVE in v6.86 on the RANK axis (`conditionalRankMatches`):
  the tie save is gated on another alive pile's top showing the carrier's
  rank; a carrier's missed bet converts at ANY of its landings (fatal
  included); exemption as above (and an exempt/unfed tie is NOT saved). The
  pile-top wearer still gates ties bidirectionally but never converts —
  conversions belong to the landing CARRIER. RECHARGE SHIELD and
  TAP POWER went LIVE in v6.90 on the same rank axis (fire on a match,
  convert per instance on a miss, exempt on the last pile; a fed Tap Power
  with no equipped power is a quiet no-op and persists). TWIN SPARK (the
  v6.97 rank-axis holdout) was REWORKED in v7.22 off the template: it peeks
  the next X cards, X = the other alive piles showing the carrier's rank
  (`run.peekNextCount` — the peek is a COUNT now; `revealNextActive` is the
  compat proxy), no twin = no fire, killCurse still applies. Scout
  (`revealNext`) un-retired the same batch as the plain 1-card peek.
- **Odds on the table (v7.33).** `GameEngine.callOdds()` is THE odds read
  — every playable pile's chance for each legal call off
  `visibleRankCounts()` (the histogram's census), the Assist's maths with
  the numbers kept. The rail's percentages, the per-pile tags, the
  histogram brackets, the coach and the recorded odds all read it, so they
  cannot disagree. It is empty wherever `assistSuppressed` is true.
  The Odds Assist is ON from the first climb (`CampaignState.oddsAssistMode`
  — ALWAYS / ON TAP / OFF; `Tuning.assistDefault` governs until a climb is
  won, the player's `oddsMode` pref after). The Straight-win lock is GONE.
  A pile TAP shows the card's one-line info in the REWARD ROW
  (`DealScene.showRowInfo`) and the rail's chances — the histogram is never
  covered; the full sticker text is a HOLD away (the help band).
- **Odds Assist (iOS, v6.78): ALL-BEST + legality.**
  `assistRecommendations()` returns EVERY (pile, call) pair tying the max
  survival probability — no tie-break ladder — and respects guess()'s
  legality gates (no SAME on a muted pile; magnet piles only while a
  Magnet is up). Still histogram-blind to probability modifiers by design.
  The glow is an INSET strip/frame on the card face (never past the card
  edge — stacked piles' glows must not blend).
- **Composition conditions (R3) read the FULL OWNED deck live** through
  engine hooks injected at deal start: `setCompositionHook`
  (`campaign.getRunDeckLive`) and the purse provider (`campaign.getCoins`).
  **PAUPER reads the purse ONCE, as the deal starts (v7.33)** —
  `run.purseAtStart`, taken at Start Run (lazily at the first read for a
  provider wired late), carried by the mid-deal snapshot; `purseBelow` is 5
  (was 10, read live at every landing: the median purse leaving a shop is
  3, so "broke" was most players most of the time). Flat broke = exactly 0
  at that same read. Unset provider = dormant, as before. Bare engine runs fall back to
  the deal deck + Infinite purse. Most-copied-rank ties break to the LOWEST
  rank (`mostCommonRank`); an empty full deck is always inert.
- **Daily Suit re-rolls per deal** from the deal's seeded rng at Start Run
  (a redeal mints a fresh seed → fresh suit; a resume replays → same suit).
- **On-purchase items fire inside `buyMixedSlot`** (Rank Purge purges the
  rolled rank via `purgeRankFromDeck`; Transmute re-suits it via
  `transmuteRankToSuit`) — never in-deal. Mid-deal campaign-side base effects
  persist through the "base-fired" handler (`addPurgeDiscount`,
  `removeDeckCard`, `inflictSticker`, `removeStickerInstances`); durable
  board re-ranks ride `valueApplied` → `campaign.randomizeCard` (Chorus,
  Rank Flood — same contract as Rank Setter).
- **Pricing**: Flat Purge's `value` OVERRIDES the Removal ladder in
  `removalPrice()` (flat, no multiplier/coupon); Purge Coupon cuts are
  climb-permanent, floored at the coupon's `min`. v6.93: the Coupon's cut is
  no longer flat — it's `perDiamond` per ♦-TOPPED alive pile in the base's
  column, read at fire time (so it can't fire with none showing), and the
  live current → new price preview rides `removalPrice(extraCut:)` — the
  same ladder the register charges, never naive subtraction. The data text
  is TOKEN-FREE ({current}/{new} leaked raw on the Collection and the old
  post-fire popup; both gone — the deal UI appends the computed preview).
  On the House: first
  restock per store (`storeOffer.freeReroll`) and first reshuffle per deal
  (derived from persisted `reshuffleIndex === 0` — no new checkpoint key);
  both freebies still consume their ladder rung.

### The landing-resolution order (v7.20 — the stated contract)

`GameEngine.guess()` resolves a landing in EXACTLY this order. Three
ordering bugs (Recharge Shield's bank vs the shield drain, Curse Harvest
firing on same-landing conversions, the Trapdoor bounce) came from items
rediscovering this sequence — build new items against it instead.

**Pre-draw gates** (a refused call consumes NO draw): magnet pull; blocked
calls (Mute / Higher / Lower Block); the call-shape gates (colour calls only
in Red or Black, suit calls only in Call the Suit); the Standoff refuses
Same.

**The draw**: last landing's `freshCurses` dormancy ledger expires → the
card is drawn → the draw consumes every armed tell/peek/whisper window.

**The odds (v7.33)** are read BEFORE the draw: for the player's own
higher / lower / same call, `callOdds()` gives the chance of the call made
and the best on the board. They are recorded with the tallies below
(`run.calls`, `run.lastCall`, `callSink`) and never touch the rng.

**Correctness**: strict compare per call (colour/suit calls in the Kowboy's
games) → `rawCorrect` is captured here (the call right by the RULE alone —
a ★ on either side counts; no item has acted yet) → Wild Aces → Same-Safe tie flips (rank-fed sticker, or the column
pillar) → a Joker on either side is never wrong → the sameTolerance /
landingSave pillar flips a wrong call correct (a tolerated Same is a FULL
correct Same). Then tallies and streaks; a WRONG placement resets the
carrier's Snowball X and the pile-top's Compound bank BEFORE the branches.

**The landing branches** — exactly one runs:

1. **MALFUNCTION** (a correct carrier blows its own pile): push →
   `curseTouch` → `convertKillCurses` → kill. Bypasses EVERY save.
2. **CORRECT**: the card LANDS (`board.push`) → `curseTouch` (the landed
   card's curses fire first — Shield Drain here empties the OLD charge) →
   Scout peek / Tell arm → pillar tribute → landing bonus →
   `maybeExpansionStickers` (the sticker pass: coins, snobs, suit synergies,
   buries, Snowballs, Twin Spark, scouts, RECHARGE SHIELD banks, TAP POWER
   fires) → live pillar extras → board-wide size effects → Duplicate →
   sticker tributes → sticker actions → Trapdoor (FIRST landing per deal
   only, `run.trapdoorFired`) → `.resolved` → Revive offer → the SAME block
   LAST: bank the Same Shield charge, then `fireSamePower`.
3. **WRONG + Guard** (the conditional suit save): the carrier is SAFE and
   LANDS (v7.22 — it becomes the new top and its beneficial landing
   stickers fire, like any saved landing; pre-v7.22 it returned to the
   deck). Curses and Trapdoor stay correct-only here too.
4. **WRONG + Second Wind** (roll hit): parked for consent or applied — the
   pile's top STAYS, the buried cards + the killer shuffle back; the killer
   never lands.
5. **WRONG + Same Shield charged** (the LAST-priority backstop): the shield
   DRAINS → the card LANDS → `fireSavedLandingStickers` (the beneficial
   landing set in the same relative order as branch 2 — so Recharge Shield
   re-banks HERE, after the drain) → `.sameSaved`. Curses and Trapdoor stay
   correct-only, saved or not.
6. **WRONG, no save** → `applyPileDeath`: the killer shows as the pile's
   final top → `convertKillCurses` (the ONE kill→curse trigger) → kill →
   Final Cut / Last Rites / Death Bounty → `.resolved`.

The two invariants every new effect must respect:

- **Saves resolve BEFORE landing stickers.** A sticker can never
  retroactively save the pile its card just killed: an uncharged shield +
  a wrong landing is a death even if the carrier wears Recharge Shield
  (the sticker converts under the kill→curse rule instead); a charged
  shield + a wrong landing drains to save, and only THEN does the sticker
  re-bank. Pinned in `V720BatchTests`.
- **A conversion is DORMANT for the landing that created it.** Everything
  `convertKillCurses` mints lands in `run.freshCurses`, and later
  same-landing stages (Leech's toll, Trapdoor's drop, the Curse Harvest
  pillar) skip fresh curses — a cursed departure is not a cursed landing.
  A state curse (Mute, Flatline) still acts as top-state immediately.

Within each branch the branch's OWN terminal event (`.resolved` /
`.sameSaved`) fires AFTER that branch's sticker and coin effects — the UI's
per-landing batching depends on it; never move an effect past the terminal
event or the event ahead of the effects.

**Peek outranks Reveal (v7.30).** When a peek (Scout, a peek pillar/base,
Twin Spark's X-peek, a base's running reveal-next window) and a Reveal-3
(Revealer, Diamond Reveal, Deep Reveal) would both be live after one
landing, the player sees the PEEK and never the three-card row:
`fireReveal3` does not fire while a peek is showing, and the landing's end
(`reconcilePeekAndReveal`, after every branch) drops a reveal that fired
before the card's own peek armed. `revealedDeckCards()` is empty under a
peek, and DealController reads the peek first. The reveal's recT still
counts the fire — only its display state goes. Pinned in `V730BatchTests`.

### Feedback order, glows, motion and sound (v7.35)

- **Effects wait for the landing.** `guess()` refreshes on release (input
  never waits on animation), but anything the LANDING causes runs behind
  the draw flight: route it through `afterLanding { }` (the deck panel,
  the reward line) or `animQueue.add(priority: 1)` (Pillar pulses, coin
  popups via `coinGain`, floats). Never fire a landing effect
  synchronously from the event handler. In-deal coins fly to the REWARD
  line (where they are counted), which ticks on arrival.
- **At most two kinds of glow pulse at once** (`GlowBudget`, BoardFX.swift):
  selection ring > Tell chip > peek halo > Odds Assist > ready-Base light >
  Pillar target. A new always-on loop on the deal board registers with a
  rank (`GlowBudget.register(node, rank:, steady:, key:)`) — the rest hold
  steady, they do not vanish.
- **`reduceMotion` is MOTION only**: the iOS setting (or the autoplay
  harness). It never answers a prompt and never mutes a cue — that is
  `autoResolve`, the autoplay harness alone.
- **DEAL SPEED** (`Pace`): the deal scene's SpriteKit `speed`, plus
  `Pace.t()` on the deal-end wall-clock waits. A new wall-clock wait in a
  deal goes through `Pace.t`.
- **Haptics go through `Feel`** (one Settings switch) — never a raw
  UIFeedbackGenerator.
- **The music bed** (`Sound.setBed`): one 12s loop rendered as three
  sample-locked layers by the cue synth; only volumes move. The flow sets
  the state per screen (`GameFlowController.syncBed`): `.calm` map / shop /
  menus, `.deal`, `.tense` (a boss, the last pile), `.thin` under any
  overlay. MUSIC and SOUND FX are separate 0–5 levels; SOUND OFF mutes both.

### Debug

- **The review switchboard (v7.34)** sits at the top of the 🐞 panel:
  one row per `DesignFlag` (changes, then cuts), the Odds Assist mode, the
  opening floor's scope, REPLAY THE COACH, the Kowboy node-rate slider and
  the door to `PriceEditorViewController` (every active item by class: a
  price stepper and a tier chip writing `Tuning` overrides; RESET ALL TO
  DATA FILE). A new review-style change gets a `DesignFlag` and appears
  there automatically — never a one-off debug pref.

- The 🐞 entry is hidden unless debug access is on (`?debug`, or 7 quick taps
  on the build footer). The debug event log is a capped ring buffer rendering
  only the newest 50 — unbounded log rendering was a measured store-lag cause.
- **iOS: `recT` is the item-fire chokepoint** (v6.55). Every pillar/sticker/
  base/Same-Power/curse that fires must recT — it feeds telemetry AND the
  debug event log (name, effect, and the `fireContext` trigger line set at
  each action entry). A new fire path without recT is invisible on-device.
  **Every %-chance roll goes through `rollChance`** (v6.57): it consumes the
  same single rng draw the inline `rng.next() < chance` made, emits the
  structured `.rollResult` (hit AND miss) for the UI's roll indicators, and
  logs "rolled, missed" on a miss. Never add a bare inline chance roll.
  **Gambler's flip rolls ONCE per column at Start Run** and memoizes on
  `run.gamblerFlips` (web) / `RunState.gamblerFlips` (iOS, snapshot
  round-tripped): every payout read — mid-deal HUD projections included — is
  pure, so a projection can never disagree with the deal end, and no read
  consumes the action-stream rng.
- **iOS: mid-deal player choices use the parked-pending pattern** (v6.55):
  the engine parks (`pendingRipple`/`pendingSecondWind`/`pendingPowerShuffle`
  on RunState, snapshot round-tripped), the UI answers via PromptBar
  (`answer*` methods). Never apply a consent-gated effect inline in the guess
  path. The `*NeedsConsent` flags default false so web-parity fixtures keep
  replaying the auto behavior. A parked Second Wind emits `.secondWindOffer`
  (the drawn killer + recycle count) as the guess's only terminal event and
  defers `evaluateEnd` to `answerSecondWind` — the draw visibly precedes the
  prompt, and the held-out killer can otherwise fake an empty-deck win.
  v6.93: the save is the PHOENIX shape — the pile's TOP card STAYS, only the
  buried cards + the never-landed killer shuffle back into the deck (no
  fresh top is dealt); `recycleCount` counts the cards returning (buried +
  killer), not the staying top.
- **Saved landings fire landing stickers** (v6.57): a wrong guess saved by the
  Same-Charge backstop still LANDS the card (it becomes the new top), so its
  beneficial landing stickers fire (`fireSavedLandingStickers`). Curses and
  Trapdoor stay correct-only (the v6.52/53 fatal-landing audit stands), as do
  PILLAR landing effects. Guard returns and Second Wind recycles never land
  the card, so nothing fires there.
## Also

- Storage keys use the `ninelives.*` prefix only (the native bridge mirrors
  just that prefix to Capacitor Preferences).
- All user-facing strings rendered into HTML go through `escHtml`.
- Debug: `?debug` URL param (or triple-tap the title) opens the debug panel.
- Deploy: `.github/workflows/pages.yml` publishes to GitHub Pages on push to
  the live branch — the root site always rebuilds from the live branch.
