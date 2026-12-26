import EmulationCore
@testable import EmulationSession
import EmulatorDomain
import EmulatorKitTestSupport
import Foundation
@testable import SameBoyAdapter
import XCTest

/// Runs two copies of `TestROMs/src/ir-link` on two consoles that share only packets, and compares
/// what the games report at 0xDE00 with what two consoles side by side bring them.
final class RemoteInfraredTests: XCTestCase {
    /// Each game flashes and answers within milliseconds, and gives up after three.
    func testTwoGamesTradeTheBlocksTheyTradeSideBySide() throws {
        let input: (Int, Int) -> EmulatorInputState = { player, frame in
            .init(up: player == 0, left: player == 1, a: frame >= 60 && frame % 30 < 5 && frame / 30 % 2 == player)
        }
        let beside = try [makeCore(), makeCore()]
        try beside[0].connectLinkCable(to: beside[1])
        for frame in 0..<660 { _ = try beside[0].runLinkedFrame(input: input(0, frame), otherInput: input(1, frame)) }
        let expected = beside.map(report)
        XCTAssertEqual(expected.map(\.good), [20, 20])

        for delays in Delays.connections {
            let pair = try LinkedPair(makeCore(), makeCore(), delays)
            try pair.run(frames: 660, input: input)
            for connection in pair.connections {
                XCTAssertTrue(connection.isInfrared)
                XCTAssertGreaterThan(connection.statistics.replayedFrames, 0, "\(delays)")
                if delays.pause == 0 { XCTAssertLessThan(connection.statistics.waits, 20, "\(delays)") }
                try connection.unplug()
            }
            XCTAssertEqual(pair.cores.map(report), expected, "\(delays)")
        }
    }

    func testEndingInTheMiddleOfAFlashLeavesNoLightBehind() throws {
        var sawLight = false
        for frames in 61..<70 {
            let pair = try LinkedPair(makeCore(), makeCore(), Delays())
            try pair.run(frames: frames) { player, frame in .init(a: player == 0 && frame >= 60) }
            for connection in pair.connections { try connection.unplug() }
            let cores = pair.cores.map { $0 as! SameBoyAdapter }
            sawLight = sawLight || cores.contains { $0.readMemory(0xde05) == 1 }
            for core in cores {
                for _ in 0..<30 { _ = try core.runFrame(input: .init()) }
                XCTAssertEqual(core.readMemory(0xde05), 0, "\(frames)")
            }
        }
        XCTAssertTrue(sawLight)
    }

    /// A Game Boy Advance has no infrared port, so its game never switches a sensor on.
    func testAGameBoyAdvanceKeepsTheCable() throws {
        let pair = try LinkedPair(makeCore(), makeCore(.gameBoyAdvance), Delays())
        try pair.run(frames: 90) { _, frame in .init(a: frame >= 60 && frame < 65) }
        XCTAssertEqual(pair.connections.map(\.isInfrared), [false, false])
        XCTAssertEqual(pair.cores.map { report($0).good }, [0, 0])
    }

    private struct Report: Equatable { var good, bad: Int, pad: UInt8, mix: Int }

    private func report(_ core: any RemoteLinkCapability) -> Report {
        let bytes = (UInt16(0)..<8).map { (core as! SameBoyAdapter).readMemory(0xde00 + $0) ?? 0xff }
        func word(_ index: Int) -> Int { Int(bytes[index]) | Int(bytes[index + 1]) << 8 }
        return Report(good: word(0), bad: word(2), pad: bytes[4], mix: word(6))
    }

    private func makeCore(_ model: HardwareModel = .gameBoyColor) throws -> SameBoyAdapter {
        let core = SameBoyAdapter()
        try core.setHardwareModel(model)
        core.setButtonBounce(false)
        do {
            try core.loadImage(TestROMFixtures.rom("ir-link.gbc"), system: .gameBoyColor)
        } catch SameBoyAdapterError.bootROMUnavailable {
            throw XCTSkip("Generate the boot ROMs first")
        }
        try core.skipBootAnimation()
        for _ in 0..<30 { _ = try core.runFrame(input: .init()) }
        return core
    }
}
