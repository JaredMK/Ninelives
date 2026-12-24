import UIKit
import SpriteKit
import GameCore

/// Hosts the deal scene and owns every gesture.
///
/// The thresholds are ported EXACTLY from the web's swipe input so the feel
/// carries over: an 8pt tap slop, a 26pt dead-zone before a guess arms, commit
/// on release, cancel inside the dead-zone, and a 350ms hold for card help.
/// Native recognizers replace the pointer-event bookkeeping the webview needed.
public final class DealViewController: UIViewController {

    /// travel to arm a guess (past the dead-zone) — web: DRAG_THRESH
    private static let dragThreshold: CGFloat = 26
    /// movement under this is a tap (selects) — web: TAP_SLOP
    private static let tapSlop: CGFloat = 8
    /// pile hold → card peek — web: INFO_HOLD_MS
    private static let holdSeconds: TimeInterval = 0.35

    private var skView: SKView!
    private var scene: DealScene!
    public private(set) var controller: DealController!
    private let mode: DealController.Mode
    private let sharedCampaign: CampaignState?
    private let runMap: RunMap?

    private var dragPile: Int?
    private var dragArmed: Guess?
    private var dragMoved = false
    /// The histogram drag-scrub (odds readout) is active.
    private var scrubbing = false
    /// The deck panel node — it owns the histogram and the TAP-PINNED odds
    /// readout (batch 17). DealScene keeps its panel private, so the
    /// tap-inspect routing finds the node among the scene's children instead
    /// of widening the scene's API.
    private var deckPanelNode: DeckPanel? {
        scene?.children.first { $0 is DeckPanel } as? DeckPanel
    }
    private var pressedButton: PixelButton?
    private var holdShown = false
    /// The shared bottom prompt bar (offers, base confirms) over the SKView.
    private let promptBar = PromptBar()
    /// `-guessReceipt 1` (InputTapUITests, v6.93): SpriteKit input is invisible
    /// to the XCUITest accessibility tree, so a real call-button tap can only
    /// be PROVEN by its engine effect — this label counts the engine logbook's
    /// "Guess …" entries (drained into DebugEventLog after every action). It
    /// exists only with the arg; play is untouched.
    private lazy var guessReceiptLabel: UILabel = {
        let l = UILabel()
        l.accessibilityIdentifier = "guessReceipt"
        l.font = CRT.Font.of(12)
        l.textColor = CRT.cardFace
        l.textAlignment = .right
        l.isUserInteractionEnabled = false
        return l
    }()
    /// `-helpReceipt 1` (SameShieldUITests, v6.96): the SpriteKit help panel
    /// and the HUD chips are invisible to the XCUITest accessibility tree, so
    /// this label mirrors them — "help:<title>|<body>" while a panel is up,
    /// "help:none chips=<ids>" once it hides. It exists only with the arg;
    /// play is untouched.
    private lazy var helpReceiptLabel: UILabel = {
        let l = UILabel()
        l.accessibilityIdentifier = "helpReceipt"
        l.font = CRT.Font.of(12)
        l.textColor = CRT.cardFace
        l.isUserInteractionEnabled = false
        return l
    }()
    /// Piles armed as tap TARGETS (revive / Phoenix), with the answer callback.
    private var targetPick: (targets: [Int], kind: TargetKind, answer: (Int?) -> Void)?

    /// Set by the launcher so a finished deal can pop back with its result.
    public var onExit: ((Bool, Int, Int) -> Void)?
    /// Campaign/Zen: the rich outcome, delivered after the end presentation.
    public var onOutcome: ((DealOutcome) -> Void)?
    public var onZenGuess: ((Bool) -> Void)?
    /// FIRST-RUN TUTORIAL: set before presenting to script the Zen opening.
    public var tutorialGuided = false
    /// …and the tour's event feed (pile taps, the ▲ press, swipe-guesses).
    public var onTutorialEvent: ((TutorialView.Event) -> Void)?

    /// LIVE anchor rects for the tour's ring — the REAL pile 1 and ▲ button,
    /// in this view's coordinates (the SKView fills it).
    public func tutorialAnchorRect(_ key: String) -> CGRect? {
        switch key {
        case "dealPileFirst": return scene?.pileRectInView(0)
        case "dealRailUp": return scene?.railUpRectInView()
        case "pileCount":
            // The count badge rides the pile's bottom-left corner.
            guard let p = scene?.pileRectInView(0) else { return nil }
            return CGRect(x: p.minX - 8, y: p.maxY - 30, width: 46, height: 42)
        default: return nil
        }
    }
    /// The corner menu button (campaign/zen only).
    public var onMenu: (() -> Void)?
    /// MID-DEAL PERSISTENCE: the snapshot to resume from (set by the flow
    /// before presentation) and the per-action snapshot sink (the flow's
    /// background writer). Campaign mode only — Zen never persists.
    public var resumeMidDeal: [String: JSONValue]?
    public var onMidDealSnapshot: (([String: JSONValue]) -> Void)?

    public init(setup: DealController.Setup) {
        self.mode = .debug(setup)
        self.sharedCampaign = nil
        self.runMap = nil
        super.init(nibName: nil, bundle: nil)
    }

