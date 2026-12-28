import EmulatorApplication
import EmulatorDomain
import EmulationCore
import Foundation

public enum EmulationSessionState: Equatable, Sendable {
    case idle
    case loading(LaunchContext)
    case running(LaunchContext)
    case paused(LaunchContext)
    case stopped
}

public enum AutoStateRestore: Equatable, Sendable {
    case notRequested
    case restored(SaveState)
    /// The state was rejected and the game booted normally. The state is kept.
    case failed(SaveState)
    /// The state was made on hardware of another family than the game now runs on, so the game
    /// booted normally. The state is kept, and loads once the game runs on that family again.
    case needsOtherHardware(SaveState, HardwareFamily)
}

public enum EmulationSessionError: Error, Equatable {
    case buildNotFound(UUID)
    case saveProfileNotFound(UUID)
    case romAssetNotFound(UUID)
    case buildGameMismatch
    case profileGameMismatch
    case noActiveSession
    case sessionNotRunning
    /// The two games are on one Save Profile, or one of them already has a cable in.
    case cannotLink
    case unavailableWhileLinked
}

/// The save steps of a background or stop that failed. Each step is attempted whether or not
/// an earlier one failed, so a failed battery write still leaves an Auto State to resume from.
public struct SessionSaveError: Error {
    public let failures: [any Error]

    public static func attempting(_ steps: [() throws -> Void]) throws {
        var failures: [any Error] = []
        for step in steps {
            do { try step() } catch { failures.append(error) }
        }
        guard failures.isEmpty else { throw SessionSaveError(failures: failures) }
    }
}

public final class EmulationSession: @unchecked Sendable {
    private let builds: any BuildRepository
    private let profiles: any SaveProfileRepository
    private let states: any SaveStateRepository
    private let assets: any ManagedAssetRepository
    private let assetStore: any AssetStore
    private let imageResolver: any BuildImageResolving
    private let coreResolver: ResolveCoreForBuild
    private let coreRegistry: CoreRegistry
    private let persistentSaveService: PersistentSaveService
    private let saveBackup: BackUpSaveBeforeBuildSwitch
    private let safetyCopies: KeepSafetyCopy
    private let stateService: SaveStateService
    private let settings: SettingsResolver?
    private let launchHistory: SessionLaunchHistory?
    private let transactions: any LibraryTransactionRunner
    private let inFlight: InFlightFiles?
    private let cheats: (any BuildCheatRepository)?
    private var lastCheckpointNanoseconds: UInt64 = 0
    private let writesTimedStates: @Sendable () -> Bool
    private let hardware: GameplayHardware
    private var timedStateStartedAt: Date?

    private let lock = NSLock()
    private let playtimeRecordingLock = NSLock()
    private var _state: EmulationSessionState = .idle
    private var worker: SessionWorker?
    /// The hardware the open game runs on.
    private var _runningHardwareModel: HardwareModel?
    private var activeContext: LaunchContext?
    /// Holds the running game's image from launch until the session ends.
    private var imageLease: InFlightFiles.Lease?
    private var sessionEmulatedNanoseconds: UInt64 = 0
    /// Real time played this session, which Fast Forward doesn't speed up.
    private var playtime: PlaytimeClock
    private var basePlaytimeSeconds: Double = 0
    /// Playtime already added to the Build and profile, and whether this session has been counted.
    private var recordedNanoseconds: UInt64 = 0
    private var sessionCounted = false
    private let now: @Sendable () -> Date
    private var latestFrame: EmulatorVideoFrame?
    private let batteryCheckIntervalNanoseconds: UInt64
    private var lastBatteryCheckNanoseconds: UInt64 = 0
    private var lastWrittenBattery = Data()
    private var migrationNoticeGiven = false
    /// Touched only on the worker's queue.
    private let rewind = GameRewind()
    /// The moment rewinding began, to go back to if the save there can't be kept; nil while not rewinding.
    private var rewindStart: Data?
    /// Where the game was before the last state was loaded, until it's used, the game restarts or the
    /// session ends.
    private var momentBeforeLoading: MomentBeforeLoading?

    private struct MomentBeforeLoading {
        let state: Data
        /// The game's save as the loaded state left it, which tells whether the game has saved since.
        let loadedBattery: Data
    }

    /// Held while the game's save is written and while rewinding starts or ends, so a save can't be
    /// written from the middle of a rewind.
    private let batteryLock = NSRecursiveLock()
    /// The cable to another game, while one is plugged in.
    private var link: Link?

    private struct Link {
        let first: SessionWorker
        let second: SessionWorker
        weak var partner: EmulationSession?
    }

    /// The cable to a game on another device, while one is plugged in. It is used on the worker.
    private var remoteCable: RemoteConnection?
    private var remoteLine: (line: any RemoteCableLine, onEnd: @Sendable (any Error) -> Void)?

    public init(
        builds: any BuildRepository,
        profiles: any SaveProfileRepository,
        states: any SaveStateRepository,
        assets: any ManagedAssetRepository,
        assetStore: any AssetStore,
        imageResolver: any BuildImageResolving,
        coreRegistry: CoreRegistry,
        settings: SettingsResolver? = nil,
        launchHistory: SessionLaunchHistory? = nil,
        transactions: any LibraryTransactionRunner = PassthroughTransactionRunner(),
        thumbnails: (any FrameImageEncoding)? = nil,
        deletion: LibraryDeletionOperations? = nil,
        inFlight: InFlightFiles? = nil,
        cheats: (any BuildCheatRepository)? = nil,
        keepsAutoStateHistory: @escaping @Sendable () -> Bool = { true },
        writesTimedStates: @escaping @Sendable () -> Bool = { false },
        choosesHardwareModel: @escaping @Sendable () -> Bool = { true },
        drawsSuperGameBoyBorders: @escaping @Sendable () -> Bool = { true },
        batteryCheckInterval: TimeInterval = 5,
        now: @escaping @Sendable () -> Date = Date.init,
        playtime: PlaytimeClock = PlaytimeClock()
    ) {
        self.playtime = playtime
        self.builds = builds
        self.profiles = profiles
        self.states = states
        self.assets = assets
        self.assetStore = assetStore
        self.imageResolver = imageResolver
        self.now = now
        self.writesTimedStates = writesTimedStates
        self.hardware = GameplayHardware(
            builds: builds,
            settings: settings,
            automatic: AutomaticHardware(
                builds: builds, profiles: profiles, states: states, assets: assets, assetStore: assetStore,
                coreRegistry: coreRegistry, settings: settings?.store, drawsBorders: drawsSuperGameBoyBorders
            ),
            choosesModel: choosesHardwareModel
        )
        self.coreResolver = ResolveCoreForBuild(builds: builds, registry: coreRegistry, now: now)
        self.coreRegistry = coreRegistry
        self.persistentSaveService = PersistentSaveService(profiles: profiles, assets: assets, assetStore: assetStore, now: now)
        self.saveBackup = BackUpSaveBeforeBuildSwitch(profiles: profiles, assets: assets, assetStore: assetStore, now: now)
        self.safetyCopies = KeepSafetyCopy(profiles: profiles, assets: assets, assetStore: assetStore, now: now)
        self.stateService = SaveStateService(
            states: states,
            assets: assets,
            assetStore: assetStore,
            settings: settings,
            deletion: deletion,
            transactions: transactions,
            thumbnails: thumbnails,
            keepsAutoStateHistory: keepsAutoStateHistory,
            now: now
        )
        self.settings = settings
        self.launchHistory = launchHistory
        self.transactions = transactions
        self.inFlight = inFlight
        self.cheats = cheats
        self.batteryCheckIntervalNanoseconds = UInt64(batteryCheckInterval * 1_000_000_000)
    }

