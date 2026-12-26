import EmulationCore
@testable import EmulationSession
import EmulatorDomain
import EmulatorKitTestSupport
import Foundation
@testable import MGBAAdapter
@testable import SameBoyAdapter
import XCTest

/// Runs two consoles that share nothing but the packets their cables send, over a connection with
/// delay, and compares what the games received with what a real cable brings them.
final class RemoteCableTests: XCTestCase {
    func testAGameBoyTradesTheBlocksARealCableTrades() throws {
        let cores = try [makeGameBoy("gbdk450-trade.gbc"), makeGameBoy("gbdk450-trade.gbc")]
        try cores[0].connectLinkCable(to: cores[1])
        for frame in 0..<500 { _ = try cores[0].runLinkedFrame(input: .init(a: frame < 5), otherInput: .init()) }
        let expected = cores.map(tradeReport)
        XCTAssertEqual(expected.map(\.rounds), [3, 3])

        for delays in Delays.connections {
            let pair = try LinkedPair(makeGameBoy("gbdk450-trade.gbc"), makeGameBoy("gbdk450-trade.gbc"), delays)
            try pair.run(frames: 500) { player, frame in .init(a: player == 0 && frame < 5) }
            for connection in pair.connections { try connection.unplug() }
            let reports = pair.cores.map { tradeReport($0 as! SameBoyAdapter) }
            XCTAssertEqual(reports.map(\.history), expected.map(\.history), "\(delays)")
            XCTAssertEqual(reports.map(\.errors), [0, 0], "\(delays)")
            guard delays.pause == 0 else { continue }
            XCTAssertEqual(reports.map(\.blockFrames), expected.map(\.blockFrames), "\(delays)")
            for connection in pair.connections { XCTAssertLessThan(connection.statistics.waits, 10, "\(delays)") }
        }
    }

    func testEitherGameBoyCanDriveTheClock() throws {
        let pair = try LinkedPair(makeGameBoy("gbdk450-link.gbc"), makeGameBoy("gbdk450-link.gbc", .gameBoy), Delays(delay: 8, jitter: 4))
        try pair.run(frames: 200) { player, frame in player == 1 ? .init(left: true, start: frame < 5) : .init(up: true) }
        let reports = pair.cores.map { core in (0..<6).map { (core as! SameBoyAdapter).readMemory(0xde00 + $0) ?? 0xff } }
        for report in reports {
            XCTAssertGreaterThan(Int(report[0]) | Int(report[1]) << 8, 500)
            XCTAssertEqual(Array(report[2...3]), [0, 0], "transfers with a wrong count")
        }
        XCTAssertEqual(reports.map { $0[4] & 0x0f }, [0b0010, 0b0100])
        XCTAssertEqual(reports.map { $0[5] }, [0, 1])
    }

    func testAGameBoyAdvanceReceivesEveryTransfer() throws {
        for delays in Delays.connections {
            let pair = try LinkedPair(makeAdvance(), makeAdvance(), delays)
            try pair.run(frames: 60) { _, _ in .init() }
            let before = pair.cores.map(advanceReport)
            try pair.run(frames: 240) { player, frame in player == 0 ? .init(a: frame % 40 < 20) : .init(b: true, l: true) }
            let after = pair.cores.map(advanceReport)
            for (before, after) in zip(before, after) {
                XCTAssertGreaterThan(after.transfers, before.transfers + 240 * 7, "\(delays)")
                XCTAssertEqual(after.errors, before.errors, "\(delays)")
            }
            XCTAssertEqual(after.map(\.player), [0, 1])
            XCTAssertEqual(after[0].buttons.1, 0x202)
        }
    }

    /// The games send different words from one frame to the next, so some frames get replayed.
    func testAReplayedFrameIsHeardOnce() throws {
        let pair = try LinkedPair(makeAdvance(), makeAdvance(), Delays(delay: 30, jitter: 10))
        try pair.run(frames: 300) { player, frame in .init(a: (frame + player) % 7 < 3) }
        XCTAssertGreaterThan(pair.connections[0].statistics.replayedFrames, 20)
        for player in 0..<2 {
            let seconds = Double(pair.connections[player].statistics.frames) / 59.7275
            XCTAssertEqual(Double(pair.samples[player]) / 48000, seconds, accuracy: 0.1)
        }
    }

