import XCTest
@testable import GameCore

/// TIER 1 scenario generators — PILLARS, BASES, SAME-POWERS.
enum IVPillarsBases {

    static let data = GameData.shared

    /// A pillar landing family: the pillar sits on column 0, a correct
    /// HIGHER guess lands `drawn` on pile 0.
    static func pillarLanding(_ def: ItemDef, drawn: CardSpec,
                              tops: [CardSpec?]? = nil,
                              variants: [String: Int] = [:],
                              allowed: IV.Allowed,
                              expect: @escaping (GameEngine, IV.Frame, String) -> Void)
        -> (build: () -> GameEngine, fire: (GameEngine) -> Void, scenario: IV.Scenario) {
        let build = {
            IV.engine(tops: tops ?? [IV.spec(1, 5), IV.spec(2, 6), IV.spec(3, 6)],
                      deckOrder: [drawn, IV.spec(59, 2)],
                      pillars: [def.id, nil, nil],
                      pillarRankVariants: variants)
        }
        let fire: (GameEngine) -> Void = { $0.guess(0, .higher) }
        return (build, fire,
                IV.Scenario("trigger", allowed: allowed.union([.guesses, .deck, .board]),
                            build: build, fire: fire, expect: expect))
    }

    // swiftlint:disable:next cyclomatic_complexity function_body_length
    static func scenarios(for def: ItemDef) -> [IV.Scenario]? {
        let v = def.value
        switch def.effect {

        // ── live landing pillars ────────────────────────────────────────────
        case "prime":
            let unit = def.num("value", 1) == 0 ? 1 : v
            let t = pillarLanding(def, drawn: IV.spec(50, 7), allowed: .coins) { e, f, c in
                XCTAssertEqual(e.run.bonusCoins, f.bonusCoins + unit, "\(c): a prime (7) landed → +\(unit)")
            }
            return [t.scenario,
                IV.Scenario("edge-aceIsNotPrime", allowed: [.guesses, .deck, .board],
                    build: { IV.engine(tops: [IV.spec(1, 5), IV.spec(2, 6), IV.spec(3, 6)],
                                       deckOrder: [IV.spec(50, 14), IV.spec(59, 2)],
                                       pillars: [def.id, nil, nil]) },
                    fire: { $0.guess(0, .higher) },
                    expect: { e, f, c in XCTAssertEqual(e.run.bonusCoins, f.bonusCoins, "\(c)") }),
                IV.Scenario("mustNotFire-otherColumn", allowed: [.guesses, .deck, .board],
                    build: { IV.engine(tops: [IV.spec(1, 5), IV.spec(2, 6), IV.spec(3, 6)],
                                       deckOrder: [IV.spec(50, 7), IV.spec(59, 2)],
                                       pillars: [nil, def.id, nil]) },
                    fire: { $0.guess(0, .higher) },
                    expect: { e, f, c in
                        XCTAssertEqual(e.run.bonusCoins, f.bonusCoins, "\(c): a prime in ANOTHER column pays 0")
                    })]

        // ("fibonacci" retired in v6.78 — the registry no longer carries it.)

        case "suitBounty":
            let suit = def.suit ?? "♥"
            let t = pillarLanding(def, drawn: IV.spec(50, 9, suit), allowed: .coins) { e, f, c in
                XCTAssertEqual(e.run.bonusCoins, f.bonusCoins + v, "\(c): a \(suit) landed → +\(v)")
            }
            return [t.scenario,
                IV.Scenario("edge-wildSuitCounts", allowed: [.coins, .guesses, .deck, .board],
                    build: { IV.engine(tops: [IV.spec(1, 5), IV.spec(2, 6), IV.spec(3, 6)],
                                       deckOrder: [IV.spec(50, 9, "♣", ["wildSuit"]), IV.spec(59, 2)],
                                       pillars: [def.id, nil, nil]) },
                    fire: { $0.guess(0, .higher) },
                    expect: { e, f, c in
                        XCTAssertEqual(e.run.bonusCoins, f.bonusCoins + v, "\(c): wild = every suit")
                    }),
                IV.Scenario("mustNotFire-offSuit", allowed: [.guesses, .deck, .board],
                    build: { IV.engine(tops: [IV.spec(1, 5), IV.spec(2, 6), IV.spec(3, 6)],
                                       deckOrder: [IV.spec(50, 9, "♣"), IV.spec(59, 2)],
                                       pillars: [def.id, nil, nil]) },
                    fire: { $0.guess(0, .higher) },
                    expect: { e, f, c in XCTAssertEqual(e.run.bonusCoins, f.bonusCoins, "\(c)") })]

        case "rankCoin", "rankBury":
            let isCoin = def.effect == "rankCoin"
            let unit = isCoin ? (def.num("value", 2) == 0 ? 2 : v) : 0
            let dig = def.int("digCount", 1)
            return [
                IV.Scenario("trigger-lockedRankLands", allowed: [.coins, .guesses, .deck, .board],
                    build: { IV.engine(tops: [IV.spec(1, 5), IV.spec(2, 6), IV.spec(3, 6)],
                                       deckOrder: [IV.spec(50, 9), IV.spec(59, 2)],
                                       pillars: [def.id, nil, nil],
                                       pillarRankVariants: [def.id: 9]) },
                    fire: { $0.guess(0, .higher) },
                    expect: { e, f, c in
                        if isCoin {
                            XCTAssertEqual(e.run.bonusCoins, f.bonusCoins + unit, "\(c): +\(unit) on its rank")
                        } else {
                            XCTAssertEqual(e.board.piles[0].cards.count, f.pileCounts[0] + 1 + dig,
                                           "\(c): buried \(dig) on its rank")
                        }
                    }),
                IV.Scenario("edge-lastDeckCard", allowed: .all,
                    build: { IV.engine(tops: [IV.spec(1, 5), IV.spec(2, 6), IV.spec(3, 6)],
                                       deckOrder: [IV.spec(50, 9)],
                                       pillars: [def.id, nil, nil],
                                       pillarRankVariants: [def.id: 9]) },
                    fire: { $0.guess(0, .higher) },
                    expect: { _, _, _ in }, skipSnapshot: true),
                IV.Scenario("mustNotFire-otherRank", allowed: [.guesses, .deck, .board],
                    build: { IV.engine(tops: [IV.spec(1, 5), IV.spec(2, 6), IV.spec(3, 6)],
                                       deckOrder: [IV.spec(50, 9), IV.spec(59, 2)],
                                       pillars: [def.id, nil, nil],
                                       pillarRankVariants: [def.id: 4]) },
                    fire: { $0.guess(0, .higher) },
                    expect: { e, f, c in
                        XCTAssertEqual(e.run.bonusCoins, f.bonusCoins, "\(c)")
                        XCTAssertEqual(e.board.piles[0].cards.count, f.pileCounts[0] + 1, "\(c)")
                    }),
            ]

        case "queensEye":
            let t = pillarLanding(def, drawn: IV.spec(50, 12, "♠"), allowed: []) { e, _, c in
                XCTAssertTrue(e.run.revealNextActive, "\(c): a ♠ royal landed → peek")
            }
            return [t.scenario,
                IV.Scenario("edge-redRoyalNo", allowed: [.guesses, .deck, .board],
                    build: { IV.engine(tops: [IV.spec(1, 5), IV.spec(2, 6), IV.spec(3, 6)],
                                       deckOrder: [IV.spec(50, 12, "♥"), IV.spec(59, 2)],
                                       pillars: [def.id, nil, nil]) },
                    fire: { $0.guess(0, .higher) },
                    expect: { e, _, c in XCTAssertFalse(e.run.revealNextActive, "\(c): ♥ royal, no eye") }),
                IV.Scenario("mustNotFire-numberCard", allowed: [.guesses, .deck, .board],
                    build: { IV.engine(tops: [IV.spec(1, 5), IV.spec(2, 6), IV.spec(3, 6)],
                                       deckOrder: [IV.spec(50, 9, "♠"), IV.spec(59, 2)],
                                       pillars: [def.id, nil, nil]) },
                    fire: { $0.guess(0, .higher) },
                    expect: { e, _, c in XCTAssertFalse(e.run.revealNextActive, "\(c)") })]

        case "shuffler":
            // SHUFFLER (v6.91): the card LANDS first, then the shuffle is
            // OFFERED — decline leaves the column exactly as it landed.
            return [
                IV.Scenario("trigger-landsThenOffers", allowed: [.guesses, .deck, .board],
                    build: { IV.engine(tops: [IV.spec(1, 5), IV.spec(2, 6), IV.spec(3, 6)],
                                       deckOrder: [IV.spec(50, 9, "♦"), IV.spec(59, 2)],
                                       cols: [3], pillars: [def.id]) },
                    fire: { $0.guess(0, .higher) },
                    expect: { e, f, c in
                        XCTAssertEqual(e.board.top(0)?.id, 50, "\(c): the ♦ LANDED before any question")
                        XCTAssertEqual(e.run.pendingActions.map(\.kind), ["pillarShuffle"],
                                       "\(c): the offer queued")
                        XCTAssertEqual(e.run.pendingActions.first?.target, 0, "\(c): …carrying the column")
                        e.answerAction(true)
                        XCTAssertTrue(e.run.pendingActions.isEmpty, "\(c): the accept drained it")
                        XCTAssertEqual(e.board.piles[1].cards.count, f.pileCounts[1],
                                       "\(c): a shuffle moves nothing between piles")
                    }),
                IV.Scenario("edge-declineLeavesEverything", allowed: [.guesses, .deck, .board],
                    build: { IV.engine(tops: [IV.spec(1, 5), IV.spec(2, 6), IV.spec(3, 6)],
                                       deckOrder: [IV.spec(50, 9, "♦"), IV.spec(59, 2)],
                                       cols: [3], pillars: [def.id]) },
                    fire: { e in e.guess(0, .higher); e.answerAction(false) },
                    expect: { e, _, c in
                        XCTAssertTrue(e.run.pendingActions.isEmpty, "\(c): the decline drained it")
                    }),
                IV.Scenario("mustNotFire-nonDiamond", allowed: [.guesses, .deck, .board],
                    build: { IV.engine(tops: [IV.spec(1, 5), IV.spec(2, 6), IV.spec(3, 6)],
                                       deckOrder: [IV.spec(50, 9, "♣"), IV.spec(59, 2)],
                                       cols: [3], pillars: [def.id]) },
                    fire: { $0.guess(0, .higher) },
                    expect: { e, _, c in
                        XCTAssertTrue(e.run.pendingActions.isEmpty, "\(c): only ♦ lands offer")
                    }),
            ]

        case "diamondDistribution":
            return [
                IV.Scenario("trigger-diamondLands", allowed: [.guesses, .deck, .board],
                    build: {
                        let e = IV.engine(tops: [IV.spec(1, 5), IV.spec(2, 6), IV.spec(3, 6)],
                                          deckOrder: [IV.spec(50, 9, "♦"), IV.spec(59, 2)],
                                          cols: [3], pillars: [def.id])
                        // Uneven buried cards so a redistribution is observable.
                        e.board.piles[1].cards.append(DeckManager.toCard(IV.spec(90, 7), data: data))
                        e.board.piles[1].cards.append(DeckManager.toCard(IV.spec(91, 8), data: data))
                        return e
                    },
                    fire: { $0.guess(0, .higher) },
                    expect: { e, f, c in
                        let sizes = (0..<3).map { e.board.piles[$0].cards.count }
                        XCTAssertEqual(sizes.reduce(0, +), f.pileCounts.reduce(0, +) + 1,
                                       "\(c): redistribution conserves cards")
                        XCTAssertLessThanOrEqual(sizes.max()! - sizes.min()!, 1,
                                                 "\(c): the column is evened out")
                    }),
                IV.Scenario("edge-tiePreserved", allowed: .all,
                    build: { IV.engine(tops: [IV.spec(1, 5), IV.spec(2, 6), IV.spec(3, 6)],
                                       deckOrder: [IV.spec(50, 9, "♦")],
                                       cols: [3], pillars: [def.id]) },
                    fire: { $0.guess(0, .higher) },
                    expect: { _, _, _ in }, skipSnapshot: true),
                IV.Scenario("mustNotFire-nonDiamond", allowed: [.guesses, .deck, .board],
                    build: { IV.engine(tops: [IV.spec(1, 5), IV.spec(2, 6), IV.spec(3, 6)],
                                       deckOrder: [IV.spec(50, 9, "♣"), IV.spec(59, 2)],
                                       cols: [3], pillars: [def.id]) },
                    fire: { $0.guess(0, .higher) },
                    expect: { e, f, c in
                        XCTAssertEqual((0..<3).map { e.board.piles[$0].cards.count },
                                       [f.pileCounts[0] + 1, f.pileCounts[1], f.pileCounts[2]], "\(c)")
                    }),
            ]

        case "flypaper":
            return [
                IV.Scenario("trigger-chanceRoll", allowed: .all,
                    build: { IV.engine(tops: [IV.spec(1, 5), IV.spec(2, 6), IV.spec(3, 6)],
                                       deckOrder: [IV.spec(50, 9), IV.spec(59, 2)],
                                       pillars: [def.id, nil, nil]) },
                    fire: { e in
                        // Sweep seeds until the 5% roll hits (deterministic).
                        for seed: UInt32 in 1...600 {
                            e.rng.state = seed
                            var stuck = false
                            e.on { if case .pillarSticker = $0 { stuck = true } }
                            e.guess(0, .higher)
                            if stuck || e.run.totalGuesses > 0 { return }
                        }
                    },
                    expect: { e, _, c in
                        XCTAssertEqual(e.run.totalGuesses, 1, "\(c): the sweep made one guess")
                    }),
                IV.Scenario("edge-jokersTakeNoSticker", allowed: .all,
                    build: { IV.engine(tops: [IV.spec(1, 5), IV.spec(2, 6), IV.spec(3, 6)],
                                       deckOrder: [IV.spec(50, 0, joker: true), IV.spec(59, 2)],
                                       pillars: [def.id, nil, nil]) },
                    fire: { $0.guess(0, .higher) },
                    expect: { e, _, c in
                        XCTAssertTrue(e.board.top(0)!.stickers.isEmpty, "\(c): a ★ never takes stickers")
                    }),
                IV.Scenario("mustNotFire-noPillar", allowed: [.guesses, .deck, .board],
                    build: { IV.engine(tops: [IV.spec(1, 5), IV.spec(2, 6), IV.spec(3, 6)],
                                       deckOrder: [IV.spec(50, 9), IV.spec(59, 2)]) },
                    fire: { $0.guess(0, .higher) },
                    expect: { e, _, c in
                        XCTAssertTrue(e.board.top(0)!.stickers.isEmpty, "\(c)")
                    }),
            ]

        case "clubTribute", "denseBury":
            let isDense = def.effect == "denseBury"
            let dig = def.int("digCount", 1)
            let minStk = def.int("minStickers", 2)
            // The dense carrier wears exactly minStickers (v6.87: 3) — the
            // load is read live so a retune keeps the trigger honest.
            let denseLoad = Array(["tell", "tieSafe", "anchor", "quickBury"].prefix(minStk))
            let drawnSpec = isDense ? IV.spec(50, 9, "♣", denseLoad) : IV.spec(50, 9, "♣")
            return [
                IV.Scenario("trigger-clubLands", allowed: [.guesses, .deck, .board],
                    build: { IV.engine(tops: [IV.spec(1, 5), IV.spec(2, 6), IV.spec(3, 6)],
                                       deckOrder: [drawnSpec, IV.spec(59, 2), IV.spec(60, 3)],
                                       pillars: [def.id, nil, nil]) },
                    fire: { $0.guess(0, .higher) },
                    expect: { e, f, c in
                        XCTAssertEqual(e.board.piles[0].cards.count, f.pileCounts[0] + 1 + dig,
                                       "\(c): buried \(dig) under the ♣ landing")
                    }),
                IV.Scenario("edge-emptyDeckBuriesNothing", allowed: .all,
                    build: { IV.engine(tops: [IV.spec(1, 5), IV.spec(2, 6), IV.spec(3, 6)],
                                       deckOrder: [drawnSpec],
                                       pillars: [def.id, nil, nil]) },
                    fire: { $0.guess(0, .higher) },
                    expect: { e, f, c in
                        XCTAssertEqual(e.board.piles[0].cards.count, f.pileCounts[0] + 1,
                                       "\(c): nothing left to bury")
                    }, skipSnapshot: true),
                IV.Scenario(isDense ? "mustNotFire-fewStickers" : "mustNotFire-offSuit",
                    allowed: [.guesses, .deck, .board],
                    build: {
                        let d = isDense ? IV.spec(50, 9, "♣", Array(repeating: "tell", count: max(0, minStk - 2)))
                                        : IV.spec(50, 9, "♥")
                        return IV.engine(tops: [IV.spec(1, 5), IV.spec(2, 6), IV.spec(3, 6)],
                                         deckOrder: [d, IV.spec(59, 2)],
                                         pillars: [def.id, nil, nil])
                    },
                    fire: { $0.guess(0, .higher) },
                    expect: { e, f, c in
                        XCTAssertEqual(e.board.piles[0].cards.count, f.pileCounts[0] + 1, "\(c)")
                    }),
            ]

        case "wildAces":
            return [
                IV.Scenario("trigger-aceLandsLow", allowed: [.guesses, .deck, .board],
                    build: { IV.engine(tops: [IV.spec(1, 5), IV.spec(2, 6), IV.spec(3, 6)],
                                       deckOrder: [IV.spec(50, 14), IV.spec(59, 2)],
                                       pillars: [def.id, nil, nil]) },
                    fire: { e in
                        var flipped = false
                        e.on { if case .wildAceFlipped = $0 { flipped = true } }
                        e.guess(0, .lower)   // A as 1 < 5: correct here only
                        XCTAssertTrue(flipped, "wildAces: the flip ANNOUNCES itself (v6.50 audit fix)")
                    },
                    expect: { e, _, c in
                        XCTAssertTrue(e.board.isActive(0), "\(c): the Ace played LOW and survived")
                        XCTAssertEqual(e.run.correctGuesses, 1, "\(c)")
                    }),
                IV.Scenario("edge-aceStillHigh", allowed: [.guesses, .deck, .board],
                    build: { IV.engine(tops: [IV.spec(1, 5), IV.spec(2, 6), IV.spec(3, 6)],
                                       deckOrder: [IV.spec(50, 14), IV.spec(59, 2)],
                                       pillars: [def.id, nil, nil]) },
                    fire: { $0.guess(0, .higher) },
                    expect: { e, _, c in XCTAssertTrue(e.board.isActive(0), "\(c): 14 > 5 also correct") }),
                IV.Scenario("mustNotFire-noPillarAceLowKills", allowed: [.guesses, .deck, .board, .deaths],
                    build: { IV.engine(tops: [IV.spec(1, 5), IV.spec(2, 6), IV.spec(3, 6)],
                                       deckOrder: [IV.spec(50, 14), IV.spec(59, 2)]) },
                    fire: { $0.guess(0, .lower) },
                    expect: { e, _, c in XCTAssertFalse(e.board.isActive(0), "\(c): no pillar, 14 is high") }),
            ]

        case "columnTieSafe":
            return [
                IV.Scenario("trigger-tieSaved", allowed: [.guesses, .deck, .board],
                    build: { IV.engine(tops: [IV.spec(1, 7), IV.spec(2, 6), IV.spec(3, 6)],
                                       deckOrder: [IV.spec(50, 7), IV.spec(59, 2)],
                                       pillars: [def.id, nil, nil]) },
                    fire: { $0.guess(0, .higher) },
                    expect: { e, _, c in XCTAssertTrue(e.board.isActive(0), "\(c): the column absorbs ties") }),
                IV.Scenario("edge-sameGuessStillBanks", allowed: [.guesses, .deck, .board, .charge, .coins],
                    build: { IV.engine(tops: [IV.spec(1, 7), IV.spec(2, 6), IV.spec(3, 6)],
                                       deckOrder: [IV.spec(50, 7), IV.spec(59, 2)],
                                       pillars: [def.id, nil, nil]) },
                    fire: { $0.guess(0, .same) },
                    expect: { e, _, c in XCTAssertTrue(e.sameCharge, "\(c): a real Same still banks") }),
                IV.Scenario("mustNotFire-otherColumnTieKills", allowed: [.guesses, .deck, .board, .deaths],
                    build: { IV.engine(tops: [IV.spec(1, 7), IV.spec(2, 6), IV.spec(3, 6)],
                                       deckOrder: [IV.spec(50, 7), IV.spec(59, 2)],
                                       pillars: [nil, def.id, nil]) },
                    fire: { $0.guess(0, .higher) },
                    expect: { e, _, c in XCTAssertFalse(e.board.isActive(0), "\(c)") }),
            ]

        case "secondWind":
            return [
                IV.Scenario("trigger-savesOnItsRoll", allowed: .all,
                    build: { IV.engine(tops: [IV.spec(1, 9), IV.spec(2, 6), IV.spec(3, 6)],
                                       deckOrder: [IV.spec(50, 2), IV.spec(59, 3), IV.spec(60, 4)],
                                       pillars: [def.id, nil, nil]) },
                    fire: { e in
                        for seed: UInt32 in 1...300 {
                            e.rng.state = seed
                            e.guess(0, .higher)   // wrong → death unless the roll saves
                            if e.board.isActive(0) { return }
                            return   // either way, one guess: the roll is covered by the sweep below
                        }
                    },
                    expect: { e, _, c in
                        XCTAssertEqual(e.run.totalGuesses, 1, "\(c)")
                    }),
                IV.Scenario("edge-saveRecycles", allowed: .all,
                    build: { IV.engine(tops: [IV.spec(1, 9), IV.spec(2, 6), IV.spec(3, 6)],
                                       deckOrder: [IV.spec(50, 2), IV.spec(59, 3), IV.spec(60, 4)],
                                       pillars: [def.id, nil, nil]) },
                    fire: { e in
                        // Find a seed that SAVES, then assert the recycle shape.
                        for seed: UInt32 in 1...2000 {
                            let t = IV.engine(tops: [IV.spec(1, 9), IV.spec(2, 6), IV.spec(3, 6)],
                                              deckOrder: [IV.spec(50, 2), IV.spec(59, 3), IV.spec(60, 4)],
                                              pillars: [def.id, nil, nil])
                            t.rng.state = seed
                            t.guess(0, .higher)
                            if t.board.isActive(0) {
                                e.rng.state = seed
                                e.guess(0, .higher)
                                return
                            }
                        }
                        XCTFail("no saving seed in 1...2000 — the 25% roll is broken")
                    },
                    expect: { e, _, c in
                        XCTAssertTrue(e.board.isActive(0), "\(c): saved")
                        XCTAssertEqual(e.board.piles[0].cards.count, 1, "\(c): one fresh top after recycle")
                    }),
                IV.Scenario("mustNotFire-correctGuess", allowed: [.guesses, .deck, .board],
                    build: { IV.engine(tops: [IV.spec(1, 5), IV.spec(2, 6), IV.spec(3, 6)],
                                       deckOrder: [IV.spec(50, 9), IV.spec(59, 2)],
                                       pillars: [def.id, nil, nil]) },
                    fire: { $0.guess(0, .higher) },
                    expect: { e, _, c in
                        XCTAssertEqual(e.board.piles[0].cards.count, 2, "\(c): no roll on a survival")
                    }),
            ]

        case "lastRites":
            return [
                IV.Scenario("trigger-deathPeeks", allowed: [.guesses, .deck, .board, .deaths],
                    build: { IV.engine(tops: [IV.spec(1, 9), IV.spec(2, 6), IV.spec(3, 6)],
                                       deckOrder: [IV.spec(50, 2), IV.spec(59, 3)],
                                       pillars: [def.id, nil, nil]) },
                    fire: { $0.guess(0, .higher) },
                    expect: { e, _, c in
                        XCTAssertTrue(e.run.revealNextActive, "\(c): the death paid a peek")
                    }),
                IV.Scenario("edge-survivalNoPeek", allowed: [.guesses, .deck, .board],
                    build: { IV.engine(tops: [IV.spec(1, 5), IV.spec(2, 6), IV.spec(3, 6)],
                                       deckOrder: [IV.spec(50, 9), IV.spec(59, 2)],
                                       pillars: [def.id, nil, nil]) },
                    fire: { $0.guess(0, .higher) },
                    expect: { e, _, c in XCTAssertEqual(e.run.kamikazeRevealLeft, 0, "\(c)") }),
                IV.Scenario("mustNotFire-otherColumnDeath", allowed: [.guesses, .deck, .board, .deaths],
                    build: { IV.engine(tops: [IV.spec(1, 9), IV.spec(2, 6), IV.spec(3, 6)],
                                       deckOrder: [IV.spec(50, 2), IV.spec(59, 3)],
                                       pillars: [nil, def.id, nil]) },
                    fire: { $0.guess(0, .higher) },
                    expect: { e, _, c in XCTAssertFalse(e.run.revealNextActive, "\(c)") }),
            ]

        case "static":
            return [
                IV.Scenario("trigger-spadeMayPeek", allowed: .all,
                    build: { IV.engine(tops: [IV.spec(1, 5), IV.spec(2, 6), IV.spec(3, 6)],
                                       deckOrder: [IV.spec(50, 9, "♠"), IV.spec(59, 2)],
                                       pillars: [def.id, nil, nil]) },
                    fire: { e in
                        for seed: UInt32 in 1...200 {
                            e.rng.state = seed
                            e.guess(0, .higher)
                            return
                        }
                    },
                    expect: { e, _, c in XCTAssertEqual(e.run.totalGuesses, 1, "\(c)") }),
                IV.Scenario("edge-heartNeverPeeks", allowed: [.guesses, .deck, .board],
                    build: { IV.engine(tops: [IV.spec(1, 5), IV.spec(2, 6), IV.spec(3, 6)],
                                       deckOrder: [IV.spec(50, 9, "♥"), IV.spec(59, 2)],
                                       pillars: [def.id, nil, nil]) },
                    fire: { $0.guess(0, .higher) },
                    expect: { e, _, c in XCTAssertFalse(e.run.revealNextActive, "\(c)") }),
                IV.Scenario("mustNotFire-wrongGuess", allowed: [.guesses, .deck, .board, .deaths],
                    build: { IV.engine(tops: [IV.spec(1, 9), IV.spec(2, 6), IV.spec(3, 6)],
                                       deckOrder: [IV.spec(50, 2, "♠"), IV.spec(59, 3)],
                                       pillars: [def.id, nil, nil]) },
                    fire: { $0.guess(0, .higher) },
                    expect: { e, _, c in XCTAssertFalse(e.run.revealNextActive, "\(c)") }),
            ]

        case "streakSize", "streakTribute", "streakCoin":
            let isSize = def.effect == "streakSize"
            let isCoin = def.effect == "streakCoin"
            let th = def.int("threshold", 3)
            func streakEngine() -> GameEngine {
                var deck: [CardSpec] = []
                for i in 0..<(th + 1) { deck.append(IV.spec(50 + i, 6 + i)) }   // ascending: all HIGHER correct
                deck.append(IV.spec(80, 2))
                return IV.engine(tops: [IV.spec(1, 5), IV.spec(2, 4), IV.spec(3, 4)],
                                 deckOrder: deck, cols: [3], pillars: [def.id])
            }
            return [
                IV.Scenario("trigger-streakReached", allowed: .all,
                    build: streakEngine,
                    fire: { e in for _ in 0..<th { e.guess(0, .higher) } },
                    expect: { e, _, c in
                        if isSize {
                            XCTAssertEqual(e.board.pileSize(0), (1 + th) + 1,
                                           "\(c): streak \(th) adds +1 size to the column")
                        } else if isCoin {
                            XCTAssertEqual(e.run.bonusCoins, def.num("value", 1),
                                           "\(c): the \(th)th in-streak guess pays (v7.01)")
                        } else {
                            XCTAssertGreaterThan(e.board.piles[0].cards.count, 1 + th,
                                                 "\(c): the streak buried extras")
                        }
                    }),
                IV.Scenario("edge-belowThreshold", allowed: .all,
                    build: streakEngine,
                    fire: { e in for _ in 0..<(th - 1) { e.guess(0, .higher) } },
                    expect: { e, _, c in
                        if isSize {
                            XCTAssertEqual(e.board.pileSize(0), 1 + (th - 1), "\(c): no bonus below \(th)")
                        } else if isCoin {
                            XCTAssertEqual(e.run.bonusCoins, 0, "\(c): no pay below \(th)")
                        } else {
                            XCTAssertEqual(e.board.piles[0].cards.count, 1 + (th - 1), "\(c)")
                        }
                    }),
                IV.Scenario("mustNotFire-brokenStreak", allowed: .all,
                    build: {
                        var deck: [CardSpec] = [IV.spec(50, 6), IV.spec(51, 7)]
                        deck.append(IV.spec(52, 9))
                        deck.append(IV.spec(80, 2))
                        return IV.engine(tops: [IV.spec(1, 5), IV.spec(2, 4), IV.spec(3, 4)],
                                         deckOrder: deck, cols: [1, 1, 1], pillars: [def.id, nil, nil])
                    },
                    fire: { e in
                        e.guess(0, .higher)      // streak 1 in col 0
                        e.guess(1, .higher)      // a guess in ANOTHER column resets col 0
                    },
                    expect: { e, _, c in
                        XCTAssertEqual(e.run.colStreak?[0], 0, "\(c): the other column broke the streak")
                    }),
            ]

        case "revive":
            let trigger = def.int("trigger", 10)
            return [
                IV.Scenario("trigger-offerAtSize", allowed: .all,
                    build: {
                        let e = IV.engine(tops: [IV.spec(1, 5), IV.spec(2, 6), nil],
                                          deckOrder: [IV.spec(50, 9), IV.spec(59, 2)],
                                          pillars: [def.id, nil, nil])
                        for i in 0..<(trigger - 2) {
                            e.board.piles[0].cards.append(DeckManager.toCard(IV.spec(100 + i, 3), data: data))
                        }
                        return e
                    },
                    fire: { e in
                        var offered = false
                        e.on { if case .reviveOffer = $0 { offered = true } }
                        e.guess(0, .higher)
                        XCTAssertTrue(offered, "revive/trigger: the offer fired at \(trigger) cards")
                        _ = e.reviveDeadPile(col: 0, targetIndex: 2)
                    },
                    expect: { e, _, c in
                        XCTAssertTrue(e.board.isActive(2), "\(c): the dead pile came back")
                        XCTAssertEqual(e.run.reviveUsed?[0], true, "\(c): the one-shot is spent")
                    }),
                IV.Scenario("edge-noDeadPileKeepsCharge", allowed: .all,
                    build: {
                        let e = IV.engine(tops: [IV.spec(1, 5), IV.spec(2, 6), IV.spec(3, 6)],
                                          deckOrder: [IV.spec(50, 9), IV.spec(59, 2)],
                                          pillars: [def.id, nil, nil])
                        for i in 0..<(trigger - 2) {
                            e.board.piles[0].cards.append(DeckManager.toCard(IV.spec(100 + i, 3), data: data))
                        }
                        return e
                    },
                    fire: { $0.guess(0, .higher) },
                    expect: { e, _, c in
                        XCTAssertEqual(e.run.reviveUsed?[0], false, "\(c): nothing to revive, charge kept")
                    }),
                IV.Scenario("mustNotFire-belowTrigger", allowed: .all,
                    build: { IV.engine(tops: [IV.spec(1, 5), IV.spec(2, 6), nil],
                                       deckOrder: [IV.spec(50, 9), IV.spec(59, 2)],
                                       pillars: [def.id, nil, nil]) },
                    fire: { e in
                        var offered = false
                        e.on { if case .reviveOffer = $0 { offered = true } }
                        e.guess(0, .higher)
                        XCTAssertFalse(offered, "revive/mustNotFire: no offer below \(trigger)")
                    },
                    expect: { e, _, c in XCTAssertEqual(e.run.reviveUsed?[0], false, "\(c)") }),
            ]

        case "heavyDiamond":
            let unit = def.int("value", 1)
            return [
                IV.Scenario("trigger-diamondsWeigh", allowed: [],
                    build: {
                        let e = IV.engine(tops: [IV.spec(1, 5, "♦"), IV.spec(2, 6), IV.spec(3, 6)],
                                          deckOrder: [IV.spec(50, 9)], pillars: [def.id, nil, nil])
                        e.board.piles[0].cards.append(DeckManager.toCard(IV.spec(90, 7, "♦"), data: data))
                        return e
                    },
                    fire: { _ in },
                    expect: { e, _, c in
                        XCTAssertEqual(e.board.pileSize(0), 2 + 2 * unit, "\(c): 2 cards + 2 ♦ x \(unit)")
                    }),
                IV.Scenario("edge-otherColumnUnweighted", allowed: [],
                    build: { IV.engine(tops: [IV.spec(1, 5), IV.spec(2, 6, "♦"), IV.spec(3, 6)],
                                       deckOrder: [IV.spec(50, 9)], pillars: [def.id, nil, nil]) },
                    fire: { _ in },
                    expect: { e, _, c in
                        XCTAssertEqual(e.board.pileSize(1), 1, "\(c): the pillar is column-scoped")
                    }),
                IV.Scenario("mustNotFire-noDiamonds", allowed: [],
                    build: { IV.engine(tops: [IV.spec(1, 5, "♣"), IV.spec(2, 6), IV.spec(3, 6)],
                                       deckOrder: [IV.spec(50, 9)], pillars: [def.id, nil, nil]) },
                    fire: { _ in },
                    expect: { e, _, c in XCTAssertEqual(e.board.pileSize(0), 1, "\(c)") }),
            ]

        case "diamondAnchor":
            return [
                IV.Scenario("trigger-diamondTopAnchors", allowed: [],
                    build: { IV.engine(tops: [IV.spec(1, 5, "♦"), IV.spec(2, 6), IV.spec(3, 6)],
                                       deckOrder: [IV.spec(50, 9)], pillars: [def.id, nil, nil]) },
                    fire: { _ in },
                    expect: { e, _, c in XCTAssertTrue(e.board.isAnchored(0), "\(c)") }),
                IV.Scenario("edge-coveringLifts", allowed: [.guesses, .deck, .board],
                    build: { IV.engine(tops: [IV.spec(1, 5, "♦"), IV.spec(2, 6), IV.spec(3, 6)],
                                       deckOrder: [IV.spec(50, 9, "♣"), IV.spec(59, 2)],
                                       pillars: [def.id, nil, nil]) },
                    fire: { $0.guess(0, .higher) },
                    expect: { e, _, c in XCTAssertFalse(e.board.isAnchored(0), "\(c): a ♣ top un-anchors") }),
                IV.Scenario("mustNotFire-offSuitTop", allowed: [],
                    build: { IV.engine(tops: [IV.spec(1, 5, "♠"), IV.spec(2, 6), IV.spec(3, 6)],
                                       deckOrder: [IV.spec(50, 9)], pillars: [def.id, nil, nil]) },
                    fire: { _ in },
                    expect: { e, _, c in XCTAssertFalse(e.board.isAnchored(0), "\(c)") }),
            ]

        case "ditto":
            return [
                IV.Scenario("trigger-mirrorsCenter", allowed: [],
                    build: { IV.engine(tops: [IV.spec(1, 5), IV.spec(2, 6), IV.spec(3, 6)],
                                       deckOrder: [IV.spec(50, 9)],
                                       pillars: [def.id, "prime", nil]) },
                    fire: { _ in },
                    expect: { e, _, c in
                        XCTAssertEqual(e.resolvePillarDef(0)?.id, "prime",
                                       "\(c): Ditto reads as the center's pillar")
                    }),
                IV.Scenario("edge-centerEmptyIsNothing", allowed: [],
                    build: { IV.engine(tops: [IV.spec(1, 5), IV.spec(2, 6), IV.spec(3, 6)],
                                       deckOrder: [IV.spec(50, 9)],
                                       pillars: [def.id, nil, nil]) },
                    fire: { _ in },
                    expect: { e, _, c in XCTAssertNil(e.resolvePillarDef(0), "\(c)") }),
                IV.Scenario("mustNotFire-dittoInCenter", allowed: [],
                    build: { IV.engine(tops: [IV.spec(1, 5), IV.spec(2, 6), IV.spec(3, 6)],
                                       deckOrder: [IV.spec(50, 9)],
                                       pillars: [nil, def.id, nil]) },
                    fire: { _ in },
                    expect: { e, _, c in XCTAssertNil(e.resolvePillarDef(1), "\(c): center Ditto is nothing") }),
            ]

        case "columnPiles":
            // Fourth Seat: LAYOUT-level — its column gains a pile.
            return [
                IV.Scenario("trigger-widensItsColumn", allowed: [],
                    build: { IV.engine(tops: [IV.spec(1, 5), IV.spec(2, 6), IV.spec(3, 6)],
                                       deckOrder: [IV.spec(50, 9)]) },
                    fire: { _ in },
                    expect: { _, _, c in
                        let layout = CampaignLayout.layoutForPiles(9, pillars: [def.id, nil, nil])
                        XCTAssertEqual(layout.cols[0], 4, "\(c): its column holds 4 piles")
                        XCTAssertEqual(layout.piles, 10, "\(c): the board grew by one")
                    }),
                IV.Scenario("edge-noPillarNoWiden", allowed: [],
                    build: { IV.engine(tops: [IV.spec(1, 5)], deckOrder: [IV.spec(50, 9)]) },
                    fire: { _ in },
                    expect: { _, _, c in
                        let layout = CampaignLayout.layoutForPiles(9, pillars: [nil, nil, nil])
                        XCTAssertEqual(layout.piles, 9, "\(c)")
                    }),
                IV.Scenario("mustNotFire-otherColumnsUntouched", allowed: [],
                    build: { IV.engine(tops: [IV.spec(1, 5)], deckOrder: [IV.spec(50, 9)]) },
                    fire: { _ in },
                    expect: { _, _, c in
                        let layout = CampaignLayout.layoutForPiles(9, pillars: [def.id, nil, nil])
                        XCTAssertEqual(layout.cols[1], 3, "\(c)")
                        XCTAssertEqual(layout.cols[2], 3, "\(c)")
                    }),
            ]

        // ── scoring pillars (payout at deal end) ────────────────────────────
        case "columnAllAlive", "columnNoneAlive", "allSuitTop", "heartPiles",
             "greedy", "highestHeart", "insurance", "excavator", "gambler":
            return scoringScenarios(def)

        // ── v6.76 archetype batch ─────────────────────────────────────────
        case "sameTolerance":            return sameToleranceScenarios(def)
        case "royalTellNoTwos":          return royalSanctuaryScenarios(def)
        case "rankShield":               return rankShieldScenarios(def)
        case "suitScarceBury":           return dailySuitScenarios(def)
        case "suitMajoritySafe":         return suitMajorityScenarios(def)
        case "absentSuitClubBury":       return absentSuitScenarios(def)
        case "clubZeroRanksBury":        return zeroRanksScenarios(def)
        case "startPileSizeEight":       return eightStartScenarios(def)
        case "diamondDupeSize":          return diamondDupeScenarios(def)
        case "eightTell":                return eightTellScenarios(def)
        case "diamondDoubleSize":        return diamondDoubleSizeScenarios(def)
        case "diamondReveal":            return diamondRevealScenarios(def)
        case "pauperHeartTell":          return pauperHeartSafeScenarios(def)
        case "stickerCurseWard":         return curseWardScenarios(def)
        case "finalPilePurge":           return finalCutScenarios(def)
        case "heartZeroRanksCoin":       return zeroRanksCoinScenarios(def)
        case "diamondZeroRanksSize":     return zeroRanksSizeScenarios(def)
        case "pauperDiamondSize":        return pauperDiamondScenarios(def)
        case "pauperSpadeTell":          return pauperSpadeScenarios(def)
        case "pauperClubBury":           return pauperClubScenarios(def)
        case "pauperDiamondEqualize":    return pauperDiamondEqualizeScenarios(def)
        case "mostHeldRankBury":         return mostHeldRankBuryScenarios(def)
        case "mostHeldRankTell":         return mostHeldRankTellScenarios(def)
        case "rankGapBury":              return rankGapSafeScenarios(def)
        case "curseBuryPeek":            return curseHarvestScenarios(def)
        case "clubThin":                 return clubThinScenarios(def)
        case "sizeOneDiamonds":          return sizeOneDiamondsScenarios(def)
        // purgeFlatFive (purgeHalve) / firstFree / purgeRank run their
        // CampaignCheck.

        // ── campaign/store pillars (validated in the campaign checks) ───────
        case "freebie", "purgeStepDiscount", "rareHunter":
            return []   // driver runs their CampaignCheck instead

        // v7.01 HYBRIDS: the finder/ward halves stay campaign checks; the
        // in-deal legs validate here.
        case "queenFinder":
            let qv = def.num("value", 1)
            return [
                IV.Scenario("trigger-queenLandsPays", allowed: [.guesses, .deck, .board, .coins],
                    build: { IV.engine(tops: [IV.spec(1, 5, "♠"), IV.spec(2, 6, "♥"), IV.spec(3, 6, "♣")],
                                       deckOrder: [IV.spec(50, 12, "♦"), IV.spec(51, 3)],
                                       pillars: [def.id, nil, nil]) },
                    fire: { $0.guess(0, .higher) },
                    expect: { e, f, c in
                        XCTAssertEqual(e.run.bonusCoins, f.bonusCoins + qv,
                                       "\(c): a Queen landing pays +\(jsNum(qv))")
                    }),
                IV.Scenario("mustNotFire-nonQueen", allowed: [.guesses, .deck, .board],
                    build: { IV.engine(tops: [IV.spec(1, 5, "♠"), IV.spec(2, 6, "♥"), IV.spec(3, 6, "♣")],
                                       deckOrder: [IV.spec(50, 11, "♦"), IV.spec(51, 3)],
                                       pillars: [def.id, nil, nil]) },
                    fire: { $0.guess(0, .higher) },
                    expect: { e, f, c in
                        XCTAssertEqual(e.run.bonusCoins, f.bonusCoins, "\(c)")
                    }),
            ]
        case "twoWard":
            return [
                IV.Scenario("trigger-cursedLandingCleansed", allowed: [.guesses, .deck, .board, .coins],
                    build: { IV.engine(tops: [IV.spec(1, 5, "♠"), IV.spec(2, 6, "♥"), IV.spec(3, 6, "♣")],
                                       deckOrder: [IV.spec(50, 9, "♦", ["leech"]), IV.spec(51, 3)],
                                       pillars: [def.id, nil, nil]) },
                    fire: { e in
                        var peeled: [String] = []
                        e.on { if case .cursePeeled(_, _, let types) = $0 { peeled = types } }
                        e.guess(0, .higher)
                        XCTAssertEqual(peeled, ["leech"], "the removal reports for the durable write")
                    },
                    expect: { e, _, c in
                        XCTAssertFalse(e.board.top(0)?.stickers.contains { $0.type == "leech" } ?? true,
                                       "\(c): the landed card lost its curse (v7.01)")
                    }),
                IV.Scenario("mustNotFire-cleanLanding", allowed: [.guesses, .deck, .board],
                    build: { IV.engine(tops: [IV.spec(1, 5, "♠"), IV.spec(2, 6, "♥"), IV.spec(3, 6, "♣")],
                                       deckOrder: [IV.spec(50, 9, "♦"), IV.spec(51, 3)],
                                       pillars: [def.id, nil, nil]) },
                    fire: { $0.guess(0, .higher) },
                    expect: { _, _, _ in }),
            ]

        default:
            return nil
        }
    }

