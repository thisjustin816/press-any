import EmulationCore
import SameBoyAdapter
import XCTest
import UIKit
@testable import PressAny

final class PressAnyAppTests: XCTestCase {
    /// The tests run hosted in the app, so this reads the app's own Info.plist.
    func testDisplayNameComesFromTheBundle() {
        XCTAssertEqual(AppBrand.displayName, "Press Any")
    }

    /// `TestROMs/roms/knock.gbc` draws the answer it gets.
    @MainActor
    func testAGameThatKnocksIsToldTheAppAndItsVersion() throws {
        XCTAssertNotNil(AppBrand.version.range(of: #"^\d+\.\d+\.\d+$"#, options: .regularExpression), AppBrand.version)
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "knock", withExtension: "gbc"))
        let rom = try Data(contentsOf: url)
        func picture(_ factory: any EmulatorCoreFactory) throws -> Data {
            let core = try factory.makeCore()
            try core.loadImage(rom, system: .gameBoyColor)
            _ = try (core as? any BootSkippingCapability)?.skipBootAnimation()
            for _ in 0..<20 { _ = try core.runFrame(input: .init()) }
            return try core.runFrame(input: .init()).bgra8888
        }
        let shown = try picture(AppContainer(rootURL: root).coreRegistry.latestFactory(system: .gameBoyColor))
        let answer = KnockAnswer(name: "PRESS ANY", version: AppBrand.version)
        XCTAssertEqual(shown, try picture(SameBoyCoreFactory(knockAnswer: answer)))
        XCTAssertNotEqual(shown, try picture(SameBoyCoreFactory()))
    }

    func testThirdPartyLicensesShipWithTheApp() throws {
        for (file, holder) in [
            ("SameBoy-LICENSE", "Lior Halphon"),
            ("mGBA-LICENSE", "Mozilla Public License Version 2.0"),
            ("inih-LICENSE", "Ben Hoyt"),
            ("vgmid-LICENSE", "Lasse Öörni"),
            ("GRDB-LICENSE", "Gwendal Rou"),
            ("Corporatus-LICENSE", "Alex Rosario"),
        ] {
            let url = try XCTUnwrap(Bundle.main.url(forResource: file, withExtension: "txt"), file)
            XCTAssertTrue(try String(contentsOf: url, encoding: .utf8).contains(holder), file)
        }
    }

    func testWordmarkArtworkShipsInBothAppearances() throws {
        for appearance in [UIUserInterfaceStyle.light, .dark] {
            let traits = UITraitCollection(userInterfaceStyle: appearance)
            for name in ["Wordmark", "WordmarkRecess", "WordmarkPlaque"] {
                let image = try XCTUnwrap(UIImage(named: name, in: .main, compatibleWith: traits), name)
                XCTAssertGreaterThan(image.size.width, 0, name)
                XCTAssertGreaterThan(image.size.height, 0, name)
            }
            let artwork = AppBrand.Wordmark.artwork(size: 28, appearance: appearance)
            XCTAssertEqual(artwork.size.height, 28)
            XCTAssertGreaterThan(artwork.size.width, artwork.size.height)
        }
    }
}
