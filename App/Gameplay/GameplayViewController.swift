import Combine
import EmulationCore
import EmulationSession
import EmulatorDomain
import GameplayInput
import MetalKit
import OSLog
import SwiftUI
import UIKit

@MainActor
final class GameplayViewController: UIViewController {
    private let runtime: any GameplayRuntime
    private let input = GameplayInputAccumulator()
    private lazy var driver = GameplayDriver(runtime: runtime, input: input)
    private let metalView = MTKView(frame: .zero)
    private let touchControls = TouchControllerView(frame: .zero)
    private let audio = AudioOutputEngine()
    #if DEBUG
    var audioForTesting: AudioOutputEngine { audio }
    #endif
    private let controllerMonitor: PhysicalControllerMonitor
    private let rumble = RumbleRouter()
    private var printerConnected = false
    private let printerFeed = GameplayPrinterFeed()
    private let printerLog = GameplayPrinterLog()
    /// When the last printer problem was shown, so a game repeating one isn't announced each frame.
    private var lastPrinterProblem: (message: String, at: Date)?
    let printerStatus = PrinterStatus()
    private var recordingIndicatorTimer: Timer?
    /// A stopped recording the logo shows while it saves and for a moment after, with View.
    private var savedRecording: GameMenuActivity?
    /// The link to a nearby iPhone ended by itself, and the game menu hasn't been open since.
    private var linkLoss: GameMenuActivity?
    private var savedScreenshot: (png: Data, takenAt: Date)?
    private(set) var captureTimer: Timer?
    private var timedCapture: GameMenuActivity.Kind?
    /// Brief messages placed from the controller layout.
    private let notices = GameplayNoticeArea()
    private var noticesCenterX: NSLayoutConstraint?
    private var noticesTop: NSLayoutConstraint?
    private lazy var noticesWidth = notices.widthAnchor.constraint(lessThanOrEqualToConstant: 10_000)
    /// Whether the layout leaves room only for compact notices.
    private var noticesAreCompact = false
    /// The brief message showing, which a newer one replaces.
    private weak var briefNotice: GameplayBanner?
    private weak var undoNotice: GameplayBanner?
    private let camera: GameplayCamera
    private var renderer: MetalRenderer?
    private let autoResumePolicy: AutoResumePolicy
    var saveStateSlots: SaveStateSlots
    var nameNewStates: Bool
    private let launchMessage: String?
    private let pausedOverlay = UIButton(type: .system)
    private let pauseCamera = UIButton(type: .system)
    private let pauseRecord = UIButton(type: .system)
    private var resumeWidth: NSLayoutConstraint?
    private var finishingRecording = false
    /// Centered on the held picture, outside the image passed to Capture.
    private let pausedControls = UIStackView()
    /// Center the paused overlay on the game picture, which stays visible behind it.
    private var pausedControlsCenterX: NSLayoutConstraint?
    private var pausedControlsCenterY: NSLayoutConstraint?
    /// Beside Resume while the game is paused and can rewind.
    private let rewindButton = RewindButton(frame: .zero)
    private let rewindBadge = RewindBadge(frame: .zero)
    private var rewindBadgeBottom: NSLayoutConstraint?
    /// Launch uptime, cleared once Quick Play reports its first frame.
    private var firstFrameClock: UInt64?
    private var pauseReasons = GameplayPauseReasons()
    private var coveredBySheet = false
    /// Set from the menu's Settings until the sheet over the game closes.
    private var settingsOpen = false
    /// Set when the scene went to the background, so returning applies Resume Games.
    private var backgrounded = false
    /// Set once an emulation error has stopped the game for good.
    private var halted = false
    private var controlStyle: TouchControlStyle
    private let console: TouchConsole
    private var orientation: ScreenOrientation
    private var lcdFilter: DisplayFilter
    private var colorCorrection: ColorCorrection
    private var advanceColors: AdvanceColors
    private var dmgPalette: ScreenPalette
    /// The hardware the game shows, so Monochrome LCD draws its screen.
    private var hardware: HardwareModel
    private var buttonBounce: Bool
    private var superGameBoyBorders: Bool
    private var audioFilter: AudioFilter
    private var frameBlending: FrameBlending
    private var fastForwardSpeed: FastForwardSpeed
    private var fastForwardAudio: FastForwardAudio
    private var slowMotionAudio: SlowMotionAudio
    /// The Rewind Length setting. `activeRewindLength` is what applies.
    private var rewindLength: RewindLength
    private let holdGameToRewind: Bool
    private var screenScaling: ScreenScaling
    private let controllerTheme: ControllerTheme
    private let tapGameForMenu: Bool
    private var soundMode: SoundMode
    private let hidesTouchControlsWithController: Bool
    private let touchHaptics: TouchHaptics
    private let controllerShortcuts: ControllerShortcuts
    /// Set by a touch while a controller hides the touch controls, and cleared by the controller's
    /// next button press.
    private var touchControlsRevealed = false
    /// The wordmark button and optional clear picture target share the same game menu.
    private var menuButtons: [GameMenuButton] = []
    private var controllerMenuButton = GamepadMenuButton()
    private var controllerResumeInput = GamepadResumeInput()
    private var touchResumeInput = GamepadResumeInput()
    /// Set once a screenshot scene's button script has played.
    private var screenshotInputPlayed = false

    var isGameMenuOpen: Bool { menuButtons.contains { $0.isMenuPresented } }
    private var fastForward = false
    /// Slow motion, until the game closes. Never set along with `fastForward`.
    private var slowMotion: SlowMotionSpeed?
    /// The controller buttons held to fast forward. The speed from before returns when the last is let go.
    private var fastForwardHolds: Set<ControllerShortcutButton> = []
    /// The shoulder buttons held in a game that has no L and R.
    private var heldShoulders: Set<ControllerShortcutButton> = []
    private enum RewindHold {
        case trigger, picture, button
    }
    /// What the player is holding to rewind. The game rewinds until the last one is let go.
    private var rewindHolds: Set<RewindHold> = []
    /// The rewind under way began with the game paused, so it stays paused afterwards.
    private var rewindsWhilePaused = false
    /// Where the rewind under way has brought the game.
    private var lastRewind: RewindProgress?
    private var rewindHintTimer: Timer?
    private var plusChanges: AnyCancellable?
    // Appended only on the main actor and read only in deinit, which runs once nothing else can
    // reach the controller, so the nonisolated deinit can remove the observers without a hop.
    nonisolated(unsafe) private var lifecycleObservers: [NSObjectProtocol] = []
    private var stopped = false
    private var pendingExit: Exit?
    /// Keeps the screen on while the game runs: controller play and quiet stretches don't touch
    /// the screen, so iOS would otherwise lock mid-game. Paused, closed or failed, the phone may
    /// lock as usual. Tests replace it.
    var setsScreenAwake: (Bool) -> Void = { UIApplication.shared.isIdleTimerDisabled = $0 }
    private var keepsScreenAwake = false
    /// Opens the share sheet, whose own presentation the simulator can hold up. Tests replace it.
    lazy var presentsShareSheet: (UIActivityViewController) -> Void = { [weak self] in self?.present($0, animated: true) }
    /// The phone's motion, for cartridges that sense tilt or turning.
    private var motion: GameplayMotion?

    var onClose: (() -> Void)?
    /// Set for Quick Play: the menu then offers Add to Library, which closes the game and calls this.
    var onAddToLibrary: (() -> Void)?
    /// When set, the menu offers Settings, which calls this. The game stays paused under the
    /// settings, which arrive through `applyDisplaySettings` as they change.
    var onOpenSettings: (() -> Void)?
    /// The player's changes to the controller layouts, which play only with Plus.
    var customLayouts = CustomLayouts()
    /// Saves what the player changes in the layout editor.
    var onCustomLayoutsChange: ((CustomLayouts) throws -> Void)?
    /// Over the paused game while the player edits its layout.
    private(set) var layoutEditor: LayoutEditorView?
    /// When set, the menu offers Cheats, which calls this. The game stays paused under the list.
    var onOpenCheats: (() -> Void)?
    /// The camera in use. A camera cartridge starts with the Game Boy Camera setting and asks for
    /// access then; the game menu changes it until the game closes.
    private var cameraChoice: GameBoyCamera
    /// The Game Boy Camera setting last applied, so only a change in Settings replaces the
    /// game menu's choice.
    private var cameraSetting: GameBoyCamera
    var artworkTarget: GameplayArtworkTarget?
    /// Keeps prints past the session. Set before the view loads.
    var prints: GameplayPrints?
    /// Records gameplay into the Game's Captures or the Quick Play session. Set before the view
    /// loads; without it the menu offers no recording.
    var recordings: GameplayRecordings?
    /// Keeps each screenshot in the Game's Captures or the Quick Play session.
    var screenshots: GameplayScreenshots?
    /// Names shared screenshots and prints. Nil leaves the game's name out of them.
    var gameName: String?
    /// Opens the Game's Captures from the Capture menu and the Prints sheet, in library play.
    var makeCapturesView: (() -> AnyView)?
    /// What the menu's Link Cable does. Nil in Quick Play, which has no Save Profile to link with.
    var linkCable: GameplayLinkCable?
    /// Where an invitation from a bump arrives. Set before the view loads.
    var linkInvitations: LinkInvitations?
    private var invitationArrival: AnyCancellable?
    private var linkFinder: LinkFinder?
    /// The cable to a nearby iPhone, while it's in.
    private var nearbyLink: NearbyLink?
    /// Fast Forward was on in the game this screen takes over from. Set before the view loads.
    var startsInFastForward = false
    /// The state the game was opened to play from. Set before the view loads.
    var launchState: ChosenState?
    private var stateToAskAbout: SaveState?
    /// The colors the game gave the controller before, for a launch that resumes past its start.
    var rememberedColors: RememberedControllerColors?
    /// Plus ownership, for the Prints sheet's backgrounds. Without it they show as without Plus.
    var plus: PlusStore?