    public var state: EmulationSessionState {
        lock.withLock { _state }
    }

    public var currentFrame: EmulatorVideoFrame? {
        lock.withLock { latestFrame }
    }

    public var playtimeSeconds: Double {
        lock.withLock { basePlaytimeSeconds + Double(playtime.nanoseconds) / 1_000_000_000 }
    }

    /// Starts the session, restoring the supplied state when one is given. A state that fails to restore
    /// boots the game normally and stays on disk for diagnosis.
    @discardableResult
    /// The Build in the Game whose ROM holds the signature a GB Studio save was written under, for a
    /// save that records no writer. Nil for any other save.
    private func inferredGBStudioWriter(of battery: Data, in gameID: UUID) throws -> UUID? {
        try builds.fetchBuilds(gameID: gameID).first { candidate in
            guard let url = try? imageResolver.resolveImageURL(buildID: candidate.id),
                  let image = try? assetStore.readData(at: url) else { return false }
            return GBStudioSaveMigration.isReadable(save: battery, by: image)
        }?.id
    }

    public func start(context: LaunchContext, resumeFrom autoState: SaveState? = nil) throws -> AutoStateRestore {
        lock.withLock { _state = .loading(context) }
        do {
            guard let build = try builds.fetchBuild(id: context.buildID) else {
                throw EmulationSessionError.buildNotFound(context.buildID)
            }
            guard build.gameID == context.gameID else {
                throw EmulationSessionError.buildGameMismatch
            }
            guard let profile = try profiles.fetchSaveProfile(id: context.saveProfileID) else {
                throw EmulationSessionError.saveProfileNotFound(context.saveProfileID)
            }
            guard profile.gameID == context.gameID else {
                throw EmulationSessionError.profileGameMismatch
            }
            // Held before the image is resolved, so trimming the patched ROM cache can't remove it
            // between resolving and reading it, or while the game runs.
            let lease = inFlight?.lease()
            if let image = try assets.fetchAsset(id: build.imageAssetID) { lease?.hold(image.relativePath) }
            let romURL = try imageResolver.resolveImageURL(buildID: build.id)
            let rom = try assetStore.readData(at: romURL)
            let battery = try persistentSaveService.loadPersistentSave(for: profile)
            // Loading can finish an interrupted write and change who wrote the save, so the copy
            // reads the profile as loading left it. A launch that can't keep the copy doesn't play.
            if let battery, let loaded = try profiles.fetchSaveProfile(id: profile.id) {
                try saveBackup.execute(
                    profile: loaded, battery: battery, playingBuildID: build.id,
                    inferredWriterID: loaded.saveWrittenByBuildID == nil ? try inferredGBStudioWriter(of: battery, in: loaded.gameID) : nil
                )
            }
            // The save as the core reports it, which can differ in size from the file, so an
            // unchanged save isn't mistaken for a new one.
            var savedBattery = Data()
            // Recording what Automatic picks is what keeps it from changing once the Build has
            // states; a launch that can't record it still plays on the same choice.
            let model = (try? hardware.recordForStart(build, image: rom)) ?? hardware.hardware(for: build, image: rom)
            let presetValues = buttonAndAudio(build, hardware: model)
            let borders = hardware.superGameBoyBorders(system: build.system, gameID: build.gameID, buildID: build.id)

            func bootedWorker(skipBoot: Bool) throws -> SessionWorker {
                let newWorker = SessionWorker(core: try coreResolver.execute(buildID: build.id))
                try newWorker.perform { core in
                    (core as? any ButtonBounceCapability)?.setButtonBounce(presetValues.buttonBounce)
                    (core as? any AudioFilterCapability)?.setAudioFilter(presetValues.audioFilter)
                    (core as? any SuperGameBoyBorderCapability)?.setSuperGameBoyBorder(borders)
                    try (core as? any HardwareModelCapability)?.setHardwareModel(model)
                    try core.loadImage(rom, system: build.system)
                }
                try applyCheats(buildID: build.id, worker: newWorker)
                try newWorker.perform { try $0.loadPersistentSave(battery) }
                savedBattery = try newWorker.perform { try $0.persistentSaveData() }
                if skipBoot {
                    try newWorker.perform { core in
                        _ = try (core as? any BootSkippingCapability)?.skipBootAnimation()
                    }
                }
                return newWorker
            }

            try launchHistory?.started(context)
            for profile in try profiles.fetchSaveProfiles(gameID: context.gameID) {
                try stateService.removeCrashRecoveryStates(
                    context: LaunchContext(gameID: context.gameID, buildID: context.buildID, saveProfileID: profile.id),
                    keeping: autoState?.kind == .crashRecovery ? autoState?.id : nil
                )
            }

            let newWorker: SessionWorker
            let restore: AutoStateRestore
            if let autoState {
                let candidate = try bootedWorker(skipBoot: false)
                do {
                    try stateService.load(autoState, worker: candidate, context: context)
                    newWorker = candidate
                    restore = .restored(autoState)
                } catch let needs as StateNeedsOtherHardware {
                    // Refused before anything loaded, so the booted core is clean to play.
                    if skipsBootAnimation(build) {
                        try candidate.perform { core in
                            _ = try (core as? any BootSkippingCapability)?.skipBootAnimation()
                        }
                    }
                    newWorker = candidate
                    restore = .needsOtherHardware(autoState, needs.family)
                } catch {
                    // The core may hold part of the rejected state, so boot a clean one.
                    newWorker = try bootedWorker(skipBoot: skipsBootAnimation(build))
                    restore = .failed(autoState)
                }
            } else {
                newWorker = try bootedWorker(skipBoot: skipsBootAnimation(build))
                restore = .notRequested
            }

            try newWorker.perform { [rewind] _ in rewind.removeAll() }
            lock.withLock {
                rewindStart = nil
                momentBeforeLoading = nil
                worker = newWorker
                activeContext = context
                _runningHardwareModel = model
                imageLease = lease
                sessionEmulatedNanoseconds = 0
                playtime.reset()
                recordedNanoseconds = 0
                sessionCounted = false
                basePlaytimeSeconds = profile.totalPlaytimeSeconds
                latestFrame = nil
                lastBatteryCheckNanoseconds = 0
                lastCheckpointNanoseconds = 0
                timedStateStartedAt = now()
                lastWrittenBattery = savedBattery
                migrationNoticeGiven = false
                _state = .running(context)
            }
            return restore
        } catch {
            lock.withLock {
                worker = nil
                activeContext = nil
                _runningHardwareModel = nil
                imageLease = nil
                latestFrame = nil
                _state = .idle
            }
            throw error
        }
    }

