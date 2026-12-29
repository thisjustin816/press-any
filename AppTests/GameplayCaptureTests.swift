import CoreGraphics
import EmulationCore
import EmulatorDomain
import Foundation
import ImageIO
import XCTest
@testable import PressAny

final class GameplayCaptureTests: XCTestCase {
    func testPrinterPNGPreservesTransparentBackgroundAndPaper() throws {
        let output = try PrinterOutput(height: 1, luminance: Data(count: 160), topMargin: 0, bottomMargin: 0, exposure: 64)
        let paper = PrinterSlipRenderer.render(output, background: .transparent)
        let png = try PNGFrameEncoder(preservesAlpha: true).encode(EmulatorVideoFrame(
            width: paper.width, height: paper.height, bgra8888: paper.bgra8888, emulatedNanoseconds: 0
        ))
        let source = try XCTUnwrap(CGImageSourceCreateWithData(png as CFData, nil))
        let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        XCTAssertEqual(image.width, paper.width)
        XCTAssertEqual(image.height, paper.height)
        var pixels = [UInt8](repeating: 0, count: paper.width * paper.height * 4)
        try pixels.withUnsafeMutableBytes { buffer in
            let context = try XCTUnwrap(CGContext(
                data: buffer.baseAddress, width: image.width, height: image.height,
                bitsPerComponent: 8, bytesPerRow: image.width * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
            ))
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        }
        XCTAssertEqual(pixels[3], 0)
        let center = ((image.height / 2) * image.width + image.width / 2) * 4 + 3
        XCTAssertEqual(pixels[center], 255)
    }

    func testPNGKeepsTheNativeFrameSizeAndOpaqueColors() throws {
        let frame = EmulatorVideoFrame(
            width: 2, height: 2,
            bgra8888: Data([0, 0, 255, 0, 0, 255, 0, 0, 0, 0, 255, 0, 0, 255, 0, 0]),
            emulatedNanoseconds: 1
        )
        let png = try PNGFrameEncoder().encode(frame)
        let source = try XCTUnwrap(CGImageSourceCreateWithData(png as CFData, nil))
        XCTAssertEqual(CGImageSourceGetCount(source), 1)
        let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        XCTAssertEqual(image.width, 2)
        XCTAssertEqual(image.height, 2)
        var pixels = [UInt8](repeating: 0, count: 16)
        try pixels.withUnsafeMutableBytes { buffer in
            let context = try XCTUnwrap(CGContext(
                data: buffer.baseAddress, width: 2, height: 2, bitsPerComponent: 8, bytesPerRow: 8,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
            ))
            context.draw(image, in: CGRect(x: 0, y: 0, width: 2, height: 2))
        }
        XCTAssertEqual(pixels, [255, 0, 0, 255, 0, 255, 0, 255, 255, 0, 0, 255, 0, 255, 0, 255])
    }

    func testASharedScreenshotIsLargerWithEachPixelASharpSquare() throws {
        let png = try PNGFrameEncoder().encode(EmulatorVideoFrame(
            width: 2, height: 1, bgra8888: Data([0, 0, 255, 0, 255, 0, 0, 0]), emulatedNanoseconds: 1
        ))
        let source = try XCTUnwrap(CGImageSourceCreateWithData(SharedScreenshot.enlarge(png) as CFData, nil))
        let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        XCTAssertEqual(image.width, 12)
        XCTAssertEqual(image.height, 6)
        var pixels = [UInt8](repeating: 0, count: 12 * 6 * 4)
        try pixels.withUnsafeMutableBytes { buffer in
            let context = try XCTUnwrap(CGContext(
                data: buffer.baseAddress, width: 12, height: 6, bitsPerComponent: 8, bytesPerRow: 48,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
            ))
            context.draw(image, in: CGRect(x: 0, y: 0, width: 12, height: 6))
        }
        let row = Array(repeating: [UInt8(255), 0, 0, 255], count: 6) + Array(repeating: [UInt8(0), 0, 255, 255], count: 6)
        XCTAssertEqual(pixels, Array(repeating: row.flatMap { $0 }, count: 6).flatMap { $0 })
        XCTAssertThrowsError(try SharedScreenshot.enlarge(Data([1, 2, 3])))
    }

