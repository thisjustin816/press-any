import EmulationCore
import EmulatorDomain
import EmulatorKitTestSupport
import Foundation
@testable import MGBAAdapter
import XCTest

/// Runs `TestROMs/src/gba-sensors`, which keeps its sensor readings at the start of work RAM and
/// runs its motor while A is held, or for half of each frame while B is.
final class GameBoyAdvanceMotionTests: XCTestCase {
    func testOnlyCartridgesWithASensorHaveIt() throws {
        let tilt = try makeCore("gba-tilt.gba"), turn = try makeCore("gba-turn.gba"), neither = try makeCore("gba-buttons.gba")
        XCTAssertEqual([tilt, turn, neither].map(\.hasTiltSensor), [true, false, false])
        XCTAssertEqual([tilt, turn, neither].map(\.hasTurnSensor), [false, true, false])
        XCTAssertFalse(MGBAAdapter().hasTiltSensor)
    }

    func testTiltReachesTheGameInTheCartridgesOwnUnits() throws {
        let core = try makeCore("gba-tilt.gba")
        try run(core, frames: 3)
        XCTAssertEqual(reading(core, 0), 0x3A0)
        XCTAssertEqual(reading(core, 1), 0x3A0)
        // Left edge down, then top edge down, each by a quarter turn's gravity.
        core.setTilt(x: 1, y: 0)
        try run(core, frames: 3)
        XCTAssertEqual(reading(core, 0), 0x3A0 + 224)
        XCTAssertEqual(reading(core, 1), 0x3A0)
        core.setTilt(x: 0, y: 1)
        try run(core, frames: 3)
        XCTAssertEqual(reading(core, 0), 0x3A0)
        XCTAssertEqual(reading(core, 1), 0x3A0 + 224)
        core.setTilt(x: -2, y: -2)
        try run(core, frames: 3)
        XCTAssertEqual(reading(core, 0), 0x3A0 - 448)
        XCTAssertEqual(reading(core, 1), 0x3A0 - 448)
    }

    func testTurningClockwiseRaisesTheReading() throws {
        let core = try makeCore("gba-turn.gba")
        try run(core, frames: 3)
        XCTAssertEqual(reading(core, 2), 0x700)
        core.setTurnRate(2)
        try run(core, frames: 3)
        XCTAssertEqual(reading(core, 2), 0x700 + 104)
        core.setTurnRate(-2)
        try run(core, frames: 3)
        XCTAssertEqual(reading(core, 2), 0x700 - 104)
        // Past what the reading holds.
        for rate in [1_000, -1_000, .infinity, .nan] {
            core.setTurnRate(rate)
            try run(core, frames: 3)
            XCTAssertTrue((0x300...0xAFF).contains(reading(core, 2)), "\(rate)")
        }
    }

    func testTheMotorsShareOfEachFrameIsItsStrength() throws {
        let core = try makeCore("gba-turn.gba")
        XCTAssertEqual(core.consumeRumbleAmplitude(), 0)
        try run(core, frames: 3, input: .init(a: true))
        XCTAssertEqual(core.consumeRumbleAmplitude(), 1, accuracy: 0.05)
        XCTAssertEqual(core.consumeRumbleAmplitude(), 0, "each frame's strength is read once")
        try run(core, frames: 3, input: .init(b: true))
        XCTAssertEqual(core.consumeRumbleAmplitude(), 0.5, accuracy: 0.05)
        try run(core, frames: 3)
        XCTAssertEqual(core.consumeRumbleAmplitude(), 0)
    }

    func testAStateBringsTheMotorBackAndRestartingStopsIt() throws {
        let core = try makeCore("gba-turn.gba")
        try run(core, frames: 3, input: .init(a: true))
        let running = try core.serializeState()
        try run(core, frames: 3)
        let still = try core.serializeState()

        try core.deserializeState(running)
        XCTAssertEqual(core.consumeRumbleAmplitude(), 0, "nothing until a frame runs")
        try run(core, frames: 1, input: .init(a: true))
        XCTAssertEqual(core.consumeRumbleAmplitude(), 1, accuracy: 0.05)
        try core.deserializeState(still)
        try run(core, frames: 1)
        XCTAssertEqual(core.consumeRumbleAmplitude(), 0)

        try run(core, frames: 3, input: .init(a: true))
        try core.reset()
        XCTAssertEqual(core.consumeRumbleAmplitude(), 0)
        try run(core, frames: 1)
        XCTAssertEqual(core.consumeRumbleAmplitude(), 0)
    }

    private func makeCore(_ rom: String) throws -> MGBAAdapter {
        let core = MGBAAdapter()
        try core.loadImage(TestROMFixtures.rom(rom), system: .gameBoyAdvance)
        try run(core, frames: 10)
        _ = core.consumeRumbleAmplitude()
        return core
    }

    private func run(_ core: MGBAAdapter, frames: Int, input: EmulatorInputState = .init()) throws {
        for _ in 0..<frames { _ = try core.runFrame(input: input) }
    }

    /// Tilt x, tilt y or the turn, as the game last read it.
    private func reading(_ core: MGBAAdapter, _ index: UInt32) -> Int {
        let low = core.readMemory(0x0200_0000 + index * 2) ?? 0, high = core.readMemory(0x0200_0001 + index * 2) ?? 0
        return Int(low) | Int(high) << 8
    }
}
