import XCTest
@testable import GameCore

/// TIER 1 scenario generators — STICKERS. One generator per behavior kind,
/// parameterized by the item's OWN knobs (the numbers its help text quotes).
enum IVStickers {

    static let data = GameData.shared

    /// A landing scenario family: `sticker` rides the DRAWN card (or the pile
    /// top when `onTop`), a correct HIGHER guess fires the landing. Returns
    /// trigger + last-card-in-deck edge + must-not-fire (no sticker).

    /// v7.23: build a deal WITHOUT the harness's post-startRun rebuild (the
    /// deal-start commons override mutates the deal's LiveCards; the rebuild
    /// would wipe it). Carrier found wherever the deal put it.
    static func dealStartEngine(_ specs: [CardSpec], piles: Int = 3) -> GameEngine {
        let e = GameEngine(deckSpecs: specs, pileCount: piles,
                           runConfig: RunConfig(cols: Array(repeating: 1, count: piles)))
        e.start(seedOverride: 7)
        e.startRun(pillars: Array(repeating: nil, count: piles),
                   bases: Array(repeating: nil, count: piles), samePower: .some(nil))
        return e
    }
    static func cardAnywhere(_ e: GameEngine, _ id: Int) -> LiveCard? {
        e.deck.peekAll().first { $0.id == id } ?? e.board.piles.flatMap(\.cards).first { $0.id == id }
    }
    /// v7.29: the Commons pair rewrite their carrier on the CAMPAIGN card
    /// when the deck changes (the deck-change hook), never at deal start —
    /// so a deal's specs are what the campaign hands over. Run the specs
    /// through a campaign so the hook has fired, then deal them.
    static func commonsDealt(_ specs: [CardSpec]) -> [CardSpec] {
        let c = CampaignState(store: MemoryStore())
        c.baseDeck = specs
        c.ownedIds = specs.map(\.id)
        return c.ownedIds.compactMap { id in c.baseDeck.first { $0.id == id } }
    }

    static func landingFamily(_ def: ItemDef, onTop: Bool = false,
                              topRank: Int = 5, drawnRank: Int = 9,
                              topSuit: String = "♠", drawnSuit: String = "♠",
                              boardTops: [CardSpec?]? = nil,
                              allowed: IV.Allowed,
                              expect: @escaping (GameEngine, IV.Frame, String) -> Void,
                              expectNoFire: @escaping (GameEngine, IV.Frame, String) -> Void,
                              expectEdge: ((GameEngine, IV.Frame, String) -> Void)? = nil)
        -> [IV.Scenario] {
        let sid = def.id
        func tops(_ withSticker: Bool) -> [CardSpec?] {
            var t = boardTops ?? [IV.spec(1, topRank, topSuit), IV.spec(2, 6), IV.spec(3, 6)]
            if onTop, withSticker, let first = t[0] {
                t[0] = IV.spec(first.id, first.currentRank, first.suit, [sid])
            }
            return t
        }
        func drawn(_ withSticker: Bool) -> CardSpec {
            IV.spec(50, drawnRank, drawnSuit, (!onTop && withSticker) ? [sid] : [])
        }
        let fire: (GameEngine) -> Void = { $0.guess(0, .higher) }
        return [
            IV.Scenario("trigger", allowed: allowed.union([.guesses, .deck, .board]),
                        build: { IV.engine(tops: tops(true), deckOrder: [drawn(true), IV.spec(51, 2)]) },
                        fire: fire, expect: expect),
            IV.Scenario("edge-lastCard", allowed: allowed.union([.guesses, .deck, .board]),
                        build: { IV.engine(tops: tops(true), deckOrder: [drawn(true)]) },
                        fire: fire, expect: expectEdge ?? expect, skipSnapshot: true),
            IV.Scenario("mustNotFire", allowed: [.guesses, .deck, .board],
                        build: { IV.engine(tops: tops(false), deckOrder: [drawn(false), IV.spec(51, 2)]) },
                        fire: fire, expect: expectNoFire),
        ]
    }

    /// v7.07 THE KILL→CURSE RULE, per sticker: the carrier lands WRONG and
    /// its pile dies — the sticker converts to ONE curse, buried with it.
    static func killConverts(_ def: ItemDef, samePower: String? = nil) -> IV.Scenario {
        IV.Scenario("edge-killConverts", allowed: [.guesses, .deck, .board, .deaths],
            build: { IV.engine(tops: [IV.spec(1, 5, "♠"), IV.spec(2, 6, "♥"), IV.spec(3, 7, "♦")],
                               deckOrder: [IV.spec(50, 3, "♠", [def.id]), IV.spec(51, 4)],
                               samePower: samePower) },
            fire: { $0.guess(0, .higher) },   // 3 on 5: wrong — no Guard match, no charge → dies
            expect: { e, _, c in
                XCTAssertFalse(e.board.isActive(0), "\(c): the carrier killed its pile")
                let buried = e.board.piles[0].cards.last!
                XCTAssertFalse(buried.stickers.contains { $0.type == def.id }, "\(c): kill → converted")
                XCTAssertEqual(buried.stickers.filter { data.stickerTypes.get($0.type)?.cursed == true }.count, 1,
                               "\(c): exactly ONE curse took its place")
            })
    }

