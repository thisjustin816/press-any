import UIKit
import XCTest

/// Opens the app's pop-up menus, which only a tap can open, and saves a screenshot of each for
/// `Scripts/take-screenshots.sh`, which runs these through the PressAnyScreenshots scheme. The
/// script passes `SCREENSHOT_ROMS` (the fixture folder the app seeds its library from),
/// `SCREENSHOT_OUTPUT`, `SCREENSHOT_GAME_ROM` and `SCREENSHOT_PLAY_ROM`; without them the tests skip.
/// It can also pass `SCREENSHOT_INPUT`, a button script the landscape gameplay shots play before
/// their wait, and `SCREENSHOT_WAITS`, those waits in seconds as `<shot>=<seconds>` pairs.
/// Each test fails when its menu doesn't open, after saving what the screen showed instead.
@MainActor
final class MenuScreenshots: XCTestCase {
    struct Settings {
        let roms: String
        let output: URL
        let gameROM: String
        let playROM: String
        let input: String?
        let waits: [String: Double]

        /// The launch arguments that play the button script, if there is one.
        var inputArguments: [String] {
            input.map { ["-ScreenshotInput", $0] } ?? []
        }
    }

    /// The screenshots `step` has taken, and what their names start with.
    private var steps = 0
    private var walkthrough = "collections"

    func test1AddMenu() throws {
        let app = try launch("library")
        app.buttons["library.addMenu"].tap()
        try expect(app.buttons["Import Files…"], then: "menu-add")
    }

    func test2LibraryViewMenu() throws {
        let app = try launch("library")
        app.buttons["library.viewMenu"].tap()
        try expect(app.buttons["List"], then: "menu-library-view")
    }

    func test3GameMenu() throws {
        let settings = try settings()
        let app = try launch("game:\(settings.gameROM)")
        app.buttons["game.moreMenu"].tap()
        try expect(app.buttons["Game Settings"], then: "menu-game")
    }

    func test4BuildMenu() throws {
        let settings = try settings()
        let app = try launch("game:\(settings.gameROM)")
        openBuildMenu(in: app)
        try expect(app.buttons["Build Info"], then: "menu-build")
    }

    func test4BuildPlayOptions() throws {
        try buildSubmenu("Play Options", expecting: "Start Over", then: "menu-build-play-options")
    }

    func test4BuildPreferences() throws {
        try buildSubmenu("Build Preferences", expecting: "Build Settings", then: "menu-build-preferences")
    }

    func test4BuildROMAndPatches() throws {
        try buildSubmenu("ROM and Patches", expecting: "Export ROM", then: "menu-build-rom-and-patches")
    }

    func test4BuildOrganize() throws {
        try buildSubmenu("Organize", expecting: "Rename Build…", then: "menu-build-organize")
    }

    /// A Game with one Build and one save has its Build under Versions and Patches.
    private func openBuildMenu(in app: XCUIApplication) {
        let versions = app.buttons["game.versions"]
        if versions.waitForExistence(timeout: 10) {
            scrollTo(versions, in: app)
            versions.tap()
        }
        let more = app.buttons["build.moreMenu"].firstMatch
        XCTAssertTrue(more.waitForExistence(timeout: 5), "the Build has a menu")
        more.tap()
    }

    private func buildSubmenu(_ title: String, expecting item: String, then name: String) throws {
        let settings = try settings()
        let app = try launch("game:\(settings.gameROM)")
        openBuildMenu(in: app)
        let submenu = app.buttons[title]
        scrollTo(submenu, in: app)
        submenu.tap()
        try expect(app.buttons[item], then: name)
    }

