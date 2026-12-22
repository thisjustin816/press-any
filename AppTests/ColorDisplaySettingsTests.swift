import EmulatorApplication
import EmulatorDomain
import Importing
import UIKit
import XCTest
@testable import PressAny

@MainActor
final class ColorDisplaySettingsTests: XCTestCase {
    func testLaunchAndOpenGameResolveInheritedColorsAndDefaults() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let container = try AppContainer(rootURL: root)
        let file = root.appendingPathComponent("Colors.gb")
        try Data(repeating: 0, count: 0x8000).write(to: file)
        let analysis = try container.importAnalyzer.analyzeROM(at: file, targetGameID: nil)
        let result = try container.importCommitter.commit(ROMImportPlan(
            analysis: analysis, disposition: .createGame(title: "Colors"),
            buildDisplayName: "Original", markAsBase: true
        ))
        let context = LaunchContext(gameID: result.build.gameID, buildID: result.build.id, saveProfileID: UUID())
        let target = try XCTUnwrap(container.gameplaySettingsTarget(for: context))
        XCTAssertEqual(container.colorCorrection(for: context), .balanced)
        XCTAssertEqual(container.dmgPalette(for: context), .builtIn(.pocket), "Automatic plays a plain Game Boy game on a Pocket")
        XCTAssertEqual(container.colorCorrection(system: .gameBoyColor), .soft, "Nostalgic on a Game Boy Color")
        XCTAssertEqual(container.colorCorrection(system: .gameBoyAdvance), .accurate, "Nostalgic for Game Boy Advance games")
        XCTAssertEqual(container.dmgPalette(system: .gameBoy), .builtIn(.pocket), "Automatic plays a plain Game Boy game on a Pocket")
        let store = container.repositories.settings
        let correctionKey = SettingKey.colorCorrection.rawValue
        let paletteKey = SettingKey.dmgPalette.rawValue
        let scopes: [SettingsScope] = [.app, .system(.gameBoy), .game(context.gameID), .build(context.buildID)]
        let corrections: [ColorCorrection] = [.off, .accurate, .boostContrast, .lowContrast]
        let palettes: [DMGPalette] = [.cgbUpA, .cgbDownB, .cgbLeftA, .cgbRightB]
        for index in scopes.indices {
            try store.set(corrections[index], key: correctionKey, scope: scopes[index])
            try store.set(palettes[index], key: paletteKey, scope: scopes[index])
            XCTAssertEqual(container.colorCorrection(for: context), corrections[index])
            XCTAssertEqual(container.dmgPalette(for: context), .builtIn(palettes[index]))
            let display = container.gameplayDisplay(for: target)
            XCTAssertEqual(display.colorCorrection, corrections[index])
            XCTAssertEqual(display.dmgPalette, .builtIn(palettes[index]))
        }
        XCTAssertEqual(container.colorCorrection(system: .gameBoy), .accurate)
        XCTAssertEqual(container.dmgPalette(system: .gameBoy), .builtIn(.cgbDownB))
        XCTAssertEqual(container.colorCorrection(system: .gameBoyColor), .off)
        XCTAssertEqual(container.colorCorrection(system: .gameBoyAdvance), .off)
        XCTAssertEqual(container.dmgPalette(system: .gameBoyColor), .builtIn(.cgbUpA))
        let reopened = try AppContainer(rootURL: root)
        XCTAssertEqual(reopened.colorCorrection(for: context), .lowContrast)
        XCTAssertEqual(reopened.dmgPalette(for: context), .builtIn(.cgbRightB))
        for scope in scopes.reversed() {
            try store.removeValue(key: correctionKey, scope: scope)
            try store.removeValue(key: paletteKey, scope: scope)
        }
        XCTAssertEqual(container.colorCorrection(for: context), .balanced)
        XCTAssertEqual(container.dmgPalette(for: context), .builtIn(.pocket), "Automatic plays a plain Game Boy game on a Pocket")
        try store.setValueJSON("\"unknown\"", key: correctionKey, scope: .build(context.buildID))
        try store.setValueJSON("\"unknown\"", key: paletteKey, scope: .build(context.buildID))
        XCTAssertEqual(container.colorCorrection(for: context), .balanced)
        XCTAssertEqual(container.dmgPalette(for: context), .builtIn(.pocket), "Automatic plays a plain Game Boy game on a Pocket")
    }

    func testAnUnsetPaletteFollowsTheModelAndAChosenOneWins() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let container = try AppContainer(rootURL: root, plus: .fixed(ownsPlus: true))
        let file = root.appendingPathComponent("Pocket.gb")
        try Data(repeating: 0, count: 0x8000).write(to: file)
        let analysis = try container.importAnalyzer.analyzeROM(at: file, targetGameID: nil)
        let result = try container.importCommitter.commit(ROMImportPlan(
            analysis: analysis, disposition: .createGame(title: "Pocket"),
            buildDisplayName: "Original", markAsBase: true
        ))
        let context = LaunchContext(gameID: result.build.gameID, buildID: result.build.id, saveProfileID: UUID())
        let store = container.repositories.settings
        XCTAssertEqual(container.dmgPalette(for: context), .builtIn(.pocket), "Automatic plays a plain Game Boy game on a Pocket")

        try store.set(HardwareModel.gameBoyPocket, key: SettingKey.hardwareModel.rawValue, scope: .system(.gameBoy))
        XCTAssertEqual(container.dmgPalette(for: context), .builtIn(.pocket), "a Pocket shows its own screen")
        XCTAssertEqual(container.dmgPalette(system: .gameBoy), .builtIn(.pocket))
        XCTAssertEqual(container.gameplayHardware(for: context), .gameBoyPocket, "so Monochrome LCD draws the Pocket's screen")

        try store.set(DMGPalette.light, key: SettingKey.dmgPalette.rawValue, scope: .system(.gameBoy))
        XCTAssertEqual(container.dmgPalette(for: context), .builtIn(.light), "a chosen palette wins on every model")

        try store.removeValue(key: SettingKey.dmgPalette.rawValue, scope: .system(.gameBoy))
        try store.set(HardwareModel.gameBoy, key: SettingKey.hardwareModel.rawValue, scope: .build(context.buildID))
        XCTAssertEqual(container.dmgPalette(for: context), .builtIn(.dmgGreen))
    }

    func testScreenColorsPickerOffersBootPalettesOnlyForOriginalGamesWithoutPlus() throws {
        let store = InMemorySettingsStore()
        for system in [GameSystem.gameBoy, .gameBoyColor] {
            let view = ScopedSettingsView(
                title: "Settings", scope: .system(system), system: system,
                gameID: nil, buildID: nil, store: store, plus: .fixed(ownsPlus: false)
            )
            switch view.screenColorChoices {
            case .dmg(let choices):
                XCTAssertEqual(system, .gameBoy)
                XCTAssertEqual(Array(choices.prefix(3)), [.dmgGreen, .pocket, .light])
                XCTAssertEqual(choices.filter(DMGPaletteGroup.game.contains), [
                    .cgbOlive, .cgbZelda, .cgbMarioLand, .cgbMarioLand2, .cgbDonkeyKongLand, .cgbCamera,
                ])
                XCTAssertEqual(choices.dropFirst(3).map(\.displayName), [
                    "Brown (Up)", "Red (Up + A)", "Dark Brown (Up + B)",
                    "Pastel (Down)", "Orange (Down + A)", "Yellow (Down + B)",
                    "Blue (Left)", "Dark Blue (Left + A)", "Black & White (Left + B)",
                    "Green (Right)", "Dark Green (Right + A)", "Inverted (Right + B)",
                    "Olive & Orange (Mole Mania)",
                    "Red & Green (Link's Awakening)", "Tan & Red (Super Mario Land)",
                    "Pastel & Orange (Super Mario Land 2)", "Blue & Orange (Donkey Kong Land)",
                    "Amber (Game Boy Camera)",
                ])
            case .correction(let choices):
                XCTAssertEqual(system, .gameBoyColor)
                XCTAssertEqual(choices, [.balanced, .accurate, .soft, .boostContrast, .reduceContrast, .lowContrast, .off])
                XCTAssertEqual(choices.map(\.displayName), [
                    "Balanced", "Modern Accurate", "Soft", "Boost Contrast", "Reduce Contrast", "Low Contrast", "Original",
                ])
                XCTAssertEqual(choices.compactMap(\.summary), ["Modern Accurate made softer, like a bright modern backlit screen"])
            case .superGameBoy:
                XCTFail("Automatic never runs on a Super Game Boy")
            }
        }
    }

    func testScreenColorsAndAdvanceColorsFollowTheModelGamesRunOn() throws {
        let store = InMemorySettingsStore()
        let palettes = ScreenColorChoices.dmg(DMGPalette.selectableCases)
        let corrections = ScreenColorChoices.correction(ColorCorrection.allCases)
        let expected: [(HardwareModel, ScreenColorChoices)] = [
            (.automatic, palettes), (.gameBoy, palettes), (.gameBoyPocket, palettes),
            (.superGameBoy, .superGameBoy), (.superGameBoy2, .superGameBoy),
            (.gameBoyColor, corrections), (.gameBoyAdvance, corrections), (.gameBoyPlayer, corrections),
        ]
        func view(_ system: GameSystem, ownsPlus: Bool) -> ScopedSettingsView {
            ScopedSettingsView(
                title: "Settings", scope: .system(system), system: system,
                gameID: nil, buildID: nil, store: store, plus: .fixed(ownsPlus: ownsPlus)
            )
        }
        for (model, choices) in expected {
            try store.set(model, key: SettingKey.hardwareModel.rawValue, scope: .app)
            XCTAssertEqual(view(.gameBoy, ownsPlus: true).screenColorChoices, choices, "\(model)")
            XCTAssertEqual(view(.gameBoy, ownsPlus: true).resolvedHardware.contains(where: \.isGameBoyAdvance), model.isGameBoyAdvance, "\(model)")
            XCTAssertEqual(view(.gameBoy, ownsPlus: false).screenColorChoices, palettes, "\(model) plays on Automatic without Plus")
            XCTAssertEqual(view(.gameBoyColor, ownsPlus: false).screenColorChoices, corrections, "\(model) plays on Automatic without Plus")
        }
        try store.set(HardwareModel.automatic, key: SettingKey.hardwareModel.rawValue, scope: .app)
        XCTAssertEqual(view(.gameBoyColor, ownsPlus: true).resolvedHardware, [.gameBoyColor, .gameBoyAdvance], "for the games with Game Boy Advance features")
        XCTAssertEqual(view(.gameBoy, ownsPlus: true).resolvedHardware, [.gameBoyPocket, .superGameBoy2, .gameBoyColor], "each game gets its own")
    }

    /// Where the games at a scope play on several models, the palettes show when any of them shows
    /// one, and Color Correction otherwise when any corrects colors.
    func testScreenColorsWhereGamesPlayOnSeveralModels() {
        XCTAssertEqual(ScreenColorChoices(hardware: [.superGameBoy2, .gameBoyPocket]), .dmg(DMGPalette.selectableCases))
        XCTAssertEqual(ScreenColorChoices(hardware: [.superGameBoy2, .gameBoyColor]), .correction(ColorCorrection.allCases))
        XCTAssertEqual(ScreenColorChoices(hardware: [.superGameBoy2, .superGameBoy]), .superGameBoy)
    }

    /// Automatic is free: without Plus a Super Game Boy game plays on a Super Game Boy 2, a Nintendo
    /// game on a Game Boy Color and anything else on a Game Boy Pocket, each with that model's
    /// preset values.
    func testAutomaticPicksTheHardwareForEachGameWithoutPlus() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let container = try AppContainer(rootURL: root, plus: .fixed(ownsPlus: false))
        func importGame(_ title: String, sgb: UInt8 = 0, old: UInt8 = 0) throws -> LaunchContext {
            var image = Data(repeating: 0, count: 0x8000)
            image[0x146] = sgb
            image[0x14B] = old
            image[0x134] = UInt8(ascii: "A") &+ UInt8(title.count)
            let file = root.appendingPathComponent("\(title).gb")
            try image.write(to: file)
            let analysis = try container.importAnalyzer.analyzeROM(at: file, targetGameID: nil)
            let result = try container.importCommitter.commit(ROMImportPlan(
                analysis: analysis, disposition: .createGame(title: title),
                buildDisplayName: "Original", markAsBase: true
            ))
            return LaunchContext(gameID: result.build.gameID, buildID: result.build.id, saveProfileID: UUID())
        }
        let expected: [(LaunchContext, HardwareModel)] = [
            (try importGame("SGB", sgb: 0x03, old: 0x33), .superGameBoy2),
            (try importGame("Nintendo", old: 0x01), .gameBoyColor),
            (try importGame("Other", old: 0x33), .gameBoyPocket),
        ]
        try container.repositories.settings.set(HardwareModel.gameBoy, key: SettingKey.hardwareModel.rawValue, scope: .app)
        for (context, model) in expected {
            XCTAssertEqual(container.gameplayHardware(system: .gameBoy, gameID: context.gameID, buildID: context.buildID), model)
            XCTAssertEqual(
                container.gameplayValues(for: context).displayFilter,
                GameplayPresetValues.standard(for: model).displayFilter, "\(model)"
            )
        }
        XCTAssertTrue(PlusGate(isUnlocked: false).isLocked(HardwareModel.gameBoy.needsPlus), "choosing a model still needs Plus")
    }

    func testModelPickerGroupsModelsByConsoleAndNotesGamesMarkedGameBoyColorOnly() throws {
        let view = ScopedSettingsView(
            title: "Settings", scope: .app, system: .gameBoyColor,
            gameID: nil, buildID: nil, store: InMemorySettingsStore(), plus: .fixed(ownsPlus: true)
        )
        XCTAssertEqual(view.modelSections.map(\.title), [nil, "Game Boy", "Game Boy Color", "Game Boy Advance"])
        XCTAssertEqual(view.modelSections.map(\.values), [
            [.automatic], [.gameBoy, .gameBoyPocket, .superGameBoy, .superGameBoy2], [.gameBoyColor], [.gameBoyAdvance, .gameBoyPlayer],
        ])
        XCTAssertEqual(view.modelSections.compactMap(\.footer), [])
        var colorOnly = view
        colorOnly.marksGameBoyColorOnly = true
        XCTAssertEqual(colorOnly.modelSections.map(\.footer), [
            nil, "This game is made for a Game Boy Color. On these models it may play in black and white, or only show a message that it needs one.", nil, nil,
        ])
    }

    func testOnlyGamesWhoseEveryBuildIsMarkedGameBoyColorOnlyAreNoted() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let container = try AppContainer(rootURL: root)
        func importBuild(_ name: String, cgbFlag: UInt8, into gameID: UUID?) throws -> Build {
            let file = root.appendingPathComponent("\(name).gbc")
            try TestROM.make(title: name, cgbFlag: cgbFlag).write(to: file)
            let analysis = try container.importAnalyzer.analyzeROM(at: file, targetGameID: gameID)
            return try container.importCommitter.commit(ROMImportPlan(
                analysis: analysis,
                disposition: gameID.map { .addBuild(gameID: $0) } ?? .createGame(title: name),
                buildDisplayName: name, markAsBase: gameID == nil
            )).build
        }
        let colorOnly = try importBuild("COLORONLY", cgbFlag: 0xC0, into: nil)
        XCTAssertTrue(container.marksGameBoyColorOnly(gameID: colorOnly.gameID, buildID: colorOnly.id))
        XCTAssertTrue(container.marksGameBoyColorOnly(gameID: colorOnly.gameID, buildID: nil))
        let dual = try importBuild("DUAL", cgbFlag: 0x80, into: colorOnly.gameID)
        XCTAssertFalse(container.marksGameBoyColorOnly(gameID: colorOnly.gameID, buildID: dual.id))
        XCTAssertFalse(container.marksGameBoyColorOnly(gameID: colorOnly.gameID, buildID: nil), "one Build is marked for a Game Boy too")
        XCTAssertTrue(container.marksGameBoyColorOnly(gameID: colorOnly.gameID, buildID: colorOnly.id))
        XCTAssertFalse(container.marksGameBoyColorOnly(gameID: nil, buildID: nil))
        XCTAssertFalse(container.marksGameBoyColorOnly(gameID: UUID(), buildID: nil))
    }

    func testPaletteThumbnailsShowAllBackgroundAndSpriteColorsWithoutTinting() throws {
        for palette in DMGPalette.selectableCases {
            let image = DMGPalettePreview.thumbnail(for: palette.previewColors)
            XCTAssertEqual(image.renderingMode, .alwaysOriginal)
            XCTAssertEqual(image.size, CGSize(width: 32, height: 24))
            let cgImage = try XCTUnwrap(image.cgImage)
            var pixels = [UInt8](repeating: 0, count: 32 * 24 * 4)
            try pixels.withUnsafeMutableBytes { buffer in
                let context = try XCTUnwrap(CGContext(
                    data: buffer.baseAddress, width: 32, height: 24, bitsPerComponent: 8, bytesPerRow: 32 * 4,
                    space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
                ))
                context.draw(cgImage, in: CGRect(x: 0, y: 0, width: 32, height: 24))
            }
            for (row, colors) in palette.previewColors.enumerated() {
                for (column, expected) in colors.enumerated() {
                    let offset = ((row * 8 + 4) * 32 + column * 8 + 4) * 4
                    let rgb = UInt32(pixels[offset]) << 16 | UInt32(pixels[offset + 1]) << 8 | UInt32(pixels[offset + 2])
                    XCTAssertEqual(rgb, expected, "\(palette), row \(row), shade \(column)")
                }
            }
        }
    }

    func testACustomPaletteReachesGamesAndDeletingItInheritsAgain() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let container = try AppContainer(rootURL: root, plus: .fixed(ownsPlus: false))
        let store = container.repositories.settings
        let palettes = CustomPalettes(store: store)
        let palette = try XCTUnwrap(CustomPalette(name: "Mine", colors: DMGPalette.cgbUpA.previewColors))
        try palettes.save(palette)
        try store.set(ScreenPaletteChoice.custom(palette.id), key: SettingKey.dmgPalette.rawValue, scope: .system(.gameBoy))
        XCTAssertEqual(container.dmgPalette(system: .gameBoy), .custom(palette))
        try palettes.delete(id: palette.id)
        XCTAssertEqual(container.dmgPalette(system: .gameBoy), .builtIn(.pocket))
    }

    func testBootPalettesAreFoundByNumberGameAndButton() {
        XCTAssertEqual(BootPaletteList.palettes(matching: " 17").map(\.number), [17])
        XCTAssertEqual(BootPaletteList.palettes(matching: "51"), [])
        XCTAssertEqual(BootPaletteList.palettes(matching: "mole").map(\.number), [17])
        XCTAssertEqual(BootPaletteList.palettes(matching: "Left + B").map(\.number), [7])
        XCTAssertEqual(BootPaletteList.palettes(matching: "").count, 51)
        XCTAssertEqual(BootPaletteList.games(matching: "pokemon").map(\.title), ["Pokémon Blue", "Pokémon Green", "Pokémon Red"])
    }

    func testPickedColorsAndTheEditorPreviewKeepExactColors() throws {
        for rgb: UInt32 in [0, 0x123456, 0xfedcba, 0xffffff] { XCTAssertEqual(UIColor(rgb888: rgb).rgb888, rgb) }
        XCTAssertEqual(UIColor(displayP3Red: 1, green: 0, blue: 0, alpha: 1).rgb888 >> 16, 0xff, "clamped to sRGB")
        XCTAssertEqual(Set(PaletteScene.pixels.joined()), Set(0..<12), "the preview uses every color")
        XCTAssertEqual(Set(PaletteScene.pixels.map(\.count)), [40])
        XCTAssertEqual(PaletteScene.image(colors: DMGPalette.cgbUpA.previewColors).size, CGSize(width: 40, height: 24))
    }
}
