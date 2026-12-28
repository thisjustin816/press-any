import EmulationCore
import EmulatorApplication
import EmulatorDomain
import Importing
import UIKit
import XCTest
@testable import PressAny

/// Plus gating without StoreKit: what's locked, what plays, and that stored choices survive.
@MainActor
final class PlusTests: XCTestCase {
    func testRoadmapListsWhatPlusHoldsAndWhatsComing() {
        XCTAssertFalse(PlusRoadmap.upcoming.isEmpty)
        XCTAssertEqual(PlusRoadmap.includedToday.map(\.title), ["Custom Gameplay", "App Icons", "Auto State History", "Timed States", "Rewind", "Slow Motion", "Model", "Print Backgrounds", "Print History", "Longer Recordings", "Super Game Boy Borders", "Layout Editor", "GB Studio Save Migration"])
        XCTAssertFalse(PlusRoadmap.upcoming.contains { $0.title.contains("Timed") || $0.title == "Model" })
        XCTAssertFalse(PlusRoadmap.upcoming.contains { $0.title.contains("Collections") }, "collections are free")
        XCTAssertFalse(PlusRoadmap.upcoming.contains { ($0.title + $0.detail).localizedCaseInsensitiveContains("skin") }, "skins aren't planned")
        let items = PlusRoadmap.includedToday + PlusRoadmap.upcoming
        XCTAssertEqual(Set(items.map(\.id)).count, items.count, "titles are unique")
        XCTAssertTrue(PlusRoadmap.includedToday.contains(.rewind), "a locked option names a feature on the list")
        for item in items {
            XCTAssertFalse(item.detail.isEmpty, "\(item.title) has a description")
        }
    }

    func testRecordingsRunAMinuteWithoutPlusAndWithoutLimitWithIt() {
        let locked = PlusGate(isUnlocked: false)
        XCTAssertEqual(locked.recordingLimitNanoseconds, 60_000_000_000)
        XCTAssertEqual(GameplayViewController.recordingLimitNote(locked), "Up to 1:00 without Plus")
        XCTAssertEqual(
            GameplayViewController.recordingMessage(.kept(message: "Recording saved."), atLimit: true),
            "Recording stopped at 1:00. Recording saved."
        )
        let unlocked = PlusGate(isUnlocked: true)
        XCTAssertNil(unlocked.recordingLimitNanoseconds)
        XCTAssertNil(GameplayViewController.recordingLimitNote(unlocked))
        XCTAssertEqual(GameplayViewController.recordingMessage(.kept(message: "Recording saved.")), "Recording saved.")
    }

    func testARecordingIsntCutShortBeforeTheAppStoreAnswers() {
        XCTAssertNil(PlusOwnership(false, resolved: false).recordingLimitNanoseconds, "an owner's recording carried on at launch keeps going")
        XCTAssertEqual(PlusOwnership(false).recordingLimitNanoseconds, 60_000_000_000)
        XCTAssertNil(PlusOwnership(true).recordingLimitNanoseconds)
    }

    func testStoredDisplayFilterRendersWithoutPlus() throws {
        let fixture = try LCDFixture(plus: .fixed(ownsPlus: false))
        defer { fixture.remove() }
        XCTAssertEqual(fixture.container.gameplayValues(for: fixture.context).displayFilter, .lcd3x)
        XCTAssertEqual(fixture.container.gameplayValues(system: .gameBoy).displayFilter, .lcd3x)
        XCTAssertEqual(try fixture.storedFilter(), .lcd3x)

        let owner = try AppContainer(rootURL: fixture.root, plus: .fixed(ownsPlus: true))
        XCTAssertEqual(owner.gameplayValues(for: fixture.context).displayFilter, .lcd3x)
    }

    func testChoosingTheModelNeedsPlusAndAutomaticStaysFree() {
        let locked = PlusGate(isUnlocked: false)
        XCTAssertFalse(locked.isLocked(HardwareModel.automatic.needsPlus))
        for model in HardwareModel.allCases where model != .automatic {
            XCTAssertTrue(locked.isLocked(model.needsPlus), "\(model)")
        }
        XCTAssertEqual(locked.label(HardwareModel.superGameBoy.displayName, needsPlus: true), "Super Game Boy (Plus)")
        XCTAssertFalse(PlusGate(isUnlocked: true).isLocked(HardwareModel.gameBoyPlayer.needsPlus))
    }

