import EmulationCore
import Foundation

/// What two linked devices send each other after every frame. It arrives complete and in order.
public struct RemotePacket: Equatable, Sendable {
    enum Content: Equatable, Sendable {
        case cable(RemoteCablePacket)
        case light(RemoteLightPacket)
    }

    /// Goes up by one each time the consoles turn from their cable to their infrared ports or back,
    /// so an even one is a cable's.
    var phase = 0
    /// The sender's game uses its infrared port and leaves its link port alone.
    var wantsInfrared = false
    /// The sender has stopped playing on, so the two can turn.
    var isHolding = false
    /// Both runs agree as the sender sees it, now that both devices hold.
    var isSettled = false
    var content: Content
}

/// A console's connection to one on another device. It is a link cable until both games switch on
/// their infrared sensors, and becomes one again when a game is done with its sensor or uses its
/// link port. Both devices stop for a moment to agree on everything so far, then turn together.
///
/// It belongs to the queue its core runs on.
final class RemoteConnection: @unchecked Sendable {
    private enum Link {
        case cable(RemoteCable)
        case light(RemoteLight)
    }

    private let core: any RemoteLinkCapability
    private let player: Int
    private var link: Link
    private(set) var phase = 0
    private var isHolding = false
    /// Whether the other device has been told that this one is settled.
    private var hasSentSettled = false
    private var others = (wantsInfrared: false, isHolding: false, isSettled: false)
    private var framesSinceSensor = Int.max
    private var framesSinceTransfer = Int.max
    private var transfers = 0

    init(core: any RemoteLinkCapability, player: Int) throws {
        self.core = core
        self.player = player
        link = .cable(try RemoteCable(core: core, player: player))
    }

    var isInfrared: Bool { phase % 2 == 1 }

    /// Since the consoles last turned.
    var statistics: RemoteCable.Statistics {
        switch link {
        case .cable(let cable): cable.statistics
        case .light(let light): light.statistics
        }
    }

    /// The save as it stood at the last moment both devices agree on.
    func settledSave() throws -> Data {
        switch link {
        case .cable(let cable): try cable.settledSave()
        case .light(let light): try light.settledSave()
        }
    }

    /// Ends the connection at the last moment both devices agree on.
    func unplug() throws {
        switch link {
        case .cable(let cable): try cable.unplug()
        case .light(let light): try light.end()
        }
    }

    /// Throws when the packet can't follow the ones before it. The connection has to end then.
    func receive(_ packet: RemotePacket) throws {
        // Sent before the other device heard that this one had turned.
        if packet.phase == phase - 1 { return }
        guard packet.phase == phase else { throw RemoteCableError.outOfStep }
        switch (link, packet.content) {
        case (.cable(let cable), .cable(let content)): try cable.receive(content)
        case (.light(let light), .light(let content)): try light.receive(content)
        default: throw RemoteCableError.outOfStep
        }
        others = (packet.wantsInfrared, packet.isHolding, packet.isSettled)
        try turnIfSettled()
    }

    /// Runs the next frame, or returns nil when this device has to let the other one catch up.
    func runFrame(input: EmulatorInputState) throws -> (frame: EmulatorVideoFrame?, packet: RemotePacket) {
        let wantsInfrared = wantsInfrared
        isHolding = isHolding || others.isHolding || (wantsInfrared && others.wantsInfrared) != isInfrared
        let frame: EmulatorVideoFrame?
        let content: RemotePacket.Content
        let isSettled: Bool
        switch link {
        case .cable(let cable):
            let step = try cable.runFrame(input: input, isHolding: isHolding)
            (frame, content, isSettled) = (step.frame, .cable(step.packet), isHolding && cable.isSettled)
        case .light(let light):
            let step = try light.runFrame(input: input, isHolding: isHolding)
            (frame, content, isSettled) = (step.frame, .light(step.packet), isHolding && light.isSettled)
        }
        if frame != nil { watchPorts() }
        hasSentSettled = others.isHolding && isSettled
        let packet = RemotePacket(
            phase: phase, wantsInfrared: wantsInfrared, isHolding: isHolding, isSettled: hasSentSettled, content: content
        )
        try turnIfSettled()
        return (frame, packet)
    }

    private var wantsInfrared: Bool {
        // Games switch the sensor off for moments, such as while they send. A game that leaves it on
        // all the time still trades over its cable.
        framesSinceSensor < (isInfrared ? 120 : 30) && framesSinceTransfer > 60
    }

    private func watchPorts() {
        let sensesInfrared = (core as? any RemoteLightCapability)?.sensesInfrared ?? false
        framesSinceSensor = sensesInfrared ? 0 : framesSinceSensor == .max ? .max : framesSinceSensor + 1
        let hasTransferred: Bool
        switch link {
        case .cable(let cable):
            hasTransferred = cable.transfers != transfers
            transfers = cable.transfers
        case .light(let light): hasTransferred = light.hasSentByte
        }
        framesSinceTransfer = hasTransferred ? 0 : framesSinceTransfer == .max ? .max : framesSinceTransfer + 1
    }

    /// Each device turns once it knows that both are settled, and the other one always hears of that
    /// before it hears from the new link.
    private func turnIfSettled() throws {
        guard hasSentSettled, others.isSettled else { return }
        core.disconnectRemoteCable()
        phase += 1
        (isHolding, hasSentSettled, transfers) = (false, false, 0)
        others = (isInfrared, false, false)
        if isInfrared, let core = core as? any RemoteLightCapability {
            link = .light(try RemoteLight(core: core))
        } else if isInfrared {
            throw RemoteCableError.outOfStep
        } else {
            link = .cable(try RemoteCable(core: core, player: player))
        }
    }
}
