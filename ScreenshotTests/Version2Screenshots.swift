import UIKit
import XCTest

/// Walks through Game Boy Advance play and the screens around it: settings, palettes, borders,
/// rewind, slow motion, the link cable and shared recordings. `SHOTS=version2` seeds the ROMs these
/// need and runs only them; any other run skips them.
extension MenuScreenshots {
    func testVersion2Settings() throws {
        let app = try launchVersion2("settings")
        try open("Game Boy Advance", in: app)
        try step("Gameplay", in: app, then: "settings-gba")
        app.swipeUp()
        try save("settings-gba-lower")
        back(in: app)
        try open("Display", in: app)
        let borders = app.switches["Super Game Boy Borders"].firstMatch
        scrollTo(borders, in: app)
        if borders.value as? String == "0" { borders.switches.firstMatch.tap() }
        try save("settings-display-borders")
        back(in: app)
        try open("Controls", in: app)
        scrollTo(app.switches["Hold Game to Rewind"].firstMatch, in: app)
        try save("settings-controls-rewind")
        let shortcuts = app.buttons["controllerShortcuts"].firstMatch
        scrollTo(shortcuts, in: app)
        try save("settings-controls-lower")
        shortcuts.tap()
        try step("Left Shoulder", in: app, then: "settings-controller-shortcuts")
        back(in: app)
        back(in: app)
        try open("Sound and Speed", in: app)
        try save("settings-sound-and-speed")
        back(in: app)
        try open("Saves and States", in: app)
        try save("settings-saves-and-states")
        back(in: app)
        try open("Press Any Plus", in: app)
        try save("plus")
    }

    func testVersion2SettingsWithoutPlus() throws {
        let app = try launchVersion2("settings", plus: false)
        try open("Saves and States", in: app)
        try save("settings-saves-and-states-without-plus")
        back(in: app)
        try open("Press Any Plus", in: app)
        try save("plus-locked")
        app.swipeUp()
        try save("plus-locked-lower")
    }

    func testVersion2Palettes() throws {
        let app = try launchVersion2("settings")
        try open("Game Boy", in: app)
        try open("Screen Colors", in: app)
        try save("palettes")
        try open("New Palette", in: app)
        try step("Colors", in: app, then: "palette-new")
        app.swipeUp()
        try save("palette-new-lower")
        app.buttons["Save"].tap()
        let edit = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Edit '")).firstMatch
        scrollTo(edit, in: app)
        try save("palettes-custom")
        edit.tap()
        try step("Colors", in: app, then: "palette-edit")
        app.buttons["Cancel"].tap()
        sleep(1)
        let allPalettes = app.buttons["All Game Boy Color Palettes"].firstMatch
        scrollTo(allPalettes, in: app)
        try save("palettes-lower")
        allPalettes.tap()
        try step("Games", in: app, then: "palettes-by-game")
        app.buttons.matching(NSPredicate(format: "label CONTAINS 'Number '")).element(boundBy: 1).tap()
        try save("palettes-by-game-chosen")
    }