    init(
        runtime: any GameplayRuntime,
        autoResumePolicy: AutoResumePolicy,
        saveStateSlots: SaveStateSlots = .off,
        nameNewStates: Bool = false,
        launchMessage: String? = nil,
        firstFrameClock: UInt64? = nil,
        controlStyle: TouchControlStyle = .gameBoy,
        console: TouchConsole = .gameBoy,
        orientation: ScreenOrientation = .automatic,
        screenScaling: ScreenScaling = .integer,
        lcdFilter: DisplayFilter = .off,
        colorCorrection: ColorCorrection = .defaultValue,
        dmgPalette: ScreenPalette = .defaultValue,
        hardware: HardwareModel = .gameBoy,
        advanceColors: AdvanceColors = .gameBoyAdvance,
        frameBlending: FrameBlending = .off,
        buttonBounce: Bool = true,
        audioFilter: AudioFilter = .accurate,
        superGameBoyBorders: Bool = false,
        fastForwardSpeed: FastForwardSpeed = .x2,
        fastForwardAudio: FastForwardAudio = .muted,
        slowMotionAudio: SlowMotionAudio = .muted,
        rewindLength: RewindLength = .defaultValue,
        holdGameToRewind: Bool = false,
        controllerTheme: ControllerTheme = .matchSystem,
        tapGameForMenu: Bool = false,
        soundMode: SoundMode = .followSilentSwitch,
        hidesTouchControlsWithController: Bool = true,
        touchHaptics: TouchHaptics = .light,
        controllerShortcuts: ControllerShortcuts = .init(),
        controllerMonitor: PhysicalControllerMonitor = PhysicalControllerMonitor(),
        camera cameraChoice: GameBoyCamera = .defaultValue,
        cameraSource: any GameplayCameraSource = IPhoneCameraSource()
    ) {
        self.runtime = runtime
        self.camera = GameplayCamera(source: cameraSource)
        self.cameraChoice = cameraChoice
        self.cameraSetting = cameraChoice
        self.saveStateSlots = saveStateSlots
        self.nameNewStates = nameNewStates
        self.controllerMonitor = controllerMonitor
        self.controlStyle = controlStyle
        self.console = console
        self.orientation = orientation
        self.lcdFilter = lcdFilter
        self.colorCorrection = colorCorrection
        self.dmgPalette = dmgPalette
        self.hardware = hardware
        self.advanceColors = advanceColors
        self.frameBlending = frameBlending
        self.buttonBounce = buttonBounce
        self.audioFilter = audioFilter
        self.superGameBoyBorders = superGameBoyBorders
        self.fastForwardSpeed = fastForwardSpeed
        self.fastForwardAudio = fastForwardAudio
        self.slowMotionAudio = slowMotionAudio
        self.rewindLength = rewindLength
        self.holdGameToRewind = holdGameToRewind
        self.screenScaling = screenScaling
        self.controllerTheme = controllerTheme
        self.tapGameForMenu = tapGameForMenu
        self.soundMode = soundMode
        self.hidesTouchControlsWithController = hidesTouchControlsWithController
        self.touchHaptics = touchHaptics
        self.controllerShortcuts = controllerShortcuts
        self.firstFrameClock = firstFrameClock
        self.autoResumePolicy = autoResumePolicy
        self.launchMessage = launchMessage
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .fullScreen
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var supportedInterfaceOrientations: UIInterfaceOrientationMask {
        GameplayOrientation.mask(
            style: controlStyle, orientation: orientation,
            controllerConnected: controllerMonitor.isConnected, coveredBySheet: coveredBySheet
        )
    }

    private var effectiveControlStyle: TouchControlStyle {
        controlStyle.forGameplay(controllerConnected: controllerMonitor.isConnected)
    }

    override func viewWillTransition(to size: CGSize, with coordinator: any UIViewControllerTransitionCoordinator) {
        touchControls.cancelInput()
        super.viewWillTransition(to: size, with: coordinator)
        coordinator.animate(alongsideTransition: { [weak self] _ in
            self?.view.setNeedsLayout()
            self?.view.layoutIfNeeded()
        }, completion: { [weak self] _ in
            self?.updateCameraCapture()
        })
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        view.tintColor = AppBrand.Colors.accent
        installViews()
        configureRuntimeLoop()
        if runtime.hasCamera { driver.cameraFrames = camera.frames }
        driver.recordings = recordings
        if recordings?.continueLeftOpen(limitNanoseconds: plusOwnership.recordingLimitNanoseconds, onFailure: recordingFailureHandler()) == true {
            beginRecordingIndicator()
        }
        let sensesTilt = runtime.hasTiltSensor, sensesTurn = runtime.hasTurnSensor
        if sensesTilt || sensesTurn {
            let motion = GameplayMotion()
            self.motion = motion
            if sensesTilt { driver.tilt = motion }
            if sensesTurn { driver.turn = motion }
        }
        if runtime.hasLightSensor { setSunlight(Self.rememberedSunlight()) }
        camera.onError = { [weak self] message in
            guard let self else { return }
            try? self.driver.clearCameraFrame()
            self.showTransientMessage(message)
        }
        configureInput()
        observeLifecycle()
        applyRewindLength()
        // The new ownership is stored just after it is published.
        plusChanges = plus?.$isUnlocked.dropFirst().receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self else { return }
                self.applyRewindLength()
                if self.layoutEditor == nil { self.touchControls.customLayouts = self.playedLayouts }
            }
        invitationArrival = linkInvitations?.$pending.compactMap { $0 }.receive(on: DispatchQueue.main)
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.answerLinkInvitation() } }
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (self: GameplayViewController, _: UITraitCollection) in
            self.updateMenuButtonAppearance()
        }

        renderer = MetalRenderer(view: metalView)
        renderer?.scaling = screenScaling
        renderer?.lcdFilter = lcdFilter
        renderer?.frameBlending = frameBlending
        renderer?.monochromeScreen = MonochromeScreen(hardware: hardware, palette: dmgPalette)
        applyCoreDisplaySettings()
        applyLayout(touchControls.layout)
        // Audio can be unavailable, during a call for example. The game still runs, silently,
        // and resuming tries the audio again. An alert can't be shown yet: the view isn't on screen.
        var message = launchMessage
        if runtime.supportsPrinter {
            do {
                try runtime.setPrinterConnected(true)
                printerConnected = true
            } catch {
                message = [message, "Could not connect the printer. Try again from Game Boy Printer."].compactMap { $0 }.joined(separator: " ")
            }
        }
        audio.apply(soundMode)
        audio.onDisturbance = { [weak self] in self?.audioWasDisturbed() }
        do {
            try audio.start()
        } catch {
            message = [message, "Sound is unavailable right now."].compactMap { $0 }.joined(separator: " ")
        }
        // Introduce the menu button once, on the first game played.
        if !UserDefaults.standard.bool(forKey: Self.menuHintShownKey) {
            UserDefaults.standard.set(true, forKey: Self.menuHintShownKey)
            message = [message, "Tap \(AppBrand.displayName) for the menu."].compactMap { $0 }.joined(separator: " ")
        }
        if startsInFastForward { toggleFastForward() }
        playScreenshotInput()
        loadLaunchState(note: message)
        // Only the question about an older state can hold the game yet. Starting directly keeps a
        // failed audio start to the one message.
        if pauseReasons.shouldRun { driver.start() }
        selectCamera()
        updateCameraCapture()
        updateScreenAwake()
    }

    private static let menuHintShownKey = "gameplay.menuHintShown"

    /// Plays a screenshot scene's button script through the same input as the touch controls, a
    /// frame at a time from the first.
    private func playScreenshotInput() {
        guard let script = ScreenshotScene.input else { return }
        let player = ScreenshotInputPlayer(script) { [weak self] in
            DispatchQueue.main.async { self?.screenshotInputFinished() }
        }
        driver.willRunFrame = { [input] in input.setScripted(player.advance()) }
    }

    private func screenshotInputFinished() {
        screenshotInputPlayed = true
        ScreenshotScene.log(ScreenshotScene.readyMessage)
        placeMenuButtons(for: touchControls.layout)
    }

    /// Whether the touch controls are showing, for tests.
    var showsTouchControls: Bool { touchControls.showsControls }
    /// The touch controls' layout, for tests.
    var touchControlLayout: TouchControlLayout { touchControls.layout }
    /// Whether gameplay is paused behind the paused overlay, for tests.
    var isShowingPaused: Bool { !pausedOverlay.isHidden }
    /// Where the paused overlay sits, for tests.
    var pausedOverlayFrame: CGRect { pausedControls.frame }
    /// The game picture's frame in the controller layout.
    var gamePictureFrame: CGRect {
        let screen = touchControls.layout.screen
        return CGRect(x: screen.x, y: screen.y, width: screen.width, height: screen.height)
    }
    /// Whether something is held that rewinds the game, for tests.
    var isRewinding: Bool { !rewindHolds.isEmpty }
    /// What the rewind badge says while it shows, for tests.
    var undoLoadedState: (() -> Void)? { undoNotice?.superview == nil ? nil : undoNotice?.onAction }
    /// The brief message showing and what its button does, for tests.
    var noticeText: String? { briefNotice?.superview == nil ? nil : briefNotice?.message.text }
    var noticeAction: (() -> Void)? { briefNotice?.superview == nil ? nil : briefNotice?.onAction }
    var rewindBadgeText: String? { rewindBadge.isHidden ? nil : rewindBadge.text }
    /// Holds or lets go of the paused overlay's Rewind button, or nil when it isn't showing, for tests.
    var holdRewindButton: ((Bool) -> Void)? { rewindButton.isHidden ? nil : rewindButton.onHoldChanged }
    /// The speed the game runs at, for tests.
    var slowMotionSpeed: SlowMotionSpeed? { slowMotion }
    /// Whether the game runs at Fast Forward Speed, by the menu or a held button.
    var isFastForwarding: Bool { fastForward || !fastForwardHolds.isEmpty }
    /// Whether frames are running, for tests.
    var isRunningFrames: Bool { driver.isRunning }
    /// The buttons the game sees held, for tests.
    var heldInput: EmulatorInputState { input.current() }
    /// Delivers touch input as the on-screen controls report it, for tests.
    func sendTouchInput(_ input: EmulatorInputState) { touchControls.onInputChanged?(input) }
    /// The controller layout drawn, for tests.
    var touchControlStyle: TouchControlStyle { touchControls.style }

    var controllerColors: ControllerColors? { touchControls.gameColors }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if let colors = rememberedColors?.colors, touchControls.gameColors == nil { touchControls.wear(colors) }
        if let state = stateToAskAbout {
            stateToAskAbout = nil
            askToLoadOlderState(state)
        }
        answerLinkInvitation()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        if isBeingDismissed || navigationController?.isBeingDismissed == true {
            // Close and Add to Library stop first and ask when saving fails; this covers any
            // other dismissal, which has no screen left to ask from.
            try? stopRuntime()
        }
    }

    deinit {
        for observer in lifecycleObservers { NotificationCenter.default.removeObserver(observer) }
    }

    private func installViews() {
        metalView.translatesAutoresizingMaskIntoConstraints = false
        touchControls.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(metalView)
        view.addSubview(touchControls)
        NSLayoutConstraint.activate([
            metalView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            metalView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            metalView.topAnchor.constraint(equalTo: view.topAnchor),
            metalView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            touchControls.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            touchControls.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            touchControls.topAnchor.constraint(equalTo: view.topAnchor),
            touchControls.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])

        var resumeConfiguration = UIButton.Configuration.filled()
        resumeConfiguration.title = "Resume"
        resumeConfiguration.image = UIImage(systemName: "play.fill")
        resumeConfiguration.imagePadding = 8
        resumeConfiguration.cornerStyle = .capsule
        resumeConfiguration.buttonSize = .large
        pausedOverlay.configuration = resumeConfiguration
        pausedOverlay.accessibilityLabel = "Resume Game"
        pausedOverlay.isHidden = true
        pausedOverlay.addAction(UIAction { [weak self] _ in self?.resumeTapped() }, for: .touchUpInside)
        rewindButton.isHidden = true
        rewindButton.onHoldChanged = { [weak self] held in self?.setRewindHold(.button, held: held) }
        rewindButton.onTapped = { [weak self] in self?.showRewindHint() }
        pauseCamera.accessibilityLabel = "Take Screenshot"
        pauseCamera.accessibilityHint = "Captures the game picture and stays paused."
        pauseCamera.addAction(UIAction { [weak self] _ in
            guard let self, self.canResumeFromButtons, self.runtime.currentFrame != nil else { return }
            self.takeScreenshot()
        }, for: .touchUpInside)
        pauseRecord.addAction(UIAction { [weak self] _ in self?.pauseRecordTapped() }, for: .touchUpInside)
        pausedControls.alignment = .center
        for button in [rewindButton, pausedOverlay, pauseCamera, pauseRecord] {
            var config = button.configuration ?? .filled()
            config.cornerStyle = .capsule
            config.contentInsets = .zero
            config.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(pointSize: 19, weight: .semibold)
            if button === pauseCamera { config.image = UIImage(systemName: "camera.fill") }
            button.configuration = config
            button.isHidden = true
            button.maximumContentSizeCategory = .extraExtraExtraLarge
            button.showsLargeContentViewer = true
            button.addInteraction(UILargeContentViewerInteraction())
            pausedControls.addArrangedSubview(button)
            let width = button.widthAnchor.constraint(equalToConstant: PauseControlLayout.diameter)
            width.priority = UILayoutPriority(999) // A hidden stack item collapses to zero.
            width.isActive = true
            button.heightAnchor.constraint(equalToConstant: PauseControlLayout.diameter).isActive = true
            if button === pausedOverlay { resumeWidth = width }
        }
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (self: GameplayViewController, _: UITraitCollection) in
            self.updatePauseCapture()
        }
        pausedControls.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(pausedControls)
        let centerX = pausedControls.centerXAnchor.constraint(equalTo: view.leadingAnchor)
        let centerY = pausedControls.centerYAnchor.constraint(equalTo: view.topAnchor)
        NSLayoutConstraint.activate([centerX, centerY])
        pausedControlsCenterX = centerX
        pausedControlsCenterY = centerY
        rewindBadge.translatesAutoresizingMaskIntoConstraints = false
        rewindBadge.isHidden = true
        view.addSubview(rewindBadge)
        let badgeBottom = rewindBadge.bottomAnchor.constraint(equalTo: view.topAnchor)
        NSLayoutConstraint.activate([
            rewindBadge.centerXAnchor.constraint(equalTo: pausedControls.centerXAnchor),
            badgeBottom,
        ])
        rewindBadgeBottom = badgeBottom
        let hold = UILongPressGestureRecognizer(target: self, action: #selector(pictureHeld(_:)))
        hold.delegate = self
        hold.cancelsTouchesInView = false
        hold.delaysTouchesEnded = false
        view.addGestureRecognizer(hold)
        notices.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(notices)
        // The layout moves these onto the game picture; until then notices sit at the top.
        let noticesCenterX = notices.centerXAnchor.constraint(equalTo: view.safeAreaLayoutGuide.centerXAnchor)
        noticesCenterX.priority = .defaultHigh
        let noticesTop = notices.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 12)
        NSLayoutConstraint.activate([
            noticesCenterX, noticesTop, noticesWidth,
            notices.leadingAnchor.constraint(greaterThanOrEqualTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 12),
            notices.trailingAnchor.constraint(lessThanOrEqualTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -12),
        ])
        self.noticesCenterX = noticesCenterX
        self.noticesTop = noticesTop
        printerStatus.onChange = { [weak self] _ in self?.updateMenuActivity() }
    }

    private lazy var gameMenu = makeGameMenu()

    /// The game menu, built when it opens so it shows the current pause, speed and save states.
    /// The button fills it in just before it opens (`menuElements`), so it opens complete. This
    /// deferred element is the fallback if that never runs.
    private func makeGameMenu() -> UIMenu {
        UIMenu(children: [
            UIDeferredMenuElement.uncached { [weak self] completion in
                MainActor.assumeIsolated { completion(self?.prepareGameMenu() ?? []) }
            },
        ])
    }

    /// Six rows at most between two rows of buttons, and one more for a cartridge with its own hardware,
    /// which keeps Close Game on screen. In landscape the menu is taller than the screen, so there the
    /// buttons that leave come before the list. A new feature goes inside the row it fits, or in Settings when it's chosen once.
    func prepareGameMenu() -> [UIMenuElement] {
        pauseGameplay()
        let states = playableStates
        let saved = (try? states?.saveStates()) ?? []
        var elements: [UIMenuElement] = [makeQuickControls(canSave: states != nil, quick: Self.quickState(in: saved))]
        let exitsFirst = traitCollection.verticalSizeClass == .compact
        if exitsFirst { elements.append(makeExitControls()) }
        elements += makeCartridgeElements()
        if onAddToLibrary != nil {
            elements.append(UIAction(
                title: "Add to Library…", subtitle: "To use states and cheats",
                image: UIImage(systemName: "square.and.arrow.down.on.square")
            ) { [weak self] _ in self?.finishFromMenu(.addToLibrary) })
        } else {
            if isLinked {
                elements.append(Self.offWhileLinked("States", image: "square.stack"))
            } else if let states {
                elements.append(makeStatesMenu(states, saved: saved))
            }
            if onOpenCheats != nil {
                elements.append(UIAction(title: "Cheats", image: UIImage(systemName: "wand.and.stars")) { [weak self] _ in
                    self?.onOpenCheats?()
                })
            }
        }
        elements.append(makeSpeedMenu())
        elements.append(makeCaptureMenu())
        if let linkCable = makeLinkCableElement() { elements.append(linkCable) }
        if onOpenSettings != nil {
            elements.append(UIAction(title: "Settings", image: UIImage(systemName: "gearshape")) { [weak self] _ in
                self?.openSettings()
            })
        }
        #if DEBUG
        elements.append(UIAction(title: "Crash App (Debug)", attributes: .destructive) { _ in
            fatalError("Device crash-recovery check")
        })
        #endif
        if !exitsFirst { elements.append(makeExitControls()) }
        return elements
    }

    private var linkedGames: GameplayLinkCable.Linked? {
        guard case .linked(let linked) = linkCable else { return nil }
        return linked
    }

    /// Whether a cable is in, to another game here or on a nearby iPhone.
    private var isLinked: Bool { linkedGames != nil || nearbyLink != nil }

    private static let offWhileLinkedNote = "Off while linked"

    private static func offWhileLinked(_ title: String, image: String) -> UIAction {
        UIAction(
            title: title, subtitle: offWhileLinkedNote, image: UIImage(systemName: image), attributes: .disabled
        ) { _ in }
    }

    /// What this cartridge's own hardware needs in play, for the few that have any.
    private func makeCartridgeElements() -> [UIMenuElement] {
        var elements: [UIMenuElement] = []
        if let motion = driver.tilt {
            elements.append(UIAction(title: "Recenter Tilt", image: UIImage(systemName: "gyroscope")) { [weak self] _ in
                motion.recenter()
                self?.showTransientMessage("Tilt recentered. Hold the phone the way you want to play.")
            })
        }
        if runtime.hasLightSensor { elements.append(makeSunlightMenu()) }
        if runtime.hasCamera { elements.append(makeCameraMenu()) }
        return elements
    }

    /// What plugs into the link port: a cable to another game, and the printer where the console has one.
    private func makeLinkCableElement() -> UIMenuElement? {
        let title = "Link Cable", image = UIImage(systemName: "cable.connector"), addToLibrary = "Add to Library to link games"
        var sections = makeLinkCableItems()
        if runtime.supportsPrinter {
            if sections.isEmpty, onAddToLibrary != nil {
                sections = [UIAction(
                    title: "Nearby iPhone…", subtitle: addToLibrary,
                    image: UIImage(systemName: "iphone.gen3.radiowaves.left.and.right"), attributes: .disabled
                ) { _ in }]
            }
            sections.append(UIMenu(title: "Game Boy Printer", options: .displayInline, children: makePrinterItems()))
        }
        guard !sections.isEmpty else {
            guard onAddToLibrary != nil else { return nil }
            return UIAction(title: title, subtitle: addToLibrary, image: image, attributes: .disabled) { _ in }
        }
        let status: String? = nearbyLink != nil ? "Linked" : linkedGames.map { "Linked to \($0.otherName)" }
        return UIMenu(title: title, subtitle: status, image: image, children: sections)
    }

    /// Empty where the game can't link.
    private func makeLinkCableItems() -> [UIMenuElement] {
        if nearbyLink != nil {
            return [UIAction(
                title: "Unplug", subtitle: "Speed, states and rewind are off until then", image: UIImage(systemName: "xmark.circle")
            ) { [weak self] _ in self?.unplugNearbyLink() }]
        }
        switch linkCable {
        case .unplugged(let unplugged):
            return [
                UIAction(title: "Nearby iPhone…", image: UIImage(systemName: "iphone.gen3.radiowaves.left.and.right")) { [weak self] _ in
                    self?.showLinkFinder()
                },
                UIAction(title: "Another Game on This iPhone…", image: UIImage(systemName: "iphone")) { [weak self] _ in
                    self?.showLinkCablePicker(unplugged)
                },
            ]
        case .linked(let linked):
            return [
                UIAction(
                    title: "Switch to \(linked.otherName)", image: UIImage(systemName: "arrow.left.arrow.right")
                ) { [weak self] _ in self?.finishFromMenu(.switchGames) },
                UIAction(
                    title: "Unplug", subtitle: "Saves and closes \(linked.secondName)", image: UIImage(systemName: "xmark.circle")
                ) { [weak self] _ in self?.finishFromMenu(.unplug) },
            ]
        case nil:
            return []
        }
    }

    private func showLinkCablePicker(_ unplugged: GameplayLinkCable.Unplugged) {
        guard presentedViewController == nil else { return }
        setCoveredBySheet(true)
        let sheet = PrinterSheetController(rootView: unplugged.makePicker { [weak self] context, resume in
            try self?.linkGame(context, resume: resume)
        })
        sheet.onClose = { [weak self] in self?.setCoveredBySheet(false) }
        present(sheet, animated: true)
    }

    /// Links the second game chosen in the picker, then closes the picker and leaves both games to
    /// the screen that plays them. When linking fails this game stays as it was, paused.
    func linkGame(_ context: LaunchContext, resume: Bool) throws {
        guard case .unplugged(let unplugged) = linkCable, !stopped, !halted else { return }
        pauseGameplay()
        let show = try unplugged.link(context, resume)
        // Slow Motion is off while linked, and Fast Forward carries over.
        if slowMotion != nil { returnToNormalSpeed() }
        handOver()
        let fastForward = self.fastForward
        guard presentedViewController != nil else { return show(fastForward) }
        dismiss(animated: true) { show(fastForward) }
    }

    private func switchLinkedGame() {
        guard let linkedGames, !stopped, !halted, presentedViewController == nil else { return }
        handOver()
        linkedGames.showOther(fastForward)
    }

    private func unplugLinkCable() {
        guard let linkedGames, !stopped, !halted, presentedViewController == nil else { return }
        pauseGameplay()
        do {
            try linkedGames.unplug()
        } catch {
            showTransientMessage("Couldn’t save \(linkedGames.secondName), so the games are still linked. Free up space on your iPhone, then unplug again.", stays: true)
            return
        }
        handOver()
        linkedGames.showFirst(fastForward)
    }

    // MARK: Nearby iPhone

    private struct NearbyLink {
        let session: EmulationSession
        /// The other iPhone has sent nothing for a moment, as while its game is paused.
        var isQuiet = false
    }

    /// Looks for an iPhone to link with, or for the one that sent `invitation`.
    private func showLinkFinder(invitation: LinkInvitation? = nil) {
        guard presentedViewController == nil else { return }
        let system: GameSystem = console == .gameBoyAdvance ? .gameBoyAdvance : .gameBoy
        let finder = LinkFinder(family: system.family) { [weak self] connection, player in
            guard let self else { return connection.close() }
            self.linkNearby(connection, player: player)
        }
        linkFinder = finder
        linkInvitations?.ownDevice = finder.greeting.device
        setCoveredBySheet(true)
        let sheet = PrinterSheetController(rootView: LinkFinderView(finder: finder))
        sheet.activityItemsConfiguration = LinkCableActivity.itemsConfiguration(for: finder.invitation)
        sheet.onClose = { [weak self] in
            finder.stop()
            self?.linkInvitations?.sheetClosed()
            self?.linkFinder = nil
            self?.setCoveredBySheet(false)
        }
        present(sheet, animated: true)
        finder.start()
        if let invitation { finder.take(invitation) }
    }

    /// Takes the invitation a bump brought, unless something covers the game. Then it waits for that
    /// to close.
    private func answerLinkInvitation() {
        guard !stopped, !halted, linkInvitations?.pending != nil else { return }
        if let linkFinder {
            if let invitation = linkInvitations?.takePending() { linkFinder.take(invitation) }
            return
        }
        guard viewIfLoaded?.window != nil, presentedViewController == nil, !coveredBySheet else { return }
        guard let invitation = linkInvitations?.takePending() else { return }
        if nearbyLink != nil || linkedGames != nil {
            showTransientMessage("Unplug the link cable first, then hold the iPhones together again.")
        } else if case .unplugged = linkCable {
            showLinkFinder(invitation: invitation)
        } else {
            showTransientMessage("Add this game to your library to link it.")
        }
    }

    /// Plugs in the cable both people agreed on and goes on playing. The game stays as it was when
    /// that fails.
    func linkNearby(_ connection: LinkConnection, player: Int) {
        guard let session = runtime as? EmulationSession, !stopped, !halted else { return connection.close() }
        pauseGameplay()
        // A recording replays from its states and buttons, which leave out what the cable brought.
        stopRecording()
        returnToNormalSpeed()
        var message = "Linked. You each play your own game."
        do {
            try session.plugRemoteCable(player: player, line: connection) { [weak self] error in
                DispatchQueue.main.async { self?.nearbyLinkEnded(error) }
            }
            driver.recordings = nil
            nearbyLink = NearbyLink(session: session)
            linkLoss = nil
            applyRewindLength()
            connection.watchQuiet { [weak self] quiet in
                DispatchQueue.main.async {
                    self?.nearbyLink?.isQuiet = quiet
                    self?.updateMenuActivity()
                }
            }
            updateMenuActivity()
        } catch {
            message = "Couldn’t link the games: \(error.localizedDescription)"
        }
        let play = { [weak self] in
            self?.resumeTapped()
            self?.showTransientMessage(message)
        }
        guard presentedViewController != nil else { return play() }
        dismiss(animated: true, completion: play)
    }

    private func unplugNearbyLink() {
        guard let nearbyLink, !stopped, !halted else { return }
        do { try nearbyLink.session.unplugCable() } catch { return presentRuntimeError(error) }
        playAlone()
        showTransientMessage("Unplugged.")
    }

    /// The cable came out by itself while the game ran, and the game went on without it.
    private func nearbyLinkEnded(_ error: any Error) {
        guard nearbyLink != nil, !stopped, !halted else { return }
        holdFrames()
        let unplugged = error as? LinkConnectionError == .unplugged
        let message = unplugged ? "The other iPhone unplugged." : "The link to the other iPhone was lost."
        let text = unplugged ? "Unplugged" : "Link lost"
        linkLoss = GameMenuActivity(kind: .linkLost, text: text, shortText: text, spokenText: message)
        playAlone()
        releaseFrames()
        showTransientMessage(message, seconds: 6)
    }

    /// Call it with the frame loop stopped.
    private func playAlone() {
        nearbyLink = nil
        applyRewindLength()
        driver.recordings = recordings
        gameJumped()
        updateMenuActivity()
    }

    private func makePrinterItems() -> [UIMenuElement] {
        guard nearbyLink == nil else { return [Self.offWhileLinked("Connect Printer", image: "printer")] }
        let connect = UIAction(
            title: "Connect Printer", image: UIImage(systemName: "printer"),
            state: printerConnected ? .on : .off
        ) { [weak self] _ in
            guard let self else { return }
            do {
                try self.runtime.setPrinterConnected(!self.printerConnected)
                self.printerConnected.toggle()
                self.printerFeed.endRoll()
            } catch { self.showTransientMessage("Could not update the printer connection.") }
        }
        let prints = UIAction(
            title: "View Prints", image: UIImage(systemName: "doc.richtext"),
            attributes: printerFeed.slips.isEmpty ? .disabled : []
        ) { [weak self] _ in self?.showPrinterPrints() }
        let log = UIAction(title: "Printer Log", image: UIImage(systemName: "list.bullet.rectangle")) { [weak self] _ in
            self?.showPrinterLog()
        }
        return [connect, prints, log]
    }

    private func showPrinterPrints() {
        guard presentedViewController == nil, !printerFeed.slips.isEmpty else { return }
        setCoveredBySheet(true)
        printerStatus.dismissReadyPrint()
        var preview = PrinterPreview(
            slips: printerFeed.slips, plus: plus ?? .fixed(ownsPlus: false), gameArtworkURL: artworkTarget?.currentFileURL()
        )
        preview.gameName = gameName
        preview.keeping = prints == nil ? .session : prints?.gameID == nil ? .quickPlay : .captures
        preview.makeCapturesView = makeCapturesView
        preview.onDiscard = { [weak self] slip in self?.discardPrint(slip) }
        let sheet = PrinterPreviewController(rootView: preview)
        sheet.onClose = { [weak self] in self?.setCoveredBySheet(false) }
        present(sheet, animated: true)
    }

    /// Takes a print out of the session's feed and out of wherever it is kept.
    private func discardPrint(_ slip: PrinterSlip) {
        printerFeed.discard(id: slip.id)
        prints?.discard(slip.id) { [weak self] in
            DispatchQueue.main.async { self?.showTransientMessage("Couldn’t discard this print. Delete it from the Game’s Captures.") }
        }
    }

    private func showPrinterLog() {
        guard presentedViewController == nil else { return }
        setCoveredBySheet(true)
        let sheet = PrinterLogController(rootView: PrinterLogView(events: printerLog.events))
        sheet.onClose = { [weak self] in self?.setCoveredBySheet(false) }
        present(sheet, animated: true)
    }

    /// A problem the printer reported, shown once and again only after a few seconds or when it
    /// changes, with the status byte the game read.
    private func announcePrinterProblem(_ event: PrinterEvent) {
        guard let problem = event.problem else { return }
        let message = event.kind == .packet ? "Printer: \(problem) Status \(String(format: "0x%02X", event.status))." : "Printer: \(problem)"
        if let last = lastPrinterProblem, last.message == message, Date().timeIntervalSince(last.at) < 5 { return }
        lastPrinterProblem = (message, Date())
        showTransientMessage(message)
    }

    private func makeCaptureMenu() -> UIMenu {
        let hasFrame = runtime.currentFrame != nil
        let recording = makeRecordingActions()
        let screenshot = UIAction(
            title: "Take Screenshot", subtitle: screenshots?.keptWhere, image: UIImage(systemName: "camera.viewfinder"),
            attributes: hasFrame ? [] : .disabled
        ) { [weak self] _ in self?.takeScreenshot() }
        let artwork = UIAction(
            title: "Use Current Frame as Artwork",
            subtitle: artworkTarget == nil ? "Add to Library to use artwork" : nil,
            image: UIImage(systemName: "photo"),
            attributes: hasFrame && artworkTarget != nil ? [] : .disabled
        ) { [weak self] _ in self?.useCurrentFrameAsArtwork() }
        let captures = makeCapturesView == nil ? [] : [UIAction(
            title: "View Captures", image: UIImage(systemName: "photo.on.rectangle.angled")
        ) { [weak self] _ in self?.showCaptures() }]
        let groups: [[UIMenuElement]] = [recording, [screenshot, artwork], captures]
        return UIMenu(
            title: "Capture", subtitle: recordings?.recordedNanoseconds == nil ? nil : "Recording",
            image: UIImage(systemName: "camera"),
            children: groups.filter { !$0.isEmpty }.map { UIMenu(options: .displayInline, children: $0) }
        )
    }

    private func updatePauseCapture() {
        guard !pausedOverlay.isHidden else {
            pauseCamera.isHidden = true
            pauseRecord.isHidden = true
            return
        }
        let canRecord = recordings != nil && nearbyLink == nil
        let layout = PauseControlLayout(
            width: gamePictureFrame.width, largeText: traitCollection.preferredContentSizeCategory >= .extraExtraLarge,
            rewind: !rewindButton.isHidden, recording: canRecord
        )
        pausedControls.spacing = layout.spacing
        resumeWidth?.constant = layout.resumeWidth
        pausedOverlay.configuration?.title = layout.compact ? nil : "Resume"
        pausedOverlay.configuration?.imagePadding = layout.compact ? 0 : 8
        pausedOverlay.largeContentTitle = "Resume Game"
        pauseCamera.isHidden = !layout.fitsCapture
        pauseCamera.isEnabled = runtime.currentFrame != nil
        pauseRecord.isHidden = !layout.fitsCapture || !canRecord
        pauseRecord.isEnabled = !finishingRecording
        let active = recordings?.recordedNanoseconds != nil
        pauseRecord.configuration?.image = UIImage(systemName: active ? "stop.circle" : "record.circle")
        pauseRecord.accessibilityLabel = finishingRecording ? "Saving Recording" : (active ? "Stop Recording" : "Start Recording")
        pauseRecord.accessibilityHint = active ? "Saves the recording and stays paused." : "Starts recording and resumes play."
        pauseRecord.largeContentTitle = pauseRecord.accessibilityLabel
        pauseCamera.largeContentTitle = pauseCamera.accessibilityLabel
    }

    private func pauseRecordTapped() {
        guard canResumeFromButtons, nearbyLink == nil, !finishingRecording, let recordings else { return }
        if recordings.recordedNanoseconds != nil {
            stopRecording()
        } else {
            startRecording(includingRecent: false)
            if recordings.recordedNanoseconds != nil { resumeTapped() }
        }
    }

    private func makeRecordingActions() -> [UIMenuElement] {
        guard let recordings else { return [] }
        if finishingRecording {
            return [UIAction(
                title: "Saving Recording", image: UIImage(systemName: "stop.circle"), attributes: .disabled
            ) { _ in }]
        }
        guard nearbyLink == nil else {
            return [UIAction(
                title: "Start Recording", subtitle: "Unplug the link cable to record",
                image: UIImage(systemName: "record.circle"), attributes: .disabled
            ) { _ in }]
        }
        if let recorded = recordings.recordedNanoseconds {
            return [UIAction(
                title: "Stop Recording", subtitle: Self.recordingTime(recorded),
                image: UIImage(systemName: "stop.circle")
            ) { [weak self] _ in self?.stopRecording() }]
        }
        let recent = recordings.recentAvailableNanoseconds
        let recentSeconds = Int(recent / 1_000_000_000)
        return [
            UIAction(
                title: "Start Recording", subtitle: Self.recordingLimitNote(plusGate),
                image: UIImage(systemName: "record.circle")
            ) { [weak self] _ in
                self?.startRecording(includingRecent: false)
            },
            UIAction(
                title: "Start Recording from Earlier",
                subtitle: recentSeconds > 0 ? "Includes the last \(recentSeconds) seconds" : "Play a little first",
                image: UIImage(systemName: "gobackward"),
                attributes: recentSeconds > 0 ? [] : .disabled
            ) { [weak self] _ in self?.startRecording(includingRecent: true) },
        ]
    }

    private func startRecording(includingRecent: Bool) {
        guard !finishingRecording, let recordings, recordings.recordedNanoseconds == nil else { return }
        do {
            try recordings.start(
                includingRecent: includingRecent, limitNanoseconds: plusOwnership.recordingLimitNanoseconds,
                onFailure: recordingFailureHandler()
            )
        } catch {
            showTransientMessage("Couldn’t start recording. Free up space on your iPhone, then try again.", stays: true)
            return
        }
        // The new recording takes the saved one's place in the logo without shrinking in between.
        savedRecording = nil
        beginRecordingIndicator()
    }

    private func recordingFailureHandler() -> @Sendable () -> Void {
        { [weak self] in
            DispatchQueue.main.async {
                self?.showTransientMessage("Couldn’t keep recording. Free up space on your iPhone. What was recorded so far is kept when you stop.", stays: true)
            }
        }
    }

    private func beginRecordingIndicator() {
        updatePauseCapture()
        updateRecordingIndicator()
        recordingIndicatorTimer?.invalidate()
        recordingIndicatorTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateRecordingIndicator() }
        }
    }

    private func stopRecording(atLimit: Bool = false) {
        guard !finishingRecording, let recordings, recordings.recordedNanoseconds != nil else { return }
        finishingRecording = true
        updatePauseCapture()
        // Where Captures can open over the game, the logo keeps the recording's place while it
        // saves and then offers View there, rather than a banner squeezed beside the picture.
        if makeCapturesView != nil {
            savedRecording = GameMenuActivity(kind: .recordingSaving, text: "Saving…", shortText: "Saving…", spokenText: "Saving recording")
        }
        endRecordingIndicator()
        recordings.stop { [weak self] outcome in
            MainActor.assumeIsolated {
                self?.finishingRecording = false
                self?.updatePauseCapture()
                self?.showRecordingOutcome(outcome, atLimit: atLimit)
            }
        }
    }

    private func updateRecordingIndicator() {
        guard let recordings, recordings.recordedNanoseconds != nil else {
            endRecordingIndicator()
            return
        }
        if recordings.reachedLimit { return stopRecording(atLimit: true) }
        updateMenuActivity()
    }

    private var plusGate: PlusGate { (plus ?? .fixed(ownsPlus: false)).gate }
    private var plusOwnership: PlusOwnership { (plus ?? .fixed(ownsPlus: false)).ownership }

    /// Says how long a recording can run when there's a limit, so it doesn't come as a surprise.
    static func recordingLimitNote(_ gate: PlusGate) -> String? {
        guard let limit = gate.recordingLimitNanoseconds else { return nil }
        return "Up to \(recordingTime(limit)) without Plus"
    }

    private func endRecordingIndicator() {
        recordingIndicatorTimer?.invalidate()
        recordingIndicatorTimer = nil
        updateMenuActivity()
    }

    /// The logo shows the recording first, then the screenshot and printer, with a count of whatever else is
    /// going on. It grows into the space beside it when an activity appears and shrinks back
    /// when the last one ends.
    private func updateMenuActivity() {
        guard let logo = menuButtons.first else { return }
        let shown = currentMenuActivity()
        let changesSize = (shown == nil) != (logo.activity == nil)
        logo.show(shown) { [self] in
            if changesSize { placeMenuButtons(for: touchControls.layout) }
        }
        timeConfirmation(logo.isMenuActive ? nil : logo.activity)
    }

    private func currentMenuActivity() -> GameMenuActivity? {
        var activities: [GameMenuActivity] = []
        if recordingIndicatorTimer != nil, let recorded = recordings?.recordedNanoseconds {
            let time = Self.recordingTime(recorded)
            activities.append(GameMenuActivity(kind: .recording, text: time, shortText: time, spokenText: "Recording, \(time)"))
        }
        if let savedRecording { activities.append(savedRecording) }
        if savedScreenshot != nil {
            activities.append(GameMenuActivity(kind: .screenshotSaved, text: "Screenshot saved", shortText: "Saved",
                                               spokenText: "Screenshot saved."))
        }
        switch printerStatus.state {
        case .hidden: break
        case .working(let text, let page):
            activities.append(GameMenuActivity(kind: .printing, text: text, shortText: page.map { "Page \($0)" } ?? "Printing",
                                               spokenText: text))
        case .ready:
            activities.append(GameMenuActivity(kind: .printReady, text: "Print ready", shortText: "Ready", spokenText: "Print ready"))
        }
        if let linkedGames {
            let game = linkedGames.showsFirst ? "Game 1" : "Game 2"
            activities.append(GameMenuActivity(kind: .linked, text: game, shortText: game,
                                               spokenText: "Linked, showing \(linkedGames.shownName)"))
        }
        if let nearbyLink {
            activities.append(GameMenuActivity(
                kind: .linkedNearby, text: nearbyLink.isQuiet ? "Waiting…" : "Linked", shortText: nearbyLink.isQuiet ? "Waiting…" : "Linked",
                spokenText: nearbyLink.isQuiet ? "Waiting for the other iPhone" : "Linked to a nearby iPhone"
            ))
        }
        if let linkLoss { activities.append(linkLoss) }
        if isFastForwarding {
            let speed = fastForwardSpeed.displayName
            activities.append(GameMenuActivity(
                kind: .fastForward, text: "\(speed) speed", shortText: fastForwardSpeed == .unlimited ? "Fast" : speed,
                spokenText: "Fast Forward, \(speed)"
            ))
        } else if let slowMotion {
            let speed = slowMotion.displayName
            activities.append(GameMenuActivity(kind: .slowMotion, text: "\(speed) speed", shortText: speed, spokenText: "Slow Motion, \(speed)"))
        }
        var shown = activities.first
        shown?.others = activities.count - 1
        return shown
    }

    private func performMenuActivityAction(_ kind: GameMenuActivity.Kind) {
        switch kind {
        case .recording: stopRecording()
        case .recordingSaved:
            clearSavedRecording()
            showCaptures()
        case .screenshotSaved:
            guard let savedScreenshot, presentedViewController == nil else { return }
            self.savedScreenshot = nil
            updateMenuActivity()
            shareScreenshot(savedScreenshot.png, takenAt: savedScreenshot.takenAt)
        case .printReady: showPrinterPrints()
        case .linked: finish(.switchGames)
        case .recordingSaving, .printing, .linkedNearby, .linkLost, .fastForward, .slowMotion: break
        }
    }

    /// Minutes and seconds of emulated time.
    static func recordingTime(_ nanoseconds: UInt64) -> String {
        let seconds = Int(nanoseconds / 1_000_000_000)
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    static func recordingMessage(_ outcome: GameplayRecordings.Outcome, atLimit: Bool = false) -> String {
        switch outcome {
        case .kept(let message) where atLimit:
            "Recording stopped at \(recordingTime(PlusGate.freeRecordingNanoseconds)). " + message
        case .kept(let message): message
        case .empty: "Nothing was recorded. Play for a moment before stopping."
        case .failed: "Couldn’t keep the recording. Free up space on your iPhone and record again."
        }
    }

    /// Shows the camera in use, which stays chosen while access is off.
    private func makeSunlightMenu() -> UIMenu {
        let current = Self.rememberedSunlight()
        let choices = Sunlight.allCases.reversed().map { sunlight in
            UIAction(title: sunlight.displayName, state: sunlight == current ? .on : .off) { [weak self] _ in
                self?.chooseSunlight(sunlight)
            }
        }
        return UIMenu(
            title: "Sunlight", subtitle: current.displayName,
            image: UIImage(systemName: "sun.max"), options: .singleSelection, children: choices
        )
    }

    static let sunlightKey = "sunlightLevel"

    /// The last level chosen, in whichever game.
    private static func rememberedSunlight() -> Sunlight {
        (UserDefaults.standard.object(forKey: sunlightKey) as? Int).map(Sunlight.init(level:)) ?? .defaultValue
    }

    func chooseSunlight(_ sunlight: Sunlight) {
        UserDefaults.standard.set(sunlight.level, forKey: Self.sunlightKey)
        setSunlight(sunlight)
    }

    private func setSunlight(_ sunlight: Sunlight) {
        do {
            try runtime.setSunlight(sunlight)
        } catch {
            showTransientMessage("Couldn’t set the sunlight: \(error.localizedDescription)")
        }
    }

    private func makeCameraMenu() -> UIMenu {
        let choices = GameBoyCamera.allCases.map { choice in
            UIAction(title: choice.menuTitle, state: cameraChoice == choice ? .on : .off) { [weak self] _ in
                self?.chooseCamera(choice)
            }
        }
        return UIMenu(
            title: "Game Boy Camera", subtitle: cameraChoice.menuTitle,
            image: UIImage(systemName: "camera.fill"), options: .singleSelection, children: choices
        )
    }

    /// Lasts until the game closes; the setting decides the next launch. Choosing the current
    /// camera again retries it, after access was turned on or it failed.
    func chooseCamera(_ choice: GameBoyCamera) {
        cameraChoice = choice
        selectCamera()
    }

    /// Applies the Game Boy Camera setting when Settings changes it. Each update repeats the
    /// setting, which leaves the game menu's choice alone.
    func applyCameraSetting(_ setting: GameBoyCamera) {
        guard setting != cameraSetting else { return }
        cameraSetting = setting
        chooseCamera(setting)
    }

    private func selectCamera() {
        guard runtime.hasCamera, !stopped, !halted else { return }
        camera.select(cameraChoice.position)
        try? driver.clearCameraFrame()
    }

    private func updateScreenAwake() {
        let awake = driver.isRunning && !stopped && !halted
        // These read the motion sensor exactly while the game runs too.
        motion?.setActive(awake)
        guard awake != keepsScreenAwake else { return }
        keepsScreenAwake = awake
        setsScreenAwake(awake)
    }

    private func updateCameraCapture() {
        motion?.setOrientation(viewIfLoaded?.window?.windowScene?.interfaceOrientation ?? .portrait)
        let angle: Double
        switch viewIfLoaded?.window?.windowScene?.interfaceOrientation {
        case .landscapeLeft: angle = 0
        case .landscapeRight: angle = 180
        case .portraitUpsideDown: angle = 270
        default: angle = 90
        }
        camera.setRunning(driver.isRunning && !stopped && !halted, rotationAngle: angle)
    }

    /// The game's own picture, or with `withBorder`, the Super Game Boy border around it too.
    private func currentFramePNG(withBorder: Bool = false) throws -> Data {
        pauseGameplay()
        guard let frame = runtime.currentFrame else { throw PNGFrameEncoder.EncodingError.unreadableFrame }
        return try PNGFrameEncoder().encode(withBorder ? frame.asShown : frame)
    }

    /// Keeps the picture at the game's own size and offers to share it.
    func takeScreenshot() {
        guard presentedViewController == nil else { return }
        let png: Data
        do {
            png = try currentFramePNG(withBorder: true)
        } catch {
            return showTransientMessage("Couldn’t take the screenshot.")
        }
        let takenAt = Date()
        if let screenshots, (try? screenshots.keep(png)) != nil {
            savedScreenshot = (png, takenAt)
            UIAccessibility.post(notification: .announcement, argument: "Screenshot saved.")
            if timedCapture == .screenshotSaved { timeConfirmation(nil) }
            updateMenuActivity()
            return
        }
        if savedScreenshot != nil {
            savedScreenshot = nil
            updateMenuActivity()
        }
        // This capture exists only in memory. Keep Share available until it is used or dismissed.
        guard !notices.isHidden else { return shareScreenshot(png, takenAt: takenAt) }
        showTransientMessage("Couldn’t keep the screenshot. You can still share it.", action: (
            title: "Share", image: "square.and.arrow.up", run: { [weak self] in self?.shareScreenshot(png, takenAt: takenAt) }
        ))
    }

    private func shareScreenshot(_ png: Data, takenAt: Date) {
        guard presentedViewController == nil else { return }
        pauseGameplay()
        do {
            let screenshot = try ExportedFile(
                png: SharedScreenshot.enlarge(png),
                filename: CaptureFilename.name(game: gameName, kind: .screenshot, takenAt: takenAt, fileExtension: "png")
            )
            let sheet = UIActivityViewController(activityItems: [screenshot.url], applicationActivities: nil)
            sheet.completionWithItemsHandler = { _, _, _, _ in screenshot.discard() }
            sheet.popoverPresentationController?.sourceView = view
            sheet.popoverPresentationController?.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
            presentsShareSheet(sheet)
        } catch {
            showTransientMessage("Couldn’t share the screenshot.")
        }
    }

    func useCurrentFrameAsArtwork() {
        guard presentedViewController == nil, let target = artworkTarget else { return }
        do {
            let png = try currentFramePNG()
            if try target.hasArtwork() {
                let alert = UIAlertController(
                    title: "Replace Artwork?",
                    message: "Use the current frame as this Game's artwork? Its existing artwork will be removed.",
                    preferredStyle: .alert
                )
                alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
                alert.addAction(UIAlertAction(title: "Replace", style: .destructive) { [weak self] _ in
                    self?.setArtwork(png, target: target)
                })
                present(alert, animated: true)
            } else {
                setArtwork(png, target: target)
            }
        } catch {
            showTransientMessage("Could not capture the artwork.")
        }
    }

    private func setArtwork(_ png: Data, target: GameplayArtworkTarget) {
        do {
            try target.set(png)
            showTransientMessage("Artwork updated.")
        } catch {
            showTransientMessage("Could not update the artwork.")
        }
    }

    /// The buttons at the top of the game menu. Fast Forward and Quick Save play on; a loaded state waits
    /// for Resume. Quick Play has no states, so its Quick Save and Quick Load are disabled.
    private func makeQuickControls(canSave: Bool, quick: SaveState?) -> UIMenu {
        Self.buttonRow([
            UIAction(
                // "Fast Forward" is too wide for a third of the row and would be hyphenated.
                title: fastForwardSpeed == .unlimited ? "Unlimited" : "\(fastForwardSpeed.displayName) Speed",
                image: UIImage(systemName: "forward.fill"),
                attributes: nearbyLink == nil ? [] : .disabled,
                state: fastForward ? .on : .off
            ) { [weak self] _ in
                self?.toggleFastForward()
                self?.resumeTapped()
            },
            UIAction(
                title: "Quick Save",
                image: UIImage(systemName: "tray.and.arrow.down"),
                attributes: canSave ? [] : .disabled
            ) { [weak self] _ in
                self?.saveState(quick: true, resumes: true)
            },
            UIAction(
                title: "Quick Load",
                image: UIImage(systemName: "tray.and.arrow.up"),
                attributes: quick == nil ? .disabled : []
            ) { [weak self] _ in
                if let quick { self?.loadState(quick) }
            },
        ])
    }

    /// Leaves the paused game, or goes back to it. Restart, which asks first, keeps Close Game and
    /// Resume apart.
    private func makeExitControls() -> UIMenu {
        Self.buttonRow([
            UIAction(title: "Close Game", image: UIImage(systemName: "xmark")) { [weak self] _ in
                self?.finishFromMenu(.close)
            },
            UIAction(
                title: "Restart", image: UIImage(systemName: "arrow.counterclockwise"),
                attributes: nearbyLink == nil ? [] : .disabled
            ) { [weak self] _ in
                self?.restartTapped()
            },
            UIAction(title: "Resume", image: UIImage(systemName: "play.fill")) { [weak self] _ in
                self?.resumeTapped()
            },
        ])
    }

    /// Buttons side by side with a word under each, which the system does for three at most.
    private static func buttonRow(_ actions: [UIAction]) -> UIMenu {
        let row = UIMenu(options: .displayInline, children: actions)
        row.preferredElementSize = .medium
        return row
    }

    /// The game's save states, or nil where it has none: in Quick Play and while linked.
    private var playableStates: (any SaveStateRuntime)? {
        nearbyLink == nil ? runtime as? any SaveStateRuntime : nil
    }

    private static func quickState(in saved: [SaveState]) -> SaveState? {
        saved.first { $0.kind == .quick }
    }

    /// The speeds the game can run at, slowest first; choosing one plays on. Without Plus, Slow Motion and
    /// Rewind are one row each. With it, Rewind is a button on the paused game.
    private func makeSpeedMenu() -> UIMenuElement {
        let title = "Speed", image = "gauge.with.dots.needle.50percent"
        guard nearbyLink == nil else { return Self.offWhileLinked(title, image: image) }
        let gate = plusGate, needsPlus = gate.isLocked(true)
        let slowed = needsPlus ? [] : SlowMotionSpeed.allCases.map { speed in
            UIAction(
                title: speed.displayName, subtitle: isLinked ? Self.offWhileLinkedNote : nil,
                attributes: isLinked ? .disabled : [], state: speed == slowMotion ? .on : .off
            ) { [weak self] _ in
                self?.chooseSlowMotion(speed)
                self?.resumeTapped()
            }
        }
        let normal = UIAction(title: "Normal", state: slowMotion == nil && !fastForward ? .on : .off) { [weak self] _ in
            self?.returnToNormalSpeed()
            self?.resumeTapped()
        }
        let fast = UIAction(
            title: "Fast Forward (\(fastForwardSpeed.displayName))", state: fastForward ? .on : .off
        ) { [weak self] _ in
            guard let self else { return }
            if !self.fastForward { self.toggleFastForward() }
            self.resumeTapped()
        }
        var children: [UIMenuElement] = [UIMenu(options: [.displayInline, .singleSelection], children: slowed + [normal, fast])]
        if plus != nil, needsPlus, !isLinked {
            children.append(UIMenu(options: .displayInline, children: [
                UIAction(title: gate.label("Slow Motion", needsPlus: true), image: UIImage(systemName: "tortoise.fill")) { [weak self] _ in
                    self?.openPlus(for: .slowMotion)
                },
                UIAction(title: gate.label("Rewind", needsPlus: true), image: UIImage(systemName: "backward.fill")) { [weak self] _ in
                    self?.openPlus(for: .rewind)
                },
            ]))
        }
        return UIMenu(
            title: title, subtitle: slowMotion?.displayName ?? (fastForward ? fastForwardSpeed.displayName : nil),
            image: UIImage(systemName: image), children: children
        )
    }

    private func makeStatesMenu(_ states: any SaveStateRuntime, saved: [SaveState]) -> UIMenu {
        let formatter = DateFormatter()
        formatter.dateStyle = .short
        formatter.timeStyle = .medium
        let saveNew = UIAction(
            title: "Save New State", image: UIImage(systemName: "plus")
        ) { [weak self] _ in self?.saveState() }
        var saves: [UIMenuElement] = [saveNew]
        if saveStateSlots != .off {
            let slots = (1...saveStateSlots.rawValue).map { slot in
                let state = saved.first { $0.slot == slot }
                let save = UIAction(title: "Save to Slot \(slot)") { [weak self] _ in
                    self?.saveState(slot: slot)
                }
                let load = UIAction(title: "Load Slot \(slot)", attributes: state == nil ? .disabled : []) { [weak self] _ in
                    if let state { self?.loadState(state) }
                }
                return UIMenu(
                    title: "Slot \(slot)",
                    subtitle: state.map { formatter.string(from: $0.createdAt) } ?? "Empty",
                    image: state?.isPinned == true ? UIImage(systemName: "pin.fill") : nil,
                    children: [save, load]
                )
            }
            saves.append(UIMenu(title: "Slots", children: slots))
        }
        let loads = saved.filter { state in
            guard let slot = state.slot else { return true }
            return slot > saveStateSlots.rawValue
        }.map { state in
            UIAction(
                title: state.displayName,
                subtitle: [state.isPinned ? "Pinned" : nil, state.timingNote, formatter.string(from: state.createdAt)]
                    .compactMap { $0 }.joined(separator: " · "),
                image: states.thumbnailData(for: state).flatMap { Self.menuThumbnail($0) }
            ) { [weak self] _ in self?.loadState(state) }
        }
        return UIMenu(
            title: "States",
            image: UIImage(systemName: "square.stack"),
            children: [UIMenu(options: .displayInline, children: saves)] + loads
        )
    }

    /// A state's thumbnail at menu-icon size, with the pixels kept sharp.
    private static func menuThumbnail(_ data: Data) -> UIImage? {
        guard let image = UIImage(data: data) else { return nil }
        let size = CGSize(width: 40, height: 36)
        return UIGraphicsImageRenderer(size: size).image { context in
            context.cgContext.interpolationQuality = .none
            image.draw(in: CGRect(origin: .zero, size: size))
        }
    }

    /// `resumes` plays on once the state is saved.
    private func saveState(quick: Bool = false, slot: Int? = nil, resumes: Bool = false) {
        guard runtime is any SaveStateRuntime else { return }
        holdFrames()
        if !quick, slot == nil, nameNewStates {
            let alert = UIAlertController(title: "Name This State", message: nil, preferredStyle: .alert)
            alert.addTextField { $0.placeholder = "Save State" }
            alert.addAction(UIAlertAction(title: "Save", style: .default) { [weak self, weak alert] _ in
                let name = alert?.textFields?.first?.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                self?.finishSavingState(label: name.isEmpty ? nil : name)
            })
            alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { [weak self] _ in self?.releaseFrames() })
            present(alert, animated: true)
        } else {
            finishSavingState(quick: quick, slot: slot, resumes: resumes)
        }
    }

    private func finishSavingState(quick: Bool = false, slot: Int? = nil, label: String? = nil, resumes: Bool = false) {
        defer { releaseFrames() }
        guard let states = runtime as? any SaveStateRuntime else { return }
        do {
            if let slot {
                _ = try states.saveSlotState(slot: slot)
                showTransientMessage("Saved to Slot \(slot).")
            } else {
                _ = try quick ? states.saveQuickState() : states.saveManualState(label: label)
                showTransientMessage("State saved.")
            }
            if resumes { resumeTapped() }
        } catch {
            showTransientMessage("Couldn’t save the state: \(error)")
        }
    }

    /// Names the hardware a state needs when it was made on another kind.
    static func stateLoadFailure(_ error: any Error) -> String {
        if let needs = error as? StateNeedsOtherHardware, let reason = needs.errorDescription {
            return "Couldn’t load that state. \(reason)"
        }
        return "Couldn’t load that state: \(error)"
    }

    /// A state carries the game save from when it was made, so loading one older than the
    /// current save asks first and keeps the newer save as a copy. Frames stay stopped from the
    /// check until the state is loaded or the player cancels, so the game can't save in between.
    private func loadState(_ state: SaveState) {
        guard let states = runtime as? any SaveStateRuntime else { return }
        // Before asking about the save, since a state from other hardware won't load either way.
        if let family = states.hardwareFamilyNeeded(for: state) {
            showTransientMessage(Self.stateLoadFailure(StateNeedsOtherHardware(family: family)))
            return
        }
        holdFrames()
        do {
            guard try states.loadingWouldRollBackSave(state) else {
                load(state, keepingCopy: false)
                releaseFrames()
                return
            }
        } catch {
            releaseFrames()
            showTransientMessage(Self.stateLoadFailure(error))
            return
        }
        askToLoadOlderState(state)
    }

    /// Asks before loading a state older than the save, with frames held until the answer.
    private func askToLoadOlderState(_ state: SaveState) {
        let alert = UIAlertController(
            title: OlderStateQuestion.title, message: OlderStateQuestion.message, preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { [weak self] _ in
            self?.releaseFrames()
        })
        alert.addAction(UIAlertAction(title: OlderStateQuestion.load, style: .default) { [weak self] _ in
            self?.load(state, keepingCopy: true)
            self?.releaseFrames()
        })
        present(alert, animated: true)
    }

    /// Loads the state while frames are stopped and says so, along with `note`.
    private func load(_ state: SaveState, keepingCopy: Bool, note: String? = nil) {
        guard let states = runtime as? any SaveStateRuntime else { return }
        do {
            gameJumped()
            var message = "State loaded."
            if !keepingCopy {
                try states.loadState(state)
            } else if try states.loadStateKeepingCopy(state) != nil {
                message = "State loaded. The newer save was kept as a copy."
            }
            showLoadedPicture()
            offerUndo([message, note].compactMap { $0 }.joined(separator: " "))
        } catch {
            showTransientMessage([Self.stateLoadFailure(error), note].compactMap { $0 }.joined(separator: " "))
        }
    }

    /// Loads the state the game was opened to play from, before its first frame. Undo then goes to
    /// where the game would have started. The player is asked here only when the save turned out
    /// newer than it was when they chose the state, and then not until the screen is up.
    private func loadLaunchState(note: String?) {
        guard let launchState, let states = runtime as? any SaveStateRuntime else {
            if let note { showTransientMessage(note) }
            return
        }
        do {
            if let family = states.hardwareFamilyNeeded(for: launchState.state) { throw StateNeedsOtherHardware(family: family) }
            let rollsBack = try states.loadingWouldRollBackSave(launchState.state)
            guard !rollsBack || launchState.replacesNewerSave else {
                stateToAskAbout = launchState.state
                pauseReasons.holds += 1
                if let note { showTransientMessage(note) }
                return
            }
            load(launchState.state, keepingCopy: rollsBack, note: note)
        } catch {
            showTransientMessage([Self.stateLoadFailure(error), note].compactMap { $0 }.joined(separator: " "))
        }
    }

    /// Says that a state was loaded, with a way back to where the game was.
    private func offerUndo(_ message: String) {
        showTransientMessage(message, seconds: 8, action: (title: "Undo", image: "arrow.uturn.backward", run: { [weak self] in
            self?.undoLoadingState()
        }))
        undoNotice = briefNotice
    }

    private func undoLoadingState() {
        guard !halted, let states = runtime as? any SaveStateRuntime else { return }
        holdFrames()
        defer { releaseFrames() }
        do {
            gameJumped()
            try states.undoLoadingState()
            showLoadedPicture()
            showTransientMessage("Back to where you were.")
        } catch {
            showTransientMessage("Couldn’t go back: \(error)")
        }
    }

    private func configureRuntimeLoop() {
        if runtime.supportsPrinter {
            let feed = printerFeed
            let prints = self.prints
            // Made here rather than in the frame callback, which can't hand `self` to another closure.
            let keepFailed: @Sendable () -> Void = { [weak self] in
                DispatchQueue.main.async {
                    self?.showTransientMessage("Couldn’t keep this print in Captures. Save or share it to keep a copy.")
                }
            }
            driver.onPrinterOutput = { [weak self] outputs in
                // Only the driver queue feeds paper, so nothing changes the slips between reads.
                let before = feed.slips
                defer { prints?.keep(GameplayPrinterFeed.changes(from: before, to: feed.slips), onFailure: keepFailed) }
                do {
                    try feed.receive(outputs)
                    DispatchQueue.main.async {
                        self?.printerStatus.printReceived(pages: outputs.count)
                    }
                } catch {
                    DispatchQueue.main.async {
                        self?.showTransientMessage("This print is too long. Earlier prints are still available.")
                    }
                }
            }
            let log = printerLog
            driver.onPrinterEvents = { [weak self] events in
                guard let problem = log.append(events) else { return }
                DispatchQueue.main.async { self?.announcePrinterProblem(problem) }
            }
            driver.onPrinterActivity = { [weak self] activity in
                DispatchQueue.main.async { self?.printerStatus.showActivity(activity) }
            }
            driver.onPrinterError = { [weak self] _ in
                DispatchQueue.main.async { self?.showTransientMessage("The printer could not keep every page. Try printing again.") }
            }
        }
        driver.onFrame = { [weak self] frame in
            DispatchQueue.main.async {
                guard let self, let renderer = self.renderer else { return }
                renderer.submit(frame, to: self.metalView)
                self.reportFirstFrame()
            }
        }
        driver.onAudio = { [weak self] samples in
            self?.audio.enqueue(samples)
        }
        driver.onRumble = { [weak self] amplitude in
            DispatchQueue.main.async { self?.rumble.route(amplitude: amplitude) }
        }
        driver.onControllerColors = { [weak self] colors in
            DispatchQueue.main.async {
                self?.touchControls.wear(colors)
                self?.rememberedColors?.remember(colors)
            }
        }
        driver.onRewindStarted = { [audio] in audio.clearBuffer() }
        let feed = printerFeed
        driver.onRewound = { feed.endRoll() }
        driver.onRewind = { [weak self] progress in
            DispatchQueue.main.async { self?.showRewind(progress) }
        }
        driver.onRewindKeptSave = { [weak self] name in
            DispatchQueue.main.async {
                self?.showTransientMessage("You went back past a save. The newer one is kept on the game’s page as “\(name)”.", seconds: 6)
            }
        }
        driver.onRewindError = { [weak self] _ in
            DispatchQueue.main.async {
                self?.showLoadedPicture()
                self?.showTransientMessage("Couldn’t rewind, because the game’s save couldn’t be kept first. Free up space on your iPhone, then try again.", stays: true)
            }
        }
        driver.onError = { [weak self] error in
            DispatchQueue.main.async { self?.presentRuntimeError(error) }
        }
        driver.onMigrationReady = { [weak self] in
            DispatchQueue.main.async {
                self?.showTransientMessage("Your old progress can carry over now. Close the game to move it. The variables both builds share are replaced by the old values then.")
            }
        }
        driver.onSaveError = { [weak self] _ in
            DispatchQueue.main.async {
                self?.showTransientMessage("Couldn’t save the game. Free up space on your iPhone; it will keep trying.", stays: true)
            }
        }
    }

    /// Quick Play's primary metric (docs/product.md): time from starting the launch to the first
    /// frame handed to Metal. The device checklist records this figure.
    private func reportFirstFrame() {
        guard let start = firstFrameClock else { return }
        firstFrameClock = nil
        let milliseconds = (DispatchTime.now().uptimeNanoseconds &- start) / 1_000_000
        Logger(subsystem: "Gameplay", category: "QuickPlay").notice("First frame after \(milliseconds) ms")
        showTransientMessage("First frame in \(milliseconds) ms")
    }

    private func configureInput() {
        touchControls.style = effectiveControlStyle
        touchControls.console = console
        touchControls.scaling = screenScaling
        touchControls.customLayouts = playedLayouts
        touchControls.theme = controllerTheme
        touchControls.pictureOpensMenu = tapGameForMenu
        touchControls.onInputChanged = { [weak self] touchInput in
            guard let self else { return }
            // A fresh press of a button other than the D-pad on the exposed Resume overlay resumes, as a
            // controller's does, and never reaches the game as the press that resumed it.
            let resume = self.touchResumeInput.update(touchInput, canResume: self.canResumeFromButtons)
            self.input.setTouch(resume.input)
            if resume.shouldResume { self.resumeTapped() }
        }
        touchControls.onLayoutChanged = { [weak self] layout in self?.applyLayout(layout) }
        controllerMonitor.onMenuChanged = { [weak self] pressed in
            self?.controllerMenuChanged(pressed)
        }
        controllerMonitor.onAuxiliaryButtonPressed = { [weak self] in
            guard let self, self.canResumeFromButtons else { return }
            self.resumeTapped()
        }
        controllerMonitor.onLeftTriggerChanged = { [weak self] pressed in self?.leftTriggerChanged(pressed) }
        controllerMonitor.onShortcutButtonChanged = { [weak self] button, pressed in
            self?.shortcutButtonChanged(button, pressed: pressed)
        }
        controllerMonitor.onInputChanged = { [weak self] controllerInput in
            guard let self else { return }
            let resume = self.controllerResumeInput.update(controllerInput, canResume: self.canResumeFromButtons)
            self.input.setController(resume.input)
            if resume.shouldResume { self.resumeTapped() }
            self.shouldersChanged(left: resume.input.l, right: resume.input.r)
            if self.touchControlsRevealed, controllerInput != EmulatorInputState() {
                self.touchControlsRevealed = false
                self.updateTouchControls(controllerConnected: true)
            }
        }
        controllerMonitor.onConnectionChanged = { [weak self] connected in
            guard let self else { return }
            self.touchControlsRevealed = false
            self.updateControlStyle()
            self.updateTouchControls(controllerConnected: connected)
            self.rumble.setController(self.controllerMonitor.activeController)
        }
        controllerMonitor.onUnexpectedDisconnect = { [weak self] in
            guard let self else { return }
            // Apple's guidance: losing the controller mid-game pauses it, so play waits for the
            // player to pick up the phone or reconnect.
            self.pauseGameplay()
            self.touchControlsRevealed = false
            self.updateTouchControls(controllerConnected: false)
            self.input.resetController()
            self.showTransientMessage("Controller disconnected. Game paused.")
        }

        updateTouchControls(controllerConnected: controllerMonitor.isConnected)
        rumble.setController(controllerMonitor.activeController)
    }

    func controllerMenuChanged(_ pressed: Bool) {
        let action = controllerMenuButton.update(isPressed: pressed, menuIsOpen: isGameMenuOpen)
        guard let action, !stopped, !halted, !coveredBySheet, layoutEditor == nil else { return }
        touchControlsRevealed = false
        updateTouchControls(controllerConnected: controllerMonitor.isConnected)
        if action == .open, canResumeFromButtons {
            resumeTapped()
            return
        }
        switch action {
        case .open:
            guard presentedViewController == nil, let button = menuButtons.first else { return }
            button.performPrimaryAction()
        case .closeAndResume:
            for button in menuButtons where button.isMenuPresented {
                button.contextMenuInteraction?.dismissMenu()
            }
            resumeTapped()
        }
    }

    /// Whether a button press, from a controller or the on-screen controls, may resume the game.
    private var canResumeFromButtons: Bool { pauseReasons.showsPausedOverlay && isExposed }

    /// Whether the game or its paused overlay is on screen with nothing over it, so held buttons and
    /// shortcuts reach it.
    private var isExposed: Bool {
        !pauseReasons.inactive && pauseReasons.holds == 0
            && !coveredBySheet && layoutEditor == nil && !isGameMenuOpen && presentedViewController == nil
            && !stopped && !halted
    }

    // MARK: Controller shortcuts

    /// The shoulders as shortcut buttons, where the game has no L and R. A press that resumed the
    /// game never arrives.
    private func shouldersChanged(left: Bool, right: Bool) {
        guard console != .gameBoyAdvance else { return }
        for (button, pressed) in [(ControllerShortcutButton.leftShoulder, left), (.rightShoulder, right)]
        where pressed != heldShoulders.contains(button) {
            if pressed { heldShoulders.insert(button) } else { heldShoulders.remove(button) }
            shortcutButtonChanged(button, pressed: pressed)
        }
    }

    /// Runs the button's shortcut in a running game. On the paused overlay it resumes instead, as any
    /// other button does.
    func shortcutButtonChanged(_ button: ControllerShortcutButton, pressed: Bool) {
        guard pressed else {
            if fastForwardHolds.remove(button) != nil, fastForwardHolds.isEmpty { applyEmulationSpeed() }
            return
        }
        guard !canResumeFromButtons else { return resumeTapped() }
        guard isExposed, rewindHolds.isEmpty else { return }
        switch controllerShortcuts.action(for: button, on: console) {
        case .none: break
        case .holdFastForward, .fastForward:
            guard nearbyLink == nil else { return showTransientMessage("Unplug the link cable to use Fast Forward.") }
            guard controllerShortcuts[button] == .holdFastForward else { return toggleFastForward() }
            fastForwardHolds.insert(button)
            applyEmulationSpeed()
        case .quickSave, .quickLoad:
            guard !isLinked else { return showTransientMessage("Unplug the link cable to use states.") }
            guard let states = playableStates else { return showTransientMessage("Add to Library to save states.") }
            guard controllerShortcuts[button] == .quickLoad else { return saveState(quick: true) }
            do {
                guard let quick = Self.quickState(in: try states.saveStates()) else {
                    return showTransientMessage("There’s no Quick Save to load.")
                }
                loadState(quick)
            } catch {
                showTransientMessage(Self.stateLoadFailure(error))
            }
        }
    }

    /// Lets go of every held shortcut, since a button let go while the app is inactive isn't reported.
    private func releaseShortcuts() {
        guard !fastForwardHolds.isEmpty else { return }
        fastForwardHolds.removeAll()
        applyEmulationSpeed()
    }

    private func updateControlStyle() {
        guard touchControls.style != effectiveControlStyle else { return }
        // The layout being edited is going away, as when Playtiles returns once a controller disconnects.
        finishEditingLayout(nil)
        touchControls.cancelInput()
        touchControls.style = effectiveControlStyle
        setNeedsUpdateOfSupportedInterfaceOrientations()
    }

    /// With a controller connected the touch controls hide, unless Settings keeps them or a touch
    /// brought them back. Their haptics follow them, so a controller player feels only rumble. They
    /// show while their layout is edited.
    private func updateTouchControls(controllerConnected: Bool) {
        let shows = !controllerConnected || !hidesTouchControlsWithController || touchControlsRevealed || layoutEditor != nil
        touchControls.showsControls = shows
        touchControls.hapticIntensity = shows ? touchHaptics.intensity : nil
    }

    /// Touches reach this controller only while the touch controls are hidden, since they take
    /// every touch otherwise; the menu buttons take their own.
    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesBegan(touches, with: event)
        guard !touchControls.showsControls else { return }
        touchControlsRevealed = true
        updateTouchControls(controllerConnected: controllerMonitor.isConnected)
    }

    private func applyLayout(_ layout: TouchControlLayout) {
        let screen = layout.screen
        renderer?.screenRect = screen.width > 0
            ? CGRect(x: screen.x, y: screen.y, width: screen.width, height: screen.height)
            : nil
        if screen.width > 0 {
            pausedControlsCenterX?.constant = screen.x + screen.width / 2
            pausedControlsCenterY?.constant = screen.y + screen.height / 2
            rewindBadgeBottom?.constant = screen.y + screen.height - 8
            updatePauseCapture()
            placeNotices(for: layout)
        }
        placeMenuButtons(for: layout)
        layoutEditor?.setNeedsLayout()
        // A paused game draws only when asked, so a new layout redraws the held picture in place.
        metalView.setNeedsDisplay()
    }

    /// The menu buttons sit under the paused overlay and above the touch controls, which pass
    /// touches through with a controller connected, so the logo opens the menu either way.
    /// The logo's area, grown into the free space beside it while it shows an activity, which
    /// needs more room than the wordmark in landscape.
    private func placeMenuButtons(for layout: TouchControlLayout) {
        var areas = layout.menuAreas
        let safe = view.safeAreaLayoutGuide.layoutFrame
        if currentMenuActivity() != nil, !areas.isEmpty,
           let wide = layout.activityArea(width: 200, within: TouchRect(
               x: safe.minX, y: safe.minY, width: safe.width, height: safe.height)) {
            areas[0] = wide
        }
        placeMenuButtons(over: areas)
    }

    private func placeMenuButtons(over areas: [TouchRect]) {
        while menuButtons.count < areas.count {
            let button = GameMenuButton(menu: gameMenu)
            button.menuElements = { [weak self] in self?.prepareGameMenu() ?? [] }
            button.onMenuDismissed = { [weak self] in
                guard let self else { return }
                self.linkLoss = nil
                self.updateMenuActivity()
                guard let exit = self.pendingExit else { return }
                self.pendingExit = nil
                self.finish(exit)
            }
            // Where a menu area overlaps a control, as on narrow screens, the control wins.
            button.yieldsTouch = { [weak self] point in
                guard let self, self.touchControls.showsControls else { return false }
                return !self.touchControls.layout.opensMenu(at: TouchPoint(x: point.x, y: point.y))
            }
            button.onActivityAction = { [weak self] kind in self?.performMenuActivityAction(kind) }
            view.insertSubview(button, aboveSubview: touchControls)
            menuButtons.append(button)
        }
        for (index, button) in menuButtons.enumerated() {
            // A button past the layout's areas is hidden; the button itself holds the change
            // while its menu is open or closing.
            let area = index < areas.count ? areas[index] : nil
            button.place(in: area.map { CGRect(x: $0.x, y: $0.y, width: $0.width, height: $0.height) })
            guard area != nil else { continue }
            // The first area is the logo; VoiceOver finds the menu there, once.
            button.isAccessibilityElement = index == 0
            // The screenshot UI tests wait for this before their own wait.
            button.accessibilityValue = screenshotInputPlayed ? ScreenshotScene.readyMessage : nil
        }
        updateMenuButtonAppearance()
        updateMenuActivity()
    }

    private func updateMenuButtonAppearance() {
        let palette = ControllerPalette.resolve(controllerTheme, for: traitCollection)
        for (index, button) in menuButtons.enumerated() {
            button.configureWordmark(palette: index == 0 ? palette : nil)
        }
    }

    /// Settings changed while the game is open, from its settings sheet. The paused picture redraws
    /// with them, so the player sees each change behind the sheet.
    func applyDisplaySettings(
        controlStyle: TouchControlStyle,
        orientation: ScreenOrientation = .automatic,
        screenScaling: ScreenScaling,
        lcdFilter: DisplayFilter,
        colorCorrection: ColorCorrection = .defaultValue,
        dmgPalette: ScreenPalette = .defaultValue,
        hardware: HardwareModel = .gameBoy,
        advanceColors: AdvanceColors = .gameBoyAdvance,
        frameBlending: FrameBlending,
        buttonBounce: Bool = true,
        audioFilter: AudioFilter = .accurate,
        superGameBoyBorders: Bool = false,
        fastForwardSpeed: FastForwardSpeed = .x2,
        fastForwardAudio: FastForwardAudio = .muted,
        slowMotionAudio: SlowMotionAudio = .muted,
        rewindLength: RewindLength = .defaultValue
    ) {
        if buttonBounce != self.buttonBounce {
            do {
                try runtime.setButtonBounce(buttonBounce)
                self.buttonBounce = buttonBounce
            } catch {
                showTransientMessage("Could not update button bounce: \(error.localizedDescription)")
            }
        }
        if audioFilter != self.audioFilter {
            do {
                try runtime.setAudioFilter(audioFilter)
                self.audioFilter = audioFilter
            } catch {
                showTransientMessage("Could not update the audio filter: \(error.localizedDescription)")
            }
        }
        if superGameBoyBorders != self.superGameBoyBorders {
            do {
                try runtime.setSuperGameBoyBorder(superGameBoyBorders)
                self.superGameBoyBorders = superGameBoyBorders
                // The paused game shows the change behind the settings.
                applyCoreDisplaySettings()
            } catch {
                showTransientMessage("Could not update the border: \(error.localizedDescription)")
            }
        }
        if dmgPalette != self.dmgPalette || hardware != self.hardware {
            self.hardware = hardware
            renderer?.monochromeScreen = MonochromeScreen(hardware: hardware, palette: dmgPalette)
            metalView.setNeedsDisplay()
        }
        if colorCorrection != self.colorCorrection || dmgPalette != self.dmgPalette || advanceColors != self.advanceColors {
            self.colorCorrection = colorCorrection
            self.dmgPalette = dmgPalette
            self.advanceColors = advanceColors
            applyCoreDisplaySettings()
        }
        if orientation != self.orientation {
            self.orientation = orientation
            setNeedsUpdateOfSupportedInterfaceOrientations()
        }
        if fastForwardSpeed != self.fastForwardSpeed || fastForwardAudio != self.fastForwardAudio {
            self.fastForwardSpeed = fastForwardSpeed
            self.fastForwardAudio = fastForwardAudio
            if isFastForwarding { applyEmulationSpeed() }
        }
        if slowMotionAudio != self.slowMotionAudio {
            self.slowMotionAudio = slowMotionAudio
            if slowMotion != nil { applyEmulationSpeed() }
        }
        if rewindLength != self.rewindLength {
            self.rewindLength = rewindLength
            applyRewindLength()
        }
        guard controlStyle != self.controlStyle || screenScaling != self.screenScaling
            || lcdFilter != self.lcdFilter || frameBlending != self.frameBlending else { return }
        self.controlStyle = controlStyle
        self.screenScaling = screenScaling
        self.lcdFilter = lcdFilter
        self.frameBlending = frameBlending
        // The touch controls lay out again and report the new layout, which moves the picture.
        updateControlStyle()
        touchControls.scaling = screenScaling
        renderer?.scaling = screenScaling
        renderer?.lcdFilter = lcdFilter
        renderer?.frameBlending = frameBlending
        metalView.setNeedsDisplay()
    }

    private func toggleFastForward() {
        fastForward.toggle()
        slowMotion = nil
        applyEmulationSpeed()
    }

    /// Slows the game, or opens the Plus screen without Plus.
    func chooseSlowMotion(_ speed: SlowMotionSpeed) {
        guard !plusGate.isLocked(true) else {
            openPlus(for: .slowMotion) { [weak self] in self?.chooseSlowMotion(speed) }
            return
        }
        slowMotion = speed
        fastForward = false
        applyEmulationSpeed()
    }

    func returnToNormalSpeed() {
        guard isFastForwarding || slowMotion != nil else { return }
        fastForward = false
        fastForwardHolds.removeAll()
        slowMotion = nil
        applyEmulationSpeed()
    }

    /// Opens the Plus screen over the paused game, on `feature`. Buying Plus there runs `action`.
    private func openPlus(for feature: PlusRoadmap.Item, then action: @escaping () -> Void = {}) {
        guard presentedViewController == nil, let plus else { return }
        setCoveredBySheet(true)
        let sheet = PrinterSheetController(rootView: PlusView(store: plus, feature: feature, inSheet: true))
        sheet.onClose = { [weak self] in
            self?.setCoveredBySheet(false)
            if plus.isUnlocked { action() }
        }
        present(sheet, animated: true)
    }

    // MARK: Layout editor

    private var playedLayouts: CustomLayouts { plusGate.isLocked(true) ? .init() : customLayouts }

    /// Opens the editor over the paused game, or the Plus screen without Plus.
    func editLayout() {
        guard !plusGate.isLocked(true) else {
            return openPlus(for: .layoutEditor) { [weak self] in self?.editLayout() }
        }
        guard layoutEditor == nil, !stopped, !halted, touchControls.layout.screenMultiples != nil else { return }
        pauseGameplay()
        touchControls.customLayouts = playedLayouts
        let editor = LayoutEditorView(controls: touchControls)
        editor.onFinish = { [weak self] in self?.finishEditingLayout($0) }
        editor.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(editor)
        NSLayoutConstraint.activate([
            editor.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            editor.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            editor.topAnchor.constraint(equalTo: view.topAnchor),
            editor.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        layoutEditor = editor
        updateTouchControls(controllerConnected: controllerMonitor.isConnected)
        applyPauseReasons()
        UIAccessibility.post(notification: .screenChanged, argument: editor)
    }

    /// Saves the changed layouts, or with nil goes back to the ones before. The editor stays open when
    /// saving fails. The game stays paused either way.
    private func finishEditingLayout(_ layouts: CustomLayouts?) {
        guard let editor = layoutEditor else { return }
        if let layouts {
            do {
                try onCustomLayoutsChange?(layouts)
                customLayouts = layouts
            } catch {
                return showTransientMessage("Couldn’t save the layout: \(error.localizedDescription)")
            }
        }
        layoutEditor = nil
        editor.removeFromSuperview()
        touchControls.customLayouts = playedLayouts
        updateTouchControls(controllerConnected: controllerMonitor.isConnected)
        applyPauseReasons()
        UIAccessibility.post(notification: .screenChanged, argument: pausedOverlay)
    }

    // MARK: Rewind

    /// The Rewind Length setting with Plus, and Off without it.
    /// Linked games can't go back, since the game at the other end wouldn't.
    private var activeRewindLength: RewindLength {
        plusOwnership.keepsRewindHistory && !isLinked ? rewindLength : .off
    }

    private func applyRewindLength() {
        do { try runtime.setRewindLength(seconds: activeRewindLength.rawValue) }
        catch { showTransientMessage("Could not update the rewind length: \(error.localizedDescription)") }
        updateRewindButton()
    }

    private func updateRewindButton() {
        rewindButton.isHidden = pausedOverlay.isHidden || activeRewindLength == .off
        updatePauseCapture()
        if rewindButton.isHidden, rewindHolds.isEmpty { hideRewindBadge() }
    }

    override func didReceiveMemoryWarning() {
        super.didReceiveMemoryWarning()
        guard !stopped, !halted else { return }
        try? runtime.shrinkRewindHistory()
    }

    private var canRewind: Bool { activeRewindLength != .off && isExposed }

    private func setRewindHold(_ hold: RewindHold, held: Bool) {
        guard held else {
            guard rewindHolds.remove(hold) != nil, rewindHolds.isEmpty else { return }
            return stopRewinding()
        }
        guard canRewind else { return }
        let starts = rewindHolds.isEmpty
        rewindHolds.insert(hold)
        guard starts else { return }
        lastRewind = nil
        hideRewindBadge()
        for button in [pausedOverlay, pauseCamera, pauseRecord] { button.alpha = 0 }
        rewindsWhilePaused = !driver.isRunning
        driver.setRewinding(true)
        if rewindsWhilePaused { driver.start() }
    }

    /// Lets go of everything held to rewind, so a pause, a resume or a sheet ends the rewind. The
    /// player has to press again to go on rewinding.
    private func cancelRewinding() {
        guard !rewindHolds.isEmpty else { return }
        rewindHolds.removeAll()
        stopRewinding()
    }

    private func stopRewinding() {
        if rewindsWhilePaused { driver.stop() } else { driver.setRewinding(false) }
        for button in [pausedOverlay, pauseCamera, pauseRecord] { button.alpha = 1 }
        hideRewindBadge()
        if let lastRewind {
            UIAccessibility.post(notification: .announcement, argument: RewindBadge.announcement(lastRewind))
        }
    }

    private func hideRewindBadge() {
        rewindHintTimer?.invalidate()
        rewindHintTimer = nil
        rewindBadge.isHidden = true
    }

    /// Says for a moment that Rewind has to be held.
    func showRewindHint() {
        guard rewindHolds.isEmpty, !rewindButton.isHidden else { return }
        rewindBadge.showHint()
        rewindBadge.isHidden = false
        rewindHintTimer?.invalidate()
        rewindHintTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.hideRewindBadge() }
        }
    }

    private func showRewind(_ progress: RewindProgress) {
        if let frame = progress.frame { renderer?.submit(frame, to: metalView, replacesHistory: true) }
        guard !rewindHolds.isEmpty else { return }
        lastRewind = progress
        rewindBadge.show(progress)
        rewindBadge.isHidden = false
    }

    /// The left trigger rewinds while it's held. With rewind off it resumes a paused game, as any
    /// button the game doesn't use does.
    func leftTriggerChanged(_ pressed: Bool) {
        if pressed, activeRewindLength == .off {
            if canResumeFromButtons { resumeTapped() }
            return
        }
        setRewindHold(.trigger, held: pressed)
    }

    @objc private func pictureHeld(_ recognizer: UILongPressGestureRecognizer) {
        switch recognizer.state {
        case .began: setRewindHold(.picture, held: true)
        case .ended, .cancelled, .failed: setRewindHold(.picture, held: false)
        default: break
        }
    }

    /// Whether holding here rewinds. Tap Game for Menu gives the picture to the menu instead.
    func holdRewinds(at point: CGPoint) -> Bool {
        holdGameToRewind && !tapGameForMenu && activeRewindLength != .off && gamePictureFrame.contains(point)
            && !(touchControls.showsControls && touchControls.layout.isOnControl(TouchPoint(x: point.x, y: point.y)))
    }

    /// A paused game draws no frame of its own, so a state loaded under the menu or the paused
    /// overlay would keep showing the picture from before it. Applying the display settings again
    /// draws the loaded state's picture without advancing the game.
    private func showLoadedPicture() {
        applyCoreDisplaySettings()
    }

    private func applyCoreDisplaySettings() {
        do {
            if let frame = try runtime.setDisplaySettings(
                colorCorrection: colorCorrection, dmgPalette: dmgPalette, advanceColors: advanceColors
            ) {
                renderer?.submit(frame, to: metalView, replacesHistory: true)
            }
        } catch {
            showTransientMessage("Could not update the picture: \(error.localizedDescription)")
        }
    }

    /// Sets the game's speed and what its sound does at that speed.
    private func applyEmulationSpeed() {
        let speed: EmulationSpeed = if isFastForwarding {
            fastForwardSpeed.multiplier.map { .multiplier($0) } ?? .unlimited
        } else {
            slowMotion.map { .multiplier($0.rawValue) } ?? .normal
        }
        driver.setSpeed(speed)
        audio.setSpeed(speed, soundFollows: isFastForwarding ? fastForwardAudio == .accelerated : slowMotionAudio == .slowed)
        updateMenuActivity()
    }

    /// Follows this game's own scene, so another window's changes don't pause or resume it.
    private func observeLifecycle() {
        let names: [Notification.Name] = [
            UIScene.willDeactivateNotification,
            UIScene.didEnterBackgroundNotification,
            UIScene.didActivateNotification,
        ]
        for name in names {
            lifecycleObservers.append(NotificationCenter.default.addObserver(
                forName: name,
                object: nil,
                queue: .main
            ) { [weak self] notification in
                // Only Sendable values cross into the main-actor block.
                let posted = notification.name
                let scene = (notification.object as? UIScene).map(ObjectIdentifier.init)
                // Handled before this returns: entering the background, iOS can suspend the app
                // soon after, and a hop to a later main-queue turn could leave the save half done.
                MainActor.assumeIsolated {
                    guard let self, self.isOwnScene(scene) else { return }
                    switch posted {
                    case UIScene.willDeactivateNotification: self.sceneWillDeactivate()
                    case UIScene.didEnterBackgroundNotification: self.sceneDidEnterBackground()
                    default: self.sceneDidActivate()
                    }
                }
            })
        }
    }

    /// Before the view is in a window its scene is unknown, and any scene counts.
    private func isOwnScene(_ scene: ObjectIdentifier?) -> Bool {
        guard let own = view.window?.windowScene else { return true }
        return scene == ObjectIdentifier(own)
    }

    /// Something covered the game or the app is leaving: stop frames and let go of every button,
    /// so nothing stays held while the player can't see the game.
    func sceneWillDeactivate() {
        touchControls.cancelInput()
        input.resetTouch()
        input.resetController()
        releaseShortcuts()
        pauseReasons.inactive = true
        applyPauseReasons()
    }

    func sceneDidEnterBackground() {
        sceneWillDeactivate()
        guard !stopped, !halted, !backgrounded else { return }
        backgrounded = true
        // Asks iOS for time to finish writing the save and Auto State before suspending.
        let saving = UIApplication.shared.beginBackgroundTask(withName: "Save game")
        defer {
            if saving != .invalid { UIApplication.shared.endBackgroundTask(saving) }
        }
        recordings?.writeOpenChunk()
        do { try runtime.background() }
        catch { presentRuntimeError(error) }
    }

    /// Back in front. After a trip to the background, Resume Games decides; after only an
    /// overlay such as Control Center, the game picks up where it was. A game
    /// the player paused stays paused either way.
    func sceneDidActivate() {
        pauseReasons.inactive = false
        defer { applyPauseReasons() }
        guard backgrounded else { return }
        backgrounded = false
        guard !stopped, !halted, !pauseReasons.byPlayer else { return }
        do {
            if try runtime.foreground(policy: autoResumePolicy) { return }
        } catch {
            presentRuntimeError(error)
            return
        }
        pauseReasons.awaitingResume = true
        if autoResumePolicy == .ask, presentedViewController == nil {
            let alert = UIAlertController(title: "Resume Game?", message: nil, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "Not Now", style: .cancel))
            alert.addAction(UIAlertAction(title: "Resume", style: .default) { [weak self] _ in
                self?.resumeTapped()
            })
            present(alert, animated: true)
        }
    }

    /// Starts or stops frames and sound to match the pause reasons. Every pause and resume goes
    /// through here.
    private func applyPauseReasons() {
        guard !stopped, !halted else { return }
        cancelRewinding()
        defer {
            // Stopping the driver can finish the first frame before the screenshot button appears.
            updateRewindButton()
            updateCameraCapture()
            updateScreenAwake()
        }
        pausedOverlay.isHidden = !pauseReasons.showsPausedOverlay || layoutEditor != nil
        if pauseReasons.shouldRun {
            guard !driver.isRunning else { return }
            resumeAudio()
            driver.start()
        } else if driver.isRunning {
            driver.stop()
            audio.pause()
        }
    }

    private func holdFrames() {
        pauseReasons.holds += 1
        applyPauseReasons()
    }

    private func releaseFrames() {
        pauseReasons.holds = max(0, pauseReasons.holds - 1)
        applyPauseReasons()
    }

    /// Sound is optional: the game keeps running silently when audio can't start.
    private func resumeAudio() {
        do {
            try audio.resume()
        } catch {
            showTransientMessage("Sound is unavailable right now.")
        }
    }

    /// A call, an alarm or Siri took the audio, or the headphones came out. The game pauses as for
    /// the menu and stays paused, so the player decides when to go on, and sound isn't restarted
    /// under them. Already in the background, the save and Resume Games own the game.
    private func audioWasDisturbed() {
        guard !stopped, !halted, !backgrounded else { return }
        pauseGameplay()
    }

    private func pauseGameplay() {
        touchControls.cancelInput()
        input.resetTouch()
        input.resetController()
        pauseReasons.byPlayer = true
        applyPauseReasons()
        try? runtime.pause()
    }

    private func resumeTapped() {
        do {
            try runtime.resume()
            pauseReasons.byPlayer = false
            pauseReasons.awaitingResume = false
            applyPauseReasons()
        } catch {
            presentRuntimeError(error)
        }
    }

    /// Restarting asks first, since it leaves where the player is. A library game keeps that
    /// moment as an Auto State; Quick Play keeps only what the game itself saved.
    private func restartTapped() {
        holdFrames()
        let message = runtime is any SaveStateRuntime
            ? "The game starts again from the beginning, and its save is kept. Where you are now is kept as an Auto State, so States can bring you back."
            : "The game starts again from the beginning, and its save is kept. Progress since the game last saved is lost."
        let alert = UIAlertController(title: "Restart the Game?", message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { [weak self] _ in
            self?.releaseFrames()
        })
        alert.addAction(UIAlertAction(title: "Restart", style: .destructive) { [weak self] _ in
            guard let self else { return }
            defer { self.releaseFrames() }
            do {
                self.gameJumped()
                try self.runtime.restart()
                self.resumeTapped()
            } catch {
                self.showTransientMessage("Couldn’t restart the game: \(error)")
            }
        })
        present(alert, animated: true)
    }

    /// A state loaded or the game restarted: a print in progress ends, and a recording takes the
    /// state on its next frame, so a later export can replay from there.
    private func gameJumped() {
        undoNotice?.removeFromSuperview()
        printerFeed.endRoll()
        recordings?.requestState()
    }

    private enum Exit {
        case close
        case addToLibrary
        /// Shows the other linked game, on a screen of its own.
        case switchGames
        /// Closes the second linked game and leaves the first one open.
        case unplug
    }

    private func closeTapped() {
        finish(.close)
    }

    /// Closes the game as the menu's Close Game does, for a caller replacing it with another game.
    func requestClose() {
        closeTapped()
        for button in menuButtons where button.isMenuPresented {
            button.contextMenuInteraction?.dismissMenu()
        }
    }

    /// A sheet over the game, such as a file shared mid-game, pauses it as the game menu does, so
    /// the player resumes when the sheet closes. A sheet never opens over this screen's own alerts,
    /// the Resume Game? prompt included: a shared file waits until the player answers it.
    func setCoveredBySheet(_ covered: Bool) {
        guard covered != coveredBySheet else { return }
        coveredBySheet = covered
        guard covered else {
            if settingsOpen {
                settingsOpen = false
                // The Model waits for the cable to come out, since a restart would pull it.
                if nearbyLink == nil { restartOnChangedHardware() }
            }
            DispatchQueue.main.async { [weak self] in self?.answerLinkInvitation() }
            return
        }
        pauseGameplay()
    }

    /// The menu's Settings. Model is chosen there, so closing that sheet, and no other, can restart
    /// the game on new hardware.
    func openSettings() {
        settingsOpen = true
        onOpenSettings?()
    }

    /// A Model chosen in the open game's settings takes effect once that sheet closes: the game
    /// restarts on the new hardware, as Restart does, keeping where it was as an Auto State.
    private func restartOnChangedHardware() {
        guard !halted, let model = runtime.changedHardwareModel() else { return }
        holdFrames()
        defer { releaseFrames() }
        do {
            gameJumped()
            try runtime.restart()
            resumeTapped()
            showTransientMessage("Restarted on \(model.displayName).")
        } catch {
            showTransientMessage("Couldn’t restart on \(model.displayName): \(error)")
        }
    }

    /// Whatever leaves this screen, chosen in the game menu. The menu closes by morphing back
    /// into its button, and leaving the game tears that button down, which crashed iOS 27.2 inside
    /// the morph: twice on Close Game after a file shared from Files was imported over a running
    /// game. `finish` waits while a button says its menu is open or closing, but a choice made in
    /// the menu doesn't rely on that: it always waits for the menu to finish closing, or a second
    /// if no button reports that it is closing.
    private func finishFromMenu(_ exit: Exit) {
        if pendingExit == nil { pendingExit = exit }
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard let self, let exit = self.pendingExit,
                  !self.menuButtons.contains(where: { $0.isMenuPresented || $0.isMenuDismissing }) else { return }
            self.pendingExit = nil
            self.finish(exit)
        }
    }

    /// Saves and closes the game, then closes or adds it to the library. When saving fails the
    /// game stays open and paused, and the player chooses to try again or to close without the
    /// save.
    private func finish(_ exit: Exit) {
        if menuButtons.contains(where: { $0.isMenuPresented || $0.isMenuDismissing }) {
            if pendingExit == nil { pendingExit = exit }
            return
        }
        switch exit {
        case .switchGames: return switchLinkedGame()
        case .unplug: return unplugLinkCable()
        case .close, .addToLibrary: break
        }
        do {
            try stopRuntime()
        } catch {
            let alert = UIAlertController(
                title: "Couldn’t Save",
                message: "The game couldn’t be saved, so closing now would lose your latest progress. Free up space on your iPhone, then try again. (\(error))",
                preferredStyle: .alert
            )
            alert.addAction(UIAlertAction(title: "Try Again", style: .default) { [weak self] _ in
                self?.finish(exit)
            })
            alert.addAction(UIAlertAction(title: "Close Without Saving", style: .destructive) { [weak self] _ in
                guard let self else { return }
                try? self.runtime.stop(createAutoState: true, discardUnsaved: true)
                self.stopped = true
                self.leave(exit)
            })
            present(alert, animated: true)
            return
        }
        leave(exit)
    }

    private func leave(_ exit: Exit) {
        dismiss(animated: true)
        switch exit {
        case .close: onClose?()
        case .addToLibrary: onAddToLibrary?()
        case .switchGames, .unplug: break
        }
    }

    /// A failed stop leaves the session open, so `stopped` stays false and the next call retries.
    private func stopRuntime() throws {
        guard !stopped else { return }
        stopPlaying()
        try runtime.stop(createAutoState: true)
        stopped = true
    }

    /// Lets go of the session without closing it, for another screen to play it. That screen's
    /// close saves it.
    private func handOver() {
        guard !stopped else { return }
        stopPlaying()
        stopped = true
    }

    /// Ends frames, sound, captures and the camera on this screen.
    private func stopPlaying() {
        cancelRewinding()
        driver.stop()
        // Quick Play's Add to Library reads the session's prints and recordings next.
        prints?.finish()
        if let outcome = recordings?.finish() {
            endRecordingIndicator()
            // The screen is closing, so there's nowhere to say it. A library recording stays where
            // it was written, and the next launch keeps it.
            if case .failed = outcome {
                Logger(subsystem: "Gameplay", category: "Recording").error("A recording couldn’t be kept when the game closed")
            }
        }
        // Before saving, which can fail and leave the game on screen, stopped.
        updateScreenAwake()
        camera.close()
        if runtime.hasCamera { try? runtime.setCameraFrame(nil) }
        audio.stop()
    }

    private func presentRuntimeError(_ error: Error) {
        cancelRewinding()
        halted = true
        driver.stop()
        updateScreenAwake()
        camera.close()
        if runtime.hasCamera { try? runtime.setCameraFrame(nil) }
        audio.pause()
        guard presentedViewController == nil else { return }
        let alert = UIAlertController(
            title: "Emulation Error",
            message: String(describing: error),
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "Close", style: .default) { [weak self] _ in
            self?.closeTapped()
        })
        present(alert, animated: true)
    }

    /// Plays the game's sound the new way at once, and saves it as the app-wide Sound setting.
    func applySoundMode(_ mode: SoundMode) {
        guard mode != soundMode else { return }
        soundMode = mode
        audio.apply(mode)
    }

    /// A brief message in the notice area, replacing any brief one showing. One without an action
    /// fades after `seconds`; one with an action, or that `stays`, does so until it is used or closed.
    private func showTransientMessage(
        _ text: String, seconds: TimeInterval? = nil, stays: Bool = false, action: (title: String, image: String, run: () -> Void)? = nil
    ) {
        briefNotice?.removeFromSuperview()
        let notice = GameplayBanner()
        notice.isCompact = noticesAreCompact
        notice.message.text = text
        notices.addArrangedSubview(notice)
        briefNotice = notice
        UIAccessibility.post(notification: .announcement, argument: text)
        if let action {
            notice.setAction(action.title, image: action.image)
            notice.action.isHidden = false
            notice.dismissButton.isHidden = false
            notice.onAction = { [weak notice] in
                notice?.removeFromSuperview()
                action.run()
            }
            notice.onDismiss = { [weak notice] in notice?.removeFromSuperview() }
            // One with a time leaves by itself. VoiceOver needs longer to reach it, so then it stays.
            guard let seconds, !UIAccessibility.isVoiceOverRunning else { return }
            Task { [weak notice] in
                try? await Task.sleep(for: .seconds(seconds))
                notice?.removeFromSuperview()
            }
            return
        }
        if stays {
            notice.dismissButton.isHidden = false
            notice.onDismiss = { [weak notice] in notice?.removeFromSuperview() }
            return
        }
        UIView.animate(withDuration: 0.25, delay: seconds ?? 2, options: []) {
            notice.alpha = 0
        } completion: { _ in
            notice.removeFromSuperview()
        }
    }

    /// Puts the notices in free space beside the game picture, never over it
    /// (`GameplayNoticeArea.placement`). With no room anywhere they stay hidden; the game menu
    /// still shows a recording.
    private func placeNotices(for layout: TouchControlLayout) {
        let placement = GameplayNoticeArea.placement(for: layout, in: view.bounds.inset(by: view.safeAreaInsets))
        notices.isHidden = placement == nil
        guard let placement else { return }
        noticesCenterX?.isActive = false
        noticesTop?.isActive = false
        let centerX = notices.centerXAnchor.constraint(equalTo: view.leadingAnchor, constant: placement.top.x)
        centerX.priority = .defaultHigh
        let top = notices.topAnchor.constraint(equalTo: view.topAnchor, constant: placement.top.y)
        NSLayoutConstraint.activate([centerX, top])
        noticesCenterX = centerX
        noticesTop = top
        noticesWidth.constant = placement.maxWidth
        noticesAreCompact = placement.isCompact
        for case let banner as GameplayBanner in notices.arrangedSubviews { banner.isCompact = placement.isCompact }
    }

    /// A kept recording offers this Game's Captures, where it can be played back and exported.
    private func showRecordingOutcome(_ outcome: GameplayRecordings.Outcome, atLimit: Bool) {
        let message = Self.recordingMessage(outcome, atLimit: atLimit)
        guard case .kept = outcome, makeCapturesView != nil else {
            clearSavedRecording()
            if case .failed = outcome { return showTransientMessage(message, stays: true) }
            return showTransientMessage(message)
        }
        UIAccessibility.post(notification: .announcement, argument: message)
        savedRecording = Self.savedRecordingActivity(atLimit: atLimit, message: message)
        updateMenuActivity()
    }

    /// Count only the confirmation at the front. Recording ticks and layout passes must not
    /// restart the clock, and a screenshot waiting behind Stop still gets its full five seconds.
    private func timeConfirmation(_ activity: GameMenuActivity?) {
        let kind = activity?.isCaptureConfirmation == true ? activity?.kind : nil
        guard timedCapture != kind else { return }
        captureTimer?.invalidate()
        captureTimer = nil
        timedCapture = kind
        guard let kind else { return }
        captureTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.timedCapture == kind else { return }
                switch kind {
                case .recordingSaved: self.clearSavedRecording()
                case .screenshotSaved:
                    self.savedScreenshot = nil
                    self.updateMenuActivity()
                case .printReady: self.printerStatus.dismissReadyPrint()
                default: break
                }
            }
        }
    }

    static func savedRecordingActivity(atLimit: Bool, message: String) -> GameMenuActivity {
        let text = atLimit ? "Saved at \(recordingTime(PlusGate.freeRecordingNanoseconds))" : "Recording saved"
        return GameMenuActivity(kind: .recordingSaved, text: text, shortText: "Saved", spokenText: message)
    }

    private func clearSavedRecording() {
        guard savedRecording != nil else { return }
        savedRecording = nil
        updateMenuActivity()
    }

    private func showCaptures() {
        guard presentedViewController == nil, let makeCapturesView else { return }
        setCoveredBySheet(true)
        let sheet = PrinterSheetController(rootView: makeCapturesView())
        sheet.onClose = { [weak self] in self?.setCoveredBySheet(false) }
        present(sheet, animated: true)
    }
}