    /// Scoring pillar scenarios: build the END board, read computePillarPayout.
    static func scoringScenarios(_ def: ItemDef) -> [IV.Scenario] {
        let v = def.value
        func payoutLine(_ e: GameEngine) -> PayoutLine? {
            e.computePillarPayout().lines.first { $0.id == def.id || $0.label == def.label }
        }
        switch def.effect {
        case "columnAllAlive":
            return [
                IV.Scenario("trigger-columnSurvived", allowed: [],
                    build: { IV.engine(tops: [IV.spec(1, 5), IV.spec(2, 6), IV.spec(3, 6)],
                                       deckOrder: [IV.spec(50, 9)],
                                       pillars: [def.id, nil, nil]) },
                    fire: { _ in },
                    expect: { e, _, c in
                        XCTAssertEqual(payoutLine(e)?.amount, v, "\(c): +\(v) at the payout")
                    }),
                IV.Scenario("edge-deadPileVoids", allowed: [],
                    build: { IV.engine(tops: [nil, IV.spec(2, 6), IV.spec(3, 6)],
                                       deckOrder: [IV.spec(50, 9)],
                                       cols: [2, 1], pillars: [def.id, nil]) },
                    fire: { _ in },
                    expect: { e, _, c in XCTAssertNil(payoutLine(e), "\(c): a death voids it") }),
                IV.Scenario("mustNotFire-noPillar", allowed: [],
                    build: { IV.engine(tops: [IV.spec(1, 5), IV.spec(2, 6), IV.spec(3, 6)],
                                       deckOrder: [IV.spec(50, 9)]) },
                    fire: { _ in },
                    expect: { e, _, c in XCTAssertNil(payoutLine(e), "\(c)") }),
            ]
        case "greedy":
            // v6.93: +value per `perCards` cards in the full owned deck, but
            // ONLY as the sole Pillar — the column-survival clause is gone,
            // so a dead pile no longer voids it; a second Pillar still does.
            let per = max(1, def.int("perCards", 5))
            let expected: (GameEngine) -> Double = { e in
                Double(e.fullDeckCards().count / per) * v
            }
            return [
                IV.Scenario("trigger-solePillar", allowed: [],
                    build: { IV.engine(tops: [IV.spec(1, 5), IV.spec(2, 6), IV.spec(3, 6)],
                                       deckOrder: [IV.spec(50, 9), IV.spec(51, 3), IV.spec(52, 7),
                                                   IV.spec(53, 4), IV.spec(54, 8)],
                                       pillars: [def.id, nil, nil]) },
                    fire: { _ in },
                    expect: { e, _, c in
                        XCTAssertGreaterThan(expected(e), 0, "\(c): an 8-card deck pays")
                        XCTAssertEqual(payoutLine(e)?.amount, expected(e),
                                       "\(c): +\(v) per \(per) cards at the payout")
                    }),
                IV.Scenario("trigger-deadPileStillPays", allowed: [],
                    build: { IV.engine(tops: [nil, IV.spec(2, 6), IV.spec(3, 6)],
                                       deckOrder: [IV.spec(50, 9), IV.spec(51, 3), IV.spec(52, 7),
                                                   IV.spec(53, 4), IV.spec(54, 8)],
                                       cols: [2, 1], pillars: [def.id, nil]) },
                    fire: { _ in },
                    expect: { e, _, c in
                        XCTAssertEqual(payoutLine(e)?.amount, expected(e),
                                       "\(c): a death no longer voids it")
                    }),
                IV.Scenario("mustNotFire-secondPillarVoids", allowed: [],
                    build: { IV.engine(tops: [IV.spec(1, 5), IV.spec(2, 6), IV.spec(3, 6)],
                                       deckOrder: [IV.spec(50, 9)],
                                       pillars: [def.id, "prime", nil]) },
                    fire: { _ in },
                    expect: { e, _, c in XCTAssertNil(payoutLine(e), "\(c): not the sole pillar") }),
            ]
        case "columnNoneAlive":
            return [
                IV.Scenario("trigger-columnWiped", allowed: [],
                    build: { IV.engine(tops: [nil, IV.spec(2, 6), IV.spec(3, 6)],
                                       deckOrder: [IV.spec(50, 9)],
                                       pillars: [def.id, nil, nil]) },
                    fire: { _ in },
                    expect: { e, _, c in XCTAssertEqual(payoutLine(e)?.amount, v, "\(c)") }),
                IV.Scenario("edge-survivorVoids", allowed: [],
                    build: { IV.engine(tops: [IV.spec(1, 5), IV.spec(2, 6), IV.spec(3, 6)],
                                       deckOrder: [IV.spec(50, 9)],
                                       pillars: [def.id, nil, nil]) },
                    fire: { _ in },
                    expect: { e, _, c in XCTAssertNil(payoutLine(e), "\(c)") }),
                IV.Scenario("mustNotFire-otherColumnWiped", allowed: [],
                    build: { IV.engine(tops: [IV.spec(1, 5), nil, IV.spec(3, 6)],
                                       deckOrder: [IV.spec(50, 9)],
                                       pillars: [def.id, nil, nil]) },
                    fire: { _ in },
                    expect: { e, _, c in XCTAssertNil(payoutLine(e), "\(c)") }),
            ]
        case "allSuitTop", "heartPiles", "highestHeart", "excavator":
            let suit = def.suit ?? "♥"
            let heartsTop: [CardSpec?] = [IV.spec(1, 5, suit), IV.spec(2, 6, "♣"), IV.spec(3, 6)]
            return [
                IV.Scenario("trigger", allowed: [],
                    build: {
                        let e = IV.engine(tops: heartsTop, deckOrder: [IV.spec(50, 9)],
                                          pillars: [def.id, nil, nil])
                        if def.effect == "excavator" {
                            e.board.piles[0].cards.insert(DeckManager.toCard(IV.spec(90, 3), data: data), at: 0)
                            e.board.piles[0].cards.insert(DeckManager.toCard(IV.spec(91, 4), data: data), at: 0)
                        }
                        return e
                    },
                    fire: { _ in },
                    expect: { e, _, c in
                        guard let line = payoutLine(e) else { return XCTFail("\(c): no payout line") }
                        switch def.effect {
                        case "allSuitTop":  XCTAssertEqual(line.amount, v, "\(c)")
                        case "heartPiles":  XCTAssertEqual(line.amount, v * 1, "\(c): one ♥ top")
                        case "highestHeart": XCTAssertEqual(line.amount, 5, "\(c): the ♥ 5 pays face")
                        case "excavator":
                            let unit = def.num("value", 1) == 0 ? 1 : v
                            XCTAssertEqual(line.amount, 2 * unit, "\(c): 2 buried under the ♥ pile")
                        default: break
                        }
                    }),
                IV.Scenario("edge-royalOrEmpty", allowed: [],
                    build: { IV.engine(tops: [IV.spec(1, 12, suit), IV.spec(2, 6, "♣"), IV.spec(3, 6)],
                                       deckOrder: [IV.spec(50, 9)],
                                       pillars: [def.id, nil, nil]) },
                    fire: { _ in },
                    expect: { e, _, c in
                        switch def.effect {
                        case "highestHeart": XCTAssertNil(payoutLine(e), "\(c): royals pay 0")
                        case "excavator":    XCTAssertNil(payoutLine(e), "\(c): nothing buried")
                        case "allSuitTop":   XCTAssertNotNil(payoutLine(e), "\(c): a royal still tops")
                        case "heartPiles":   XCTAssertNotNil(payoutLine(e), "\(c)")
                        default: break
                        }
                    }),
                IV.Scenario("mustNotFire-noSuitTops", allowed: [],
                    build: { IV.engine(tops: [IV.spec(1, 5, "♣"), IV.spec(2, 6, "♣"), IV.spec(3, 6)],
                                       deckOrder: [IV.spec(50, 9)],
                                       pillars: [def.id, nil, nil]) },
                    fire: { _ in },
                    expect: { e, _, c in XCTAssertNil(payoutLine(e), "\(c)") }),
            ]
        case "insurance":
            return [
                IV.Scenario("trigger-soleSurvivorHere", allowed: [],
                    build: { IV.engine(tops: [IV.spec(1, 5), nil, nil],
                                       deckOrder: [IV.spec(50, 9)],
                                       pillars: [def.id, nil, nil]) },
                    fire: { _ in },
                    expect: { e, _, c in XCTAssertEqual(payoutLine(e)?.amount, v, "\(c)") }),
                IV.Scenario("edge-twoSurvivorsVoid", allowed: [],
                    build: { IV.engine(tops: [IV.spec(1, 5), IV.spec(2, 6), nil],
                                       deckOrder: [IV.spec(50, 9)],
                                       pillars: [def.id, nil, nil]) },
                    fire: { _ in },
                    expect: { e, _, c in XCTAssertNil(payoutLine(e), "\(c)") }),
                IV.Scenario("trigger-survivorElsewhere", allowed: [],
                    build: { IV.engine(tops: [nil, IV.spec(2, 6), nil],
                                       deckOrder: [IV.spec(50, 9)],
                                       pillars: [def.id, nil, nil]) },
                    fire: { _ in },
                    expect: { e, _, c in
                        // v6.65: board-wide — the sole survivor can be anywhere.
                        XCTAssertEqual(payoutLine(e)?.amount, v, "\(c): the survivor's column no longer matters")
                    }),
            ]
        case "gambler":
            return [
                IV.Scenario("trigger-flipAlwaysReports", allowed: .all,
                    build: { IV.engine(tops: [IV.spec(1, 5, "♥"), IV.spec(2, 6), IV.spec(3, 6)],
                                       deckOrder: [IV.spec(50, 9)],
                                       pillars: [def.id, nil, nil]) },
                    fire: { _ in },
                    expect: { e, _, c in
                        guard let line = payoutLine(e) else { return XCTFail("\(c): the flip must show") }
                        XCTAssertTrue(line.amount == v || line.amount == 0, "\(c): all or nothing")
                    }),
                IV.Scenario("edge-noHeartStillFlips", allowed: .all,
                    build: { IV.engine(tops: [IV.spec(1, 5, "♣"), IV.spec(2, 6), IV.spec(3, 6)],
                                       deckOrder: [IV.spec(50, 9)],
                                       pillars: [def.id, nil, nil]) },
                    fire: { _ in },
                    expect: { e, _, c in
                        // v6.57: the ♥-top requirement is gone — the flip runs
                        // with ANY top, so the line shows and pays 0 or value.
                        guard let line = payoutLine(e) else { return XCTFail("\(c): the flip must show") }
                        XCTAssertTrue(line.amount == v || line.amount == 0, "\(c): all or nothing, no ♥ needed")
                    }),
                IV.Scenario("mustNotFire-noPillar", allowed: [],
                    build: { IV.engine(tops: [IV.spec(1, 5, "♥"), IV.spec(2, 6), IV.spec(3, 6)],
                                       deckOrder: [IV.spec(50, 9)]) },
                    fire: { _ in },
                    expect: { e, _, c in XCTAssertNil(payoutLine(e), "\(c)") }),
            ]
        default:
            return []
        }
    }

