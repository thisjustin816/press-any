import AVFoundation
import CallKit
import EmulationCore
import EmulatorDomain
import Foundation
import GameplayAudio
import os

/// Only connection state affects playback. A connected call on hold still counts.
struct GameAudioCall {
    let connected: Bool
    let ended: Bool

    static func mixerVolume(for mode: SoundMode, calls: [GameAudioCall]) -> Float {
        if mode == .alwaysOff || calls.contains(where: { $0.connected && !$0.ended }) { return 0 }
        return 1
    }
}

/// Feeds game sound to an AVAudioSourceNode at SameBoy's configured 48 kHz, through a small
/// buffer that grows when the device can't keep up (`AdaptiveAudioBuffer`).
final class AudioOutputEngine: NSObject, CXCallObserverDelegate, @unchecked Sendable {
    /// The rate the core's samples come at.
    static let sampleRate = 48_000

    private let engine = AVAudioEngine()
    private let callObserver = CXCallObserver()
    private var soundMode = SoundMode.followSilentSwitch
    private let lock = NSLock()
    private var buffer = AdaptiveAudioBuffer()
    private var sourceNode: AVAudioSourceNode?
    /// Plays the game's sound faster or slower along with the game, with the pitch following it.
    private let varispeed = AVAudioUnitVarispeed()
    /// Whether sound is dropped instead of played, as while Fast Forward or Slow Motion is muted. Guarded by `lock`.
    private var discardsSound = false
    /// Whether gameplay wants sound. A route change or an interruption stops the engine on its own,
    /// and this decides whether to start it again. Touched only on the main queue.
    private var wantsRunning = false
    private var observers: [NSObjectProtocol] = []
    /// How many times buffered sound was dropped by a speed change, a pause or a stop. Guarded by
    /// `lock`.
    private var clears = 0
    /// The counts at the last report, and when it was made. Touched only by `enqueue`.
    private var reported = AudioReport()
    private var lastReport = DispatchTime.now()
    private static let log = Logger(subsystem: "Gameplay", category: "Audio")
    /// Called on the main queue when sound is cut off in a way the player should notice: a call,
    /// an alarm or Siri interrupted the game, or the output device went away, as when headphones
    /// come out. The owner pauses the game, and pausing keeps the engine from starting itself again.
    /// Set and called on the main queue.
    var onDisturbance: (@MainActor () -> Void)?

    /// Sets how game sound relates to the silent switch and other apps' audio. Call before start.
    func apply(_ mode: SoundMode) {
        let session = AVAudioSession.sharedInstance()
        // Every mode mixes with other apps' audio. An exclusive category is interrupted whenever
        // the system plays sound of its own, and each interruption pauses the game.
        switch mode {
        case .followSilentSwitch:
            // Ambient is silenced by the switch.
            try? session.setCategory(.ambient)
        case .alwaysOn:
            try? session.setCategory(.playback, mode: .default, options: .mixWithOthers)
        case .alwaysOff:
            try? session.setCategory(.ambient)
        }
        // Ask for short hardware buffers, about 10 ms, to keep latency low.
        try? session.setPreferredIOBufferDuration(0.01)
        soundMode = mode
        refreshMixerVolume()
    }

    func callObserver(_ callObserver: CXCallObserver, callChanged call: CXCall) {
        // One call ending can leave another connected. Read the current list on the main queue.
        refreshMixerVolume()
    }

    #if DEBUG
    var testCalls: [GameAudioCall]? {
        didSet { refreshMixerVolume() }
    }
    var testMixerVolume: Float { engine.mainMixerNode.outputVolume }
    #endif

    private var currentCalls: [GameAudioCall] {
        #if DEBUG
        if let testCalls { return testCalls }
        #endif
        return callObserver.calls.map { GameAudioCall(connected: $0.hasConnected, ended: $0.hasEnded) }
    }

    private func refreshMixerVolume() {
        let calls = currentCalls
        engine.mainMixerNode.outputVolume = GameAudioCall.mixerVolume(for: soundMode, calls: calls)
    }

    func start() throws {
        wantsRunning = true
        observeSystemChanges()
        callObserver.setDelegate(self, queue: .main)
        refreshMixerVolume()
        guard !engine.isRunning else { return }
        guard sourceNode == nil else {
            try engine.start()
            return
        }
        let format = AVAudioFormat(standardFormatWithSampleRate: Double(Self.sampleRate), channels: 2)!
        let source = AVAudioSourceNode(format: format) { [weak self] _, _, frameCount, audioBufferList -> OSStatus in
            guard let self else { return noErr }
            let buffers = UnsafeMutableAudioBufferListPointer(audioBufferList)
            guard buffers.count >= 2,
                  let left = buffers[0].mData?.assumingMemoryBound(to: Float.self),
                  let right = buffers[1].mData?.assumingMemoryBound(to: Float.self) else {
                return noErr
            }

            self.lock.lock()
            defer { self.lock.unlock() }
            self.buffer.read(frameCount: Int(frameCount), left: left, right: right)
            return noErr
        }

        sourceNode = source
        engine.attach(source)
        engine.attach(varispeed)
        engine.connect(source, to: varispeed, format: format)
        engine.connect(varispeed, to: engine.mainMixerNode, format: format)
        engine.prepare()
        try engine.start()
    }