extension GameplayViewController: UIGestureRecognizerDelegate {
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        !(touch.view is UIControl) && holdRewinds(at: touch.location(in: view))
    }
}

/// The logo has a raised face with the wordmark pressed into it; an optional game-picture target
/// remains clear.
///
/// The menu opens by morphing out of this button and closes into a capsule preview of it, and on
/// iOS 27.2 the system's closing morph crashed inside UIKit when an item was chosen (issue #199).
/// The closing animation reads the button as it was when the menu opened, so from the menu's
/// opening to the end of its closing animation the button holds still: a placement or palette
/// asked for meanwhile is kept and applied once the menu has closed.
final class GameMenuButton: UIButton {
    private(set) var isMenuPresented = false
    private(set) var isMenuDismissing = false
    var onMenuDismissed: (() -> Void)?
    /// The menu's items, asked for as the menu is about to open. A deferred menu element fills in
    /// after the menu is already presenting, and every crash in the system's closing morph
    /// (issue #199) came within seconds of launch, when that first fill is slowest, so the menu
    /// is complete before it opens instead.
    var menuElements: (() -> [UIMenuElement])?

    /// Whether the menu is open or still morphing back into the button.
    var isMenuActive: Bool { isMenuPresented || isMenuDismissing }

    /// Where the button was last asked to sit, or nil to hide it.
    private var requestedFrame: CGRect?
    /// The palette last asked for, or nil for the clear game-picture target.
    private var requestedPalette: ControllerPalette?
    /// Set when a request arrived under an active menu and waits for the menu to close.
    private var placementWaits = false
    private var paletteWaits = false
    /// An activity shown under an active menu, with what moves the button to fit it. It waits so
    /// the new look and size arrive together, in one animated move, once the menu has closed.
    private var pendingActivity: (activity: GameMenuActivity?, resize: () -> Void)?