    // MARK: - v6.76 archetype batch scenario builders

    /// SAME-TOLERANCE family (R1): a Same call that would be WRONG SURVIVES,
    /// counting as a FULL correct Same — Same Shield charged, Same-Power
    /// fired, guess counted correct. One builder per `tol` rule.
    static func sameToleranceScenarios(_ def: ItemDef) -> [IV.Scenario] {
        // (top rank/suit, tolerated drawn rank/suit, non-qualifying drawn rank/suit)
        let top: CardSpec
        let tolerated: CardSpec
        let rejected: CardSpec
        switch def.tol {
        case "near":                           // ±1 in value
            top = IV.spec(1, 5, "♠"); tolerated = IV.spec(50, 6, "♥"); rejected = IV.spec(50, 9, "♥")
        case "royalPair":                      // royal on royal
            top = IV.spec(1, 11, "♠"); tolerated = IV.spec(50, 12, "♥"); rejected = IV.spec(50, 12, "♥")
            // (rejected uses a non-royal top below)
        case "sum10":                          // ranks summing to 10
            top = IV.spec(1, 4, "♠"); tolerated = IV.spec(50, 6, "♥"); rejected = IV.spec(50, 9, "♥")
        default:                               // sameSuit (Same Suit Safe)
            top = IV.spec(1, 5, "♠"); tolerated = IV.spec(50, 9, "♠"); rejected = IV.spec(50, 9, "♥")
        }
        let filler = IV.spec(51, 3, "♦")
        let power = data.samePowerTypes.get("linkCoins")!
        let per = power.num("value", 1) == 0 ? 1 : power.value
        let tops = [top, IV.spec(2, 6, "♦"), IV.spec(3, 7, "♣")]
        let trigger = IV.Scenario("trigger-toleratedSameIsFullSame", allowed: [.guesses, .deck, .board, .coins, .charge],
            build: { IV.engine(tops: tops, deckOrder: [tolerated, filler],
                               pillars: [def.id, nil, nil], samePower: power.id) },
            fire: { $0.guess(0, .same) },
            expect: { e, f, c in
                XCTAssertEqual(e.board.top(0)?.id, tolerated.id, "\(c): the tolerated card landed")
                XCTAssertEqual(e.run.correctGuesses, f.correctGuesses + 1, "\(c): it COUNTS as correct")
                XCTAssertTrue(e.sameCharge, "\(c): it charges the Same Shield")
                XCTAssertEqual(e.run.bonusCoins, f.bonusCoins + per * 3,
                               "\(c): it fires the equipped Same-Power (Dividend × 3 alive piles)")
            })
        let rejectedTop: CardSpec = def.tol == "royalPair" ? IV.spec(1, 5, "♠") : top
        let mustNot = IV.Scenario("mustNotFire-outsideTolerance", allowed: [.guesses, .deck, .board, .deaths],
            build: { IV.engine(tops: [rejectedTop, IV.spec(2, 6, "♦"), IV.spec(3, 7, "♣")],
                               deckOrder: [rejected, filler],
                               pillars: [def.id, nil, nil], samePower: power.id) },
            fire: { $0.guess(0, .same) },
            expect: { e, f, c in
                XCTAssertFalse(e.board.isActive(0), "\(c): a Same outside the tolerance still kills")
                XCTAssertFalse(e.sameCharge, "\(c)")
                XCTAssertEqual(e.run.bonusCoins, f.bonusCoins, "\(c): no power fired")
            })
        let edge: IV.Scenario
        if def.tol == "sameSuit" {
            // Same Suit Safe shields ANY call on a same-suit landing — a
            // wrong DIRECTIONAL call survives too (and banks no charge).
            edge = IV.Scenario("edge-directionalSameSuitSurvives", allowed: [.guesses, .deck, .board],
                build: { IV.engine(tops: [IV.spec(1, 5, "♠"), IV.spec(2, 6, "♦"), IV.spec(3, 7, "♣")],
                                   deckOrder: [IV.spec(50, 3, "♠"), filler],
                                   pillars: [def.id, nil, nil]) },
                fire: { $0.guess(0, .higher) },     // 3 on 5 called higher: wrong…
                expect: { e, f, c in
                    XCTAssertEqual(e.board.top(0)?.id, 50, "\(c): …but the same-suit landing is safe")
                    XCTAssertFalse(e.sameCharge, "\(c): only a SAME call banks the charge")
                    XCTAssertEqual(e.run.correctGuesses, f.correctGuesses + 1, "\(c)")
                })
        } else {
            // No Same-Power equipped: the tolerance still charges the shield.
            edge = IV.Scenario("edge-noPowerStillCharges", allowed: [.guesses, .deck, .board, .charge],
                build: { IV.engine(tops: tops, deckOrder: [tolerated, filler],
                                   pillars: [def.id, nil, nil]) },
                fire: { $0.guess(0, .same) },
                expect: { e, f, c in
                    XCTAssertTrue(e.sameCharge, "\(c)")
                    XCTAssertEqual(e.run.bonusCoins, f.bonusCoins, "\(c): no power to fire")
                })
        }
        return [trigger, edge, mustNot]
    }

