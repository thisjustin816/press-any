import EmulationCore
import EmulationSession
import EmulatorDomain
import Foundation
import QuartzCore

/// Owns the emulation frame loop. Core work never runs on the main/UI thread.
final class GameplayDriver: @unchecked Sendable {
    typealias FrameHandler = @Sendable (EmulatorVideoFrame) -> Void
    typealias AudioHandler = @Sendable ([StereoSample]) -> Void
    typealias RumbleHandler = @Sendable (Double) -> Void
    typealias ErrorHandler = @Sendable (Error) -> Void

    private let runtime: any GameplayRuntime
    private let input: GameplayInputAccumulator
    private let queue = DispatchQueue(label: "Gameplay.Driver", qos: .userInteractive)
    private let saveQueue = DispatchQueue(label: "Gameplay.Save", qos: .utility)
    private let stateLock = NSLock()
    private let saveStateLock = NSLock()
    private let savePollNanoseconds: UInt64

    private var running = false
    private var requestedSpeed: EmulationSpeed = .normal
    private var rewindRequested = false
    private let makeRefreshes: @Sendable (@escaping DisplayRefreshHandler) -> any DisplayRefreshSource
    private var refreshes: (any DisplayRefreshSource)?
    /// Refresh time not yet handed to the driver queue. Refreshes that arrive while the queue is
    /// busy merge into one, so a stall reaches the scheduler as a single long refresh and its lag
    /// limit applies.
    private var pendingRefresh: (elapsed: UInt64, interval: UInt64)?
    /// Read and written only on the driver queue.
    private var scheduler = FrameScheduler()
    /// Set while the game rewinds. Read and written only on the driver queue.
    private var rewindPace: RewindPace?
    /// Rewinding couldn't start, so the game stands still until the player lets go. Read and written
    /// only on the driver queue.
    private var rewindRefused = false
    private var emulatedNanosecondsSinceSavePoll: UInt64 = 0
    /// Read and written only on the save queue.
    private var lastSaveFailed = false
    private var saveCheckInFlight = false

    /// Called on the driver's queue just before each emulated frame. A screenshot scene's button
    /// script sets that frame's buttons here.
    var willRunFrame: (@Sendable () -> Void)?
    /// Set before starting the driver, only for cartridges with a camera.
    var cameraFrames: CameraFrameBuffer?
    /// Set before starting the driver, only for cartridges that sense tilt.
    var tilt: GameplayMotion?
    /// Set before starting the driver, only for cartridges that sense turning.
    var turn: GameplayMotion?
    /// Set before starting the driver. Gets every frame with its buttons and sound.
    var recordings: GameplayRecordings?
    var onPrinterOutput: (@Sendable ([PrinterOutput]) -> Void)?
    var onPrinterError: ErrorHandler?
    var onPrinterActivity: (@Sendable (PrinterActivity) -> Void)?
    var onPrinterEvents: (@Sendable ([PrinterEvent]) -> Void)?
    private var lastPrinterActivity = PrinterActivity.idle
    var onFrame: FrameHandler?
    var onAudio: AudioHandler?
    var onRumble: RumbleHandler?
    /// The game gave the on-screen controller new colors.
    var onControllerColors: (@Sendable (ControllerColors) -> Void)?
    private var lastControllerColors: ControllerColors?
    /// The game is about to rewind, so sound already on its way should stop.
    var onRewindStarted: (@Sendable () -> Void)?
    /// Called for each refresh that rewinds, with where the game is now.
    var onRewind: (@Sendable (RewindProgress) -> Void)?
    /// Rewinding ended somewhere before where it started, and the game goes on from there.
    var onRewound: (@Sendable () -> Void)?
    /// Rewinding went back past an in-game save, and the copy with this name keeps the newer one.
    var onRewindKeptSave: (@Sendable (String) -> Void)?
    /// Rewinding couldn't start, or couldn't keep the game's newer save and so went back to where
    /// it started. Play can go on.
    var onRewindError: ErrorHandler?
    var onError: ErrorHandler?
    /// A periodic game save failed after the last one succeeded. Play continues, and the next
    /// check tries again.
    var onSaveError: ErrorHandler?
    /// The game has saved into a profile waiting for a GB Studio migration, so the player can finish it.
    var onMigrationReady: (() -> Void)?