    func testASnapshotPutsBackTheWholeConsole() throws {
        for core in [try makeAdvance(), try makeGameBoy("mbc5-battery.gb"), try makeGameBoy("gbdk450-trade.gbc")] as [any RemoteLinkCapability] {
            let port = SilentPort()
            try core.connectRemoteCable(player: 0, port: port)
            for _ in 0..<30 { _ = try core.runFrame(input: .init()) }
            let snapshot = try core.takeLinkSnapshot(reusing: nil)
            let runs = try (0..<2).map { _ in
                try core.restoreLinkSnapshot(snapshot)
                port.sent = []
                var picture = Data()
                for frame in 0..<40 { picture = try core.runFrame(input: .init(a: frame % 8 < 4, b: frame % 9 < 4)).bgra8888 }
                return (picture, core.linkTime, port.sent, try core.persistentSaveData())
            }
            XCTAssertEqual(runs[0].0, runs[1].0)
            XCTAssertEqual(runs[0].1, runs[1].1)
            XCTAssertEqual(runs[0].2, runs[1].2)
            XCTAssertEqual(runs[0].3, runs[1].3)
        }
    }

    func testAConsoleTakesOneCable() throws {
        let port = SilentPort()
        for cores in [[try makeAdvance(), try makeAdvance()], [try makeGameBoy("gbdk450-link.gbc"), try makeGameBoy("gbdk450-link.gbc")]] as [[any LinkCableCapability & RemoteLinkCapability]] {
            try cores[0].connectRemoteCable(player: 0, port: port)
            XCTAssertThrowsError(try cores[0].connectRemoteCable(player: 1, port: port))
            XCTAssertThrowsError(try cores[1].connectLinkCable(to: cores[0]))
            cores[0].disconnectRemoteCable()
            try cores[1].connectLinkCable(to: cores[0])
            XCTAssertThrowsError(try cores[0].connectRemoteCable(player: 0, port: port))
        }
    }

    private final class SilentPort: RemoteLinkPort {
        var sent: [LinkTransfer] = []
        func started(_ transfer: LinkTransfer) -> UInt32 {
            sent.append(transfer)
            return .max
        }
        func nextTransfer(now: UInt64) -> LinkTransfer? { nil }
        func arrived(answer: UInt32) -> UInt32 { .max }
    }

    private func makeGameBoy(_ rom: String, _ model: HardwareModel = .gameBoyColor) throws -> SameBoyAdapter {
        let core = SameBoyAdapter()
        try core.setHardwareModel(model)
        core.setButtonBounce(false)
        do {
            try core.loadImage(TestROMFixtures.rom(rom), system: .gameBoyColor)
        } catch SameBoyAdapterError.bootROMUnavailable {
            throw XCTSkip("Generate the boot ROMs first")
        }
        try core.skipBootAnimation()
        for _ in 0..<40 { _ = try core.runFrame(input: .init()) }
        _ = core.drainAudio(maxFrames: 1 << 16)
        return core
    }

    private func makeAdvance() throws -> MGBAAdapter {
        let core = MGBAAdapter()
        try core.loadImage(TestROMFixtures.rom("gba-link.gba"), system: .gameBoyAdvance)
        return core
    }

    private struct TradeReport { var rounds, errors, history, blockFrames: Int }

    private func tradeReport(_ core: SameBoyAdapter) -> TradeReport {
        let words = (UInt16(0)..<4).map { word in
            Int(core.readMemory(0xdd00 + 2 * word) ?? 0xff) | Int(core.readMemory(0xdd01 + 2 * word) ?? 0xff) << 8
        }
        return TradeReport(rounds: words[0], errors: words[1], history: words[2], blockFrames: words[3])
    }

    private func advanceReport(_ core: any RemoteLinkCapability) -> (transfers: UInt32, errors: UInt32, buttons: (UInt32, UInt32), player: UInt32) {
        func read(_ offset: UInt32, _ bytes: UInt32) -> UInt32 {
            (0..<bytes).reduce(0) { $0 | UInt32((core as! MGBAAdapter).readMemory(0x0200_0000 + offset + $1) ?? 0) << (8 * $1) }
        }
        return (read(0, 4), read(4, 4), (read(12, 2) & 0x3ff, read(14, 2) & 0x3ff), read(20, 2))
    }
}