    /// The newest Auto State for `context` that is safe to restore, or nil.
    ///
    /// A state carries the cartridge RAM it was taken with. Once the profile's battery save has been
    /// written after the state, by this Build or another one sharing the profile, restoring the state
    /// would roll that save back, so the state is not offered.
    public func resumableAutoState(for context: LaunchContext) throws -> SaveState? {
        guard let profile = try profiles.fetchSaveProfile(id: context.saveProfileID) else {
            throw EmulationSessionError.saveProfileNotFound(context.saveProfileID)
        }
        let newest = try states.fetchSaveStates(buildID: context.buildID, saveProfileID: context.saveProfileID)
            .filter { $0.kind == .auto }
            .max { ($0.autoSequence ?? 0, $0.createdAt) < ($1.autoSequence ?? 0, $1.createdAt) }
        guard let newest, profile.modifiedAt <= newest.createdAt,
              !(newest.restoredFromBackup && profile.persistentSaveAssetID != nil) else { return nil }
        return newest
    }

    /// The resolved launch and foreground policy for `context`. Unset or unreadable means `.always`.
    public func autoResumePolicy(for context: LaunchContext) -> AutoResumePolicy {
        guard let build = try? builds.fetchBuild(id: context.buildID) else { return .always }
        let policy = try? settings?.decode(
            AutoResumePolicy.self,
            key: SettingKey.autoResumePolicy.rawValue,
            system: build.system,
            gameID: build.gameID,
            buildID: build.id
        )
        return policy ?? .always
    }

    /// Manual, Quick and Auto States for the active Build and profile, newest first.
    public func saveStates() throws -> [SaveState] {
        let (_, context, _) = try snapshotActive()
        return try states.fetchSaveStates(buildID: context.buildID, saveProfileID: context.saveProfileID)
            .filter { $0.kind != .crashRecovery }
            .sorted { $0.createdAt > $1.createdAt }
    }

    /// The boot logo shows unless the setting resolved for this Build says to skip it. An unreadable
    /// setting falls back to showing it rather than blocking the launch.
    private func skipsBootAnimation(_ build: Build) -> Bool {
        let skip = try? settings?.decode(
            Bool.self,
            key: SettingKey.skipBootAnimation.rawValue,
            system: build.system,
            gameID: build.gameID,
            buildID: build.id
        )
        return skip ?? false
    }

    /// Button bounce and the audio filter on `hardware`, as the settings or gameplay preset
    /// resolved for this Build say. Unset or unreadable means the standard preset's choice.
    private func buttonAndAudio(_ build: Build, hardware: HardwareModel) -> (buttonBounce: Bool, audioFilter: AudioFilter) {
        guard let store = settings?.store else {
            let standard = GameplayPresetValues.standard(for: hardware)
            return (standard.buttonBounce, standard.audioFilter)
        }
        let values = GameplayPresetSettings(store: store).effectiveValues(
            system: build.system, gameID: build.gameID, buildID: build.id, hardware: hardware
        )
        return (values.buttonBounce, values.audioFilter)
    }

    /// The hardware the open game runs on, or nil with no game open.
    public var runningHardwareModel: HardwareModel? {
        lock.withLock { _runningHardwareModel }
    }

    /// The hardware the open game would run on now, when the Model setting has changed it since the
    /// game started or last restarted; otherwise nil. `restart()` switches to it.
    public func changedHardwareModel() -> HardwareModel? {
        guard let (_, context, _) = try? snapshotActive(),
              let build = try? builds.fetchBuild(id: context.buildID) else { return nil }
        let model = hardware.hardware(for: build)
        return model == runningHardwareModel ? nil : model
    }

    /// The hardware family `state` was made on, when it's not the one its Build runs on, so the
    /// state can't load; otherwise nil. With the Build open, that's the hardware it runs on now;
    /// otherwise the hardware it would start on. Unreadable or unmarked states give nil, and
    /// their load decides.
    public func hardwareFamilyNeeded(for state: SaveState) -> HardwareFamily? {
        guard let build = try? builds.fetchBuild(id: state.buildID),
              let asset = try? assets.fetchAsset(id: state.stateAssetID),
              let url = try? assetStore.managedURL(relativePath: asset.relativePath),
              let data = try? assetStore.readData(at: url) else { return nil }
        let made: HardwareFamily?
        let runsOn: HardwareModel
        if let active = try? snapshotActive(), active.1.buildID == build.id, let running = runningHardwareModel {
            made = (try? active.0.perform { ($0 as? any HardwareModelCapability)?.hardwareFamily(ofState: data) }) ?? nil
            runsOn = running
        } else {
            // A Build with states has run, so it has a pin to read with; checking a state never
            // pins one.
            guard let pin = build.corePin, let core = try? coreRegistry.factory(for: pin.descriptor).makeCore() else {
                return nil
            }
            made = (core as? any HardwareModelCapability)?.hardwareFamily(ofState: data)
            runsOn = hardware.hardware(for: build)
        }
        guard let made, made != runsOn.family else { return nil }
        return made
    }

    @discardableResult
    public func stepFrame(input: EmulatorInputState = .init()) throws -> EmulatorVideoFrame {
        let (worker, context, running) = try snapshotActive()
        guard running else { throw EmulationSessionError.sessionNotRunning }
        try endRewind()
        if let frame = try stepOnLine(input: input) { return frame }
        let frame = try worker.perform { [rewind] core in
            let frame = try core.runFrame(input: input)
            rewind.ranFrame(lasting: frame.emulatedNanoseconds, core: core)
            return frame
        }
        ranFrame(frame, context: context)
        return frame
    }

    private func ranFrame(_ frame: EmulatorVideoFrame, context: LaunchContext) {
        lock.withLock {
            guard activeContext == context else { return }
            sessionEmulatedNanoseconds &+= frame.emulatedNanoseconds
            playtime.ranFrame(lasting: frame.emulatedNanoseconds)
            latestFrame = frame
        }
    }

    // MARK: Link cable

    public var isLinked: Bool { lock.withLock { link != nil || remoteCable != nil } }

