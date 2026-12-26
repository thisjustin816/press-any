import EmulatorDomain
import XCTest

/// The database stores these raw values, so renaming a case must not change them.
final class PersistedIdentifierTests: XCTestCase {
    func testToolchainComponentKindRawValuesAreStable() {
        // Stored inside each Build's toolchain report JSON.
        XCTAssertEqual(
            [ToolchainComponentKind.toolchain, .engine, .musicDriver, .soundEffectsDriver].map(\.rawValue),
            ["toolchain", "engine", "musicDriver", "soundEffectsDriver"]
        )
    }

    func testVariableMapRawValuesAreStable() {
        XCTAssertEqual(BuildVariableMap.Format.gbStudioGlobals.rawValue, "gbStudioGlobals")
        XCTAssertEqual(BuildVariableMap.Format.symbolFile.rawValue, "symbolFile")
        XCTAssertEqual(BuildVariableMap.Source.userImport.rawValue, "userImport")
        XCTAssertEqual(ManagedAssetKind.variableMap.rawValue, "variableMap")
    }

    func testManagedAssetKindRawValuesAreStable() {
        XCTAssertEqual(ManagedAssetKind.sourceImage.rawValue, "sourceROM")
        XCTAssertEqual(ManagedAssetKind.sourcePatch.rawValue, "sourcePatch")
        XCTAssertEqual(ManagedAssetKind.generatedImage.rawValue, "generatedROM")
        XCTAssertEqual(ManagedAssetKind.persistentSave.rawValue, "batterySave")
        XCTAssertEqual(ManagedAssetKind.saveState.rawValue, "saveState")
        XCTAssertEqual(ManagedAssetKind.stateThumbnail.rawValue, "stateThumbnail")
        XCTAssertEqual(ManagedAssetKind.quickPlayImage.rawValue, "quickPlayROM")
        XCTAssertEqual(ManagedAssetKind.artwork.rawValue, "artwork")
    }

    func testSettingKeysAreStable() {
        XCTAssertEqual(SettingKey.skipBootAnimation.rawValue, "skipBootAnimation")
        XCTAssertEqual(SettingKey.autoResumePolicy.rawValue, "autoResumePolicy")
        XCTAssertEqual(SettingKey.controllerLayout.rawValue, "controllerLayout")
        XCTAssertEqual(SettingKey.soundMode.rawValue, "soundMode")
        XCTAssertEqual(SettingKey.controllerTheme.rawValue, "controllerTheme")
        XCTAssertEqual(SettingKey.tapGameForMenu.rawValue, "tapGameForMenu")
        XCTAssertEqual(SettingKey.hideTouchControlsWithController.rawValue, "hideTouchControlsWithController")
        XCTAssertEqual(SettingKey.touchHaptics.rawValue, "touchHaptics")
        XCTAssertEqual(SettingKey.controllerShortcuts.rawValue, "controllerShortcuts")
        XCTAssertEqual(SettingKey.screenScaling.rawValue, "screenScaling")
        XCTAssertEqual(SettingKey.lcdFilter.rawValue, "lcdFilter")
        XCTAssertEqual(SettingKey.frameBlending.rawValue, "frameBlending")
        XCTAssertEqual(SettingKey.fastForwardSpeed.rawValue, "fastForwardSpeed")
        XCTAssertEqual(SettingKey.fastForwardAudio.rawValue, "fastForwardAudio")
        XCTAssertEqual(SettingKey.slowMotionAudio.rawValue, "slowMotionAudio")
        XCTAssertEqual(SettingKey.rewindLength.rawValue, "rewindLength")
        XCTAssertEqual(SettingKey.holdGameToRewind.rawValue, "holdGameToRewind")
        XCTAssertEqual(SlowMotionAudio.allCases.map(\.rawValue), ["muted", "slowed"])
        XCTAssertEqual(RewindLength.allCases.map(\.rawValue), [0, 5, 15, 30, 60, 120, 300])
        XCTAssertEqual(SettingKey.hardwareModel.rawValue, "hardwareModel")
        XCTAssertEqual(SettingKey.advanceColors.rawValue, "advanceColors")
        XCTAssertEqual(SettingKey.gameBoyCamera.rawValue, "gameBoyCameraSetting")
        XCTAssertEqual(SettingKey.gameplayPreset.rawValue, "gameplayPreset")
        XCTAssertEqual(SettingKey.automaticHardware.rawValue, "automaticHardware")
        XCTAssertEqual(SettingKey.superGameBoyBorders.rawValue, "superGameBoyBorders")
        XCTAssertEqual(GameplayPreset.allCases.map(\.rawValue), ["standard", "accurate", "clean", "custom"])
        XCTAssertEqual(SettingKey.allCases.filter(\.isBuildOnly), [.automaticHardware])
    }

