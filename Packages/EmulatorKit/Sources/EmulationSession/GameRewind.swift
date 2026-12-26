import EmulationCore
import Foundation

/// Where rewinding has brought a game.
public struct RewindProgress: Equatable, Sendable {
    /// The picture there, or nil when the game hasn't gone back far enough for a new one.
    public let frame: EmulatorVideoFrame?
    /// Game time gone back since rewinding began.
    public let rewoundNanoseconds: UInt64
    /// Game time that can still be gone back.
    public let remainingNanoseconds: UInt64

    public init(frame: EmulatorVideoFrame?, rewoundNanoseconds: UInt64, remainingNanoseconds: UInt64) {
        self.frame = frame
        self.rewoundNanoseconds = rewoundNanoseconds
        self.remainingNanoseconds = remainingNanoseconds
    }
}

/// Keeps a running game's recent states and goes back through them. Every state is the whole
/// machine, so the game goes on from any of them as it did then. Call it only from the queue that
/// owns the core.
package final class GameRewind: @unchecked Sendable {
    /// Game time between states, about four frames: 30 pictures a second at twice the game's speed.
    static let interval: UInt64 = 66_000_000
    /// Room for several minutes of most games. A game that changes more of its memory keeps less.
    static let memoryBudgetBytes = 64 << 20

    private var history = RewindHistory(capacityNanoseconds: 0, memoryBudgetBytes: GameRewind.memoryBudgetBytes)
    /// The game time now, on the history's own clock, which goes back with the game.
    private var position: UInt64 = 0
    private var startPosition: UInt64 = 0
    /// Time asked for that no state has been reached for yet.
    private var owed: UInt64 = 0

    package init() {}

    var isEnabled: Bool { history.capacityNanoseconds > 0 }
    var bytes: Int { history.bytes }
    package var availableNanoseconds: UInt64 { history.oldestPosition.map { position - $0 } ?? 0 }

    /// Keeps `seconds` of game time, or nothing for zero or a core that can't show a loaded state.
    package func setLength(seconds: Int, core: any EmulatorCore) {
        history.capacityNanoseconds = core is any RewindCapability ? UInt64(max(0, seconds)) * 1_000_000_000 : 0
    }

    package func removeAll() { history.removeAll() }
    package func removeOlderHalf() { history.removeOlderHalf() }

    /// Counts a frame the game ran, and keeps its state when one is due. A core that can't give a
    /// state costs only the history.
    package func ranFrame(lasting nanoseconds: UInt64, core: any EmulatorCore) {
        guard isEnabled else { return }
        position &+= nanoseconds
        if let newest = history.newestPosition, position - newest < Self.interval { return }
        guard let state = try? core.serializeState() else { return history.removeAll() }
        history.append(state, at: position)
    }

    package func begin() {
        startPosition = position
        owed = 0
    }

    /// Goes back `nanoseconds` more, to the nearest state that isn't past it.
    package func goBack(_ nanoseconds: UInt64, core: any EmulatorCore) throws -> RewindProgress {
        owed &+= nanoseconds
        let target = position - min(position, owed)
        var frame: EmulatorVideoFrame?
        // The newest state is behind the game by up to an interval, so it's the first stop.
        let newest = history.newestPosition.flatMap { $0 < position && $0 >= target ? $0 : nil }
        if let reached = history.goBack(to: target) ?? newest, let state = history.newestState {
            do {
                try core.deserializeState(state)
                frame = try (core as? any RewindCapability)?.pictureOfLoadedState()
            } catch {
                history.removeAll()
                throw error
            }
            owed -= position - reached
            position = reached
        }
        if availableNanoseconds == 0 { owed = 0 }
        return RewindProgress(
            frame: frame, rewoundNanoseconds: startPosition - position, remainingNanoseconds: availableNanoseconds
        )
    }
}