    init(
        runtime: any GameplayRuntime,
        input: GameplayInputAccumulator,
        savePollNanoseconds: UInt64 = 250_000_000,
        makeRefreshes: @escaping @Sendable (@escaping DisplayRefreshHandler) -> any DisplayRefreshSource
            = { DisplayRefreshThread(handler: $0) }
    ) {
        self.runtime = runtime
        self.input = input
        self.savePollNanoseconds = savePollNanoseconds
        self.makeRefreshes = makeRefreshes
    }

    /// Whether the frame loop is running. It stops on its own when a frame fails.
    var isRunning: Bool { stateLock.withLock { running } }

    func start() {
        let (shouldStart, stale) = stateLock.withLock { () -> (Bool, (any DisplayRefreshSource)?) in
            guard !running else { return (false, nil) }
            running = true
            pendingRefresh = nil
            defer { self.refreshes = nil }
            return (true, self.refreshes)
        }
        // However the loop last stopped, its display link goes before a new one starts.
        stale?.cancel()
        guard shouldStart else { return }
        (runtime as? any SaveStateRuntime)?.resetTimedStateInterval()
        queue.async { [weak self] in
            self?.scheduler = FrameScheduler()
            self?.lastPrinterActivity = .idle
        }
        let refreshes = makeRefreshes { [weak self] elapsed, interval in
            guard let self else { return }
            let isFirst = self.stateLock.withLock { () -> Bool in
                let pending = self.pendingRefresh
                self.pendingRefresh = ((pending.map { $0.elapsed } ?? 0) + elapsed, interval)
                return pending == nil
            }
            guard isFirst else { return }
            self.queue.async {
                guard let refresh = self.stateLock.withLock({ () -> (elapsed: UInt64, interval: UInt64)? in
                    defer { self.pendingRefresh = nil }
                    return self.pendingRefresh
                }) else { return }
                self.refresh(elapsed: refresh.elapsed, interval: refresh.interval)
            }
        }
        stateLock.withLock { self.refreshes = refreshes }
        refreshes.start()
    }

    /// Returns once the loop has exited, so the caller can pause or stop the runtime without a
    /// frame still in flight. A frame stepped after the pause would fail and end the game. A rewind
    /// under way ends here.
    /// Never call this from the driver's own queue.
    func stop() {
        let refreshes = stateLock.withLock { () -> (any DisplayRefreshSource)? in
            running = false
            rewindRequested = false
            defer { self.refreshes = nil }
            return self.refreshes
        }
        refreshes?.cancel()
        queue.sync { finishRewinding() }
        saveQueue.sync {}
    }

    func setSpeed(_ speed: EmulationSpeed) {
        stateLock.withLock { requestedSpeed = speed }
        queue.async { [weak self] in
            guard let self else { return }
            do { try self.runtime.setSpeed(speed) }
            catch { self.onError?(error) }
        }
    }

    /// Goes back through the game while true, starting at the next refresh, and plays on from there
    /// once false. Set before starting the driver, it rewinds a paused game without playing a frame,
    /// until `stop()`.
    func setRewinding(_ rewinding: Bool) {
        stateLock.withLock { rewindRequested = rewinding }
    }

    /// Clear capture after any frame already in flight has supplied its sensor image.
    /// Call off the driver queue, after invalidating the capture's frame buffer.
    func clearCameraFrame() throws {
        try queue.sync { try runtime.setCameraFrame(nil) }
    }