    /// Puts a link cable between this game and `other`, both open with their frame loops stopped.
    /// Until it comes out they run only through `stepLinkedFrame` on this session, and neither
    /// makes or loads a state, since a state holds one console and its partner would carry on
    /// without it. An Auto State kept first is what this game comes back to if the app ends before
    /// the game saves again.
    public func plugCable(into other: EmulationSession) throws {
        let (worker, context, _) = try snapshotActive()
        let (otherWorker, otherContext, _) = try other.snapshotActive()
        guard context.saveProfileID != otherContext.saveProfileID, !isLinked, !other.isLinked else {
            throw EmulationSessionError.cannotLink
        }
        try forgetRewindHistory()
        try other.forgetRewindHistory()
        try saveAutoState()
        try SessionWorker.perform(on: worker, and: otherWorker) { core, otherCore in
            guard let core = core as? any LinkCableCapability else { throw EmulationSessionError.cannotLink }
            try core.connectLinkCable(to: otherCore)
        }
        lock.withLock { link = Link(first: worker, second: otherWorker, partner: other) }
        other.lock.withLock { other.link = Link(first: worker, second: otherWorker, partner: self) }
    }

    /// Takes the cable out, called on either game, and both go on alone. Call it with the frame
    /// loop stopped.
    public func unplugCable() throws {
        if let cable = lock.withLock({ remoteCable }) {
            let (worker, _, _) = try snapshotActive()
            defer {
                let line = lock.withLock {
                    remoteCable = nil
                    defer { remoteLine = nil }
                    return remoteLine?.line
                }
                line?.close()
            }
            try worker.perform { _ in try cable.unplug() }
        }
        guard let link = lock.withLock({ link }) else { return }
        try SessionWorker.perform(on: link.first, and: link.second) { core, _ in
            (core as? any LinkCableCapability)?.disconnectLinkCable()
        }
        lock.withLock { self.link = nil }
        if let partner = link.partner { partner.lock.withLock { partner.link = nil } }
    }

    /// Runs both games for one frame of this one, the game the cable was plugged in from.
    public func stepLinkedFrame(input: EmulatorInputState, otherInput: EmulatorInputState) throws -> LinkedVideoFrames {
        guard let link = lock.withLock({ link }), let other = link.partner else { throw EmulationSessionError.cannotLink }
        let (_, context, running) = try snapshotActive()
        let (_, otherContext, otherRunning) = try other.snapshotActive()
        guard running, otherRunning else { throw EmulationSessionError.sessionNotRunning }
        let frames = try SessionWorker.perform(on: link.first, and: link.second) { core, _ in
            guard let core = core as? any LinkCableCapability else { throw EmulationSessionError.cannotLink }
            return try core.runLinkedFrame(input: input, otherInput: otherInput)
        }
        ranFrame(frames.first, context: context)
        other.ranFrame(frames.second, context: otherContext)
        return frames
    }

    /// Puts in a cable whose other end is at the end of `line`, which `stepFrame` then exchanges
    /// packets over. When the line ends the cable comes out by itself, the game carries on alone
    /// from the last moment both devices agree on, and `onEnd` says why, on the thread that runs
    /// frames. On failure the line is closed.
    public func plugRemoteCable(
        player: Int, line: any RemoteCableLine, onEnd: @escaping @Sendable (any Error) -> Void
    ) throws {
        do { try plugRemoteCable(player: player) } catch {
            line.close()
            throw error
        }
        lock.withLock { remoteLine = (line, onEnd) }
    }

    /// Nil when there's no line, or it has just ended and the game runs its next frame alone.
    /// While this device lets the other one catch up, the last picture again.
    private func stepOnLine(input: EmulatorInputState) throws -> EmulatorVideoFrame? {
        guard let (line, onEnd) = lock.withLock({ remoteLine }) else { return nil }
        do {
            let step = try stepRemoteFrame(input: input, received: line.receive())
            try line.send(step.packet)
            guard let frame = step.frame ?? currentFrame else { throw EmulationSessionError.sessionNotRunning }
            return frame
        } catch EmulationSessionError.sessionNotRunning {
            // The game paused under this frame, which leaves the cable in.
            throw EmulationSessionError.sessionNotRunning
        } catch {
            try unplugCable()
            onEnd(error)
            return nil
        }
    }

    /// Puts a link cable between this game and one on another device, which does the same as the
    /// other player, 0 or 1. Until it comes out this game runs only through `stepRemoteFrame`, and
    /// makes and loads no state.
    public func plugRemoteCable(player: Int) throws {
        guard !isLinked else { throw EmulationSessionError.cannotLink }
        try forgetRewindHistory()
        let (worker, _, _) = try snapshotActive()
        try saveAutoState()
        let cable = try worker.perform { core in
            guard let core = core as? any RemoteLinkCapability else { throw EmulationSessionError.cannotLink }
            return try RemoteConnection(core: core, player: player)
        }
        lock.withLock { remoteCable = cable }
    }

    public struct RemoteStep: Sendable {
        /// Nil when this device let the other one catch up, and the last picture stays.
        public let frame: EmulatorVideoFrame?
        /// For the other device, which needs every one, in order.
        public let packet: RemotePacket
    }

    /// Takes in what the other device sent since the last frame and runs the next one.
    public func stepRemoteFrame(input: EmulatorInputState, received: [RemotePacket]) throws -> RemoteStep {
        guard let cable = lock.withLock({ remoteCable }) else { throw EmulationSessionError.cannotLink }
        let (worker, context, running) = try snapshotActive()
        guard running else { throw EmulationSessionError.sessionNotRunning }
        let (frame, packet) = try worker.perform { _ in
            for packet in received { try cable.receive(packet) }
            return try cable.runFrame(input: input)
        }
        if let frame { ranFrame(frame, context: context) }
        return RemoteStep(frame: frame, packet: packet)
    }

    /// The game's save, which with another device on the cable is the last one both agree on.
    private func currentSave(worker: SessionWorker) throws -> Data {
        let cable = lock.withLock { remoteCable }
        return try worker.perform { try cable?.settledSave() ?? $0.persistentSaveData() }
    }

    private func requireUnlinked() throws {
        if isLinked { throw EmulationSessionError.unavailableWhileLinked }
    }

    /// The open game's state as its core serializes it, without saving it anywhere. A recording
    /// keeps one at the start of each chunk.
    public func serializedState() throws -> Data {
        let (worker, _, _) = try snapshotActive()
        return try worker.perform { try $0.serializeState() }
    }

    public func drainAudio(maxFrames: Int) throws -> [StereoSample] {
        let (worker, _, _) = try snapshotActive()
        return try worker.perform { $0.drainAudio(maxFrames: maxFrames) }
    }

    public func setSpeed(_ speed: EmulationSpeed) throws {
        let (worker, _, _) = try snapshotActive()
        try worker.perform { $0.setSpeed(speed) }
        lock.withLock { playtime.setSpeed(speed) }
    }

    /// Changes button bounce on the open game. With no game open there is nothing to change: the
    /// next start reads the setting.
    public func setButtonBounce(_ enabled: Bool) throws {
        guard let (worker, _, _) = try? snapshotActive() else { return }
        try worker.perform { core in
            (core as? any ButtonBounceCapability)?.setButtonBounce(enabled)
        }
    }

