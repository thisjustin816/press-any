import EmulationSession
import Foundation
import Network
import os

/// Why a cable between two iPhones came out by itself.
enum LinkConnectionError: Error, Equatable {
    case unplugged
    case lost
}

/// A direct connection to another iPhone: first for the messages that agree to link, then as the
/// line a linked game's packets travel on.
final class LinkConnection: RemoteCableLine, @unchecked Sendable {
    enum Event: Sendable {
        case opened
        case message(RemoteCableMessage)
        case ended
    }

    /// Longer than a gap in Wi-Fi, so only a paused or missing iPhone counts as quiet.
    private static let quietTime = Duration.milliseconds(1500)
    /// About a minute of frames that Wi-Fi hasn't taken yet.
    private static let mostUnsent = 3600

    private let connection: NWConnection
    private let queue = DispatchQueue(label: "Link.Connection", qos: .userInteractive)
    private let lock = NSLock()
    private var packets: [RemoteCablePacket] = []
    private var unsent = 0
    private var ending: LinkConnectionError?
    private var lastHeard = ContinuousClock.now
    private var isQuiet = false
    private var onEvent: (@Sendable (Event) -> Void)?
    private var onQuiet: (@Sendable (Bool) -> Void)?
    /// Used only on `queue`.
    private var reader = RemoteCableMessageReader()

    init(_ connection: NWConnection) { self.connection = connection }

    /// `onEvent` runs on the connection's own queue, and `.ended` is its last event.
    func open(onEvent: @escaping @Sendable (Event) -> Void) {
        lock.withLock { self.onEvent = onEvent }
        connection.stateUpdateHandler = { [weak self] state in
            switch state {
            case .ready: self?.report(.opened)
            case .failed, .cancelled: self?.end(.lost)
            default: break
            }
        }
        listen()
        connection.start(queue: queue)
    }

    /// Hears when the other iPhone stops sending, as it does while its game is paused, and when it
    /// starts again. Called on the thread that runs frames.
    func watchQuiet(_ handler: @escaping @Sendable (Bool) -> Void) {
        lock.withLock {
            onQuiet = handler
            lastHeard = .now
        }
    }

    func send(_ message: RemoteCableMessage) {
        lock.withLock { unsent += 1 }
        connection.send(content: message.encoded, completion: .contentProcessed { [weak self] error in
            guard let self else { return }
            self.lock.withLock { self.unsent -= 1 }
            if error != nil { self.end(.lost) }
        })
    }

    /// Hangs up once the message is on its way.
    func finish(with message: RemoteCableMessage?) {
        lock.withLock {
            onEvent = nil
            onQuiet = nil
        }
        guard let message else { return connection.cancel() }
        // Holds the connection until the message has gone, or gives up on an iPhone that's away.
        connection.send(content: message.encoded, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { [connection] _ in
            connection.cancel()
        })
        queue.asyncAfter(deadline: .now() + 2) { [connection] in connection.cancel() }
    }

    // MARK: RemoteCableLine

    func receive() throws -> [RemoteCablePacket] {
        let (received, reason, change) = lock.withLock { () -> ([RemoteCablePacket], LinkConnectionError?, (() -> Void)?) in
            defer { packets = [] }
            if !packets.isEmpty { lastHeard = .now }
            let quiet = ContinuousClock.now - lastHeard > Self.quietTime
            var change: (() -> Void)?
            if quiet != isQuiet, let onQuiet { change = { onQuiet(quiet) } }
            isQuiet = quiet
            return (packets, ending, change)
        }
        change?()
        if received.isEmpty, let reason { throw reason }
        return received
    }

    func send(_ packet: RemoteCablePacket) throws {
        if lock.withLock({ unsent }) > Self.mostUnsent { throw LinkConnectionError.lost }
        send(.packet(packet))
    }

    func close() { finish(with: .unplugged) }

    // MARK: Receiving

    private func listen() {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 1 << 16) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            do {
                if let data { self.reader.append(data) }
                while let message = try self.reader.next() { self.take(message) }
            } catch {
                return self.end(.lost)
            }
            if isComplete || error != nil { return self.end(.lost) }
            self.listen()
        }
    }

    private func take(_ message: RemoteCableMessage) {
        switch message {
        case .packet(let packet): lock.withLock { packets.append(packet) }
        case .unplugged: end(.unplugged)
        default: report(.message(message))
        }
    }

    private func report(_ event: Event) {
        lock.withLock { onEvent }?(event)
    }

    private func end(_ reason: LinkConnectionError) {
        let handler = lock.withLock { () -> (@Sendable (Event) -> Void)? in
            guard ending == nil else { return nil }
            ending = reason
            defer { onEvent = nil }
            return onEvent
        }
        connection.cancel()
        handler?(.ended)
    }
}

extension NWParameters {
    /// Straight to a nearby iPhone, over the Wi-Fi network both are on or without one. Each packet
    /// goes out at once, and the service class keeps the radio from saving power between them.
    static var linkCable: NWParameters {
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        tcp.enableKeepalive = true
        tcp.keepaliveIdle = 5
        tcp.keepaliveInterval = 2
        tcp.keepaliveCount = 5
        let parameters = NWParameters(tls: nil, tcp: tcp)
        parameters.includePeerToPeer = true
        parameters.serviceClass = .interactiveVideo
        parameters.prohibitedInterfaceTypes = [.cellular]
        return parameters
    }
}
