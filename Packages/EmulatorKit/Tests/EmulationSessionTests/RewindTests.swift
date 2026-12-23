import EmulationCore
import EmulatorDomain
import EmulatorKitTestSupport
import Foundation
import Testing
@testable import EmulationSession

struct RewindHistoryTests {
    /// States that change here and there, now and then in length, as cores' do.
    private func states(_ count: Int, bytes: Int = 4_099) -> [Data] {
        var generator = SystemRandomNumberGenerator()
        var state = Data((0..<bytes).map { _ in UInt8.random(in: 0...255, using: &generator) })
        return (0..<count).map { index in
            for _ in 0..<20 { state[Int.random(in: 0..<state.count)] = .random(in: 0...255) }
            let run = Int.random(in: 0..<(state.count - 64))
            for offset in run..<(run + 64) { state[offset] = .random(in: 0...255) }
            state[state.count - 1] = UInt8(truncatingIfNeeded: index)
            if index % 13 == 12 { state.append(contentsOf: [1, 2, 3]) }
            return state
        }
    }

    @Test func everyStateComesBackExactly() {
        let states = states(60)
        var history = RewindHistory(capacityNanoseconds: 1_000, memoryBudgetBytes: 1 << 30)
        for (index, state) in states.enumerated() { history.append(state, at: UInt64(index)) }
        #expect(history.bytes < states.reduce(0) { $0 + $1.count } / 2)
        for index in (0..<59).reversed() {
            #expect(history.goBack(to: UInt64(index)) == UInt64(index))
            #expect(history.newestState == states[index])
        }
        #expect(history.goBack(to: 0) == nil)
        #expect(history.bytes == states[0].count)
    }

    @Test func keepsTheAskedLengthAndNoMore() {
        var history = RewindHistory(capacityNanoseconds: 100, memoryBudgetBytes: 1 << 30)
        for (index, state) in states(700).enumerated() { history.append(state, at: UInt64(index * 10)) }
        #expect(history.oldestPosition == 6_890)
        #expect(history.count == 11)
        history.capacityNanoseconds = 50
        #expect(history.oldestPosition == 6_940)
        history.capacityNanoseconds = 0
        #expect(history.count == 0)
    }

    @Test func dropsTheOldestToStayWithinItsMemory() {
        let states = states(300)
        var history = RewindHistory(capacityNanoseconds: .max, memoryBudgetBytes: 40_000)
        for (index, state) in states.enumerated() {
            history.append(state, at: UInt64(index))
            #expect(history.bytes <= 40_000)
        }
        let oldest = history.oldestPosition ?? 0
        #expect(oldest > 0)
        let count = history.count
        history.removeOlderHalf()
        #expect(history.count == count - count / 2)
        let kept = history.oldestPosition ?? 0
        #expect(history.goBack(to: 0) == kept)
        #expect(history.newestState == states[Int(kept)])
    }
}

struct SessionRewindTests {
    private static let frame: UInt64 = 16_742_706

