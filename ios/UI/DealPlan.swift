import Foundation
import GameCore

/// Everything one deal needs, computed ONCE at entry — the web `startRun`'s
/// deck/pile/seed derivation, ported exactly. A resume rebuilds the same plan
/// from the persisted seed + subset; a reshuffle re-mints with the stepped
/// reshuffle index.
public struct DealPlan {
    public var deckForDeal: [CardSpec]
    public var piles: Int
    public var seed: UInt32
    public var nodeId: Int
    public var isBoss: Bool
    public var stage: Int
    public var rating: Int
    /// The fixed flat reward shown all deal (0 for an ambush).
    public var flatReward: Double
    public var isAmbush: Bool
    public var ambushBounty: Double
    public var ambushNodeId: Int?
    /// Persisted so a resume rebuilds the exact subset in its exact order.
    public var subsetIds: [Int]?
    public var fullDeckCount: Int
    public var reshuffleIndex: Int
    public var redealCost: Double
    /// v7.18 THE KOWBOY's RED OR BLACK: this deal is his game — colour
    /// calls, no items, the largest pile pays (RedOrBlack in GameCore).
    public var redOrBlack = false
    /// The mystery node his game came from (-1 for the debug jump: nothing to
    /// clear when it ends).
    public var redOrBlackNodeId: Int?
    /// v7.19 THE KOWBOY's STANDOFF: this deal is his duel — higher/lower
    /// calls, alternating turns, first side to `Standoff.killLimit` kills
    /// loses (Standoff in GameCore). Never both flags at once.
    public var standoff = false
    /// The mystery node the duel came from (-1 for the debug jump).
    public var standoffNodeId: Int?
    /// v7.19 THE KOWBOY's CALL THE SUIT: this deal is his suit game — exact-
    /// suit calls, a bare loadout, `payoutMult` × the largest pile pays
    /// (CallTheSuit in GameCore). Never more than one Kowboy flag at once.
    public var callTheSuit = false
    /// v7.25 THE KOWBOY's TABLE GAMES on the deal board.
    public var blackjack = false
    public var blackjackNodeId: Int?
    public var insideOutside = false
    public var insideOutsideNodeId: Int?
    /// The mystery node his game came from (-1 for the debug jump).
    public var callTheSuitNodeId: Int?
    /// v7.26 BLUBBERY: the suits this deal plays (nil = every suit / not a
    /// suit-subset deal). The engine's census treats the rest as played.
    public var inPlaySuits: [String]?
}

public enum DealPlanner {

    public static let redealBaseCost = 3.0   // v7.02 (was 5)
    public static let redealStep = 1.0       // v7.02: NOT tied to the base

    public struct AmbushSpec {
        public var cards: Int
        public var piles: Int
        public var bounty: Double
        public var nodeId: Int
        public init(cards: Int, piles: Int, bounty: Double, nodeId: Int) {
            self.cards = cards; self.piles = piles; self.bounty = bounty; self.nodeId = nodeId
        }
    }

    /// v7.18 THE KOWBOY's game, as a plan input: only the node it clears.
    public struct RedOrBlackSpec {
        public var nodeId: Int
        public init(nodeId: Int) { self.nodeId = nodeId }
    }

    /// v7.19 THE KOWBOY's STANDOFF, as a plan input: only the node it clears.
    public struct StandoffSpec {
        public var nodeId: Int
        public init(nodeId: Int) { self.nodeId = nodeId }
    }

    /// v7.19 THE KOWBOY's CALL THE SUIT, as a plan input: only the node it
    /// clears.
    public struct CallTheSuitSpec {
        public var nodeId: Int
        public init(nodeId: Int) { self.nodeId = nodeId }
    }

    /// CALL THE SUIT's plan (v7.19): the player's WHOLE current deck on the
    /// game's pile count, no subset, no flat reward — its seed rides its own
    /// keyed substream so the ordinary deal streams never shift. A reshuffle
    /// re-mints with the stepped index like any deal.
    /// v7.25: his TABLE games' plan inputs — only the node they clear.
    public struct BlackjackSpec {
        public var nodeId: Int
        public init(nodeId: Int) { self.nodeId = nodeId }
    }
    public struct InsideOutsideSpec {
        public var nodeId: Int
        public init(nodeId: Int) { self.nodeId = nodeId }
    }