    // swiftlint:disable:next cyclomatic_complexity function_body_length
    static func scenarios(for def: ItemDef) -> [IV.Scenario]? {
        let v = def.value
        switch def.behavior {

        case "gainCoin":
            // v7.07 UNCONDITIONAL: a flat +value per instance on any landing
            // (the v6.85 per-matching-top scaling retired with its condition).
            return landingFamily(def, allowed: .coins,
                expect: { e, f, c in
                    XCTAssertEqual(e.run.bonusCoins, f.bonusCoins + v, "\(c): +\(v), flat")
                },
                expectNoFire: { e, f, c in
                    XCTAssertEqual(e.run.bonusCoins, f.bonusCoins, "\(c): no sticker, no coins")
                })
                + [IV.Scenario("trigger-noMatchStillPays", allowed: [.guesses, .deck, .board, .coins],
                    build: { IV.engine(tops: [IV.spec(1, 5, "♠"), IV.spec(2, 6, "♦"), IV.spec(3, 6, "♣")],
                                       deckOrder: [IV.spec(50, 9, "♥", [def.id]), IV.spec(51, 2)]) },
                    fire: { $0.guess(0, .higher) },
                    expect: { e, f, c in
                        XCTAssertEqual(e.run.bonusCoins, f.bonusCoins + v, "\(c): no suit match needed any more")
                        XCTAssertTrue(e.board.top(0)!.stickers.contains { $0.type == def.id },
                                      "\(c): …and the sticker stays (no condition, no conversion)")
                    }),
                   killConverts(def)]

        case "extraCoin", "deathBounty", "compound":
            // extraCoin: end-of-deal coin units (board read); deathBounty:
            // pays on pile DEATH; compound: pays per lifetime correct.
            if def.behavior == "extraCoin" {
                return [
                    IV.Scenario("trigger", allowed: [],
                        build: { IV.engine(tops: [IV.spec(1, 5, "♠", ["extraCoin"]), IV.spec(2, 6), IV.spec(3, 6)],
                                           deckOrder: [IV.spec(50, 9)]) },
                        fire: { _ in },
                        expect: { e, _, c in
                            XCTAssertEqual(e.board.extraCoinUnits(), Int(max(1, v)),
                                           "\(c): the board counts its coin units")
                        }),
                    IV.Scenario("edge-deadPileDoesNotCount", allowed: [],
                        build: { IV.engine(tops: [nil, IV.spec(2, 6), IV.spec(3, 6)],
                                           deckOrder: [IV.spec(50, 9, "♠", ["extraCoin"])]) },
                        fire: { _ in },
                        expect: { e, _, c in
                            XCTAssertEqual(e.board.extraCoinUnits(), 0, "\(c): dead piles pay nothing")
                        }),
                    IV.Scenario("mustNotFire", allowed: [],
                        build: { IV.engine(tops: [IV.spec(1, 5), IV.spec(2, 6), IV.spec(3, 6)],
                                           deckOrder: [IV.spec(50, 9)]) },
                        fire: { _ in },
                        expect: { e, _, c in XCTAssertEqual(e.board.extraCoinUnits(), 0, "\(c)") }),
                ]
            }
            if def.behavior == "deathBounty" {
                return [
                    IV.Scenario("trigger-onDeath", allowed: [.coins, .guesses, .deck, .board, .deaths],
                        build: { IV.engine(tops: [IV.spec(1, 9), IV.spec(2, 6), IV.spec(3, 6)],
                                           deckOrder: [IV.spec(50, 2, "♠", ["deathBounty"]), IV.spec(51, 3)]) },
                        fire: { $0.guess(0, .higher) },   // 2 < 9: wrong → pile dies
                        expect: { e, f, c in
                            XCTAssertFalse(e.board.isActive(0), "\(c): the pile died")
                            XCTAssertEqual(e.run.bonusCoins, f.bonusCoins + v,
                                           "\(c): the killing card pays its bounty")
                        }),
                    IV.Scenario("edge-safeLandingPaysNothing", allowed: [.guesses, .deck, .board],
                        build: { IV.engine(tops: [IV.spec(1, 5), IV.spec(2, 6), IV.spec(3, 6)],
                                           deckOrder: [IV.spec(50, 9, "♠", ["deathBounty"]), IV.spec(51, 3)]) },
                        fire: { $0.guess(0, .higher) },
                        expect: { e, f, c in
                            XCTAssertEqual(e.run.bonusCoins, f.bonusCoins, "\(c): no death, no bounty")
                        }),
                    IV.Scenario("mustNotFire", allowed: [.guesses, .deck, .board, .deaths],
                        build: { IV.engine(tops: [IV.spec(1, 9), IV.spec(2, 6), IV.spec(3, 6)],
                                           deckOrder: [IV.spec(50, 2), IV.spec(51, 3)]) },
                        fire: { $0.guess(0, .higher) },
                        expect: { e, f, c in
                            XCTAssertEqual(e.run.bonusCoins, f.bonusCoins, "\(c): plain death pays nothing")
                        }),
                ]
            }
            // compound
            let step = def.num("step", 1)
            return [
                IV.Scenario("trigger-secondCorrectPays", allowed: [.coins, .guesses, .deck, .board],
                    build: {
                        let e = IV.engine(tops: [IV.spec(1, 5, "♠", ["compound"]), IV.spec(2, 6), IV.spec(3, 6)],
                                          deckOrder: [IV.spec(50, 9), IV.spec(51, 2)])
                        e.board.top(0)!.compoundHits = 1   // one lifetime correct already
                        return e
                    },
                    fire: { $0.guess(0, .higher) },
                    expect: { e, f, c in
                        XCTAssertEqual(e.run.bonusCoins, f.bonusCoins + step,
                                       "\(c): hit #2 pays (hits-1) x step")
                        XCTAssertEqual(e.run.compoundUpdates[1], 2, "\(c): the counter persists")
                    }),
                IV.Scenario("edge-firstHitPaysZero", allowed: [.guesses, .deck, .board],
                    build: { IV.engine(tops: [IV.spec(1, 5, "♠", ["compound"]), IV.spec(2, 6), IV.spec(3, 6)],
                                       deckOrder: [IV.spec(50, 9), IV.spec(51, 2)]) },
                    fire: { $0.guess(0, .higher) },
                    expect: { e, f, c in
                        XCTAssertEqual(e.run.bonusCoins, f.bonusCoins, "\(c): the first use pays +0")
                    }),
                IV.Scenario("mustNotFire-wrongGuess", allowed: [.guesses, .deck, .board, .deaths],
                    build: { IV.engine(tops: [IV.spec(1, 5, "♠", ["compound"]), IV.spec(2, 6), IV.spec(3, 6)],
                                       deckOrder: [IV.spec(50, 2), IV.spec(51, 3)]) },
                    fire: { $0.guess(0, .higher) },
                    expect: { e, f, c in
                        XCTAssertEqual(e.run.bonusCoins, f.bonusCoins, "\(c): a wrong guess grows nothing")
                    }),
                // v6.51: a wrong guess AGAINST the carrier spends its bank.
                IV.Scenario("edge-wrongGuessResetsTheBank", allowed: [.guesses, .deck, .board, .deaths],
                    build: {
                        let e = IV.engine(tops: [IV.spec(1, 5, "♠", ["compound"]), IV.spec(2, 6), IV.spec(3, 6)],
                                          deckOrder: [IV.spec(50, 2), IV.spec(51, 3)])
                        e.board.top(0)!.compoundHits = 3   // a banked streak
                        return e
                    },
                    fire: { $0.guess(0, .higher) },   // 2 < 5: wrong against the carrier
                    expect: { e, _, c in
                        XCTAssertEqual(e.board.piles[0].cards.first(where: { $0.id == 1 })?.compoundHits, 0,
                                       "\(c): the bank resets to 0 on a wrong guess")
                        XCTAssertEqual(e.run.compoundUpdates[1], 0,
                                       "\(c): the reset is recorded for write-back")
                    }),
            ]

        case "collector":
            let unit = def.num("value", 1) == 0 ? 1 : v
            return landingFamily(def, boardTops: [IV.spec(1, 5), IV.spec(2, 6), IV.spec(3, 6)],
                allowed: .coins,
                expect: { e, f, c in
                    // Collector alone: 0 other stickers → +0. Assert the exact contract.
                    XCTAssertEqual(e.run.bonusCoins, f.bonusCoins, "\(c): alone it pays 0")
                    _ = unit
                },
                expectNoFire: { e, f, c in XCTAssertEqual(e.run.bonusCoins, f.bonusCoins, "\(c)") })
                + [IV.Scenario("trigger-withCompanions", allowed: [.coins, .guesses, .deck, .board],
                    build: { IV.engine(tops: [IV.spec(1, 5), IV.spec(2, 6), IV.spec(3, 6)],
                                       deckOrder: [IV.spec(50, 9, "♠", ["collector", "tieSafe", "tell"]),
                                                   IV.spec(51, 2)]) },
                    fire: { $0.guess(0, .higher) },
                    expect: { e, f, c in
                        XCTAssertEqual(e.run.bonusCoins, f.bonusCoins + unit * 2,
                                       "\(c): +\(unit) per OTHER sticker on the card (2)")
                    })]

        case "tributeCoin":   // Leech
            return landingFamily(def, allowed: .coins,
                expect: { e, f, c in
                    XCTAssertEqual(e.run.bonusCoins, f.bonusCoins - v, "\(c): -\(v) coins on landing")
                },
                expectNoFire: { e, f, c in XCTAssertEqual(e.run.bonusCoins, f.bonusCoins, "\(c)") })

        case "deepPockets":
            let per = def.num("per", 10)
            return [
                IV.Scenario("trigger-20cards", allowed: [.coins, .guesses, .deck, .board],
                    build: {
                        var deck: [CardSpec] = [IV.spec(50, 9, "♠", ["deepPockets"])]
                        for i in 0..<20 { deck.append(IV.spec(60 + i, 2 + (i % 8))) }
                        return IV.engine(tops: [IV.spec(1, 5), IV.spec(2, 6), IV.spec(3, 6)], deckOrder: deck)
                    },
                    fire: { $0.guess(0, .higher) },
                    expect: { e, f, c in
                        XCTAssertEqual(e.run.bonusCoins, f.bonusCoins + (20.0 / per).rounded(.down),
                                       "\(c): +1 per \(Int(per)) cards left (20 left after the draw)")
                    }),
                IV.Scenario("edge-thinDeckPaysZero", allowed: [.guesses, .deck, .board],
                    build: { IV.engine(tops: [IV.spec(1, 5), IV.spec(2, 6), IV.spec(3, 6)],
                                       deckOrder: [IV.spec(50, 9, "♠", ["deepPockets"]), IV.spec(51, 2)]) },
                    fire: { $0.guess(0, .higher) },
                    expect: { e, f, c in
                        XCTAssertEqual(e.run.bonusCoins, f.bonusCoins, "\(c): 1 card left < \(Int(per)) pays 0")
                    }),
                IV.Scenario("mustNotFire", allowed: [.guesses, .deck, .board],
                    build: {
                        var deck: [CardSpec] = [IV.spec(50, 9)]
                        for i in 0..<20 { deck.append(IV.spec(60 + i, 2 + (i % 8))) }
                        return IV.engine(tops: [IV.spec(1, 5), IV.spec(2, 6), IV.spec(3, 6)], deckOrder: deck)
                    },
                    fire: { $0.guess(0, .higher) },
                    expect: { e, f, c in XCTAssertEqual(e.run.bonusCoins, f.bonusCoins, "\(c)") }),
            ]

        case "looseChange":
            let maxV = Double(def.int("max", 3))
            return landingFamily(def, allowed: .coins,
                expect: { e, f, c in
                    let d = e.run.bonusCoins - f.bonusCoins
                    XCTAssertTrue(d >= 0 && d <= maxV, "\(c): pays 0-\(Int(maxV)), paid \(d)")
                },
                expectNoFire: { e, f, c in XCTAssertEqual(e.run.bonusCoins, f.bonusCoins, "\(c)") })

        case "heartChoir":
            return landingFamily(def,
                boardTops: [IV.spec(1, 5), IV.spec(2, 6, "♥"), IV.spec(3, 6, "♥")],
                allowed: .coins,
                expect: { e, f, c in
                    XCTAssertEqual(e.run.bonusCoins, f.bonusCoins + v * 2,
                                   "\(c): +\(v) per OTHER alive ♥ top (2)")
                },
                expectNoFire: { e, f, c in XCTAssertEqual(e.run.bonusCoins, f.bonusCoins, "\(c)") })
                + [IV.Scenario("edge-noHeartsPaysZero", allowed: [.guesses, .deck, .board],
                    build: { IV.engine(tops: [IV.spec(1, 5), IV.spec(2, 6, "♣"), IV.spec(3, 6, "♠")],
                                       deckOrder: [IV.spec(50, 9, "♠", ["heartChoir"]), IV.spec(51, 2)]) },
                    fire: { $0.guess(0, .higher) },
                    expect: { e, f, c in XCTAssertEqual(e.run.bonusCoins, f.bonusCoins, "\(c)") })]

        case "diamondSnob":
            // RIPPLE (CONDITIONAL, v6.85 — the ♦-contact snob rule is
            // retired): the carrier's landing OFFERS a shuffle of every pile
            // whose top matches its suit, provided another matching top
            // exists; a missed bet converts.
            return [
                IV.Scenario("trigger-offersTheMatchingShuffle", allowed: [.guesses, .deck, .board],
                    build: { IV.engine(tops: [IV.spec(1, 5, "♠"), IV.spec(2, 6, "♠"), IV.spec(3, 6, "♦")],
                                       deckOrder: [IV.spec(50, 9, "♠", [def.id]), IV.spec(51, 2)]) },
                    fire: { $0.guess(0, .higher) },
                    expect: { e, f, c in
                        XCTAssertEqual(e.run.pendingActions.map(\.kind), ["suitRipple"],
                                       "\(c): the Ripple offer queued")
                        e.answerAction(true)
                        XCTAssertEqual((0..<3).map { e.board.piles[$0].cards.count },
                                       [f.pileCounts[0] + 1, f.pileCounts[1], f.pileCounts[2]],
                                       "\(c): a shuffle moves nothing between piles")
                        XCTAssertTrue(e.board.piles[0].cards.contains { card in
                            card.stickers.contains { $0.type == def.id }
                        }, "\(c): a fired Ripple stays on the carrier (now shuffled into its pile)")
                    }),
                IV.Scenario("edge-declineDiscards", allowed: [.guesses, .deck, .board],
                    build: { IV.engine(tops: [IV.spec(1, 5, "♠"), IV.spec(2, 6, "♠"), IV.spec(3, 6, "♦")],
                                       deckOrder: [IV.spec(50, 9, "♠", [def.id]), IV.spec(51, 2)]) },
                    fire: { e in e.guess(0, .higher); e.answerAction(false) },
                    expect: { e, _, c in
                        XCTAssertTrue(e.run.pendingActions.isEmpty, "\(c): a decline drains the offer")
                    }),
                killConverts(def),
                IV.Scenario("trigger-noMatchStillOffers", allowed: [.guesses, .deck, .board],
                    build: { IV.engine(tops: [IV.spec(1, 5, "♥"), IV.spec(2, 6, "♦"), IV.spec(3, 6, "♣")],
                                       deckOrder: [IV.spec(50, 9, "♠", [def.id]), IV.spec(51, 2)]) },
                    fire: { e in
                        e.guess(0, .higher)
                        XCTAssertEqual(e.run.pendingActions.map(\.kind), ["suitRipple"],
                                       "v7.07: the offer comes on ANY landing — no suit bet")
                        e.answerAction(false)
                    },
                    expect: { e, _, c in
                        XCTAssertTrue(e.board.top(0)!.stickers.contains { $0.type == def.id },
                                      "\(c): …and the sticker stays (no condition, no conversion)")
                    }),
            ]

        case "heartSnob", "suitSnob", "clubSnob":
            // RETIRED (v6.85) — old saves keep them, so the rules stay pinned.
            // The snob rides the PILE TOP; a matching-suit landing fires it.
            let suit = ["heartSnob": "♥", "suitSnob": "♠", "clubSnob": "♣"][def.behavior!]!
            let base: [CardSpec?] = [IV.spec(1, 5, suit), IV.spec(2, 6, "♦"), IV.spec(3, 6)]
            return landingFamily(def, onTop: true, topSuit: suit, drawnSuit: suit,
                boardTops: base,
                allowed: [.coins, .deck],
                expect: { e, f, c in
                    switch def.behavior {
                    case "heartSnob":
                        XCTAssertEqual(e.run.bonusCoins, f.bonusCoins + def.num("value", 4),
                                       "\(c): +\(def.num("value", 4)) when a ♥ lands on it")
                    case "suitSnob":
                        XCTAssertTrue(e.run.revealNextActive, "\(c): peeks the next card")
                    case "clubSnob":
                        // Trigger deck has spares; the last-card edge has none —
                        // assert the bury only when the deck could feed it.
                        let dug = e.deck.isEmpty && f.deckRemaining <= 1 ? 0 : def.int("digCount", 1)
                        XCTAssertEqual(e.board.piles[0].cards.count, f.pileCounts[0] + 1 + dug,
                                       "\(c): buried \(dug) under the landing")
                    default: break
                    }
                },
                expectNoFire: { e, f, c in
                    XCTAssertEqual(e.run.bonusCoins, f.bonusCoins, "\(c)")
                    XCTAssertFalse(e.run.revealNextActive, "\(c)")
                })
                + [IV.Scenario("mustNotFire-offSuitLanding", allowed: [.guesses, .deck, .board],
                    build: { IV.engine(tops: [IV.spec(1, 5, suit, [def.id]), IV.spec(2, 6, "♦"), IV.spec(3, 6)],
                                       deckOrder: [IV.spec(50, 9, suit == "♥" ? "♠" : "♥"), IV.spec(51, 2)]) },
                    fire: { $0.guess(0, .higher) },
                    expect: { e, f, c in
                        XCTAssertEqual(e.run.bonusCoins, f.bonusCoins, "\(c): off-suit landing, no fire")
                        XCTAssertFalse(e.run.revealNextActive, "\(c)")
                    })]
                // v6.51 REVERSE: the DRAWN card carries the snob; it fires when
                // the pile it lands on is topped by the snob's suit.
                + [IV.Scenario("trigger-reverseDrawnCarries", allowed: [.coins, .guesses, .deck, .board],
                    build: { IV.engine(tops: [IV.spec(1, 5, suit), IV.spec(2, 6, "♦"), IV.spec(3, 6)],
                                       deckOrder: [IV.spec(50, 9, "♠", [def.id]), IV.spec(51, 2)]) },
                    fire: { $0.guess(0, .higher) },
                    expect: { e, f, c in
                        switch def.behavior {
                        case "heartSnob":
                            XCTAssertEqual(e.run.bonusCoins, f.bonusCoins + def.num("value", 4),
                                           "\(c): the drawn snob pays on a ♥ top")
                        case "suitSnob":
                            XCTAssertTrue(e.run.revealNextActive, "\(c): the drawn snob peeks on a ♠ top")
                        case "clubSnob":
                            let dug = e.deck.isEmpty && f.deckRemaining <= 1 ? 0 : def.int("digCount", 1)
                            XCTAssertEqual(e.board.piles[0].cards.count, f.pileCounts[0] + 1 + dug,
                                           "\(c): the drawn snob buries under its landing on a ♣ top")
                        default: break
                        }
                    }),
                   IV.Scenario("mustNotFire-reverseOffSuitTop", allowed: [.guesses, .deck, .board],
                    build: { IV.engine(tops: [IV.spec(1, 5, suit == "♥" ? "♠" : "♥"), IV.spec(2, 6, "♠"), IV.spec(3, 6)],
                                       deckOrder: [IV.spec(50, 9, "♣", [def.id]), IV.spec(51, 2)]) },
                    fire: { $0.guess(0, .higher) },
                    expect: { e, f, c in
                        XCTAssertEqual(e.run.bonusCoins, f.bonusCoins, "\(c): the drawn snob finds no matching top")
                        XCTAssertFalse(e.run.revealNextActive, "\(c)")
                        XCTAssertEqual(e.board.piles[0].cards.count, f.pileCounts[0] + 1,
                                       "\(c): nothing buried but the landing itself")
                    })]

        case "clubRoots":
            // RANK ROOTS (v6.78): the trigger is the landing card's RANK
            // matching OTHER piles' tops — the ♣-tops rule is retired.
            let dig = def.int("digCount", 1)
            return [
                IV.Scenario("trigger-rankMatch", allowed: [.board, .deck, .guesses],
                    build: { IV.engine(tops: [IV.spec(1, 5), IV.spec(2, 9, "♥"), IV.spec(3, 9, "♦")],
                                       deckOrder: [IV.spec(50, 9, "♠", ["clubRoots"]), IV.spec(51, 2),
                                                   IV.spec(52, 3), IV.spec(53, 4), IV.spec(54, 7)]) },
                    fire: { $0.guess(0, .higher) },
                    expect: { e, f, c in
                        XCTAssertEqual(e.board.piles[1].cards.count, f.pileCounts[1] + dig,
                                       "\(c): buried \(dig) under the OTHER 9-topped pile 2")
                        XCTAssertEqual(e.board.piles[2].cards.count, f.pileCounts[2] + dig,
                                       "\(c): buried \(dig) under the OTHER 9-topped pile 3")
                    }),
                IV.Scenario("edge-landingPileExcluded", allowed: [.board, .deck, .guesses],
                    build: { IV.engine(tops: [IV.spec(1, 5), IV.spec(2, 9, "♥"), IV.spec(3, 6, "♦")],
                                       deckOrder: [IV.spec(50, 9, "♠", ["clubRoots"]), IV.spec(51, 2),
                                                   IV.spec(52, 3)]) },
                    fire: { $0.guess(0, .higher) },
                    expect: { e, f, c in
                        XCTAssertEqual(e.board.piles[0].cards.count, f.pileCounts[0] + 1,
                                       "\(c): the landing pile only gains the landing itself")
                        XCTAssertEqual(e.board.piles[1].cards.count, f.pileCounts[1] + dig,
                                       "\(c): the matching pile buries")
                        XCTAssertEqual(e.board.piles[2].cards.count, f.pileCounts[2],
                                       "\(c): a non-matching top buries nothing")
                    }),
                IV.Scenario("edge-emptyDeckBuriesNothing", allowed: [.board, .deck, .guesses],
                    build: { IV.engine(tops: [IV.spec(1, 5), IV.spec(2, 9, "♥"), IV.spec(3, 9, "♦")],
                                       deckOrder: [IV.spec(50, 9, "♠", ["clubRoots"])]) },
                    fire: { $0.guess(0, .higher) },
                    expect: { e, f, c in
                        XCTAssertEqual(e.board.piles[1].cards.count, f.pileCounts[1], "\(c)")
                    }, skipSnapshot: true),
                IV.Scenario("mustNotFire-noSticker", allowed: [.board, .deck, .guesses],
                    build: { IV.engine(tops: [IV.spec(1, 5), IV.spec(2, 9, "♥"), IV.spec(3, 9, "♦")],
                                       deckOrder: [IV.spec(50, 9), IV.spec(51, 2)]) },
                    fire: { $0.guess(0, .higher) },
                    expect: { e, f, c in
                        XCTAssertEqual(e.board.piles[1].cards.count, f.pileCounts[1], "\(c)")
                    }),
            ]

        case "diamondRipple":
            return [
                IV.Scenario("trigger-shufflesOtherDiamonds", allowed: [.guesses, .deck, .board],
                    build: { IV.engine(tops: [IV.spec(1, 5), IV.spec(2, 6, "♦"), IV.spec(3, 6, "♦")],
                                       deckOrder: [IV.spec(50, 9, "♠", ["diamondRipple"]), IV.spec(51, 2)]) },
                    fire: { $0.guess(0, .higher) },
                    expect: { e, f, c in
                        XCTAssertEqual((0..<3).map { e.board.piles[$0].cards.count }, [2, 1, 1],
                                       "\(c): a shuffle moves nothing between piles")
                        XCTAssertNil(e.run.pendingRipple, "\(c): auto mode resolves inline")
                    }),
                IV.Scenario("edge-consentModeParks", allowed: [.guesses, .deck, .board],
                    build: {
                        let e = IV.engine(tops: [IV.spec(1, 5), IV.spec(2, 6, "♦"), IV.spec(3, 6, "♦")],
                                          deckOrder: [IV.spec(50, 9, "♠", ["diamondRipple"]), IV.spec(51, 2)])
                        e.run.rippleNeedsConsent = true
                        return e
                    },
                    fire: { $0.guess(0, .higher) },
                    expect: { e, _, c in
                        XCTAssertEqual(e.run.pendingRipple?.piles.sorted(), [1, 2],
                                       "\(c): consent mode parks the shuffle for the prompt")
                        e.answerRipple(false)
                        XCTAssertNil(e.run.pendingRipple, "\(c): a decline discards it")
                    }),
                IV.Scenario("mustNotFire-noDiamondTops", allowed: [.guesses, .deck, .board],
                    build: { IV.engine(tops: [IV.spec(1, 5), IV.spec(2, 6, "♣"), IV.spec(3, 6, "♠")],
                                       deckOrder: [IV.spec(50, 9, "♠", ["diamondRipple"]), IV.spec(51, 2)]) },
                    fire: { $0.guess(0, .higher) },
                    expect: { e, _, c in XCTAssertNil(e.run.pendingRipple, "\(c)") }),
            ]

        case "spadeWhispers":
            return landingFamily(def,
                boardTops: [IV.spec(1, 5), IV.spec(2, 6, "♠"), IV.spec(3, 6, "♠")],
                allowed: [.deck],
                expect: { e, _, c in
                    XCTAssertEqual(e.run.tellDrawsLeft, 2, "\(c): +1 hint per other ♠ top (2)")
                    XCTAssertTrue(e.run.whisperPiles.contains(0), "\(c): its own pile whispers")
                },
                expectNoFire: { e, _, c in
                    XCTAssertEqual(e.run.tellDrawsLeft, 0, "\(c)")
                })

        case "quickBury":
            // LANDING-FIRED (v6.78, reversing v6.75): the carrier fires the
            // moment IT lands — a card landing ON a Quick Bury top fires
            // nothing.
            return landingFamily(def, allowed: [.board, .deck],
                expect: { e, f, c in
                    XCTAssertEqual(e.board.piles[0].cards.count, f.pileCounts[0] + 2,
                                   "\(c): the landing + 1 buried beneath")
                    // Web parity: Quick Bury PERSISTS — it never peels itself.
                    XCTAssertTrue(e.board.top(0)!.stickers.contains { $0.type == "quickBury" },
                                  "\(c): the sticker stays on the landed carrier")
                },
                expectNoFire: { e, f, c in
                    XCTAssertEqual(e.board.piles[0].cards.count, f.pileCounts[0] + 1, "\(c): just the landing")
                },
                expectEdge: { e, f, c in
                    XCTAssertEqual(e.board.piles[0].cards.count, f.pileCounts[0] + 1,
                                   "\(c): an empty deck buries nothing, the landing is fine")
                })
                + [IV.Scenario("mustNotFire-landingOnTheCarrier", allowed: [.guesses, .deck, .board],
                        build: { IV.engine(tops: [IV.spec(1, 5, "♠", ["quickBury"]), IV.spec(2, 6), IV.spec(3, 6)],
                                           deckOrder: [IV.spec(50, 9), IV.spec(51, 2)]) },
                        fire: { $0.guess(0, .higher) },
                        expect: { e, f, c in
                            XCTAssertEqual(e.board.piles[0].cards.count, f.pileCounts[0] + 1,
                                           "\(c): a card landing ON the carrier does not fire it (v6.78 pin)")
                        }),
                   killConverts(def)]

        case "becomeCommonRank":
            // COMMON TOUCH (v7.23; v7.29: the deck-change hook) — the carrier
            // IS the deck's most-held rank, rewritten on the campaign card the
            // moment the deck changes; the deal receives it already rewritten.
            return [
                IV.Scenario("trigger-dealtAsTheMostHeldRank", allowed: [.deck, .board],
                    build: { dealStartEngine(commonsDealt([IV.spec(1, 9), IV.spec(2, 9), IV.spec(3, 5),
                                              IV.spec(50, 2, "♥", [def.id]), IV.spec(51, 9), IV.spec(52, 9)])) },
                    fire: { _ in },   // the rewrite already happened on the campaign card
                    expect: { e, _, c in
                        XCTAssertEqual(cardAnywhere(e, 50)?.value, 9,
                                       "\(c): the carrier is dealt as the most-held rank")
                    }),
                IV.Scenario("edge-tiesGoLowest", allowed: [.deck, .board],
                    build: { dealStartEngine(commonsDealt([IV.spec(1, 9), IV.spec(2, 7), IV.spec(3, 5),
                                              IV.spec(50, 2, "♥", [def.id]), IV.spec(51, 9), IV.spec(52, 7)])) },
                    fire: { _ in },
                    expect: { e, _, c in
                        // 9s and 7s tie at 2 each → the lowest wins.
                        XCTAssertEqual(cardAnywhere(e, 50)?.value, 7, "\(c): ties break lowest")
                    }),
                IV.Scenario("edge-jokerCarrierStays", allowed: [.deck, .board],
                    build: {
                        var j = CardSpec.joker(id: 50)
                        j.stickers = [StickerRecord(type: def.id)]
                        return IV.engine(tops: [IV.spec(1, 9), IV.spec(2, 7), IV.spec(3, 5)],
                                         deckOrder: [j, IV.spec(51, 9)])
                    },
                    fire: { _ in },
                    expect: { e, _, c in
                        let carrier = cardAnywhere(e, 50)
                        XCTAssertTrue(carrier?.joker == true && carrier?.value == 0,
                                      "\(c): a rankless carrier keeps its face")
                    }),
            ]

        case "becomeCommonSuit":
            // COMMON THREAD (v7.23; v7.29: the deck-change hook) — the suit twin.
            return [
                IV.Scenario("trigger-dealtAsTheMostCommonSuit", allowed: [.deck, .board],
                    build: { dealStartEngine(commonsDealt([IV.spec(1, 5, "♠"), IV.spec(2, 6, "♠"), IV.spec(3, 7, "♥"),
                                              IV.spec(50, 2, "♥", [def.id]), IV.spec(51, 9, "♠"), IV.spec(52, 10, "♦")])) },
                    fire: { _ in },
                    expect: { e, _, c in
                        XCTAssertEqual(cardAnywhere(e, 50)?.suit, "♠",
                                       "\(c): the carrier is dealt as the most common suit")
                    }),
                IV.Scenario("edge-tiesGoCanonical", allowed: [.deck, .board],
                    build: { dealStartEngine(commonsDealt([IV.spec(1, 5, "♥"), IV.spec(2, 6, "♦"), IV.spec(3, 7, "♣"),
                                              IV.spec(50, 2, "♠", [def.id]), IV.spec(51, 9, "♥"), IV.spec(52, 10, "♦")])) },
                    fire: { _ in },
                    expect: { e, _, c in
                        // ♥♦ tie at 2 each (♣ has 1, the carrier's ♠ 1) → the
                        // canonical order (♦ ♥ ♣ ♠) picks ♦.
                        XCTAssertEqual(cardAnywhere(e, 50)?.suit, "♦",
                                       "\(c): ties break in canonical suit order")
                    }),
                IV.Scenario("edge-jokerCarrierStays", allowed: [.deck, .board],
                    build: {
                        var j = CardSpec.joker(id: 50)
                        j.stickers = [StickerRecord(type: def.id)]
                        return IV.engine(tops: [IV.spec(1, 5, "♠"), IV.spec(2, 6, "♠"), IV.spec(3, 7, "♥")],
                                         deckOrder: [j, IV.spec(51, 9, "♠")])
                    },
                    fire: { _ in },
                    expect: { e, _, c in
                        let carrier = cardAnywhere(e, 50)
                        XCTAssertTrue(carrier?.joker == true && carrier?.value == 0,
                                      "\(c): a rankless carrier keeps its face")
                    }),
            ]

        case "stickerWard":
            // WARD (v7.22; v7.25 not cursable): no landing effect of its own —
            // its moment is the KILL: the card's OTHER killCurse stickers are
            // curse-proof, and the Ward itself never converts either.
            return [
                IV.Scenario("trigger-killConvertsNothingOnAWardedCard", allowed: [.guesses, .board, .deck, .deaths],
                    build: { IV.engine(tops: [IV.spec(1, 9), IV.spec(2, 6), IV.spec(3, 5)],
                                       deckOrder: [IV.spec(50, 10, "♥", [def.id, "quickBury"]),
                                                   IV.spec(51, 2)]) },
                    fire: { $0.guess(0, .lower) },   // 10 on 9: wrong — the pile dies
                    expect: { e, _, c in
                        let types = e.board.piles[0].cards.last!.stickers.map(\.type)
                        XCTAssertFalse(e.board.isActive(0), "\(c): the pile died")
                        XCTAssertTrue(types.contains("quickBury"), "\(c): the other sticker is curse-proof")
                        XCTAssertTrue(types.contains(def.id), "\(c): the Ward is not cursable (v7.25)")
                        XCTAssertEqual(types.filter { GameData.shared.stickerTypes.get($0)?.cursed == true }.count,
                                       0, "\(c): no curse at all")
                    }),
                IV.Scenario("edge-wardAloneNeverConverts", allowed: [.guesses, .board, .deck, .deaths],
                    build: { IV.engine(tops: [IV.spec(1, 9), IV.spec(2, 6), IV.spec(3, 5)],
                                       deckOrder: [IV.spec(50, 10, "♥", [def.id]), IV.spec(51, 2)]) },
                    fire: { $0.guess(0, .lower) },
                    expect: { e, _, c in
                        let types = e.board.piles[0].cards.last!.stickers.map(\.type)
                        XCTAssertTrue(types.contains(def.id), "\(c): the Ward stays — it is not a flagged sticker")
                        XCTAssertEqual(types.filter { GameData.shared.stickerTypes.get($0)?.cursed == true }.count,
                                       0, "\(c)")
                    }),
                IV.Scenario("edge-noWardNormalConversion", allowed: [.guesses, .board, .deck, .deaths],
                    build: { IV.engine(tops: [IV.spec(1, 9), IV.spec(2, 6), IV.spec(3, 5)],
                                       deckOrder: [IV.spec(50, 10, "♥", ["quickBury"]), IV.spec(51, 2)]) },
                    fire: { $0.guess(0, .lower) },
                    expect: { e, _, c in
                        XCTAssertFalse(e.board.piles[0].cards.last!.stickers.contains { $0.type == "quickBury" },
                                       "\(c): no Ward → the killCurse sticker converts")
                    }),
            ]

        case "revealer":
            // REVEALER (v7.22): every landing reveals 3 deck cards — one is
            // genuinely the next draw.
            return [
                IV.Scenario("trigger", allowed: [.guesses, .deck, .board],
                    build: { IV.engine(tops: [IV.spec(1, 5, "♠"), IV.spec(2, 6, "♥"), IV.spec(3, 6, "♣")],
                                       deckOrder: [IV.spec(50, 9, "♠", [def.id]), IV.spec(51, 2),
                                                   IV.spec(52, 3), IV.spec(53, 4), IV.spec(54, 7)]) },
                    fire: { $0.guess(0, .higher) },
                    expect: { e, _, c in
                        XCTAssertEqual(e.run.revealCards.count, 3, "\(c): three revealed")
                        XCTAssertTrue(e.run.revealCards.contains(51), "\(c): one is genuinely next")
                    }),
                IV.Scenario("edge-savedLandingAlsoReveals", allowed: [.guesses, .deck, .board, .charge],
                    build: { IV.engine(tops: [IV.spec(1, 5, "♠"), IV.spec(2, 6, "♥"), IV.spec(3, 6, "♣")],
                                       deckOrder: [IV.spec(50, 2, "♠", [def.id]), IV.spec(51, 2),
                                                   IV.spec(52, 3), IV.spec(53, 4)],
                                       sameCharge: true) },
                    fire: { $0.guess(0, .higher) },   // 2 on 5: wrong — the shield saves it
                    expect: { e, _, c in
                        XCTAssertTrue(e.board.isActive(0), "\(c): the shield saved it")
                        XCTAssertEqual(e.run.revealCards.count, 3, "\(c): a saved landing reveals too")
                    }),
                IV.Scenario("mustNotFire-emptyDeck", allowed: [.guesses, .deck, .board],
                    build: { IV.engine(tops: [IV.spec(1, 5, "♠"), IV.spec(2, 6, "♥"), IV.spec(3, 6, "♣")],
                                       deckOrder: [IV.spec(50, 9, "♠")]) },
                    fire: { $0.guess(0, .higher) },
                    expect: { e, _, c in XCTAssertTrue(e.run.revealCards.isEmpty, "\(c): nothing to reveal") },
                    skipSnapshot: true),
            ]

        case "networkBury":
            // v7.19 — the multi-pile Quick Bury: buries 1 under each OTHER
            // alive pile whose top matches the carrier's suit (v7.27: the
            // carrier's own pile never counts). NOT landingFamily: its
            // two-card deck can't feed the burial — the trigger needs a
            // deeper deck.
            return [
                IV.Scenario("trigger", allowed: [.guesses, .deck, .board],
                    build: { IV.engine(tops: [IV.spec(1, 5, "♠"), IV.spec(2, 6, "♠"), IV.spec(3, 6, "♥")],
                                       deckOrder: [IV.spec(50, 9, "♠", [def.id]), IV.spec(51, 2),
                                                   IV.spec(52, 3), IV.spec(53, 4)]) },
                    fire: { $0.guess(0, .higher) },
                    expect: { e, f, c in
                        XCTAssertEqual(e.board.piles[0].cards.count, f.pileCounts[0] + 1,
                                       "\(c): the landing only — its own pile never counts")
                        XCTAssertEqual(e.board.piles[1].cards.count, f.pileCounts[1] + 1,
                                       "\(c): the matching ♠ pile got its burial")
                        XCTAssertEqual(e.board.piles[2].cards.count, f.pileCounts[2],
                                       "\(c): the ♥ pile does not match")
                    }),
                IV.Scenario("edge-lastCard", allowed: [.guesses, .deck, .board],
                    build: { IV.engine(tops: [IV.spec(1, 5, "♠"), IV.spec(2, 6, "♠"), IV.spec(3, 6, "♥")],
                                       deckOrder: [IV.spec(50, 9, "♠", [def.id])]) },
                    fire: { $0.guess(0, .higher) },
                    expect: { e, f, c in
                        XCTAssertEqual(e.board.piles[0].cards.count, f.pileCounts[0] + 1,
                                       "\(c): an empty deck buries nothing, the landing is fine")
                        XCTAssertEqual(e.board.piles[1].cards.count, f.pileCounts[1], "\(c)")
                    }, skipSnapshot: true),
                IV.Scenario("mustNotFire", allowed: [.guesses, .deck, .board],
                    build: { IV.engine(tops: [IV.spec(1, 5, "♠"), IV.spec(2, 6, "♠"), IV.spec(3, 6, "♥")],
                                       deckOrder: [IV.spec(50, 9, "♠"), IV.spec(51, 2)]) },
                    fire: { $0.guess(0, .higher) },
                    expect: { e, f, c in
                        XCTAssertEqual(e.board.piles[0].cards.count, f.pileCounts[0] + 1, "\(c): just the landing")
                        XCTAssertEqual(e.board.piles[1].cards.count, f.pileCounts[1], "\(c)")
                    }),
            ]

        case "networkCoins":
            // v7.19 — the multi-pile Bonus Coin: +1 per OTHER alive pile
            // whose top matches the carrier's suit (v7.27: never its own).
            return landingFamily(def,
                boardTops: [IV.spec(1, 5, "♠"), IV.spec(2, 6, "♠"), IV.spec(3, 6, "♥")],
                allowed: .coins,
                expect: { e, f, c in
                    XCTAssertEqual(e.run.bonusCoins, f.bonusCoins + 1,
                                   "\(c): +1 for the other ♠ top — its own pile never counts")
                },
                expectNoFire: { e, f, c in
                    XCTAssertEqual(e.run.bonusCoins, f.bonusCoins, "\(c): no sticker, no coins")
                })

        case "snowball":
            // v7.07: un-retired on the PER-CARD model (X = this card's correct
            // landings; a wrong placement resets it) + the kill→curse rule.
            let step = def.int("step", 1)
            return [
                killConverts(def),
                IV.Scenario("trigger-growsThenBuries", allowed: [.board, .deck, .guesses],
                    build: {
                        let e = IV.engine(tops: [IV.spec(1, 5), IV.spec(2, 6), IV.spec(3, 6)],
                                          deckOrder: [IV.spec(50, 9, "♠", ["snowball"]), IV.spec(51, 2), IV.spec(52, 3)])
                        e.deck.snapshotCards().first { $0.id == 50 }!.snowball = 2
                        return e
                    },
                    fire: { $0.guess(0, .higher) },
                    expect: { e, f, c in
                        XCTAssertEqual(e.board.piles[0].cards.count, f.pileCounts[0] + 1 + 2,
                                       "\(c): buried its X (2) under the landing")
                        XCTAssertEqual(e.run.snowballUpdates[50], 2 + step, "\(c): X grew by \(step)")
                    }),
                IV.Scenario("edge-firstLandingBuriesZero", allowed: [.board, .deck, .guesses],
                    build: { IV.engine(tops: [IV.spec(1, 5), IV.spec(2, 6), IV.spec(3, 6)],
                                       deckOrder: [IV.spec(50, 9, "♠", ["snowball"]), IV.spec(51, 2)]) },
                    fire: { $0.guess(0, .higher) },
                    expect: { e, f, c in
                        XCTAssertEqual(e.board.piles[0].cards.count, f.pileCounts[0] + 1,
                                       "\(c): X=0 buries nothing")
                        XCTAssertEqual(e.run.snowballUpdates[50], step, "\(c): X grew to \(step)")
                    }),
                IV.Scenario("mustNotFire-wrongPlacementResets", allowed: [.board, .deck, .guesses, .deaths],
                    build: {
                        let e = IV.engine(tops: [IV.spec(1, 9), IV.spec(2, 6), IV.spec(3, 6)],
                                          deckOrder: [IV.spec(50, 2, "♠", ["snowball"]), IV.spec(51, 3)])
                        e.deck.snapshotCards().first { $0.id == 50 }!.snowball = 3
                        return e
                    },
                    fire: { $0.guess(0, .higher) },   // wrong → reset
                    expect: { e, _, c in
                        XCTAssertEqual(e.run.snowballUpdates[50], 0, "\(c): a wrong placement resets X")
                    }),
            ]

        case "snowballCoins":
            // v7.07: Snowball Bury's coin twin on the SAME per-card X.
            let step = def.int("step", 1)
            return [
                IV.Scenario("trigger-paysXThenGrows", allowed: [.coins, .deck, .guesses, .board],
                    build: {
                        let e = IV.engine(tops: [IV.spec(1, 5), IV.spec(2, 6), IV.spec(3, 6)],
                                          deckOrder: [IV.spec(50, 9, "♠", ["snowballCoins"]), IV.spec(51, 2)])
                        e.deck.snapshotCards().first { $0.id == 50 }!.snowball = 2
                        return e
                    },
                    fire: { $0.guess(0, .higher) },
                    expect: { e, f, c in
                        XCTAssertEqual(e.run.bonusCoins, f.bonusCoins + 2, "\(c): +X (2) coins on landing")
                        XCTAssertEqual(e.run.snowballUpdates[50], 2 + step, "\(c): X grew by \(step)")
                    }),
                IV.Scenario("edge-firstLandingPaysZero", allowed: [.coins, .deck, .guesses, .board],
                    build: { IV.engine(tops: [IV.spec(1, 5), IV.spec(2, 6), IV.spec(3, 6)],
                                       deckOrder: [IV.spec(50, 9, "♠", ["snowballCoins"]), IV.spec(51, 2)]) },
                    fire: { $0.guess(0, .higher) },
                    expect: { e, f, c in
                        XCTAssertEqual(e.run.bonusCoins, f.bonusCoins, "\(c): X=0 pays nothing")
                        XCTAssertEqual(e.run.snowballUpdates[50], step, "\(c): X grew to \(step)")
                    }),
                IV.Scenario("mustNotFire-noSticker", allowed: [.guesses, .deck, .board],
                    build: { IV.engine(tops: [IV.spec(1, 5), IV.spec(2, 6), IV.spec(3, 6)],
                                       deckOrder: [IV.spec(50, 9), IV.spec(51, 2)]) },
                    fire: { $0.guess(0, .higher) },
                    expect: { e, f, c in XCTAssertEqual(e.run.bonusCoins, f.bonusCoins, "\(c)") }),
                killConverts(def),
            ]

        case "twinSpark":
            // v7.22 REWORK: peek the next X cards, X = the OTHER alive piles
            // showing the carrier's rank. A board with no twin fires nothing
            // (and converts nothing — conversion is the kill→curse rule's).
            return landingFamily(def, drawnRank: 6,
                boardTops: [IV.spec(1, 5), IV.spec(2, 6), IV.spec(3, 3)],
                allowed: [.deck],
                expect: { e, _, c in
                    XCTAssertEqual(e.run.peekNextCount, 1, "\(c): one rank twin → peek 1")
                },
                expectNoFire: { e, _, c in XCTAssertEqual(e.run.peekNextCount, 0, "\(c)") })
                + [killConverts(def)]

        case "revealNext":
            return landingFamily(def, allowed: [.deck],
                expect: { e, _, c in XCTAssertTrue(e.run.revealNextActive, "\(c): Scout peeks") },
                expectNoFire: { e, _, c in XCTAssertFalse(e.run.revealNextActive, "\(c)") })

        case "tell":
            // v7.07 UNCONDITIONAL: arms on any landing.
            return landingFamily(def, allowed: [.deck],
                expect: { e, _, c in XCTAssertTrue(e.run.tellPiles.contains(0), "\(c): the pile is told") },
                expectNoFire: { e, _, c in XCTAssertTrue(e.run.tellPiles.isEmpty, "\(c)") })
                + [killConverts(def)]

        case "pillarScout", "baseScout":
            // KEEPERS (v7.07): the empty-slot condition stays; a filled slot
            // simply doesn't fire — no conversion (that moved to the kill).
            let isPillar = def.behavior == "pillarScout"
            return landingFamily(def, allowed: [.deck],
                expect: { e, _, c in
                    XCTAssertTrue(e.run.revealNextActive, "\(c): empty slot → peek")
                },
                expectNoFire: { e, _, c in XCTAssertFalse(e.run.revealNextActive, "\(c)") })
                + [IV.Scenario("mustNotFire-slotFilledKeepsSticker", allowed: [.guesses, .deck, .board, .coins],
                    build: { IV.engine(tops: [IV.spec(1, 5), IV.spec(2, 6), IV.spec(3, 6)],
                                       deckOrder: [IV.spec(50, 9, "♠", [def.id]), IV.spec(51, 2)],
                                       pillars: isPillar ? ["prime", nil, nil] : nil,
                                       bases: isPillar ? nil : ["spadePeek", nil, nil]) },
                    fire: { $0.guess(0, .higher) },
                    expect: { e, _, c in
                        XCTAssertFalse(e.run.revealNextActive, "\(c): a filled slot blocks the scout")
                        XCTAssertTrue(e.board.top(0)!.stickers.contains { $0.type == def.id },
                                      "\(c): …and the sticker STAYS (v7.07) — a missed bet converts nothing")
                    }),
                   killConverts(def)]

        case "rechargeSameShield":
            // v7.07 UNCONDITIONAL: banks the Same Shield on any landing.
            return landingFamily(def, boardTops: [IV.spec(1, 5, "♠"), IV.spec(2, 6, "♥"), IV.spec(3, 9, "♦")],
                allowed: [.charge],
                expect: { e, _, c in XCTAssertTrue(e.sameCharge, "\(c): banks the charge") },
                expectNoFire: { e, _, c in XCTAssertFalse(e.sameCharge, "\(c)") })
                + [IV.Scenario("trigger-noMatchStillBanks", allowed: [.guesses, .deck, .board, .charge],
                    build: { IV.engine(tops: [IV.spec(1, 5, "♠"), IV.spec(2, 6, "♥"), IV.spec(3, 7, "♦")],
                                       deckOrder: [IV.spec(50, 9, "♠", [def.id]), IV.spec(51, 2)]) },
                    fire: { $0.guess(0, .higher) },
                    expect: { e, _, c in
                        XCTAssertTrue(e.sameCharge, "\(c): no rank twin needed any more")
                        XCTAssertTrue(e.board.top(0)!.stickers.contains { $0.type == def.id },
                                      "\(c): …and the sticker stays")
                    }),
                   killConverts(def)]

        case "activateSamePower":
            // CONDITIONAL (v6.90): the rank bet gates the power fire.
            return [
                IV.Scenario("trigger-fedBetFiresEquippedPower", allowed: [.coins, .guesses, .deck, .board, .charge],
                    build: { IV.engine(tops: [IV.spec(1, 5, "♠"), IV.spec(2, 9, "♥"), IV.spec(3, 6, "♣")],
                                       deckOrder: [IV.spec(50, 9, "♠", ["activateSamePower"]), IV.spec(51, 2)],
                                       samePower: "linkCoins") },
                    fire: { $0.guess(0, .higher) },
                    expect: { e, f, c in
                        XCTAssertGreaterThan(e.run.bonusCoins, f.bonusCoins,
                                             "\(c): pile 2's 9 fed the bet — Link Coins fired")
                    }),
                IV.Scenario("edge-noPowerEquippedIsQuietNoOp", allowed: [.guesses, .deck, .board],
                    build: { IV.engine(tops: [IV.spec(1, 5, "♠"), IV.spec(2, 9, "♥"), IV.spec(3, 6, "♣")],
                                       deckOrder: [IV.spec(50, 9, "♠", ["activateSamePower"]), IV.spec(51, 2)]) },
                    fire: { $0.guess(0, .higher) },
                    expect: { e, f, c in
                        XCTAssertEqual(e.run.bonusCoins, f.bonusCoins, "\(c)")
                        XCTAssertTrue(e.board.top(0)!.stickers.contains { $0.type == def.id },
                                      "\(c): a FED bet with no power is a quiet no-op — it persists")
                    }),
                IV.Scenario("trigger-noMatchStillFires", allowed: [.guesses, .deck, .board, .coins],
                    build: { IV.engine(tops: [IV.spec(1, 5, "♠"), IV.spec(2, 6, "♥"), IV.spec(3, 7, "♣")],
                                       deckOrder: [IV.spec(50, 9, "♠", ["activateSamePower"]), IV.spec(51, 2)],
                                       samePower: "linkCoins") },
                    fire: { $0.guess(0, .higher) },
                    expect: { e, f, c in
                        XCTAssertGreaterThan(e.run.bonusCoins, f.bonusCoins, "\(c): v7.07 — fires on ANY landing")
                        XCTAssertTrue(e.board.top(0)!.stickers.contains { $0.type == def.id },
                                      "\(c): …and the sticker stays")
                    }),
                IV.Scenario("mustNotFire", allowed: [.guesses, .deck, .board],
                    build: { IV.engine(tops: [IV.spec(1, 5, "♠"), IV.spec(2, 9, "♥"), IV.spec(3, 6, "♣")],
                                       deckOrder: [IV.spec(50, 9), IV.spec(51, 2)],
                                       samePower: "linkCoins") },
                    fire: { $0.guess(0, .higher) },
                    expect: { e, f, c in XCTAssertEqual(e.run.bonusCoins, f.bonusCoins, "\(c)") }),
                killConverts(def, samePower: "linkCoins"),
            ]

        case "tieSafe":
            // SAME-SAFE (CONDITIONAL, v6.86): the tie save is gated on
            // ANOTHER alive pile's top showing the rank; a carrier's missed
            // bet converts (any landing, the fatal one included); exempt
            // with no other alive pile — no save, no conversion.
            return [
                IV.Scenario("trigger-fedTieIsSafe", allowed: [.guesses, .deck, .board],
                    build: { IV.engine(tops: [IV.spec(1, 7, "♠", ["tieSafe"]), IV.spec(2, 6), IV.spec(3, 7, "♦")],
                                       deckOrder: [IV.spec(50, 7, "♥"), IV.spec(51, 2)]) },
                    fire: { e in
                        var saved = false
                        e.on { if case .tieSafeSaved = $0 { saved = true } }
                        e.guess(0, .higher)
                        XCTAssertTrue(saved, "tieSafe: the save ANNOUNCES itself (v6.50 audit fix)")
                    },
                    expect: { e, _, c in
                        XCTAssertTrue(e.board.isActive(0), "\(c): the FED tie was safe (7♦ elsewhere)")
                        XCTAssertEqual(e.run.correctGuesses, 1, "\(c): counts correct")
                    }),
                IV.Scenario("edge-jokerInvolvedStillSafe", allowed: [.guesses, .deck, .board],
                    build: { IV.engine(tops: [IV.spec(1, 7, "♠", ["tieSafe"]), IV.spec(2, 6), IV.spec(3, 6)],
                                       deckOrder: [IV.spec(50, 0, joker: true), IV.spec(51, 2)]) },
                    fire: { $0.guess(0, .lower) },
                    expect: { e, _, c in
                        XCTAssertTrue(e.board.isActive(0), "\(c): the joker rule outranks the bet")
                    }),
                IV.Scenario("edge-unfedTieKillsAndConverts", allowed: [.guesses, .deck, .board, .deaths],
                    build: { IV.engine(tops: [IV.spec(1, 7, "♠"), IV.spec(2, 6), IV.spec(3, 6)],
                                       deckOrder: [IV.spec(50, 7, "♥", ["tieSafe"]), IV.spec(51, 2)]) },
                    fire: { $0.guess(0, .higher) },
                    expect: { e, _, c in
                        XCTAssertFalse(e.board.isActive(0), "\(c): no other 7 top — the tie kills")
                        let buried = e.board.piles[0].cards.last!
                        XCTAssertFalse(buried.stickers.contains { $0.type == "tieSafe" },
                                       "\(c): the missed bet converted on the fatal landing")
                    }),
                IV.Scenario("mustNotFire-plainTieKills", allowed: [.guesses, .deck, .board, .deaths],
                    build: { IV.engine(tops: [IV.spec(1, 7), IV.spec(2, 6), IV.spec(3, 7, "♦")],
                                       deckOrder: [IV.spec(50, 7, "♥"), IV.spec(51, 2)]) },
                    fire: { $0.guess(0, .higher) },
                    expect: { e, _, c in
                        XCTAssertFalse(e.board.isActive(0), "\(c): no sticker — the tie kills even fed")
                    }),
                // v7.07: a missed bet on a CORRECT landing converts nothing.
                IV.Scenario("edge-unfedCorrectLandingKeepsSticker", allowed: [.guesses, .deck, .board],
                    build: { IV.engine(tops: [IV.spec(1, 5, "♠"), IV.spec(2, 6), IV.spec(3, 9, "♦")],
                                       deckOrder: [IV.spec(50, 7, "♥", ["tieSafe"]), IV.spec(51, 2)]) },
                    fire: { $0.guess(0, .higher) },   // 7 on 5: correct, no other 7
                    expect: { e, _, c in
                        XCTAssertEqual(e.board.top(0)!.stickers.map(\.type), ["tieSafe"],
                                       "\(c): the keeper stays — failing its condition converts nothing")
                    }),
            ]

        case "suitImmunity":
            // GUARD (CONDITIONAL, v6.85 — suit-agnostic; the retired per-suit
            // guards share this behavior and validate the same rule): the
            // CARRIER's wrong landing is SAFE when another alive pile's top
            // matches ITS suit — v7.22: the card LANDS (new top), it no
            // longer returns to the deck. Only a kill converts (v7.07).
            return [
                IV.Scenario("trigger-guardAbsorbsWrongGuess", allowed: [.guesses, .board, .deck],
                    build: { IV.engine(tops: [IV.spec(1, 9, "♥"), IV.spec(2, 6, "♠"), IV.spec(3, 6, "♠")],
                                       deckOrder: [IV.spec(50, 2, "♠", [def.id]), IV.spec(51, 3)]) },
                    fire: { $0.guess(0, .higher) },   // 2 on 9: wrong — another ♠ top matches
                    expect: { e, f, c in
                        XCTAssertTrue(e.board.isActive(0), "\(c): the guard kept it safe")
                        XCTAssertEqual(e.board.top(0)?.id, 50, "\(c): the safe card LANDS as the new top (v7.22)")
                        XCTAssertEqual(e.deck.remaining(), f.deckRemaining - 1,
                                       "\(c): the drawn card stayed on the pile")
                    }),
                IV.Scenario("edge-noMatchDiesAndConverts", allowed: [.guesses, .board, .deck, .deaths],
                    build: { IV.engine(tops: [IV.spec(1, 9, "♥"), IV.spec(2, 6, "♦"), IV.spec(3, 6, "♣")],
                                       deckOrder: [IV.spec(50, 2, "♠", [def.id]), IV.spec(51, 3)]) },
                    fire: { $0.guess(0, .higher) },
                    expect: { e, _, c in
                        XCTAssertFalse(e.board.isActive(0),
                                       "\(c): no matching other top — the guard cannot save")
                        let buried = e.board.piles[0].cards.last!
                        XCTAssertFalse(buried.stickers.contains { $0.type == def.id },
                                       "\(c): the failed guard converted on the fatal landing")
                    }),
                IV.Scenario("edge-lastPileCannotSaveAndStillConverts", allowed: [.guesses, .board, .deck, .deaths],
                    build: { IV.engine(tops: [IV.spec(1, 9, "♠"), nil, nil],
                                       deckOrder: [IV.spec(50, 2, "♠", [def.id]), IV.spec(51, 3)]) },
                    fire: { $0.guess(0, .higher) },
                    expect: { e, _, c in
                        XCTAssertFalse(e.board.isActive(0),
                                       "\(c): no OTHER alive pile — the guard cannot save")
                        let buried = e.board.piles[0].cards.last!
                        XCTAssertFalse(buried.stickers.contains { $0.type == def.id },
                                       "\(c): v7.07 — the kill rule has no last-pile exemption: it converted")
                    }),
                // v7.07: a missed bet on a CORRECT landing converts nothing.
                IV.Scenario("mustNotFire-unfedCorrectLandingKeepsSticker", allowed: [.guesses, .board, .deck],
                    build: { IV.engine(tops: [IV.spec(1, 9, "♥"), IV.spec(2, 6, "♦"), IV.spec(3, 6, "♣")],
                                       deckOrder: [IV.spec(50, 2, "♠", [def.id]), IV.spec(51, 3)]) },
                    fire: { $0.guess(0, .lower) },    // 2 on 9: correct, no ♠ top anywhere else
                    expect: { e, _, c in
                        XCTAssertEqual(e.board.top(0)!.stickers.map(\.type), [def.id],
                                       "\(c): the keeper stays — failing its condition converts nothing")
                    }),
            ]

        case "wildSuit":
            return [
                IV.Scenario("trigger-countsAsEverySuit", allowed: [],
                    build: { IV.engine(tops: [IV.spec(1, 5, "♣", ["wildSuit"]), IV.spec(2, 6), IV.spec(3, 6)],
                                       deckOrder: [IV.spec(50, 9)]) },
                    fire: { _ in },
                    expect: { e, _, c in
                        XCTAssertTrue(CardRules.matchesSuit(e.board.top(0), "♥"), "\(c): ♥ yes")
                        XCTAssertTrue(CardRules.matchesSuit(e.board.top(0), "♠"), "\(c): ♠ yes")
                    }),
                IV.Scenario("edge-feedsSuitPillar", allowed: [.coins, .guesses, .deck, .board],
                    build: { IV.engine(tops: [IV.spec(1, 5), IV.spec(2, 6), IV.spec(3, 6)],
                                       deckOrder: [IV.spec(50, 9, "♣", ["wildSuit"]), IV.spec(51, 2)],
                                       pillars: ["heartBounty", nil, nil]) },
                    fire: { $0.guess(0, .higher) },
                    expect: { e, f, c in
                        XCTAssertGreaterThan(e.run.bonusCoins, f.bonusCoins,
                                             "\(c): a wild ♣ pays the ♥ bounty")
                    }),
                IV.Scenario("mustNotFire", allowed: [],
                    build: { IV.engine(tops: [IV.spec(1, 5, "♣"), IV.spec(2, 6), IV.spec(3, 6)],
                                       deckOrder: [IV.spec(50, 9)]) },
                    fire: { _ in },
                    expect: { e, _, c in
                        XCTAssertFalse(CardRules.matchesSuit(e.board.top(0), "♥"), "\(c)")
                    }),
            ]

        case "anchor":
            return [
                IV.Scenario("trigger-anchoredPileLeavesTheMin", allowed: [],
                    build: {
                        let e = IV.engine(tops: [IV.spec(1, 5, "♠", ["anchor"]), IV.spec(2, 6), IV.spec(3, 6)],
                                          deckOrder: [IV.spec(50, 9)])
                        e.board.piles[1].cards.append(DeckManager.toCard(IV.spec(90, 7), data: data))
                        e.board.piles[2].cards.append(DeckManager.toCard(IV.spec(91, 7), data: data))
                        return e
                    },
                    fire: { _ in },
                    expect: { e, _, c in
                        XCTAssertTrue(e.board.isAnchored(0), "\(c): the pile is anchored")
                        XCTAssertEqual(e.board.minAliveCards(), 2,
                                       "\(c): the size-1 anchored pile is excluded from the min")
                    }),
                IV.Scenario("edge-allAnchoredFallsBack", allowed: [],
                    build: { IV.engine(tops: [IV.spec(1, 5, "♠", ["anchor"]), IV.spec(2, 6, "♠", ["anchor"]),
                                              IV.spec(3, 6, "♠", ["anchor"])],
                                       deckOrder: [IV.spec(50, 9)]) },
                    fire: { _ in },
                    expect: { e, _, c in
                        XCTAssertEqual(e.board.minAliveCards(), 1, "\(c): every pile anchored → true min")
                    }),
                IV.Scenario("mustNotFire", allowed: [],
                    build: { IV.engine(tops: [IV.spec(1, 5), IV.spec(2, 6), IV.spec(3, 6)],
                                       deckOrder: [IV.spec(50, 9)]) },
                    fire: { _ in },
                    expect: { e, _, c in XCTAssertFalse(e.board.isAnchored(0), "\(c)") }),
            ]

        case "heavy":
            // CONDITIONAL LANDING EFFECT (v6.85): +value latched size to every
            // matching-top pile, own included — the passive weight retired.
            let w = max(1, def.int("value", 1))
            return [
                IV.Scenario("trigger-latchesOnMatch", allowed: [.guesses, .deck, .board],
                    build: { IV.engine(tops: [IV.spec(1, 5, "♦"), IV.spec(2, 6, "♦"), IV.spec(3, 6, "♠")],
                                       deckOrder: [IV.spec(50, 9, "♦", [def.id]), IV.spec(51, 2)]) },
                    fire: { $0.guess(0, .higher) },   // ♦ carrier, ♦ top elsewhere
                    expect: { e, _, c in
                        XCTAssertEqual(e.board.pileSize(0), 2 + w, "\(c): own pile latched +\(w)")
                        XCTAssertEqual(e.board.pileSize(1), 1 + w, "\(c): the matching pile latched too")
                        XCTAssertEqual(e.board.pileSize(2), 1, "\(c): the off-suit pile untouched")
                    }),
                IV.Scenario("edge-noMatchKeepsSticker", allowed: [.guesses, .deck, .board],
                    build: { IV.engine(tops: [IV.spec(1, 5, "♠"), IV.spec(2, 6, "♥"), IV.spec(3, 6, "♣")],
                                       deckOrder: [IV.spec(50, 9, "♦", [def.id]), IV.spec(51, 2)]) },
                    fire: { $0.guess(0, .higher) },
                    expect: { e, _, c in
                        XCTAssertEqual(e.board.pileSize(0), 2, "\(c): no latch on a missed bet")
                        XCTAssertTrue(e.board.top(0)!.stickers.contains { $0.type == def.id },
                                      "\(c): v7.07 — a keeper's missed bet converts nothing; the sticker stays")
                    }),
                killConverts(def),
                IV.Scenario("mustNotFire-passiveWeightRetired", allowed: [],
                    build: { IV.engine(tops: [IV.spec(1, 5, "♦", [def.id]), IV.spec(2, 6), IV.spec(3, 6)],
                                       deckOrder: [IV.spec(50, 9)]) },
                    fire: { _ in },
                    expect: { e, _, c in
                        XCTAssertEqual(e.board.pileSize(0), 1,
                                       "\(c): merely WEARING Heavy adds nothing now")
                    }),
            ]

        case "shuffle":
            return landingFamily(def, allowed: [.deck],
                expect: { e, _, c in
                    XCTAssertEqual(e.run.pendingActions.first?.kind, "shuffle",
                                   "\(c): the OPTIONAL shuffle is offered")
                },
                expectNoFire: { e, _, c in
                    XCTAssertTrue(e.run.pendingActions.isEmpty, "\(c)")
                })
                + [IV.Scenario("mustNotFire-singleCardPile", allowed: [.guesses, .deck, .board, .deaths],
                    build: { IV.engine(tops: [IV.spec(1, 9), IV.spec(2, 6), IV.spec(3, 6)],
                                       deckOrder: [IV.spec(50, 2, "♠", ["shuffle"]), IV.spec(51, 3)]) },
                    fire: { $0.guess(0, .lower) },   // correct: lands, pile = 2 cards → offers
                    expect: { e, _, c in
                        XCTAssertEqual(e.run.pendingActions.count, 1, "\(c)")
                    })]

        case "donate":
            return [
                IV.Scenario("trigger-equalisesTheBoard", allowed: [.board, .deck, .guesses],
                    build: {
                        let e = IV.engine(tops: [IV.spec(1, 5, "♠"), IV.spec(2, 6, "♠"), IV.spec(3, 6, "♦")],
                                          deckOrder: [IV.spec(50, 9, "♠", ["donate"]), IV.spec(51, 2)])
                        e.board.piles[0].cards.append(DeckManager.toCard(IV.spec(90, 7), data: data))
                        e.board.piles[0].cards.append(DeckManager.toCard(IV.spec(91, 8), data: data))
                        return e
                    },
                    fire: { $0.guess(0, .higher) },   // ♠ carrier → equalise (v7.07: any landing)
                    expect: { e, _, c in
                        let sizes = (0..<3).filter { e.board.isActive($0) }.map { e.board.pileSize($0) }
                        XCTAssertLessThanOrEqual((sizes.max() ?? 0) - (sizes.min() ?? 0), 1,
                                                 "\(c): every alive pile within 1 of the rest")
                    }),
                killConverts(def),
                IV.Scenario("trigger-noMatchStillEqualises", allowed: [.board, .deck, .guesses],
                    build: {
                        let e = IV.engine(tops: [IV.spec(1, 5, "♥"), IV.spec(2, 6, "♦"), IV.spec(3, 6, "♣")],
                                          deckOrder: [IV.spec(50, 9, "♠", ["donate"]), IV.spec(51, 2)])
                        e.board.piles[1].cards.append(DeckManager.toCard(IV.spec(90, 7, "♦"), data: data))
                        e.board.piles[2].cards.append(DeckManager.toCard(IV.spec(91, 7, "♣"), data: data))
                        return e
                    },
                    fire: { $0.guess(0, .higher) },
                    expect: { e, _, c in
                        let sizes = (0..<3).filter { e.board.isActive($0) }.map { e.board.pileSize($0) }
                        XCTAssertLessThanOrEqual((sizes.max() ?? 0) - (sizes.min() ?? 0), 1,
                                                 "\(c): v7.07 — equalises on ANY landing, no suit bet")
                        XCTAssertTrue(e.board.top(0)!.stickers.contains { $0.type == "donate" },
                                      "\(c): …and the sticker stays")
                    }),
                IV.Scenario("mustNotFire", allowed: [.board, .deck, .guesses],
                    build: { IV.engine(tops: [IV.spec(1, 5), IV.spec(2, 6), IV.spec(3, 6)],
                                       deckOrder: [IV.spec(50, 9), IV.spec(51, 2)]) },
                    fire: { $0.guess(0, .higher) },
                    expect: { e, f, c in
                        XCTAssertEqual(e.board.piles[1].cards.count, f.pileCounts[1], "\(c)")
                    }),
            ]

        case "tribute":
            let count = def.int("tributeCount", 0) != 0 ? def.int("tributeCount", 0) : 1
            let cost = def.num("coinCost", 0)
            return [
                IV.Scenario("trigger", allowed: [.deck, .board, .coins, .guesses],
                    build: { IV.engine(tops: [IV.spec(1, 5), IV.spec(2, 6), IV.spec(3, 6)],
                                       deckOrder: [IV.spec(50, 9, "♠", [def.id]), IV.spec(51, 2),
                                                   IV.spec(52, 3), IV.spec(53, 4)]) },
                    fire: { $0.guess(0, .higher) },
                    expect: { e, f, c in
                        XCTAssertEqual(e.board.piles[0].cards.count, f.pileCounts[0] + 1 + count,
                                       "\(c): buried \(count) automatically")
                        XCTAssertEqual(e.run.bonusCoins, f.bonusCoins - cost,
                                       "\(c): charged its \(cost) coin toll")
                    }),
                IV.Scenario("edge-emptyDeckStillTolls", allowed: [.deck, .board, .coins, .guesses],
                    build: { IV.engine(tops: [IV.spec(1, 5), IV.spec(2, 6), IV.spec(3, 6)],
                                       deckOrder: [IV.spec(50, 9, "♠", [def.id])]) },
                    fire: { $0.guess(0, .higher) },
                    expect: { e, f, c in
                        XCTAssertEqual(e.run.bonusCoins, f.bonusCoins - cost,
                                       "\(c): the toll charges; the empty deck buries nothing")
                    }, skipSnapshot: true),
                IV.Scenario("mustNotFire", allowed: [.deck, .board, .guesses],
                    build: { IV.engine(tops: [IV.spec(1, 5), IV.spec(2, 6), IV.spec(3, 6)],
                                       deckOrder: [IV.spec(50, 9), IV.spec(51, 2)]) },
                    fire: { $0.guess(0, .higher) },
                    expect: { e, f, c in
                        XCTAssertEqual(e.run.bonusCoins, f.bonusCoins, "\(c)")
                    }),
            ]

        // Curse stickers are exhaustively covered in CurseTests — map them to
        // a representative trigger + must-not-fire here so the completeness
        // contract sees them (their deep suites already ran).
        case "trapdoor", "shrink", "mute", "blockHigher", "blockLower", "spoiler", "drainShield", "flatline",
             "magnet", "jammer", "peeler", "drainBase", "malfunction", "saboteur",
             "reaper", "peelRandom":   // v7.32: the top-state pair (deep suites in V732BatchTests)
            return curseSummary(def)

        default:
            return nil
        }
    }