    /// Persists on the device, so a later crash report can be read beside what the button was
    /// doing when its menu opened and closed: `log collect --device --last 1h`, category GameMenu.
    private static let log = Logger(subsystem: "Gameplay", category: "GameMenu")

    override func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction,
        configurationForMenuAtLocation location: CGPoint
    ) -> UIContextMenuConfiguration? {
        if let menuElements, !isMenuActive {
            menu = UIMenu(children: menuElements())
            Self.log.notice("Game menu built before opening")
        }
        return super.contextMenuInteraction(interaction, configurationForMenuAtLocation: location)
    }

    override func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction,
        willDisplayMenuFor configuration: UIContextMenuConfiguration,
        animator: (any UIContextMenuInteractionAnimating)?
    ) {
        isMenuPresented = true
        Self.log.notice("Game menu opening: \(self.stateDescription, privacy: .public)")
        super.contextMenuInteraction(interaction, willDisplayMenuFor: configuration, animator: animator)
    }

    override func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction,
        willEndFor configuration: UIContextMenuConfiguration,
        animator: (any UIContextMenuInteractionAnimating)?
    ) {
        isMenuPresented = false
        isMenuDismissing = true
        Self.log.notice("Game menu closing: \(self.stateDescription, privacy: .public)")
        super.contextMenuInteraction(interaction, willEndFor: configuration, animator: animator)
        if let animator {
            animator.addCompletion { [weak self] in self?.menuDidDismiss() }
        } else {
            menuDidDismiss()
        }
    }

    /// The menu closes into this preview. On iOS 27.2 the system's own closing morph crashed
    /// when an item was chosen (issue #199), so the logo button hands it a capsule of itself on a
    /// clear background. A button with nothing to land on (out of its window, hidden, clear or off
    /// screen) and the clear game-picture target, whose area is not a capsule, close with the
    /// default animation.
    override func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction,
        previewForDismissingMenuWithConfiguration configuration: UIContextMenuConfiguration
    ) -> UITargetedPreview? {
        guard palette != nil, let window, !isHidden, alpha > 0, bounds.width > 0, bounds.height > 0,
              window.bounds.intersects(convert(bounds, to: window)) else { return nil }
        let parameters = UIPreviewParameters()
        parameters.backgroundColor = .clear
        parameters.visiblePath = UIBezierPath(roundedRect: bounds, cornerRadius: bounds.height / 2)
        return UITargetedPreview(view: self, parameters: parameters)
    }

    private func menuDidDismiss() {
        isMenuDismissing = false
        if let pending = pendingActivity {
            pendingActivity = nil
            show(pending.activity, resize: pending.resize)
        }
        if placementWaits { applyRequestedPlacement() }
        if paletteWaits { applyRequestedPalette() }
        onMenuDismissed?()
    }

    /// Puts the button at `frame`, or hides it for nil. Under an active menu the change waits.
    func place(in frame: CGRect?) {
        requestedFrame = frame
        guard !isMenuActive else {
            if !placementWaits {
                Self.log.notice("Game menu button placement waits for the menu: \(self.stateDescription, privacy: .public)")
            }
            placementWaits = true
            return
        }
        applyRequestedPlacement()
    }

    private func applyRequestedPlacement() {
        placementWaits = false
        isHidden = requestedFrame == nil
        if let requestedFrame { frame = requestedFrame }
    }

    /// A Focus or shortcut can switch Reduce Motion or Reduce Transparency while the menu is open;
    /// the log keeps when that happened beside the menu's opening and closing.
    @objc private func displaySettingChanged() {
        Self.log.notice("Display setting changed, menu \(self.isMenuActive ? "active" : "closed"): \(self.stateDescription, privacy: .public)")
    }

    private var stateDescription: String {
        let windowed = window == nil ? "no window" : "in window"
        let placement = requestedFrame.map { "placed at \($0)" } ?? "unplaced"
        let display = "reduce motion \(UIAccessibility.isReduceMotionEnabled), reduce transparency \(UIAccessibility.isReduceTransparencyEnabled)"
        return "\(windowed), hidden \(isHidden), alpha \(alpha), frame \(frame), \(placement), superview \(superview == nil ? "none" : "set"), \(display)"
    }

    private let face = GradientView()
    private let wordmark = UIImageView()
    private var palette: ControllerPalette?
    private let activityFace = GameMenuActivityFace()
    private let activityAction = GameMenuActivityActionButton(type: .system)
    /// What the logo shows in place of the wordmark, if anything.
    private(set) var activity: GameMenuActivity?
    /// Called by the button at the end of the activity capsule, such as Stop.
    var onActivityAction: ((GameMenuActivity.Kind) -> Void)?
    /// The width the wordmark image was drawn for, so layout redraws it only when that changes. A
    /// new palette clears it.
    private var drawnWordmarkWidth: CGFloat?
    /// Whether a point in the superview belongs to something under the button instead.
    var yieldsTouch: ((CGPoint) -> Bool)? {
        didSet { activityAction.yieldsTouch = yieldsTouch }
    }

    init(menu: UIMenu) {
        super.init(frame: .zero)
        self.menu = menu
        showsMenuAsPrimaryAction = true
        // The menu opens upward from a button at the bottom of the screen. Left to the system,
        // it reverses the list there, which moved Close Game from the bottom to the top.
        preferredMenuElementOrder = .fixed
        accessibilityLabel = "Game Menu"
        accessibilityHint = "Pauses the game and opens the menu"
        face.isUserInteractionEnabled = false
        insertSubview(face, at: 0)
        wordmark.isUserInteractionEnabled = false
        wordmark.contentMode = .center
        addSubview(wordmark)
        activityFace.alpha = 0
        addSubview(activityFace)
        activityAction.isHidden = true
        activityAction.addAction(UIAction { [weak self] _ in
            guard let self, let kind = self.activity?.kind else { return }
            self.onActivityAction?(kind)
        }, for: .touchUpInside)
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowRadius = 2
        for name in [UIAccessibility.reduceMotionStatusDidChangeNotification,
                     UIAccessibility.reduceTransparencyStatusDidChangeNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(displaySettingChanged), name: name, object: nil)
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// Draws the face and wordmark in `palette`, or clears them for nil. Under an active menu the
    /// change waits.
    func configureWordmark(palette: ControllerPalette?) {
        requestedPalette = palette
        guard !isMenuActive else {
            paletteWaits = true
            return
        }
        applyRequestedPalette()
    }

    private func applyRequestedPalette() {
        paletteWaits = false
        let palette = requestedPalette
        self.palette = palette
        face.isHidden = palette == nil
        wordmark.isHidden = palette == nil
        if let palette {
            face.layer.borderColor = palette.logo.withAlphaComponent(0.35).cgColor
            face.layer.borderWidth = 1
            activityFace.configure(palette: palette)
        }
        updateActivityAppearance(animated: false)
        drawnWordmarkWidth = nil
        updatePressedAppearance()
        setNeedsLayout()
    }

    override var isHighlighted: Bool {
        didSet { updatePressedAppearance() }
    }

    private func updatePressedAppearance() {
        guard let palette else {
            layer.shadowOpacity = 0
            return
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        face.gradient.colors = isHighlighted
            ? [palette.bodyBottom.cgColor, palette.bodyBottom.cgColor]
            : [palette.bodyTop.cgColor, palette.bodyBottom.cgColor]
        layer.shadowOpacity = isHighlighted ? 0.15 : 0.4
        layer.shadowOffset = CGSize(width: 0, height: isHighlighted ? 1 : 3)
        CATransaction.commit()
        wordmark.transform = CGAffineTransform(translationX: 0, y: isHighlighted ? 1 : 0)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        // The face is a view, so it follows the button when a resize is animated. The shadow's
        // path is a layer property UIKit doesn't animate, so it's given the same animation.
        face.frame = bounds
        face.layer.cornerRadius = bounds.height / 2
        let shadowPath = UIBezierPath(roundedRect: bounds, cornerRadius: bounds.height / 2).cgPath
        let duration = UIView.inheritedAnimationDuration
        if duration > 0, let from = layer.presentation()?.shadowPath ?? layer.shadowPath, from != shadowPath {
            let animation = CABasicAnimation(keyPath: "shadowPath")
            animation.fromValue = from
            animation.toValue = shadowPath
            animation.duration = duration
            animation.timingFunction = Self.resizeTiming
            layer.add(animation, forKey: "shadowPath")
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.shadowPath = shadowPath
        CATransaction.commit()
        wordmark.bounds = bounds
        wordmark.center = CGPoint(x: bounds.midX, y: bounds.midY)
        layoutActivity()
        if let palette, drawnWordmarkWidth != bounds.width {
            wordmark.image = Self.debossedWordmark(fitting: bounds.width - 16, palette: palette)
            drawnWordmarkWidth = bounds.width
        }
    }

    /// The wordmark at up to 28 points, scaled to fit `width`, pressed into the face. Lit
    /// from above, each letter's top edge shades the floor of its recess, which shows as a band
    /// in the recess colors, and its bottom edge catches the light, which shows as a line below.
    private static func debossedWordmark(fitting width: CGFloat, palette: ControllerPalette) -> UIImage {
        guard width > 0 else { return UIImage() }
        let natural = AppBrand.Wordmark.artwork(size: 28, appearance: palette.wordmarkAppearance).size
        let size = 28 * min(1, width / max(natural.width, 1))
        let fill = AppBrand.Wordmark.artwork(size: size, appearance: palette.wordmarkAppearance)
        let recess = AppBrand.Wordmark.artwork(size: size, appearance: palette.wordmarkAppearance, recessed: true)
        let highlight = fill.withTintColor(palette.logoHighlight, renderingMode: .alwaysOriginal)
        let textSize = fill.size
        let canvas = CGSize(width: ceil(textSize.width) + 2, height: ceil(textSize.height) + 2)
        let origin = CGPoint(x: 1, y: 0)
        // One point deep, so the edges land on whole pixels.
        let depth: CGFloat = 1
        func image(_ draw: () -> Void) -> UIImage {
            UIGraphicsImageRenderer(size: canvas).image { _ in draw() }
        }
        let shaded = image { recess.draw(at: origin) }
        let lit = image { fill.draw(at: CGPoint(x: origin.x, y: origin.y + depth)) }
        // Source-atop keeps the lit letters inside the shaded ones, so the shade stays only along
        // the top edges.
        let letters = image {
            shaded.draw(at: .zero)
            lit.draw(at: .zero, blendMode: .sourceAtop, alpha: 1)
        }
        return image {
            highlight.draw(at: CGPoint(x: origin.x, y: origin.y + 1))
            letters.draw(at: .zero)
        }
    }

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        guard super.point(inside: point, with: event) else { return false }
        return !(yieldsTouch?(convert(point, to: superview)) ?? false)
    }

    /// How long the capsule takes to grow or shrink, and its pace, which the shadow follows too.
    static let resizeDuration: TimeInterval = 0.35
    static let resizeTiming = CAMediaTimingFunction(name: .easeInEaseOut)

    /// Shows `activity` in place of the wordmark, or the wordmark again for nil. Only the logo,
    /// which has a palette, shows one. `resize` moves the button to fit what it now shows: when an
    /// activity appears or ends on screen, the capsule changes size in the same move that fades
    /// the wordmark out and the activity in, or back. With Reduce Motion it only fades.
    func show(_ activity: GameMenuActivity?, resize: @escaping () -> Void = {}) {
        // Starting a recording from the menu lands here while the menu closes into the button,
        // which then can't move (issue #199). Changing the look now and the size afterwards
        // would show the activity squeezed into the wordmark's space and then jump.
        guard !isMenuActive else {
            pendingActivity = (activity, resize)
            return
        }
        guard activity != self.activity else { return }
        let previous = self.activity
        let appearing = (activity == nil) != (previous == nil)
        let onScreen = window != nil && !isHidden && palette != nil
        self.activity = activity
        if let activity {
            let showFace = { [self] in activityFace.show(activity) }
            let configureAction = { [self] in activityAction.configure(for: activity, compact: activityFace.isCompact) }
            // One activity giving way to another, such as a recording to its saved result,
            // dissolves rather than swapping in a single frame.
            if onScreen, let previous, previous.kind != activity.kind {
                UIView.transition(with: activityFace, duration: 0.25, options: .transitionCrossDissolve, animations: showFace)
                UIView.transition(with: activityAction, duration: 0.25, options: .transitionCrossDissolve, animations: configureAction)
            } else {
                showFace()
                configureAction()
            }
        }
        if appearing, onScreen, !UIAccessibility.isReduceMotionEnabled {
            UIView.animate(withDuration: Self.resizeDuration, delay: 0, options: [.beginFromCurrentState, .curveEaseInOut]) {
                resize()
                self.layoutIfNeeded()
            }
        } else {
            resize()
            setNeedsLayout()
            layoutIfNeeded()
        }
        updateActivityAppearance(animated: appearing && onScreen)
    }

    private var showsActivity: Bool { activity != nil && palette != nil }

    private func updateActivityAppearance(animated: Bool) {
        let shows = showsActivity
        let showsAction = shows && activity?.action != nil && !isHidden
        if showsAction { activityAction.isHidden = false }
        let apply = { [self] in
            activityFace.alpha = shows ? 1 : 0
            wordmark.alpha = shows ? 0 : 1
            activityAction.alpha = showsAction ? 1 : 0
        }
        let finish = { [self] in activityAction.isHidden = !(showsActivity && activity?.action != nil && !isHidden) }
        guard animated else {
            apply()
            finish()
            return
        }
        guard !UIAccessibility.isReduceMotionEnabled else {
            UIView.animate(withDuration: 0.3, delay: 0, options: [.beginFromCurrentState, .curveEaseInOut],
                           animations: apply) { _ in finish() }
            return
        }
        // What's leaving fades quickly as the capsule starts to change size, and what's arriving
        // fades in as it settles, so the two never sit on top of each other half drawn.
        let leave = { [self] in
            if shows { wordmark.alpha = 0 } else { activityFace.alpha = 0; activityAction.alpha = 0 }
        }
        UIView.animate(withDuration: 0.15, delay: 0, options: [.beginFromCurrentState, .curveEaseIn], animations: leave)
        UIView.animate(withDuration: 0.2, delay: 0.15, options: [.beginFromCurrentState, .curveEaseOut],
                       animations: apply) { _ in finish() }
    }

    /// The action button sits over the capsule's trailing end, in the superview beside the button.
    /// Below this width, as in landscape, the capsule is compact.
    static let compactActivityWidth: CGFloat = 180

    private func layoutActivity() {
        activityFace.frame = bounds
        let compact = bounds.width < Self.compactActivityWidth
        // An activity that has ended keeps its look while it fades out.
        if activity != nil, compact != activityFace.isCompact {
            activityFace.isCompact = compact
            if let activity { activityAction.configure(for: activity, compact: compact) }
        }
        guard let superview, activity?.action != nil else {
            activityFace.trailingInset = 0
            return
        }
        let height = max(0, bounds.height - 8)
        let width = compact ? height : max(height + 12, activityAction.intrinsicContentSize.width)
        activityFace.trailingInset = width + 4
        activityAction.frame = convert(CGRect(x: bounds.maxX - 4 - width, y: 4, width: width, height: height), to: superview)
    }

    override func didMoveToSuperview() {
        super.didMoveToSuperview()
        if let superview {
            superview.insertSubview(activityAction, aboveSubview: self)
        } else {
            activityAction.removeFromSuperview()
        }
    }

    override var isHidden: Bool {
        didSet { if isHidden != oldValue { updateActivityAppearance(animated: false) } }
    }

    override var accessibilityValue: String? {
        get { showsActivity ? activity?.spokenText : super.accessibilityValue }
        set { super.accessibilityValue = newValue }
    }

    override func menuAttachmentPoint(for configuration: UIContextMenuConfiguration) -> CGPoint {
        contextMenuInteraction?.location(in: self) ?? super.menuAttachmentPoint(for: configuration)
    }
}

/// A view drawn as a gradient, so its fill resizes with it in an animation.
final class GradientView: UIView {
    override class var layerClass: AnyClass { CAGradientLayer.self }
    var gradient: CAGradientLayer { layer as! CAGradientLayer }
}