    /// BLACKJACK's plan (v7.25): the whole current deck as the shoe on the
    /// hand layout (5 columns × his row / yours), no subset, no flat reward;
    /// its own seed stream.
    public static func blackjackPlan(campaign: CampaignState, spec: BlackjackSpec,
                                     reshuffleIndex: Int, redealCost: Double = redealBaseCost,
                                     resumeSeed: UInt32? = nil) -> DealPlan {
        let deck = campaign.getRunDeck()
        let layout = Blackjack.layout()
        let seed = resumeSeed ?? {
            let rng = runRng(seed: campaign.runSeed,
                             [.s("blackjack"), .n(spec.nodeId), .n(reshuffleIndex)])
            return UInt32(rng.next() * 4294967296.0)
        }()
        return DealPlan(deckForDeal: deck, piles: layout.piles, seed: seed,
                        nodeId: spec.nodeId, isBoss: false, stage: 0, rating: 0,
                        flatReward: 0, isAmbush: false, ambushBounty: 0, ambushNodeId: nil,
                        subsetIds: nil, fullDeckCount: deck.count,
                        reshuffleIndex: reshuffleIndex, redealCost: redealCost,
                        blackjack: true, blackjackNodeId: spec.nodeId)
    }

    /// INSIDE OR OUTSIDE's plan (v7.25): three piles — the gap's ends and
    /// the empty middle — on the whole current deck.
    public static func insideOutsidePlan(campaign: CampaignState, spec: InsideOutsideSpec,
                                         reshuffleIndex: Int, redealCost: Double = redealBaseCost,
                                         resumeSeed: UInt32? = nil) -> DealPlan {
        let deck = campaign.getRunDeck()
        let layout = InsideOutside.layout()
        let seed = resumeSeed ?? {
            let rng = runRng(seed: campaign.runSeed,
                             [.s("insideoutside"), .n(spec.nodeId), .n(reshuffleIndex)])
            return UInt32(rng.next() * 4294967296.0)
        }()
        return DealPlan(deckForDeal: deck, piles: layout.piles, seed: seed,
                        nodeId: spec.nodeId, isBoss: false, stage: 0, rating: 0,
                        flatReward: 0, isAmbush: false, ambushBounty: 0, ambushNodeId: nil,
                        subsetIds: nil, fullDeckCount: deck.count,
                        reshuffleIndex: reshuffleIndex, redealCost: redealCost,
                        insideOutside: true, insideOutsideNodeId: spec.nodeId)
    }

    public static func callTheSuitPlan(campaign: CampaignState, spec: CallTheSuitSpec,
                                       reshuffleIndex: Int, redealCost: Double = redealBaseCost,
                                       resumeSeed: UInt32? = nil) -> DealPlan {
        let deck = campaign.getRunDeck()
        let layout = CallTheSuit.layout()
        let seed = resumeSeed ?? {
            let rng = runRng(seed: campaign.runSeed,
                             [.s("callthesuit"), .n(spec.nodeId), .n(reshuffleIndex)])
            return UInt32(rng.next() * 4294967296.0)
        }()
        return DealPlan(deckForDeal: deck, piles: layout.piles, seed: seed,
                        nodeId: spec.nodeId, isBoss: false, stage: 0, rating: 0,
                        flatReward: 0, isAmbush: false, ambushBounty: 0, ambushNodeId: nil,
                        subsetIds: nil, fullDeckCount: deck.count,
                        reshuffleIndex: reshuffleIndex, redealCost: redealCost,
                        callTheSuit: true, callTheSuitNodeId: spec.nodeId)
    }

    /// THE STANDOFF's plan (v7.19): the player's WHOLE current deck on the
    /// duel's pile count, no subset, no flat reward — its seed rides its own
    /// keyed substream so the ordinary deal streams never shift. A reshuffle
    /// re-mints with the stepped index like any deal.
    public static func standoffPlan(campaign: CampaignState, spec: StandoffSpec,
                                    reshuffleIndex: Int, redealCost: Double = redealBaseCost,
                                    resumeSeed: UInt32? = nil) -> DealPlan {
        let deck = campaign.getRunDeck()
        let layout = Standoff.layout()
        let seed = resumeSeed ?? {
            let rng = runRng(seed: campaign.runSeed,
                             [.s("standoff"), .n(spec.nodeId), .n(reshuffleIndex)])
            return UInt32(rng.next() * 4294967296.0)
        }()
        return DealPlan(deckForDeal: deck, piles: layout.piles, seed: seed,
                        nodeId: spec.nodeId, isBoss: false, stage: 0, rating: 0,
                        flatReward: 0, isAmbush: false, ambushBounty: 0, ambushNodeId: nil,
                        subsetIds: nil, fullDeckCount: deck.count,
                        reshuffleIndex: reshuffleIndex, redealCost: redealCost,
                        redOrBlack: false, redOrBlackNodeId: nil,
                        standoff: true, standoffNodeId: spec.nodeId)
    }