    func testVersion2GameBoyAdvancePlay() throws {
        defer { XCUIDevice.shared.orientation = .portrait }
        for (rom, name) in [("gba-buttons.gba", "gba"), ("gba-light.gba", "gba-light")] {
            let app = try launchVersion2("play:\(rom)")
            let menu = app.buttons["Game Menu"]
            _ = menu.waitForExistence(timeout: 10)
            sleep(4)
            try save("\(name)-play")
            guard rom == "gba-buttons.gba" else {
                menu.tap()
                try openSubmenu("Sunlight", openedFrom: menu, in: app)
                try save("\(name)-menu-sunlight")
                continue
            }
            XCUIDevice.shared.orientation = .landscapeLeft
            waitForOrientation(in: app, landscape: true)
            sleep(1)
            try save("\(name)-play-landscape")
            XCUIDevice.shared.orientation = .portrait
            waitForOrientation(in: app, landscape: false)
            menu.tap()
            sleep(1)
            try save("\(name)-menu")
            // At large text sizes the menu scrolls; at the default size it shows every row at once.
            for _ in 0..<2 {
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.85))
                    .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)))
                sleep(1)
            }
            try save("\(name)-menu-lower")
        }
    }

    func testVersion2LayoutEditor() throws {
        defer { XCUIDevice.shared.orientation = .portrait }
        for (rom, name) in [("gba-buttons.gba", "gba"), ("sgb-packets.gb", "gb")] {
            let app = try launchVersion2("play:\(rom)")
            let menu = app.buttons["Game Menu"]
            _ = menu.waitForExistence(timeout: 10)
            sleep(4)
            menu.tap()
            try openLayoutEditor(from: menu, in: app)
            let done = app.buttons["Done"].firstMatch
            XCTAssertTrue(done.waitForExistence(timeout: 5), "the editor opens")
            try save("\(name)-layout-editor")
            func drag(_ item: String, x: CGFloat, y: CGFloat) {
                let start = app.descendants(matching: .any)[item].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: x, dy: y)))
                sleep(1)
            }
            app.buttons["Smaller Screen"].firstMatch.tap()
            drag("D-Pad", x: 20, y: -40)
            drag("B", x: -10, y: 60)
            try save("\(name)-layout-edited")
            XCUIDevice.shared.orientation = .landscapeLeft
            waitForOrientation(in: app, landscape: true)
            sleep(1)
            try save("\(name)-layout-editor-landscape")
            XCUIDevice.shared.orientation = .portrait
            waitForOrientation(in: app, landscape: false)
            done.tap()
            app.buttons["Resume Game"].firstMatch.tap()
            sleep(1)
            try save("\(name)-layout-edited-play")
            // The other walkthroughs show the built-in layouts.
            menu.tap()
            try openLayoutEditor(from: menu, in: app)
            app.buttons["Reset"].firstMatch.tap()
            done.tap()
        }
    }

    func testVersion2RewindAndSlowMotion() throws {
        let app = try launchVersion2("play:gba-buttons.gba")
        let menu = app.buttons["Game Menu"]
        _ = menu.waitForExistence(timeout: 10)
        sleep(8)
        menu.tap()
        try openSubmenu("Speed", openedFrom: menu, in: app)
        try save("menu-speed")
        // One tap outside closes the submenu and another the menu, which leaves the game paused.
        for _ in 0..<3 where app.buttons["Speed"].exists {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1)).tap()
            sleep(1)
        }
        let rewind = app.buttons["Rewind"].firstMatch
        XCTAssertTrue(rewind.waitForExistence(timeout: 5), "the Rewind button shows on the paused game")
        try save("rewind-paused")
        rewind.press(forDuration: 1.5)
        try save("rewind-after")
        rewind.tap()
        try save("rewind-tapped")
        menu.tap()
        try openSubmenu("Speed", openedFrom: menu, in: app)
        app.buttons["0.5×"].firstMatch.tap()
        sleep(2)
        try save("slow-motion-play")
        menu.tap()
        let fastForward = app.buttons["2× Speed"].firstMatch
        XCTAssertTrue(fastForward.waitForExistence(timeout: 5), "Fast Forward is in the menu's top row")
        fastForward.tap()
        sleep(2)
        try save("fast-forward-play")
    }

    func testVersion2RewindWithoutPlus() throws {
        let app = try launchVersion2("play:gba-buttons.gba", plus: false)
        let menu = app.buttons["Game Menu"]
        _ = menu.waitForExistence(timeout: 10)
        sleep(4)
        menu.tap()
        try openSubmenu("Speed", openedFrom: menu, in: app)
        try save("menu-speed-without-plus")
        app.buttons["Rewind (Plus)"].firstMatch.tap()
        sleep(2)
        try save("plus-for-rewind")
    }

    func testVersion2Borders() throws {
        let settings = try launchVersion2("settings")
        try open("Display", in: settings)
        let borders = settings.switches["Super Game Boy Borders"].firstMatch
        scrollTo(borders, in: settings)
        if borders.value as? String == "0" { borders.switches.firstMatch.tap() }
        let app = try launchVersion2("play:sgb-packets.gb")
        _ = app.buttons["Game Menu"].waitForExistence(timeout: 10)
        sleep(12)
        try save("border-play")
    }

    func testVersion2LinkCable() throws {
        let app = try launchVersion2("play:gbdk450-link.gbc")
        let menu = app.buttons["Game Menu"]
        _ = menu.waitForExistence(timeout: 10)
        sleep(4)
        menu.tap()
        try openSubmenu("Link Cable", openedFrom: menu, in: app)
        try save("menu-link-cable")
        app.buttons["Nearby iPhone…"].firstMatch.tap()
        // The first search asks for the local network, over the sheet that says why.
        sleep(4)
        try save("link-finder-first")
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").buttons["Allow"]
        if allow.waitForExistence(timeout: 3) {
            allow.tap()
            sleep(1)
            try save("link-finder")
        }
    }

    func testVersion2SharedRecording() throws {
        let app = try launchVersion2("play:gba-buttons.gba")
        let menu = app.buttons["Game Menu"]
        _ = menu.waitForExistence(timeout: 10)
        sleep(2)
        menu.tap()
        try openSubmenu("Capture", openedFrom: menu, in: app)
        try save("menu-capture")
        app.buttons["Start Recording"].firstMatch.tap()
        sleep(1)
        if app.buttons["Resume Game"].exists { app.buttons["Resume Game"].tap() }
        sleep(8)
        try save("recording")
        menu.tap()
        try openSubmenu("Capture", openedFrom: menu, in: app)
        app.buttons["Stop Recording"].firstMatch.tap()
        sleep(3)

        let game = try launchVersion2("game:gba-buttons.gba")
        let show = game.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Show '")).firstMatch
        _ = game.buttons["game.moreMenu"].waitForExistence(timeout: 10)
        scrollTo(show, in: game)
        show.tap()
        sleep(2)
        try save("captures")
        let recording = game.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Recording'")).firstMatch
        recording.exists ? recording.tap() : game.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.3)).tap()
        try expect(game.buttons["Share for Press Any"], then: "recording-capture")

        let shared = try launchVersion2("shared-recording:gba-buttons.gba")
        XCTAssertTrue(shared.navigationBars["Shared Recording"].waitForExistence(timeout: 15))
        sleep(2)
        try save("shared-recording")
        scrollTo(shared.sliders.firstMatch, in: shared)
        shared.sliders.firstMatch.adjust(toNormalizedSliderPosition: 0.6)
        sleep(1)
        try save("shared-recording-later")
    }

    func testVersion2Library() throws {
        let library = try launchVersion2("library")
        _ = library.buttons["library.addMenu"].waitForExistence(timeout: 10)
        try save("library")
        let game = try launchVersion2("game:gba-buttons.gba")
        try expect(game.buttons["game.moreMenu"], then: "game-gba")
        let info = try launchVersion2("build-info:gba-buttons.gba")
        sleep(4)
        try save("build-info-gba")
        info.swipeUp()
        try save("build-info-gba-lower")
        _ = try launchVersion2("import:unimported/gba-clock.gba")
        sleep(4)
        try save("import-review-gba")
    }

    // MARK: - Steps

    /// Skips unless the run seeded Game Boy Advance ROMs, which only `version2` does.
    private func launchVersion2(
        _ scene: String, plus: Bool = true
    ) throws -> XCUIApplication {
        let rom = URL(fileURLWithPath: try settings().roms).appendingPathComponent("gba-buttons.gba")
        try XCTSkipUnless(FileManager.default.fileExists(atPath: rom.path), "Run with SHOTS=version2.")
        return try launch(scene, arguments: plus ? ["-GrantPlus", "YES"] : [])
    }

    /// Taps a row whose label starts with the title, since a row's label can go on with its value.
    private func open(_ title: String, in app: XCUIApplication) throws {
        let exact = app.buttons[title].firstMatch
        let row = exact.waitForExistence(timeout: 5)
            ? exact : app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch
        scrollTo(row, in: app)
        row.tap()
        sleep(1)
    }

    private func back(in app: XCUIApplication) {
        app.navigationBars.buttons.element(boundBy: 0).tap()
        sleep(1)
    }

    /// Opens a submenu of the game menu, scrolling to it at large text sizes.
    private func openSubmenu(_ title: String, openedFrom menu: XCUIElement, in app: XCUIApplication) throws {
        let item = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch
        scrollMenu(to: item, openedFrom: menu, in: app)
        item.tap()
        sleep(1)
    }

    private func openLayoutEditor(from menu: XCUIElement, in app: XCUIApplication) throws {
        XCTAssertTrue(app.buttons["Close Game"].waitForExistence(timeout: 5), "the menu opens")
        // The library behind the game has a Settings button of its own, which can't be tapped.
        let settings = app.buttons.matching(identifier: "Settings").allElementsBoundByIndex.first(where: \.isHittable)
        try XCTUnwrap(settings).tap()
        let edit = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Edit Layout")).firstMatch
        sleep(1)
        try save("settings-over-game")
        // At the end of the settings, under Every Game.
        scrollTo(edit, in: app)
        edit.tap()
    }

    /// Section headers can be shown in capitals, so this matches without case.
    private func step(_ text: String, in app: XCUIApplication, then name: String) throws {
        try expect(app.staticTexts.matching(NSPredicate(format: "label ==[c] %@", text)).firstMatch, then: name)
    }

    private func save(_ name: String) throws {
        try expect(XCUIApplication(), then: name)
    }
}