    func test5SaveProfileMenu() throws {
        let settings = try settings()
        let app = try launch("game:\(settings.gameROM)")
        // A seeded Game has no save until one is played or made, and a second one lists them, so make
        // two.
        let save = app.buttons["game.save"]
        XCTAssertTrue(save.waitForExistence(timeout: 10), "a Game with one save has a Save row")
        scrollTo(save, in: app)
        save.tap()
        for name in ["Main", "New Save"] {
            tap(app.buttons["New Save…"])
            let create = app.alerts.buttons["Create"]
            XCTAssertTrue(create.waitForExistence(timeout: 5), "the New Save Profile alert opens")
            if name != "New Save" {
                let field = app.alerts.textFields.firstMatch
                field.tap()
                field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 8) + name)
            }
            create.tap()
            Thread.sleep(forTimeInterval: 1)
        }
        // A tap opens a profile's menu, so its name sits inside the row's menu button and isn't
        // hittable alone. Tap the row that holds the name.
        let profile = app.cells.containing(.staticText, identifier: "New Save").firstMatch
        XCTAssertTrue(profile.waitForExistence(timeout: 5), "the new profile is listed")
        scrollTo(profile, in: app)
        profile.tap()
        try expect(app.buttons["Duplicate"], then: "menu-save-profile")
    }

    func test6GameplayMenu() throws {
        try openGameplayMenu(then: "menu-gameplay")
    }

    func test7GameplayMenuWithController() throws {
        try openGameplayMenu(arguments: ["-ScreenshotGamepad", "YES"], then: "menu-gameplay-gamepad")
    }

    func test8QuickPlayMenu() throws {
        try openGameplayMenu(scene: "quick-play", expecting: "Add to Library…", then: "menu-quick-play")
    }

    func test9LandscapeGameplayAndClosingReturnsToPortrait() throws {
        defer { XCUIDevice.shared.orientation = .portrait }
        let settings = try settings()
        let app = try launch("play:\(settings.playROM)", arguments: settings.inputArguments)
        let menu = app.buttons["Game Menu"]
        XCTAssertTrue(menu.waitForExistence(timeout: 10))
        XCUIDevice.shared.orientation = .landscapeLeft
        waitForOrientation(in: app, landscape: true)
        try waitForPlay(menu, before: "play-landscape")
        try expect(menu, then: "play-landscape")
        menu.tap()
        let resume = app.buttons["Resume"]
        XCTAssertTrue(resume.waitForExistence(timeout: 5))
        scrollMenu(to: app.buttons["Close Game"], openedFrom: menu, in: app)
        try expect(app.buttons["Close Game"], then: "menu-gameplay-landscape")
        app.buttons["Close Game"].tap()
        XCTAssertTrue(app.buttons["library.addMenu"].waitForExistence(timeout: 10))
        waitForOrientation(in: app, landscape: false)
    }

    func testLandscapeQuickPlayWithController() throws {
        defer { XCUIDevice.shared.orientation = .portrait }
        let settings = try settings()
        let app = try launch(
            "quick-play:\(settings.playROM)", arguments: ["-ScreenshotGamepad", "YES"] + settings.inputArguments
        )
        let menu = app.buttons["Game Menu"]
        XCTAssertTrue(menu.waitForExistence(timeout: 10))
        XCUIDevice.shared.orientation = .landscapeRight
        waitForOrientation(in: app, landscape: true)
        try waitForPlay(menu, before: "play-landscape-gamepad")
        try expect(menu, then: "play-landscape-gamepad")
        menu.tap()
        scrollMenu(to: menuRow("Add to Library…", in: app), openedFrom: menu, in: app)
        try expect(menuRow("Add to Library…", in: app), then: "menu-quick-play-landscape")
    }

    func testPlaytilesUsesTwoTilesInBothLandscapeOrientations() throws {
        defer { XCUIDevice.shared.orientation = .portrait }
        let settings = try settings()
        let image = try XCTUnwrap(XCUIScreen.main.screenshot().image.cgImage)
        try XCTSkipIf(min(image.width, image.height) < 1242,
                      "Playtiles requires a 68 mm-wide screen. Capture this layout on a qualifying Plus/Max simulator.")
        let app = try launch("play:\(settings.playROM)", arguments: ["-ScreenshotLayout", "playtiles"])
        let menu = app.buttons["Game Menu"]
        XCTAssertTrue(menu.waitForExistence(timeout: 10))
        for orientation in [UIDeviceOrientation.landscapeLeft, .landscapeRight] {
            XCUIDevice.shared.orientation = .portrait
            waitForOrientation(in: app, landscape: false)
            XCUIDevice.shared.orientation = orientation
            waitForOrientation(in: app, landscape: true)
            try expect(menu, then: orientation == .landscapeLeft ? "playtiles-landscape-left" : "playtiles-landscape-right")
        }
        menu.tap()
        app.buttons["Close Game"].tap()
        waitForOrientation(in: app, landscape: false)
    }

    func testSettingsOverLandscapeGameplayStaysPortrait() throws {
        defer { XCUIDevice.shared.orientation = .portrait }
        let settings = try settings()
        let app = try launch("play:\(settings.playROM)")
        let menu = app.buttons["Game Menu"]
        XCTAssertTrue(menu.waitForExistence(timeout: 10))
        XCUIDevice.shared.orientation = .landscapeLeft
        waitForOrientation(in: app, landscape: true)
        menu.tap()
        let settingsButtons = app.buttons.matching(identifier: "Settings")
        XCTAssertTrue(settingsButtons.firstMatch.waitForExistence(timeout: 5))
        let visibleSettings = settingsButtons.allElementsBoundByIndex.filter(\.isHittable)
        XCTAssertEqual(visibleSettings.count, 1, "only the open game menu's Settings is available")
        try XCTUnwrap(visibleSettings.first).tap()
        waitForOrientation(in: app, landscape: false)
        try expect(app.navigationBars["Game Settings"], then: "settings-over-game-portrait")
    }

    /// Walks through collections as a player would, saving each step in order: making one, filling it
    /// with Add Games, removing and undoing, a Game's own collections, Select, names, many
    /// collections and opening the app again. It keeps going past a step that fails, and leaves no
    /// collections behind.
    func testCollections() throws {
        continueAfterFailure = true
        var app = try launch("library")
        var bar: XCUIElement { app.buttons["library.collection"] }
        XCTAssertTrue(app.buttons["library.addMenu"].waitForExistence(timeout: 10))
        try step("library-without-collections")

        app.buttons["library.addMenu"].tap()
        try step("add-menu", showing: app.buttons["library.newCollection"])
        pick(app.buttons["library.newCollection"])
        try nameCollection("Homebrew", in: app, step: "new-collection")
        try step("empty-collection", showing: app.buttons["library.addGames"])
        tap(app.buttons["library.addGames"])
        try step("add-games", showing: app.navigationBars.buttons["Cancel"])
        tap(row("addGames.game", "GB Studio color", in: app))
        search("DMG", in: app)
        tap(row("addGames.game", "GB Studio DMG", in: app))
        try step("add-games-search", showing: app.buttons["Add (2)"])
        tap(app.searchFields.buttons["Clear text"])
        // Clearing it keeps both.
        try step("add-games-search-cleared", showing: app.buttons["Add (2)"])
        tap(app.buttons["Add (2)"])
        try notice(in: app, step: "after-add-games")
        tap(app.buttons["library.collectionOptions"])
        try step("collection-options", showing: app.buttons["Add Games…"])
        pick(app.buttons["Add Games…"])
        search("Studio", in: app)
        try step("add-games-already-in", showing: app.staticTexts["GB Studio DMG"])
        tap(app.navigationBars.buttons["Cancel"])

        choose(layout: "List", in: app)
        let removed = app.staticTexts["GB Studio DMG"].firstMatch
        scrollTo(removed, in: app)
        removed.swipeLeft()
        try step("list-swipe", showing: app.buttons["Remove from Homebrew"])
        tap(app.buttons["Remove from Homebrew"])
        let undo = app.buttons["library.undoRemoval"]
        steps += 1
        try expect(undo, then: String(format: "%@-%02d-after-swipe-remove", walkthrough, steps))
        if undo.exists { undo.tap() }
        XCTAssertTrue(removed.waitForExistence(timeout: 5), "Undo puts the Game back")
        try step("after-undo")
        choose(layout: "Grid", in: app)

        tap(app.buttons["library.viewMenu"])
        pick(app.descendants(matching: .any)["library.favoritesOnly"])
        try step("no-favorites", showing: app.buttons["Turn Off Favorites Only"])
        search("qqq", in: app)
        try step("no-favorites-search", showing: app.buttons["Search All Games"])
        tap(app.buttons["Turn Off Favorites Only"])
        XCTAssertTrue(app.buttons["Turn Off Favorites Only"].waitForNonExistence(timeout: 5))
        tap(app.searchFields.buttons["Clear text"])
        leaveSearch(in: app)

        tap(bar)
        try step("switcher", showing: row("collectionChoice", "All Games", in: app))
        tap(row("collectionChoice", "All Games", in: app))
        try step("all-games-with-bar", showing: bar)

        openMenu(ofGame: "GBDK 4.5.0 dual-mode", in: app)
        try step("long-press", showing: app.buttons["Collections…"])
        tap(app.buttons["Collections…"])
        try step("game-collections", showing: row("collectionMembership", "Homebrew", in: app))
        tap(row("collectionMembership", "Homebrew", in: app))
        tap(app.buttons["collections.new"])
        try nameCollection("In Progress", in: app)
        try step("game-in-two-collections", showing: row("collectionMembership", "In Progress", in: app))
        tap(app.buttons["collections.done"])

        tap(tile("GB Studio DMG", in: app))
        tap(app.buttons["game.moreMenu"])
        try step("game-details-menu", showing: app.buttons["Collections…"])
        tap(app.buttons["Collections…"])
        try step("game-details-collections", showing: row("collectionMembership", "Homebrew", in: app))
        tap(app.buttons["collections.done"])
        tap(app.navigationBars.buttons.firstMatch)

        tap(app.buttons["library.viewMenu"])
        pick(app.buttons["Select"])
        try step("select-none-chosen", showing: app.buttons["library.selectAll"])
        choose(game: "GB Studio DMG", in: app)
        search("RGBDS", in: app)
        tap(tile("RGBDS DMG", in: app))
        try step("select-search", showing: app.staticTexts["library.selectionStatus"])
        XCTAssertTrue(app.buttons["Done"].exists, "Select can end during a search")
        tap(app.searchFields.buttons["Clear text"])
        try step("select", showing: app.staticTexts["2 Games chosen"])
        tap(app.buttons["library.selectionCollections"])
        try step("select-collections", showing: row("collectionMembership", "Homebrew", in: app))
        tap(row("collectionMembership", "Homebrew", in: app))
        // All, none, then the one it started with.
        tap(row("collectionMembership", "Homebrew", in: app))
        tap(row("collectionMembership", "Homebrew", in: app))
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "1 of 2 Games")).firstMatch
            .waitForExistence(timeout: 5), "a third tap brings back the Game it held")
        tap(row("collectionMembership", "Homebrew", in: app))
        try step("select-collections-checked", showing: app.buttons["collections.done"])
        tap(app.buttons["collections.done"])
        try step("after-select", showing: bar)

        leaveSearch(in: app)
        tap(bar)
        tap(row("collectionChoice", "Homebrew", in: app))
        openMenu(ofGame: "GB Studio color", in: app)
        try step("long-press-in-collection", showing: app.buttons["Remove from Homebrew"])
        tap(app.buttons["Remove from Homebrew"])
        try notice(in: app, step: "after-remove")
        tap(app.buttons["library.viewMenu"])
        pick(app.buttons["Select"])
        choose(game: "GBDK 4.5.0 dual-mode", in: app)
        try step("select-in-collection", showing: app.buttons["library.removeSelection"])
        tap(app.buttons["library.removeSelection"])
        try step("select-remove-menu", showing: app.buttons["Remove from Homebrew"])
        tap(app.buttons["Remove from Homebrew"])
        try notice(in: app, step: "after-select-remove")

        tap(app.buttons["library.collectionOptions"])
        pick(app.buttons["Rename Collection…"])
        try step("rename-collection", showing: app.textFields["collection.name"])
        tap(app.navigationBars.buttons["Cancel"])
        tap(bar)
        tap(app.buttons["collections.new"])
        let field = app.textFields["collection.name"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["collection.saveName"].isEnabled, "a blank name can't be created")
        enter("homebrew", into: field)
        app.buttons["collection.saveName"].tap()
        try step("name-already-used", showing: text(containing: "You already have a collection named Homebrew.", in: app))
        XCTAssertEqual(field.value as? String, "homebrew", "the refused name stays")
        enter(" games to finish before the end of the year", into: field)
        app.buttons["collection.saveName"].tap()
        try step("long-name", showing: bar)
        tap(app.buttons["library.viewMenu"])
        pick(app.descendants(matching: .any)["library.favoritesOnly"])
        try step("long-name-favorites", showing: bar)
        XCTAssertTrue((bar.value as? String ?? "").hasSuffix("Favorites Only"), "VoiceOver reads the filter")
        tap(app.buttons["library.viewMenu"])
        pick(app.descendants(matching: .any)["library.favoritesOnly"])
        tap(app.buttons["library.collectionOptions"])
        pick(app.buttons["Add Games…"])
        try step("add-games-long-name", showing: app.navigationBars.buttons["Cancel"])
        tap(app.navigationBars.buttons["Cancel"])

        let extras = (1...6).map { "Shelf \($0)" }
        for name in extras {
            tap(bar)
            tap(app.buttons["collections.new"])
            try nameCollection(name, in: app)
        }
        tap(bar)
        try step("switcher-many", showing: row("collectionChoice", "All Games", in: app))
        search("shelf 6", in: app)
        try step("switcher-search", showing: row("collectionChoice", "Shelf 6", in: app))
        tap(row("collectionChoice", "Shelf 6", in: app))

        app.terminate()
        app = try launch("library")
        try step("opened-again", showing: bar)
        XCTAssertEqual(bar.value as? String, "Shelf 6", "the library opens at the last collection")

        for index in 0..<(extras.count + 3) {
            tap(bar)
            let choices = app.buttons.matching(identifier: "collectionChoice")
            XCTAssertTrue(choices.firstMatch.waitForExistence(timeout: 5))
            // All Games is first.
            tap(choices.element(boundBy: 1))
            tap(app.buttons["library.collectionOptions"])
            pick(app.buttons["Delete Collection…"])
            let confirm = app.alerts.buttons["Delete Collection"]
            if index == 0 { try step("delete-collection", showing: confirm) }
            tap(confirm)
            Thread.sleep(forTimeInterval: 1)
        }
        XCTAssertTrue(bar.waitForNonExistence(timeout: 5), "the bar goes with the last collection")
    }

    /// Tags Games from a long press, Select and Game Details, then filters the library by tag, inside a
    /// collection too, and renames and deletes a tag. It leaves no tags behind.
    func testTags() throws {
        continueAfterFailure = true
        walkthrough = "tags"
        let app = try launch("library")
        XCTAssertTrue(app.buttons["library.addMenu"].waitForExistence(timeout: 10))

        openMenu(ofGame: "GB Studio color", in: app)
        try step("long-press", showing: app.buttons["Tags…"])
        tap(app.buttons["Tags…"])
        try step("no-tags", showing: app.buttons["tags.new"])
        tap(app.buttons["tags.new"])
        try nameGroup("Homebrew", noun: "tag", in: app, step: "new-tag")
        try step("game-tagged", showing: row("tagMembership", "Homebrew", in: app))
        tap(app.buttons["tags.done"])

        tap(app.buttons["library.viewMenu"])
        pick(app.buttons["Select"])
        // Topmost first, since choosing scrolls only down.
        choose(game: "GB Studio color", in: app)
        choose(game: "GB Studio DMG", in: app)
        try step("select", showing: app.buttons["library.selectionTags"])
        tap(app.buttons["library.selectionTags"])
        try step("select-tags", showing: row("tagMembership", "Homebrew", in: app))
        tap(row("tagMembership", "Homebrew", in: app))
        tap(app.buttons["tags.done"])

        tap(tile("GB Studio DMG", in: app))
        try step("game-details", showing: app.buttons["game.tagList"])
        tap(app.buttons["game.tagList"])
        tap(app.buttons["tags.new"])
        try nameGroup("To Finish", noun: "tag", in: app)
        try step("game-details-tags", showing: row("tagMembership", "To Finish", in: app))
        tap(app.buttons["tags.done"])
        try step("game-details-two-tags", showing: app.buttons["game.tagList"])
        tap(app.navigationBars.buttons.firstMatch)

        tap(app.buttons["library.viewMenu"])
        try step("more-menu", showing: app.buttons["Select"])
        pick(app.buttons["library.tagFilter"])
        try step("filter", showing: row("tagChoice", "Homebrew", in: app))
        tap(row("tagChoice", "Homebrew", in: app))
        tap(app.buttons["tagFilter.done"])
        let tags = app.buttons["library.tags"]
        try step("one-tag", showing: tags)
        XCTAssertTrue(tile("GB Studio color", in: app).exists)
        XCTAssertFalse(tile("RGBDS DMG", in: app).exists, "a Game without the tag is hidden")
        tap(tags)
        tap(row("tagChoice", "To Finish", in: app))
        try step("filter-two-chosen", showing: app.buttons["tagFilter.clear"])
        tap(app.buttons["tagFilter.done"])
        try step("two-tags", showing: tags)
        XCTAssertFalse(tile("GB Studio color", in: app).exists, "a Game needs every chosen tag")
        search("qqq", in: app)
        try step("no-games-search", showing: app.buttons["library.showAllTags"])
        tap(app.searchFields.buttons["Clear text"])
        leaveSearch(in: app)

        tap(app.buttons["library.addMenu"])
        pick(app.buttons["library.newCollection"])
        try nameCollection("Weekend", in: app)
        try step("empty-collection", showing: app.buttons["library.collection"])
        tap(app.buttons["library.collection"])
        tap(row("collectionChoice", "All Games", in: app))
        if !tags.exists {
            tap(app.buttons["library.viewMenu"])
            pick(app.buttons["library.tagFilter"])
            tap(row("tagChoice", "Homebrew", in: app))
            tap(app.buttons["tagFilter.done"])
        }
        try step("tags-under-collection-bar", showing: tags)

        tap(tags)
        row("tagChoice", "Homebrew", in: app).press(forDuration: 2)
        try step("tag-menu", showing: app.buttons["Rename Tag…"])
        tap(app.buttons["Rename Tag…"])
        let field = app.textFields["tag.name"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        enter(" games to play again with the family next year", into: field)
        try step("rename-tag", showing: app.buttons["tag.saveName"])
        app.buttons["tag.saveName"].tap()
        try step("renamed", showing: row("tagChoice", "family", in: app))
        tap(app.buttons["tagFilter.done"])
        try step("long-tag", showing: tags)

        tap(tags)
        for (index, name) in ["family", "To Finish"].enumerated() {
            row("tagChoice", name, in: app).press(forDuration: 2)
            tap(app.buttons["Delete Tag…"])
            let confirm = app.alerts.buttons["Delete Tag"]
            if index == 0 { try step("delete-tag", showing: confirm) }
            tap(confirm)
            Thread.sleep(forTimeInterval: 1)
        }
        XCTAssertTrue(tags.waitForNonExistence(timeout: 5), "the row goes with the last tag")
        try step("after-delete", showing: app.buttons["library.collection"])
    }

    /// Chooses where an import goes in a large library: the list with its likely match, a search with
    /// and without results, then an existing Game and a new one. It starts from the file the script
    /// keeps out of the library.
    func testImportDestination() throws {
        continueAfterFailure = true
        walkthrough = "import"
        let folder = URL(fileURLWithPath: try settings().roms).appendingPathComponent("unimported")
        let rom = try XCTUnwrap(FileManager.default.contentsOfDirectory(atPath: folder.path).first)
        let app = try launch("import:unimported/\(rom)")
        let destination = app.descendants(matching: .any)["importReview.destination"]
        try step("review", showing: destination)
        tap(destination)
        try step("list", showing: app.staticTexts["Likely Matches"])
        app.swipeUp()
        try step("list-scrolled")

        search("qqq", in: app)
        try step("search-without-results")
        tap(app.buttons["Clear text"])
        search("garden", in: app)
        let game = tile("Midnight Garden", in: app)
        try step("search", showing: game)
        tap(game)
        try step("existing-game-chosen", showing: destination)
        assertRow(destination, reads: ["Add Build to", "Midnight Garden"])

        tap(destination)
        tap(app.buttons["importDestination.newGame"])
        try step("new-game-chosen", showing: destination)
        assertRow(destination, reads: ["Import as", "New Game"])
    }

    /// Checks a row whose title and value VoiceOver reads as one element.
    private func assertRow(_ row: XCUIElement, reads parts: [String]) {
        let text = "\(row.label) \(row.value as? String ?? "")"
        for part in parts { XCTAssertTrue(text.contains(part), "\(text) shows \(part)") }
    }

    /// Saves the message a change shows, which leaves by itself after a few seconds.
    private func notice(in app: XCUIApplication, step name: String) throws {
        let message = app.staticTexts["library.notice"]
        steps += 1
        try expect(message, then: String(format: "%@-%02d-%@", walkthrough, steps, name))
        _ = message.waitForNonExistence(timeout: 10)
    }

    private func tile(_ title: String, in app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", title)).firstMatch
    }

    /// Chooses a tile while selecting. At the largest text its middle can start under the bar, where
    /// a tap misses it.
    private func choose(game title: String, in app: XCUIApplication) {
        let game = tile(title, in: app)
        for _ in 0..<6 where !game.exists || game.frame.midY > app.frame.height * 0.6 {
            app.swipeUp(velocity: .slow)
        }
        tap(game)
        XCTAssertEqual(game.value as? String, "Selected", "\(title) is chosen")
    }

    /// A row of a list, by its identifier and part of its label.
    private func row(_ identifier: String, _ title: String, in app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "identifier == %@ AND label CONTAINS %@", identifier, title)).firstMatch
    }

    private func text(containing text: String, in app: XCUIApplication) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    /// Ends a search that is still open, whose field is named differently across iOS versions.
    private func leaveSearch(in app: XCUIApplication) {
        for name in ["Cancel", "close", "Close"] where app.buttons[name].firstMatch.exists {
            app.buttons[name].firstMatch.tap()
            Thread.sleep(forTimeInterval: 1)
            return
        }
    }

    private func openMenu(ofGame title: String, in app: XCUIApplication) {
        let game = tile(title, in: app)
        scrollTo(game, in: app)
        // A slow simulator can take a short press for a tap, which opens the Game: go back and hold longer.
        let collections = app.buttons["Collections…"]
        for duration in [2.0, 3, 5] {
            game.press(forDuration: duration)
            if collections.waitForExistence(timeout: 5) { break }
            if app.buttons["game.moreMenu"].exists {
                app.navigationBars.buttons.firstMatch.tap()
                _ = app.buttons["library.addMenu"].waitForExistence(timeout: 5)
            }
        }
    }

    private func nameCollection(_ name: String, in app: XCUIApplication, step: String? = nil) throws {
        try nameGroup(name, in: app, step: step)
    }

    /// Names a new collection or tag in its form.
    private func nameGroup(
        _ name: String, noun: String = "collection", in app: XCUIApplication, step: String? = nil
    ) throws {
        let field = app.textFields["\(noun).name"]
        XCTAssertTrue(field.waitForExistence(timeout: 5), "the \(noun)'s name is asked for")
        guard field.exists else { return }
        enter(name, into: field)
        if let step { try self.step(step) }
        app.buttons["\(noun).saveName"].tap()
        XCTAssertTrue(field.waitForNonExistence(timeout: 5), "\(name) is created")
        Thread.sleep(forTimeInterval: 1)
    }

    /// Types and waits for the text to arrive. A slow simulator can show it late, and until then the
    /// button that uses it is off and loses a tap.
    private func enter(_ text: String, into field: XCUIElement) {
        field.typeText(text)
        let arrived = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value ENDSWITH %@", text), object: field
        )
        XCTAssertEqual(XCTWaiter.wait(for: [arrived], timeout: 15), .completed, "\(text) is typed")
    }

    private func search(_ text: String, in app: XCUIApplication) {
        let first = app.searchFields.firstMatch
        XCTAssertTrue(first.waitForExistence(timeout: 5), "search is on screen")
        guard first.exists else { return }
        // A sheet's search field comes after the library's, which it covers.
        let field = app.searchFields.allElementsBoundByIndex.last(where: \.isHittable) ?? first
        field.tap()
        app.typeText(text)
    }

    /// Taps an element once it can be, or records that it never appeared. At large text sizes a
    /// menu or the library can be taller than the screen, so this scrolls down to look for it.
    private func tap(_ element: XCUIElement) {
        let target = element.firstMatch
        for _ in 0..<3 where !target.waitForExistence(timeout: 5) { XCUIApplication().swipeUp() }
        guard target.waitForExistence(timeout: 5) else { return XCTFail("\(element) is on screen") }
        target.tap()
    }

    /// Chooses a menu row and lets the menu close, because a tap during its animation is lost. The
    /// row still being there means that a slow simulator missed the tap, so this taps it again.
    private func pick(_ row: XCUIElement) {
        tap(row)
        if !row.firstMatch.waitForNonExistence(timeout: 5), row.firstMatch.isHittable { row.firstMatch.tap() }
        Thread.sleep(forTimeInterval: 1)
    }

    /// Switches to the grid or the list. The View menu stays open after that, so this closes it by
    /// tapping below it.
    private func choose(layout: String, in app: XCUIApplication) {
        tap(app.buttons["library.viewMenu"])
        let row = app.buttons[layout]
        tap(row)
        Thread.sleep(forTimeInterval: 1)
        if row.exists { app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8)).tap() }
        XCTAssertTrue(row.waitForNonExistence(timeout: 5), "the View menu closes")
        Thread.sleep(forTimeInterval: 1)
    }

    /// Lets the screen settle, then saves it, numbered in the order the walkthrough took it.
    private func step(_ name: String, showing item: XCUIElement? = nil) throws {
        if let item { _ = item.firstMatch.waitForExistence(timeout: 5) }
        Thread.sleep(forTimeInterval: 1.5)
        steps += 1
        try expect(item?.firstMatch ?? XCUIApplication(), then: String(format: "%@-%02d-%@", walkthrough, steps, name))
    }

    /// In landscape the game menu is taller than the screen, and a row below its bottom edge isn't
    /// in the accessibility tree until the menu scrolls to it. This lets the menu finish opening,
    /// then swipes it up from its first row, Resume, until the item can be tapped, opening the menu
    /// again from `button` if it has closed. A failure lists each step and the buttons on screen.
    func scrollMenu(to item: XCUIElement, openedFrom button: XCUIElement, in app: XCUIApplication) {
        func state(_ element: XCUIElement) -> String {
            element.exists ? (element.isHittable ? "shown" : "offscreen") : "missing"
        }
        let resume = app.buttons["Resume"]
        var steps: [String] = []
        for step in 1...4 {
            _ = resume.waitForExistence(timeout: 5)
            Thread.sleep(forTimeInterval: 1)
            steps.append("\(step): item \(state(item)), Resume \(state(resume))")
            if state(item) == "shown" { return }
            if state(resume) == "shown" {
                resume.swipeUp()
            } else if !resume.exists, !item.exists, !app.buttons["Restart"].exists {
                steps.append("reopened")
                button.tap()
            }
        }
        let shown = app.buttons.allElementsBoundByIndex.map(\.label).joined(separator: ", ")
        XCTFail("\(item.description) isn't on screen. Steps: \(steps.joined(separator: "; ")). Buttons: \(shown)")
    }

    func waitForOrientation(in app: XCUIApplication, landscape: Bool) {
        let deadline = Date().addingTimeInterval(10)
        while (app.frame.width > app.frame.height) != landscape, Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
        XCTAssertEqual(app.frame.width > app.frame.height, landscape)
    }

    /// Lets gameplay get past the boot logo or, with a button script, waits until the app reports
    /// the script played (in the menu button's accessibility value, as `ScreenshotScene.readyMessage`
    /// spells it) and then for the shot's wait, so the shot shows the game being played.
    private func waitForPlay(_ menu: XCUIElement, before shot: String) throws {
        let settings = try settings()
        guard settings.input != nil else {
            sleep(4)
            return
        }
        let played = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value == %@", "Screenshot scene ready"), object: menu
        )
        XCTAssertEqual(XCTWaiter().wait(for: [played], timeout: 180), .completed, "the button script plays")
        Thread.sleep(forTimeInterval: settings.waits[shot] ?? 1)
    }

    /// Taps the logo, which opens the same menu with or without a controller connected.
    private func openGameplayMenu(
        scene: String = "play",
        arguments: [String] = [],
        expecting item: String = "Close Game",
        then name: String
    ) throws {
        let settings = try settings()
        let app = try launch("\(scene):\(settings.playROM)", arguments: arguments)
        let menu = app.buttons["Game Menu"]
        XCTAssertTrue(menu.waitForExistence(timeout: 10), "the logo is a menu button")
        // Past the boot logo, so the menu opens over the game's own picture.
        sleep(4)
        menu.tap()
        XCTAssertTrue(app.buttons["Resume"].waitForExistence(timeout: 10), "opening the game menu pauses the game")
        try expect(menuRow(item, in: app), then: name)
    }

    /// A menu row by its title. Its label also reads the subtitle.
    private func menuRow(_ title: String, in app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch
    }

    /// At large text sizes the save profiles start below the screen, and the list doesn't create
    /// a row until it scrolls into view, so the row may not exist until after a swipe. It can also be
    /// above, when the list was left scrolled down.
    func scrollTo(_ element: XCUIElement, in app: XCUIApplication) {
        _ = element.waitForExistence(timeout: 5)
        for _ in 0..<16 where !(element.exists && element.isHittable) {
            app.swipeUp()
        }
        for _ in 0..<20 where !(element.exists && element.isHittable) {
            app.swipeDown()
        }
        XCTAssertTrue(element.exists && element.isHittable, "\(element) is on screen")
    }

    func settings() throws -> Settings {
        let environment = ProcessInfo.processInfo.environment
        guard let roms = environment["SCREENSHOT_ROMS"],
              let output = environment["SCREENSHOT_OUTPUT"],
              let gameROM = environment["SCREENSHOT_GAME_ROM"],
              let playROM = environment["SCREENSHOT_PLAY_ROM"] else {
            throw XCTSkip("Run by Scripts/take-screenshots.sh, which sets the SCREENSHOT_ variables.")
        }
        var waits: [String: Double] = [:]
        for pair in (environment["SCREENSHOT_WAITS"] ?? "").split(separator: " ") {
            let parts = pair.split(separator: "=", maxSplits: 1)
            if parts.count == 2, let seconds = Double(parts[1]) { waits[String(parts[0])] = seconds }
        }
        let input = environment["SCREENSHOT_INPUT"].flatMap { $0.isEmpty ? nil : $0 }
        return Settings(
            roms: roms, output: URL(fileURLWithPath: output, isDirectory: true), gameROM: gameROM, playROM: playROM,
            input: input, waits: waits
        )
    }

    func launch(_ scene: String, arguments: [String] = []) throws -> XCUIApplication {
        XCUIDevice.shared.orientation = .portrait
        let settings = try settings()
        let app = XCUIApplication()
        app.launchArguments = ["-ScreenshotScene", scene, "-ScreenshotROMs", settings.roms] + arguments
        app.launch()
        return app
    }

    /// Waits for an item of the menu just opened, then saves the screen as `<name>.png`.
    func expect(_ item: XCUIElement, then name: String) throws {
        let opened = item.waitForExistence(timeout: 5)
        let output = try settings().output
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        try upright(XCUIScreen.main.screenshot()).write(to: output.appendingPathComponent("\(name).png"))
        XCTAssertTrue(opened, "\(name) opens")
    }

    /// XCTest captures a landscape screen as the portrait display holds it, on its side. App Store
    /// Connect takes a landscape screenshot as a landscape image, so this turns it upright: a
    /// quarter turn counterclockwise when the device's right side is up (landscape left), clockwise
    /// when its left side is.
    private func upright(_ screenshot: XCUIScreenshot) -> Data {
        let turn: CGFloat
        switch XCUIDevice.shared.orientation {
        case .landscapeLeft: turn = .pi / 2
        case .landscapeRight: turn = -.pi / 2
        default: return screenshot.pngRepresentation
        }
        // Core Graphics' y axis points up, so a positive angle turns counterclockwise. Drawn
        // without alpha, since App Store Connect refuses screenshots with transparency.
        guard let image = screenshot.image.cgImage, image.width < image.height,
              let space = image.colorSpace?.model == .rgb ? image.colorSpace : CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                  data: nil, width: image.height, height: image.width, bitsPerComponent: 8, bytesPerRow: 0,
                  space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
              ) else { return screenshot.pngRepresentation }
        context.translateBy(x: turn > 0 ? CGFloat(image.height) : 0, y: turn > 0 ? 0 : CGFloat(image.width))
        context.rotate(by: turn)
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        guard let rotated = context.makeImage(), let png = UIImage(cgImage: rotated).pngData() else {
            return screenshot.pngRepresentation
        }
        return png
    }
}