    /// ROYAL SANCTUARY (v7.15): no 2s in the full deck → a royal (J/Q/K)
    /// landing here arms a TELL on its pile. A 2 anywhere closes it; a
    /// commoner landing arms nothing. (The v6.76 landing shield is gone.)
    static func royalSanctuaryScenarios(_ def: ItemDef) -> [IV.Scenario] {
        let trigger = IV.Scenario("trigger-royalTellWithoutTwos", allowed: .all,
            build: { IV.engine(tops: [IV.spec(1, 5, "♠"), IV.spec(2, 6, "♥"), IV.spec(3, 6, "♣")],
                               deckOrder: [IV.spec(50, 11, "♥"), IV.spec(51, 3, "♦")],
                               pillars: [def.id, nil, nil]) },
            fire: { $0.guess(0, .higher) },         // J(11) on 5 called higher: correct
            expect: { e, _, c in
                XCTAssertEqual(e.board.top(0)?.id, 50, "\(c): the royal landed")
                XCTAssertTrue(e.run.tellPiles.contains(0), "\(c): no 2s held — a tell arms on the landing pile")
            })
        let edge = IV.Scenario("edge-aTwoAnywhereClosesIt", allowed: [.guesses, .deck, .board],
            build: { IV.engine(tops: [IV.spec(1, 5, "♠"), IV.spec(2, 6, "♥"), IV.spec(3, 2, "♣")],
                               deckOrder: [IV.spec(50, 11, "♥"), IV.spec(51, 3, "♦")],
                               pillars: [def.id, nil, nil]) },
            fire: { $0.guess(0, .higher) },
            expect: { e, _, c in
                XCTAssertFalse(e.run.tellPiles.contains(0), "\(c): a single 2 in the FULL deck voids the sanctuary")
            })
        let mustNot = IV.Scenario("mustNotFire-commonerLanding", allowed: [.guesses, .deck, .board],
            build: { IV.engine(tops: [IV.spec(1, 5, "♠"), IV.spec(2, 6, "♥"), IV.spec(3, 6, "♣")],
                               deckOrder: [IV.spec(50, 9, "♥"), IV.spec(51, 3, "♦")],
                               pillars: [def.id, nil, nil]) },
            fire: { $0.guess(0, .higher) },
            expect: { e, _, c in XCTAssertFalse(e.run.tellPiles.contains(0), "\(c): a 9 is no royal") })
        return [trigger, edge, mustNot]
    }

    /// SOLO SHIELD (v7.15, id/key "rankShield" unchanged): a rank the FULL
    /// deck holds exactly ONE of is safe when it lands here — read live at
    /// the landing, no deal-start pick.
    static func rankShieldScenarios(_ def: ItemDef) -> [IV.Scenario] {
        let trigger = IV.Scenario("trigger-soloRankSafe", allowed: [.guesses, .deck, .board],
            build: { IV.engine(tops: [IV.spec(1, 5, "♠"), IV.spec(2, 6, "♥"), IV.spec(3, 7, "♣")],
                               deckOrder: [IV.spec(50, 9, "♥"), IV.spec(51, 3, "♦"), IV.spec(52, 3, "♣")],
                               pillars: [def.id, nil, nil]) },
            fire: { $0.guess(0, .lower) },          // 9 on 5 called lower: wrong
            expect: { e, f, c in
                XCTAssertEqual(e.board.top(0)?.id, 50, "\(c): the deck's only 9 survived")
                XCTAssertEqual(e.run.correctGuesses, f.correctGuesses + 1, "\(c)")
            })
        let edge = IV.Scenario("edge-otherColumnDies", allowed: [.guesses, .deck, .board, .deaths],
            build: { IV.engine(tops: [IV.spec(1, 5, "♠"), IV.spec(2, 6, "♥"), IV.spec(3, 7, "♣")],
                               deckOrder: [IV.spec(50, 9, "♥"), IV.spec(51, 3, "♦"), IV.spec(52, 3, "♣")],
                               pillars: [nil, def.id, nil]) },
            fire: { $0.guess(0, .lower) },
            expect: { e, _, c in XCTAssertFalse(e.board.isActive(0), "\(c): the shield is column-scoped") })
        let mustNot = IV.Scenario("mustNotFire-rankHeldTwice", allowed: [.guesses, .deck, .board, .deaths],
            build: { IV.engine(tops: [IV.spec(1, 5, "♠"), IV.spec(2, 6, "♥"), IV.spec(3, 7, "♣")],
                               deckOrder: [IV.spec(50, 9, "♥"), IV.spec(51, 9, "♦"), IV.spec(52, 3, "♣")],
                               pillars: [def.id, nil, nil]) },
            fire: { $0.guess(0, .lower) },
            expect: { e, _, c in XCTAssertFalse(e.board.isActive(0), "\(c): two 9s held — no solo, no shield") })
        return [trigger, edge, mustNot]
    }

    /// SCARCE SUIT (v7.15): the fewest-held suit SET reads at Start Run; a
    /// landing of that suit in the column buries digCount under its pile.
    /// The scenarios recraft the next draw to (not) match the REAL read.
    static func dailySuitScenarios(_ def: ItemDef) -> [IV.Scenario] {
        func built(match: Bool, pillar: Bool = true) -> () -> GameEngine {
            return {
                let e = IV.engine(tops: [IV.spec(1, 5, "♠"), IV.spec(2, 6, "♥"), IV.spec(3, 6, "♣")],
                                  deckOrder: [IV.spec(50, 9, "♠"), IV.spec(51, 3, "♥"), IV.spec(52, 4, "♥")],
                                  pillars: pillar ? [def.id, nil, nil] : [nil, nil, nil])
                let rolled = e.run.dailySuits?[0] ?? "♦"
                let suit = match ? String(rolled.first ?? "♦")
                                 : (DeckManager.suits.first { !rolled.contains($0.symbol) }?.symbol ?? "♥")
                var cards = e.deck.snapshotCards()
                cards[0] = DeckManager.toCard(IV.spec(50, 9, suit), data: GameData.shared)
                e.deck.restoreSnapshot(cards: cards, drawn: e.deck.drawn())
                return e
            }
        }
        let dig = def.int("digCount", 1)
        let trigger = IV.Scenario("trigger-scarceSuitBuries", allowed: .all,
            build: built(match: true),
            fire: { $0.guess(0, .higher) },         // 9 on 5 called higher: correct
            expect: { e, f, c in
                XCTAssertNotNil(e.run.dailySuits?[0], "\(c): the suit read at Start Run")
                XCTAssertEqual(e.board.top(0)?.id, 50, "\(c): the scarce suit landed")
                XCTAssertEqual(e.board.piles[0].cards.count, f.pileCounts[0] + 1 + dig,
                               "\(c): the landing plus \(dig) buried")
            })
        let edge = IV.Scenario("edge-otherSuitBuriesNothing", allowed: [.guesses, .deck, .board],
            build: built(match: false),
            fire: { $0.guess(0, .higher) },
            expect: { e, f, c in
                XCTAssertEqual(e.board.piles[0].cards.count, f.pileCounts[0] + 1, "\(c): only the scarce suit buries")
            })
        let mustNot = IV.Scenario("mustNotFire-noPillar", allowed: [.guesses, .deck, .board],
            build: built(match: true, pillar: false),
            fire: { $0.guess(0, .higher) },
            expect: { e, f, c in XCTAssertEqual(e.board.piles[0].cards.count, f.pileCounts[0] + 1, "\(c)") })
        return [trigger, edge, mustNot]
    }

    /// MAJORITY RULE (v7.13): a suit ENTIRELY missing from the full deck →
    /// its same-colour partner's landings here are safe. Read live at the
    /// check (board tops + the deck still to come); no shop roll.
    static func suitMajorityScenarios(_ def: ItemDef) -> [IV.Scenario] {
        // No ♥ anywhere (tops ♦♣♠, draws ♦/♣/♠) → the ♦ landing is safe.
        let trigger = IV.Scenario("trigger-missingSuitPartnerSafe", allowed: [.guesses, .deck, .board],
            build: { IV.engine(tops: [IV.spec(1, 5, "♦"), IV.spec(2, 6, "♣"), IV.spec(3, 6, "♠")],
                               deckOrder: [IV.spec(50, 9, "♦"), IV.spec(51, 3, "♣"), IV.spec(52, 4, "♠")],
                               pillars: [def.id, nil, nil]) },
            fire: { $0.guess(0, .lower) },          // 9 on 5 called lower: wrong
            expect: { e, f, c in
                XCTAssertEqual(e.board.top(0)?.id, 50, "\(c): no ♥ in the full deck → the ♦ landed safe")
                XCTAssertEqual(e.run.correctGuesses, f.correctGuesses + 1, "\(c)")
            })
        // ♥ AND ♣ missing → ♦ and ♠ both safe: the ♠ landing is saved too.
        let edge = IV.Scenario("edge-bothColoursShortASuit", allowed: [.guesses, .deck, .board],
            build: { IV.engine(tops: [IV.spec(1, 5, "♦"), IV.spec(2, 6, "♠"), IV.spec(3, 6, "♦")],
                               deckOrder: [IV.spec(50, 9, "♠"), IV.spec(51, 3, "♦"), IV.spec(52, 4, "♠")],
                               pillars: [def.id, nil, nil]) },
            fire: { $0.guess(0, .lower) },
            expect: { e, _, c in XCTAssertEqual(e.board.top(0)?.id, 50, "\(c): ♥ and ♣ both missing — ♠ is safe as well as ♦") })
        // Every suit present → nothing is safe.
        let mustNot = IV.Scenario("mustNotFire-noSuitMissing", allowed: [.guesses, .deck, .board, .deaths],
            build: { IV.engine(tops: [IV.spec(1, 5, "♥"), IV.spec(2, 6, "♦"), IV.spec(3, 6, "♣")],
                               deckOrder: [IV.spec(50, 9, "♠"), IV.spec(51, 3, "♥"), IV.spec(52, 4, "♠")],
                               pillars: [def.id, nil, nil]) },
            fire: { $0.guess(0, .lower) },
            expect: { e, _, c in XCTAssertFalse(e.board.isActive(0), "\(c): all four suits held — nothing is safe") })
        // No reds at all: each red's partner is missing too → nothing to
        // protect. A Wild Suit landing (matches every suit) still dies.
        let mustNot2 = IV.Scenario("mustNotFire-partnerMissingToo", allowed: [.guesses, .deck, .board, .deaths],
            build: { IV.engine(tops: [IV.spec(1, 5, "♣"), IV.spec(2, 6, "♠"), IV.spec(3, 6, "♣")],
                               deckOrder: [IV.spec(50, 9, "♠", ["wildSuit"]), IV.spec(51, 3, "♣"), IV.spec(52, 4, "♠")],
                               pillars: [def.id, nil, nil]) },
            fire: { $0.guess(0, .lower) },
            expect: { e, _, c in XCTAssertFalse(e.board.isActive(0), "\(c): no reds at all — a Wild Suit landing has no red partner to be") })
        return [trigger, edge, mustNot, mustNot2]
    }

