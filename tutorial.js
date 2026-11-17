/* ============================================================================
   NINELIVES TUTORIAL DATA — the single hand-editable source for every
   first-run tutorial bubble (Zen-first flow).

   New players learn the CORE MECHANICS ONLY, inside their first Zen deal:
   survive the piles, swipe to guess, the deck draws, ties kill unless you
   call Same, Ace is high, and the histogram. No campaign concepts here (no
   map, shops, stickers, decks) — those are met in the run itself. When the
   last bubble is dismissed the tour stamps ninelives.pref.tutorial2 and the
   player simply keeps playing Zen; the campaign unlocks on the menu after
   this tutorial plus a first Zen session (see index.html, maybeUnlockCampaign).

   Edit this file to reword the tour: bubble copy, button labels, and the
   anchor each bubble points at live HERE. The game logic (in index.html)
   owns everything else — when each group fires and what a step rings — so
   this file can reword any bubble but never add, remove, or reorder one.

   WRITER MARKUP (inside every `text`):
     *asterisks*   the pink BOLD words in a bubble
     newlines      a literal line break in the string (\n) is a real line
                   break in the bubble
   The game escapes the raw text FIRST and only then applies the markup, so
   nothing written here can inject HTML. Placeholders ({likeThis}) are NOT
   supported in this flow — the validator rejects them loudly.

   Shape of a step (each groups.<key> entry):
     anchor       WHICH on-screen element the bubble points at (ring + arrow)
                  — one of the game's anchor keys below. Omit it for a
                  centered, arrow-less bubble. Unknown keys fail loudly at
                  load and the tour bows out rather than soft-locking.
                    dealBoard       the board of piles
                    dealPile        a living pile
                    dealPileFirst   PILE 1 specifically (the guided 3 → Ace)
                    dealRailUp      the ▲ higher button on the left rail
                    dealDeckChar    the deck character in the corner
                    sameShield      the Same-shield chip in the HUD
                    dealHistogram   the deck-composition histogram band
                    pileCount       pile 1's card-count badge
     text         the bubble copy (markup above)
     button       the advance button's label — omit for "Next"
     advance      HOW the step dismisses (the choreography knob):
                    "next"    (default) the button
                    "tapPile" the player taps pile 1
                    "higher"  the player taps the ▲ rail button
                    "guess"   the player resolves any guess
                    "swipe"   the player swipe-guesses
                  Event-gated steps show no button; taps outside the ringed
                  anchor are swallowed while "tapPile"/"higher" wait.
     wait         hold this bubble back until N more guesses have resolved
                  since the previous bubble dismissed (free play between).
     orWrong      with `wait`: the FIRST WRONG guess also releases it.

   THE TOUR AT A GLANCE (all choreography in index.html):
   - groups.deal fires on the guided first Zen deal, as its board appears.
     Guessing is never gated — the player may simply play through the tips;
     the first resolved guess steps any lingering bubble aside (unstamped,
     so the tour offers itself again next deal).
   - Every bubble carries a small "Skip tips" link. Skip ends the tour
     instantly and stamps it seen (ninelives.pref.tutorial2), same as
     completing it.
   - groups.zenEnd fires ONCE, when that first guided deal ends — one
     passive line naming what just unlocked. No prompt to leave; free Zen
     play continues for as long as the player likes.

   Malformed entries do NOT silently disappear: the game validates this file
   on load and fails loudly in the console naming the offending group/step.

   THE EDITING RULE THAT MATTERS MORE THAN THE REST:
   - Keep each text on ONE line between its double quotes; type \n for a line
     break; never type a bare double-quote inside the text. A broken quote or
     comma is a JavaScript syntax error the validator can't catch — the whole
     game stops loading until it's fixed.
============================================================================ */
"use strict";

