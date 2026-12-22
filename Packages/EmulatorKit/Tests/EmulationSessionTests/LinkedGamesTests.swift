import EmulationCore
import EmulatorApplication
import EmulatorDomain
import EmulatorKitTestSupport
import Foundation
@testable import EmulationSession
import XCTest

final class LinkedGamesTests: XCTestCase {
    private var harness: SessionHarness!
    private var clock: Clock!

    override func setUpWithError() throws {
        harness = try SessionHarness.make()
        clock = Clock()
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: harness.store.rootURL)
    }

    func testTheShownGameGetsTheButtonsAndItsPictureAndSound() throws {
        let link = try makeLink()
        for side in [LinkedGames.Side.first, .second] {
            let frame = try link.games.stepFrame(input: .init(a: true, l: true), showing: side)
            let (shown, unseen) = side == .first ? (link.first, link.second) : (link.second, link.first)
            XCTAssertEqual(shown.lastInput, .init(a: true, l: true))
            XCTAssertEqual(unseen.lastInput, .init())
            XCTAssertEqual(frame.bgra8888[1], 0xff, "the picture is the shown game's")
            XCTAssertEqual(try link.games.session(side).drainAudio(maxFrames: 100).count, 1)
            XCTAssertEqual(try link.games.session(side.other).drainAudio(maxFrames: 100).count, 0)
            XCTAssertEqual(link.games.session(side).currentFrame?.bgra8888[1], 0xff)
            XCTAssertEqual(link.games.session(side.other).currentFrame?.bgra8888[1], 0)
        }
    }

    func testEachGameWritesItsOwnSave() throws {
        let link = try makeLink()
        link.first.writeBattery(Data([1]))
        link.second.writeBattery(Data([2]))
        for _ in 0..<301 { _ = try link.games.stepFrame(input: .init(), showing: .first) }
        XCTAssertTrue(try link.games.flushBatteriesIfChanged())
        XCTAssertFalse(try link.games.flushBatteriesIfChanged())
        XCTAssertEqual(try harness.batteryData(of: harness.profile), Data([1]))
        XCTAssertEqual(try harness.batteryData(of: link.secondProfile), Data([2]))
    }

    func testNoStateIsMadeOrLoadedWhileLinked() throws {
        let settings = InMemorySettingsStore()
        try settings.set(TimedStates.oneMinute, key: SettingKey.timedStates.rawValue, scope: .app)
        let link = try makeLink(settings: settings)
        let session = link.games.first
        let kept = try session.saveStates()
        XCTAssertEqual(kept.map(\.kind), [.auto], "where the first game was when the cable went in")
        let refusals: [() throws -> Void] = [
            { _ = try session.saveManualState() }, { _ = try session.saveQuickState() },
            { _ = try session.saveSlotState(slot: 1) }, { _ = try session.saveAutoState() },
            { try session.loadState(kept[0]) }, { _ = try session.loadStateKeepingCopy(kept[0]) },
        ]
        for refusal in refusals {
            XCTAssertThrowsError(try refusal()) { XCTAssertEqual($0 as? EmulationSessionError, .unavailableWhileLinked) }
        }
        for _ in 0..<3700 { _ = try link.games.stepFrame(input: .init(), showing: .first) }
        clock.advance(600)
        XCTAssertFalse(try session.saveTimedStateIfDue())
        XCTAssertFalse(try session.saveCrashRecoveryIfDue())
        try link.games.background()
        XCTAssertEqual(try session.saveStates().map(\.id), kept.map(\.id))
        XCTAssertEqual(try link.games.second.saveStates().count, 0)
    }

    /// The app can end in the background while linked. The state kept as the cable went in brings
    /// the first game back, but never over a save it made since.
    func testTheStateFromPluggingInIsOfferedOnlyUntilTheGameSaves() throws {
        let link = try makeLink()
        clock.advance(10)
        try link.games.background()
        XCTAssertNotNil(try link.games.first.resumableAutoState(for: harness.contextA))
        try link.games.resume()
        link.first.writeBattery(Data([1]))
        try link.games.background()
        XCTAssertNil(try link.games.first.resumableAutoState(for: harness.contextA))
    }

    func testUnpluggingSavesAndClosesOnlyTheSecondGame() throws {
        let link = try makeLink()
        link.second.writeBattery(Data([7]))
        try link.games.unplug()
        XCTAssertEqual(link.games.second.state, .stopped)
        XCTAssertEqual(try harness.batteryData(of: link.secondProfile), Data([7]))
        XCTAssertFalse(link.first.isLinkCableConnected)
        XCTAssertFalse(link.games.first.isLinked)
        XCTAssertNotNil(try link.games.first.resumableAutoState(for: link.secondContext), "it kept its place")
        _ = try link.games.first.stepFrame()
        _ = try link.games.first.saveManualState()
    }

    func testAFailedSaveKeepsBothGamesLinked() throws {
        let link = try makeLink()
        link.second.writeBattery(Data([7]))
        let directory = harness.store.persistentSaveURL(profileID: link.secondProfile.id).deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data().write(to: directory)
        XCTAssertThrowsError(try link.games.unplug())
        XCTAssertTrue(link.games.first.isLinked)
        _ = try link.games.stepFrame(input: .init(), showing: .second)
        XCTAssertThrowsError(try link.games.stop(createAutoState: true, discardUnsaved: false))
        XCTAssertEqual(link.games.first.state, .stopped, "one game's failure doesn't stop the other from saving")
        try FileManager.default.removeItem(at: directory)
        try link.games.stop(createAutoState: true, discardUnsaved: false)
        XCTAssertEqual(link.games.second.state, .stopped)
        XCTAssertEqual(try harness.batteryData(of: link.secondProfile), Data([7]))
    }

    func testClosingEitherSessionAloneUnplugsFirst() throws {
        let link = try makeLink()
        try link.games.first.stop(createAutoState: true)
        XCTAssertFalse(link.second.isLinkCableConnected)
        XCTAssertFalse(link.games.second.isLinked)
        _ = try link.games.second.stepFrame()
    }

    func testRestartingALinkedGameKeepsTheCableInAndTheSaves() throws {
        let link = try makeLink()
        for session in [link.games.first, link.games.second] {
            _ = try link.games.stepFrame(input: .init(), showing: .first)
            let states = try session.saveStates().count
            try session.restart()
            XCTAssertEqual(try session.saveStates().count, states)
            XCTAssertTrue(session.isLinked)
        }
        XCTAssertEqual(link.first.framesRun, 1, "only the restarted game starts over")
        XCTAssertEqual(link.second.framesRun, 0)
    }

    func testSpeedPauseAndPlaytimeCoverBothGames() throws {
        let link = try makeLink()
        try link.games.setSpeed(.multiplier(2))
        XCTAssertEqual([link.first, link.second].map(\.configuredSpeed), [.multiplier(2), .multiplier(2)])
        for _ in 0..<60 { _ = try link.games.stepFrame(input: .init(), showing: .second) }
        for session in [link.games.first, link.games.second] { XCTAssertGreaterThan(session.playtimeSeconds, 0) }
        try link.games.pause()
        XCTAssertThrowsError(try link.games.stepFrame(input: .init(), showing: .first))
        XCTAssertFalse(try link.games.foreground(policy: .ask))
        XCTAssertTrue(try link.games.foreground(policy: .always))
        _ = try link.games.stepFrame(input: .init(), showing: .first)
    }

    func testOneSaveProfileCannotBeOnBothSides() throws {
        let first = harness.makeSession(), second = harness.makeSession()
        try first.start(context: harness.contextA)
        try second.start(context: harness.contextB)
        XCTAssertThrowsError(try LinkedGames(first: first, second: second)) {
            XCTAssertEqual($0 as? EmulationSessionError, .cannotLink)
        }
        XCTAssertFalse(first.isLinked)
        _ = try first.stepFrame()
    }

    /// The save check runs on its own queue while frames run on another.
    func testSavingWhileFramesRunDoesNotDeadlock() throws {
        let link = try makeLink()
        let done = expectation(description: "saved")
        let games = link.games
        DispatchQueue.global().async {
            for _ in 0..<500 {
                _ = try? games.second.flushBattery()
                _ = try? games.first.flushBattery()
            }
            done.fulfill()
        }
        for _ in 0..<500 { _ = try games.stepFrame(input: .init(), showing: .second) }
        wait(for: [done], timeout: 60)
    }

    private struct Link {
        let games: LinkedGames
        let first, second: FakeEmulatorCore
        let secondProfile: SaveProfile
        let secondContext: LaunchContext
    }

    /// Two copies of one Build, on two Save Profiles.
    private func makeLink(settings: InMemorySettingsStore = InMemorySettingsStore()) throws -> Link {
        var profile = harness.profile
        profile = SaveProfile(
            id: UUID(), gameID: profile.gameID, displayName: "Second", createdAt: profile.createdAt, modifiedAt: profile.modifiedAt
        )
        try harness.profiles.insertSaveProfile(profile)
        let context = LaunchContext(gameID: harness.game.id, buildID: harness.buildA.id, saveProfileID: profile.id)
        let clock = self.clock!
        let sessions = [harness.contextA, context].map { context in
            (harness.makeSession(settings: SettingsResolver(store: settings), writesTimedStates: { true }, clock: { clock.now }), context)
        }
        for (session, context) in sessions { try session.start(context: context) }
        let games = try LinkedGames(first: sessions[0].0, second: sessions[1].0)
        let cores = harness.factory.cores.suffix(2)
        return Link(games: games, first: cores.first!, second: cores.last!, secondProfile: profile, secondContext: context)
    }

    private final class Clock: @unchecked Sendable {
        private let lock = NSLock()
        private var date = Date(timeIntervalSince1970: 1_700_000_000)
        var now: Date { lock.withLock { date } }
        func advance(_ seconds: TimeInterval) { lock.withLock { date += seconds } }
    }
}
