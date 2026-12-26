import EmulatorDomain
import Foundation
@testable import ToolchainDetection
import XCTest

final class GBASoundDriverDetectorTests: XCTestCase {
    func testMusicPlayer2000NeedsItsWordTwiceOnWordBoundaries() throws {
        XCTAssertEqual(components(["Smsh": [0x100, 0x140, 0x180]]), [DetectedToolchainComponent(
            kind: .musicDriver, name: "MusicPlayer2000", version: nil,
            evidence: [.init(signature: "Smsh", offset: 0x100), .init(signature: "Smsh", offset: 0x140)]
        )])
        XCTAssertEqual(components(["Smsh": [0x100]]), [], "four bytes can match by chance")
        XCTAssertEqual(components(["Smsh": [0x101, 0x142]]), [])
    }

    func testMaxmodIsNamedByItsSoundbank() {
        XCTAssertEqual(components(["*maxmod*": [0x3f8]]).map(\.name), ["Maxmod"], "also at the very end of a ROM")
        XCTAssertEqual(components(["*maxmod*": [0x3f8]]).first?.confidence, .medium)
        XCTAssertEqual(components(["*max": [0x3fc]]), [], "a cut-off name isn't read past the end")
        XCTAssertEqual(components(["*maximum": [0x100]]), [])
    }

    func testEverySignatureNamesItsDriverAndOnlyWhole() {
        typealias Signatures = GBASoundDriverSignatures
        let bytes = (Signatures.tools + Signatures.studios).map { driver in
            // Any byte where the signature allows one.
            (driver.name, driver.bytes.split(whereSeparator: \.isWhitespace).map { UInt8($0, radix: 16) ?? 0xa5 })
        }
        let texts = Signatures.texts.map { ($0.name, Array($0.text.utf8)) }
        for (name, signature) in bytes + texts {
            for offset in [0x101, 0x400 - signature.count] {
                let image = self.image(signature, at: offset)
                let found = GBASoundDriverDetector().detect(image: image).components
                XCTAssertEqual(found.map(\.name), [name])
                XCTAssertEqual(found.first?.evidence.map(\.offset), [offset], name)
            }
            var changed = signature
            changed[0] ^= 0x10
            XCTAssertEqual(GBASoundDriverDetector().detect(image: image(changed, at: 0x101)).components, [], name)
            XCTAssertEqual(GBASoundDriverDetector().detect(image: image(signature, at: 0x400 - signature.count).dropLast()).components, [], name)
        }
    }

    func testAStudiosDriverIsNamedOnlyWhenNothingElseIs() throws {
        let studios = GBASoundDriverSignatures.studios
        func signature(_ name: String) throws -> [UInt8] {
            try XCTUnwrap(studios.first { $0.name == name }).bytes.split(whereSeparator: \.isWhitespace)
                .map { UInt8($0, radix: 16) ?? 0 }
        }
        var image = try self.image(signature("Natsume"), at: 0x201)
        XCTAssertEqual(GBASoundDriverDetector().detect(image: image).components.map(\.name), ["Natsume"])
        var two = image
        try two.replaceSubrange(0x301..<0x301 + signature("Quintet").count, with: signature("Quintet"))
        XCTAssertEqual(GBASoundDriverDetector().detect(image: two).components, [], "either could be wrong")
        image.replaceSubrange(0x300..<0x308, with: Data("*maxmod*".utf8))
        XCTAssertEqual(GBASoundDriverDetector().detect(image: image).components.map(\.name), ["Maxmod"])
    }

    func testGAXKeepsItsVersion() {
        for (text, version) in [
            ("GAX Sound Engine 3.03A-NJ (Mar  5 2003)", "3.03A-NJ"), ("GAX Sound Engine v2.02 ", "2.02"),
            ("GAX Sound Engine by Shin'en", nil),
        ] {
            let found = GBASoundDriverDetector().detect(image: image(Array(text.utf8), at: 0x3c)).components
            XCTAssertEqual(found.map(\.name), ["GAX Sound Engine"])
            XCTAssertEqual(found.first?.version, version)
        }
    }

    func testOnlyGameBoyAdvanceGamesAreChecked() {
        let image = self.image(["Smsh": [0x100, 0x140]])
        XCTAssertEqual(ToolchainDetectorRegistry.standard.detect(image: image, system: .gameBoyAdvance).map(\.detector),
                       [GBAToolsDetector.identifier, GBASoundDriverDetector.identifier])
        for system in [GameSystem.gameBoy, .gameBoyColor] {
            XCTAssertEqual(ToolchainDetectorRegistry.standard.detect(image: image, system: system).map(\.detector),
                           [GBToolsIDDetector.identifier])
        }
        XCTAssertEqual(GBASoundDriverDetector().detect(image: Data()).components, [])
        XCTAssertEqual(GBASoundDriverDetector().detect(image: (Data([1]) + image)[1...]).components.count, 1, "a slice reads the same")
    }

    private func components(_ marks: [String: [Int]]) -> [DetectedToolchainComponent] {
        GBASoundDriverDetector().detect(image: image(marks)).components
    }

    private func image(_ bytes: some Collection<UInt8>, at offset: Int) -> Data {
        var image = Data(count: 0x400)
        image.replaceSubrange(offset..<offset + bytes.count, with: bytes)
        return image
    }

    private func image(_ marks: [String: [Int]]) -> Data {
        var image = Data(count: 0x400)
        for (text, offsets) in marks {
            for offset in offsets { image.replaceSubrange(offset..<offset + text.utf8.count, with: Data(text.utf8)) }
        }
        return image
    }
}