    /// Changes the audio filter on the open game. With no game open there is nothing to change: the
    /// next start reads the setting.
    public func setAudioFilter(_ filter: AudioFilter) throws {
        guard let (worker, _, _) = try? snapshotActive() else { return }
        try worker.perform { core in
            (core as? any AudioFilterCapability)?.setAudioFilter(filter)
        }
    }

    /// Turns the Super Game Boy border on or off on the open game. With no game open there is
    /// nothing to change: the next start reads the setting.
    public func setSuperGameBoyBorder(_ enabled: Bool) throws {
        guard let (worker, _, _) = try? snapshotActive() else { return }
        try worker.perform { core in
            (core as? any SuperGameBoyBorderCapability)?.setSuperGameBoyBorder(enabled)
        }
    }

    @discardableResult
    public func setDisplaySettings(
        colorCorrection: ColorCorrection,
        dmgPalette: ScreenPalette,
        advanceColors: AdvanceColors
    ) throws -> EmulatorVideoFrame? {
        let (worker, context, _) = try snapshotActive()
        let frame = try worker.perform { core in
            try (core as? any DisplaySettingsCapability)?.setDisplaySettings(
                colorCorrection: colorCorrection, dmgPalette: dmgPalette, advanceColors: advanceColors
            )
        }
        if let frame {
            lock.withLock {
                if activeContext == context { latestFrame = frame }
            }
        }
        return frame
    }

    /// Applies the Build's cheats as they are now, after a change to its list or its Cheats On
    /// switch. The core takes them between frames, so they show from the next frame.
    public func reloadCheats() throws {
        let (worker, context, _) = try snapshotActive()
        try applyCheats(buildID: context.buildID, worker: worker)
    }

    /// The codes of the Build's cheats that are on, or none while its Cheats On switch is off. A
    /// cheat with a code the core can't read is left out whole, so it can't stop the others.
    private func applyCheats(buildID: UUID, worker: SessionWorker) throws {
        guard let cheats else { return }
        guard let build = try builds.fetchBuild(id: buildID) else { throw EmulationSessionError.buildNotFound(buildID) }
        let enabled = build.cheatsEnabled
        let active = enabled ? try cheats.fetchCheats(buildID: buildID).filter(\.isEnabled).map(\.codes) : []
        try worker.perform { core in
            guard let core = core as? any CheatCapability else { return }
            try core.setCheats(active.filter { core.firstUnreadableCode(in: $0) == nil })
            core.setCheatsEnabled(enabled)
        }
    }

    public var supportsPrinter: Bool {
        guard let (worker, _, _) = try? snapshotActive() else { return false }
        return (try? worker.perform { $0 is any PrinterCapability }) ?? false
    }

    public func setPrinterConnected(_ connected: Bool) throws {
        let (worker, _, _) = try snapshotActive()
        try worker.perform { ($0 as? any PrinterCapability)?.setPrinterConnected(connected) }
    }

    public func printerActivity() throws -> PrinterActivity {
        let (worker, _, _) = try snapshotActive()
        return try worker.perform { ($0 as? any PrinterCapability)?.printerActivity ?? .idle }
    }

    public func drainPrinterEvents() throws -> [PrinterEvent] {
        let (worker, _, _) = try snapshotActive()
        return try worker.perform { ($0 as? any PrinterCapability)?.drainPrinterEvents() ?? [] }
    }

    public func drainPrinterOutput() throws -> [PrinterOutput] {
        let (worker, _, _) = try snapshotActive()
        return try worker.perform { try ($0 as? any PrinterCapability)?.drainPrinterOutput() ?? [] }
    }

    public var hasTiltSensor: Bool {
        guard let (worker, _, _) = try? snapshotActive() else { return false }
        return (try? worker.perform { ($0 as? any TiltCapability)?.hasTiltSensor ?? false }) ?? false
    }

    public func setTilt(x: Double, y: Double) throws {
        let (worker, _, _) = try snapshotActive()
        try worker.perform { ($0 as? any TiltCapability)?.setTilt(x: x, y: y) }
    }

    public var hasTurnSensor: Bool {
        guard let (worker, _, _) = try? snapshotActive() else { return false }
        return (try? worker.perform { ($0 as? any TurnCapability)?.hasTurnSensor ?? false }) ?? false
    }

    public func setTurnRate(_ radiansPerSecond: Double) throws {
        let (worker, _, _) = try snapshotActive()
        try worker.perform { ($0 as? any TurnCapability)?.setTurnRate(radiansPerSecond) }
    }

    public var hasLightSensor: Bool {
        guard let (worker, _, _) = try? snapshotActive() else { return false }
        return (try? worker.perform { ($0 as? any LightSensorCapability)?.hasLightSensor ?? false }) ?? false
    }

    public func setSunlight(_ sunlight: Sunlight) throws {
        let (worker, _, _) = try snapshotActive()
        try worker.perform { ($0 as? any LightSensorCapability)?.setSunlight(sunlight) }
    }

    public var hasCamera: Bool {
        guard let (worker, _, _) = try? snapshotActive() else { return false }
        return (try? worker.perform { ($0 as? any CameraCapability)?.hasCamera ?? false }) ?? false
    }

    public func setCameraFrame(_ frame: CameraFrame?) throws {
        let (worker, _, _) = try snapshotActive()
        try worker.perform { ($0 as? any CameraCapability)?.setCameraFrame(frame) }
    }

    public func consumeRumbleAmplitude() throws -> Double {
        let (worker, _, _) = try snapshotActive()
        return try worker.perform { core in
            (core as? any RumbleCapability)?.consumeRumbleAmplitude() ?? 0
        }
    }

    /// The colors the game gave the on-screen controller since it started.
    public func controllerColors() throws -> ControllerColors? {
        let (worker, _, _) = try snapshotActive()
        return try worker.perform { ($0 as? any ControllerColorsCapability)?.controllerColors }
    }

    /// How far back the game can be rewound, zero to keep nothing. Less is kept where the game's
    /// recent states don't fit in memory.
    public func setRewindLength(seconds: Int) throws {
        let (worker, _, _) = try snapshotActive()
        try worker.perform { [rewind] core in rewind.setLength(seconds: seconds, core: core) }
    }

    /// Game time that can be rewound now.
    public func rewindableNanoseconds() throws -> UInt64 {
        let (worker, _, _) = try snapshotActive()
        return try worker.perform { [rewind] _ in rewind.availableNanoseconds }
    }

    /// Frees half of what rewinding keeps, the older half, when the device runs short of memory.
    public func shrinkRewindHistory() throws {
        let (worker, _, _) = try snapshotActive()
        try worker.perform { [rewind] _ in rewind.removeOlderHalf() }
    }