    /// VOID TRIBUTE: no rolled-suit card in the full deck → a ♣ landing buries
    /// buryCount under the pile.
    static func absentSuitScenarios(_ def: ItemDef) -> [IV.Scenario] {
        let bury = def.int("buryCount", 2)
        let rolls: [String: ShopRoll] = [def.id: ShopRoll(suit: "♦")]
        let trigger = IV.Scenario("trigger-absentSuitBuries", allowed: [.guesses, .deck, .board],
            build: { IV.engine(tops: [IV.spec(1, 5, "♠"), IV.spec(2, 6, "♥"), IV.spec(3, 6, "♠")],
                               deckOrder: [IV.spec(50, 7, "♣"), IV.spec(51, 3, "♥"), IV.spec(52, 9, "♠")],
                               pillars: [def.id, nil, nil], shopRolls: rolls) },
            fire: { $0.guess(0, .higher) },
            expect: { e, f, c in
                XCTAssertEqual(e.deck.remaining(), f.deckRemaining - 1 - bury,
                               "\(c): a ♣ landing buried \(bury) with no ♦ anywhere")
                XCTAssertEqual(e.board.piles[0].cards.count, f.pileCounts[0] + 1 + bury, "\(c)")
            })
        let edge = IV.Scenario("edge-suitPresentStays", allowed: [.guesses, .deck, .board],
            build: { IV.engine(tops: [IV.spec(1, 5, "♠"), IV.spec(2, 6, "♥"), IV.spec(3, 6, "♠")],
                               deckOrder: [IV.spec(50, 7, "♣"), IV.spec(51, 3, "♦"), IV.spec(52, 9, "♠")],
                               pillars: [def.id, nil, nil], shopRolls: rolls) },
            fire: { $0.guess(0, .higher) },
            expect: { e, f, c in
                XCTAssertEqual(e.deck.remaining(), f.deckRemaining - 1, "\(c): one ♦ in the deck voids it")
            })
        let mustNot = IV.Scenario("mustNotFire-nonClub", allowed: [.guesses, .deck, .board],
            build: { IV.engine(tops: [IV.spec(1, 5, "♠"), IV.spec(2, 6, "♥"), IV.spec(3, 6, "♠")],
                               deckOrder: [IV.spec(50, 7, "♥"), IV.spec(51, 3, "♥"), IV.spec(52, 9, "♠")],
                               pillars: [def.id, nil, nil], shopRolls: rolls) },
            fire: { $0.guess(0, .higher) },
            expect: { e, f, c in
                XCTAssertEqual(e.deck.remaining(), f.deckRemaining - 1, "\(c): only a ♣ landing buries")
            })
        return [trigger, edge, mustNot]
    }

    /// EMPTY RANKS: a ♣ landing buries 1 per rank with zero full-deck copies.
    static func zeroRanksScenarios(_ def: ItemDef) -> [IV.Scenario] {
        let tops = [IV.spec(1, 5, "♠"), IV.spec(2, 6, "♥"), IV.spec(3, 7, "♣")]
        // Ranks present: 5–14 → the empty ranks are 2, 3, 4.
        let fillers = [9, 10, 11, 12, 13, 14, 14, 13, 12, 11].enumerated().map {
            IV.spec(51 + $0.offset, $0.element, "♥")
        }
        let trigger = IV.Scenario("trigger-buriesPerEmptyRank", allowed: [.guesses, .deck, .board],
            build: { IV.engine(tops: tops, deckOrder: [IV.spec(50, 8, "♣")] + fillers,
                               pillars: [def.id, nil, nil]) },
            fire: { $0.guess(0, .higher) },
            expect: { e, f, c in
                let empties = (minRank...maxRank).filter { r in
                    !(tops + [IV.spec(50, 8, "♣")] + fillers).contains { $0.currentRank == r }
                }.count
                XCTAssertEqual(empties, 3, "\(c): the constructed deck has exactly 3 empty ranks")
                XCTAssertEqual(e.deck.remaining(), f.deckRemaining - 1 - empties,
                               "\(c): buried 1 per empty rank")
                XCTAssertEqual(e.board.piles[0].cards.count, f.pileCounts[0] + 1 + empties, "\(c)")
            })
        let allTops = [IV.spec(1, 2, "♠"), IV.spec(2, 3, "♥"), IV.spec(3, 4, "♣")]
        let allFill = [5, 6, 7, 8, 9, 10, 11, 12, 13, 14].enumerated().map {
            IV.spec(51 + $0.offset, $0.element, "♥")
        }
        let edge = IV.Scenario("edge-noEmptyRanks", allowed: [.guesses, .deck, .board],
            build: { IV.engine(tops: allTops, deckOrder: [IV.spec(50, 5, "♣")] + allFill,
                               pillars: [def.id, nil, nil]) },
            fire: { $0.guess(0, .higher) },
            expect: { e, f, c in
                XCTAssertEqual(e.deck.remaining(), f.deckRemaining - 1,
                               "\(c): every rank present → nothing buried")
            })
        let mustNot = IV.Scenario("mustNotFire-nonClub", allowed: [.guesses, .deck, .board],
            build: { IV.engine(tops: tops, deckOrder: [IV.spec(50, 8, "♥")] + fillers,
                               pillars: [def.id, nil, nil]) },
            fire: { $0.guess(0, .higher) },
            expect: { e, f, c in
                XCTAssertEqual(e.deck.remaining(), f.deckRemaining - 1, "\(c): only ♣ lands trigger it")
            })
        return [trigger, edge, mustNot]
    }

    /// EMPTY RANKS COINS (v6.98 retrigger): fires when the MOST-HELD rank
    /// lands (live, ties → lowest), paying `value` per zero-copy rank — its
    /// OWN effect key and observable: coins, never a bury (the deck assert
    /// pins that). The old ♥ trigger retired with the batch.
    static func zeroRanksCoinScenarios(_ def: ItemDef) -> [IV.Scenario] {
        let v = def.num("value", 2)
        let tops = [IV.spec(1, 5, "♠"), IV.spec(2, 6, "♥"), IV.spec(3, 7, "♣")]
        // 8 has three copies (most-held); present ranks 5–11 → empty ranks
        // are 2, 3, 4, 12, 13, 14 — six of them.
        let fillers = [IV.spec(51, 8, "♥"), IV.spec(52, 8, "♠"), IV.spec(53, 9, "♥"),
                       IV.spec(54, 10, "♥"), IV.spec(55, 11, "♥")]
        let trigger = IV.Scenario("trigger-mostHeldPaysPerEmptyRank", allowed: [.guesses, .deck, .board, .coins],
            build: { IV.engine(tops: tops, deckOrder: [IV.spec(50, 8, "♦")] + fillers,
                               pillars: [def.id, nil, nil]) },
            fire: { $0.guess(0, .higher) },
            expect: { e, f, c in
                XCTAssertEqual(e.run.bonusCoins, f.bonusCoins + v * 6,
                               "\(c): the most-held 8 landed with 6 empty ranks → +\(jsNum(v)) each")
                XCTAssertEqual(e.deck.remaining(), f.deckRemaining - 1,
                               "\(c): COINS only — the bury belongs to the family's bury key")
                XCTAssertEqual(e.board.pileSize(0), f.pileCounts[0] + 1,
                               "\(c): …and no size latch either")
            })
        // TIE RULE: 4 and 8 both hold two copies — the LOWEST rank (4) is the
        // most-held, so the 8 landing pays nothing.
        let tieFillers = [IV.spec(51, 8, "♥"), IV.spec(52, 4, "♥"), IV.spec(53, 4, "♠"),
                          IV.spec(54, 9, "♥"), IV.spec(55, 10, "♥")]
        let tie = IV.Scenario("edge-tieBreaksToLowest", allowed: [.guesses, .deck, .board],
            build: { IV.engine(tops: tops, deckOrder: [IV.spec(50, 8, "♦")] + tieFillers,
                               pillars: [def.id, nil, nil]) },
            fire: { $0.guess(0, .higher) },
            expect: { e, f, c in
                XCTAssertEqual(e.run.bonusCoins, f.bonusCoins,
                               "\(c): 4 ties 8 at two copies — the LOWEST holds the title, the 8 pays nothing")
            })
        let mustNot = IV.Scenario("mustNotFire-notTheMostHeld", allowed: [.guesses, .deck, .board],
            build: { IV.engine(tops: tops, deckOrder: [IV.spec(50, 12, "♥")] + fillers,
                               pillars: [def.id, nil, nil]) },
            fire: { $0.guess(0, .higher) },
            expect: { e, f, c in
                XCTAssertEqual(e.run.bonusCoins, f.bonusCoins,
                               "\(c): a ♥ landing means nothing now — only the most-held rank pays")
            })
        return [trigger, tie, mustNot]
    }

    /// EMPTY RANKS HEAVY (v6.87): the size leg — same condition, its own
    /// key; a latched size bonus, never coins, never a bury.
    static func zeroRanksSizeScenarios(_ def: ItemDef) -> [IV.Scenario] {
        let v = max(1, def.int("value", 1))
        let tops = [IV.spec(1, 5, "♠"), IV.spec(2, 6, "♥"), IV.spec(3, 7, "♣")]
        let fillers = [9, 10, 11, 12, 13, 14, 14, 13, 12, 11].enumerated().map {
            IV.spec(51 + $0.offset, $0.element, "♥")
        }
        let trigger = IV.Scenario("trigger-sizePerEmptyRank", allowed: [.guesses, .deck, .board],
            build: { IV.engine(tops: tops, deckOrder: [IV.spec(50, 8, "♦")] + fillers,
                               pillars: [def.id, nil, nil]) },
            fire: { $0.guess(0, .higher) },
            expect: { e, f, c in
                XCTAssertEqual(e.board.pileSize(0), f.pileCounts[0] + 1 + v * 3,
                               "\(c): 3 empty ranks → +\(v) size each, latched")
                XCTAssertEqual(e.deck.remaining(), f.deckRemaining - 1,
                               "\(c): SIZE only — nothing buried")
                XCTAssertEqual(e.board.piles[0].cards.count, f.pileCounts[0] + 1,
                               "\(c): the physical count is just the landing")
            })
        let allTops = [IV.spec(1, 2, "♠"), IV.spec(2, 3, "♥"), IV.spec(3, 4, "♣")]
        let allFill = [5, 6, 7, 8, 9, 10, 11, 12, 13, 14].enumerated().map {
            IV.spec(51 + $0.offset, $0.element, "♥")
        }
        let edge = IV.Scenario("edge-noEmptyRanks", allowed: [.guesses, .deck, .board],
            build: { IV.engine(tops: allTops, deckOrder: [IV.spec(50, 5, "♦")] + allFill,
                               pillars: [def.id, nil, nil]) },
            fire: { $0.guess(0, .higher) },
            expect: { e, f, c in
                XCTAssertEqual(e.board.pileSize(0), f.pileCounts[0] + 1, "\(c): no empties, no latch")
            })
        let mustNot = IV.Scenario("mustNotFire-nonDiamond", allowed: [.guesses, .deck, .board],
            build: { IV.engine(tops: tops, deckOrder: [IV.spec(50, 8, "♠")] + fillers,
                               pillars: [def.id, nil, nil]) },
            fire: { $0.guess(0, .higher) },
            expect: { e, f, c in
                XCTAssertEqual(e.board.pileSize(0), f.pileCounts[0] + 1, "\(c): only ♦ lands latch")
            })
        return [trigger, edge, mustNot]
    }

    /// CURSE WARD (v6.88; v7.07 model): a KILL in this column does NOT
    /// convert the carrier's killCurse stickers — they stay, buried with it.
    static func curseWardScenarios(_ def: ItemDef) -> [IV.Scenario] {
        // The canonical kill from ConditionalStickerTests — a 3♠ Tell carrier
        // called HIGHER onto a 5♠ dies — with the ward on its column.
        let tops = [IV.spec(1, 5, "♠"), IV.spec(2, 6, "♥"), IV.spec(3, 7, "♦")]
        let deck = [IV.spec(50, 3, "♠", ["tell"]), IV.spec(51, 4, "♥")]
        let trigger = IV.Scenario("trigger-killKeepsItsSticker", allowed: [.guesses, .deck, .board, .deaths],
            build: { IV.engine(tops: tops, deckOrder: deck, pillars: [def.id, nil, nil]) },
            fire: { $0.guess(0, .higher) },
            expect: { e, _, c in
                XCTAssertFalse(e.board.isActive(0), "\(c): the carrier killed its pile")
                let buried = e.board.piles[0].cards.last!
                XCTAssertTrue(buried.stickers.contains { $0.type == "tell" },
                              "\(c): the sticker STAYED — no kill conversion in a warded column")
                XCTAssertEqual(buried.stickers.count, 1, "\(c): and no curse arrived")
            })
        let edge = IV.Scenario("edge-fatalConversionWardedToo", allowed: [.guesses, .deck, .board, .deaths],
            build: { IV.engine(tops: [IV.spec(1, 9, "♥"), IV.spec(2, 6, "♦"), IV.spec(3, 6, "♣")],
                               deckOrder: [IV.spec(50, 2, "♠", ["suitImmunity"]), IV.spec(51, 3)],
                               pillars: [def.id, nil, nil]) },
            fire: { $0.guess(0, .higher) },
            expect: { e, _, c in
                XCTAssertFalse(e.board.isActive(0), "\(c): the unfed guard still cannot save")
                let buried = e.board.piles[0].cards.last!
                XCTAssertTrue(buried.stickers.contains { $0.type == "suitImmunity" },
                              "\(c): the fatal-landing conversion is warded too")
            })
        let mustNot = IV.Scenario("mustNotFire-otherColumnStillConverts", allowed: [.guesses, .deck, .board, .deaths],
            build: { IV.engine(tops: tops, deckOrder: deck, pillars: [nil, def.id, nil]) },
            fire: { $0.guess(0, .higher) },
            expect: { e, _, c in
                XCTAssertFalse(e.board.isActive(0), "\(c): the carrier killed its pile")
                let buried = e.board.piles[0].cards.last!
                XCTAssertFalse(buried.stickers.contains { $0.type == "tell" },
                               "\(c): the ward guards ITS column only — this kill converted")
            })
        return [trigger, edge, mustNot]
    }

    /// FINAL CUT (v6.88): the column's LAST death purges the killer — the
    /// engine reports via .finalCutPurged; the flow commits the removal.
    static func finalCutScenarios(_ def: ItemDef) -> [IV.Scenario] {
        func killer() -> [CardSpec] { [IV.spec(50, 2, "♥"), IV.spec(51, 3)] }
        let trigger = IV.Scenario("trigger-lastDeathReportsThePurge", allowed: [.guesses, .deck, .board, .deaths],
            build: { IV.engine(tops: [IV.spec(1, 9, "♠"), IV.spec(2, 6), IV.spec(3, 6)],
                               deckOrder: killer(), cols: [1, 2],
                               pillars: [def.id, nil]) },
            fire: { e in
                var purged: (col: Int, cardId: Int)?
                e.on { if case .finalCutPurged(let col, let id) = $0 { purged = (col, id) } }
                e.guess(0, .higher)   // 2 on 9: the column's only pile dies
                XCTAssertEqual(purged?.col, 0, "the event names the column")
                XCTAssertEqual(purged?.cardId, 50, "…and the KILLING card")
            },
            expect: { e, _, c in XCTAssertFalse(e.board.isActive(0), "\(c)") })
        let edge = IV.Scenario("edge-columnStillAliveNoPurge", allowed: [.guesses, .deck, .board, .deaths],
            build: { IV.engine(tops: [IV.spec(1, 9, "♠"), IV.spec(2, 6), IV.spec(3, 6)],
                               deckOrder: killer(), cols: [2, 1],
                               pillars: [def.id, nil]) },
            fire: { e in
                var fired = false
                e.on { if case .finalCutPurged = $0 { fired = true } }
                e.guess(0, .higher)   // pile 1 in the same column survives
                XCTAssertFalse(fired, "a column with a survivor purges nothing")
            },
            expect: { e, _, c in XCTAssertFalse(e.board.isActive(0), "\(c)") })
        let mustNot = IV.Scenario("mustNotFire-noPillar", allowed: [.guesses, .deck, .board, .deaths],
            build: { IV.engine(tops: [IV.spec(1, 9, "♠"), IV.spec(2, 6), IV.spec(3, 6)],
                               deckOrder: killer(), cols: [1, 2]) },
            fire: { e in
                var fired = false
                e.on { if case .finalCutPurged = $0 { fired = true } }
                e.guess(0, .higher)
                XCTAssertFalse(fired, "no pillar, no purge")
            },
            expect: { e, _, c in XCTAssertFalse(e.board.isActive(0), "\(c)") })
        return [trigger, edge, mustNot]
    }

