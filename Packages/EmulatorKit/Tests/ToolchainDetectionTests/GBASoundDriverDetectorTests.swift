import EmulatorDomain
import Foundation
import ToolchainDetection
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

    func testOnlyGameBoyAdvanceGamesAreChecked() {
        let image = self.image(["Smsh": [0x100, 0x140]])
        XCTAssertEqual(ToolchainDetectorRegistry.standard.detect(image: image, system: .gameBoyAdvance).map(\.detector),
                       [GBASoundDriverDetector.identifier])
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

    private func image(_ marks: [String: [Int]]) -> Data {
        var image = Data(count: 0x400)
        for (text, offsets) in marks {
            for offset in offsets { image.replaceSubrange(offset..<offset + text.utf8.count, with: Data(text.utf8)) }
        }
        return image
    }
}
