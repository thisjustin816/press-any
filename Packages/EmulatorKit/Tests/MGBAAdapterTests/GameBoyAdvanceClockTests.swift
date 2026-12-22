import EmulationCore
import EmulatorDomain
import EmulatorKitTestSupport
import Foundation
@testable import MGBAAdapter
import XCTest

/// Runs `TestROMs/src/gba-clock`, which mGBA takes for an edited Pokémon Emerald. It counts boots in
/// the first half of a 128 KB flash save and A presses in the second, and keeps the clock's bytes at
/// the start of work RAM.
final class GameBoyAdvanceClockTests: XCTestCase {
    private static let flashSize = 0x2_0000

    func testTheClockIsThePhonesOwnTime() throws {
        let before = Date()
        let core = try makeCore()
        try run(core, frames: 2)
        let shown = try XCTUnwrap(clock(core)), after = Date()
        XCTAssertGreaterThanOrEqual(shown.timeIntervalSince(before), -1)
        XCTAssertLessThanOrEqual(shown.timeIntervalSince(after), 0)
    }

    func testBothHalvesOfTheSaveComeBack() throws {
        let core = try makeCore()
        for _ in 0..<3 { try press(core) }
        let save = try settledSave(core)
        XCTAssertEqual(counts(save), [1, 3])

        let reopened = try makeCore(save: save)
        XCTAssertEqual(counts(try settledSave(reopened)), [2, 3])
        // Other emulators and cartridge readers leave the clock's 16 bytes out.
        let plain = Data(save.prefix(Self.flashSize))
        XCTAssertEqual(plain.count, Self.flashSize)
        let imported = try makeCore(save: plain)
        XCTAssertEqual(counts(try settledSave(imported)), [2, 3])
        XCTAssertNotNil(clock(imported))
    }

    func testAStateBringsItsSaveBackAndTheClockStaysCurrent() throws {
        let core = try makeCore()
        try press(core)
        let state = try core.serializeState()
        try press(core)
        XCTAssertEqual(counts(try settledSave(core)), [1, 2])
        Thread.sleep(forTimeInterval: 1.1)
        let loaded = Date()
        try core.deserializeState(state)
        try run(core, frames: 2)
        XCTAssertEqual(counts(try core.persistentSaveData()), [1, 1])
        XCTAssertGreaterThanOrEqual(try XCTUnwrap(clock(core)).timeIntervalSince(loaded), -1)
    }

    func testPlayingWithoutSavingLeavesTheSaveAlone() throws {
        let core = try makeCore()
        let save = try settledSave(core), state = try core.serializeState()
        Thread.sleep(forTimeInterval: 1.1)
        try run(core, frames: 120)
        XCTAssertEqual(try core.persistentSaveData(), save)
        let resumed = MGBAAdapter()
        try resumed.loadImage(TestROMFixtures.rom("gba-clock.gba"), system: .gameBoyAdvance)
        try resumed.loadPersistentSave(save)
        try resumed.deserializeState(state)
        try run(resumed, frames: 120)
        XCTAssertEqual(try resumed.persistentSaveData(), save)
    }

    private func makeCore(save: Data? = nil) throws -> MGBAAdapter {
        let core = MGBAAdapter()
        try core.loadImage(TestROMFixtures.rom("gba-clock.gba"), system: .gameBoyAdvance)
        try core.loadPersistentSave(save)
        try run(core, frames: 30)
        return core
    }

    private func run(_ core: MGBAAdapter, frames: Int, input: EmulatorInputState = .init()) throws {
        for _ in 0..<frames { _ = try core.runFrame(input: input) }
    }

    private func press(_ core: MGBAAdapter) throws {
        try run(core, frames: 3, input: .init(a: true))
        try run(core, frames: 3)
    }

    /// The save once mGBA has added the clock, a moment after the game last wrote.
    private func settledSave(_ core: MGBAAdapter) throws -> Data {
        try run(core, frames: 60)
        let save = try core.persistentSaveData()
        XCTAssertEqual(save.count, Self.flashSize + 16)
        return save
    }

    /// Boots and A presses.
    private func counts(_ save: Data) -> [UInt8] { [save[0], save[0x1_0000]] }

    /// Nil unless the bytes are a real date and time.
    private func clock(_ core: MGBAAdapter) -> Date? {
        let values = (0..<7).compactMap { core.readMemory(0x0200_0000 + $0) }.map { Int($0 >> 4) * 10 + Int($0 & 15) }
        let calendar = Calendar(identifier: .gregorian)
        let date = calendar.date(from: DateComponents(
            year: 2_000 + values[0], month: values[1], day: values[2], hour: values[4], minute: values[5], second: values[6]
        ))
        return date.flatMap { calendar.component(.weekday, from: $0) == values[3] + 1 ? $0 : nil }
    }
}