    /// RED OR BLACK's plan (v7.18): the player's WHOLE current deck on the
    /// game's pile count, no subset, no flat reward, no stage/rating — its
    /// seed rides its own keyed substream so the ordinary deal streams never
    /// shift. A reshuffle re-mints with the stepped index like any deal.
    public static func redOrBlackPlan(campaign: CampaignState, spec: RedOrBlackSpec,
                                      reshuffleIndex: Int, redealCost: Double = redealBaseCost,
                                      resumeSeed: UInt32? = nil) -> DealPlan {
        let deck = campaign.getRunDeck()
        let layout = RedOrBlack.layout()
        let seed = resumeSeed ?? {
            let rng = runRng(seed: campaign.runSeed,
                             [.s("redorblack"), .n(spec.nodeId), .n(reshuffleIndex)])
            return UInt32(rng.next() * 4294967296.0)
        }()
        return DealPlan(deckForDeal: deck, piles: layout.piles, seed: seed,
                        nodeId: spec.nodeId, isBoss: false, stage: 0, rating: 0,
                        flatReward: 0, isAmbush: false, ambushBounty: 0, ambushNodeId: nil,
                        subsetIds: nil, fullDeckCount: deck.count,
                        reshuffleIndex: reshuffleIndex, redealCost: redealCost,
                        redOrBlack: true, redOrBlackNodeId: spec.nodeId)
    }

