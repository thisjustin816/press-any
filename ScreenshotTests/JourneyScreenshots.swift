import XCTest

/// Walks through the whole app as a new player would, from the first launch to a full library, and
/// saves each screen, its accessibility elements in order and what Xcode's accessibility audit
/// finds on it. `SHOTS=journeys` seeds a large library and runs only these. Like the other
/// walkthroughs it goes on past a step that fails.
extension MenuScreenshots {
    /// SHOTS=journeys with the state-consent fixture runs just this check.
    func testStateConsent() throws {
        let fixture = try settings()
        try XCTSkipUnless(fixture.gameROM == "mbc5-battery.gb")
        continueAfterFailure = false
        let app = try launch("game:mbc5-battery.gb", arguments: ["-SeedStateConsent"])
        let profile = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Main")).firstMatch
        let alert = app.alerts["This save may not work with this Build"]
        let cancel = alert.buttons["Cancel"]
        let open = alert.buttons["Open State Anyway"]
        let menu = app.buttons["Game Menu"]

        func chooseState() {
            press(profile)
            press(row(starting: "Save States", in: app))
            press(row(starting: "Save State,", in: app))
        }

        chooseState()
        let presented = alert.waitForExistence(timeout: 15)
        try record("state-consent", in: app, audits: false)
        XCTAssertTrue(presented)
        XCTAssertTrue(cancel.isHittable)
        XCTAssertTrue(open.isHittable)
        XCTAssertTrue(alert.staticTexts.matching(NSPredicate(
            format: "label CONTAINS %@ AND label CONTAINS %@", "Japan Build", "undo the load"
        )).firstMatch.exists)
        cancel.tap()
        XCTAssertTrue(alert.waitForNonExistence(timeout: 5))
        try record("state-cancelled", in: app, audits: false)
        XCTAssertTrue(profile.isHittable)
        XCTAssertFalse(menu.exists)

        chooseState()
        XCTAssertTrue(open.waitForExistence(timeout: 15))
        open.tap()
        XCTAssertTrue(menu.waitForExistence(timeout: 30))
        try record("state-opened", in: app, audits: false)
        let loaded = "State loaded."
        let firstLaunch = "\(loaded) Tap \(app.label) for the menu."
        XCTAssertTrue(app.staticTexts[loaded].exists || app.staticTexts[firstLaunch].exists)
        XCTAssertTrue(app.buttons["Undo"].isHittable)
    }

    /// Needs the empty library it runs on first.
    func testJourney1FirstLaunch() throws {
        continueAfterFailure = true
        XCUIDevice.shared.orientation = .portrait
        let app = XCUIApplication()
        app.launchArguments = ["-welcome.shownVersion", "0"]
        app.launch()
        try record("first-1-welcome", in: app)
        app.swipeUp()
        try record("first-2-welcome", in: app, audits: false)
        press(app.buttons["welcome.getStarted"])
        try record("first-5-empty-library", in: app)
        press(app.buttons["library.addMenu"])
        try record("first-6-add-menu", in: app, audits: false)
    }