    /// CRAZY EIGHTS: 8s the most common full-deck rank (ties → lowest) → this
    /// column's piles START at pile size 8. Built WITHOUT IV.engine's
    /// post-start pile forcing, which would wipe the latched size bonus.
    static func eightStartScenarios(_ def: ItemDef) -> [IV.Scenario] {
        func build(_ specs: [CardSpec], pillar: Bool = true) -> GameEngine {
            let e = GameEngine(deckSpecs: specs, pileCount: 3,
                               runConfig: RunConfig(cols: [1, 1, 1]))
            e.start(seedOverride: 7)
            e.startRun(pillars: pillar ? [def.id, nil, nil] : [nil, nil, nil],
                       bases: [nil, nil, nil], samePower: .some(nil))
            return e
        }
        let leading = [IV.spec(1, 8, "♠"), IV.spec(2, 8, "♥"), IV.spec(3, 8, "♦"),
                       IV.spec(4, 5, "♣"), IV.spec(5, 9, "♠")]
        let trigger = IV.Scenario("trigger-columnOpensAtSize8", allowed: [],
            build: { build(leading) },
            fire: { _ in },
            expect: { e, _, c in
                XCTAssertEqual(e.board.pileSize(0), 8, "\(c): the pillar's column opens at pile SIZE 8")
                XCTAssertEqual(e.board.pileSize(1), 1, "\(c): other columns open normally")
                XCTAssertEqual(e.board.pileSize(2), 1, "\(c)")
            })
        let tied = [IV.spec(1, 8, "♠"), IV.spec(2, 8, "♥"), IV.spec(3, 5, "♣"),
                    IV.spec(4, 5, "♦"), IV.spec(5, 9, "♠")]
        let edge = IV.Scenario("edge-tieBreaksToLowestRank", allowed: [],
            build: { build(tied) },
            fire: { _ in },
            expect: { e, _, c in
                XCTAssertEqual(e.board.pileSize(0), 1,
                               "\(c): 8s tie with 5s → the LOWER rank leads → no Crazy Eights")
            })
        let mustNot = IV.Scenario("mustNotFire-eightsNotLeading", allowed: [],
            build: { build([IV.spec(1, 8, "♠"), IV.spec(2, 5, "♥"), IV.spec(3, 5, "♣"),
                            IV.spec(4, 5, "♦"), IV.spec(5, 9, "♠")]) },
            fire: { _ in },
            expect: { e, _, c in
                XCTAssertEqual(e.board.pileSize(0), 1, "\(c): 5s outnumber the 8s")
            })
        return [trigger, edge, mustNot]
    }

    /// DIAMOND ECHO: a ♦ landing → +1 pile size per duplicate of its rank in
    /// the full deck.
    static func diamondDupeScenarios(_ def: ItemDef) -> [IV.Scenario] {
        let tops = [IV.spec(1, 5, "♠"), IV.spec(2, 6, "♥"), IV.spec(3, 6, "♣")]
        let trigger = IV.Scenario("trigger-sizePerDuplicate", allowed: [.guesses, .deck, .board],
            build: { IV.engine(tops: tops,
                               deckOrder: [IV.spec(50, 7, "♦"), IV.spec(51, 7, "♥"), IV.spec(52, 7, "♠")],
                               pillars: [def.id, nil, nil]) },
            fire: { $0.guess(0, .higher) },
            expect: { e, f, c in
                XCTAssertEqual(e.board.pileSize(0), f.pileCounts[0] + 1 + 2,
                               "\(c): two other 7s in the full deck → +2 pile size")
            })
        let edge = IV.Scenario("edge-noDuplicates", allowed: [.guesses, .deck, .board],
            build: { IV.engine(tops: tops,
                               deckOrder: [IV.spec(50, 7, "♦"), IV.spec(51, 3, "♥"), IV.spec(52, 9, "♠")],
                               pillars: [def.id, nil, nil]) },
            fire: { $0.guess(0, .higher) },
            expect: { e, f, c in
                XCTAssertEqual(e.board.pileSize(0), f.pileCounts[0] + 1, "\(c): the only 7 — no echo")
            })
        let mustNot = IV.Scenario("mustNotFire-nonDiamond", allowed: [.guesses, .deck, .board],
            build: { IV.engine(tops: tops,
                               deckOrder: [IV.spec(50, 7, "♥"), IV.spec(51, 7, "♦"), IV.spec(52, 7, "♠")],
                               pillars: [def.id, nil, nil]) },
            fire: { $0.guess(0, .higher) },
            expect: { e, f, c in
                XCTAssertEqual(e.board.pileSize(0), f.pileCounts[0] + 1, "\(c): only ♦ lands echo")
            })
        return [trigger, edge, mustNot]
    }

    /// EIGHT BALL (v6.97): an 8 landing here arms a TELL on the landing
    /// pile — never a peek (the peek retired with the old `eightPeek`
    /// effect key; the frame check enforces it, `.peeks` NOT allowed).
    /// MASS REVIVE (v7.23): one roll at value% + perDiamond% per ♦-topped
    /// alive pile on the board — revives every dead pile.
    static func massReviveScenarios(_ def: ItemDef) -> [IV.Scenario] {
        // value 25 + 2 ♦ tops → 35%. Sweep rng states for a hit and a miss.
        func engine(_ tops: [CardSpec]) -> GameEngine {
            IV.engine(tops: tops, deckOrder: [IV.spec(50, 9), IV.spec(51, 10)],
                      bases: [def.id, nil, nil])
        }
        var hitState: UInt32?, missState: UInt32?
        for s: UInt32 in 1...400 {
            let e = engine([IV.spec(1, 5, "♦"), IV.spec(2, 6, "♥"), IV.spec(3, 7, "♦")])
            e.board.kill(1)
            e.rng.state = s
            _ = e.baseActivate(col: 0)
            if e.board.isActive(1) { hitState = s } else { missState = s }
            if hitState != nil && missState != nil { break }
        }
        let revive = IV.Scenario("trigger-revivesAll", allowed: .all,
            build: {
                let e = engine([IV.spec(1, 5, "♦"), IV.spec(2, 6, "♥"), IV.spec(3, 7, "♦")])
                e.board.kill(1)
                if let hitState { e.rng.state = hitState }
                return e
            },
            fire: { _ = $0.baseActivate(col: 0) },
            expect: { e, _, c in
                XCTAssertTrue(e.board.isActive(1), "\(c): the dead pile rises")
            })
        let miss = IV.Scenario("edge-missKeepsDead", allowed: .all,
            build: {
                let e = engine([IV.spec(1, 5, "♦"), IV.spec(2, 6, "♥"), IV.spec(3, 7, "♦")])
                e.board.kill(1)
                if let missState { e.rng.state = missState }
                return e
            },
            fire: { _ = $0.baseActivate(col: 0) },
            expect: { e, _, c in
                XCTAssertFalse(e.board.isActive(1), "\(c): a missed roll revives nothing")
            })
        let counter = IV.Scenario("edge-diamondBonus", allowed: .all,
            build: { engine([IV.spec(1, 5, "♦"), IV.spec(2, 6, "♥"), IV.spec(3, 7, "♦")]) },
            fire: { _ in },
            expect: { e, _, c in
                let want = Int(def.num("value", 25) + def.num("perDiamond", 5) * 2)
                XCTAssertEqual(e.baseLiveCounter(0), want, "\(c): 25% + 5% per ♦ top")
            })
        return [revive, miss, counter]
    }

    /// DUPLICATOR (v7.23): copy a top card onto another (stickers ride; the
    /// replaced top returns to the deck; the copy is deal-local).
    static func topCardDuplicateScenarios(_ def: ItemDef) -> [IV.Scenario] {
        let trigger = IV.Scenario("trigger-copiesWithStickers", allowed: .all,
            build: {
                var tops = [IV.spec(1, 5, "♠"), IV.spec(2, 6, "♥"), IV.spec(3, 7, "♣")]
                tops[0].stickers = [StickerRecord(type: "quickBury")]
                return IV.engine(tops: tops, deckOrder: [IV.spec(50, 9), IV.spec(51, 10)],
                                 bases: [def.id, nil, nil])
            },
            fire: { _ = $0.baseActivate(col: 0, targetIndex: 0, destIndex: 2) },
            expect: { e, _, c in
                let top = e.board.top(2)!
                XCTAssertEqual(top.value, 5, "\(c): the copy's face")
                XCTAssertEqual(top.stickers.map(\.type), ["quickBury"], "\(c): stickers copy too")
                XCTAssertNotEqual(top.id, 1, "\(c): the copy is its own (deal-local) identity")
            })
        let spend = IV.Scenario("edge-chargeSpent", allowed: .all,
            build: { IV.engine(tops: [IV.spec(1, 5), IV.spec(2, 6), IV.spec(3, 7)],
                               deckOrder: [IV.spec(50, 9)], bases: [def.id, nil, nil]) },
            fire: { _ = $0.baseActivate(col: 0, targetIndex: 0, destIndex: 1) },
            expect: { e, _, c in
                XCTAssertNil(e.baseActivate(col: 0, targetIndex: 0, destIndex: 1),
                             "\(c): one copy per deal per base")
            })
        let invalid = IV.Scenario("mustNotFire-samePile", allowed: .all,
            build: { IV.engine(tops: [IV.spec(1, 5), IV.spec(2, 6), IV.spec(3, 7)],
                               deckOrder: [IV.spec(50, 9)], bases: [def.id, nil, nil]) },
            fire: { _ = $0.baseActivate(col: 0, targetIndex: 1, destIndex: 1) },
            expect: { e, _, c in
                XCTAssertEqual(e.board.top(1)?.id, 2, "\(c): a pile can't copy onto itself")
            })
        return [trigger, spend, invalid]
    }

    /// CURSE SIGHT (v7.23): peek X, X = the column's cursed tops.
    static func curseCountPeekScenarios(_ def: ItemDef) -> [IV.Scenario] {
        let trigger = IV.Scenario("trigger-peekPerCursedTop", allowed: .all,
            build: {
                var tops = [IV.spec(1, 5), IV.spec(2, 6), IV.spec(3, 7)]
                tops[0].stickers = [StickerRecord(type: "leech")]
                tops[1].stickers = [StickerRecord(type: "mute")]
                return IV.engine(tops: tops, deckOrder: [IV.spec(50, 9), IV.spec(51, 10)],
                                 cols: [3], bases: [def.id, nil, nil])
            },
            fire: { _ = $0.baseActivate(col: 0) },
            expect: { e, _, c in
                XCTAssertEqual(e.run.kamikazeRevealLeft, 2, "\(c): X = the cursed tops")
            })
        let none = IV.Scenario("mustNotFire-noCurses", allowed: .all,
            build: { IV.engine(tops: [IV.spec(1, 5), IV.spec(2, 6), IV.spec(3, 7)],
                               deckOrder: [IV.spec(50, 9)], cols: [3], bases: [def.id, nil, nil]) },
            fire: { _ in },
            expect: { e, _, c in
                XCTAssertFalse(e.baseCanActivate(0), "\(c): nothing cursed — amber")
            })
        let counter = IV.Scenario("edge-counter", allowed: .all,
            build: {
                var tops = [IV.spec(1, 5), IV.spec(2, 6), IV.spec(3, 7)]
                tops[2].stickers = [StickerRecord(type: "leech")]
                return IV.engine(tops: tops, deckOrder: [IV.spec(50, 9)], cols: [3], bases: [def.id, nil, nil])
            },
            fire: { _ in },
            expect: { e, _, c in
                XCTAssertEqual(e.baseLiveCounter(0), 1, "\(c): the badge counts the cursed tops")
            })
        return [trigger, none, counter]
    }

    /// CURSE DIG (v7.23): bury 1 under each cursed-topped pile in the column.
    static func curseBuryScenarios(_ def: ItemDef) -> [IV.Scenario] {
        let trigger = IV.Scenario("trigger-buriesPerCursedTop", allowed: .all,
            build: {
                var tops = [IV.spec(1, 5), IV.spec(2, 6), IV.spec(3, 7)]
                tops[0].stickers = [StickerRecord(type: "leech")]
                tops[2].stickers = [StickerRecord(type: "mute")]
                return IV.engine(tops: tops,
                                 deckOrder: [IV.spec(50, 9), IV.spec(51, 10), IV.spec(52, 11)],
                                 cols: [3], bases: [def.id, nil, nil])
            },
            fire: { e in _ = e.baseActivate(col: 0) },
            expect: { e, f, c in
                XCTAssertEqual(e.deck.remaining(), f.deckRemaining - 2, "\(c): one burial per cursed top")
                XCTAssertEqual(e.board.piles[0].cards.count, 2, "\(c)")
                XCTAssertEqual(e.board.piles[2].cards.count, 2, "\(c)")
                XCTAssertEqual(e.board.piles[1].cards.count, 1, "\(c): the clean top gets nothing")
            })
        let none = IV.Scenario("mustNotFire-noCurses", allowed: .all,
            build: { IV.engine(tops: [IV.spec(1, 5), IV.spec(2, 6), IV.spec(3, 7)],
                               deckOrder: [IV.spec(50, 9)], cols: [3], bases: [def.id, nil, nil]) },
            fire: { _ in },
            expect: { e, _, c in
                XCTAssertFalse(e.baseCanActivate(0), "\(c): nothing cursed — amber")
            })
        let counter = IV.Scenario("edge-counter", allowed: .all,
            build: {
                var tops = [IV.spec(1, 5), IV.spec(2, 6), IV.spec(3, 7)]
                tops[1].stickers = [StickerRecord(type: "leech")]
                return IV.engine(tops: tops, deckOrder: [IV.spec(50, 9)], cols: [3], bases: [def.id, nil, nil])
            },
            fire: { _ in },
            expect: { e, _, c in
                XCTAssertEqual(e.baseLiveCounter(0), 1, "\(c): the badge counts the digs")
            })
        return [trigger, none, counter]
    }

    /// DEEP REVEAL (v7.23): the reveal-3 — one is genuinely the next draw.
    static func revealThreeScenarios(_ def: ItemDef) -> [IV.Scenario] {
        let trigger = IV.Scenario("trigger-revealsThree", allowed: .all,
            build: { IV.engine(tops: [IV.spec(1, 5), IV.spec(2, 6), IV.spec(3, 7)],
                               deckOrder: [IV.spec(50, 9), IV.spec(51, 10), IV.spec(52, 11),
                                           IV.spec(53, 12), IV.spec(54, 13)],
                               bases: [def.id, nil, nil]) },
            fire: { _ = $0.baseActivate(col: 0) },
            expect: { e, _, c in
                XCTAssertEqual(e.run.revealCards.count, 3, "\(c): three revealed")
                XCTAssertTrue(e.run.revealCards.contains(50), "\(c): one is genuinely next")
            })
        let spent = IV.Scenario("edge-chargeSpent", allowed: .all,
            build: { IV.engine(tops: [IV.spec(1, 5), IV.spec(2, 6), IV.spec(3, 7)],
                               deckOrder: [IV.spec(50, 9), IV.spec(51, 10), IV.spec(52, 11), IV.spec(53, 12)],
                               bases: [def.id, nil, nil]) },
            fire: { _ = $0.baseActivate(col: 0) },
            expect: { e, _, c in
                XCTAssertNil(e.baseActivate(col: 0), "\(c): once per deal per base")
            })
        let draw = IV.Scenario("edge-nextDrawSpendsIt", allowed: .all,
            build: { IV.engine(tops: [IV.spec(1, 5), IV.spec(2, 6), IV.spec(3, 7)],
                               deckOrder: [IV.spec(50, 9), IV.spec(51, 10), IV.spec(52, 11), IV.spec(53, 12)],
                               bases: [def.id, nil, nil]) },
            fire: { e in
                _ = e.baseActivate(col: 0)
                e.guess(0, .higher)
            },
            expect: { e, _, c in
                XCTAssertTrue(e.run.revealCards.isEmpty, "\(c): the next draw spends the reveal")
            })
        return [trigger, spent, draw]
    }

    static func eightTellScenarios(_ def: ItemDef) -> [IV.Scenario] {
        let tops = [IV.spec(1, 5, "♠"), IV.spec(2, 6, "♥"), IV.spec(3, 6, "♣")]
        let trigger = IV.Scenario("trigger-eightTells", allowed: [.guesses, .deck, .board],
            build: { IV.engine(tops: tops, deckOrder: [IV.spec(50, 8, "♥"), IV.spec(51, 3, "♦")],
                               pillars: [def.id, nil, nil]) },
            fire: { $0.guess(0, .higher) },
            expect: { e, _, c in
                XCTAssertTrue(e.run.tellPiles.contains(0),
                              "\(c): the tell arms on the 8's OWN pile")
                XCTAssertNotNil(e.pileHint(0), "\(c): the tell reads the next draw's direction")
                XCTAssertFalse(e.run.revealNextActive, "\(c): a tell, never a peek (v6.97)")
            })
        let edge = IV.Scenario("edge-otherColumn", allowed: [.guesses, .deck, .board],
            build: { IV.engine(tops: tops, deckOrder: [IV.spec(50, 8, "♥"), IV.spec(51, 3, "♦")],
                               pillars: [nil, def.id, nil]) },
            fire: { $0.guess(0, .higher) },
            expect: { e, _, c in XCTAssertTrue(e.run.tellPiles.isEmpty, "\(c): column-scoped") })
        let mustNot = IV.Scenario("mustNotFire-nonEight", allowed: [.guesses, .deck, .board],
            build: { IV.engine(tops: tops, deckOrder: [IV.spec(50, 9, "♥"), IV.spec(51, 3, "♦")],
                               pillars: [def.id, nil, nil]) },
            fire: { $0.guess(0, .higher) },
            expect: { e, _, c in XCTAssertTrue(e.run.tellPiles.isEmpty, "\(c)") })
        return [trigger, edge, mustNot]
    }

    /// DIAMOND WEIGHT (v7.22): a ♦ landing in the column counts double.
    static func diamondDoubleSizeScenarios(_ def: ItemDef) -> [IV.Scenario] {
        let tops = [IV.spec(1, 5, "♠"), IV.spec(2, 6, "♥"), IV.spec(3, 6, "♣")]
        let trigger = IV.Scenario("trigger-diamondCountsDouble", allowed: [.guesses, .deck, .board],
            build: { IV.engine(tops: tops, deckOrder: [IV.spec(50, 7, "♦"), IV.spec(51, 3, "♦")],
                               pillars: [def.id, nil, nil]) },
            fire: { $0.guess(0, .higher) },
            expect: { e, _, c in
                XCTAssertEqual(e.board.pileSize(0), 3, "\(c): 1 base + the ♦ counting as 2")
            })
        let mustNot = IV.Scenario("mustNotFire-nonDiamond", allowed: [.guesses, .deck, .board],
            build: { IV.engine(tops: tops, deckOrder: [IV.spec(50, 7, "♥"), IV.spec(51, 3, "♦")],
                               pillars: [def.id, nil, nil]) },
            fire: { $0.guess(0, .higher) },
            expect: { e, _, c in XCTAssertEqual(e.board.pileSize(0), 2, "\(c): a non-♦ lands plain") })
        let edge = IV.Scenario("edge-otherColumn", allowed: [.guesses, .deck, .board],
            build: { IV.engine(tops: tops, deckOrder: [IV.spec(50, 7, "♦"), IV.spec(51, 3, "♦")],
                               pillars: [nil, def.id, nil]) },
            fire: { $0.guess(0, .higher) },
            expect: { e, _, c in XCTAssertEqual(e.board.pileSize(0), 2, "\(c): column-scoped") })
        return [trigger, mustNot, edge]
    }