    public init(mode: DealController.Mode, campaign: CampaignState, runMap: RunMap?) {
        self.mode = mode
        self.sharedCampaign = campaign
        self.runMap = runMap
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not supported") }

    public override func loadView() {
        skView = SKView(frame: .zero)
        skView.isMultipleTouchEnabled = false
        // The pixel grid must never be resampled.
        skView.preferredFramesPerSecond = 60
        skView.ignoresSiblingOrder = true
        view = skView
    }

    public override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = CRT.feltDeep

        let pan = UIPanGestureRecognizer(target: self, action: #selector(onPan))
        pan.maximumNumberOfTouches = 1
        let tap = UITapGestureRecognizer(target: self, action: #selector(onTap))
        let hold = UILongPressGestureRecognizer(target: self, action: #selector(onHold))
        hold.minimumPressDuration = Self.holdSeconds
        // A thumb resting on a card rolls well past UIKit's 10pt default before
        // 0.35s is up, which failed the recognizer outright — and the pan then
        // armed a swipe, so a sloppy hold could PLAY A MOVE instead of showing
        // help. 24pt still leaves the swipe-guess its 26pt dead-zone.
        hold.allowableMovement = 24
        // A pan must be able to start even after the hold recognizer engages,
        // and a tap must not wait on the pan.
        pan.delegate = self
        hold.delegate = self
        tap.delegate = self
        [pan, tap, hold].forEach { view.addGestureRecognizer($0) }
    }

    public override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        guard view.bounds.width > 0, view.bounds.height > 0 else { return }
        // The scene is created HERE, not in viewDidLoad: at viewDidLoad the
        // view has no bounds yet, and a scene laid out at zero size would hand
        // the deal-out animation stale target positions that then stomp the
        // real layout when they land.
        if scene == nil {
            scene = DealScene(size: view.bounds.size)
            scene.speed = CGFloat(Pace.speed)   // v7.35: Settings · DEAL SPEED
            scene.safeInsets = view.safeAreaInsets
            switch mode {
            case .debug(let setup):
                controller = DealController(setup: setup, scene: scene)
                controller.onFinish = { [weak self] win, coins, score in
                    guard let self else { return }
                    // Let the banner play, then hand back to the launcher.
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2.6) {
                        self.onExit?(win, coins, score)
                    }
                }
            case .campaign, .zen:
                controller = DealController(mode: mode, campaign: sharedCampaign!,
                                            runMap: runMap, scene: scene,
                                            reduceMotion: UserDefaults.standard.bool(forKey: "autoPlay"))
                controller.onOutcome = { [weak self] outcome in
                    guard let self else { return }
                    // Let the end presentation read, then hand the fold up.
                    DispatchQueue.main.asyncAfter(deadline: .now() + Pace.t(outcome.won ? 1.4 : 1.2)) {
                        self.onOutcome?(outcome)
                    }
                }
                controller.onZenGuess = { [weak self] correct in self?.onZenGuess?(correct) }
                // FIRST-RUN TUTORIAL: the guided deal's scripted opening.
                if tutorialGuided {
                    controller.preDealArrange = { $0.arrangeTutorialOpening() }
                }
                // "run" checkpoints are a CLIMB durability mechanism — a Zen
                // deal must never write the campaign save (a Zen session would
                // otherwise mint a bogus save and the menu would offer
                // CONTINUE with no climb in progress).
                if case .campaign = mode {
                    controller.onCheckpoint = { [weak self] _ in
                        guard let self, let c = self.sharedCampaign else { return }
                        PersistenceHolder.shared?.checkpoint(c)
                    }
                    // MID-DEAL PERSISTENCE (anti-savescum): every action's
                    // exact-state snapshot rides up to the flow's background
                    // writer; a resume's blob rides down into the boot.
                    controller.resumeMidDeal = resumeMidDeal
                    resumeMidDeal = nil
                    controller.onActionSnapshot = { [weak self] blob in
                        self?.onMidDealSnapshot?(blob)
                    }
                    // THE STANDOFF: a resume that lands on his turn walks
                    // his beat exactly as a fresh call of the player's does.
                    controller.onKowboyTurnResumed = { [weak self] in
                        self?.scheduleKowboyTurn()
                    }
                }
                scene.showsMenuButton = true
                scene.onMenuTapped = { [weak self] in self?.onMenu?() }
                wireOffers()
            }
            // `-demoPrompt …` (EventCaptureUITests, v6.55): the DEBUG deal gets
            // the offer closures too, so its staged consent prompts are the
            // real PromptBar path. Without the arg nothing changes — the
            // parity/autoplay debug deals keep the engine's auto defaults.
            if UserDefaults.standard.string(forKey: "demoPrompt") != nil,
               case .debug = mode, controller.onRippleOffer == nil {
                wireOffers()
            }
            view.addSubview(promptBar)
            promptBar.frame = view.bounds
            promptBar.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            if UserDefaults.standard.bool(forKey: "guessReceipt") {
                guessReceiptLabel.text = "guesses:0"
                guessReceiptLabel.frame = CGRect(x: view.bounds.width - 128,
                                                 y: view.safeAreaInsets.top + 2,
                                                 width: 120, height: 20)
                view.addSubview(guessReceiptLabel)
            }
            if UserDefaults.standard.bool(forKey: "helpReceipt") {
                helpReceiptLabel.text = "help:none"
                helpReceiptLabel.frame = CGRect(x: 8, y: view.safeAreaInsets.top + 2,
                                                width: view.bounds.width - 150, height: 20)
                view.addSubview(helpReceiptLabel)
            }
            scene.showsFrameHUD = UserDefaults.standard.bool(forKey: "fps")
            skView.presentScene(scene)
            if UserDefaults.standard.bool(forKey: "autoPlay") { startAutoPlay() }
            // The campaign autopilot plays every deal with card-counted odds
            // (the web autopilot's strategy: best survival move over all piles).
            if UserDefaults.standard.integer(forKey: "autoCampaign") > 0,
               sharedCampaign != nil {
                startOddsPlayer()
            }
            // The slow variant keeps ANIMATIONS ON — the screenshot pass for
            // the travel/pulse/death motion (real autoPlay renders instantly).
            if UserDefaults.standard.bool(forKey: "autoPlaySlow") { startAutoPlay(interval: 1.1) }
            // `-demoCurseFX 1`: fire every curse feedback idiom with sample
            // data on the live board (evidence stills — simctl can't set up
            // each curse's real trigger cheaply).
            if UserDefaults.standard.bool(forKey: "demoCurseFX") {
                // AFTER the reveal + cascade settle — their completion
                // refreshes controls, which would wipe the demo state.
                DispatchQueue.main.asyncAfter(deadline: .now() + 4.2) { [weak self] in
                    guard let self else { return }
                    self.scene.curseIndicator(at: 0, label: "MALFUNCTION")
                    self.scene.showNotice(DealNotice(title: "MALFUNCTION",
                                                     lines: ["K♠ malfunctioned. The correct guess killed the pile."]))
                    self.scene.floatCueAtPillar("BLOCKED", col: 1, color: CRT.suitRed)
                    self.scene.curseIndicator(at: 2, label: "PEELED")
                    self.scene.setMagnetTargets([3])
                    self.scene.setSelected(4)
                    self.scene.syncControls(canGuess: true, showReshuffle: false,
                                            reshuffleEnabled: false, blocked: [.same])
                }
            }
            // `-demoOverlay fan|pilefan|pilefaninfo|help|swipe` opens an
            // overlay for a screenshot pass, since simctl cannot deliver a
            // real touch.
            if let demo = UserDefaults.standard.string(forKey: "demoOverlay") {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { [weak self] in
                    guard let self else { return }
                    if demo == "fan" {
                        if !self.scene.isFanHintOn { self.scene.toggleFanHint() }
                    } else if demo == "pilefan" || demo == "pilefaninfo" {
                        if !self.scene.isFanHintOn { self.scene.toggleFanHint() }
                        self.showPileFanOverlay(0)
                        if demo == "pilefaninfo" { self.pileFan?.demoShowInfo() }
                    } else if demo == "help", let (t, b) = self.controller.helpText(forPile: 0) {
                        self.scene.showHelp(title: t, body: b)
                    } else if demo == "swipe" {
                        self.scene.setSelected(0)
                        self.scene.showSwipeDirection(.same)
                    }
                }
            }
            // `-demoPrompt ripple|rippleFan|secondWind|shuffler|revive`
            // (EventCaptureUITests, v6.55; revive added v6.56): stage a REAL
            // parked consent/targeting state after the cascade settles (the
            // DealController debug hooks build the engine's genuine pending
            // structs; the rippleFan variant then opens the pile fan on the
            // first offered pile, as a FAN tap would). Needs the deal's own
            // args too: `-dealPillar secondWind`, `-dealSamePower linkShuffle`,
            // `-dealPillar revive`.
            if let demo = UserDefaults.standard.string(forKey: "demoPrompt") {
                DispatchQueue.main.asyncAfter(deadline: .now() + 4.2) { [weak self] in
                    guard let self, let c = self.controller else { return }
                    switch demo {
                    case "ripple", "rippleFan":
                        let piles = c.debugSurfaceRipple()
                        if demo == "rippleFan", let first = piles.first {
                            if !self.scene.isFanHintOn { self.scene.toggleFanHint() }
                            self.showPileFanOverlay(first)
                        }
                    case "secondWind":
                        c.debugSurfaceSecondWind()
                    case "shuffler":
                        c.debugSurfacePowerShuffle()
                    case "revive":   // v6.56: needs `-dealPillar revive`
                        c.debugSurfaceRevive()
                    default: break
                    }
                }
            }
            // `-demoRollFX hit|miss` / `-demoSuitCounts 1` / `-demoSuitRefresh 1`
            // (DealFeedbackUITests, v6.57): evidence stills for the roll
            // indicators, the histogram's widest suit tallies and the
            // sticker-apply count refresh — staged AFTER the cascade settles,
            // the `-demoPrompt` precedent. `-demoBaseFire 1` taps the column-0
            // Base plaque (a REAL fire through basePlaqueTapped) for the
            // resource-grant pop evidence.
            let d = UserDefaults.standard
            if d.string(forKey: "demoRollFX") != nil || d.bool(forKey: "demoSuitCounts")
                || d.bool(forKey: "demoSuitRefresh") || d.bool(forKey: "demoBaseFire") {
                DispatchQueue.main.asyncAfter(deadline: .now() + 4.2) { [weak self] in
                    guard let self, let c = self.controller else { return }
                    if let which = d.string(forKey: "demoRollFX") {
                        c.debugStageRollIndicator(hit: which != "miss")
                    }
                    if d.bool(forKey: "demoSuitCounts") { c.debugStressSuitCounts() }
                    if d.bool(forKey: "demoSuitRefresh") { c.debugApplySuitStickerToDeckCard() }
                    if d.bool(forKey: "demoBaseFire") { c.basePlaqueTapped(col: 0) }
                }
            }
        } else {
            scene.size = view.bounds.size
            scene.safeInsets = view.safeAreaInsets
        }
    }

    public override var prefersStatusBarHidden: Bool { true }
    public override var preferredScreenEdgesDeferringSystemGestures: UIRectEdge { .all }

    // MARK: - Keep-awake (web: KeepAwake while a deal runs)

    public override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        UIApplication.shared.isIdleTimerDisabled = true
        // Returning from a full-screen cover (the deck inspection) revalidates
        // the deck band: a suit sticker applied while the deal was covered
        // repaints the histogram counts NOW, not on the next guess (v6.57).
        controller?.noteDeckCompositionChanged()
        // THE STANDOFF (v7.19): his turn's pacer was stood down while the
        // deal was covered (viewWillDisappear) — re-arm it if the duel is
        // still waiting on him.
        if let c = controller, c.isStandoff, c.kowboyTurn, !c.isOver { scheduleKowboyTurn() }
    }

