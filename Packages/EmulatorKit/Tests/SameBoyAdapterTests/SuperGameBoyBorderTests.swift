import EmulationCore
import EmulatorDomain
import Foundation
import XCTest
@testable import SameBoyAdapter

/// Both ROMs run one program, which sends a border of purple and gold tiles with a frame of
/// near-white around the picture.
final class SuperGameBoyBorderTests: XCTestCase {
    private func rom(_ name: String) throws -> Data {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../../../TestROMs/roms/\(name)").standardizedFileURL
        return try Data(contentsOf: url)
    }

    private func adapter(
        _ name: String, system: GameSystem, model: HardwareModel, border: Bool = true
    ) throws -> SameBoyAdapter {
        let adapter = SameBoyAdapter()
        adapter.setSuperGameBoyBorder(border)
        try adapter.setHardwareModel(model)
        do { try adapter.loadImage(rom(name), system: system) } catch SameBoyAdapterError.bootROMUnavailable {
            throw XCTSkip("boot ROMs haven't been generated")
        }
        _ = try adapter.setDisplaySettings(colorCorrection: .off, dmgPalette: .defaultValue, advanceColors: .gameBoyAdvance)
        return adapter
    }

    private func run(_ adapter: SameBoyAdapter, frames: Int) throws -> EmulatorVideoFrame {
        for _ in 1..<frames { _ = try adapter.runFrame(input: .init()) }
        return try adapter.runFrame(input: .init())
    }

    private func color(_ picture: EmulatorVideoFrame.BorderedPicture, _ x: Int, _ y: Int) -> [UInt8] {
        let offset = (y * picture.width + x) * 4
        return Array(picture.bgra8888[offset..<offset + 3].reversed())
    }

    private func rgb555(_ r: Int, _ g: Int, _ b: Int) -> [UInt8] {
        [r, g, b].map { UInt8($0 << 3 | $0 >> 2) }
    }

    private func assertShowsTheGamesBorder(
        _ frame: EmulatorVideoFrame, file: StaticString = #filePath, line: UInt = #line
    ) throws {
        XCTAssertEqual([frame.width, frame.height], [160, 144], "the picture itself doesn't change", file: file, line: line)
        let bordered = try XCTUnwrap(frame.bordered, file: file, line: line)
        XCTAssertEqual([bordered.width, bordered.height], [256, 224], file: file, line: line)
        XCTAssertEqual(color(bordered, 4, 4), rgb555(12, 4, 18), file: file, line: line)
        XCTAssertEqual(color(bordered, 5 * 8 + 4, 12 * 8), rgb555(28, 28, 30), file: file, line: line)
        XCTAssertEqual(color(bordered, 26 * 8 + 4, 12 * 8), rgb555(28, 28, 30), file: file, line: line)
        var middle = Data()
        for y in 0..<144 {
            let start = ((40 + y) * 256 + 48) * 4
            middle.append(bordered.bgra8888[start..<start + 160 * 4])
        }
        XCTAssertEqual(middle, frame.bgra8888, "the border goes around the same picture", file: file, line: line)
    }

    func testASuperGameBoyShowsTheBorderTheGameSends() throws {
        let shown = try adapter("sgb-packets.gb", system: .gameBoy, model: .superGameBoy2)
        let hidden = try adapter("sgb-packets.gb", system: .gameBoy, model: .superGameBoy2, border: false)
        let frame = try run(shown, frames: 600)
        try assertShowsTheGamesBorder(frame)
        let plain = try run(hidden, frames: 600)
        XCTAssertNil(plain.bordered)
        XCTAssertEqual(frame.bgra8888, plain.bgra8888, "the setting changes nothing in the picture")
    }

    func testTheBorderTurnsOnAndOffWhileTheGameIsPaused() throws {
        let adapter = try adapter("sgb-packets.gb", system: .gameBoy, model: .superGameBoy2, border: false)
        let plain = try run(adapter, frames: 600)
        adapter.setSuperGameBoyBorder(true)
        try assertShowsTheGamesBorder(adapter.pictureOfLoadedState())
        adapter.setSuperGameBoyBorder(false)
        let after = try adapter.pictureOfLoadedState()
        XCTAssertNil(after.bordered)
        XCTAssertEqual(after.bgra8888, plain.bgra8888)
    }

    /// A game made for a Game Boy Color sends its border only to a Super Game Boy, so the Game Boy
    /// Player gets it from a hidden one.
    func testAGameBoyPlayerShowsTheBorderCapturedOnASuperGameBoy() throws {
        let adapter = try adapter("header-sgb-cgb.gbc", system: .gameBoyColor, model: .automatic)
        XCTAssertEqual(adapter.runningModel, .gameBoyColor)
        XCTAssertNil(try run(adapter, frames: 60).bordered, "a Game Boy Color is no television")
        try adapter.setHardwareModel(.gameBoyPlayer)
        adapter.waitForBorderCapture()
        let frame = try run(adapter, frames: 200)
        try assertShowsTheGamesBorder(frame)

        // Soft is drawn from the uncorrected picture, and still shows inside the border.
        let soft = try XCTUnwrap(adapter.setDisplaySettings(
            colorCorrection: .soft, dmgPalette: .defaultValue, advanceColors: .gameBoyAdvance
        ))
        try assertShowsTheGamesBorder(soft)

        try adapter.reset()
        try assertShowsTheGamesBorder(run(adapter, frames: 200))
        let state = try adapter.serializeState()
        try adapter.deserializeState(state)
        try assertShowsTheGamesBorder(run(adapter, frames: 2))
    }

    func testAGameWithoutABorderPlaysWithoutOne() throws {
        let adapter = try adapter("rgbds-gbc.gbc", system: .gameBoyColor, model: .gameBoyPlayer)
        adapter.waitForBorderCapture()
        XCTAssertNil(try run(adapter, frames: 60).bordered)
        // The next game on the same core doesn't inherit one either.
        try adapter.loadImage(rom("header-sgb-cgb.gbc"), system: .gameBoyColor)
        adapter.waitForBorderCapture()
        XCTAssertNotNil(try run(adapter, frames: 200).bordered)
        try adapter.loadImage(rom("rgbds-gbc.gbc"), system: .gameBoyColor)
        adapter.waitForBorderCapture()
        XCTAssertNil(try run(adapter, frames: 60).bordered)
    }

    func testLinkedConsolesEachShowTheirOwnBorder() throws {
        let first = try adapter("rgbds-dmg.gb", system: .gameBoy, model: .gameBoyPocket)
        let second = try adapter("sgb-packets.gb", system: .gameBoy, model: .superGameBoy2)
        _ = try run(first, frames: 600)
        _ = try run(second, frames: 600)
        try first.connectLinkCable(to: second)
        var frames = try first.runLinkedFrame(input: .init(), otherInput: .init())
        for _ in 0..<5 { frames = try first.runLinkedFrame(input: .init(), otherInput: .init()) }
        XCTAssertNil(frames.first.bordered)
        try assertShowsTheGamesBorder(frames.second)
    }

    func testRecordingsKeepThePictureAlone() throws {
        let adapter = try adapter("sgb-packets.gb", system: .gameBoy, model: .superGameBoy2)
        let frame = try run(adapter, frames: 300)
        XCTAssertNotNil(frame.bordered)
        XCTAssertNil(RecordedFrame(video: frame, input: .init(), samples: []).video.bordered)
        XCTAssertEqual([frame.asShown.width, frame.asShown.height], [256, 224])
    }
}