    /// Runs the frames due since the last display refresh, then shows the newest, so every frame is
    /// presented on a refresh.
    private func refresh(elapsed: UInt64, interval: UInt64) {
        let (isRunning, speed, rewinds) = stateLock.withLock { (running, requestedSpeed, rewindRequested) }
        guard isRunning else { return }
        guard !rewinds else { return rewind(refreshLasting: elapsed) }
        finishRewinding()
        var latest: EmulatorVideoFrame?
        do {
            switch speed {
            case .normal:
                scheduler.addRefresh(lasting: elapsed)
            case .multiplier(let value):
                scheduler.addRefresh(lasting: elapsed, speed: max(0, value))
            case .unlimited:
                break
            }
            if case .unlimited = speed {
                // As many frames as fit in most of a refresh, leaving time to present.
                let deadline = DispatchTime.now().uptimeNanoseconds &+ interval * 3 / 4
                repeat {
                    latest = try runFrame()
                } while DispatchTime.now().uptimeNanoseconds < deadline && stateLock.withLock({ running })
            } else {
                while scheduler.isFrameDue, stateLock.withLock({ running }) {
                    let frame = try runFrame()
                    scheduler.ranFrame(lasting: frame.emulatedNanoseconds)
                    latest = frame
                }
            }
        } catch {
            let refreshes = stateLock.withLock { () -> (any DisplayRefreshSource)? in
                running = false
                defer { self.refreshes = nil }
                return self.refreshes
            }
            refreshes?.cancel()
            onError?(error)
        }
        if let latest { onFrame?(latest) }
    }

    private func rewind(refreshLasting elapsed: UInt64) {
        guard !rewindRefused else { return }
        do {
            if rewindPace == nil {
                try runtime.beginRewind()
                rewindPace = RewindPace()
                onRewindStarted?()
            }
            let distance = rewindPace?.advance(by: elapsed) ?? 0
            let progress = try runtime.rewind(by: distance)
            if progress.rewoundNanoseconds > 0 { rewindPace?.hasGoneBack = true }
            onRewind?(progress)
        } catch {
            rewindRefused = true
            onRewindError?(error)
        }
    }

    /// Ends a rewind under way, and does nothing otherwise. The game goes on without the sound and
    /// rumble left from before, and a recording takes a state, since the game jumped.
    private func finishRewinding() {
        rewindRefused = false
        guard let pace = rewindPace else { return }
        rewindPace = nil
        scheduler = FrameScheduler()
        do { if let copy = try runtime.endRewind() { onRewindKeptSave?(copy) } }
        catch { onRewindError?(error) }
        _ = try? runtime.drainAudio(maxFrames: 1 << 16)
        _ = try? runtime.consumeRumbleAmplitude()
        guard pace.hasGoneBack else { return }
        recordings?.requestState()
        onRewound?()
    }

    private func runFrame() throws -> EmulatorVideoFrame {
        willRunFrame?()
        if let frame = cameraFrames?.current { try runtime.setCameraFrame(frame) }
        if let tilt {
            let value = tilt.tilt
            try runtime.setTilt(x: value.x, y: value.y)
        }
        if let turn { try runtime.setTurnRate(turn.turnRate) }
        let buttons = input.current()
        // A failed state only costs the readouts a later export could take from this chunk.
        let state = recordings?.wantsState() == true ? try? runtime.serializedState() : nil
        let frame = try runtime.stepFrame(input: buttons)
        emulatedNanosecondsSinceSavePoll &+= frame.emulatedNanoseconds
        if emulatedNanosecondsSinceSavePoll >= savePollNanoseconds {
            emulatedNanosecondsSinceSavePoll = 0
            scheduleGameSave()
        }
        if onPrinterOutput != nil {
            do {
                let activity = try runtime.printerActivity()
                if activity != lastPrinterActivity {
                    lastPrinterActivity = activity
                    onPrinterActivity?(activity)
                }
                let prints = try runtime.drainPrinterOutput()
                if !prints.isEmpty { onPrinterOutput?(prints) }
                let events = try runtime.drainPrinterEvents()
                if !events.isEmpty { onPrinterEvents?(events) }
            } catch { onPrinterError?(error) }
        }
        let samples = try runtime.drainAudio(maxFrames: 4096)
        let rumble = try runtime.consumeRumbleAmplitude()
        if !samples.isEmpty { onAudio?(samples) }
        recordings?.append(RecordedFrame(video: frame, input: buttons, samples: samples, state: state))
        if rumble > 0 { onRumble?(rumble) }
        if let colors = try runtime.controllerColors(), colors != lastControllerColors {
            lastControllerColors = colors
            onControllerColors?(colors)
        }
        return frame
    }