    /// A linked game can't rewind, and once unplugged it can't go back past the link either.
    private func forgetRewindHistory() throws {
        try endRewind()
        let (worker, _, _) = try snapshotActive()
        try worker.perform { [rewind] _ in rewind.removeAll() }
    }

    /// Starts rewinding, in a running game or a paused one. The game's save is written first, and
    /// isn't written again until rewinding ends, so nothing newer is lost by going back past it. When
    /// it can't be written, the game doesn't rewind.
    public func beginRewind() throws {
        try requireUnlinked()
        let (worker, _, _) = try snapshotActive()
        try batteryLock.withLock {
            guard lock.withLock({ rewindStart == nil }) else { return }
            try flushBatteryIfDirty()
            let start = try worker.perform { [rewind] core in
                rewind.begin()
                return try core.serializeState()
            }
            lock.withLock { rewindStart = start }
        }
    }

    /// Goes back `nanoseconds` of game time more. The frame it returns is the picture there, without
    /// having played it: no sound, print or rumble comes from it.
    public func rewind(by nanoseconds: UInt64) throws -> RewindProgress {
        let (worker, context, _) = try snapshotActive()
        let progress = try worker.perform { [rewind] core in try rewind.goBack(nanoseconds, core: core) }
        lock.withLock {
            guard activeContext == context else { return }
            playtime.rewound()
            if let frame = progress.frame { latestFrame = frame }
        }
        return progress
    }

    /// Ends rewinding, and the game goes on from where it was brought. Going back past an in-game
    /// save takes the game's save back too, so the newer one is kept first in the profile's "<name>
    /// before rewinding" copy, whose name this returns. When the copy can't be kept, the game returns
    /// to where rewinding began.
    @discardableResult
    public func endRewind() throws -> String? {
        guard lock.withLock({ rewindStart != nil }) else { return nil }
        let (worker, context, _) = try snapshotActive()
        return try batteryLock.withLock {
            guard let start = lock.withLock({ rewindStart }) else { return nil }
            defer { lock.withLock { rewindStart = nil } }
            guard try batteryIsDirty(worker: worker) else { return nil }
            do {
                guard let profile = try profiles.fetchSaveProfile(id: context.saveProfileID) else {
                    throw EmulationSessionError.saveProfileNotFound(context.saveProfileID)
                }
                return try safetyCopies.execute(of: profile, kind: .beforeRewinding)?.profile.displayName
            } catch {
                try worker.perform { [rewind] core in
                    rewind.removeAll()
                    try core.deserializeState(start)
                }
                throw error
            }
        }
    }

    private var isRewinding: Bool { lock.withLock { rewindStart != nil } }

    public func pause() throws {
        let (_, context, _) = try snapshotActive()
        try endRewind()
        lock.withLock {
            _state = .paused(context)
            timedStateStartedAt = nil
        }
    }

    public func resume() throws {
        let (_, context, _) = try snapshotActive()
        try launchHistory?.started(context)
        lock.withLock {
            _state = .running(context)
            timedStateStartedAt = now()
        }
    }

    @discardableResult
    public func flushBattery() throws -> SaveProfile {
        try batteryLock.withLock { try writeBattery() }
    }

    private func writeBattery() throws -> SaveProfile {
        let (worker, context, _) = try snapshotActive()
        // The game is written whether or not it saved, since a cartridge clock keeps time in it.
        let changed = try batteryIsDirty(worker: worker)
        let battery = try currentSave(worker: worker)
        var profile = try persistentSaveService.replacePersistentSaveData(
            battery,
            profileID: context.saveProfileID,
            writtenByBuildID: context.buildID,
            changed: changed
        )
        lock.withLock { lastWrittenBattery = battery }
        // Progress the game saved into a safety copy makes it a playthrough of its own, which the
        // next safety step must not write over.
        if changed, profile.safetyCopyKind != nil {
            profile.safetyCopyKind = nil
            try profiles.updateSaveProfile(profile)
        }
        return profile
    }

    /// True once per game, the first time it's asked after the Build has saved into a profile that is
    /// waiting for a GB Studio migration. The player can then close the game to carry progress over,
    /// or keep playing.
    public func migrationNoticeDue() -> Bool {
        let (context, given) = lock.withLock { (activeContext, migrationNoticeGiven) }
        guard let context, !given,
              let profile = try? profiles.fetchSaveProfile(id: context.saveProfileID),
              profile.pendingMigrationFromProfileID != nil,
              profile.persistentSaveAssetID != nil,
              profile.saveWrittenByBuildID == context.buildID
        else { return false }
        lock.withLock { migrationNoticeGiven = true }
        return true
    }

    /// Writes the game's battery save if it changed, checking at most once per check interval of
    /// play. Between checks it does nothing, so the frame loop can call it after every frame, and
    /// a crash or a killed app loses at most that much in-game saving. Returns true when it wrote.
    @discardableResult
    public func flushBatteryIfChanged() throws -> Bool {
        _ = try snapshotActive()
        let due = lock.withLock { () -> Bool in
            guard sessionEmulatedNanoseconds &- lastBatteryCheckNanoseconds >= batteryCheckIntervalNanoseconds else {
                return false
            }
            lastBatteryCheckNanoseconds = sessionEmulatedNanoseconds
            return true
        }
        guard due else { return false }
        return try flushBatteryIfDirty()
    }

    /// Writes the game's battery save now if it changed since the last write, whatever the check
    /// interval. Writes nothing while rewinding, when the game holds an older save. Returns true
    /// when it wrote.
    @discardableResult
    private func flushBatteryIfDirty() throws -> Bool {
        let (worker, _, _) = try snapshotActive()
        return try batteryLock.withLock {
            guard !isRewinding, try batteryIsDirty(worker: worker) else { return false }
            try flushBattery()
            return true
        }
    }

    /// Whether the game has saved since its battery save was last written. A cartridge clock that
    /// only kept time isn't a save.
    private func batteryIsDirty(worker: SessionWorker) throws -> Bool {
        try batteryChanged(since: lock.withLock { lastWrittenBattery }, worker: worker)
    }

    private func batteryChanged(since written: Data, worker: SessionWorker) throws -> Bool {
        let battery = try currentSave(worker: worker)
        guard !battery.isEmpty else { return false }
        return try worker.perform { core in
            return (core as? any PersistentSaveComparing)?.persistentSaveChanged(from: written, to: battery)
                ?? (battery != written)
        }
    }

    /// Writes the game's save before taking the state, so the state never holds in-game saving
    /// that isn't on disk yet. That keeps `loadingWouldRollBackSave` exact: in-game saving that
    /// is still unwritten is newer than every state.
    @discardableResult
    public func saveManualState(label: String? = nil) throws -> SaveState {
        try savePlayerState(kind: .manual, label: label)
    }

    @discardableResult
    public func saveQuickState() throws -> SaveState {
        try savePlayerState(kind: .quick)
    }

    @discardableResult
    public func saveSlotState(slot: Int) throws -> SaveState {
        try savePlayerState(kind: .slot, slot: slot)
    }