    func testAStateFromOtherHardwareSaysWhichHardwareItNeeds() {
        XCTAssertEqual(
            GameplayViewController.stateLoadFailure(StateNeedsOtherHardware(family: .superGameBoy)),
            "Couldn’t load that state. It was made on a Super Game Boy or Super Game Boy 2. Set Model to one of those to load it."
        )
    }

    func testPresetsAndPalettesAreFreeAndOnlyCustomEditingNeedsPlus() {
        let locked = PlusGate(isUnlocked: false)
        XCTAssertEqual(locked.label("Custom", needsPlus: true), "Custom (Plus)")
        XCTAssertFalse(GameplayPresetSettings.controlledKeys.contains(.dmgPalette), "palettes are free")
        XCTAssertFalse(GameplayPresetSettings.controlledKeys.contains(.hardwareModel), "Model is its own Plus feature")
        XCTAssertTrue(ScopedSettingsView.customizeFooter(locked, system: .gameBoy).contains("needs \(PlusProduct.name)"))
        XCTAssertFalse(ScopedSettingsView.customizeFooter(PlusGate(isUnlocked: true), system: .gameBoy).contains("needs"))
        XCTAssertTrue(ScopedSettingsView.gameplayFooter(for: .gameBoy).contains("Every preset and Screen Colors are free"))
        XCTAssertTrue(ScopedSettingsView.gameplayFooter(for: .gameBoy).contains(GameplayPreset.standardName))
        for preset in GameplayPreset.builtIn {
            let detail = GameplayPresetRow.detail(preset, plusUnlocked: false)
            XCTAssertFalse(detail.contains("Plus"), "\(preset) is free")
            XCTAssertFalse(detail.contains("Game Boy"), "\(preset)'s description fits every model")
        }
        let roadmap = PlusRoadmap.includedToday.map(\.detail).joined(separator: " ")
        XCTAssertTrue(roadmap.contains("presets and Screen Colors palettes are free"))
        let model = PlusRoadmap.includedToday.first { $0.title == "Model" }?.detail ?? ""
        XCTAssertFalse(model.contains("Light") || model.contains("SP"), "display-only devices are not Models")
    }

    func testKeepAutoStatesIsLockedToTheNewestWithoutPlus() {
        let locked = PlusGate(isUnlocked: false)
        for choice in KeepAutoStates.allCases {
            XCTAssertTrue(locked.isLocked(choice.needsPlus), "\(choice) opens the Plus screen")
            XCTAssertEqual(locked.keptAutoStates(choice), 1)
            XCTAssertEqual(PlusGate(isUnlocked: true).keptAutoStates(choice), choice.rawValue)
        }
        XCTAssertEqual(locked.label(KeepAutoStates.ten.displayName, needsPlus: true), "10 (Plus)")
        XCTAssertTrue(SavesAndStatesSettingsPage.saveStatesFooter(locked)
            .hasPrefix("Without Plus, \(AppBrand.displayName) keeps your latest Auto State."))
        XCTAssertFalse(SavesAndStatesSettingsPage.saveStatesFooter(PlusGate(isUnlocked: true)).contains("Without Plus"))
    }

    func testKeepPrintsKeepsTheLatestTenWithoutPlusAndKeepsTheStoredChoice() throws {
        let locked = PlusGate(isUnlocked: false)
        for choice in KeepPrints.allCases {
            XCTAssertTrue(locked.isLocked(choice.needsPlus), "\(choice) opens the Plus screen")
            XCTAssertEqual(locked.keptPrints(choice), 10)
            XCTAssertEqual(PlusGate(isUnlocked: true).keptPrints(choice), choice.rawValue)
        }
        XCTAssertEqual(locked.label(KeepPrints.oneHundred.displayName, needsPlus: true), "100 (Plus)")
        XCTAssertTrue(SavesAndStatesSettingsPage.printerFooter(locked).hasPrefix("Without Plus, each Game keeps its latest 10 prints and screenshots."))
        XCTAssertFalse(SavesAndStatesSettingsPage.printerFooter(PlusGate(isUnlocked: true)).contains("Without Plus"))

        let fixture = try LCDFixture(plus: .fixed(ownsPlus: false))
        defer { fixture.remove() }
        let storage = AppSettingsStorage(store: fixture.container.repositories.settings)
        XCTAssertEqual(fixture.container.printCaptures.keptPrints(), 10)
        XCTAssertNil(storage.save(KeepPrints.oneHundred, .keepPrints))
        XCTAssertEqual(fixture.container.printCaptures.keptPrints(), 10, "a stored choice reads as 10 without Plus")
        XCTAssertEqual(storage.value(KeepPrints.self, .keepPrints), .oneHundred, "the stored choice is kept")

        let owner = try AppContainer(rootURL: fixture.root, plus: .fixed(ownsPlus: true))
        XCTAssertEqual(owner.printCaptures.keptPrints(), 100, "Plus brings the stored choice back")
    }

