import EmulationCore
import EmulationSession
import EmulatorDomain
import EmulatorKitTestSupport
import Foundation
import XCTest

/// A game with its cable in another device, which here is a second session.
final class RemoteSessionTests: XCTestCase {
    private var harness: SessionHarness!

    override func setUpWithError() throws { harness = try SessionHarness.make() }

    override func tearDown() { try? FileManager.default.removeItem(at: harness.store.rootURL) }

    func testOnlyASaveBothDevicesAgreeOnIsWritten() throws {
        let link = try makeLink()
        try link.play(frames: 10)
        link.core.batteryWrittenAtFrame = (link.core.framesRun + 1, Data([1]))
        // The other device hears nothing from here on, so it can't agree.
        var unheard: [RemoteCablePacket] = []
        for _ in 0..<3 { unheard.append(try link.here.stepRemoteFrame(input: .init(), received: []).packet) }
        try link.here.flushBattery()
        XCTAssertNotEqual(try harness.batteryData(of: harness.profile), Data([1]))
        XCTAssertEqual(try link.core.persistentSaveData(), Data([1]), "the game carries on with it")

        link.toThere = unheard
        try link.play(frames: 6)
        try link.here.flushBattery()
        XCTAssertEqual(try harness.batteryData(of: harness.profile), Data([1]))
    }

    func testTheGameGoesBackToWhatBothAgreeOnWhenTheCableComesOut() throws {
        let link = try makeLink()
        try link.play(frames: 10)
        link.core.batteryWrittenAtFrame = (link.core.framesRun + 1, Data([1]))
        _ = try link.here.stepRemoteFrame(input: .init(), received: [])
        try link.here.stop(createAutoState: true)
        XCTAssertFalse(link.core.hasRemoteCable)
        XCTAssertNotEqual(try harness.batteryData(of: harness.profile), Data([1]))
    }

    func testStatesAndRestartsWaitForTheCableToComeOut() throws {
        let link = try makeLink()
        let session = link.here
        try link.play(frames: 10)
        let kept = try session.saveStates()
        XCTAssertEqual(kept.map(\.kind), [.auto], "where the game was when the cable went in")
        let refusals: [() throws -> Void] = [
            { _ = try session.saveManualState() }, { _ = try session.saveAutoState() },
            { try session.loadState(kept[0]) }, { try session.restart() },
        ]
        for refusal in refusals {
            XCTAssertThrowsError(try refusal()) { XCTAssertEqual($0 as? EmulationSessionError, .unavailableWhileLinked) }
        }
        try session.unplugCable()
        XCTAssertFalse(session.isLinked)
        XCTAssertThrowsError(try session.stepRemoteFrame(input: .init(), received: []))
        _ = try session.stepFrame()
        _ = try session.saveManualState()
        try session.plugRemoteCable(player: 1)
        XCTAssertTrue(session.isLinked)
    }

    func testALinkedGameKeepsNoRewindHistoryAndCannotGoBackPastTheLink() throws {
        let link = try makeLink()
        let session = link.here
        try session.unplugCable()
        try session.setRewindLength(seconds: 30)
        for _ in 0..<60 { _ = try session.stepFrame() }
        XCTAssertGreaterThan(try session.rewindableNanoseconds(), 0)
        try session.beginRewind()
        _ = try session.rewind(by: 200_000_000)
        try session.plugRemoteCable(player: 1)
        XCTAssertEqual(try session.rewindableNanoseconds(), 0)
        XCTAssertThrowsError(try session.beginRewind()) {
            XCTAssertEqual($0 as? EmulationSessionError, .unavailableWhileLinked)
        }
        for _ in 0..<10 { _ = try session.stepRemoteFrame(input: .init(), received: []) }
        XCTAssertEqual(try session.rewindableNanoseconds(), 0)
        try session.unplugCable()
        for _ in 0..<60 { _ = try session.stepFrame() }
        XCTAssertGreaterThan(try session.rewindableNanoseconds(), 0)
        XCTAssertLessThan(try session.rewindableNanoseconds(), 1_100_000_000)
    }

    func testAGameTakesOneCable() throws {
        let link = try makeLink()
        XCTAssertThrowsError(try link.here.plugRemoteCable(player: 0)) {
            XCTAssertEqual($0 as? EmulationSessionError, .cannotLink)
        }
        let other = harness.makeSession()
        try other.start(context: harness.contextB)
        XCTAssertThrowsError(try LinkedGames(first: link.here, second: other))
    }

    /// The save check runs on its own queue while frames run on another.
    func testSavingWhileFramesRunDoesNotDeadlock() throws {
        let link = try makeLink()
        let done = expectation(description: "saved")
        let here = link.here
        DispatchQueue.global().async {
            for _ in 0..<300 { _ = try? here.flushBattery() }
            done.fulfill()
        }
        try link.play(frames: 300)
        wait(for: [done], timeout: 60)
    }

    private final class Link {
        let here, there: EmulationSession
        let core: FakeEmulatorCore
        var toHere: [RemoteCablePacket] = [], toThere: [RemoteCablePacket] = []

        init(here: EmulationSession, there: EmulationSession, core: FakeEmulatorCore) {
            (self.here, self.there, self.core) = (here, there, core)
        }

        func play(frames: Int) throws {
            for _ in 0..<frames {
                let step = try here.stepRemoteFrame(input: .init(), received: toHere)
                toThere.append(step.packet)
                toHere = [try there.stepRemoteFrame(input: .init(), received: toThere).packet]
                toThere = []
            }
        }
    }

    private func makeLink() throws -> Link {
        let sessions = [harness.makeSession(), harness.makeSession()]
        try sessions[0].start(context: harness.contextA)
        let core = try XCTUnwrap(harness.factory.cores.last)
        try sessions[1].start(context: harness.contextB)
        for (player, session) in sessions.enumerated() { try session.plugRemoteCable(player: player) }
        return Link(here: sessions[0], there: sessions[1], core: core)
    }
}
