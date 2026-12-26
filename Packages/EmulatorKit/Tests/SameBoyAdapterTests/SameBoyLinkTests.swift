import EmulationCore
import EmulatorDomain
import EmulatorKitTestSupport
import Foundation
@testable import SameBoyAdapter
import XCTest

/// Runs two copies of `TestROMs/src/gbdk450-link`, which trade their D-pads over the cable and
/// report at 0xDE00.
final class SameBoyLinkTests: XCTestCase {
    override func setUpWithError() throws {
        try SameBoyAdapterTests.requireGeneratedBootROMs()
    }

    func testEveryPairOfModelsTradesEveryByte() throws {
        let pairs: [(HardwareModel, HardwareModel)] = [
            (.gameBoy, .gameBoy), (.gameBoyColor, .gameBoyColor), (.gameBoy, .gameBoyColor),
            (.gameBoyAdvance, .gameBoyPocket), (.superGameBoy, .gameBoyColor), (.gameBoy, .superGameBoy),
        ]
        for models in pairs {
            let (first, second) = try makeLinkedPair(models)
            try startClock(first)
            for frame in 0..<300 {
                try run(first, frames: 1, input: .init(up: frame % 8 < 4), other: .init(left: frame % 6 < 3))
            }
            let reports = [report(first), report(second)]
            XCTAssertGreaterThan(reports[0].transfers, 1000, "\(models)")
            XCTAssertEqual(reports.map(\.errors), [0, 0], "\(models)")
            XCTAssertLessThanOrEqual(abs(reports[0].transfers - reports[1].transfers), 1, "\(models)")
            XCTAssertEqual(reports.map(\.drivesClock), [true, false], "\(models)")
        }
    }

    func testEitherConsoleCanDriveTheClock() throws {
        let (first, second) = try makeLinkedPair()
        // The second one is ahead, and its first byte would reach a game that is still starting.
        try run(first, frames: 10)
        try run(first, frames: 10, other: .init(start: true))
        try run(first, frames: 60, input: .init(up: true, left: true), other: .init(down: true))
        XCTAssertEqual(report(first).pad, 0b1000)
        XCTAssertEqual(report(second).pad, 0b0110)
        XCTAssertTrue(report(second).drivesClock)
        XCTAssertEqual([report(first).errors, report(second).errors], [0, 0])
    }

    /// Some games listen for a partner for part of each frame and call in the rest, so two whose
    /// frames start together never hear each other.
    func testTheConsolesFramesDontStartTogether() throws {
        let (first, second) = try makeLinkedPair()
        try run(first, frames: 30)
        let rows = [first, second].map { Int($0.readMemory(0xff44) ?? 0) }
        XCTAssertGreaterThan(abs(rows[0] - rows[1]), 40)
    }

    func testTheFastClockTradesEveryByte() throws {
        let (first, second) = try makeLinkedPair((.gameBoyColor, .gameBoyColor))
        try startClock(first, fast: true)
        try run(first, frames: 300, input: .init(right: true), other: .init(up: true))
        XCTAssertTrue(report(first).isFast)
        XCTAssertGreaterThan(report(second).transfers, 1000)
        XCTAssertEqual([report(first).errors, report(second).errors], [0, 0])
        XCTAssertEqual([report(first).pad, report(second).pad], [0b0100, 0b0001])
    }

    func testAConsoleAloneReceivesNothing() throws {
        let core = try makeCore(.gameBoyColor)
        for _ in 0..<10 { _ = try core.runFrame(input: .init(start: true)) }
        for _ in 0..<60 { _ = try core.runFrame(input: .init()) }
        XCTAssertTrue(report(core).drivesClock)
        XCTAssertEqual(report(core).transfers, 0)
    }

    func testUnpluggedGamesRunOnAloneAndCanLinkAgain() throws {
        let (first, second) = try makeLinkedPair()
        try startClock(first)
        try run(first, frames: 60)
        second.disconnectLinkCable()
        XCTAssertFalse(first.isLinkCableConnected)
        XCTAssertFalse(second.isLinkCableConnected)
        XCTAssertThrowsError(try first.runLinkedFrame(input: .init(), otherInput: .init()))
        let before = report(second).transfers
        for _ in 0..<30 {
            _ = try first.runFrame(input: .init())
            _ = try second.runFrame(input: .init())
        }
        XCTAssertEqual(report(second).transfers, before)
        try second.connectLinkCable(to: first)
        try run(second, frames: 60)
        XCTAssertGreaterThan(report(second).transfers, before + 200)
    }

    func testClosingOneConsoleUnplugsTheOther() throws {
        let first = try makeCore(.gameBoy)
        var second: SameBoyAdapter? = try makeCore(.gameBoy)
        try first.connectLinkCable(to: XCTUnwrap(second))
        try startClock(first)
        second = nil
        XCTAssertFalse(first.isLinkCableConnected)
        _ = try first.runFrame(input: .init())
    }

    func testAResetOrAModelChangeKeepsTheCableIn() throws {
        for changesFirst in [true, false] {
            let (first, second) = try makeLinkedPair()
            let changed = changesFirst ? first : second
            try changed.reset()
            try run(first, frames: 400)
            try changed.setHardwareModel(.gameBoyColor)
            XCTAssertTrue(first.isLinkCableConnected)
            XCTAssertTrue(second.isLinkCableConnected)
            try run(first, frames: 400)
            try startClock(first)
            try run(first, frames: 60)
            XCTAssertGreaterThan(report(second).transfers, 200)
            XCTAssertEqual([report(first).errors, report(second).errors], [0, 0])
        }
    }