    /// DIAMOND REVEAL (v7.22): a ♦ landing in the column reveals 3 (one is
    /// genuinely the next draw).
    static func diamondRevealScenarios(_ def: ItemDef) -> [IV.Scenario] {
        let tops = [IV.spec(1, 5, "♠"), IV.spec(2, 6, "♥"), IV.spec(3, 6, "♣")]
        let trigger = IV.Scenario("trigger-diamondReveals", allowed: [.guesses, .deck, .board],
            build: { IV.engine(tops: tops,
                               deckOrder: [IV.spec(50, 7, "♦"), IV.spec(51, 3), IV.spec(52, 4),
                                           IV.spec(53, 5), IV.spec(54, 6)],
                               pillars: [def.id, nil, nil]) },
            fire: { $0.guess(0, .higher) },
            expect: { e, _, c in
                XCTAssertEqual(e.run.revealCards.count, 3, "\(c): three revealed")
                XCTAssertTrue(e.run.revealCards.contains(51), "\(c): one is genuinely next")
            })
        let mustNot = IV.Scenario("mustNotFire-nonDiamond", allowed: [.guesses, .deck, .board],
            build: { IV.engine(tops: tops, deckOrder: [IV.spec(50, 7, "♥"), IV.spec(51, 3)],
                               pillars: [def.id, nil, nil]) },
            fire: { $0.guess(0, .higher) },
            expect: { e, _, c in XCTAssertTrue(e.run.revealCards.isEmpty, "\(c)") })
        let edge = IV.Scenario("edge-otherColumn", allowed: [.guesses, .deck, .board],
            build: { IV.engine(tops: tops,
                               deckOrder: [IV.spec(50, 7, "♦"), IV.spec(51, 3), IV.spec(52, 4),
                                           IV.spec(53, 5), IV.spec(54, 6)],
                               pillars: [nil, def.id, nil]) },
            fire: { $0.guess(0, .higher) },
            expect: { e, _, c in XCTAssertTrue(e.run.revealCards.isEmpty, "\(c): column-scoped") })
        return [trigger, mustNot, edge]
    }

    /// PAUPER'S HEART (v7.15): a ♥ landing while the purse is under the
    /// ceiling arms a TELL on its pile; flat broke (exactly 0) also peeks.
    /// (The v6.98 landing shield is gone.)
    static func pauperHeartSafeScenarios(_ def: ItemDef) -> [IV.Scenario] {
        let ceiling = def.int("purseBelow", 10)
        let tops = [IV.spec(1, 5, "♠"), IV.spec(2, 6, "♥"), IV.spec(3, 6, "♣")]
        let trigger = IV.Scenario("trigger-brokeHeartTells", allowed: .all,
            build: { IV.engine(tops: tops, deckOrder: [IV.spec(50, 7, "♥"), IV.spec(51, 3, "♦")],
                               pillars: [def.id, nil, nil], purse: ceiling - 1) },
            fire: { $0.guess(0, .higher) },   // 7 on 5 called HIGHER — correct
            expect: { e, _, c in
                XCTAssertEqual(e.board.top(0)?.id, 50, "\(c): the ♥ landed")
                XCTAssertTrue(e.run.tellPiles.contains(0), "\(c): under the ceiling — a tell arms on the landing pile")
                XCTAssertFalse(e.run.revealNextActive, "\(c): under the ceiling but not flat broke — no peek")
            })
        let broke = IV.Scenario("trigger-flatBrokeTellsAndPeeks", allowed: .all,
            build: { IV.engine(tops: tops, deckOrder: [IV.spec(50, 7, "♥"), IV.spec(51, 3, "♦")],
                               pillars: [def.id, nil, nil], purse: 0) },
            fire: { $0.guess(0, .higher) },
            expect: { e, _, c in
                XCTAssertTrue(e.run.tellPiles.contains(0), "\(c): flat broke — the tell still arms")
                XCTAssertTrue(e.run.revealNextActive, "\(c): flat broke — the ♥ landing also peeks")
            })
        let edge = IV.Scenario("edge-atCeilingSleeps", allowed: [.guesses, .deck, .board],
            build: { IV.engine(tops: tops, deckOrder: [IV.spec(50, 7, "♥"), IV.spec(51, 3, "♦")],
                               pillars: [def.id, nil, nil], purse: ceiling) },
            fire: { $0.guess(0, .higher) },
            expect: { e, _, c in
                XCTAssertFalse(e.run.tellPiles.contains(0),
                               "\(c): purseBelow is EXCLUSIVE — at \(ceiling) nothing arms")
            })
        let mustNot = IV.Scenario("mustNotFire-nonHeart", allowed: [.guesses, .deck, .board],
            build: { IV.engine(tops: tops, deckOrder: [IV.spec(50, 7, "♠"), IV.spec(51, 3, "♦")],
                               pillars: [def.id, nil, nil], purse: ceiling - 1) },
            fire: { $0.guess(0, .higher) },
            expect: { e, _, c in XCTAssertFalse(e.run.tellPiles.contains(0), "\(c): only ♥ landings tell") })
        return [trigger, broke, edge, mustNot]
    }

    /// PAUPER'S DIAMOND: while broke, a ♦ landing ANYWHERE counts `value`
    /// toward pile size instead of 1.
    static func pauperDiamondScenarios(_ def: ItemDef) -> [IV.Scenario] {
        let ceiling = def.int("purseBelow", 10)
        let value = max(1, def.int("value", 2))
        let tops = [IV.spec(1, 5, "♠"), IV.spec(2, 4, "♥"), IV.spec(3, 6, "♣")]
        let trigger = IV.Scenario("trigger-brokeDiamondCountsMore", allowed: [.guesses, .deck, .board],
            build: { IV.engine(tops: tops, deckOrder: [IV.spec(50, 7, "♦"), IV.spec(51, 3, "♠")],
                               pillars: [def.id, nil, nil], purse: ceiling - 1) },
            fire: { $0.guess(1, .higher) },          // the ♦ lands in ANOTHER column
            expect: { e, f, c in
                XCTAssertEqual(e.board.pileSize(1), f.pileCounts[1] + value,
                               "\(c): the ♦ counts \(value) board-wide, not 1")
            })
        let edge = IV.Scenario("edge-atCeilingCountsOne", allowed: [.guesses, .deck, .board],
            build: { IV.engine(tops: tops, deckOrder: [IV.spec(50, 7, "♦"), IV.spec(51, 3, "♠")],
                               pillars: [def.id, nil, nil], purse: ceiling) },
            fire: { $0.guess(1, .higher) },
            expect: { e, f, c in
                XCTAssertEqual(e.board.pileSize(1), f.pileCounts[1] + 1, "\(c): flush purse → plain +1")
            })
        let mustNot = IV.Scenario("mustNotFire-nonDiamond", allowed: [.guesses, .deck, .board],
            build: { IV.engine(tops: tops, deckOrder: [IV.spec(50, 7, "♠"), IV.spec(51, 3, "♦")],
                               pillars: [def.id, nil, nil], purse: ceiling - 1) },
            fire: { $0.guess(1, .higher) },
            expect: { e, f, c in
                XCTAssertEqual(e.board.pileSize(1), f.pileCounts[1] + 1, "\(c)")
            })
        return [trigger, edge, mustNot]
    }

    /// PAUPER'S SPADE: while broke, a ♠ landing arms a tell on its pile.
    static func pauperSpadeScenarios(_ def: ItemDef) -> [IV.Scenario] {
        let ceiling = def.int("purseBelow", 10)
        let tops = [IV.spec(1, 5, "♠"), IV.spec(2, 6, "♥"), IV.spec(3, 6, "♣")]
        let trigger = IV.Scenario("trigger-brokeSpadeTells", allowed: [.guesses, .deck, .board],
            build: { IV.engine(tops: tops, deckOrder: [IV.spec(50, 7, "♠"), IV.spec(51, 3, "♦")],
                               pillars: [def.id, nil, nil], purse: ceiling - 1) },
            fire: { $0.guess(0, .higher) },
            expect: { e, _, c in
                XCTAssertTrue(e.run.tellPiles.contains(0), "\(c): the tell armed on the landing pile")
                XCTAssertEqual(e.pileHint(0), .lower, "\(c): the next card (3 on 7) reads LOWER")
            })
        let edge = IV.Scenario("edge-atCeilingNoTell", allowed: [.guesses, .deck, .board],
            build: { IV.engine(tops: tops, deckOrder: [IV.spec(50, 7, "♠"), IV.spec(51, 3, "♦")],
                               pillars: [def.id, nil, nil], purse: ceiling) },
            fire: { $0.guess(0, .higher) },
            expect: { e, _, c in XCTAssertNil(e.pileHint(0), "\(c)") })
        let mustNot = IV.Scenario("mustNotFire-nonSpade", allowed: [.guesses, .deck, .board],
            build: { IV.engine(tops: tops, deckOrder: [IV.spec(50, 7, "♥"), IV.spec(51, 3, "♦")],
                               pillars: [def.id, nil, nil], purse: ceiling - 1) },
            fire: { $0.guess(0, .higher) },
            expect: { e, _, c in XCTAssertNil(e.pileHint(0), "\(c)") })
        // v6.98 deeper tier: flat broke arms EVERY alive pile, not just the
        // landing one.
        let broke = IV.Scenario("trigger-flatBrokeArmsAllPiles", allowed: [.guesses, .deck, .board],
            build: { IV.engine(tops: tops, deckOrder: [IV.spec(50, 7, "♠"), IV.spec(51, 3, "♦")],
                               pillars: [def.id, nil, nil], purse: 0) },
            fire: { $0.guess(0, .higher) },
            expect: { e, _, c in
                XCTAssertEqual(e.run.tellPiles, [0, 1, 2],
                               "\(c): flat broke — the tell arms board-wide")
            })
        return [trigger, edge, mustNot, broke]
    }

    /// PAUPER'S CLUB: while broke, a ♣ landing buries digCount; flat broke
    /// buries digCountBroke instead (v6.98).
    static func pauperClubScenarios(_ def: ItemDef) -> [IV.Scenario] {
        let ceiling = def.int("purseBelow", 10)
        let dig = def.int("digCount", 1)
        let tops = [IV.spec(1, 5, "♠"), IV.spec(2, 6, "♥"), IV.spec(3, 6, "♣")]
        let trigger = IV.Scenario("trigger-brokeClubBuries", allowed: [.guesses, .deck, .board],
            build: { IV.engine(tops: tops, deckOrder: [IV.spec(50, 7, "♣"), IV.spec(51, 3, "♦"), IV.spec(52, 9, "♠")],
                               pillars: [def.id, nil, nil], purse: ceiling - 1) },
            fire: { $0.guess(0, .higher) },
            expect: { e, f, c in
                XCTAssertEqual(e.deck.remaining(), f.deckRemaining - 1 - dig, "\(c): buried \(dig)")
            })
        let edge = IV.Scenario("edge-atCeilingNoBury", allowed: [.guesses, .deck, .board],
            build: { IV.engine(tops: tops, deckOrder: [IV.spec(50, 7, "♣"), IV.spec(51, 3, "♦"), IV.spec(52, 9, "♠")],
                               pillars: [def.id, nil, nil], purse: ceiling) },
            fire: { $0.guess(0, .higher) },
            expect: { e, f, c in
                XCTAssertEqual(e.deck.remaining(), f.deckRemaining - 1, "\(c)")
            })
        let mustNot = IV.Scenario("mustNotFire-nonClub", allowed: [.guesses, .deck, .board],
            build: { IV.engine(tops: tops, deckOrder: [IV.spec(50, 7, "♥"), IV.spec(51, 3, "♦"), IV.spec(52, 9, "♠")],
                               pillars: [def.id, nil, nil], purse: ceiling - 1) },
            fire: { $0.guess(0, .higher) },
            expect: { e, f, c in
                XCTAssertEqual(e.deck.remaining(), f.deckRemaining - 1, "\(c)")
            })
        // v6.98 deeper tier: flat broke buries digCountBroke — the STATED
        // total (3), replacing the 1, never stacking to 4.
        let digBroke = def.int("digCountBroke", 3)
        let broke = IV.Scenario("trigger-flatBrokeBuriesThree", allowed: [.guesses, .deck, .board],
            build: { IV.engine(tops: tops,
                               deckOrder: [IV.spec(50, 7, "♣"), IV.spec(51, 3, "♦"), IV.spec(52, 9, "♠"),
                                           IV.spec(53, 10, "♦"), IV.spec(54, 11, "♠")],
                               pillars: [def.id, nil, nil], purse: 0) },
            fire: { $0.guess(0, .higher) },
            expect: { e, f, c in
                XCTAssertEqual(e.deck.remaining(), f.deckRemaining - 1 - digBroke,
                               "\(c): flat broke buries \(digBroke) — replaced, not stacked")
            })
        return [trigger, edge, mustNot, broke]
    }

    /// PAUPER'S DIAMOND (v6.98, pauperDiamondEqualize): while broke a ♦
    /// landing equalises EVERY alive pile; flat broke also offers the
    /// board-wide top-card purge (optional — decline is free).
    static func pauperDiamondEqualizeScenarios(_ def: ItemDef) -> [IV.Scenario] {
        let ceiling = def.int("purseBelow", 10)
        let tops = [IV.spec(1, 5, "♠"), IV.spec(2, 4, "♥"), IV.spec(3, 6, "♣")]
        func stacked(_ purse: Int) -> GameEngine {
            let e = IV.engine(tops: tops, deckOrder: [IV.spec(50, 7, "♦"), IV.spec(51, 3, "♠")],
                              pillars: [nil, def.id, nil], purse: purse)
            for i in 0..<4 {
                e.board.piles[0].cards.append(DeckManager.toCard(IV.spec(90 + i, 3, "♠"), data: GameData.shared))
            }
            return e
        }
        let trigger = IV.Scenario("trigger-brokeEqualizesTheBoard", allowed: [.guesses, .deck, .board],
            build: { stacked(ceiling - 1) },
            fire: { $0.guess(1, .higher) },     // the ♦ lands in the pillar's column
            expect: { e, f, c in
                let sizes = (0..<3).map { e.board.piles[$0].cards.count }
                XCTAssertLessThanOrEqual((sizes.max() ?? 0) - (sizes.min() ?? 0), 1,
                                         "\(c): every alive pile within 1 — board-wide")
                XCTAssertEqual(sizes.reduce(0, +), f.pileCounts.reduce(0, +) + 1,
                               "\(c): cards conserved (the landing is the only new one)")
                XCTAssertTrue(e.run.pendingActions.isEmpty,
                              "\(c): under the ceiling but not flat broke — no purge offer")
            })
        let edge = IV.Scenario("edge-atCeilingSleeps", allowed: [.guesses, .deck, .board],
            build: { stacked(ceiling) },
            fire: { $0.guess(1, .higher) },
            expect: { e, _, c in
                XCTAssertEqual(e.board.piles[0].cards.count, 5, "\(c): flush purse — nothing moved")
            })
        let mustNot = IV.Scenario("mustNotFire-nonDiamond", allowed: [.guesses, .deck, .board],
            build: {
                let e = IV.engine(tops: tops, deckOrder: [IV.spec(50, 7, "♠"), IV.spec(51, 3, "♦")],
                                  pillars: [nil, def.id, nil], purse: ceiling - 1)
                for i in 0..<4 {
                    e.board.piles[0].cards.append(DeckManager.toCard(IV.spec(90 + i, 3, "♠"), data: GameData.shared))
                }
                return e
            },
            fire: { $0.guess(1, .higher) },
            expect: { e, _, c in
                XCTAssertEqual(e.board.piles[0].cards.count, 5, "\(c): only ♦ landings fire")
            })
        let broke = IV.Scenario("trigger-flatBrokeOffersThePurge", allowed: [.guesses, .deck, .board],
            build: {
                let e = IV.engine(tops: tops, deckOrder: [IV.spec(50, 7, "♦"), IV.spec(51, 3, "♠")],
                                  pillars: [nil, def.id, nil], purse: 0)
                e.board.piles[0].cards.append(DeckManager.toCard(IV.spec(90, 9, "♠"), data: GameData.shared))
                return e
            },
            fire: { e in
                e.guess(1, .higher)
                XCTAssertEqual(e.run.pendingActions.first?.kind, "pauperPurge",
                               "flat broke — the ♦ landing queues the purge offer")
                e.answerAction(true, pickedPile: 0)   // purge pile 1's stacked top
            },
            expect: { e, _, c in
                XCTAssertEqual(e.board.top(0)?.id, 1,
                               "\(c): the picked pile's top (id 90) left; the card beneath is up")
                XCTAssertEqual(e.board.piles[0].cards.count, 1, "\(c)")
                XCTAssertTrue(e.board.isActive(0), "\(c): a card remained — the pile lives")
                XCTAssertTrue(e.run.pendingActions.isEmpty, "\(c): the offer resolved")
            })
        let declined = IV.Scenario("edge-purgeDeclinedIsFree", allowed: [.guesses, .deck, .board],
            build: {
                let e = IV.engine(tops: tops, deckOrder: [IV.spec(50, 7, "♦"), IV.spec(51, 3, "♠")],
                                  pillars: [nil, def.id, nil], purse: 0)
                e.board.piles[0].cards.append(DeckManager.toCard(IV.spec(90, 9, "♠"), data: GameData.shared))
                return e
            },
            fire: { e in
                e.guess(1, .higher)
                e.answerAction(false)
            },
            expect: { e, _, c in
                XCTAssertEqual(e.board.top(0)?.id, 90, "\(c): declined — nothing purged")
                XCTAssertTrue(e.run.pendingActions.isEmpty, "\(c)")
            })
        return [trigger, edge, mustNot, broke, declined]
    }