    func testJourney2Library() throws {
        continueAfterFailure = true
        let app = try launchJourney("library")
        // The first scene seeds the library before it shows.
        _ = app.buttons["library.addMenu"].waitForExistence(timeout: 120)
        try record("library-1-grid", in: app)
        app.swipeUp()
        try record("library-2-scrolled", in: app, audits: false)
        app.swipeDown()
        app.swipeDown()
        press(app.buttons["library.viewMenu"])
        try record("library-3-more-menu", in: app, audits: false)
        press(app.buttons["List"])
        try record("library-4-list", in: app)
        // Choosing a view leaves the menu open.
        press(app.buttons["library.sortMenu"])
        try record("library-5-sort", in: app, audits: false)
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)).tap()
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)).tap()
        let again = try launchJourney("library")
        let tile = again.buttons.matching(NSPredicate(format: "label CONTAINS 'Acorn Alley'")).firstMatch
        if tile.waitForExistence(timeout: 10) { tile.press(forDuration: 1) }
        try record("library-6-long-press", in: again, audits: false)
    }

    func testJourney3Game() throws {
        continueAfterFailure = true
        let settings = try settings()
        let app = try launchJourney("game:\(settings.gameROM)")
        _ = app.buttons["game.moreMenu"].waitForExistence(timeout: 60)
        try record("game-1-top", in: app)
        app.swipeUp()
        try record("game-2-middle", in: app, audits: false)
        app.swipeUp()
        try record("game-3-bottom", in: app, audits: false)
        let more = try launchJourney("game:\(settings.gameROM)")
        press(more.buttons["game.moreMenu"])
        try record("game-4-more-menu", in: more, audits: false)
        press(more.buttons["Game Settings"])
        try record("game-5-settings", in: more)
        press(row(starting: "Fast Forward Speed", in: more))
        press(more.buttons["4×"].firstMatch)
        press(more.navigationBars.buttons["Done"])
        press(more.buttons["game.moreMenu"])
        press(more.buttons["Game Settings"])
        try record("game-5-settings-changed", in: more, audits: false)
        press(more.buttons["scopedSettings.all"])
        try pages("game-5-settings-all", count: 3, in: more)
        // The hero game already has patches. Only a single Build exposes Save and Versions.
        let singleBuild = "game:sgb-packets.gb"
        let build = try launchJourney(singleBuild)
        press(build.buttons["game.versions"])
        try record("game-6-versions", in: build)
        press(build.buttons["build.moreMenu"].firstMatch)
        try record("game-6-versions-menu", in: build, audits: false)
        // Each opens over the page from the Game's own screen under it.
        let details = try launchJourney(singleBuild)
        press(details.buttons["game.versions"])
        press(row(starting: "ROM Details", in: details))
        try record("game-6-rom-details", in: details, audits: false)
        press(details.navigationBars.buttons["Done"].firstMatch)
        press(row(starting: "Import Another Version", in: details))
        sleep(2)
        try record("game-6-import-version", in: details, audits: false)
        // The two profiles persist. Keep the Save page available for the later state-loading journey.
        let saves = try launchJourney("game:gbdk450-link.gbc")
        press(saves.buttons["game.save"])
        let empty = saves.staticTexts["Play makes a save by itself."]
        XCTAssertTrue(empty.waitForExistence(timeout: 5))
        try record("game-7-save-none", in: saves)
        let prompt = saves.alerts["New Save Profile"]
        press(row(starting: "New Save", in: saves))
        try expect(prompt.buttons["Create"], then: "game-7-new-save-prompt")
        press(prompt.buttons["Cancel"])
        XCTAssertTrue(empty.waitForExistence(timeout: 5))
        XCTAssertFalse(saves.buttons["save.moreMenu"].exists)

        press(row(starting: "New Save", in: saves))
        press(prompt.buttons["Create"])
        XCTAssertTrue(saves.buttons["save.moreMenu"].waitForExistence(timeout: 5))
        XCTAssertFalse(empty.exists)
        try record("game-7-save", in: saves)

        press(row(starting: "New Save", in: saves))
        press(prompt.buttons["Create"])
        let leftSavePage = saves.navigationBars["Save"].waitForNonExistence(timeout: 10)
        XCTAssertTrue(leftSavePage, "Creating the second save closes the Save page")
        let addSave = saves.buttons["game.addSave"]
        if leftSavePage {
            for _ in 0..<4 where !addSave.waitForExistence(timeout: 2) { scroll(from: 0.8, to: 0.4) }
        }
        let returnedToLists = leftSavePage && addSave.exists
        XCTAssertTrue(returnedToLists, "The Game shows its Save Profiles list")
        try record("game-8-lists", in: saves)
        guard returnedToLists else { return }
        press(saves.buttons["build.moreMenu"].firstMatch)
        try record("game-8-build-menu", in: saves, audits: false)
    }

    func testJourney4Import() throws {
        continueAfterFailure = true
        let app = try launchJourney("import:unimported/gba-clock.gba")
        sleep(5)
        try pages("import-gba", count: 2, in: app)
        press(app.buttons["importReview.details"])
        try pages("import-gba-details", count: 3, in: app)
        let list = try launchJourney("import-list:" + [
            "Lighthouse Keeper v1.0.gb", "Lighthouse Keeper v1.1.gb", "Lighthouse Keeper v1.1.sav",
            "Teacup Racing.gb", "Marble Mines (Beta).gb", "Readme.txt", "gba-clock.gba",
        ].map { "unimported/\($0)" }.joined(separator: ","))
        _ = list.buttons["importList.import"].waitForExistence(timeout: 60)
        sleep(3)
        try pages("import-list", count: 2, in: list)
        // The list starts over at its top, since rows above the screen aren't in its elements.
        for _ in 0..<4 { scroll(from: 0.3, to: 0.85) }
        press(list.buttons.matching(identifier: "importList.row").element(boundBy: 0))
        try record("import-list-review", in: list)
        press(list.navigationBars.buttons["Done"])
        press(list.buttons.matching(identifier: "importList.row").element(boundBy: 1))
        try record("import-list-another-build", in: list, audits: false)
        // The choice it already has, so the list stays as it was.
        press(list.buttons["Another Build of Lighthouse Keeper"])
        press(list.buttons["importList.import"])
        sleep(4)
        try record("import-list-finished", in: list)
    }

    func testJourney5Settings() throws {
        continueAfterFailure = true
        for plus in [false, true] {
            let owned = plus ? "-with-plus" : ""
            let app = try launchJourney("settings", plus: plus)
            _ = app.navigationBars["Settings"].waitForExistence(timeout: 60)
            if !plus { try pages("settings-0", count: 2, in: app) }
            let titles = plus
                ? ["Game Boy", "Press Any Plus"]
                : ["Game Boy", "Game Boy Color", "Game Boy Advance", "Display", "Controls", "Sound and Speed", "Saves and States", "App Icon",
                   "Library", "Press Any Plus", "What’s New", "How Press Any Works"]
            for (index, title) in titles.enumerated() {
                let page = try launchJourney("settings", plus: plus)
                _ = page.navigationBars["Settings"].waitForExistence(timeout: 30)
                press(row(starting: title, in: page))
                let count = ["Saves and States", "Display", "Press Any Plus", "Game Boy"].contains(title) ? 4 : title == "Controls" ? 3 : 2
                let slug = title.lowercased().replacingOccurrences(of: " ", with: "-")
                try pages("settings-\(index + 1)-\(slug)\(owned)", count: count, in: page)
            }
        }
        for title in ["Storage", "Artwork", "Recently Deleted"] {
            let page = try launchJourney("settings")
            press(row(starting: "Library", in: page))
            press(row(starting: title, in: page))
            try record("settings-library-\(title.lowercased().replacingOccurrences(of: " ", with: "-"))", in: page, audits: false)
        }
        let presets = try launchJourney("settings")
        press(row(starting: "Game Boy", in: presets))
        press(row(starting: "Gameplay Preset", in: presets))
        try pages("settings-preset", count: 2, in: presets)
        let shortcuts = try launchJourney("settings")
        press(row(starting: "Controls", in: shortcuts))
        press(shortcuts.buttons["controllerShortcuts"].firstMatch)
        try pages("settings-shortcuts", count: 2, in: shortcuts)
    }

    func testJourney6Playing() throws {
        continueAfterFailure = true
        for (rom, name) in [("sgb-packets.gb", "gb"), ("gbdk450-link.gbc", "gbc"), ("gba-buttons.gba", "gba")] {
            let app = try launchJourney("play:\(rom)")
            let menu = app.buttons["Game Menu"]
            _ = menu.waitForExistence(timeout: 60)
            sleep(8)
            try record("play-\(name)-1", in: app)
            press(menu)
            try pages("play-\(name)-2-menu", count: 2, in: app, audits: false)
        }
        let states = try launchJourney("play:sgb-packets.gb")
        _ = states.buttons["Game Menu"].waitForExistence(timeout: 30)
        sleep(3)
        press(states.buttons["Game Menu"])
        press(row(starting: "States", in: states))
        press(row(starting: "Save New State", in: states))
        sleep(1)
        try record("play-gb-3-state-saved", in: states, audits: false)
        press(states.buttons["Game Menu"])
        press(row(starting: "States", in: states))
        try record("play-gb-4-states-menu", in: states, audits: false)
        press(row(starting: "Save State", in: states))
        try record("play-gb-5-state-loaded", in: states, audits: false)
        press(states.buttons["Game Menu"])
        press(row(starting: "Capture", in: states))
        press(row(starting: "Take Screenshot", in: states))
        try record("play-gb-6-screenshot-taken", in: states)
        press(states.buttons["Game Menu"])
        press(row(starting: "Capture", in: states))
        press(row(starting: "View Captures", in: states))
        try record("play-gb-7-captures", in: states)
        press(states.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Screenshot'")).firstMatch)
        try record("play-gb-8-screenshot", in: states)
        let saved = try launchJourney("game:sgb-packets.gb")
        press(saved.buttons["game.save"])
        press(row(starting: "Save States", in: saved))
        try record("play-from-state-1-list", in: saved)
        press(row(starting: "Save State,", in: saved))
        XCTAssertTrue(saved.buttons["Game Menu"].waitForExistence(timeout: 30),
                      "Opening the selected Save State should reach gameplay")
        try record("play-from-state-2-playing", in: saved)
        for (submenu, name) in [("Capture", "capture"), ("Link Cable", "link-cable"), ("Speed", "speed")] {
            let app = try launchJourney("play:sgb-packets.gb")
            _ = app.buttons["Game Menu"].waitForExistence(timeout: 30)
            sleep(3)
            press(app.buttons["Game Menu"])
            press(row(starting: submenu, in: app))
            try record("play-menu-\(name)", in: app, audits: false)
        }
        for (item, name) in [("Settings", "settings"), ("Cheats", "cheats")] {
            let app = try launchJourney("play:sgb-packets.gb")
            _ = app.buttons["Game Menu"].waitForExistence(timeout: 30)
            sleep(3)
            press(app.buttons["Game Menu"])
            press(row(starting: item, in: app))
            sleep(1)
            try pages("play-opens-\(name)", count: name == "cheats" ? 1 : 2, in: app)
        }
        let app = try launchJourney("play:sgb-packets.gb")
        _ = app.buttons["Game Menu"].waitForExistence(timeout: 30)
        sleep(3)
        press(app.buttons["Game Menu"])
        press(row(starting: "Speed", in: app))
        press(row(starting: "Rewind", in: app))
        try record("play-opens-plus-for-rewind", in: app)
    }

    func testJourney7Paused() throws {
        continueAfterFailure = true
        for gamepad in [false, true] {
            let app = try launch(
                "play:gba-buttons.gba", arguments: ["-GrantPlus", "YES"] + (gamepad ? ["-ScreenshotGamepad", "YES"] : [])
            )
            let menu = app.buttons["Game Menu"]
            _ = menu.waitForExistence(timeout: 60)
            sleep(6)
            press(menu)
            try record("paused\(gamepad ? "-gamepad" : "")-1-menu", in: app, audits: false)
            dismissGameMenu(in: app)
            try record("paused\(gamepad ? "-gamepad" : "")-2", in: app)
        }
    }

    func testJourney8Landscape() throws {
        continueAfterFailure = true
        defer { XCUIDevice.shared.orientation = .portrait }
        for (rom, name) in [("sgb-packets.gb", "gb"), ("gba-buttons.gba", "gba")] {
            let app = try launchJourney("play:\(rom)", plus: true)
            let menu = app.buttons["Game Menu"]
            _ = menu.waitForExistence(timeout: 60)
            XCUIDevice.shared.orientation = .landscapeLeft
            waitForOrientation(in: app, landscape: true)
            sleep(6)
            try record("landscape-\(name)-1", in: app)
            press(menu)
            try record("landscape-\(name)-2-menu", in: app, audits: false)
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: 0.5)).tap()
            try record("landscape-\(name)-3-paused", in: app, audits: false)
            XCUIDevice.shared.orientation = .portrait
        }
    }

    func testJourney9QuickPlay() throws {
        continueAfterFailure = true
        let app = try launchJourney("quick-play:sgb-packets.gb")
        let menu = app.buttons["Game Menu"]
        _ = menu.waitForExistence(timeout: 60)
        sleep(4)
        press(menu)
        try record("quick-play-1-menu", in: app, audits: false)
        press(row(starting: "Close Game", in: app))
        sleep(2)
        try record("quick-play-2-closed", in: app, audits: false)
    }

    func testJourneyPauseCapture() throws {
        continueAfterFailure = false
        let app = try launchJourney("play:gbdk450-link.gbc", plus: true)
        let menu = app.buttons["Game Menu"]
        let resume = app.buttons["Resume Game"]
        let camera = app.buttons["Take Screenshot"]
        let start = app.buttons["Start Recording"]
        XCTAssertTrue(menu.waitForExistence(timeout: 60))

        func pause() {
            press(menu)
            XCTAssertTrue(row(starting: "Capture", in: app).waitForExistence(timeout: 5))
            dismissGameMenu(in: app)
            XCTAssertTrue(resume.waitForExistence(timeout: 5))
            XCTAssertTrue(resume.isHittable)
        }

        pause()
        try record("pause-capture-1-controls", in: app)
        var edge: CGFloat = 0
        for button in [app.buttons["Rewind"], resume, camera, start] {
            XCTAssertTrue(button.isHittable)
            XCTAssertGreaterThanOrEqual(button.frame.width, 44)
            XCTAssertGreaterThanOrEqual(button.frame.height, 44)
            XCTAssertGreaterThanOrEqual(button.frame.minX, edge)
            edge = button.frame.maxX
        }
        press(camera)
        let share = app.buttons["gameMenu.shareScreenshot"]
        XCTAssertTrue(share.waitForExistence(timeout: 3))
        XCTAssertEqual(share.label, "Share Screenshot")
        XCTAssertEqual(menu.value as? String, "Screenshot saved.")
        XCTAssertFalse(app.staticTexts["Screenshot saved."].exists)
        XCTAssertTrue(resume.isHittable)
        try record("pause-capture-2-screenshot", in: app, audits: false)
        press(start)
        XCTAssertFalse(resume.exists)
        try record("pause-capture-3-playing", in: app, audits: false)
        XCTAssertTrue((menu.value as? String)?.hasPrefix("Recording,") == true)
        pause()
        try record("pause-capture-4-stop", in: app, audits: false)
        // A second Stop button belongs to the logo. Exercise the one beside Resume.
        let stops = app.buttons.matching(NSPredicate(format: "label == 'Stop Recording'"))
        let stop = try XCTUnwrap(stops.allElementsBoundByIndex.first {
            abs($0.frame.midY - resume.frame.midY) < 2 && $0.frame.minX >= camera.frame.maxX
        })
        stop.tap()
        XCTAssertTrue(app.buttons["View Recording"].waitForExistence(timeout: 10))
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        XCTAssertTrue(start.isEnabled)
        XCTAssertTrue(resume.isHittable)
        try record("pause-capture-5-saved", in: app, audits: false)
        press(menu)
        press(row(starting: "Capture", in: app))
        press(row(starting: "View Captures", in: app))
        try record("pause-capture-6-gallery", in: app, audits: false)
        for prefix in ["Screenshot,", "Recording,"] {
            XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", prefix))
                .firstMatch.waitForExistence(timeout: 5))
        }
    }

    // MARK: - Steps

    /// Skips unless the run seeded the journeys' library.
    private func launchJourney(_ scene: String, plus: Bool = false) throws -> XCUIApplication {
        let library = URL(fileURLWithPath: try settings().roms).appendingPathComponent("library-00.gb")
        try XCTSkipUnless(FileManager.default.fileExists(atPath: library.path), "Run with SHOTS=journeys.")
        return try launch(scene, arguments: plus ? ["-GrantPlus", "YES"] : [])
    }

    private func dismissGameMenu(in app: XCUIApplication) {
        let resume = app.buttons["Resume Game"]
        XCTAssertTrue(resume.waitForExistence(timeout: 5))
        // Aim at the picture above Resume, clear of the status bar and menu actions.
        let frame = resume.frame
        app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: frame.midX, dy: frame.minY - 32)).tap()
        XCTAssertTrue(app.buttons["Close Game"].waitForNonExistence(timeout: 5))
    }

    private func row(starting title: String, in app: XCUIApplication) -> XCUIElement {
        // The library's own buttons stay in the tree under an open menu, whose rows come after them.
        let exact = app.buttons.matching(NSPredicate(format: "label == %@", title))
        return exact.count > 0 ? exact.element(boundBy: exact.count - 1) : app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch
    }

    /// Taps an element when it shows up, scrolling to it first, and records a failure when it doesn't,
    /// since a tap on a missing one would end the walkthrough.
    private func press(_ element: XCUIElement) {
        // A row below the fold isn't in a list's elements until it scrolls near.
        for _ in 0..<8 where !element.waitForExistence(timeout: 2) { scroll(from: 0.8, to: 0.5) }
        guard element.exists else { return XCTFail("\(element) isn't on screen") }
        for _ in 0..<6 where !element.isHittable { scroll(from: 0.8, to: 0.6) }
        for _ in 0..<8 where !element.isHittable { scroll(from: 0.5, to: 0.7) }
        guard element.isHittable else { return XCTFail("\(element) can't be tapped") }
        element.tap()
        sleep(1)
    }

    private func pages(_ name: String, count: Int, in app: XCUIApplication, audits: Bool = true) throws {
        for page in 1...count {
            try record("\(name)-p\(page)", in: app, audits: audits && page == 1)
            if page < count {
                scroll(from: 0.8, to: 0.25)
                sleep(1)
            }
        }
    }

    /// Drags down the middle of the screen, by part of its height. A swipe at the largest text size
    /// can carry a row from below the screen to above it.
    private func scroll(from start: CGFloat, to end: CGFloat) {
        let app = XCUIApplication()
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: start))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: end)))
    }

    /// Saves `<name>.png`, and beside it `<name>.elements.txt`, and `<name>.audit.txt` when audited.
    private func record(_ name: String, in app: XCUIApplication, audits: Bool = true) throws {
        sleep(1)
        try expect(app, then: name)
        let output = try settings().output
        try app.debugDescription.write(to: output.appendingPathComponent("\(name).elements.txt"), atomically: true, encoding: .utf8)
        guard audits else { return }
        var issues: [String] = []
        do {
            try app.performAccessibilityAudit { issue in
                let element = issue.element.map { "\($0.elementType.rawValue) '\($0.label)' \($0.frame)" } ?? "no element"
                issues.append("\(issue.compactDescription) | \(element) | \(issue.detailedDescription)")
                return true
            }
        } catch {
            issues.append("The audit didn't finish: \(error)")
        }
        try issues.joined(separator: "\n").write(
            to: output.appendingPathComponent("\(name).audit.txt"), atomically: true, encoding: .utf8
        )
    }
}