    /// Redrawing a picture runs one console's next frame and then undoes it.
    func testChangingAPaletteSendsNothingToTheOtherConsole() throws {
        let runs = try [false, true].map { changesPalette in
            let (first, second) = try makeLinkedPair()
            try startClock(first)
            for frame in 0..<120 {
                try run(first, frames: 1, input: .init(up: frame % 8 < 4), other: .init(left: frame % 6 < 3))
                guard changesPalette else { continue }
                for console in [first, second] {
                    _ = try console.setDisplaySettings(
                        colorCorrection: .off, dmgPalette: .builtIn(frame % 2 == 0 ? .pocket : .grey), advanceColors: .gameBoyAdvance
                    )
                }
            }
            return [first, second].flatMap { [report($0).history, report($0).transfers, report($0).errors] }
        }
        XCTAssertEqual(runs[0], runs[1])
    }

    func testThePrinterComesBackWhenTheCableIsOut() throws {
        let core = try makeCore(.gameBoy), other = try makeCore(.gameBoy)
        core.setPrinterConnected(true)
        try core.connectLinkCable(to: other)
        core.setPrinterConnected(false)
        core.setPrinterConnected(true)
        try startClock(core)
        try run(core, frames: 30)
        XCTAssertGreaterThan(report(other).transfers, 50)
        XCTAssertTrue(core.drainPrinterEvents().isEmpty)
        core.disconnectLinkCable()
        for _ in 0..<30 { _ = try core.runFrame(input: .init()) }
        XCTAssertFalse(core.drainPrinterEvents().isEmpty)
    }

    func testStatesAndSingleFramesWaitForTheCableToComeOut() throws {
        let (first, second) = try makeLinkedPair()
        let state = try makeCore(.gameBoy).serializeState()
        for console in [first, second] {
            XCTAssertThrowsError(try console.serializeState())
            XCTAssertThrowsError(try console.deserializeState(state))
            XCTAssertThrowsError(try console.runFrame(input: .init()))
        }
        first.disconnectLinkCable()
        try second.deserializeState(try first.serializeState())
    }

    func testBothConsolesKeepTheirPaceAndSound() throws {
        for models in [(HardwareModel.gameBoy, HardwareModel.gameBoyColor), (.superGameBoy, .gameBoy)] {
            let (first, second) = try makeLinkedPair(models)
            for console in [first, second] { while !console.drainAudio(maxFrames: 4096).isEmpty {} }
            var nanoseconds: UInt64 = 0, samples = [0, 0]
            for _ in 0..<600 {
                let frames = try first.runLinkedFrame(input: .init(), otherInput: .init())
                nanoseconds += frames.first.emulatedNanoseconds
                samples[0] += first.drainAudio(maxFrames: 4096).count
                samples[1] += second.drainAudio(maxFrames: 4096).count
            }
            for count in samples {
                XCTAssertEqual(Double(count) / 48000, Double(nanoseconds) / 1e9, accuracy: 0.05, "\(models)")
            }
        }
    }

    func testTheCableNeedsTwoLoadedFreeConsoles() throws {
        let (first, second) = try makeLinkedPair()
        XCTAssertThrowsError(try makeCore(.gameBoy).connectLinkCable(to: first))
        XCTAssertThrowsError(try second.runLinkedFrame(input: .init(), otherInput: .init()))
        let alone = try makeCore(.gameBoy)
        XCTAssertThrowsError(try alone.connectLinkCable(to: alone))
        XCTAssertThrowsError(try alone.connectLinkCable(to: SameBoyAdapter()))
        XCTAssertThrowsError(try alone.connectLinkCable(to: FakeEmulatorCore()))
        XCTAssertFalse(alone.isLinkCableConnected)
    }

    private struct Report {
        var transfers, errors: Int
        /// The other console's D-pad, right, left, up and down from the lowest bit.
        var pad: UInt8
        var drivesClock, isFast: Bool
        var history: Int
    }

    private func report(_ core: SameBoyAdapter) -> Report {
        let bytes = (UInt16(0)..<8).map { core.readMemory(0xde00 + $0) ?? 0xff }
        return Report(
            transfers: Int(bytes[0]) | Int(bytes[1]) << 8, errors: Int(bytes[2]) | Int(bytes[3]) << 8,
            pad: bytes[4] & 0x0f, drivesClock: bytes[5] == 1, isFast: bytes[6] == 1, history: Int(bytes[7])
        )
    }

    private func makeCore(_ model: HardwareModel) throws -> SameBoyAdapter {
        let core = SameBoyAdapter()
        try core.setHardwareModel(model)
        core.setButtonBounce(false)
        try core.loadImage(TestROMFixtures.rom("gbdk450-link.gbc"), system: .gameBoyColor)
        try core.skipBootAnimation()
        for _ in 0..<30 { _ = try core.runFrame(input: .init()) }
        return core
    }

    private func makeLinkedPair(
        _ models: (HardwareModel, HardwareModel) = (.gameBoy, .gameBoy)
    ) throws -> (SameBoyAdapter, SameBoyAdapter) {
        let first = try makeCore(models.0), second = try makeCore(models.1)
        try first.connectLinkCable(to: second)
        return (first, second)
    }

    private func startClock(_ core: SameBoyAdapter, fast: Bool = false) throws {
        try run(core, frames: 10, input: .init(b: fast, start: true))
    }

    private func run(
        _ first: SameBoyAdapter, frames: Int, input: EmulatorInputState = .init(), other: EmulatorInputState = .init()
    ) throws {
        for _ in 0..<frames { _ = try first.runLinkedFrame(input: input, otherInput: other) }
    }
}
