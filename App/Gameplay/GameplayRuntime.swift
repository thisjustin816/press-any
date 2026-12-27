import EmulationCore
import EmulationSession
import EmulatorDomain
import Foundation
import GameplayInput
import QuickPlay

/// Small app-facing runtime contract shared by permanent library sessions and Quick Play.
///
/// UIKit/Metal/GameController code depends on this protocol instead of knowing which
/// persistence model is underneath the emulation session.
protocol GameplayRuntime: AnyObject {
    var currentFrame: EmulatorVideoFrame? { get }
    var playtimeSeconds: Double { get }

    func stepFrame(input: EmulatorInputState) throws -> EmulatorVideoFrame
    func drainAudio(maxFrames: Int) throws -> [StereoSample]
    /// The open game's state as its core serializes it, saved nowhere. Recordings keep one at the
    /// start of each chunk.
    func serializedState() throws -> Data
    func setSpeed(_ speed: EmulationSpeed) throws
    /// Applies a changed Button Bounce to the open game without restarting it.
    func setButtonBounce(_ enabled: Bool) throws
    /// Applies a changed audio filter to the open game without restarting it.
    func setAudioFilter(_ filter: AudioFilter) throws
    /// Turns the Super Game Boy border on or off on the open game without restarting it.
    func setSuperGameBoyBorder(_ enabled: Bool) throws
    func setDisplaySettings(
        colorCorrection: ColorCorrection,
        dmgPalette: ScreenPalette,
        advanceColors: AdvanceColors
    ) throws -> EmulatorVideoFrame?
    func consumeRumbleAmplitude() throws -> Double
    /// The colors the game gave the on-screen controller since it started.
    func controllerColors() throws -> ControllerColors?
    /// How many seconds of play to keep for rewinding, zero for none.
    func setRewindLength(seconds: Int) throws
    /// Frees part of what rewinding keeps, when the device runs short of memory.
    func shrinkRewindHistory() throws
    /// Between these two calls, `rewind(by:)` goes back through the game, running or paused, and no
    /// frame is stepped.
    func beginRewind() throws
    /// Returns the name of the copy that keeps the game's newer save, when going back passed one.
    func endRewind() throws -> String?
    func rewind(by nanoseconds: UInt64) throws -> RewindProgress
    var supportsPrinter: Bool { get }
    func setPrinterConnected(_ connected: Bool) throws
    func drainPrinterOutput() throws -> [PrinterOutput]
    func printerActivity() throws -> PrinterActivity
    /// What the printer made of the game's traffic since the last call.
    func drainPrinterEvents() throws -> [PrinterEvent]
    var hasCamera: Bool { get }
    func setCameraFrame(_ frame: CameraFrame?) throws
    var hasTiltSensor: Bool { get }
    func setTilt(x: Double, y: Double) throws
    var hasTurnSensor: Bool { get }
    func setTurnRate(_ radiansPerSecond: Double) throws
    var hasLightSensor: Bool { get }
    func setSunlight(_ sunlight: Sunlight) throws

    func pause() throws
    func resume() throws
    func background() throws
    @discardableResult func foreground(policy: AutoResumePolicy) throws -> Bool
    func stop(createAutoState: Bool) throws
    /// Retries a failed stop, or with `discardUnsaved` closes without the writes that failed.
    func stop(createAutoState: Bool, discardUnsaved: Bool) throws
    /// Writes the game's save once it changes, checking at most every few seconds of play.
    @discardableResult func flushBatteryIfChanged() throws -> Bool
    /// True once per game when a GB Studio save is ready to carry over: the Build has saved into a
    /// profile that waits for it. The player may close the game to finish it, or keep playing.
    func migrationNoticeDue() -> Bool
    /// Starts the game again from its boot, keeping its save. Stop the frame loop first.
    func restart() throws
    /// The hardware the game would run on now, when the Model setting has changed it since the game
    /// started; `restart()` switches to it.
    func changedHardwareModel() -> HardwareModel?
}