    /// Persistence can touch the filesystem and database. Keep it off the frame-pacing queue so a
    /// game that updates SRAM during play cannot hitch every time its periodic save is written.
    private func scheduleGameSave() {
        let shouldSchedule = saveStateLock.withLock { () -> Bool in
            guard !saveCheckInFlight else { return false }
            saveCheckInFlight = true
            return true
        }
        guard shouldSchedule else { return }
        saveQueue.async { [weak self] in
            guard let self else { return }
            defer { self.saveStateLock.withLock { self.saveCheckInFlight = false } }
            guard self.isRunning else { return }
            do {
                var wroteSave = false
                try SessionSaveError.attempting([
                    {
                        if let states = self.runtime as? any SaveStateRuntime {
                            wroteSave = try states.saveTimedStateIfDue()
                        }
                    },
                    {
                        if let states = self.runtime as? any SaveStateRuntime {
                            wroteSave = try states.saveCrashRecoveryIfDue() || wroteSave
                        }
                    },
                    {
                        let wroteBattery = try self.runtime.flushBatteryIfChanged()
                        wroteSave = wroteBattery || wroteSave
                        if wroteBattery, self.runtime.migrationNoticeDue() { self.onMigrationReady?() }
                    },
                ])
                if wroteSave { self.lastSaveFailed = false }
            } catch {
                if !self.lastSaveFailed { self.onSaveError?(error) }
                self.lastSaveFailed = true
            }
        }
    }

}

/// Turns display refreshes into emulated frames at the game's own rate. Each refresh adds the real
/// time since the last one to what the game is owed, and frames run while at least one is owed. On a
/// 60 Hz screen a 59.73 Hz Game Boy shows each frame for one refresh and repeats one about every
/// four seconds.
struct FrameScheduler {
    /// After a stall, a refresh longer than this many frames counts as one frame, so the game
    /// doesn't race to catch up.
    static let maximumLagFrames: UInt64 = 4

    private(set) var owedNanoseconds: UInt64 = 0
    /// The last frame's length. Until a frame has run, its length is unknown and one frame is due.
    private var frameNanoseconds: UInt64?

    var isFrameDue: Bool {
        guard let frameNanoseconds else { return true }
        return owedNanoseconds >= frameNanoseconds
    }

    /// Adds a refresh's real time, scaled by the play speed.
    mutating func addRefresh(lasting elapsed: UInt64, speed: Double = 1) {
        guard let frameNanoseconds else { return }
        let wall = elapsed > frameNanoseconds * Self.maximumLagFrames ? frameNanoseconds : elapsed
        owedNanoseconds &+= UInt64(Double(wall) * speed)
    }

    mutating func ranFrame(lasting duration: UInt64) {
        let duration = max(duration, 1)
        if frameNanoseconds == nil {
            frameNanoseconds = duration
            return
        }
        frameNanoseconds = duration
        owedNanoseconds -= min(owedNanoseconds, duration)
    }
}

/// How fast a held rewind goes: twice the game's speed for the first seconds, to land on a moment,
/// then faster, to reach one further back.
struct RewindPace {
    static let speed: UInt64 = 2
    static let laterSpeed: UInt64 = 8
    static let laterAfter: UInt64 = 3_000_000_000
    /// After a stall, a refresh counts as no more than this.
    static let maximumLag: UInt64 = 100_000_000

    private var held: UInt64 = 0
    /// Whether the game has gone back at all since rewinding started.
    var hasGoneBack = false

    /// The game time to go back for a refresh lasting `elapsed`.
    mutating func advance(by elapsed: UInt64) -> UInt64 {
        let elapsed = min(elapsed, Self.maximumLag)
        defer { held += elapsed }
        return elapsed * (held < Self.laterAfter ? Self.speed : Self.laterSpeed)
    }
}

