import EmulationCore
import EmulatorDomain
import EmulatorKitTestSupport
import Foundation
@testable import SameBoyAdapter
import XCTest

/// Runs two copies of `TestROMs/src/ir-link`, which trade 16-byte blocks through the infrared port
/// and report at 0xDE00.
final class SameBoyInfraredTests: XCTestCase {
    override func setUpWithError() throws {
        try SameBoyAdapterTests.requireGeneratedBootROMs()
    }

    func testEitherConsoleTradesBlocksBothWays() throws {
        let (first, second) = try makeLinkedPair()
        for turn in 0..<40 {
            let isFirst = turn % 2 == 0
            try press(.init(up: true, a: isFirst), .init(left: true, a: !isFirst), on: first)
        }
        for console in [first, second] {
            XCTAssertEqual(report(console).good, 40)
            XCTAssertEqual(report(console).bad, 0)
        }
        XCTAssertEqual([report(first).pad, report(second).pad], [0b0010, 0b0100], "each has the other's D-pad")
        XCTAssertNotEqual(report(first).mix, report(second).mix, "the two sent different blocks")
    }

    func testAConsoleAloneGetsNoAnswer() throws {
        let core = try makeCore()
        for frame in 0..<60 { _ = try core.runFrame(input: .init(a: frame < 5)) }
        XCTAssertEqual(report(core).good, 0)
        XCTAssertEqual(report(core).bad, 1)
    }

    /// A Game Boy Advance has no infrared port, so the game never sees the other console.
    func testAGameBoyAdvanceNeitherSendsNorAnswers() throws {
        let (first, second) = try makeLinkedPair(second: .gameBoyAdvance)
        try press(.init(a: true), .init(), on: first)
        XCTAssertEqual([report(first).good, report(second).good], [0, 0])
    }

    func testUnpluggingInTheMiddleOfAFlashLeavesNoLightBehind() throws {
        // The long flash lasts about a third of a frame, so some frame of these ends inside it.
        var sawLight = false
        for frames in 1..<12 {
            let (first, second) = try makeLinkedPair()
            for _ in 0..<frames { _ = try first.runLinkedFrame(input: .init(a: true), otherInput: .init()) }
            sawLight = sawLight || (first.readMemory(0xff56) ?? 0) & 1 == 1
            first.disconnectLinkCable()
            let good = report(second).good
            for _ in 0..<30 { _ = try second.runFrame(input: .init()) }
            XCTAssertFalse(report(second).seesLight, "\(frames)")
            XCTAssertEqual(report(second).good, good)
            try second.connectLinkCable(to: first)
            for _ in 0..<30 { _ = try second.runLinkedFrame(input: .init(), otherInput: .init()) }
            let before = report(second).good
            try press(.init(a: true), .init(), on: second)
            XCTAssertEqual(report(second).good, before + 1, "they trade again")
        }
        XCTAssertTrue(sawLight)
    }

    func testAResetPutsTheLightOut() throws {
        for frames in 1..<12 {
            let (first, second) = try makeLinkedPair()
            for _ in 0..<frames { _ = try first.runLinkedFrame(input: .init(a: true), otherInput: .init()) }
            try first.reset()
            for _ in 0..<20 { _ = try first.runLinkedFrame(input: .init(), otherInput: .init()) }
            XCTAssertFalse(report(second).seesLight, "\(frames)")
        }
    }

    /// Redrawing a picture runs one console's next frame and then undoes it.
    func testRedrawingAPictureFlashesNothingAtTheOtherConsole() throws {
        let runs = try [false, true].map { redraws in
            let (first, second) = try makeLinkedPair()
            for frame in 0..<120 {
                _ = try first.runLinkedFrame(input: .init(a: frame % 30 < 5), otherInput: .init())
                guard redraws else { continue }
                for (console, correction) in [(first, ColorCorrection.off), (second, .accurate)] {
                    _ = try console.setDisplaySettings(
                        colorCorrection: frame % 2 == 0 ? correction : .balanced, dmgPalette: .defaultValue, advanceColors: .gameBoyAdvance
                    )
                }
            }
            return [report(first), report(second)]
        }
        XCTAssertEqual(runs[0], runs[1])
        XCTAssertEqual(runs[0].map(\.good), [4, 4])
    }

    private struct Report: Equatable {
        var good, bad: Int
        /// The other console's D-pad, right, left, up and down from the lowest bit.
        var pad: UInt8
        var seesLight: Bool
        var mix: Int
    }

    private func report(_ core: SameBoyAdapter) -> Report {
        let bytes = (UInt16(0)..<8).map { core.readMemory(0xde00 + $0) ?? 0xff }
        func word(_ index: Int) -> Int { Int(bytes[index]) | Int(bytes[index + 1]) << 8 }
        return Report(good: word(0), bad: word(2), pad: bytes[4], seesLight: bytes[5] == 1, mix: word(6))
    }

    private func press(_ input: EmulatorInputState, _ other: EmulatorInputState, on first: SameBoyAdapter) throws {
        for frame in 0..<30 {
            _ = try first.runLinkedFrame(input: frame < 5 ? input : .init(), otherInput: frame < 5 ? other : .init())
        }
    }

    private func makeCore(_ model: HardwareModel = .gameBoyColor) throws -> SameBoyAdapter {
        let core = SameBoyAdapter()
        try core.setHardwareModel(model)
        core.setButtonBounce(false)
        try core.loadImage(TestROMFixtures.rom("ir-link.gbc"), system: .gameBoyColor)
        try core.skipBootAnimation()
        for _ in 0..<30 { _ = try core.runFrame(input: .init()) }
        return core
    }

    private func makeLinkedPair(second model: HardwareModel = .gameBoyColor) throws -> (SameBoyAdapter, SameBoyAdapter) {
        let first = try makeCore(), second = try makeCore(model)
        try first.connectLinkCable(to: second)
        return (first, second)
    }
}