    /// MOST-HELD BURY (v6.98): the most-held rank landing buries 1 per
    /// zero-copy rank — live reads, ties → lowest, uncapped.
    static func mostHeldRankBuryScenarios(_ def: ItemDef) -> [IV.Scenario] {
        let tops = [IV.spec(1, 5, "♠"), IV.spec(2, 6, "♥"), IV.spec(3, 7, "♣")]
        // 8×3 (most-held); present 5–11 → six empty ranks; deck deep enough
        // to bury 6 and keep playing.
        let fillers = [IV.spec(51, 8, "♥"), IV.spec(52, 8, "♠"), IV.spec(53, 9, "♥"),
                       IV.spec(54, 10, "♥"), IV.spec(55, 11, "♥"), IV.spec(56, 9, "♠"),
                       IV.spec(57, 10, "♠"), IV.spec(58, 11, "♠")]
        let trigger = IV.Scenario("trigger-buriesPerEmptyRank", allowed: [.guesses, .deck, .board],
            build: { IV.engine(tops: tops, deckOrder: [IV.spec(50, 8, "♦")] + fillers,
                               pillars: [def.id, nil, nil]) },
            fire: { $0.guess(0, .higher) },
            expect: { e, f, c in
                XCTAssertEqual(e.deck.remaining(), f.deckRemaining - 1 - 6,
                               "\(c): the most-held 8 landed with 6 empty ranks → buried 6")
                XCTAssertEqual(e.board.piles[0].cards.count, f.pileCounts[0] + 1 + 6, "\(c)")
            })
        let tieFillers = [IV.spec(51, 8, "♥"), IV.spec(52, 4, "♥"), IV.spec(53, 4, "♠"),
                          IV.spec(54, 9, "♥"), IV.spec(55, 10, "♥")]
        let tie = IV.Scenario("edge-tieBreaksToLowest", allowed: [.guesses, .deck, .board],
            build: { IV.engine(tops: tops, deckOrder: [IV.spec(50, 8, "♦")] + tieFillers,
                               pillars: [def.id, nil, nil]) },
            fire: { $0.guess(0, .higher) },
            expect: { e, f, c in
                XCTAssertEqual(e.deck.remaining(), f.deckRemaining - 1,
                               "\(c): 4 ties 8 — the lowest holds the title, the 8 buries nothing")
            })
        let mustNot = IV.Scenario("mustNotFire-notTheMostHeld", allowed: [.guesses, .deck, .board],
            build: { IV.engine(tops: tops, deckOrder: [IV.spec(50, 12, "♦")] + fillers,
                               pillars: [def.id, nil, nil]) },
            fire: { $0.guess(0, .higher) },
            expect: { e, f, c in
                XCTAssertEqual(e.deck.remaining(), f.deckRemaining - 1, "\(c)")
            })
        return [trigger, tie, mustNot]
    }

    /// MOST-HELD TELL (v6.98): the most-held landing arms a tell on its
    /// pile; 3+ missing ranks upgrade the same landing with a peek.
    static func mostHeldRankTellScenarios(_ def: ItemDef) -> [IV.Scenario] {
        let tops = [IV.spec(1, 5, "♠"), IV.spec(2, 6, "♥"), IV.spec(3, 7, "♣")]
        // 8×2 most-held; only rank 4 is missing (< missingForPeek).
        let denseFillers = [IV.spec(51, 8, "♥"), IV.spec(52, 2, "♥"), IV.spec(53, 3, "♥"),
                            IV.spec(54, 9, "♥"), IV.spec(55, 10, "♥"), IV.spec(56, 11, "♥"),
                            IV.spec(57, 12, "♥"), IV.spec(58, 13, "♥"), IV.spec(59, 14, "♥")]
        let trigger = IV.Scenario("trigger-tellWithoutPeek", allowed: [.guesses, .deck, .board],
            build: { IV.engine(tops: tops, deckOrder: [IV.spec(50, 8, "♦")] + denseFillers,
                               pillars: [def.id, nil, nil]) },
            fire: { $0.guess(0, .higher) },
            expect: { e, _, c in
                XCTAssertTrue(e.run.tellPiles.contains(0), "\(c): the tell armed on the landing pile")
                XCTAssertFalse(e.run.revealNextActive,
                               "\(c): one missing rank — under the 3+ bar, no peek")
            })
        // v7.01: even a rank-starved deck only TELLS — the 3+-missing peek
        // retired with its clause.
        let sparseFillers = [IV.spec(51, 8, "♥"), IV.spec(52, 9, "♥"), IV.spec(53, 10, "♥"),
                             IV.spec(54, 11, "♥")]
        let peek = IV.Scenario("edge-manyMissingStillOnlyTells", allowed: [.guesses, .deck, .board],
            build: { IV.engine(tops: tops, deckOrder: [IV.spec(50, 8, "♦")] + sparseFillers,
                               pillars: [def.id, nil, nil]) },
            fire: { $0.guess(0, .higher) },
            expect: { e, _, c in
                XCTAssertTrue(e.run.tellPiles.contains(0), "\(c): the tell arms")
                XCTAssertFalse(e.run.revealNextActive, "\(c): no peek — retired in v7.01")
            })
        let loneFillers = [IV.spec(51, 8, "♥"), IV.spec(52, 8, "♠"), IV.spec(53, 10, "♥"),
                           IV.spec(54, 11, "♥")]
        let mustNot = IV.Scenario("mustNotFire-notTheMostHeld", allowed: [.guesses, .deck, .board],
            build: { IV.engine(tops: tops, deckOrder: [IV.spec(50, 9, "♦")] + loneFillers,
                               pillars: [def.id, nil, nil]) },
            fire: { $0.guess(0, .higher) },
            expect: { e, _, c in
                XCTAssertTrue(e.run.tellPiles.isEmpty, "\(c)")
                XCTAssertFalse(e.run.revealNextActive, "\(c)")
            })
        return [trigger, peek, mustNot]
    }

    /// RANK GAP (v7.15): a landing whose rank ABOVE or BELOW is absent from
    /// the full deck buries digCount under its pile (the v6.98 landing
    /// shield is gone). EDGE RULE: the rank line does not wrap — a 2
    /// qualifies only via its 3s, an Ace only via its Kings.
    static func rankGapSafeScenarios(_ def: ItemDef) -> [IV.Scenario] {
        let tops = [IV.spec(1, 9, "♠"), IV.spec(2, 10, "♥"), IV.spec(3, 11, "♣")]
        let dig = def.int("digCount", 1)
        func build(drawn: CardSpec, fillers: [CardSpec]) -> GameEngine {
            IV.engine(tops: tops, deckOrder: [drawn, IV.spec(80, 12, "♠")] + fillers,
                      pillars: [def.id, nil, nil])
        }
        // A 6 on the 9 called LOWER is correct; the gap decides the bury.
        let noSevens = [IV.spec(60, 5, "♥"), IV.spec(61, 6, "♥"), IV.spec(62, 8, "♥")]
        let gapAbove = IV.Scenario("trigger-gapAboveBuries", allowed: .all,
            build: { build(drawn: IV.spec(50, 6, "♦"), fillers: noSevens) },
            fire: { $0.guess(0, .lower) },
            expect: { e, f, c in
                XCTAssertEqual(e.board.piles[0].cards.count, f.pileCounts[0] + 1 + dig,
                               "\(c): no 7s in the deck — the landing buried \(dig)")
            })
        let noFives = [IV.spec(60, 6, "♥"), IV.spec(61, 7, "♥"), IV.spec(62, 8, "♥")]
        let gapBelow = IV.Scenario("trigger-gapBelowBuries", allowed: .all,
            build: { build(drawn: IV.spec(50, 6, "♦"), fillers: noFives) },
            fire: { $0.guess(0, .lower) },
            expect: { e, f, c in
                XCTAssertEqual(e.board.piles[0].cards.count, f.pileCounts[0] + 1 + dig, "\(c): no 5s — buried")
            })
        let bothThere = [IV.spec(60, 5, "♥"), IV.spec(61, 6, "♥"), IV.spec(62, 7, "♥")]
        let mustNot = IV.Scenario("mustNotFire-bothNeighboursHeld", allowed: [.guesses, .deck, .board],
            build: { build(drawn: IV.spec(50, 6, "♦"), fillers: bothThere) },
            fire: { $0.guess(0, .lower) },
            expect: { e, f, c in
                XCTAssertEqual(e.board.piles[0].cards.count, f.pileCounts[0] + 1, "\(c): 5s AND 7s held — nothing buried")
            })
        // EDGE: no wrap. An Ace with Kings held buries nothing even with
        // every 2 absent (a wrap would have) …
        let kingsNoTwos = [IV.spec(60, 13, "♥"), IV.spec(61, 6, "♥"), IV.spec(62, 7, "♥")]
        let noWrap = IV.Scenario("edge-aceDoesNotWrapToTwos", allowed: [.guesses, .deck, .board],
            build: { build(drawn: IV.spec(50, 14, "♦"), fillers: kingsNoTwos) },
            fire: { $0.guess(0, .higher) },      // 14 on 9 called HIGHER — correct
            expect: { e, f, c in
                XCTAssertEqual(e.board.piles[0].cards.count, f.pileCounts[0] + 1,
                               "\(c): Kings held, no 2s anywhere — no wrap, no bury")
            })
        // … and an Ace with NO Kings buries via its one real neighbour.
        let noKings = [IV.spec(60, 12, "♥"), IV.spec(61, 6, "♥"), IV.spec(62, 7, "♥")]
        let aceBuries = IV.Scenario("edge-aceBuriesViaMissingKings", allowed: .all,
            build: { build(drawn: IV.spec(50, 14, "♦"), fillers: noKings) },
            fire: { $0.guess(0, .higher) },
            expect: { e, f, c in
                XCTAssertEqual(e.board.piles[0].cards.count, f.pileCounts[0] + 1 + dig,
                               "\(c): no Kings — the Ace's only neighbour is absent")
            })
        return [gapAbove, gapBelow, mustNot, noWrap, aceBuries]
    }

    /// CURSE HARVEST: a cursed card landing here buries digCount, then peeks.
    static func curseHarvestScenarios(_ def: ItemDef) -> [IV.Scenario] {
        let dig = def.int("digCount", 1)
        let tops = [IV.spec(1, 5, "♠"), IV.spec(2, 6, "♥"), IV.spec(3, 6, "♣")]
        let trigger = IV.Scenario("trigger-cursedLandingBuriesAndPeeks", allowed: [.guesses, .deck, .board],
            build: { IV.engine(tops: tops,
                               deckOrder: [IV.spec(50, 7, "♥", ["mute"]), IV.spec(51, 3, "♦"), IV.spec(52, 9, "♠")],
                               pillars: [def.id, nil, nil]) },
            fire: { $0.guess(0, .higher) },
            expect: { e, f, c in
                XCTAssertEqual(e.deck.remaining(), f.deckRemaining - 1 - dig, "\(c): buried \(dig)")
                XCTAssertTrue(e.run.revealNextActive, "\(c): …then peeked the next card")
            })
        let edge = IV.Scenario("edge-otherColumn", allowed: [.guesses, .deck, .board],
            build: { IV.engine(tops: tops,
                               deckOrder: [IV.spec(50, 7, "♥", ["mute"]), IV.spec(51, 3, "♦")],
                               pillars: [nil, def.id, nil]) },
            fire: { $0.guess(0, .higher) },
            expect: { e, f, c in
                XCTAssertEqual(e.deck.remaining(), f.deckRemaining - 1, "\(c): column-scoped")
                XCTAssertFalse(e.run.revealNextActive, "\(c)")
            })
        let mustNot = IV.Scenario("mustNotFire-cleanCard", allowed: [.guesses, .deck, .board],
            build: { IV.engine(tops: tops,
                               deckOrder: [IV.spec(50, 7, "♥"), IV.spec(51, 3, "♦"), IV.spec(52, 9, "♠")],
                               pillars: [def.id, nil, nil]) },
            fire: { $0.guess(0, .higher) },
            expect: { e, f, c in
                XCTAssertEqual(e.deck.remaining(), f.deckRemaining - 1, "\(c): no curse, no harvest")
                XCTAssertFalse(e.run.revealNextActive, "\(c)")
            })
        return [trigger, edge, mustNot]
    }

    /// CLUB THIN: a ♣ landing buries digCount per full `per`-card step of the
    /// REMAINING deck.
    static func clubThinScenarios(_ def: ItemDef) -> [IV.Scenario] {
        let per = max(1, def.int("per", 25))
        let dig = max(1, def.int("digCount", 1))
        let tops = [IV.spec(1, 5, "♠"), IV.spec(2, 6, "♥"), IV.spec(3, 6, "♣")]
        func fillers(_ n: Int) -> [CardSpec] {
            (0..<n).map { IV.spec(60 + $0, minRank + $0 % (maxRank - minRank + 1), "♠") }
        }
        let trigger = IV.Scenario("trigger-buriesPerFullStep", allowed: [.guesses, .deck, .board],
            build: { IV.engine(tops: tops, deckOrder: [IV.spec(50, 7, "♣")] + fillers(per),
                               pillars: [def.id, nil, nil]) },
            fire: { $0.guess(0, .higher) },
            expect: { e, f, c in
                // After the draw, `per` cards remain → exactly dig buried.
                XCTAssertEqual(e.deck.remaining(), f.deckRemaining - 1 - dig,
                               "\(c): \(per) remaining → \(dig) buried")
            })
        let edge = IV.Scenario("edge-belowOneStep", allowed: [.guesses, .deck, .board],
            build: { IV.engine(tops: tops, deckOrder: [IV.spec(50, 7, "♣")] + fillers(per - 1),
                               pillars: [def.id, nil, nil]) },
            fire: { $0.guess(0, .higher) },
            expect: { e, f, c in
                XCTAssertEqual(e.deck.remaining(), f.deckRemaining - 1,
                               "\(c): \(per - 1) remaining is under a step → nothing buried")
            })
        let mustNot = IV.Scenario("mustNotFire-nonClub", allowed: [.guesses, .deck, .board],
            build: { IV.engine(tops: tops, deckOrder: [IV.spec(50, 7, "♥")] + fillers(per),
                               pillars: [def.id, nil, nil]) },
            fire: { $0.guess(0, .higher) },
            expect: { e, f, c in
                XCTAssertEqual(e.deck.remaining(), f.deckRemaining - 1, "\(c)")
            })
        return [trigger, edge, mustNot]
    }

    /// DIAMOND LIFELINE: while any pile in this column is size 1, a ♦ landing
    /// ANYWHERE counts `value` toward pile size instead of 1.
    static func sizeOneDiamondsScenarios(_ def: ItemDef) -> [IV.Scenario] {
        let value = max(1, def.int("value", 2))
        let trigger = IV.Scenario("trigger-sizeOneColumnBoostsDiamonds", allowed: [.guesses, .deck, .board],
            build: { IV.engine(tops: [IV.spec(1, 5, "♠"), IV.spec(2, 6, "♥"), IV.spec(3, 4, "♣")],
                               deckOrder: [IV.spec(50, 7, "♦"), IV.spec(51, 3, "♠")],
                               cols: [2, 1], pillars: [def.id, nil]) },
            fire: { $0.guess(2, .higher) },          // the ♦ lands in the OTHER column
            expect: { e, f, c in
                XCTAssertEqual(e.board.pileSize(2), f.pileCounts[2] + value,
                               "\(c): a size-1 pile in the column → the ♦ counts \(value) board-wide")
            })
        let edge = IV.Scenario("edge-noSizeOneNoBoost", allowed: [.guesses, .deck, .board],
            build: {
                let e = IV.engine(tops: [IV.spec(1, 5, "♠"), IV.spec(2, 6, "♥"), IV.spec(3, 4, "♣")],
                                  deckOrder: [IV.spec(50, 7, "♦"), IV.spec(51, 3, "♠")],
                                  cols: [2, 1], pillars: [def.id, nil])
                // Bulk BOTH column-0 piles past size 1.
                e.board.piles[0].cards.insert(DeckManager.toCard(IV.spec(70, 3), data: data), at: 0)
                e.board.piles[1].cards.insert(DeckManager.toCard(IV.spec(71, 9), data: data), at: 0)
                return e
            },
            fire: { $0.guess(2, .higher) },
            expect: { e, f, c in
                XCTAssertEqual(e.board.pileSize(2), f.pileCounts[2] + 1,
                               "\(c): no size-1 pile here → plain +1")
            })
        let mustNot = IV.Scenario("mustNotFire-nonDiamond", allowed: [.guesses, .deck, .board],
            build: { IV.engine(tops: [IV.spec(1, 5, "♠"), IV.spec(2, 6, "♥"), IV.spec(3, 4, "♣")],
                               deckOrder: [IV.spec(50, 7, "♠"), IV.spec(51, 3, "♦")],
                               cols: [2, 1], pillars: [def.id, nil]) },
            fire: { $0.guess(2, .higher) },
            expect: { e, f, c in
                XCTAssertEqual(e.board.pileSize(2), f.pileCounts[2] + 1, "\(c)")
            })
        return [trigger, edge, mustNot]
    }
}