    func testPrintBackgroundsNeedPlusExceptTransparentLightAndDark() {
        let free: Set<PrinterPreviewBackground> = [.transparent, .light, .dark]
        let all = PrinterPreviewBackground.allCases
        let locked = PlusGate(isUnlocked: false)
        let unlocked = PlusGate(isUnlocked: true)
        for option in all {
            XCTAssertEqual(option.needsPlus, !free.contains(option), "\(option)")
            XCTAssertEqual(PrinterPreviewBackground.shown(option, available: all, gate: locked),
                option.needsPlus ? .transparent : option, "\(option) shows and exports as Transparent without Plus")
            XCTAssertEqual(PrinterPreviewBackground.shown(option, available: all, gate: unlocked), option,
                "Plus brings the stored \(option) back")
        }
        XCTAssertEqual(PrinterPreviewBackground.shown(.gameArtwork, available: all.filter { $0 != .gameArtwork }, gate: unlocked),
            .transparent, "a background that isn't offered shows Transparent")
    }

    func testTimedStatesAreLockedWithoutPlusAndKeepTheStoredInterval() throws {
        let fixture = try LCDFixture(plus: .fixed(ownsPlus: false))
        defer { fixture.remove() }
        let storage = AppSettingsStorage(store: fixture.container.repositories.settings)
        XCTAssertNil(storage.save(TimedStates.fiveMinutes, .timedStates))
        let locked = fixture.container.plus.gate
        XCTAssertEqual(locked.timedStates(.fiveMinutes), .off)
        XCTAssertEqual(storage.value(TimedStates.self, .timedStates), .fiveMinutes)
        XCTAssertFalse(locked.isLocked(TimedStates.off.needsPlus))
        var openedPlus = 0
        for interval in TimedStates.allCases where interval != .off {
            XCTAssertTrue(locked.isLocked(interval.needsPlus))
            XCTAssertEqual(locked.label(interval.displayName, needsPlus: interval.needsPlus), interval.displayName + " (Plus)")
            locked.choose(interval, needsPlus: interval.needsPlus, openPlus: { openedPlus += 1 }, apply: { _ in XCTFail("a locked interval must not be saved") })
        }
        XCTAssertEqual(openedPlus, 4)
        XCTAssertEqual(storage.value(TimedStates.self, .timedStates), .fiveMinutes)
    }

    func testChoosingTimedStateIntervalsWithPlusPersistsAtAppAndBuildScopes() throws {
        let fixture = try LCDFixture(plus: .fixed(ownsPlus: true))
        defer { fixture.remove() }
        let storage = AppSettingsStorage(store: fixture.container.repositories.settings)
        let gate = fixture.container.plus.gate
        for interval in TimedStates.allCases {
            XCTAssertFalse(gate.isLocked(interval.needsPlus))
            XCTAssertEqual(gate.timedStates(interval), interval)
            gate.choose(interval, needsPlus: interval.needsPlus, openPlus: { XCTFail("Plus is already owned") }, apply: {
                XCTAssertNil(storage.save($0, .timedStates))
            })
            XCTAssertEqual(storage.value(TimedStates.self, .timedStates), interval)
        }
        try storage.store.set(TimedStates.twoMinutes, key: SettingKey.timedStates.rawValue, scope: .build(fixture.context.buildID))
        let editor = InheritableSettingContext(scope: .build(fixture.context.buildID), system: .gameBoy,
            gameID: fixture.context.gameID, buildID: fixture.context.buildID, store: storage.store, plus: gate)
        XCTAssertEqual(try editor.edit(.timedStates)?.inherited?.decode(TimedStates.self), .tenMinutes)
        XCTAssertEqual(editor.edit(.timedStates)?.overrideJSON, "2")
    }