    func testHardwareModelValuesAreStableAndAutomaticReadsTheHeader() {
        XCTAssertEqual(HardwareModel.allCases.map(\.rawValue), ["automatic", "dmg", "mgb", "sgb", "sgb2", "cgb", "agb", "gbp"])
        for retired in ["mgl", "ags101"] {
            XCTAssertNil(HardwareModel(rawValue: retired), "a display-only model is not hardware")
        }
        XCTAssertEqual(HardwareModel.automatic.resolved(automatic: .superGameBoy2), .superGameBoy2)
        XCTAssertEqual(HardwareModel.superGameBoy.resolved(automatic: .gameBoyColor), .superGameBoy, "a chosen model is kept")
        XCTAssertEqual(HardwareModel.automatic.resolved(forImage: Data(count: 0x100), system: .gameBoy), .gameBoyPocket, "no header")
        XCTAssertEqual(HardwareModel.automatic.resolved(forImage: Data(), system: .gameBoyColor), .gameBoyColor, "no header")
        XCTAssertEqual(HardwareModel.gameBoy.resolved(forImage: Data(count: 0x8000), system: .gameBoyColor), .gameBoy)
        XCTAssertEqual(HardwareModel.automaticChoices(for: .gameBoy), [.gameBoyPocket, .superGameBoy2, .gameBoyColor])
        XCTAssertEqual(HardwareModel.automaticChoices(for: .gameBoyColor), [.gameBoyColor, .gameBoyAdvance])
        XCTAssertEqual(HardwareFamily.gameBoy.models, [.gameBoy, .gameBoyPocket])
        XCTAssertEqual(HardwareFamily.superGameBoy.models, [.superGameBoy, .superGameBoy2])
        XCTAssertEqual(HardwareFamily.gameBoyColor.models, [.gameBoyColor, .gameBoyAdvance, .gameBoyPlayer])
        XCTAssertEqual(HardwareModel.allCases.filter(\.isGameBoyAdvance), [.gameBoyAdvance, .gameBoyPlayer])
        XCTAssertEqual(HardwareConsole.gameBoy.models, [.gameBoy, .gameBoyPocket, .superGameBoy, .superGameBoy2])
        XCTAssertEqual(HardwareConsole.gameBoyColor.models, [.gameBoyColor])
        XCTAssertEqual(HardwareConsole.gameBoyAdvance.models, [.gameBoyAdvance, .gameBoyPlayer])
        XCTAssertEqual(HardwareConsole.allCases.flatMap(\.models).count, HardwareModel.allCases.count - 1, "every model but Automatic has a console")
        XCTAssertEqual(AdvanceColors.allCases.map(\.rawValue), ["gameBoyAdvance", "gameBoyColor"])
    }

    func testSettingValuesAreStable() {
        XCTAssertEqual(AutoResumePolicy.allCases.map(\.rawValue), ["always", "ask", "never"])
        XCTAssertEqual(SoundMode.allCases.map(\.rawValue), ["followSilentSwitch", "alwaysOn", "alwaysOff"])
        XCTAssertEqual(TouchHaptics.allCases.map(\.rawValue), ["off", "light", "medium"])
        XCTAssertEqual(
            DisplayFilter.allCases.map(\.rawValue),
            [
                "off", "lcd1x", "lcd3x", "monochromeLCD", "authenticGBC", "gbaLCD", "sp101LCD", "scanlines",
                "curvedScanlines", "slightlyCurvedScanlines", "crt240p", "crt480p",
            ]
        )
        XCTAssertEqual(FastForwardSpeed.allCases.map(\.rawValue), ["x1_5", "x2", "x3", "x4", "x8", "unlimited"])
        XCTAssertEqual(FastForwardAudio.allCases.map(\.rawValue), ["muted", "accelerated"])
        XCTAssertEqual(FastForwardSpeed.allCases.map(\.multiplier), [1.5, 2, 3, 4, 8, nil])
        XCTAssertEqual(FrameBlending.allCases.map(\.rawValue), ["off", "blend", "ghosting"])
        XCTAssertEqual(GameBoyCamera.allCases.map(\.rawValue), ["rear", "front", "off"])
    }

    func testBuildSourceKindRawValuesAreStable() {
        XCTAssertEqual(BuildSourceKind.importedImage.rawValue, "importedROM")
        XCTAssertEqual(BuildSourceKind.patchRecipe.rawValue, "patchRecipe")
    }
}