    private func started(
        _ harness: SessionHarness, seconds: Int = 30, playtime: PlaytimeClock = PlaytimeClock()
    ) throws -> (EmulationSession, FakeEmulatorCore) {
        let session = harness.makeSession(playtime: playtime)
        try session.start(context: harness.contextA)
        try session.setRewindLength(seconds: seconds)
        return (session, try #require(harness.factory.cores.last))
    }

    private func play(_ session: EmulationSession, frames: Int) throws {
        for _ in 0..<frames { _ = try session.stepFrame() }
    }

    @Test func goesBackAndPlaysOnFromThere() throws {
        let harness = try SessionHarness.make()
        defer { try? FileManager.default.removeItem(at: harness.store.rootURL) }
        let (session, core) = try started(harness)
        try play(session, frames: 100)
        #expect(try session.rewindableNanoseconds() == 99 * Self.frame)

        try session.beginRewind()
        // The states are four frames apart, so the first stop is frame 97.
        #expect(try session.rewind(by: Self.frame).frame == nil)
        let progress = try session.rewind(by: 11 * Self.frame)
        let shown = try #require(progress.frame)
        #expect(shown.bgra8888[0] == 89)
        #expect(progress.rewoundNanoseconds == 11 * Self.frame)
        #expect(progress.remainingNanoseconds == 88 * Self.frame)
        #expect(session.currentFrame == shown)
        try session.endRewind()

        try play(session, frames: 1)
        #expect(core.framesRun == 90)
        #expect(try session.rewindableNanoseconds() == 89 * Self.frame)
    }

    @Test func stopsAtTheOldestMomentKept() throws {
        let harness = try SessionHarness.make()
        defer { try? FileManager.default.removeItem(at: harness.store.rootURL) }
        let (session, core) = try started(harness, seconds: 5)
        try play(session, frames: 1_000)
        let available = try session.rewindableNanoseconds()
        #expect(available >= 5_000_000_000 && available < 5_100_000_000)
        try session.beginRewind()
        let progress = try session.rewind(by: 60_000_000_000)
        #expect(progress.remainingNanoseconds == 0)
        #expect(progress.rewoundNanoseconds == available)
        #expect(try session.rewind(by: 1_000_000_000).frame == nil)
        #expect(core.framesRun == 1_000 - available / Self.frame)
    }

    @Test func rewindsAPausedGameAndLeavesItPaused() throws {
        let harness = try SessionHarness.make()
        defer { try? FileManager.default.removeItem(at: harness.store.rootURL) }
        let (session, core) = try started(harness)
        try play(session, frames: 50)
        try session.pause()
        try session.beginRewind()
        #expect(try session.rewind(by: 9 * Self.frame).frame != nil)
        try session.endRewind()
        #expect(session.state == .paused(harness.contextA))
        #expect(core.framesRun == 41)
    }

    @Test func offKeepsNothing() throws {
        let harness = try SessionHarness.make()
        defer { try? FileManager.default.removeItem(at: harness.store.rootURL) }
        let (session, core) = try started(harness, seconds: 0)
        try play(session, frames: 50)
        #expect(try session.rewindableNanoseconds() == 0)
        try session.beginRewind()
        #expect(try session.rewind(by: 1_000_000_000).frame == nil)
        try session.endRewind()
        #expect(core.framesRun == 50)
    }

    @Test func goingBackPastAnInGameSaveKeepsTheNewerSaveAsACopy() throws {
        let harness = try SessionHarness.make(seedBattery: Data([1]))
        defer { try? FileManager.default.removeItem(at: harness.store.rootURL) }
        let (session, core) = try started(harness)
        try play(session, frames: 40)
        core.writeBattery(Data([9]))
        try play(session, frames: 10)

        try session.beginRewind()
        #expect(try harness.batteryData(of: harness.profile) == Data([9]), "written before going back")
        _ = try session.rewind(by: 20 * Self.frame)
        #expect(try core.persistentSaveData() == Data([1]))
        #expect(try !session.flushBatteryIfChanged())
        #expect(try harness.batteryData(of: harness.profile) == Data([9]), "not written while rewinding")
        #expect(try session.endRewind() == "Main before rewinding")

        let copy = try #require(harness.profiles.fetchSaveProfiles(gameID: harness.game.id)
            .first { $0.safetyCopyKind == .beforeRewinding })
        #expect(copy.displayName == "Main before rewinding")
        #expect(try harness.batteryData(of: copy) == Data([9]))
        try session.stop()
        #expect(try harness.batteryData(of: harness.profile) == Data([1]), "the save of the moment chosen")
    }

    @Test func goingBackWithoutPassingASaveMakesNoCopy() throws {
        let harness = try SessionHarness.make(seedBattery: Data([1]))
        defer { try? FileManager.default.removeItem(at: harness.store.rootURL) }
        let (session, core) = try started(harness)
        core.writeBattery(Data([9]))
        try play(session, frames: 50)
        try session.beginRewind()
        _ = try session.rewind(by: 20 * Self.frame)
        #expect(try session.endRewind() == nil)
        #expect(try harness.profiles.fetchSaveProfiles(gameID: harness.game.id).count == 1)
        try session.stop()
        #expect(try harness.batteryData(of: harness.profile) == Data([9]))
    }