    func testGameSessionsReadOwnershipOffTheMainActor() async {
        let owned = PlusStore.fixed(ownsPlus: true).ownership
        let notOwned = PlusStore.fixed(ownsPlus: false).ownership
        let answers = await Task.detached { (owned.isOwned, notOwned.isOwned) }.value
        XCTAssertTrue(answers.0)
        XCTAssertFalse(answers.1)
    }

    func testAutoStateHistoryIsKeptUntilStoreKitHasAnswered() {
        let unasked = PlusOwnership(false, resolved: false)
        XCTAssertFalse(unasked.isOwned)
        XCTAssertTrue(unasked.keepsHistory, "an unanswered question deletes nothing")
        unasked.set(false)
        XCTAssertFalse(unasked.keepsHistory, "a refund or no purchase prunes to the newest")
        unasked.set(true)
        XCTAssertTrue(unasked.keepsHistory)
        XCTAssertTrue(PlusStore.fixed(ownsPlus: true).ownership.keepsHistory)
        XCTAssertTrue(PlusOwnership(false, resolved: false).appliesHardwareModel, "an owner's game starts on its Model before StoreKit answers")
        XCTAssertFalse(PlusOwnership(false).appliesHardwareModel)
        XCTAssertTrue(PlusOwnership(true).appliesHardwareModel)
        XCTAssertFalse(PlusOwnership(false).drawsSuperGameBoyBorders)
        XCTAssertTrue(PlusOwnership(true).drawsSuperGameBoyBorders)
        XCTAssertFalse(PlusStore.fixed(ownsPlus: false).ownership.keepsHistory)
    }

    func testAppIconsNeedPlusExceptTheDefaultAndAreBundled() throws {
        XCTAssertFalse(AppIconChoice.standard.needsPlus)
        XCTAssertNil(AppIconChoice.standard.iconName)
        XCTAssertEqual(AppIconChoice(iconName: nil), .standard)
        XCTAssertEqual(AppIconChoice(iconName: "AppIcon-Unknown"), .standard)

        let infoIcons = (Bundle.main.object(forInfoDictionaryKey: "CFBundleIcons")
            ?? Bundle.main.object(forInfoDictionaryKey: "CFBundleIcons~iphone")) as? [String: Any]
        let alternates = try XCTUnwrap(infoIcons?["CFBundleAlternateIcons"] as? [String: Any],
            "project.yml includes every app icon set")
        for choice in AppIconChoice.allCases {
            XCTAssertNotNil(UIImage(named: choice.previewName), "\(choice.title) has a preview")
            guard let name = choice.iconName else { continue }
            XCTAssertTrue(choice.needsPlus)
            XCTAssertEqual(AppIconChoice(iconName: name), choice)
            XCTAssertNotNil(alternates[name], "\(name) is an alternate icon")
        }
    }
}

/// A library with one Game Boy Build and LCD 1× chosen in App Settings.
@MainActor
struct LCDFixture {
    let root: URL
    let container: AppContainer
    let context: LaunchContext

    init(plus: PlusStore) throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        container = try AppContainer(rootURL: root, plus: plus)
        let file = root.appendingPathComponent("Plus Fixture.gb")
        try Data(repeating: 0, count: 0x8000).write(to: file)
        let analysis = try container.importAnalyzer.analyzeROM(at: file, targetGameID: nil)
        let result = try container.importCommitter.commit(ROMImportPlan(
            analysis: analysis, disposition: .createGame(title: "Plus Fixture"),
            buildDisplayName: "Original", markAsBase: true
        ))
        context = LaunchContext(gameID: result.build.gameID, buildID: result.build.id, saveProfileID: UUID())
        try container.repositories.settings.set(DisplayFilter.lcd3x, key: SettingKey.lcdFilter.rawValue, scope: .app)
    }

    func storedFilter() throws -> DisplayFilter? {
        try SettingsResolver(store: container.repositories.settings).appValue(DisplayFilter.self, key: .lcdFilter)
    }

    func remove() {
        try? FileManager.default.removeItem(at: root)
    }
}
