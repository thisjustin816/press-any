import Foundation

/// What carries packets between the two devices on a cable, each one delivered once and in order.
public protocol RemoteCableLine: AnyObject, Sendable {
    /// The packets that arrived since the last call. Throws once the line has ended and every
    /// packet that came before that has been handed over.
    func receive() throws -> [RemoteCablePacket]
    func send(_ packet: RemoteCablePacket) throws
    /// Tells the other device that the cable came out here.
    func close()
}

/// How a device introduces itself before the cable goes in.
public struct RemoteCableGreeting: Codable, Equatable, Sendable {
    /// `RemoteCablePacket.version` of the app that sent it.
    public var version: Int
    /// `GameSystem.family` of the open game. Only games of one family link.
    public var family: String
    /// Tells devices apart, new each time one looks for another.
    public var device: UUID
    /// What the device shows on its own screen, so people can tell which one is asking.
    public var code: Int
    /// The key from the other device's invitation, which stands for its consent.
    public var invitation: UUID?

    public static let codes = 1000...9999

    public init(
        version: Int = RemoteCablePacket.version, family: String, device: UUID = UUID(),
        code: Int = .random(in: codes), invitation: UUID? = nil
    ) {
        self.version = version
        self.family = family
        self.device = device
        self.code = code
        self.invitation = invitation
    }
}

public enum RemoteCableRefusal: Int, Error, Codable, Sendable {
    case declined
    case otherVersion
    case otherFamily
}

public enum RemoteCableMessage: Equatable, Sendable {
    /// From the device that called.
    case hello(RemoteCableGreeting)
    /// The called device's agreement. Its own cable is going in.
    case welcome(RemoteCableGreeting)
    case refused(RemoteCableRefusal)
    case packet(RemoteCablePacket)
    case unplugged

    /// The message as it travels: its length, its kind and its content.
    public var encoded: Data {
        let (kind, content): (UInt8, Data) = switch self {
        case .hello(let greeting): (1, Self.json(greeting))
        case .welcome(let greeting): (2, Self.json(greeting))
        case .refused(let refusal): (3, Data([UInt8(refusal.rawValue)]))
        case .packet(let packet): (4, packet.encoded)
        case .unplugged: (5, Data())
        }
        let length = UInt32(content.count + 1)
        return Data([24, 16, 8, 0].map { UInt8(truncatingIfNeeded: length >> $0) } + [kind]) + content
    }

    fileprivate init(kind: UInt8, content: Data) throws {
        switch kind {
        case 1: self = .hello(try Self.greeting(content))
        case 2: self = .welcome(try Self.greeting(content))
        case 3:
            guard content.count == 1, let refusal = RemoteCableRefusal(rawValue: Int(content[content.startIndex])) else {
                throw RemoteCableError.unreadablePacket
            }
            self = .refused(refusal)
        case 4: self = .packet(try RemoteCablePacket(decoding: content))
        case 5 where content.isEmpty: self = .unplugged
        default: throw RemoteCableError.unreadablePacket
        }
    }

    private static func json(_ greeting: RemoteCableGreeting) -> Data {
        // Numbers, strings and UUIDs always encode.
        (try? JSONEncoder().encode(greeting)) ?? Data()
    }

    private static func greeting(_ content: Data) throws -> RemoteCableGreeting {
        guard let greeting = try? JSONDecoder().decode(RemoteCableGreeting.self, from: content),
              RemoteCableGreeting.codes.contains(greeting.code) else { throw RemoteCableError.unreadablePacket }
        return greeting
    }
}

/// Takes messages back out of the bytes that arrive, however those are split.
public struct RemoteCableMessageReader {
    /// Far more than a packet holds, and little enough to keep in memory for a sender that lies.
    static let longestMessage = 1 << 22
    private var bytes = Data()

    public init() {}

    public mutating func append(_ data: Data) { bytes.append(data) }

    public mutating func next() throws -> RemoteCableMessage? {
        guard bytes.count >= 4 else { return nil }
        let length = bytes.prefix(4).reduce(0) { $0 << 8 | Int($1) }
        guard (1...Self.longestMessage).contains(length) else { throw RemoteCableError.unreadablePacket }
        guard bytes.count >= 4 + length else { return nil }
        let message = Data(bytes.dropFirst(4).prefix(length))
        bytes = Data(bytes.dropFirst(4 + length))
        return try RemoteCableMessage(kind: message[0], content: Data(message.dropFirst()))
    }
}

/// Decides whether two devices link, from what they tell each other. The device that calls is
/// player 1 and the one that answers is player 0.
public struct RemoteCableHandshake {
    public enum Step: Equatable, Sendable {
        /// Ask the person whether to link with the device showing this code, then `accept` or `decline`.
        case ask(code: Int)
        /// Send the reply if there is one, then plug in as this player.
        case link(player: Int, reply: RemoteCableMessage?)
        /// Send the reply if there is one, then hang up.
        case fail(RemoteCableRefusal, reply: RemoteCableMessage?)
    }

    public let own: RemoteCableGreeting
    /// The key this device gave out in an invitation. A caller that has it needs no question.
    private let key: UUID?
    private let isCaller: Bool

    public static func calling(as own: RemoteCableGreeting) -> Self { Self(own: own, key: nil, isCaller: true) }
    public static func answering(as own: RemoteCableGreeting, key: UUID?) -> Self {
        Self(own: own, key: key, isCaller: false)
    }

    /// The first message of a caller.
    public var hello: RemoteCableMessage { .hello(own) }

    /// Throws on a message that has no place before the cable is in. `isCallingBack` says this
    /// device is calling the same one, which is consent on both sides.
    public func receive(_ message: RemoteCableMessage, isCallingBack: Bool = false) throws -> Step {
        switch message {
        case .hello(let other) where !isCaller:
            if let refusal = refusal(of: other) { return .fail(refusal, reply: .refused(refusal)) }
            if isCallingBack || (key != nil && other.invitation == key) { return accept() }
            return .ask(code: other.code)
        case .welcome(let other) where isCaller:
            if let refusal = refusal(of: other) { return .fail(refusal, reply: .refused(refusal)) }
            return .link(player: 1, reply: nil)
        case .refused(let refusal):
            return .fail(refusal, reply: nil)
        default:
            throw RemoteCableError.outOfStep
        }
    }

    public func accept() -> Step { .link(player: 0, reply: .welcome(own)) }
    public func decline() -> Step { .fail(.declined, reply: .refused(.declined)) }

    /// When two devices call each other at once, both keep the call to this one of them.
    public static func keepsCall(to answering: UUID, from calling: UUID) -> Bool {
        answering.uuidString < calling.uuidString
    }

    private func refusal(of other: RemoteCableGreeting) -> RemoteCableRefusal? {
        if other.version != own.version { return .otherVersion }
        return other.family == own.family ? nil : .otherFamily
    }
}
