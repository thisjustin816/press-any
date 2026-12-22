import EmulationCore
import EmulationSession
import EmulatorDomain
import EmulatorKitTestSupport
import Foundation
import XCTest

final class RemoteCableLineTests: XCTestCase {
    private let caller = RemoteCableGreeting(family: "gameboy", code: 1234)
    private let answerer = RemoteCableGreeting(family: "gameboy", code: 5678)

    // MARK: Messages

    func testMessagesSurviveArrivingInPieces() throws {
        var invited = caller
        invited.invitation = UUID()
        let packet = try RemoteCablePacket(decoding: Data(repeating: 0, count: 12))
        let messages: [RemoteCableMessage] = [
            .hello(invited), .welcome(answerer), .refused(.otherFamily), .packet(packet), .unplugged,
        ]
        let bytes = messages.reduce(into: Data()) { $0.append($1.encoded) }
        for size in [1, 3, 7, bytes.count] {
            var reader = RemoteCableMessageReader(), read: [RemoteCableMessage] = []
            for start in stride(from: 0, to: bytes.count, by: size) {
                reader.append(bytes[start..<min(start + size, bytes.count)])
                while let message = try reader.next() { read.append(message) }
            }
            XCTAssertEqual(read, messages)
        }
    }

    func testUnreadableMessagesAreRefused() {
        var strange = caller
        strange.code = 12
        let unreadable: [Data] = [
            Data([0, 0, 0, 0]), Data([0xFF, 0xFF, 0xFF, 0xFF]), Data([0, 0, 0, 1, 9]), Data([0, 0, 0, 2, 3, 9]),
            Data([0, 0, 0, 2, 1, 0x7B]), Data([0, 0, 0, 2, 5, 0]), RemoteCableMessage.hello(strange).encoded,
        ]
        for data in unreadable {
            var reader = RemoteCableMessageReader()
            reader.append(data)
            XCTAssertThrowsError(try reader.next(), "\(Array(data))")
        }
    }

    // MARK: Handshake

    func testTheAnsweringDeviceIsAskedFirst() throws {
        let calling = RemoteCableHandshake.calling(as: caller)
        let answering = RemoteCableHandshake.answering(as: answerer, key: UUID())
        XCTAssertEqual(try answering.receive(calling.hello), .ask(code: 1234))
        XCTAssertEqual(answering.accept(), .link(player: 0, reply: .welcome(answerer)))
        XCTAssertEqual(try calling.receive(.welcome(answerer)), .link(player: 1, reply: nil))
        XCTAssertEqual(answering.decline(), .fail(.declined, reply: .refused(.declined)))
        XCTAssertEqual(try calling.receive(.refused(.declined)), .fail(.declined, reply: nil))
    }

    func testAnInvitationOrACallBothWaysNeedsNoQuestion() throws {
        let key = UUID()
        var invited = caller
        invited.invitation = key
        let answering = RemoteCableHandshake.answering(as: answerer, key: key)
        XCTAssertEqual(try answering.receive(.hello(invited)), answering.accept())
        XCTAssertEqual(try answering.receive(.hello(caller), isCallingBack: true), answering.accept())
        invited.invitation = UUID()
        XCTAssertEqual(try answering.receive(.hello(invited)), .ask(code: 1234))
        XCTAssertEqual(try RemoteCableHandshake.answering(as: answerer, key: nil).receive(.hello(caller)), .ask(code: 1234))
    }

    func testDevicesThatCantLinkSayWhy() throws {
        var newer = caller, advance = caller
        newer.version += 1
        advance.family = "gameboyadvance"
        let answering = RemoteCableHandshake.answering(as: answerer, key: nil)
        XCTAssertEqual(try answering.receive(.hello(newer), isCallingBack: true), .fail(.otherVersion, reply: .refused(.otherVersion)))
        XCTAssertEqual(try answering.receive(.hello(advance)), .fail(.otherFamily, reply: .refused(.otherFamily)))
        XCTAssertThrowsError(try answering.receive(.welcome(caller)))
        XCTAssertThrowsError(try RemoteCableHandshake.calling(as: caller).receive(.unplugged))
    }

