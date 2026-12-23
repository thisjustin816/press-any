import EmulationCore
import EmulationSession
import EmulatorDomain
import Foundation
import SwiftUI

/// What the game menu's Link Cable does.
enum GameplayLinkCable {
    /// Shows the screen that plays the games next. It gets whether Fast Forward was on.
    typealias Show = @MainActor (_ fastForward: Bool) -> Void
    /// Links the open game to the one given, resuming that one where it was left when asked to.
    typealias Link = @MainActor (LaunchContext, _ resume: Bool) throws -> Void

    case unplugged(Unplugged)
    case linked(Linked)

    struct Unplugged {
        /// Makes the sheet that picks the second game and links it with what it's given.
        let makePicker: @MainActor (@escaping Link) -> AnyView
        /// Starts the second game and plugs the cable in while the open game's frames are stopped.
        let link: @MainActor (LaunchContext, _ resume: Bool) throws -> Show
    }

    struct Linked {
        /// Whether the game on screen is the one the cable was plugged in from.
        let showsFirst: Bool
        let shownName: String
        let otherName: String
        /// The game that unplugging closes.
        let secondName: String
        let showOther: Show
        /// Saves and closes the second game. When its save can't be written, the games stay linked.
        let unplug: @MainActor () throws -> Void
        /// Shows the first game on its own, once unplugged.
        let showFirst: Show
    }
}

/// One of two linked games as the gameplay screen plays it. Frames, speed, pausing, saving and
/// closing reach both games; everything else is the shown game's. It has no save states and no
/// printer, whose place the cable takes.
final class LinkedGameplayRuntime: GameplayRuntime {
    private let games: LinkedGames
    private let side: LinkedGames.Side
    /// The game shown.
    let session: EmulationSession

    init(games: LinkedGames, side: LinkedGames.Side) {
        self.games = games
        self.side = side
        session = games.session(side)
    }

    var currentFrame: EmulatorVideoFrame? { session.currentFrame }
    var playtimeSeconds: Double { session.playtimeSeconds }

    func stepFrame(input: EmulatorInputState) throws -> EmulatorVideoFrame {
        try games.stepFrame(input: input, showing: side)
    }

    func setSpeed(_ speed: EmulationSpeed) throws { try games.setSpeed(speed) }
    func pause() throws { try games.pause() }
    func resume() throws { try games.resume() }
    func background() throws { try games.background() }
    func foreground(policy: AutoResumePolicy) throws -> Bool { try games.foreground(policy: policy) }
    func flushBatteryIfChanged() throws -> Bool { try games.flushBatteriesIfChanged() }

    func stop(createAutoState: Bool) throws {
        try stop(createAutoState: createAutoState, discardUnsaved: false)
    }

    func stop(createAutoState: Bool, discardUnsaved: Bool) throws {
        try games.stop(createAutoState: createAutoState, discardUnsaved: discardUnsaved)
    }

    func drainAudio(maxFrames: Int) throws -> [StereoSample] { try session.drainAudio(maxFrames: maxFrames) }
    func consumeRumbleAmplitude() throws -> Double { try session.consumeRumbleAmplitude() }
    func controllerColors() throws -> ControllerColors? { try session.controllerColors() }
    func serializedState() throws -> Data { throw EmulationSessionError.unavailableWhileLinked }
    func setButtonBounce(_ enabled: Bool) throws { try session.setButtonBounce(enabled) }
    func setAudioFilter(_ filter: AudioFilter) throws { try session.setAudioFilter(filter) }
    func setSuperGameBoyBorder(_ enabled: Bool) throws { try session.setSuperGameBoyBorder(enabled) }

    func setDisplaySettings(
        colorCorrection: ColorCorrection, dmgPalette: ScreenPalette, advanceColors: AdvanceColors
    ) throws -> EmulatorVideoFrame? {
        try session.setDisplaySettings(
            colorCorrection: colorCorrection, dmgPalette: dmgPalette, advanceColors: advanceColors
        )
    }

    var hasCamera: Bool { session.hasCamera }
    func setCameraFrame(_ frame: CameraFrame?) throws { try session.setCameraFrame(frame) }
    var hasTiltSensor: Bool { session.hasTiltSensor }
    func setTilt(x: Double, y: Double) throws { try session.setTilt(x: x, y: y) }
    var hasTurnSensor: Bool { session.hasTurnSensor }
    func setTurnRate(_ radiansPerSecond: Double) throws { try session.setTurnRate(radiansPerSecond) }
    var hasLightSensor: Bool { session.hasLightSensor }
    func setSunlight(_ sunlight: Sunlight) throws { try session.setSunlight(sunlight) }

    func restart() throws { try session.restart() }

    /// A changed Model waits for the game's next start or Restart. Following it as soon as Settings
    /// closes would restart the game with no Auto State of where it was.
    func changedHardwareModel() -> HardwareModel? { nil }

    /// Closing carries progress over into the first game's save only.
    func migrationNoticeDue() -> Bool { side == .first && session.migrationNoticeDue() }
}