    func enqueue(_ newSamples: [StereoSample]) {
        guard !newSamples.isEmpty else { return }
        lock.lock()
        if !discardsSound { buffer.write(newSamples) }
        let now = DispatchTime.now()
        let due = now.uptimeNanoseconds - lastReport.uptimeNanoseconds >= 1_000_000_000
        let current = due ? AudioReport(buffer: buffer, clears: clears) : nil
        lock.unlock()
        guard let current else { return }
        lastReport = now
        report(current)
    }

    /// Logs a second in which playback ran dry, skipped stale sound, played silence or was cleared,
    /// so a gap in a quiet game can be traced from the device log
    /// (`log collect --device`, then the Gameplay subsystem's Audio category).
    private func report(_ current: AudioReport) {
        let last = reported
        reported = current
        let shortfalls = current.shortfalls - last.shortfalls
        let skips = current.skips - last.skips
        let quiet = current.quietFrames - last.quietFrames
        let clears = current.clears - last.clears
        guard shortfalls + skips + quiet + clears > 0 else { return }
        Self.log.notice("""
        shortfalls \(shortfalls), skips \(skips), quiet frames \(quiet), clears \(clears), \
        written \(current.written - last.written), read \(current.read - last.read), \
        buffered \(current.buffered) of target \(current.target)
        """)
    }

    /// Matches the sound to the game's speed. Sound that follows the speed plays faster or slower with
    /// the game, which the varispeed unit can do from 0.25× to 4×. At other speeds, and when muted,
    /// the sound is dropped so none builds up to play late.
    func setSpeed(_ speed: EmulationSpeed, soundFollows: Bool) {
        var rate: Float = 1
        var discards = false
        switch speed {
        case .normal:
            break
        case .multiplier(let multiplier):
            if soundFollows, (0.25...4).contains(multiplier) {
                rate = Float(multiplier)
            } else {
                discards = true
            }
        case .unlimited:
            discards = true
        }
        varispeed.rate = rate
        lock.withLock { discardsSound = discards }
        // Sound buffered at the old speed would play late at the new one.
        clearBuffer()
    }

    /// Drops the sound waiting to play, which fades out, as when the game stops making any. Safe from
    /// any thread.
    func clearBuffer() {
        lock.withLock {
            buffer.removeAll()
            clears += 1
        }
    }

    /// Drops the buffered sound too, so resuming waits for the buffer to fill again rather than
    /// playing what's left and counting the wait for new sound as the device falling behind.
    func pause() {
        wantsRunning = false
        engine.pause()
        lock.lock()
        // The output has stopped, so nothing is left to fade.
        buffer.removeAll(fadeOut: false)
        clears += 1
        lock.unlock()
    }

    func resume() throws {
        refreshMixerVolume()
        wantsRunning = true
        if !engine.isRunning { try engine.start() }
    }

    func stop() {
        wantsRunning = false
        callObserver.setDelegate(nil, queue: nil)
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
        observers.removeAll()
        engine.stop()
        lock.lock()
        buffer.removeAll(fadeOut: false)
        clears += 1
        lock.unlock()
    }

    /// Headphones, Bluetooth and other route changes reconfigure the engine and stop it, and a call
    /// or Siri interrupts it. Either way it stays silent until started again, unless the game is
    /// still meant to run, as when the scene alone was covered. An interruption that begins or an
    /// output device that goes away also tells the owner, which pauses the game.
    private func observeSystemChanges() {
        guard observers.isEmpty else { return }
        let center = NotificationCenter.default
        observers.append(center.addObserver(
            forName: .AVAudioEngineConfigurationChange,
            object: engine,
            queue: .main
        ) { [weak self] _ in
            self?.restartIfWanted()
        })
        observers.append(center.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let raw = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            switch raw.flatMap(AVAudioSession.InterruptionType.init(rawValue:)) {
            case .began:
                // iOS reports a suspension that already ended as an interruption when the app
                // returns. The scene events and Resume Games handled that one.
                let reason = (notification.userInfo?[AVAudioSessionInterruptionReasonKey] as? UInt)
                    .flatMap(AVAudioSession.InterruptionReason.init(rawValue:))
                if reason != .appWasSuspended { self?.notifyDisturbance() }
            case .ended: self?.restartIfWanted()
            default: break
            }
        })
        observers.append(center.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let raw = notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
            if raw.flatMap(AVAudioSession.RouteChangeReason.init(rawValue:)) == .oldDeviceUnavailable {
                self?.notifyDisturbance()
            }
        })
    }

    /// Runs on the main queue, which the observers above ask for.
    private func notifyDisturbance() {
        MainActor.assumeIsolated { onDisturbance?() }
    }

    private func restartIfWanted() {
        guard wantsRunning else { return }
        refreshMixerVolume()
        guard !engine.isRunning else { return }
        try? engine.start()
    }
}

/// The buffer's running counts, for the once-a-second report.
private struct AudioReport {
    var shortfalls = 0
    var skips = 0
    var quietFrames = 0
    var clears = 0
    var written = 0
    var read = 0
    var buffered = 0
    var target = 0

    init() {}

    init(buffer: AdaptiveAudioBuffer, clears: Int) {
        shortfalls = buffer.shortfalls
        skips = buffer.skippedBursts
        quietFrames = buffer.quietFrames
        self.clears = clears
        written = buffer.framesWritten
        read = buffer.framesRead
        buffered = buffer.bufferedFrames
        target = buffer.targetFrames
    }
}
