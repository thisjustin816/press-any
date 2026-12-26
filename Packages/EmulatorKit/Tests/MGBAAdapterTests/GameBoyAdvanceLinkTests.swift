import EmulationCore
import EmulatorDomain
import EmulatorKitTestSupport
import Foundation
@testable import MGBAAdapter
import XCTest

/// Runs two copies of `TestROMs/src/gba-link`, which trade their held buttons over the cable eight
/// times a frame and report at the start of work RAM.
final class GameBoyAdvanceLinkTests: XCTestCase {
    func testBothConsolesReceiveEveryTransfer() throws {
        let (first, second) = try makeLinkedPair()
        try run(first, frames: 30)
        let errors = report(first).errors
        for frame in 0..<600 {
            try run(first, frames: 1, input: .init(a: frame % 3 == 0), other: .init(b: frame % 5 == 0))
        }
        let reports = [report(first), report(second)]
        XCTAssertGreaterThan(reports[0].transfers, 600 * 7)
        XCTAssertEqual(reports[0].transfers, reports[1].transfers)
        XCTAssertEqual(reports[0].checksum, reports[1].checksum)
        XCTAssertEqual(reports.map(\.errors), [errors, errors])
        XCTAssertEqual(reports.map(\.player), [0, 1])
    }

    func testEachConsoleSeesTheOthersButtons() throws {
        let (first, second) = try makeLinkedPair()
        try run(first, frames: 30, input: .init(a: true), other: .init(b: true, l: true))
        for console in [first, second] {
            XCTAssertEqual(report(console).buttons, [0x001, 0x202, nil, nil])
        }
    }

    func testAGameAlreadyWaitingForTheCableFindsIt() throws {
        let first = try makeCore(), second = try makeCore()
        for _ in 0..<60 { _ = try first.runFrame(input: .init()) }
        for _ in 0..<97 { _ = try second.runFrame(input: .init()) }
        XCTAssertEqual(report(first).transfers, 0)
        try first.connectLinkCable(to: second)
        try run(first, frames: 30)
        XCTAssertGreaterThan(report(second).transfers, 100)
    }

    func testUnpluggedGamesRunOnAloneAndCanLinkAgain() throws {
        let (first, second) = try makeLinkedPair()
        try run(first, frames: 30)
        second.disconnectLinkCable()
        XCTAssertFalse(first.isLinkCableConnected)
        XCTAssertFalse(second.isLinkCableConnected)
        XCTAssertThrowsError(try first.runLinkedFrame(input: .init(), otherInput: .init()))
        for _ in 0..<30 {
            _ = try first.runFrame(input: .init())
            _ = try second.runFrame(input: .init())
        }
        // The other way around, so the second console is now player 1.
        try second.connectLinkCable(to: first)
        let before = report(first).transfers
        try run(second, frames: 30)
        XCTAssertGreaterThan(report(first).transfers, before + 100)
        XCTAssertEqual(report(second).player, 0)
        XCTAssertEqual(report(first).player, 1)
    }

    func testClosingOneConsoleUnplugsTheOther() throws {
        let first = try makeCore()
        var second: MGBAAdapter? = try makeCore()
        try first.connectLinkCable(to: XCTUnwrap(second))
        try run(first, frames: 30)
        second = nil
        XCTAssertFalse(first.isLinkCableConnected)
        _ = try first.runFrame(input: .init())
    }

    func testEitherConsoleCanResetWhileLinked() throws {
        for resetsFirst in [true, false] {
            let (first, second) = try makeLinkedPair()
            try run(first, frames: 30)
            try (resetsFirst ? first : second).reset()
            try run(first, frames: 60)
            let before = [report(first).transfers, report(second).transfers]
            try run(first, frames: 30)
            XCTAssertGreaterThan(report(first).transfers, before[0] + 100)
            XCTAssertGreaterThan(report(second).transfers, before[1] + 100)
        }
    }

    /// The first console queues what the second one's port does until its own turn.
    func testABurstOfPortChangesDoesNotBreakTheLink() throws {
        let burst = EmulatorInputState(start: true, select: true)
        for (input, other) in [(burst, EmulatorInputState()), (.init(), burst), (burst, burst)] {
            let (first, second) = try makeLinkedPair()
            try run(first, frames: 30, input: input, other: other)
            try run(first, frames: 30)
            let before = report(second).transfers
            try run(first, frames: 30)
            XCTAssertGreaterThan(report(second).transfers, before + 100)
        }
    }

    func testTheSameButtonsGiveTheSameRun() throws {
        let runs = try (0..<2).map { _ in
            let (first, second) = try makeLinkedPair()
            var frames: LinkedVideoFrames?
            for frame in 0..<120 {
                frames = try first.runLinkedFrame(input: .init(a: frame % 7 < 3), otherInput: .init(up: frame % 4 < 2))
            }
            let last = try XCTUnwrap(frames)
            XCTAssertNotEqual(last.first.bgra8888, last.second.bgra8888)
            return (report(first).checksum, report(second).checksum, last.first.bgra8888, last.second.bgra8888)
        }
        XCTAssertTrue(runs[0] == runs[1])
    }