    func testTwoCallsAtOnceLeaveOne() {
        let (a, b) = (UUID(), UUID())
        XCTAssertNotEqual(RemoteCableHandshake.keepsCall(to: a, from: b), RemoteCableHandshake.keepsCall(to: b, from: a))
    }

    // MARK: A session on a line

    func testLinkedGamesPlayOverTheLine() throws {
        let link = try Link()
        defer { link.remove() }
        for _ in 0..<60 {
            _ = try link.here.stepFrame()
            _ = try link.there.stepFrame()
        }
        XCTAssertTrue(link.here.isLinked && link.there.isLinked)
        XCTAssertGreaterThan(link.line.sent, 50)
        XCTAssertNil(link.ended.value)
    }

    func testAnEndedLineTakesTheCableOutAndTheGameCarriesOn() throws {
        let link = try Link()
        defer { link.remove() }
        for _ in 0..<10 {
            _ = try link.here.stepFrame()
            _ = try link.there.stepFrame()
        }
        try link.there.unplugCable()
        XCTAssertTrue(link.line.isClosed, "the other device hears that the cable came out")
        for _ in 0..<5 { _ = try link.here.stepFrame() }
        XCTAssertFalse(link.here.isLinked)
        XCTAssertEqual(link.ended.value as? Line.Ended, .init())
        _ = try link.here.saveManualState()
    }

    func testAPictureStaysWhileTheOtherDeviceIsQuiet() throws {
        let link = try Link()
        defer { link.remove() }
        var last: EmulatorVideoFrame?
        for _ in 0..<120 { last = try link.here.stepFrame() }
        XCTAssertNotNil(last)
        XCTAssertTrue(link.here.isLinked)
        XCTAssertEqual(link.line.sent, 120, "a device that waits still says so")
    }

    func testAGameThatCantLinkClosesTheLine() throws {
        let link = try Link()
        defer { link.remove() }
        let (line, _) = Line.pair()
        XCTAssertThrowsError(try link.here.plugRemoteCable(player: 0, line: line) { _ in })
        XCTAssertTrue(line.isClosed)
        XCTAssertTrue(link.here.isLinked, "the cable that was in stays in")
    }

    private final class Line: RemoteCableLine, @unchecked Sendable {
        struct Ended: Error, Equatable {}
        private let lock = NSLock()
        private var arrived: [RemoteCablePacket] = []
        private weak var other: Line?
        private(set) var isClosed = false
        private(set) var sent = 0

        static func pair() -> (Line, Line) {
            let (a, b) = (Line(), Line())
            (a.other, b.other) = (b, a)
            return (a, b)
        }

        func receive() throws -> [RemoteCablePacket] {
            try lock.withLock {
                if arrived.isEmpty, isClosed { throw Ended() }
                defer { arrived = [] }
                return arrived
            }
        }

        func send(_ packet: RemoteCablePacket) throws {
            sent += 1
            other?.lock.withLock { other?.arrived.append(packet) }
        }

        func close() {
            isClosed = true
            other?.isClosed = true
        }
    }

    private final class Box: @unchecked Sendable { var value: (any Error)? }

    private final class Link {
        let harness: SessionHarness
        let here, there: EmulationSession
        let line, otherLine: Line
        let ended = Box()

        init() throws {
            harness = try SessionHarness.make()
            (here, there) = (harness.makeSession(), harness.makeSession())
            (line, otherLine) = Line.pair()
            try here.start(context: harness.contextA)
            try there.start(context: harness.contextB)
            try here.plugRemoteCable(player: 0, line: line) { [ended] in ended.value = $0 }
            try there.plugRemoteCable(player: 1, line: otherLine) { _ in }
        }

        func remove() { try? FileManager.default.removeItem(at: harness.store.rootURL) }
    }
}