    func testIncompleteAndEmptyFramesCannotBeExported() {
        for frame in [
            EmulatorVideoFrame(width: 160, height: 144, bgra8888: Data([1, 2, 3]), emulatedNanoseconds: 1),
            EmulatorVideoFrame(width: 0, height: 0, bgra8888: Data(), emulatedNanoseconds: 1),
        ] {
            XCTAssertThrowsError(try PNGFrameEncoder().encode(frame))
        }
    }

    func testSharingKeepsSeparateFilesAndRemovesOnlyItsOwnTemporaryDirectory() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let first = try ExportedFile(png: Data([1]), filename: "Tetris Screenshot.png", temporaryDirectory: root)
        var second: ExportedFile? = try ExportedFile(png: Data([2]), filename: "Tetris Screenshot.png", temporaryDirectory: root)
        let secondURL = try XCTUnwrap(second).url
        XCTAssertEqual(first.url.pathExtension, "png")
        XCTAssertNotEqual(first.url, secondURL)
        XCTAssertEqual(try Data(contentsOf: first.url), Data([1]))
        XCTAssertEqual(try Data(contentsOf: secondURL), Data([2]))
        first.discard()
        XCTAssertFalse(FileManager.default.fileExists(atPath: first.url.deletingLastPathComponent().path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: secondURL.path))
        second = nil
        XCTAssertFalse(FileManager.default.fileExists(atPath: secondURL.deletingLastPathComponent().path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: root.path))
    }

    func testAKeptFileIsSharedUnderItsGameNameAndOutlivesTheShare() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let kept = root.appendingPathComponent("Recording.mp4")
        try Data([7, 8, 9]).write(to: kept)
        let shared = try ExportedFile(sharing: kept, as: "Tetris Recording.mp4", temporaryDirectory: root)
        XCTAssertEqual(shared.url.lastPathComponent, "Tetris Recording.mp4")
        XCTAssertEqual(try Data(contentsOf: shared.url), Data([7, 8, 9]))
        shared.discard()
        XCTAssertFalse(FileManager.default.fileExists(atPath: shared.url.path))
        XCTAssertEqual(try Data(contentsOf: kept), Data([7, 8, 9]))
    }

    @MainActor
    func testCaptureUsesOnlyTheChosenGamesExistingArtworkStorage() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let container = try AppContainer(rootURL: root)
        let now = Date()
        let game = Game(id: UUID(), primaryTitle: "Capture", systemFamily: "gameboy", createdAt: now, modifiedAt: now)
        let other = Game(id: UUID(), primaryTitle: "Other", systemFamily: "gameboy", createdAt: now, modifiedAt: now)
        try container.repositories.games.insertGame(game)
        try container.repositories.games.insertGame(other)
        let target = GameplayArtworkTarget(gameID: game.id, games: container.repositories.games, artwork: container.gameArtwork)
        XCTAssertFalse(try target.hasArtwork())
        let frame = EmulatorVideoFrame(width: 160, height: 144, bgra8888: Data(count: 160 * 144 * 4), emulatedNanoseconds: 1)
        try target.set(PNGFrameEncoder().encode(frame))
        XCTAssertTrue(try target.hasArtwork())
        let saved = try XCTUnwrap(container.repositories.games.fetchGame(id: game.id))
        let url = try XCTUnwrap(container.artworkURL(for: saved))
        let source = try XCTUnwrap(CGImageSourceCreateWithURL(url as CFURL, nil))
        let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        XCTAssertEqual(image.width, 160)
        XCTAssertEqual(image.height, 144)
        XCTAssertNil(try container.repositories.games.fetchGame(id: other.id)?.artworkAssetID)
        XCTAssertThrowsError(try target.set(Data([1, 2])))
        XCTAssertEqual(try container.repositories.games.fetchGame(id: game.id)?.artworkAssetID, saved.artworkAssetID)
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
    }
}