    private func savePlayerState(kind: SaveStateKind, label: String? = nil, slot: Int? = nil) throws -> SaveState {
        try requireUnlinked()
        let (worker, context, _) = try snapshotActive()
        try endRewind()
        // A failed write leaves the save unwritten, so loading warns more often, never less.
        _ = try? flushBatteryIfDirty()
        return try stateService.save(
            worker: worker,
            context: context,
            kind: kind,
            label: label,
            slot: slot,
            playtimeSeconds: playtimeSeconds,
            frame: currentFrame
        )
    }

    @discardableResult
    public func saveAutoState(isTimed: Bool = false) throws -> SaveState {
        try requireUnlinked()
        let (worker, context, _) = try snapshotActive()
        _ = try? flushBatteryIfDirty()
        let state = try stateService.save(
            worker: worker,
            context: context,
            kind: .auto,
            isTimed: isTimed,
            playtimeSeconds: playtimeSeconds,
            frame: currentFrame
        )
        try stateService.removeCrashRecoveryStates(context: context)
        return state
    }

    /// A frame-driver restart begins a full interval even when only presentation was paused.
    public func resetTimedStateInterval() {
        lock.withLock { timedStateStartedAt = now() }
    }

    /// The frame driver polls this only during library play, on its save queue.
    @discardableResult
    public func saveTimedStateIfDue() throws -> Bool {
        let (_, context, running) = try snapshotActive()
        guard running, !isRewinding else { return false }
        guard writesTimedStates(), !isLinked,
              let build = try builds.fetchBuild(id: context.buildID),
              let interval = try settings?.decode(
                TimedStates.self, key: SettingKey.timedStates.rawValue,
                system: build.system, gameID: build.gameID, buildID: build.id
              ), interval != .off else {
            lock.withLock { timedStateStartedAt = now() }
            return false
        }
        let timestamp = now()
        guard let started = lock.withLock({ timedStateStartedAt }) else { return false }
        guard timestamp >= started else {
            lock.withLock { timedStateStartedAt = timestamp }
            return false
        }
        guard timestamp.timeIntervalSince(started) >= Double(interval.rawValue * 60) else { return false }
        try saveAutoState(isTimed: true)
        lock.withLock {
            if activeContext == context, case .running = _state { timedStateStartedAt = now() }
        }
        return true
    }

    /// Starts the game again from its boot, the way switching the cartridge off and on does. The
    /// cartridge keeps its battery-backed RAM through a reset, so the save stays. An Auto State
    /// taken first keeps the moment being left, so Load State can go back to it; when that state
    /// can't be written, the game isn't reset. A linked game keeps no such state, and the cable
    /// stays in, but one to another device has to come out first. A changed Model takes effect here.
    /// Stop the frame loop before calling this.
    public func restart() throws {
        let (worker, context, _) = try snapshotActive()
        try endRewind()
        // Frames before a restart can't be replayed after it.
        guard lock.withLock({ remoteCable == nil }) else { throw EmulationSessionError.unavailableWhileLinked }
        let link = lock.withLock { self.link }
        if link == nil { try saveAutoState() }
        let build = try builds.fetchBuild(id: context.buildID)
        let skipBoot = build.map(skipsBootAnimation) ?? false
        let model = build.map { hardware.hardware(for: $0) }
        let presetValues = build.flatMap { build in model.map { buttonAndAudio(build, hardware: $0) } }
        let restart = { @Sendable [rewind] (core: any EmulatorCore) in
            // States from other hardware wouldn't load, and the Auto State leads back.
            rewind.removeAll()
            if let presetValues {
                (core as? any ButtonBounceCapability)?.setButtonBounce(presetValues.buttonBounce)
                (core as? any AudioFilterCapability)?.setAudioFilter(presetValues.audioFilter)
            }
            if let model { try (core as? any HardwareModelCapability)?.setHardwareModel(model) }
            try core.reset()
            if skipBoot { _ = try (core as? any BootSkippingCapability)?.skipBootAnimation() }
        }
        if let link {
            try SessionWorker.perform(on: link.first, and: link.second) { first, second in
                try restart(worker === link.first ? first : second)
            }
        } else {
            try worker.perform(restart)
        }
        lock.withLock {
            latestFrame = nil
            momentBeforeLoading = nil
            if let model, activeContext == context { _runningHardwareModel = model }
        }
    }

    /// The periodic save queue calls this during play. Checkpoints have their own cadence and
    /// never enter the player's state list or Auto State retention.
    @discardableResult
    public func saveCrashRecoveryIfDue() throws -> Bool {
        let (worker, context, running) = try snapshotActive()
        guard running, !isRewinding, !isLinked else { return false }
        let elapsed = lock.withLock { sessionEmulatedNanoseconds }
        guard elapsed &- lock.withLock({ lastCheckpointNanoseconds }) >= 60_000_000_000 else { return false }
        _ = try stateService.save(
            worker: worker, context: context, kind: .crashRecovery,
            playtimeSeconds: playtimeSeconds
        )
        lock.withLock { lastCheckpointNanoseconds = elapsed }
        return true
    }

    /// The state's thumbnail image, or nil when it has none.
    public func thumbnailData(for state: SaveState) -> Data? {
        stateService.thumbnailData(for: state)
    }

    /// Loads the state. Call it only when `loadingWouldRollBackSave` is false, with the frame loop
    /// stopped between the two, and use `loadStateKeepingCopy` otherwise.
    public func loadState(_ saveState: SaveState) throws {
        try requireUnlinked()
        let (worker, context, _) = try snapshotActive()
        do {
            try load(saveState, worker: worker, context: context, restoringBattery: lock.withLock { lastWrittenBattery })
        } catch let failure as StateLoadFailure {
            throw failure.underlying
        }
    }

    /// Whether loading the state could take the game's save back to an older one. The state
    /// carries the cartridge RAM it was taken with, and the game's next save writes it over
    /// whatever was saved since: a battery save written after the state, or in-game saving not
    /// written yet, which is always newer than the state since taking one writes the save first.
    /// Stop the frame loop before asking, so the game can't save between this and the load.
    public func loadingWouldRollBackSave(_ saveState: SaveState) throws -> Bool {
        let (worker, _, _) = try snapshotActive()
        try endRewind()
        guard let profile = try profiles.fetchSaveProfile(id: saveState.saveProfileID) else {
            throw EmulationSessionError.saveProfileNotFound(saveState.saveProfileID)
        }
        return try (saveState.restoredFromBackup && profile.persistentSaveAssetID != nil)
            || saveState.createdAt < profile.modifiedAt || batteryIsDirty(worker: worker)
    }

