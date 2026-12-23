import Foundation

/// What one console sends the other in a single link cable transfer.
public struct LinkTransfer: Equatable, Sendable {
    /// All ones when the console takes no part in it.
    public var value: UInt32
    /// The core's number for the kind of transfer.
    public var mode: Int32
    /// The console's own clock, in cycles since the cable went in.
    public var time: UInt64

    public init(value: UInt32, mode: Int32, time: UInt64) {
        self.value = value
        self.mode = mode
        self.time = time
    }
}

/// The far end of a cable to a console on another device, called while the core runs a frame.
public protocol RemoteLinkPort: AnyObject {
    /// This console starts a transfer. Returns the other console's side of it.
    func started(_ transfer: LinkTransfer) -> UInt32
    /// The other console's next transfer, timed for when it reaches this one, or nil when none is known.
    func nextTransfer(now: UInt64) -> LinkTransfer?
    /// The transfer `nextTransfer` gave arrives and gets this console's side. Returns the other's,
    /// which can differ from the one announced.
    func arrived(answer: UInt32) -> UInt32
}

/// The other console's infrared light, while two devices' consoles face each other with their clocks
/// running together. Called while the core runs a frame.
public protocol RemoteLightPort: AnyObject {
    /// This console's light goes on or out.
    func lightChanged(at time: UInt64)
    /// When the other console's light changes for the time numbered `index`, or nil when no such
    /// change is known. It starts out dark, so an even one puts it on.
    func otherLightChange(_ index: Int) -> UInt64?
    /// The game sends a byte through its link port, which nothing receives.
    func sentWithoutCable()
}

/// A core's own copy of a linked console, made and put back many times a second.
public protocol LinkSnapshot: AnyObject {}

/// A core that can link to a console on another device, through a port that carries the transfers.
/// It still runs through `runFrame`.
public protocol RemoteLinkCapability: EmulatorCore {
    /// Connects this console as player 0 or 1. It keeps the port until the cable comes out.
    func connectRemoteCable(player: Int, port: any RemoteLinkPort) throws
    func disconnectRemoteCable()
    /// Cycles since the cable went in.
    var linkTime: UInt64 { get }
    var linkCyclesPerFrame: UInt64 { get }
    /// What the game has its serial port set to, which the other console can see on some systems.
    var linkMode: Int32 { get }
    func setOtherLinkMode(_ mode: Int32)
    /// Copies the console, its save and its cable. Reuses `old`, a snapshot this core made.
    func takeLinkSnapshot(reusing old: (any LinkSnapshot)?) throws -> any LinkSnapshot
    func restoreLinkSnapshot(_ snapshot: any LinkSnapshot) throws
}

/// A core whose console can also see one on another device through its infrared port.
public protocol RemoteLightCapability: RemoteLinkCapability {
    /// Whether the game has its infrared sensor on.
    var sensesInfrared: Bool { get }
    /// Points this console at the other one in place of a cable, with `linkTime` at 0.
    /// `disconnectRemoteCable` ends it.
    func faceRemoteConsole(port: any RemoteLightPort) throws
}