    /// Compact curse mapping (the full behavior suites live in CurseTests).
    static func curseSummary(_ def: ItemDef) -> [IV.Scenario] {
        [
            IV.Scenario("trigger-representative", allowed: .all,
                build: { IV.engine(tops: [IV.spec(1, 5), IV.spec(2, 6), IV.spec(3, 6)],
                                   deckOrder: [IV.spec(50, 9, "♠", [def.id]), IV.spec(51, 2)],
                                   pillars: ["prime", nil, nil], bases: ["spadePeek", nil, nil],
                                   sameCharge: true) },
                fire: { $0.guess(0, .higher) },
                expect: { e, _, c in
                    XCTAssertEqual(e.board.top(0)?.id ?? -1, 50, "\(c): the cursed card landed")
                }),
            IV.Scenario("edge-lastCard", allowed: .all,
                build: { IV.engine(tops: [IV.spec(1, 5), IV.spec(2, 6), IV.spec(3, 6)],
                                   deckOrder: [IV.spec(50, 9, "♠", [def.id])]) },
                fire: { $0.guess(0, .higher) },
                expect: { _, _, _ in }, skipSnapshot: true),
            IV.Scenario("mustNotFire-clean", allowed: [.guesses, .deck, .board, .coins],
                build: { IV.engine(tops: [IV.spec(1, 5), IV.spec(2, 6), IV.spec(3, 6)],
                                   deckOrder: [IV.spec(50, 9), IV.spec(51, 2)],
                                   sameCharge: true) },
                fire: { $0.guess(0, .higher) },
                expect: { e, _, c in
                    XCTAssertTrue(e.sameCharge, "\(c): a clean landing drains nothing")
                    XCTAssertEqual(e.run.basesUsed?[0], false, "\(c)")
                }),
        ]
    }
}
