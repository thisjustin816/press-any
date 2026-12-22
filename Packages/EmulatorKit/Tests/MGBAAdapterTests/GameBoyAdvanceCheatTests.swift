import EmulatorDomain
import EmulatorKitTestSupport
import Foundation
@testable import MGBAAdapter
import XCTest

/// Codes for `gba-buttons.gba`, checked by the memory they change while the game runs.
final class GameBoyAdvanceCheatTests: XCTestCase {
    /// Runs once a frame in the game's loop.
    private static let masterCode = "10000282 0007"

    func testEachFormatWritesItsValueEveryFrame() throws {
        let formats: [(codes: [String], address: UInt32, value: UInt8)] = [
            (["02000010 000000AB"], 0x0200_0010, 0xAB), // GameShark, decrypted
            (["DF4FF124 9EB1FD0E"], 0x0200_0010, 0xAB), // the same, encrypted as published
            (["DF4FF1249EB1FD0E"], 0x0200_0010, 0xAB),
            (["00220011 000000CD"], 0x0202_0011, 0xCD), // Action Replay, decrypted
            (["536AEA99 55D942A2"], 0x0202_0011, 0xCD), // the same, encrypted
            (["82000020 1234"], 0x0200_0020, 0x34), // CodeBreaker
            (["32000022 0056"], 0x0200_0022, 0x56),
            (["02000030:78"], 0x0200_0030, 0x78),
        ]
        for (codes, address, value) in formats {
            let core = try makeCore()
            try core.setCheats([codes])
            XCTAssertEqual(core.readMemory(address), 0, "\(codes) wait for a frame")
            try run(core)
            XCTAssertEqual(core.readMemory(address), value, "\(codes)")
        }
    }

    func testCheatsFollowTheListTheSwitchAResetAndAState() throws {
        let core = try makeCore()
        let state = try core.serializeState()
        try core.setCheats([["82000020 1234"], ["32000030 0056"]])
        try run(core)
        XCTAssertEqual([core.readMemory(0x0200_0020), core.readMemory(0x0200_0030)], [0x34, 0x56])

        core.setCheatsEnabled(false)
        try core.deserializeState(state)
        try run(core)
        XCTAssertEqual(core.readMemory(0x0200_0020), 0)
        core.setCheatsEnabled(true)
        try run(core)
        XCTAssertEqual(core.readMemory(0x0200_0020), 0x34)

        try core.setCheats([["32000030 0056"]])
        try core.deserializeState(state)
        try run(core)
        XCTAssertEqual([core.readMemory(0x0200_0020), core.readMemory(0x0200_0030)], [0, 0x56])
        try core.reset()
        try run(core)
        XCTAssertEqual(core.readMemory(0x0200_0030), 0x56)
    }

    func testCheatsSetBeforeTheImageApplyToIt() throws {
        let core = MGBAAdapter()
        try core.setCheats([["82000020 1234"]])
        try core.loadImage(rom(), system: .gameBoyAdvance)
        try run(core)
        XCTAssertEqual(core.readMemory(0x0200_0020), 0x34)
    }

    func testAROMPatchIsPutBackWhenItsCheatGoes() throws {
        let core = try makeCore()
        let address: UInt32 = 0x0800_06D4
        let original = core.readMemory(address)
        XCTAssertNotEqual(original, 0x34)
        try core.setCheats([["6000036A 00001234"], ["6000036A 00001234"]])
        try run(core)
        XCTAssertEqual(core.readMemory(address), 0x34)
        try core.setCheats([["6000036A 00001234"]])
        try run(core)
        XCTAssertEqual(core.readMemory(address), 0x34)
        try core.setCheats([])
        XCTAssertEqual(core.readMemory(address), original)
    }

    func testCheatsWithTheSameMasterCodeRunTogether() throws {
        let core = try makeCore()
        let hook: UInt32 = 0x0800_0282
        let instruction = core.readMemory(hook + 1)
        let plain = try makeCore()
        let cheats = [[Self.masterCode, "82000020 1234"], [Self.masterCode, "82000030 5678"]]
        try core.setCheats(cheats)
        XCTAssertNotEqual(core.readMemory(hook + 1), instruction)
        try run(core)
        XCTAssertEqual([core.readMemory(0x0200_0020), core.readMemory(0x0200_0030)], [0x34, 0x78])
        try run(plain)
        XCTAssertEqual(try core.runFrame(input: .init()).bgra8888, try plain.runFrame(input: .init()).bgra8888,
                       "the game's own instruction still runs")

        try core.setCheats([cheats[1]])
        try run(core)
        XCTAssertEqual(core.readMemory(0x0200_0030), 0x78)
        try core.setCheats([])
        XCTAssertEqual(core.readMemory(hook + 1), instruction)
        try run(core)
    }

    func testAConditionCoversTheRestOfItsCheat() throws {
        // Decrypted Action Replay: while the byte at 0x02000040 is 1, write 0xCD.
        for (codes, value) in [
            (["88200040 00000001", "00200041 000000CD"], UInt8(0)),
            (["88200040 00000000", "00200041 000000CD"], 0xCD),
        ] {
            let core = try makeCore()
            try core.setCheats([codes])
            try run(core)
            XCTAssertEqual(core.readMemory(0x0200_0041), value, "\(codes)")
        }
    }

    func testUnreadableCodesAreNamedAndLeaveTheCheatsAlone() throws {
        let core = MGBAAdapter()
        for (codes, index) in [
            (["82000020 1234"], nil), ([Self.masterCode], nil),
            (["42000020 1234", "00000004 0002"], nil), // a CodeBreaker fill takes two lines
            (["42000020 1234"], 0),
            (["82000020 1234", "42000020 1234"], 1),
            (["42000020 1234", "02000030:78"], 1),
            // An unfinished Action Replay ROM patch, then codes that grow the list it is in.
            (["00000000 1800036A"] + Array(repeating: "080006D4:12345678", count: 8) + ["00000001 00000000"], 1),
            (["82000020 1234", "014200C0"], 1), (["990-00B-EFA"], 0), ([""], 0), (["82000020 12345"], 0),
            (["82000020 1234 5"], 0), (["82000020 123456789"], 0), (["8200002G 1234"], 0), (["02000030:789"], 0),
            (["82000020 é234"], 0), (["82000020"], 0), (["82000020:"], 0),
            (["00000000 10200040", "00000001 00000000"], 0), // waits for a button on the cheat device
        ] as [([String], Int?)] {
            XCTAssertEqual(core.firstUnreadableCode(in: codes), index, "\(codes)")
        }
        XCTAssertEqual(core.firstUnreadableCode(in: []), nil)

        try core.loadImage(rom(), system: .gameBoyAdvance)
        try core.setCheats([["82000020 1234"]])
        XCTAssertThrowsError(try core.setCheats([["32000030 0056"], ["NOPE"]])) {
            XCTAssertEqual($0 as? MGBAAdapterError, .cheatCodeRefused)
        }
        try run(core)
        XCTAssertEqual([core.readMemory(0x0200_0020), core.readMemory(0x0200_0030)], [0x34, 0])
    }

    private func rom() throws -> Data { try TestROMFixtures.rom("gba-buttons.gba") }

    private func makeCore() throws -> MGBAAdapter {
        let core = MGBAAdapter()
        try core.loadImage(rom(), system: .gameBoyAdvance)
        try run(core)
        return core
    }

    /// Past the game's boot, which draws for several frames before its loop.
    private func run(_ core: MGBAAdapter) throws {
        for _ in 0..<12 { _ = try core.runFrame(input: .init()) }
    }
}
