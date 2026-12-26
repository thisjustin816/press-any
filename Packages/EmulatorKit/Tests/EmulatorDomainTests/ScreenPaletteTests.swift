import EmulatorDomain
import Foundation
import XCTest

final class ScreenPaletteTests: XCTestCase {
    private let shades: [[UInt32]] = [[1, 2, 3, 4], [5, 6, 7, 8], [9, 10, 11, 0xffffff]]

    func testStoredChoicesReadTheValuesEarlierVersionsStoredAndStayStable() throws {
        let id = UUID()
        let stored: [(ScreenPaletteChoice, String)] = [
            (.builtIn(.dmgGreen), "\"dmgGreen\""), (.builtIn(.cgbOlive), "\"cgbOlive\""),
            (.boot(try XCTUnwrap(BootPalette(number: 10))), "\"boot:10\""), (.custom(id), "\"custom:\(id.uuidString)\""),
        ]
        for (choice, json) in stored {
            XCTAssertEqual(String(data: try JSONEncoder().encode(choice), encoding: .utf8), json)
            XCTAssertEqual(try JSONDecoder().decode(ScreenPaletteChoice.self, from: Data(json.utf8)), choice)
        }
        for palette in DMGPalette.allCases {
            XCTAssertEqual(ScreenPaletteChoice(rawValue: palette.rawValue), .builtIn(palette))
        }
        for unknown in ["unknown", "boot:51", "boot:-1", "boot:", "custom:1", ""] {
            XCTAssertNil(ScreenPaletteChoice(rawValue: unknown), unknown)
        }
    }

    func testEveryNumberHasColorsAndSharesTheBuiltInPalettesChoice() {
        XCTAssertEqual(BootPalette.all.map(\.number), Array(0...50))
        for palette in BootPalette.all {
            XCTAssertEqual(palette.colors.map(\.count), [4, 4, 4])
            XCTAssertEqual(ScreenPalette.boot(palette).colors, ScreenPaletteChoice(palette).resolved(in: [])?.colors, "\(palette.number)")
            XCTAssertEqual(ScreenPaletteChoice.boot(palette).selectionValue, ScreenPaletteChoice(palette))
        }
        let shared = BootPalette.all.filter { ScreenPaletteChoice($0) != .boot($0) }
        XCTAssertEqual(shared.count, 18, "the twelve button palettes and six games")
        XCTAssertEqual(ScreenPaletteChoice.builtIn(.grey).selectionValue, .builtIn(.cgbLeftB))
    }

    func testNumbersNameTheirGamesAndButtons() throws {
        let moleMania = try XCTUnwrap(BootPalette(number: 17))
        XCTAssertEqual(moleMania.games, ["Mole Mania"])
        XCTAssertNil(moleMania.buttons)
        XCTAssertEqual(ScreenPaletteChoice(moleMania), .builtIn(.cgbOlive))
        XCTAssertEqual(BootPalette(number: 5)?.buttons, "Up")
        XCTAssertEqual(BootPalette(number: 7)?.buttons, "Left + B")
        XCTAssertEqual(BootPalette(number: 39)?.games, ["Donkey Kong Land", "Donkey Kong Land 2", "Donkey Kong Land III"])
        XCTAssertEqual(BootPalette.all.compactMap(\.buttons).count, 12)
        let titles = BootPalette.games.map(\.title)
        XCTAssertEqual(Set(titles).count, titles.count)
        XCTAssertEqual(titles, titles.sorted { $0.localizedStandardCompare($1) == .orderedAscending })
    }

    func testCustomPalettesNeedThreeRowsOfFourColors() throws {
        var palette = try XCTUnwrap(CustomPalette(name: "Mine", colors: shades))
        XCTAssertEqual(try JSONDecoder().decode(CustomPalette.self, from: JSONEncoder().encode(palette)), palette)
        palette.setColor(0xff123456, row: 1, shade: 2)
        XCTAssertEqual(palette.colors[1], [5, 6, 0x123456, 8])
        XCTAssertNil(CustomPalette(name: "Mine", colors: Array(shades.dropLast())))
        XCTAssertNil(CustomPalette(name: "Mine", colors: [[1, 2, 3], [1, 2, 3, 4], [1, 2, 3, 4]]))
        XCTAssertNil(CustomPalette(name: "Mine", colors: Array(repeating: [0, 0, 0, 0x1000000], count: 3)))
        let short = "{\"id\":\"\(UUID().uuidString)\",\"name\":\"Mine\",\"colors\":[[1,2,3,4]]}"
        XCTAssertThrowsError(try JSONDecoder().decode(CustomPalette.self, from: Data(short.utf8)))
    }

    func testACustomPaletteResolvesOnlyWhileItExists() throws {
        let palette = try XCTUnwrap(CustomPalette(name: "Mine", colors: shades))
        let choice = ScreenPaletteChoice.custom(palette.id)
        XCTAssertEqual(choice.resolved(in: [palette]), .custom(palette))
        XCTAssertEqual(choice.resolved(in: [palette])?.colors, shades)
        XCTAssertEqual(choice.resolved(in: [palette])?.lcdOffColor, 1, "the lightest background color")
        XCTAssertNil(choice.resolved(in: []))
    }
}