    func testBothConsolesKeepTheirPaceAndSound() throws {
        let (first, second) = try makeLinkedPair()
        // The first frame after a start is a short one.
        try run(first, frames: 1)
        _ = (first.drainAudio(maxFrames: 4096), second.drainAudio(maxFrames: 4096))
        var nanoseconds: UInt64 = 0
        var samples = [0, 0]
        for _ in 0..<600 {
            nanoseconds += try first.runLinkedFrame(input: .init(), otherInput: .init()).first.emulatedNanoseconds
            samples[0] += first.drainAudio(maxFrames: 4096).count
            samples[1] += second.drainAudio(maxFrames: 4096).count
        }
        XCTAssertEqual(Double(nanoseconds) / 1e9, 600 / 59.7275, accuracy: 0.01)
        for count in samples { XCTAssertEqual(Double(count) / 48000, Double(nanoseconds) / 1e9, accuracy: 0.05) }
    }

    /// The consoles' 32-bit clocks go negative after 128 seconds. Only an optimized build
    /// can get that comparison wrong, so CI also runs this class as a release build.
    func testTheLinkOutlastsTheConsolesClockTurningNegative() throws {
        #if DEBUG
        throw XCTSkip("Needs swift test -c release -Xswiftc -enable-testing")
        #endif
        let (first, second) = try makeLinkedPair()
        try run(first, frames: 7_600)
        let before = report(first).transfers
        try run(first, frames: 300)
        XCTAssertGreaterThan(report(first).transfers, before + 200)
        XCTAssertEqual(report(first).errors, 0)
        XCTAssertEqual(report(second).errors, 0)
    }

    func testStatesAndSingleFramesWaitForTheCableToComeOut() throws {
        let (first, second) = try makeLinkedPair()
        let state = try makeCore().serializeState()
        for console in [first, second] {
            XCTAssertThrowsError(try console.serializeState())
            XCTAssertThrowsError(try console.deserializeState(state))
            XCTAssertThrowsError(try console.runFrame(input: .init()))
        }
        try run(first, frames: 5)
        first.disconnectLinkCable()
        try second.deserializeState(try first.serializeState())
    }

    func testTheCableNeedsTwoLoadedFreeConsoles() throws {
        let (first, second) = try makeLinkedPair()
        XCTAssertThrowsError(try makeCore().connectLinkCable(to: first))
        XCTAssertThrowsError(try second.connectLinkCable(to: first))
        XCTAssertThrowsError(try second.runLinkedFrame(input: .init(), otherInput: .init()))
        let alone = try makeCore()
        XCTAssertThrowsError(try alone.connectLinkCable(to: alone))
        XCTAssertThrowsError(try alone.connectLinkCable(to: MGBAAdapter()))
        XCTAssertThrowsError(try alone.connectLinkCable(to: FakeEmulatorCore()))
        XCTAssertFalse(alone.isLinkCableConnected)
    }

    private struct Report {
        var transfers, errors, checksum: UInt32
        /// The buttons each player sent last, nil for a player that isn't there.
        var buttons: [UInt32?]
        var player: UInt32
    }

    private func report(_ core: MGBAAdapter) -> Report {
        func read(_ offset: UInt32, bytes: UInt32) -> UInt32 {
            (0..<bytes).reduce(0) { $0 | UInt32(core.readMemory(0x0200_0000 + offset + $1) ?? 0) << (8 * $1) }
        }
        return Report(
            transfers: read(0, bytes: 4), errors: read(4, bytes: 4), checksum: read(8, bytes: 4),
            buttons: (UInt32(0)..<4).map { player in
                let word = read(12 + 2 * player, bytes: 2)
                return word == 0xffff ? nil : word & 0x3ff
            },
            player: read(20, bytes: 2)
        )
    }

    private func makeCore() throws -> MGBAAdapter {
        let core = MGBAAdapter()
        try core.loadImage(TestROMFixtures.rom("gba-link.gba"), system: .gameBoyAdvance)
        return core
    }

    private func makeLinkedPair() throws -> (MGBAAdapter, MGBAAdapter) {
        let first = try makeCore(), second = try makeCore()
        try first.connectLinkCable(to: second)
        return (first, second)
    }

    private func run(
        _ first: MGBAAdapter, frames: Int, input: EmulatorInputState = .init(), other: EmulatorInputState = .init()
    ) throws {
        for _ in 0..<frames { _ = try first.runLinkedFrame(input: input, otherInput: other) }
    }
}