    /// Writes the game's latest save, keeps it in the profile's "<name> before loading state" copy,
    /// then loads the state, and returns the copy, or nil when the game has no save to keep. When
    /// the save or the copy can't be written, nothing is loaded. A load that fails puts the latest
    /// save back in the game, and removes a copy made for it only once it has.
    @discardableResult
    public func loadStateKeepingCopy(_ saveState: SaveState) throws -> SaveProfile? {
        try requireUnlinked()
        let (worker, context, _) = try snapshotActive()
        let profile = try flushBattery()
        let latest = lock.withLock { lastWrittenBattery }
        let kept = try safetyCopies.execute(of: profile, kind: .beforeLoadingState)
        do {
            try load(saveState, worker: worker, context: context, restoringBattery: latest)
        } catch let failure as StateLoadFailure {
            if failure.batteryRestored, let kept, kept.isNew {
                profiles.discardNewProfile(kept.profile, assets: assets, files: assetStore)
            }
            throw failure.underlying
        }
        return kept?.profile
    }

    /// Whether `undoLoadingState` can go back.
    public var canUndoLoadingState: Bool { lock.withLock { momentBeforeLoading != nil } }

    /// Puts the game back where it was before the last state was loaded, its save included, which the
    /// next write takes to the profile. A save the game made since the load goes to the "<name> before
    /// loading state" copy first. Stop the frame loop before calling this.
    public func undoLoadingState() throws {
        try requireUnlinked()
        let (worker, _, _) = try snapshotActive()
        guard let moment = lock.withLock({ momentBeforeLoading }) else { return }
        try endRewind()
        if try batteryChanged(since: moment.loadedBattery, worker: worker) {
            _ = try safetyCopies.execute(of: flushBattery(), kind: .beforeLoadingState)
        }
        let battery = try currentSave(worker: worker)
        do {
            try load(worker: worker, restoringBattery: battery) { try worker.perform { try $0.deserializeState(moment.state) } }
        } catch let failure as StateLoadFailure {
            throw failure.underlying
        }
        lock.withLock { momentBeforeLoading = nil }
    }

    private struct StateLoadFailure: Error {
        let underlying: Error
        let batteryRestored: Bool
    }

    /// SameBoy writes a state's cartridge RAM into the game before it has read the whole state, so
    /// a state that fails partway can leave the game holding the state's older save. Put
    /// `battery` back then, so the next write doesn't take the save back.
    private func load(
        _ saveState: SaveState,
        worker: SessionWorker,
        context: LaunchContext,
        restoringBattery battery: Data
    ) throws {
        try load(worker: worker, restoringBattery: battery) {
            let moment = try worker.perform { try $0.serializeState() }
            try stateService.load(saveState, worker: worker, context: context)
            let loadedBattery = try currentSave(worker: worker)
            lock.withLock { momentBeforeLoading = MomentBeforeLoading(state: moment, loadedBattery: loadedBattery) }
        }
    }

    private func load(worker: SessionWorker, restoringBattery battery: Data, _ body: () throws -> Void) throws {
        do {
            try body()
        } catch {
            var restored = battery.isEmpty
            if !restored {
                restored = (try? worker.perform { try $0.loadPersistentSave(battery) }) != nil
            }
            throw StateLoadFailure(underlying: error, batteryRestored: restored)
        }
    }

    /// App lifecycle entry point. Gameplay is paused before persistent state is captured. A linked
    /// game writes its save and no Auto State.
    public func background() throws {
        // Ended here, a rewind whose copy can't be kept still leaves the other steps to run.
        let rewindEnd = Result { try endRewind() }
        try pause()
        let (_, context, _) = try snapshotActive()
        try SessionSaveError.attempting([
            { _ = try rewindEnd.get() },
            { _ = try self.flushBattery() },
            { try self.recordPlaytime() },
            {
                if !self.isLinked { _ = try self.saveAutoState() }
                try self.launchHistory?.backgroundSaved(context)
            },
        ])
    }

    /// Returns true when gameplay resumed immediately. `.ask` and `.never` remain paused.
    @discardableResult
    public func foreground(policy: AutoResumePolicy) throws -> Bool {
        switch policy {
        case .always:
            try resume()
            return true
        case .ask, .never:
            return false
        }
    }

    /// Saves and ends the session. When a save step fails the session stays open and paused, so
    /// calling stop again retries. A link cable comes out first, so the game keeps an Auto State
    /// as usual and the one it was linked to plays on alone.
    public func stop(createAutoState: Bool = false) throws {
        try stop(createAutoState: createAutoState, discardUnsaved: false)
    }

    /// `discardUnsaved` ends the session without saving anything, for closing after a failed stop.
    public func stop(createAutoState: Bool, discardUnsaved: Bool) throws {
        guard lock.withLock({ activeContext != nil && worker != nil }) else {
            lock.withLock { _state = .stopped }
            return
        }
        let rewindEnd = Result { try endRewind() }
        try pause()
        try unplugCable()
        if !discardUnsaved {
            var steps: [() throws -> Void] = [
                { _ = try rewindEnd.get() },
                { _ = try self.flushBattery() },
                { try self.recordPlaytime() },
            ]
            if createAutoState { steps.append { _ = try self.saveAutoState() } }
            try SessionSaveError.attempting(steps)
        }
        let (_, context, _) = try snapshotActive()
        try stateService.removeCrashRecoveryStates(context: context)
        try launchHistory?.closed()
        lock.withLock {
            worker = nil
            activeContext = nil
            _runningHardwareModel = nil
            imageLease?.end()
            imageLease = nil
            latestFrame = nil
            momentBeforeLoading = nil
            _state = .stopped
        }
    }

    /// Records the same played time for the Build and profile. The profile's modifiedAt marks
    /// battery writes and stays unchanged so Auto State eligibility is preserved.
    private func recordPlaytime() throws {
        try playtimeRecordingLock.withLock {
            let (_, context, _) = try snapshotActive()
            let (played, recorded, firstRecord) = lock.withLock {
                (playtime.nanoseconds, recordedNanoseconds, !sessionCounted)
            }
            let seconds = Double(played &- recorded) / 1_000_000_000
            try transactions.run { [builds, profiles, now] in
                guard var profile = try profiles.fetchSaveProfile(id: context.saveProfileID) else {
                    throw EmulationSessionError.saveProfileNotFound(context.saveProfileID)
                }
                try builds.addPlaytime(buildID: context.buildID, seconds: seconds)
                profile.totalPlaytimeSeconds += seconds
                if firstRecord { profile.sessionCount += 1 }
                profile.lastPlayedAt = now()
                try profiles.updateSaveProfile(profile)
            }
            lock.withLock {
                recordedNanoseconds = played
                sessionCounted = true
            }
        }
    }

    private func snapshotActive() throws -> (SessionWorker, LaunchContext, Bool) {
        try lock.withLock {
            guard let worker, let context = activeContext else {
                throw EmulationSessionError.noActiveSession
            }
            let running: Bool
            switch _state {
            case .running:
                running = true
            default:
                running = false
            }
            return (worker, context, running)
        }
    }
}
