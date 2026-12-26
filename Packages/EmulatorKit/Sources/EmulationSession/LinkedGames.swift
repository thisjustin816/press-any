import EmulationCore
import EmulatorApplication
import EmulatorDomain
import Foundation

/// Two open games with a link cable between them, played on one screen: the player sees, hears and
/// controls one while the other runs along with no buttons held. Each keeps its own Save Profile.
public final class LinkedGames: @unchecked Sendable {
    public enum Side: Sendable {
        /// The game the cable was plugged in from, which plays on when it comes out.
        case first
        case second

        public var other: Side { self == .first ? .second : .first }
    }

    public let first: EmulationSession
    public let second: EmulationSession

    /// Plugs the cable in. Both games are open, with their frame loops stopped.
    public init(first: EmulationSession, second: EmulationSession) throws {
        self.first = first
        self.second = second
        try first.plugCable(into: second)
    }

    public func session(_ side: Side) -> EmulationSession {
        side == .first ? first : second
    }

    /// Runs both games for a frame and returns the picture of the one `side` shows.
    public func stepFrame(input: EmulatorInputState, showing side: Side) throws -> EmulatorVideoFrame {
        let idle = EmulatorInputState()
        let frames = try first.stepLinkedFrame(
            input: side == .first ? input : idle, otherInput: side == .first ? idle : input
        )
        // The other game's sound and rumble are dropped, so none is waiting when it is shown.
        let unseen = session(side.other)
        _ = try unseen.drainAudio(maxFrames: 4096)
        _ = try unseen.consumeRumbleAmplitude()
        return side == .first ? frames.first : frames.second
    }

    public func setSpeed(_ speed: EmulationSpeed) throws {
        try first.setSpeed(speed)
        try second.setSpeed(speed)
    }

    public func pause() throws {
        try first.pause()
        try second.pause()
    }

    public func resume() throws {
        try second.resume()
        try first.resume()
    }

    public func background() throws {
        try SessionSaveError.attempting([first.background, second.background])
    }

    /// Returns true when both games resumed. `.ask` and `.never` leave them paused.
    @discardableResult
    public func foreground(policy: AutoResumePolicy) throws -> Bool {
        let resumed = try second.foreground(policy: policy)
        return try first.foreground(policy: policy) && resumed
    }

    /// Writes each game's save if it changed, and returns true when either was written.
    @discardableResult
    public func flushBatteriesIfChanged() throws -> Bool {
        var wrote = false
        try SessionSaveError.attempting([first, second].map { session in
            { wrote = try session.flushBatteryIfChanged() || wrote }
        })
        return wrote
    }

    /// Takes the cable out, saves and closes the second game, and leaves the first one open. When
    /// the second game's save can't be written, nothing changes and both stay linked.
    public func unplug() throws {
        _ = try second.flushBattery()
        try first.unplugCable()
        do {
            try second.stop(createAutoState: true)
        } catch {
            // Its save is written. An Auto State or playtime that isn't doesn't keep it open.
            try second.stop(createAutoState: false, discardUnsaved: true)
        }
    }

    /// Takes the cable out and closes both games. When saving one fails, calling this again retries
    /// that one.
    public func stop(createAutoState: Bool, discardUnsaved: Bool) throws {
        try SessionSaveError.attempting([second, first].map { session in
            { try session.stop(createAutoState: createAutoState, discardUnsaved: discardUnsaved) }
        })
    }
}