    public override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        UIApplication.shared.isIdleTimerDisabled = false
        // THE STANDOFF (v7.19): his beat never runs under a cover (the pause
        // menu, the deck inspect) — the re-arm lives in viewWillAppear.
        kowboyTimer?.invalidate()
        kowboyTimer = nil
    }

    // MARK: - In-deal offers (PROMPT1: everything rides the shared bottom bar)

    private func wireOffers() {
        controller.onTributeOffer = { [weak self] offer, answer in
            guard let self else { answer(false); return }
            self.scene.setActionTargets([offer.index])
            self.promptBar.show(
                "\(offer.label): bury \(offer.count) card\(offer.count == 1 ? "" : "s") under the highlighted pile?",
                help: "Costs ◉\(Int(offer.cost)). Decline and nothing happens.",
                actions: [
                    .init("Decline", role: .plain) { [weak self] in
                        self?.promptBar.hide(); self?.clearTargets(); answer(false)
                    },
                    .init("Pay ◉\(Int(offer.cost))", role: .gold) { [weak self] in
                        self?.promptBar.hide(); self?.clearTargets(); answer(true)
                    },
                ]) { [weak self] in self?.clearTargets(); answer(false) }
        }
        controller.onActionOffer = { [weak self] action, answer in
            guard let self else { answer(false); return }
            // The board says WHICH pile — a pile number was never something the
            // player could point at. Donate names two, so those wear FROM / TO.
            let text: String
            if action.kind == "donate", let t = action.target {
                self.scene.setDonateTargets(from: action.index, to: t)
                text = "Donate the FROM pile's bottom card to the TO pile?"
            } else if action.kind == "suitRipple" {
                // Ripple (v6.85): every alive pile whose top matches the
                // carrier's suit — highlight them all.
                self.scene.setActionTargets(self.controller.rippleTargets(for: action.index))
                text = "Ripple: shuffle every highlighted pile?"
            } else if action.kind == "pillarShuffle" {
                // Shuffler (v6.91): the card landed first — now the offer,
                // with the piles it would shuffle highlighted.
                self.scene.setActionTargets(
                    self.controller.shufflerTargets(landing: action.index, col: action.target ?? 0))
                text = "Shuffler: shuffle the highlighted piles?"
            } else {
                self.scene.setActionTargets([action.index])
                text = "Shuffle the highlighted pile's cards?"
            }
            // NO outside-tap dismiss for the sticker offers (v6.25: a stray
            // board tap used to silently decline them). The SHUFFLER pillar
            // (v6.91) is the deliberate exception — its spec says tapping
            // away IS a decline.
            let tapAway: (() -> Void)? = action.kind == "pillarShuffle"
                ? { [weak self] in self?.clearTargets(); answer(false) }
                : nil
            self.promptBar.show(text, help: "Optional. Decline keeps things as they are.", actions: [
                .init("Decline", role: .plain) { [weak self] in
                    self?.promptBar.hide(); self?.clearTargets(); answer(false)
                },
                .init(action.kind == "donate" ? "Donate" : action.kind == "suitRipple" ? "Ripple" : "Shuffle", role: .cta) { [weak self] in
                    self?.promptBar.hide(); self?.clearTargets(); answer(true)
                },
            ], dismiss: tapAway)
        }
        controller.onReviveOffer = { [weak self] dead, fire in
            guard let self else { fire(nil); return }
            self.armTargetPick(dead, prompt: "Revive: tap a dead pile to bring it back.", fire: fire)
        }
        controller.onPurgeOffer = { [weak self] alive, fire in
            // PAUPER'S DIAMOND (v6.98): the flat-broke purge — a board-wide
            // pile pick; Skip declines for free (the armTargetPick idiom).
            guard let self else { fire(nil); return }
            self.armTargetPick(alive, prompt: "Pauper's Diamond: tap a pile to purge its top card — or Skip.", fire: fire)
        }
        controller.onBaseTarget = { [weak self] piles, prompt, fire in
            guard let self else { fire(nil); return }
            self.armTargetPick(piles, prompt: prompt, fire: fire)
        }
        controller.onBaseNotice = { [weak self] title, help in
            guard let self else { return }
            self.promptBar.show(title, help: help, actions: [
                .init("OK", role: .plain) { [weak self] in
                    self?.promptBar.hide(); self?.controller.promptDismissed()
                },
            ]) { [weak self] in self?.controller.promptDismissed() }
        }
        controller.onBasePrompt = { [weak self] label, desc, fire in
            guard let self else { return }
            self.promptBar.show("Activate \(label)?", help: desc, actions: [
                .init("Not yet", role: .plain) { [weak self] in
                    self?.promptBar.hide(); self?.controller.promptDismissed()
                },
                .init("Fire", role: .cta) { [weak self] in
                    self?.promptBar.hide(); fire()
                },
            ]) { [weak self] in self?.controller.promptDismissed() }
        }
        // Diamond Ripple: the sticker asks before shuffling every ♦-top pile.
        // MODAL + passthrough (v6.55): the rings DealController lit stay
        // tappable — FAN inspects what's underneath BEFORE deciding — and a
        // FAN or scrim tap no longer declines; only Keep/Shuffle settle it.
        controller.onRippleOffer = { [weak self] piles, answer in
            guard let self else { answer(true); return }
            self.promptBar.show(
                "Diamond Ripple: shuffle the \(piles.count) highlighted diamond-top pile\(piles.count == 1 ? "" : "s")?",
                help: "Optional. FAN peeks what's underneath first; Keep leaves those piles exactly as they are.",
                actions: [
                    .init("Keep", role: .plain) { [weak self] in
                        self?.promptBar.hide(); answer(false)
                    },
                    .init("Shuffle", role: .cta) { [weak self] in
                        self?.promptBar.hide(); answer(true)
                    },
                ], passthrough: true)
        }
        // Second Wind (v6.55): the 25% save roll hit — the player calls it.
        // MODAL: a stray tap must never kill the pile.
        controller.onSecondWindOffer = { [weak self] _, count, answer in
            guard let self else { answer(true); return }
            self.promptBar.show(
                "Second Wind: save the highlighted pile?",
                help: "Save it and the top card stays; the \(count) card\(count == 1 ? "" : "s") beneath it (plus the killer) shuffle back into the deck, hidden. Let it die and the pile is gone.",
                actions: [
                    .init("Let it die", role: .plain) { [weak self] in
                        self?.promptBar.hide(); answer(false)
                    },
                    .init("Save · recycle \(count)", role: .cta) { [weak self] in
                        self?.promptBar.hide(); answer(true)
                    },
                ])
        }
        // Link Shuffler (v6.55): the board-wide shuffle asks before firing.
        controller.onPowerShuffleOffer = { [weak self] label, count, answer in
            guard let self else { answer(true); return }
            self.promptBar.show(
                "\(label): shuffle all \(count) alive pile\(count == 1 ? "" : "s")?",
                help: "Your correct Same triggered it. No keeps every pile's order as it is.",
                actions: [
                    .init("No", role: .plain) { [weak self] in
                        self?.promptBar.hide(); answer(false)
                    },
                    .init("Shuffle all", role: .cta) { [weak self] in
                        self?.promptBar.hide(); answer(true)
                    },
                ])
        }
    }

    /// What an armed target tap is picking: a pile on the board, or one of the
    /// player's Pillars (by column).
    enum TargetKind { case pile, pillar }

    private func armTargetPick(_ piles: [Int], prompt: String, kind: TargetKind = .pile,
                               fire: @escaping (Int?) -> Void) {
        targetPick = (piles, kind, fire)
        // Highlight whichever KIND is being asked for — piles for a pile pick,
        // Pillar plaques for a Pillar pick. Marking neither left Demolish
        // asking for a target with nothing on screen indicating one.
        scene.setActionTargets(kind == .pile ? piles : [])
        scene.setPillarTargets(kind == .pillar ? piles : [])
        // PASSTHROUGH + NO scrim-dismiss (v6.56): the pick's answer IS a board
        // tap, so the bar must not eat it. Without passthrough the full-screen
        // scrim claimed every touch (`point(inside:)` = the whole bounds), the
        // board tap recognizer's `touch.view === view` gate (the 5e8644f fix)
        // refused it, and the scrim's own tap handler then resolved the pick
        // as a silent SKIP — the revive-targeting bug, third recurrence of the
        // recognizer/overlay conflict. The pick now settles ONLY through Skip
        // or a target tap — the ripple consent's modal idiom (v6.55) and
        // v6.25's no-stray-tap rule, applied to targeting.
        promptBar.show(prompt, help: nil, actions: [
            .init("Skip", role: .plain) { [weak self] in
                self?.promptBar.hide()
                self?.finishTargetPick(nil)
            },
        ], passthrough: true)
    }

    private func finishTargetPick(_ target: Int?) {
        guard let tp = targetPick else { return }
        targetPick = nil
        promptBar.hide()
        clearTargets()
        tp.answer(target)
    }

    private func clearTargets() {
        scene.setPillarTargets([])
        scene.setActionTargets([])
        scene.setSelected(nil)
    }

    // MARK: - Auto-play (verification only)

    /// Plays a deal with the SAME deterministic script the Phase 1 engine traces
    /// use — pile `(step*7+3) % alive`, and a call read off the pile's visible
    /// top, with every 5th call a SAME. Used to exercise the whole loop
    /// (guess → resolve → death → deal end) without a human thumb.
    private var autoStep = 0
    private func startAutoPlay(interval: TimeInterval = 0.42) {
        Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] t in
            guard let self, let c = self.controller else { t.invalidate(); return }
            if c.isOver { t.invalidate(); return }
            let alive = c.alivePiles()
            guard !alive.isEmpty else { t.invalidate(); return }
            let pile = alive[(self.autoStep * 7 + 3) % alive.count]
            let v = c.topValue(pile) ?? 8
            let call: Guess = self.autoStep % 5 == 4 ? .same : (v <= 8 ? .higher : .lower)
            self.autoStep += 1
            self.scene.setSelected(pile)
            c.guess(call, pile: pile)
        }
    }

    /// The smart player used by `-autoCampaign`: AutoPilotBrain decides, this
    /// only paces the moves. (The `-autoPlay` script above stays deliberately
    /// dumb — ParityCaptureUITests depends on it losing deals.)
    private func startOddsPlayer() {
        Timer.scheduledTimer(withTimeInterval: 0.3, repeats: true) { [weak self] t in
            guard let self, let c = self.controller else { t.invalidate(); return }
            if c.isOver { t.invalidate(); return }
            // v7.25: the table games act through their own slabs.
            if c.isKowboyTable { _ = c.tableAutoAct(); return }
            // Idle (don't invalidate) through the cascade, prompts and offers —
            // a transient block is not the end of the deal.
            guard c.canAcceptGuess else { return }
            // RED OR BLACK (v7.18): the brain's rank odds mean nothing here —
            // the colour census picks the call.
            if let m = c.redOrBlackAutoMove() {
                self.scene.setSelected(m.pile)
                c.guess(m.call, pile: m.pile)
                return
            }
            // CALL THE SUIT (v7.19): the suit census picks the call instead.
            if let m = c.callTheSuitAutoMove() {
                self.scene.setSelected(m.pile)
                c.guess(m.call, pile: m.pile)
                return
            }
            // THE STANDOFF (v7.19): the player's stand-in plays the best
            // higher/lower move; the Kowboy's turn resolves without the bark
            // beat (no human is watching).
            if c.isStandoff {
                if c.kowboyTurn {
                    guard let m = c.standoffKowboyChoice() else { return }
                    c.kowboyResolve(pile: m.pile, call: m.call)
                    return
                }
                guard let m = c.standoffPlayerAutoMove() else { return }
                self.scene.setSelected(m.pile)
                c.guess(m.call, pile: m.pile)
                return
            }
            guard let pick = AutoPilotBrain.choose(c) else { return }
            self.scene.setSelected(pick.move.pile)
            c.guess(pick.move.call, pile: pick.move.pile)
        }
    }

    // MARK: - The Standoff: the Kowboy's turn (v7.19)

    /// His beat's pacer — one-shot, re-armed while a prompt or a lock has the
    /// board (the autopilot's idle-through-transients idiom, not a second
    /// ticker).
    private var kowboyTimer: Timer?

    /// Called right after every player guess: his turn follows a brief pause.
    private func scheduleKowboyTurn() {
        guard let c = controller, c.isStandoff, c.kowboyTurn, !c.isOver else { return }
        kowboyTimer?.invalidate()
        kowboyTimer = Timer.scheduledTimer(withTimeInterval: 0.85, repeats: false) { [weak self] t in
            t.invalidate()
            self?.kowboyAnnounce()
        }
    }

    /// The beat's first half: wait out any lock/prompt, then his pick is
    /// highlighted and his call barked over it ("Higher!" / "Lower!").
    private func kowboyAnnounce() {
        guard let c = controller, c.isStandoff, !c.isOver else { return }
        guard c.kowboyTurn else { return }
        guard c.kowboyCanAct, let move = c.standoffKowboyChoice() else {
            // A prompt or the anim queue still has the board — try again in a
            // beat (same idle-through-transients rule as the odds player).
            kowboyTimer = Timer.scheduledTimer(withTimeInterval: 0.3, repeats: false) { [weak self] t in
                t.invalidate()
                self?.kowboyAnnounce()
            }
            return
        }
        scene.setSelected(move.pile)
        // v7.22: the bark is bigger/bolder (the scene's kowboyBark) and the
        // beat holds longer before resolving — his call was too easy to miss.
        scene.kowboyBark(MysteryCast.kowboyCallBark(move.call), at: move.pile)
        // v7.35: his call sounds like a CALL (the arrival cue fired on every move).
        switch move.call {
        case .higher: Sound.shared.guessHigher()
        case .lower: Sound.shared.guessLower()
        default: Sound.shared.guessSame()
        }
        kowboyTimer = Timer.scheduledTimer(withTimeInterval: 1.2, repeats: false) { [weak self] t in
            t.invalidate()
            guard let self, let c = self.controller else { return }
            self.scene.setSelected(nil)
            c.kowboyResolve(pile: move.pile, call: move.call)
        }
    }

    // MARK: - Coordinate conversion

    /// UIKit points → scene space (scene anchor is top-left, y negative down).
    private func scenePoint(_ p: CGPoint) -> CGPoint {
        CGPoint(x: p.x, y: -p.y)
    }

    // MARK: - Tap

    @objc private func onTap(_ g: UITapGestureRecognizer) {
        let p = scenePoint(g.location(in: view))
        defer { updateHelpReceipt() }

        // A showing NOTICE (feed burst, MALFUNCTION, a power's popup) ends on
        // any tap (v7.12) — and the tap still does its job below: an
        // informational layer never eats a touch aimed at a live control.
        if scene.isNoticeVisible { scene.dismissNotice() }

        // KEYWORDS (v7.16): a tap on a keyword inside the help body opens its
        // definition card over the board; the help stays up under it.
        if scene.isHelpVisible, let hit = scene.helpKeyword(at: p) {
            KeywordPopup.show(hit.id, from: view, rect: hit.viewRect)
            return
        }

        // A visible help panel collapses on the next tap — EXCEPT a tap on
        // a live control: a pile re-targets the info (v6.88), and a call
        // button or charged Base plaque FIRES on the first tap instead of
        // being spent dismissing the info (v6.93 — the "cancelsTouchesInView
        // lesson": an informational layer never eats a touch aimed at a
        // live control). Only empty felt consumes the collapse tap.
        if scene.isHelpVisible, scene.pileIndex(at: p) == nil,
           scene.button(at: p) == nil, scene.baseCol(at: p) == nil {
            scene.hideHelp(); return
        }

        // Target-pick mode (Sticker Harvest / revive): a tap on an armed pile
        // fires; a tap ANYWHERE ELSE answers exactly like Skip (v6.57 batch) —
        // the pick must never sit half-armed after a stray tap, and Skip's
        // path spends nothing (the charge is only spent on a real target).
        if let tp = targetPick {
            switch tp.kind {
            case .pile:
                if let pile = scene.pileIndex(at: p), tp.targets.contains(pile) {
                    finishTargetPick(pile); return
                }
            case .pillar:
                if let col = scene.pillarCol(at: p), tp.targets.contains(col) {
                    finishTargetPick(col); return
                }
            }
            finishTargetPick(nil)
            return
        }

        // HISTOGRAM TAP-INSPECT (batch 17): a discrete TAP on a rank bar pins
        // the drag-scrub's odds chip (rank · ↑higher · =same · ↓lower) and it
        // STAYS after the finger lifts. A tap on a different bar moves it;
        // the next tap anywhere ELSE collapses it and is consumed — the same
        // idiom as the tap-for-help gate above. The hold-and-drag scrub is
        // untouched: a real drag never reaches this recognizer, and the pan
        // handler's showScrub/hideScrub unpin on their own.
        if let r = scene.histogramRank(at: p) {
            Sound.shared.inspectPin()
            deckPanelNode?.showInspect(value: r.value, label: r.label)
            onTutorialEvent?(.readout(true))   // v7.12: the tour's histogram bubble ducks
            return
        }
        if let panel = deckPanelNode, panel.isInspectPinned {
            Sound.shared.inspectClear()
            panel.collapseInspect()
            onTutorialEvent?(.readout(false))
            return
        }

        if let b = scene.button(at: p) {
            scene.hideHelp()  // a fired call clears the info with it (v6.93)
            fire(button: b)
            return
        }
        // A charged Base plaque fires on tap.
        if let col = scene.baseCol(at: p) {
            scene.hideHelp()  // same: the fire tap is never spent on dismiss
            Sound.shared.plaqueFire()
            controller.basePlaqueTapped(col: col)
            return
        }
        // TAP-FOR-HELP (v6.52): a Pillar plaque, the Same-Shield/Same-Power
        // chips (v6.96: the shield joined, and the EMPTY power slot answers
        // too) and a card's sticker corner answer a plain TAP with the same
        // help a hold shows — the next tap anywhere collapses it (the
        // isHelpVisible gate at the top of this handler).
        if let col = scene.pillarCol(at: p), let (title, body) = controller.helpText(forPillar: col) {
            scene.showHelp(title: title, body: body)
            return
        }
        if let chip = scene.hudChip(at: p), chip == "samePower" || chip == "sameCharge",
           let (title, body) = controller.helpText(forHUDChip: chip) {
            scene.showHelp(title: title, body: body)
            return
        }
        if let pile = scene.stickerBadgePile(at: p),
           let (title, rich) = controller.richHelp(forPile: pile) {
            scene.showHelp(title: title, rich: rich)
            return
        }
        if let pile = scene.pileIndex(at: p) {
            // Fan hint ARMED: a pile tap opens that pile's full face-up fan
            // OVERLAY (the web's openPileFan) instead of selecting. The sliver
            // peek stays as the armed indicator. Hint off: a tap still just
            // selects the pile.
            if scene.isFanHintOn {
                showPileFanOverlay(pile)
                return
            }
            // v7.25: the table games have nothing to select — a tap on a
            // hand slot just reads the card (the hold-help's tap twin).
            if controller.isKowboyTable {
                if let (title, rich) = controller.richHelp(forPile: pile) { scene.showHelp(title: title, rich: rich) }
                return
            }
            controller.select(pile: pile)
            // v6.88: a tap surfaces the SAME info a hold does (the fan
            // overlay's tap/hold parity, brought to the board) — while the
            // pile is selected; deselecting clears the panel instead.
            // v7.01: ZEN suppresses it — no stickers, no items, nothing the
            // card panel could say; the histogram stays put.
            // v7.33 ODDS ON THE TABLE: the tap's card line rides the reward
            // row (DealController.syncOddsDisplay) and the histogram stays
            // in view; the full sticker text is still a HOLD away. With the
            // switch off, the pre-v7.33 help band returns.
            if controller.oddsRowActive {
                scene.hideHelp()
            } else if scene.currentSelection == pile, !scene.isZen,
               let (title, rich) = controller.richHelp(forPile: pile) {
                scene.showHelp(title: title, rich: rich)
            } else {
                scene.hideHelp()
            }
            onTutorialEvent?(.pileTapped(pile))
            return
        }
        // Tap the deck stack → the full deck inspection (campaign/zen).
        if scene.isDeckPanel(p), sharedCampaign != nil {
            if case .campaign = mode {
                // Live deal: pass what's still in the draw pile so the page
                // shows remaining-vs-full and shadows the dealt-away cards.
                present(DeckInspectViewController(campaign: sharedCampaign!,
                                                  remainingIds: controller.remainingCardIds(),
                                                  dealIds: controller.dealCardIds(),
                                                  remainingRanks: controller.deckCounts(),
                                                  standardColors: controller.isRedOrBlack,
                                                  excludedSuits: controller.excludedSuits()),
                        animated: false)
            } else if case .zen = mode {
                // v7.35 FIX: a Zen deal is not the campaign's deck — the
                // inspector opened the saved CLIMB deck here (the wrong
                // cards entirely). Zen's deck is the histogram: say so.
                scene.showHelp(title: "Deck",
                               body: "\(controller.remainingCardIds().count) cards to come. The bars above count them by rank.")
            } else {
                present(DeckInspectViewController(campaign: sharedCampaign!), animated: false)
            }
            return
        }
        // A tap on empty felt clears the selection.
        scene.setSelected(nil)
        controller.refreshAll()
    }

    /// v7.35: re-read the deal speed (Settings changed it mid-deal).
    func applyDealSpeed() { scene?.speed = CGFloat(Pace.speed) }

    // MARK: - Pile fan overlay (the web's openPileFan)

    private var pileFan: PileFanOverlayView?

    /// The armed-hint pile tap: the pile's full contents face-up in a centered
    /// overlay — top card first, horizontally scrollable when the pile
    /// outgrows the panel. Dismiss = tap outside (the scrim eats every touch,
    /// so a tap meant for ANOTHER pile just closes; the player retaps) or the
    /// ✕. This replaces the old in-place `DealScene.showPileFan` splay, which
    /// is now uncalled (dead code by design — DealScene is untouched).
    private func showPileFanOverlay(_ pile: Int) {
        let cards = controller.pileCards(pile)
        guard !cards.isEmpty else { return }
        pileFan?.close()
        let fan = PileFanOverlayView(pileIndex: pile, stackOrder: cards,
                                     standardColors: controller.isRedOrBlack)
        fan.onDismiss = { [weak self] in self?.pileFan = nil }
        fan.show(in: view)
        // Above the PromptBar: a FAN tap DURING the ripple consent must layer
        // the inspection over the open question, never under its dim.
        view.bringSubviewToFront(fan)
        pileFan = fan
        Sound.shared.fanOpen()
    }

    private func fire(button b: PixelButton) {
        guard b.isEnabled else { return }
        scene.press(b, down: true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.09) { [weak self] in self?.scene.press(nil, down: false) }
        // HIGHER / SAME / LOWER (and the suit rail's fourth slab) own
        // directional cues, fired from `DealController.guess` so a SWIPE
        // sounds identical to a button press. Everything else in the rail
        // gets the shared UI click.
        switch b.id {
        case "higher", "same", "lower", "clubs": break
        default: Sound.shared.button()
        }
        // v7.25 THE KOWBOY's TABLE GAMES: the ▲ slab is HIT / INSIDE, the ▼
        // slab STAY / OUTSIDE; "?" opens the rules.
        if controller.isKowboyTable {
            switch b.id {
            case "higher": controller.tableAction(primary: true)
            case "lower":  controller.tableAction(primary: false)
            case "rules":  controller.showTableRules()
            case "fan":    scene.toggleFanHint()
            case "menu":   scene.onMenuTapped?()
            default: break
            }
            return
        }
        switch b.id {
        case "fan":       scene.toggleFanHint()
        // RED OR BLACK (v7.18): the ▲ slab IS the RED button and ▼ the BLACK
        // one — the rail re-styled, the same two ids.
        // CALL THE SUIT (v7.19): the rail is the four suits — ▲♥ on "higher",
        // ◀♠ on "same", ▶♣ on "clubs", ▼♦ on "lower".
        case "higher":
            if controller.isRedOrBlack { controller.guess(.red) }
            else if controller.isCallTheSuit { controller.guess(.hearts) }
            else { onTutorialEvent?(.higherTapped); controller.guess(.higher) }
        case "same":      controller.guess(controller.isCallTheSuit ? .spades : .same)
        case "clubs":     controller.guess(.clubs)
        case "lower":
            if controller.isRedOrBlack { controller.guess(.black) }
            else { controller.guess(controller.isCallTheSuit ? .diamonds : .lower) }
        case "reshuffle": controller.reshuffle()
        case "menu":      scene.onMenuTapped?()
        default: break
        }
        scheduleKowboyTurn()   // v7.19: his turn follows the player's call
        updateGuessReceipt()
    }

    /// The `-guessReceipt` counter reads the DRAINED engine logbook, so it
    /// only moves when a guess actually reached the engine — a tap eaten by
    /// the input router (the v6.93 bug) leaves it at 0.
    private func updateGuessReceipt() {
        guard guessReceiptLabel.superview != nil else { return }
        let n = DebugEventLog.shared.lines.filter { $0.contains("] Guess ") }.count
        guessReceiptLabel.text = "guesses:\(n)"
    }

    /// The `-helpReceipt` mirror (SameShieldUITests): refreshed from the
    /// tap/hold handlers, so the label always reflects the panel state a
    /// gesture left behind. Chip ids ride the "none" line so the empty
    /// Same-Power slot's registration is assertable without a tap.
    private func updateHelpReceipt() {
        guard helpReceiptLabel.superview != nil else { return }
        let help = scene.helpReceiptText
        if !help.isEmpty { helpReceiptLast = help }
        helpReceiptLabel.text = help.isEmpty
            ? (helpReceiptLast.isEmpty ? "help:none" : "help:none last=" + helpReceiptLast)
              + " chips=" + scene.hudChipIDs.joined(separator: ",")
            : "help:" + help
    }
    /// The last help the receipt mirrored, LATCHED: a hold hides its panel on
    /// finger-up, and XCTest's press(forDuration:) blocks until the lift — so
    /// the hold test asserts this latched line after the press returns.
    private var helpReceiptLast = ""

    // MARK: - Swipe guessing

    @objc private func onPan(_ g: UIPanGestureRecognizer) {
        let p = scenePoint(g.location(in: view))
        switch g.state {
        case .began:
            if scene.isHelpVisible {
                // The tap gate's swipe twin (v6.93): the first drag after
                // viewing info drops the help and TRACKS — it is never
                // eaten as a dismiss gesture, wherever it starts.
                scene.hideHelp(); holdShown = false
            }
            dragPile = scene.pileIndex(at: p)
            dragArmed = nil
            dragMoved = false
            if controller.isKowboyTable {
                // v7.25: a swipe on the board arms HIT/INSIDE (up) or
                // STAY/OUTSIDE (down) — no pile to pick, no selection. The
                // histogram scrub and the deck panel keep their own gestures.
                if let r = scene.histogramRank(at: p) {
                    dragPile = nil
                    scrubbing = true
                    scene.showScrub(value: r.value, label: r.label)
                } else {
                    dragPile = scene.isDeckPanel(p) ? nil : 0
                }
            } else if let dp = dragPile {
                controller.select(pile: dp)
            } else if let r = scene.histogramRank(at: p) {
                // The histogram drag-scrub: show the odds line for the rank
                // under the finger (the web's deckStrip scrubber).
                scrubbing = true
                scene.showScrub(value: r.value, label: r.label)
                onTutorialEvent?(.readout(true))   // v7.12: the tour's histogram bubble ducks
            }

        case .changed:
            if scrubbing {
                // Once armed, the scrub tracks x until finger-up — even when
                // the finger wanders off the histogram (clamped fallback).
                if let r = scene.histogramRank(at: p) ?? scene.histogramRank(nearX: p.x) {
                    scene.showScrub(value: r.value, label: r.label)
                }
                return
            }
            guard let dp = dragPile else { return }
            let t = g.translation(in: view)
            // The web's dy is UP-positive; UIKit's is DOWN-positive.
            let dx = t.x, dy = -t.y
            if max(abs(dx), abs(dy)) > Self.tapSlop { dragMoved = true }
            // Press feedback tracks the finger: the card nudges toward the drag.
            if !controller.isKowboyTable { scene.dragNudge(pile: dp, dx: dx, dy: dy) }
            let armed = controller.isKowboyTable
                ? Self.standoffDirection(dx: dx, dy: dy)   // v7.25: up = HIT/INSIDE, down = STAY/OUTSIDE
                : controller.isRedOrBlack
                ? Self.colorDirection(dx: dx, dy: dy)
                : controller.isCallTheSuit
                ? Self.suitCallDirection(dx: dx, dy: dy)
                : controller.isStandoff
                ? Self.standoffDirection(dx: dx, dy: dy)
                : Self.direction(dx: dx, dy: dy)
            if armed != dragArmed {
                dragArmed = armed
                scene.showSwipeDirection(armed)
            }

        case .ended:
            // Clear the moved latch HERE. It was only ever reset in `.began`,
            // and a still hold never starts a pan — so after the player's first
            // swipe-guess `dragMoved` stayed true for the rest of the deal and
            // `onHold`'s `guard !dragMoved` silently ate every hold. That is the
            // "help sometimes shows and sometimes doesn't" bug (v5.83).
            defer { dragMoved = false }
            if scrubbing { scrubbing = false; scene.hideScrub(); onTutorialEvent?(.readout(false)) }
            defer { dragPile = nil; dragArmed = nil; scene.clearSwipeDirection(); scene.clearDragNudge() }
            guard let pile = dragPile else { return }
            if controller.isKowboyTable {
                if let armed = dragArmed { controller.tableAction(primary: armed == .higher) }
                return
            }
            if let armed = dragArmed {
                onTutorialEvent?(.swipeGuess)
                controller.guess(armed, pile: pile)
                scheduleKowboyTurn()   // v7.19: his turn follows
            } else if dragMoved {
                // Swiped but released in the dead-zone: cancel AND deselect —
                // the card must not stay armed after an aborted swipe.
                scene.setSelected(nil)
                controller.refreshAll()
            }
            // else: a plain tap — the tap recognizer owns selection.

        case .cancelled, .failed:
            if scrubbing { scrubbing = false; scene.hideScrub(); onTutorialEvent?(.readout(false)) }
            dragMoved = false
            dragPile = nil; dragArmed = nil; scene.clearSwipeDirection(); scene.clearDragNudge()

        default: break
        }
    }

    /// The guess a drag delta arms. Dominant axis decides: sideways (either
    /// way) = Same, up = Higher, down = Lower; inside the dead-zone = nil.
    /// Ported verbatim from `dirFromDelta`.
    static func direction(dx: CGFloat, dy: CGFloat) -> Guess? {
        let adx = abs(dx), ady = abs(dy)
        if max(adx, ady) < dragThreshold { return nil }   // dead-zone → cancel
        if adx > ady { return .same }                     // sideways = Same
        return dy > 0 ? .higher : .lower                  // up / down
    }

    /// RED OR BLACK (v7.19): swipe UP = Red, DOWN = Black — the same vertical
    /// grammar as a deal's Higher/Lower, with the rail's RED slab where ▲ sits
    /// and BLACK where ▼ sits; a sideways drag arms nothing (release cancels,
    /// like the dead-zone). Dominant axis and dead-zone as `direction`.
    static func colorDirection(dx: CGFloat, dy: CGFloat) -> Guess? {
        let adx = abs(dx), ady = abs(dy)
        if max(adx, ady) < dragThreshold { return nil }
        guard ady >= adx else { return nil }          // sideways arms nothing
        return dy > 0 ? .red : .black                 // up / down
    }

    /// THE STANDOFF (v7.19): the deal's grammar minus Same — up = Higher,
    /// down = Lower, and a sideways drag arms nothing (the duel has no Same).
    static func standoffDirection(dx: CGFloat, dy: CGFloat) -> Guess? {
        let adx = abs(dx), ady = abs(dy)
        if max(adx, ady) < dragThreshold { return nil }
        guard ady >= adx else { return nil }          // sideways arms nothing
        return dy > 0 ? .higher : .lower              // up / down
    }

    /// CALL THE SUIT (v7.19): UP = ♥, DOWN = ♦ (the red suits vertical —
    /// where ▲/▼ sit on the re-styled rail), LEFT = ♠, RIGHT = ♣ (the black
    /// suits horizontal — the middle slabs). The same 26pt dead-zone and
    /// dominant-axis grammar as `direction`; an exact-axis diagonal resolves
    /// VERTICAL, exactly like `direction`/`colorDirection` (`adx > ady`
    /// fails on a perfect diagonal, so the vertical arm wins).
    static func suitCallDirection(dx: CGFloat, dy: CGFloat) -> Guess? {
        let adx = abs(dx), ady = abs(dy)
        if max(adx, ady) < dragThreshold { return nil }
        if adx > ady { return dx > 0 ? .clubs : .spades }   // right = ♣, left = ♠
        return dy > 0 ? .hearts : .diamonds                 // up = ♥, down = ♦
    }

    // MARK: - Hold for help

    @objc private func onHold(_ g: UILongPressGestureRecognizer) {
        let p = scenePoint(g.location(in: view))
        defer { updateHelpReceipt() }
        switch g.state {
        case .began:
            // A hold that turned into a drag is a guess, not a help request —
            // and a hold DURING a histogram scrub must not pop the band help
            // over the bars the finger is reading.
            guard !dragMoved, !scrubbing else { return }
            // The top-bar chips take hold-help too (Same Shield, Same-Power,
            // the reward/score line — v6.96 dropped the stage track, SCORE
            // and COINS; their cases are gone from helpText(forHUDChip:)).
            if let chip = scene.hudChip(at: p),
               let (title, body) = controller.helpText(forHUDChip: chip) {
                holdShown = true
                scene.showHelp(title: title, body: body)
            } else if let pile = scene.pileIndex(at: p), let (title, rich) = controller.richHelp(forPile: pile) {
                holdShown = true
                scene.showHelp(title: title, rich: rich)
            } else if let col = scene.pillarCol(at: p), let (title, body) = controller.helpText(forPillar: col) {
                holdShown = true
                scene.showHelp(title: title, body: body)
            } else if let col = scene.baseCol(at: p), let (title, body) = controller.helpText(forBase: col) {
                holdShown = true
                scene.showHelp(title: title, body: body)
            } else if let b = scene.button(at: p), b.id == "fan" || b.id == "reshuffle" {
                // v6.96: only the two utility buttons keep hold-help. The
                // call buttons, MENU, the deck stack and the deck tracker
                // lost theirs (the deck stack keeps its TAP-to-inspect).
                holdShown = true
                scene.showHelp(title: helpTitle(b.id), body: helpBody(b.id))
            }
        case .ended, .cancelled, .failed:
            if holdShown { scene.hideHelp(); holdShown = false }
        default: break
        }
    }

    /// v6.96: button hold-help survives only on the two utility buttons —
    /// the call buttons and MENU lost theirs.
    private func helpTitle(_ id: String) -> String {
        switch id {
        case "fan": return "Fan"
        case "reshuffle": return "Reshuffle"
        default: return id
        }
    }

    private func helpBody(_ id: String) -> String {
        switch id {
        case "fan":    return "See the cards under each pile"   // v6.96
        case "reshuffle": return "Gather every pile back into the deck and re-deal. Only before your first guess. In a climb it costs coins, more each time."
        default:       return ""
        }
    }
}

extension DealViewController: UIGestureRecognizerDelegate {
    public func gestureRecognizer(_ g: UIGestureRecognizer,
                                  shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        // The hold and the pan must coexist: a press that becomes a swipe is a
        // guess, and the hold's own `dragMoved` check suppresses the help.
        true
    }

    public func gestureRecognizer(_ g: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        // THE TUTORIAL-STUCK BUG: these recognizers live on the whole SKView,
        // and a recognized tap CANCELS touch delivery to any UIKit subview
        // (cancelsTouchesInView) — so the tutorial's NEXT button and the
        // prompt bar's Decline/Pay could never fire. The scene's own touches
        // hit the bare SKView; anything else is a UIKit overlay (tutorial
        // bubble, prompt bar, deck-inspect) and the recognizers must stay out.
        touch.view === view
    }
}