const NINELIVES_TUTORIAL = {

  groups: {

    // The guided first Zen deal: a scripted opening (a 3 waits on pile 1 and
    // an Ace sits on top of the deck), then milestone tips between stretches
    // of free play.
    deal: [
      { anchor: "dealBoard",
        text: "The easiest game ever! Just pick a pile and guess if the next card dealt will be *higher* or *lower* than the card shown." },
      { anchor: "dealPileFirst", advance: "tapPile",
        text: "Tap the *3*." },
      { anchor: "dealRailUp", advance: "higher",
        text: "Tap the *higher* button to guess that the next card will be higher than this 3." },
      { anchor: "dealPileFirst",
        text: "You guessed correctly. *Aces are high* and *2s are low*." },
      { advance: "guess",
        text: "Pick another pile and make a *new guess*." },
      { anchor: "dealDeckChar",
        text: "Cards are drawn from *this deck*. The number on the deck is how many cards remain." },
      // The wait cadence is budgeted against EASY's whole deal: 26 cards − 7
      // dealt = 19 draws, and the scripted opening spends 2. These waits sum
      // to 14, so the tour lands its GO with draws to spare — at 3s across
      // the board it overran the deck and the WIN presentation fired under
      // the last bubble.
      { wait: 4, orWrong: true,
        text: "If you make a wrong guess, the *pile is killed*. Your goal is to get through the *entire deck* before all your piles are killed." },
      { wait: 2, anchor: "dealHistogram",
        text: "This graph tells you how many cards of each rank *remain*. You can *tap* on a rank for more information." },
      { wait: 2, anchor: "sameShield",
        text: "You can make a *Same* guess too! A correct Same guess charges this *Same Shield*, protecting a pile from the next wrong guess." },
      { wait: 2, advance: "swipe",
        text: "You can also *swipe* on piles instead of tapping.\nSwipe *up* to guess higher\nSwipe *down* to guess lower\nSwipe *to the side* to guess same" },
    ],

    // That first guided deal just ended: one passive line, then free play.
    zenEnd: [
      { button: "Let's play",
        text: "That's it. *Good luck!*" },
    ],

  },

  /* --------------------------------------------------------------------
     MAP HINTS — the scroll-past lines at the very bottom of the map.
     Edit freely: any mix of flavor and real tips. Exactly ONE line shows per
     climb, picked from the run seed (v6.74 — a new climb deals a new line).
     Keep each under ~90 chars so it fits the map's width without wrapping.
  -------------------------------------------------------------------- */
  mapHints: [
    "Up is home.",
    "Calling Same on a Joker always lands. It banks the Same shield AND fires your Same-Power.",
    "Mama's waiting at the top.",
    "A correct Same banks a shield that saves a pile from death. It never stacks, so spend it.",
    "Nothing down here but felt.",
    "Ties kill on Higher or Lower. Call Same, or carry a Same-Safe.",
    "Anchor a tiny pile and it stops dragging your payout down.",
    "Pinky believes in you.",
    "Restocks climb in price within a shop visit. Next shop, fresh price.",
    "Bosses always deal your whole deck. Keep it lean.",
    "Hold the histogram and drag. It counts how many cards are higher, lower, or same.",
    "Fan mode spreads a pile so you can see every card in it.",
    "Check the log in the menu to see which items fired recently.",
    "Hold anything (a card, a node, a shop item) and it tells you what it does.",
    "Cards can only carry up to three stickers.",
  ],

  /* --------------------------------------------------------------------
     THE COACH (v7.33) — the first climb IS the tutorial: the deck
     character talks the player through their first three calls, using the
     live numbers on the board. One entry per coached call; `idle` shows
     before a pile is picked, `selected` once one is.
     TOKENS (replaced live, only here and in `voice`):
       {card}   the selected pile's top card ("7♥")
       {lo} {hi} cards left UNDER / OVER that card
       {call}   that pile's best call ("▼ LOWER")
       {p}      its chance ("56%")
       {best}   the safest top card on the whole board ("Q♥")
       {bestCall} {bestP}   the call on it and its chance
     Keep each under ~130 characters: the coach panel holds three lines.
  -------------------------------------------------------------------- */
  coach: [
    { idle: "The white bars up top are the cards still to come. Tap a pile and I'll count them with you.",
      selected: "{lo} bars sit under your {card}, {hi} over it. {call} is {p}. Swipe the card that way, or tap the arrow." },
    { idle: "You pick the pile too. Right now {best} is the safest card out there: {bestCall} is {bestP}.",
      selected: "{call} on {card} is {p}. The safest card out there is {best}: {bestCall} is {bestP}." },
    { idle: "A tie kills the pile unless you called ＝ SAME. Watch for a bar that matches a top card.",
      selected: "{call} on {card} is {p}. A tie kills unless you called ＝ SAME. Check its bar before you swipe." },
  ],

  /* --------------------------------------------------------------------
     TIERS (v7.33) — the line under each tier button on deck select.
  -------------------------------------------------------------------- */
  tiers: {
    regular: "Wild cards join as you climb",
    legendary: "No Jokers. No safety net.",
  },

  /* --------------------------------------------------------------------
     DECKS (v7.33) — each deck's RULE CARD on deck select (`start`, `twist`;
     the record row is computed) and its VOICE: one-line barks beside the
     portrait, a few per deal, plus the lines on the end screens.
     Keep every voice line under ~44 characters (one line at 18pt).
     Every list needs at least one line; one is picked per bark.
       select        the bubble on deck select
       dealStart     a deal opens
       sure          a 100% call is sitting on the board ({best} allowed)
       longShot      took the best call under 50% and it landed
       badCallWon    called against the odds and got away with it
       badCallLost   called against the odds and lost the pile
       rightCallLost took the odds and the deck said no
       streak        four right calls with the odds in a row
       lastPile      one pile left
       win           the climb is won
       loss          game over on a call against the odds
       lossUnlucky   game over on a sound call
       lossOther     game over some other way
  -------------------------------------------------------------------- */
  decks: {
    pink: {
      start: "13 cards, one of each rank",
      twist: "The plain game. Learn the count here.",
      voice: {
        select: ["Home's up there somewhere."],
        dealStart: ["Count the bars with me.", "Okay. Deep breath."],
        sure: ["{best} can't miss. Look at the bars."],
        longShot: ["That was thin. We made it!"],
        badCallWon: ["Phew. The bars said the other way."],
        badCallLost: ["The bars said the other way."],
        rightCallLost: ["Right call. The deck said no.", "That was the smart one. Bad card."],
        streak: ["You're reading it. Keep going."],
        lastPile: ["One pile. Slow down and count."],
        win: ["We're home. We're really home."],
        loss: ["I flinched too."],
        lossUnlucky: ["You called it right. Again?"],
        lossOther: ["That wasn't on you."],
      },
    },
    mamma: {
      start: "13 hearts, 2 through Ace",
      twist: "Each stage brings one new suit: ♦, then ♣, then ♠.",
      voice: {
        select: ["I'm coming, baby. Deal."],
        dealStart: ["Eyes on the bars, sugar.", "One pile at a time."],
        sure: ["{best} is a sure thing. Take it."],
        longShot: ["Mamma didn't raise no coward."],
        badCallWon: ["Luck. Don't lean on it."],
        badCallLost: ["You knew better than that."],
        rightCallLost: ["Right call. Cards don't owe you."],
        streak: ["Now you're cooking."],
        lastPile: ["Last pile. Mind it."],
        win: ["There's my Pinky."],
        loss: ["Count first, sugar. Then call."],
        lossUnlucky: ["Nothing wrong with that call."],
        lossOther: ["Well. That's cards."],
      },
    },
    blubbery: {
      start: "13 cards, one of each rank",
      twist: "Each deal plays 2, 3 or 4 suits. Bosses play them all.",
      voice: {
        select: ["The tide picks the suits."],
        dealStart: ["Calm water. Count slow.", "Mind which suits swim today."],
        sure: ["{best} runs deep. Certain."],
        longShot: ["Against the current, and through."],
        badCallWon: ["A kind tide. This once."],
        badCallLost: ["You swam against the count."],
        rightCallLost: ["Good heading. Rough sea."],
        streak: ["Steady as she goes."],
        lastPile: ["One pile above water."],
        win: ["Land. Imagine that."],
        loss: ["The count was there to read."],
        lossUnlucky: ["True course. The sea said no."],
        lossOther: ["Deep water takes what it takes."],
      },
    },
    slyrex: {
      start: "Six 2s, six Aces, one 8",
      twist: "Half the cards he picks up arrive as a 2 or an Ace.",
      voice: {
        select: ["All teeth, no middle."],
        dealStart: ["Twos and Aces. Easy money.", "Mind the pairs. They bite."],
        sure: ["{best}. Free meal."],
        longShot: ["Stole that one."],
        badCallWon: ["Sloppy. Tasty, but sloppy."],
        badCallLost: ["You fed the wrong end."],
        rightCallLost: ["Right bite. Bone in it."],
        streak: ["Now that's a feeding."],
        lastPile: ["One pile. Guard the kill."],
        win: ["Top of the food chain."],
        loss: ["Greedy call. Bad call."],
        lossUnlucky: ["Clean call. Rotten card."],
        lossOther: ["Something bigger got us."],
      },
    },
    garden: {
      start: "13 cards, every one stickered",
      twist: "No Pillars. No Bases. Every new card arrives stickered.",
      voice: {
        select: ["Do mind the roses."],
        dealStart: ["Shall we? Count first.", "A tidy bed. Let's keep it so."],
        sure: ["{best} is quite certain."],
        longShot: ["Audacious. I approve."],
        badCallWon: ["Fortunate. Not advisable."],
        badCallLost: ["The count said otherwise."],
        rightCallLost: ["Correct, and still frostbitten."],
        streak: ["Splendid. Do go on."],
        lastPile: ["One bed left. Tread lightly."],
        win: ["In full bloom."],
        loss: ["One reads the bars first."],
        lossUnlucky: ["Impeccably called. Pity."],
        lossOther: ["Weeds. One can't help weeds."],
      },
    },
    rocko: {
      start: "13 cards and a starting loadout",
      twist: "Stickers don't stick. None, ever.",
      voice: {
        select: ["No stickers. Just us."],
        dealStart: ["Sniff the bars first.", "Alright. Dig in."],
        sure: ["{best}. Sure as dinner."],
        longShot: ["Ha! Got it anyway."],
        badCallWon: ["Lucky dog."],
        badCallLost: ["Wrong tree."],
        rightCallLost: ["Good call. Bad bone."],
        streak: ["Good nose. Keep on."],
        lastPile: ["One pile. Guard it."],
        win: ["Good climb. Good dog."],
        loss: ["Barked up the wrong one."],
        lossUnlucky: ["Right tree. Empty."],
        lossOther: ["Didn't see that coming."],
      },
    },
  },
};