    @Test func returnsToTheStartWhenTheNewerSaveCannotBeKept() throws {
        let harness = try SessionHarness.make(seedBattery: Data([1]))
        defer { try? FileManager.default.removeItem(at: harness.store.rootURL) }
        let (session, core) = try started(harness)
        try play(session, frames: 40)
        core.writeBattery(Data([9]))
        try play(session, frames: 10)
        try session.beginRewind()
        _ = try session.rewind(by: 20 * Self.frame)
        try harness.breakSaveDirectory()
        #expect(throws: (any Error).self) { try session.endRewind() }
        #expect(core.framesRun == 50)
        #expect(try core.persistentSaveData() == Data([9]))
        try harness.repairSaveDirectory()
        try session.stop()
        #expect(try harness.batteryData(of: harness.profile) == Data([9]))
    }

    @Test func doesNotRewindWhenTheSaveCannotBeWritten() throws {
        let harness = try SessionHarness.make(seedBattery: Data([1]))
        defer { try? FileManager.default.removeItem(at: harness.store.rootURL) }
        let (session, core) = try started(harness)
        try play(session, frames: 40)
        core.writeBattery(Data([9]))
        try harness.breakSaveDirectory()
        #expect(throws: (any Error).self) { try session.beginRewind() }
        try play(session, frames: 1)
        #expect(core.framesRun == 41)
    }

    @Test func closingWhileRewindingKeepsTheNewerSave() throws {
        let harness = try SessionHarness.make(seedBattery: Data([1]))
        defer { try? FileManager.default.removeItem(at: harness.store.rootURL) }
        let (session, core) = try started(harness)
        try play(session, frames: 40)
        core.writeBattery(Data([9]))
        try play(session, frames: 10)
        try session.beginRewind()
        _ = try session.rewind(by: 20 * Self.frame)
        try session.stop(createAutoState: true)
        let copy = try #require(harness.profiles.fetchSaveProfiles(gameID: harness.game.id)
            .first { $0.safetyCopyKind == .beforeRewinding })
        #expect(try harness.batteryData(of: copy) == Data([9]))
    }

    @Test func aRestartStartsTheHistoryAgainAndALoadedStateDoesNot() throws {
        let harness = try SessionHarness.make()
        defer { try? FileManager.default.removeItem(at: harness.store.rootURL) }
        let (session, core) = try started(harness)
        try play(session, frames: 20)
        let state = try session.saveManualState()
        try play(session, frames: 40)
        try session.loadState(state)
        try session.beginRewind()
        _ = try session.rewind(by: 4 * Self.frame)
        try session.endRewind()
        #expect(core.framesRun == 57, "rewinding undoes the load")
        try session.restart()
        #expect(try session.rewindableNanoseconds() == 0)
    }

    @Test func countsTheRealTimeSpentRewinding() throws {
        let harness = try SessionHarness.make()
        defer { try? FileManager.default.removeItem(at: harness.store.rootURL) }
        let uptime = LockedUptime()
        let (session, _) = try started(harness, playtime: PlaytimeClock(uptime: { uptime.value }))
        try play(session, frames: 60)
        let played = session.playtimeSeconds
        uptime.advance(10_000_000_000)
        try session.beginRewind()
        for _ in 0..<10 {
            uptime.advance(16_000_000)
            _ = try session.rewind(by: 32_000_000)
        }
        // The wait before the first step counts as one step at most.
        #expect(abs(session.playtimeSeconds - played - 0.194) < 0.000_1)
    }
}

private final class LockedUptime: @unchecked Sendable {
    private let lock = NSLock()
    private var now: UInt64 = 0
    var value: UInt64 { lock.withLock { now } }
    func advance(_ nanoseconds: UInt64) { lock.withLock { now += nanoseconds } }
}
