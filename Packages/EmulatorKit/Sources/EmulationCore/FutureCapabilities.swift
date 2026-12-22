import Foundation

// Capabilities a core may offer beyond EmulatorCore. The app checks for one with a cast
// (`core as? RewindCapability`), so a core without it needs nothing. SameBoy and mGBA implement
// cheats, and SameBoy camera input and printing. Rewind's contract follows the spec, and the rest get theirs
// when their feature is built, so none commits to one core's API.

/// A core that can step back through recent frames.
public protocol RewindCapability: AnyObject {
    /// Keeps up to `seconds` of history within `memoryBudgetBytes`. Zero seconds turns it off.
    func configureRewind(seconds: Double, memoryBudgetBytes: Int)
    /// Records the state after the frame just run.
    func pushRewindFrame() throws
    /// Steps back one recorded frame. Returns false when there's no history left.
    func rewindFrame() throws -> Bool
}

/// A core that can apply cheat codes in the formats its system's cheat devices used. Codes stay
/// through a reset and a state load, and only change when the set is replaced.
public protocol CheatCapability: AnyObject {
    /// Replaces every active cheat with these, each a list of codes that apply together. If the core
    /// can't read one of them, it throws and keeps the cheats it had.
    func setCheats(_ cheats: [[String]]) throws
    /// Turns the active codes on or off as a whole, keeping them.
    func setCheatsEnabled(_ enabled: Bool)
    /// The index of the first code of one cheat that the core can't read, or nil when it reads them
    /// all. A code can depend on the ones before it. Works before any image is loaded, and applies
    /// nothing.
    func firstUnreadableCode(in codes: [String]) -> Int?
}

/// A core whose memory can be read and written. Its contract is defined with v1 memory search.
public protocol MemoryAccessCapability: AnyObject {}

/// A core with a cartridge real-time clock the app can set. Its contract is defined in v1.
public protocol RTCCapability: AnyObject {}

/// A core that can connect to another of its kind over a link cable. Both then run together, on the
/// worker that serializes the first one's operations, and neither makes or loads a state.
public protocol LinkCableCapability: AnyObject {
    /// Connects this console, as player 1, to another with a game loaded. Both games keep running.
    func connectLinkCable(to other: any EmulatorCore) throws
    /// Disconnects both consoles, called on either one.
    func disconnectLinkCable()
    var isLinkCableConnected: Bool { get }
    /// Runs both consoles for one of player 1's frames. Called on player 1.
    func runLinkedFrame(input: EmulatorInputState, otherInput: EmulatorInputState) throws -> LinkedVideoFrames
}

/// The pictures of two linked consoles.
public struct LinkedVideoFrames: Sendable {
    public let first: EmulatorVideoFrame
    /// The second console's latest finished picture, which can repeat.
    public let second: EmulatorVideoFrame

    public init(first: EmulatorVideoFrame, second: EmulatorVideoFrame) {
        self.first = first
        self.second = second
    }
}
