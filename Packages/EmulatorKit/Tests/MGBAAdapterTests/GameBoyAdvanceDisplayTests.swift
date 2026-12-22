import EmulationCore
import EmulatorDomain
import EmulatorKitTestSupport
import Foundation
@testable import MGBAAdapter
import SameBoyAdapter
import XCTest

final class GameBoyAdvanceDisplayTests: XCTestCase {
    func testColorCorrectionRecolorsThePictureWithoutChangingTheGame() throws {
        let plain = try makeCore("gba-buttons.gba"), corrected = try makeCore("gba-buttons.gba")
        for correction in ColorCorrection.allCases {
            let table = AdvanceColorTable.colors(for: correction)
            _ = try show(correction, on: corrected)
            for input in [EmulatorInputState(a: true), .init(right: true), .init()] {
                let expected = try plain.runFrame(input: input), frame = try corrected.runFrame(input: input)
                let original = colors(expected)
                XCTAssertGreaterThan(Set(original).count, 3)
                XCTAssertEqual(colors(frame), table.map { table in original.map { table[rgb555($0)] } } ?? original, "\(correction)")
                XCTAssertEqual(colors(frame) == original, correction == .off, "\(correction)")
                XCTAssertEqual(frame.emulatedNanoseconds, expected.emulatedNanoseconds)
            }
        }
    }

    func testCorrectionsDifferAndKeepBlackBlack() throws {
        let tables = ColorCorrection.allCases.compactMap { AdvanceColorTable.colors(for: $0) }
        XCTAssertEqual(tables.count, ColorCorrection.allCases.count - 1, "Original has none")
        XCTAssertEqual(Set(tables).count, tables.count)
        XCTAssertTrue(tables.allSatisfy { $0.count == 32_768 && $0.allSatisfy { $0 >> 24 == 0xFF } })
        let accurate = try XCTUnwrap(AdvanceColorTable.colors(for: .accurate))
        XCTAssertEqual(accurate[0], 0xFF00_0000)
        // Pure red, green and blue stay the strongest channel of their own color.
        XCTAssertEqual([0x001F, 0x03E0, 0x7C00].map { strongestChannel(accurate[$0]) }, [2, 1, 0])
    }

    func testAPausedGameRedrawsFromALoadedState() throws {
        let core = try makeCore("gba-buttons.gba")
        XCTAssertNil(try show(.off, on: MGBAAdapter()), "nothing to draw before a game")
        try run(core, frames: 5)
        let still = try core.serializeState()
        let held = EmulatorInputState(right: true, b: true)
        let expected = try colors(core.runFrame(input: held))
        try run(core, frames: 40, input: held)
        XCTAssertNotEqual(try colors(core.runFrame(input: held)), expected)
        try core.deserializeState(still)
        // Loading leaves a few samples of its own, which the first read moves along.
        for _ in 0..<2 { _ = core.drainAudio(maxFrames: 100_000) }
        let shown = try XCTUnwrap(show(.off, on: core))
        XCTAssertEqual(colors(shown), expected)
        XCTAssertEqual(shown.emulatedNanoseconds, 0)
        XCTAssertTrue(core.drainAudio(maxFrames: 100_000).isEmpty)
        XCTAssertEqual(try colors(core.runFrame(input: held)), expected, "the game doesn't advance")
        try core.reset()
        XCTAssertNil(try show(.balanced, on: core), "no picture until a frame runs")
    }

    func testChangingColorsLeavesTheGameAndItsSoundAlone() throws {
        let plain = try makeCore("gba-buttons.gba"), recolored = try makeCore("gba-buttons.gba")
        for frame in 0..<30 {
            for core in [plain, recolored] { try run(core, frames: 1, input: .init(l: true)) }
            _ = try show(frame.isMultiple(of: 2) ? .accurate : .off, on: recolored)
            XCTAssertEqual(recolored.drainAudio(maxFrames: 4_096), plain.drainAudio(maxFrames: 4_096), "frame \(frame)")
        }
        XCTAssertEqual(try recolored.serializeState(), try plain.serializeState())
    }

    func testSunlightReachesOnlyCartridgesThatSenseIt() throws {
        let light = try makeCore("gba-light.gba")
        XCTAssertTrue(light.hasLightSensor)
        XCTAssertFalse(light.hasTiltSensor || light.hasTurnSensor)
        for rom in ["gba-tilt.gba", "gba-turn.gba", "gba-buttons.gba"] {
            XCTAssertFalse(try makeCore(rom).hasLightSensor, rom)
        }
        XCTAssertFalse(MGBAAdapter().hasLightSensor)

        XCTAssertEqual(reading(light), 0xE9, "dark until the player says otherwise")
        var readings: [Int] = []
        for sunlight in Sunlight.allCases {
            light.setSunlight(sunlight)
            try run(light, frames: 3)
            readings.append(reading(light))
        }
        XCTAssertEqual(readings, [0xE9, 228, 222, 215, 206, 191, 171, 149, 124, 94, 0x32])
        try light.reset()
        try run(light, frames: 10)
        XCTAssertEqual(reading(light), 0x32, "restarting keeps the sun out")
    }

    func testSunlightStaysInItsRange() {
        XCTAssertEqual([-3, 0, 7, 10, 99].map { Sunlight(level: $0).level }, [0, 0, 7, 10, 10])
        XCTAssertEqual(Sunlight.allCases.map(\.displayName).first, "Dark")
        XCTAssertEqual(Sunlight.defaultValue.displayName, "50%")
        XCTAssertEqual(Sunlight.allCases.map(\.displayName).last, "Full Sun")
    }

    private func makeCore(_ rom: String) throws -> MGBAAdapter {
        let core = MGBAAdapter()
        try core.loadImage(TestROMFixtures.rom(rom), system: .gameBoyAdvance)
        try run(core, frames: 10)
        return core
    }

    private func run(_ core: MGBAAdapter, frames: Int, input: EmulatorInputState = .init()) throws {
        for _ in 0..<frames { _ = try core.runFrame(input: input) }
    }

    private func show(_ correction: ColorCorrection, on core: MGBAAdapter) throws -> EmulatorVideoFrame? {
        try core.setDisplaySettings(colorCorrection: correction, dmgPalette: .builtIn(.grey), advanceColors: .gameBoyColor)
    }

    private func reading(_ core: MGBAAdapter) -> Int {
        Int(core.readMemory(0x0200_0006) ?? 0) | Int(core.readMemory(0x0200_0007) ?? 0) << 8
    }

    /// 0xAARRGGBB.
    private func colors(_ frame: EmulatorVideoFrame) -> [UInt32] {
        frame.bgra8888.withUnsafeBytes { Array($0.bindMemory(to: UInt32.self)) }
    }

    private func rgb555(_ color: UInt32) -> Int {
        let red = (color >> 19) & 0x1F, green = (color >> 11) & 0x1F, blue = (color >> 3) & 0x1F
        return Int(red + green * 32 + blue * 1_024)
    }

    /// 2 for red, 1 for green, 0 for blue.
    private func strongestChannel(_ color: UInt32) -> Int {
        let channels = [0, 8, 16].map { (color >> $0) & 0xFF }
        return channels.firstIndex(of: channels.max()!)!
    }
}