    /// Build the plan for entering the CURRENT node's deal (or an ambush).
    /// `resumeSeed`/`resumeSubset` replay a persisted deal exactly.
    public static func plan(campaign: CampaignState, runMap: RunMap,
                            reshuffleIndex: Int, redealCost: Double = redealBaseCost,
                            ambush: AmbushSpec? = nil,
                            redOrBlack: RedOrBlackSpec? = nil,
                            standoff: StandoffSpec? = nil,
                            callTheSuit: CallTheSuitSpec? = nil,
                            blackjack: BlackjackSpec? = nil,
                            insideOutside: InsideOutsideSpec? = nil,
                            resumeSeed: UInt32? = nil, resumeSubsetIds: [Int]? = nil,
                            resumePiles: Int? = nil) -> DealPlan {
        if let spec = blackjack {
            return blackjackPlan(campaign: campaign, spec: spec, reshuffleIndex: reshuffleIndex,
                                 redealCost: redealCost, resumeSeed: resumeSeed)
        }
        if let spec = insideOutside {
            return insideOutsidePlan(campaign: campaign, spec: spec, reshuffleIndex: reshuffleIndex,
                                     redealCost: redealCost, resumeSeed: resumeSeed)
        }
        if let spec = redOrBlack {
            return redOrBlackPlan(campaign: campaign, spec: spec, reshuffleIndex: reshuffleIndex,
                                  redealCost: redealCost, resumeSeed: resumeSeed)
        }
        if let spec = standoff {
            return standoffPlan(campaign: campaign, spec: spec, reshuffleIndex: reshuffleIndex,
                                redealCost: redealCost, resumeSeed: resumeSeed)
        }
        if let spec = callTheSuit {
            return callTheSuitPlan(campaign: campaign, spec: spec, reshuffleIndex: reshuffleIndex,
                                   redealCost: redealCost, resumeSeed: resumeSeed)
        }
        let node = campaign.currentNode()
        let isBoss = node?.type == "boss"
        let nodePiles = node?.piles ?? 9
        let fullDeck = campaign.getRunDeck()
        let ss = runMap.subset
        // v7.26 BLUBBERY: a regular deal on the suit-dealing deck plays the
        // node's rolled suits (widened only at the sparse edge — the SAME
        // read the map indicator makes). Never a boss, never an ambush.
        let suitDeal: CampaignState.SuitDeal? = (!isBoss && ambush == nil) ? node.flatMap { campaign.suitSubsetDeal(for: $0) } : nil
        let wantSubset = suitDeal != nil || (!isBoss && (ambush != nil || fullDeck.count > ss.threshold))

        // SEED1 — the deal's keyed substream: everything (subset rolls + the
        // engine seed) draws from this ONE stream.
        let freshMint = resumeSeed == nil
        let dealNodeId = ambush?.nodeId ?? node?.id ?? 0
        let dealRng: RNG? = freshMint
            ? runRng(seed: campaign.runSeed,
                     [.s(ambush != nil ? "ambush" : "deal"), .n(dealNodeId), .n(reshuffleIndex)])
            : nil

        var deckForDeal: [CardSpec] = []
        var piles = nodePiles
        var resolved = false

        if wantSubset, let ids = resumeSubsetIds, let p = resumePiles {
            // RESUME: the exact saved subset IN ITS SAVED ORDER.
            let byId = Dictionary(uniqueKeysWithValues: fullDeck.map { ($0.id, $0) })
            let rebuilt = ids.compactMap { byId[$0] }
            if !rebuilt.isEmpty {
                deckForDeal = rebuilt
                piles = p
                resolved = true
            }
        }
        if wantSubset, !resolved, let a = ambush {
            piles = a.piles
            let n = min(fullDeck.count, a.cards + piles)
            deckForDeal = pickRandomSubset(fullDeck, n, dealRng)
            resolved = true
        }
        if wantSubset, !resolved, let sd = suitDeal {
            // SUIT SUBSET (v7.26): every card of the suits in play (Jokers
            // always in), no rng — the deal's shuffle is the engine seed's.
            // The pile count is GameCore's (CampaignState.suitSubsetDeal):
            // solved off the ASSUMED deck, never the actual in-play count.
            deckForDeal = sd.cards
            piles = sd.piles
            resolved = true
        }
        if wantSubset, !resolved {
            let targetD = node?.targetD
                ?? (nodePiles > 0 ? Double(fullDeck.count - nodePiles) / Double(nodePiles) : 3)
            let s = ss.min + Int((dealRng?.next() ?? 0.5) * Double(ss.max - ss.min + 1))
            piles = runMap.solveSubsetPiles(surviveCount: s, targetD: targetD)
            let n = min(fullDeck.count, s + piles)
            deckForDeal = pickRandomSubset(fullDeck, n, dealRng)
            resolved = true
        }
        if !wantSubset {
            piles = nodePiles
            deckForDeal = fullDeck
        }

        let stage = ambush != nil ? 0 : ((node?.phase ?? -1) + 1)
        let rating = isBoss ? 3
            : ((node?.targetD ?? 0) > 0
               ? runMap.difficultyScore(targetD: node!.targetD!, phaseIndex: node!.phase, isBoss: false)
               : 0)
        let economy = Economy()
        let flat = ambush != nil ? 0 : economy.dealFlat(stage: stage, rating: rating, isBoss: isBoss)

        // The engine seed: ONE draw from the deal stream, after the subset rolls.
        let seed = resumeSeed ?? UInt32((dealRng?.next() ?? 0.5) * 4294967296.0)

        return DealPlan(deckForDeal: deckForDeal,
                        piles: piles,
                        seed: seed,
                        nodeId: dealNodeId,
                        isBoss: isBoss,
                        stage: stage,
                        rating: rating,
                        flatReward: flat,
                        isAmbush: ambush != nil,
                        ambushBounty: ambush?.bounty ?? 0,
                        ambushNodeId: ambush?.nodeId,
                        subsetIds: wantSubset ? deckForDeal.map(\.id) : nil,
                        fullDeckCount: fullDeck.count,
                        reshuffleIndex: reshuffleIndex,
                        redealCost: redealCost,
                        inPlaySuits: suitDeal?.suits)
    }

    /// A Zen deal's plan: a fresh suit-limited deck, config piles, no items.
    public static func zenPlan(diff: ZenConfig, seed: UInt32? = nil) -> DealPlan {
        let deck = DeckManager.buildZenDeck(suitCount: diff.suitCount)
        return DealPlan(deckForDeal: deck,
                        piles: diff.piles,
                        seed: seed ?? RNG.generateSeed(),
                        nodeId: 0, isBoss: false, stage: 0, rating: 0,
                        flatReward: 0, isAmbush: false, ambushBounty: 0, ambushNodeId: nil,
                        subsetIds: nil, fullDeckCount: deck.count,
                        reshuffleIndex: 0, redealCost: redealBaseCost)
    }

    /// The web's `pickRandomSubset` — n draws without replacement.
    public static func pickRandomSubset(_ deck: [CardSpec], _ n: Int, _ rng: RNG?) -> [CardSpec] {
        var pool = deck
        var out: [CardSpec] = []
        let take = min(n, pool.count)
        for _ in 0..<take {
            let i = rng?.index(pool.count) ?? Int.random(in: 0..<pool.count)
            out.append(pool.remove(at: i))
        }
        return out
    }
}