/// Reports each refresh with the time since the previous one and the length of the next, in
/// nanoseconds.
typealias DisplayRefreshHandler = @Sendable (_ elapsed: UInt64, _ interval: UInt64) -> Void

/// What paces the frame loop. `cancel()` is safe from any thread, and no refresh is reported after
/// it returns.
protocol DisplayRefreshSource: AnyObject, Sendable {
    func start()
    func cancel()
}

/// Reports each display refresh from its own thread, with the time since the previous refresh and
/// the length of the next one, both from the display's clock. A busy main thread can't delay it.
/// Allows up to 120 Hz on ProMotion screens, where a repeated frame lasts half as long, and drops
/// to 60 Hz while Low Power Mode is on or the device runs hot.
final class DisplayRefreshThread: NSObject, DisplayRefreshSource, @unchecked Sendable {
    private let handler: DisplayRefreshHandler
    private let lock = NSLock()
    private var cancelled = false
    private var link: CADisplayLink?
    private var runLoop: CFRunLoop?
    private var lastTimestamp: CFTimeInterval?
    /// What the display should be asked for now, and what the link was last given. Both guarded by
    /// `lock`; the link is only touched on its own thread, so a change waits for the next refresh.
    private var frameRate = PresentationFrameRate.current()
    private var appliedFrameRate: PresentationFrameRate?
    private var observers: [NSObjectProtocol] = []

    init(handler: @escaping DisplayRefreshHandler) {
        self.handler = handler
    }

    func start() {
        let names: [Notification.Name] = [.NSProcessInfoPowerStateDidChange, ProcessInfo.thermalStateDidChangeNotification]
        lock.withLock {
            guard !cancelled else { return }
            frameRate = .current()
            observers = names.map { name in
                NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { [weak self] _ in
                    self?.powerStateChanged()
                }
            }
        }
        let thread = Thread { [self] in run() }
        thread.name = "Gameplay.DisplayRefresh"
        thread.qualityOfService = .userInteractive
        thread.start()
    }

    func cancel() {
        let (link, runLoop, tokens) = lock.withLock { () -> (CADisplayLink?, CFRunLoop?, [NSObjectProtocol]) in
            cancelled = true
            defer { observers = [] }
            return (self.link, self.runLoop, observers)
        }
        for token in tokens { NotificationCenter.default.removeObserver(token) }
        link?.invalidate()
        // Removing the link doesn't wake a run loop waiting on another thread, so stop it too.
        if let runLoop { CFRunLoopStop(runLoop) }
    }

    private func run() {
        let link = CADisplayLink(target: self, selector: #selector(refreshed(_:)))
        let started = lock.withLock { () -> Bool in
            guard !cancelled else { return false }
            link.preferredFrameRateRange = frameRate.range
            appliedFrameRate = frameRate
            self.link = link
            runLoop = CFRunLoopGetCurrent()
            return true
        }
        guard started else { return }
        link.add(to: .current, forMode: .common)
        while !lock.withLock({ cancelled }) {
            RunLoop.current.run(mode: .default, before: .distantFuture)
        }
    }

    private func powerStateChanged() {
        let rate = PresentationFrameRate.current()
        lock.withLock { frameRate = rate }
    }

    /// Reports under the lock, so `cancel()` waits out a report in progress. The handler must not
    /// call `cancel()`.
    @objc private func refreshed(_ link: CADisplayLink) {
        lock.lock()
        defer { lock.unlock() }
        guard !cancelled else { return }
        if appliedFrameRate != frameRate {
            link.preferredFrameRateRange = frameRate.range
            appliedFrameRate = frameRate
        }
        let elapsed = lastTimestamp.map { max(0, link.timestamp - $0) } ?? 0
        lastTimestamp = link.timestamp
        let interval = max(0, link.targetTimestamp - link.timestamp)
        handler(UInt64(elapsed * 1_000_000_000), UInt64(interval * 1_000_000_000))
    }
}