extension GameplayRuntime {
    func controllerColors() throws -> ControllerColors? { nil }
    var supportsPrinter: Bool { false }
    func setPrinterConnected(_ connected: Bool) throws {}
    func drainPrinterOutput() throws -> [PrinterOutput] { [] }
    func printerActivity() throws -> PrinterActivity { .idle }
    func drainPrinterEvents() throws -> [PrinterEvent] { [] }
    var hasCamera: Bool { false }
    func setCameraFrame(_ frame: CameraFrame?) throws {}
    var hasTiltSensor: Bool { false }
    func setTilt(x: Double, y: Double) throws {}
    var hasTurnSensor: Bool { false }
    func setTurnRate(_ radiansPerSecond: Double) throws {}
    var hasLightSensor: Bool { false }
    func setSunlight(_ sunlight: Sunlight) throws {}
    func setRewindLength(seconds: Int) throws {}
    func shrinkRewindHistory() throws {}
    func beginRewind() throws {}
    func endRewind() throws -> String? { nil }
    func rewind(by nanoseconds: UInt64) throws -> RewindProgress {
        RewindProgress(frame: nil, rewoundNanoseconds: 0, remainingNanoseconds: 0)
    }

    /// Quick Play always runs on Automatic.
    func changedHardwareModel() -> HardwareModel? { nil }
    func migrationNoticeDue() -> Bool { false }
}

extension SaveStateRuntime {
    /// A runtime that can't tell lets the load decide.
    func hardwareFamilyNeeded(for state: SaveState) -> HardwareFamily? { nil }
}

/// Library sessions also keep manual save states. Quick Play does not, since nothing in its
/// sandbox outlives the session unless it is promoted.
protocol SaveStateRuntime: GameplayRuntime {
    /// The hardware family the state was made on when the game runs on another, so it won't load.
    func hardwareFamilyNeeded(for state: SaveState) -> HardwareFamily?
    func resetTimedStateInterval()
    @discardableResult func saveTimedStateIfDue() throws -> Bool
    @discardableResult func saveCrashRecoveryIfDue() throws -> Bool
    func saveManualState(label: String?) throws -> SaveState
    func saveQuickState() throws -> SaveState
    func saveSlotState(slot: Int) throws -> SaveState
    func saveStates() throws -> [SaveState]
    func loadState(_ saveState: SaveState) throws
    /// Whether loading the state would take back a newer game save.
    func loadingWouldRollBackSave(_ saveState: SaveState) throws -> Bool
    /// Keeps the current save as "<profile> before loading state", then loads the state.
    @discardableResult func loadStateKeepingCopy(_ saveState: SaveState) throws -> SaveProfile?
    /// Puts the game back where it was before the last state was loaded.
    func undoLoadingState() throws
    func thumbnailData(for state: SaveState) -> Data?
}

extension EmulationSession: SaveStateRuntime {}
extension QuickPlayRuntimeSession: GameplayRuntime {}

final class GameplayInputAccumulator: @unchecked Sendable {
    private let lock = NSLock()
    private var touch = EmulatorInputState()
    private var controller = EmulatorInputState()
    /// A screenshot scene's button script, set for each frame as it runs.
    private var scripted = EmulatorInputState()
    private var directions = OpposingDirections()
    private var resolved = EmulatorInputState()

    func setTouch(_ input: EmulatorInputState) {
        update { touch = input }
    }

    func setController(_ input: EmulatorInputState) {
        update { controller = input }
    }

    func setScripted(_ input: EmulatorInputState) {
        update { scripted = input }
    }

    func resetTouch() {
        setTouch(.init())
    }

    func resetController() {
        setController(.init())
    }

    func current() -> EmulatorInputState {
        lock.withLock { resolved }
    }

    /// Resolves at every change rather than every frame, so the order of two quick presses is kept.
    private func update(_ change: () -> Void) {
        lock.withLock {
            change()
            resolved = directions.resolve(EmulatorInputState(
                up: touch.up || controller.up || scripted.up,
                down: touch.down || controller.down || scripted.down,
                left: touch.left || controller.left || scripted.left,
                right: touch.right || controller.right || scripted.right,
                a: touch.a || controller.a || scripted.a,
                b: touch.b || controller.b || scripted.b,
                start: touch.start || controller.start || scripted.start,
                select: touch.select || controller.select || scripted.select,
                l: touch.l || controller.l || scripted.l,
                r: touch.r || controller.r || scripted.r
            ))
        }
    }
}
