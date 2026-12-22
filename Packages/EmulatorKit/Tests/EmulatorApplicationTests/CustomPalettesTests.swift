import EmulatorApplication
import EmulatorDomain
import EmulatorKitTestSupport
import Foundation
import XCTest

final class CustomPalettesTests: XCTestCase {
    private func palette(_ name: String, _ shade: UInt32 = 0) throws -> CustomPalette {
        try XCTUnwrap(CustomPalette(name: name, colors: Array(repeating: [shade, 1, 2, 3], count: 3)))
    }

    func testSavingKeepsOrderReplacesByIDAndKeepsNamesApart() throws {
        let palettes = CustomPalettes(store: InMemorySettingsStore())
        XCTAssertEqual(palettes.all, [])
        var first = try palette("  Sepia ")
        try palettes.save(first)
        try palettes.save(palette("Sepia"))
        try palettes.save(palette(" "))
        try palettes.save(palette("Sepia"))
        XCTAssertEqual(palettes.all.map(\.name), ["Sepia", "Sepia 2", "Custom Palette", "Sepia 3"])
        first.name = "Sepia"
        first.setColor(0xabcdef, row: 0, shade: 0)
        try palettes.save(first)
        XCTAssertEqual(palettes.all.first, first)
        XCTAssertEqual(palettes.all.count, 4)
        for saved in palettes.all { try palettes.delete(id: saved.id) }
        XCTAssertNil(try palettes.store.valueJSON(key: SettingKey.customPalettes.rawValue, scope: .app))
    }

    func testUnreadablePalettesAreNotOverwritten() throws {
        let store = InMemorySettingsStore()
        try store.setValueJSON("[{\"later\":1}]", key: SettingKey.customPalettes.rawValue, scope: .app)
        XCTAssertEqual(CustomPalettes(store: store).all, [])
        XCTAssertThrowsError(try CustomPalettes(store: store).save(palette("New")))
        XCTAssertEqual(try store.valueJSON(key: SettingKey.customPalettes.rawValue, scope: .app), "[{\"later\":1}]")
    }

    func testAPaletteInheritsThroughEveryScopeAndADeletedOneFallsBackToTheScopeBelow() throws {
        let store = InMemorySettingsStore()
        let palettes = CustomPalettes(store: store), resolver = SettingsResolver(store: store)
        let gameID = UUID(), buildID = UUID(), key = SettingKey.dmgPalette.rawValue
        let scopes: [SettingsScope] = [.app, .system(.gameBoy), .game(gameID), .build(buildID)]
        let made = try scopes.indices.map { try palette("Palette \($0)", UInt32($0)) }
        for (scope, palette) in zip(scopes, made) {
            try palettes.save(palette)
            try store.set(ScreenPaletteChoice.custom(palette.id), key: key, scope: scope)
        }
        func resolved() throws -> ScreenPalette? {
            try resolver.decode(ScreenPaletteChoice.self, key: key, system: .gameBoy, gameID: gameID, buildID: buildID)?
                .resolved(in: palettes.all)
        }
        for index in scopes.indices.reversed() {
            XCTAssertEqual(try resolved(), .custom(made[index]))
            try palettes.delete(id: made[index].id)
            let editor = try resolver.edit(key: key, at: scopes[index], system: .gameBoy, gameID: gameID, buildID: buildID)
            XCTAssertNil(editor.overrideJSON, "the scope inherits again")
            XCTAssertEqual(editor.inherited?.source, index == 0 ? nil : scopes[index - 1])
        }
        XCTAssertNil(try resolved())
    }

    func testCombiningKeepsEveryPaletteAndTheExistingVersionOfOneInBoth() throws {
        func json(_ palettes: [CustomPalette]) throws -> String {
            try XCTUnwrap(String(data: JSONEncoder().encode(palettes), encoding: .utf8))
        }
        let both = try palette("Both"), mine = try palette("Mine"), theirs = try palette("Theirs")
        var changed = both
        changed.name = "Changed"
        let combined = try XCTUnwrap(CustomPalettes.combined(json([changed, theirs]), into: json([mine, both])))
        XCTAssertEqual(try JSONDecoder().decode([CustomPalette].self, from: Data(combined.utf8)), [mine, both, theirs])
        XCTAssertNil(CustomPalettes.combined("[1]", into: try json([mine])))
    }
}
