import EmulationCore
import EmulatorApplication
import EmulatorDomain
import GameplayInput
import AVFoundation
import GameController
import SwiftUI
import UIKit
import XCTest
@testable import PressAny

/// The game pauses whenever its scene isn't active, and a trip to the background brings it back
/// only as Resume Games says.
@MainActor
final class GameplayLifecycleTests: XCTestCase {
    /// Windows the menu button tests built, kept alive so their buttons stay in a window.
    private var windows: [UIWindow] = []

    func testCameraMenuFollowsTheCartridgeWithoutLoadingTheGameplayView() throws {
        let runtime = LifecycleRuntime()
        let gameplay = GameplayViewController(runtime: runtime, autoResumePolicy: .always)
        XCTAssertFalse(gameplay.prepareGameMenu().allMenus.contains { $0.title == "Game Boy Camera" })
        XCTAssertFalse(gameplay.isViewLoaded)
        runtime.cameraAvailable = true
        let camera = try XCTUnwrap(gameplay.prepareGameMenu().allMenus.first { $0.title == "Game Boy Camera" })
        XCTAssertEqual(camera.subtitle, "Rear Camera", "the rear camera is the default")
        XCTAssertEqual(camera.children.map(\.title), ["Rear Camera", "Front Camera", "Off"])
        XCTAssertFalse(gameplay.isViewLoaded)
        let front = GameplayViewController(runtime: runtime, autoResumePolicy: .always, camera: .front)
        XCTAssertEqual(front.prepareGameMenu().allMenus.first { $0.title == "Game Boy Camera" }?.subtitle, "Front Camera")
    }

    func testSunlightIsInTheMenuOfGamesThatSenseItAndKeepsTheLastLevel() throws {
        let key = GameplayViewController.sunlightKey, stored = UserDefaults.standard.object(forKey: key)
        defer { UserDefaults.standard.set(stored, forKey: key) }
        UserDefaults.standard.removeObject(forKey: key)
        func open(_ runtime: LifecycleRuntime) -> GameplayViewController {
            let gameplay = GameplayViewController(runtime: runtime, autoResumePolicy: .always)
            gameplay.loadViewIfNeeded()
            return gameplay
        }
        func menu(_ gameplay: GameplayViewController) -> UIMenu? {
            gameplay.prepareGameMenu().allMenus.first { $0.title == "Sunlight" }
        }
        let without = LifecycleRuntime()
        XCTAssertNil(menu(open(without)))
        XCTAssertNil(without.sunlight)

        let runtime = LifecycleRuntime()
        runtime.lightSensorAvailable = true
        let gameplay = open(runtime)
        XCTAssertEqual(runtime.sunlight, .defaultValue)
        let sunlight = try XCTUnwrap(menu(gameplay))
        XCTAssertEqual(sunlight.subtitle, "50%")
        XCTAssertEqual(sunlight.children.count, 11)
        XCTAssertEqual(sunlight.children.first?.title, "Full Sun")
        XCTAssertEqual(sunlight.children.last?.title, "Dark")
        gameplay.chooseSunlight(Sunlight(level: 10))
        XCTAssertEqual(runtime.sunlight, Sunlight(level: 10))
        XCTAssertEqual(menu(gameplay)?.subtitle, "Full Sun")

        let next = LifecycleRuntime()
        next.lightSensorAvailable = true
        _ = open(next)
        XCTAssertEqual(next.sunlight, Sunlight(level: 10))
    }

    func testACameraCartridgeAsksForItsCameraWhenItOpens() async throws {
        let cases: [(GameBoyCamera, Bool, GameplayCameraPosition?)] = [
            (.rear, true, .rear), (.front, true, .front), (.off, true, nil), (.rear, false, nil),
        ]
        for (choice, cartridgeHasCamera, expected) in cases {
            let runtime = LifecycleRuntime()
            runtime.cameraAvailable = cartridgeHasCamera
            let source = LaunchCameraSource()
            let gameplay = GameplayViewController(
                runtime: runtime, autoResumePolicy: .always,
                controllerMonitor: PhysicalControllerMonitor(connectedControllers: { [] }),
                camera: choice, cameraSource: source
            )
            gameplay.loadViewIfNeeded()
            if expected != nil {
                let deadline = ContinuousClock.now.advanced(by: .seconds(2))
                while source.starts.isEmpty, ContinuousClock.now < deadline {
                    try await Task.sleep(for: .milliseconds(1))
                }
            }
            XCTAssertEqual(source.requests, expected == nil ? 0 : 1, "\(choice), camera cartridge: \(cartridgeHasCamera)")
            XCTAssertEqual(source.starts, expected.map { [$0] } ?? [], "\(choice), camera cartridge: \(cartridgeHasCamera)")
        }
    }

    func testTheGameMenuCameraLastsForTheSessionUntilSettingsChangeIt() {
        let runtime = LifecycleRuntime()
        runtime.cameraAvailable = true
        let gameplay = GameplayViewController(
            runtime: runtime, autoResumePolicy: .always, camera: .rear, cameraSource: LaunchCameraSource()
        )
        func shown() -> String? {
            gameplay.prepareGameMenu().allMenus.first { $0.title == "Game Boy Camera" }?.subtitle
        }
        gameplay.chooseCamera(.off)
        XCTAssertEqual(shown(), "Off")
        gameplay.applyCameraSetting(.rear)
        XCTAssertEqual(shown(), "Off", "an update repeating the setting keeps the menu's choice")
        gameplay.applyCameraSetting(.front)
        XCTAssertEqual(shown(), "Front Camera", "a change in Settings applies at once")
    }

    func testTheGameMenuButtonAsksForAFixedOrderSoCloseGameNeverMoves() {
        // The menu opens upward from the bottom of the screen; left to the system it is reversed there.
        let button = GameMenuButton(menu: UIMenu(children: []))
        XCTAssertEqual(button.preferredMenuElementOrder, .fixed)
        XCTAssertTrue(button.showsMenuAsPrimaryAction)
    }

    func testTheGameMenuIsCompleteBeforeItOpensInsteadOfFillingInAfterwards() throws {
        let (gameplay, _, _) = makeGameplay()
        gameplay.view.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        gameplay.view.layoutIfNeeded()
        let button = try XCTUnwrap(gameplay.view.subviews.compactMap { $0 as? GameMenuButton }.first)
        let interaction = try XCTUnwrap(button.contextMenuInteraction)
        XCTAssertTrue(button.menu?.children.first is UIDeferredMenuElement, "the fallback until the menu is about to open")
        _ = button.contextMenuInteraction(interaction, configurationForMenuAtLocation: .zero)
        let children = try XCTUnwrap(button.menu?.children)
        XCTAssertFalse(children.contains { $0 is UIDeferredMenuElement })
        XCTAssertTrue(children.contains { ($0 as? UIMenu)?.children.contains { ($0 as? UIAction)?.title == "Close Game" } == true })
    }

    func testLandscapeMenuWordmarkFitsInsideTheNarrowerButton() throws {
        for style in TouchControlStyle.allCases {
            let layout = TouchControlLayout.make(style, width: 874, height: 402,
                                                safeBottom: 21, safeLeft: 62, safeRight: 62, scaling: .fill)
            let area = try XCTUnwrap(layout.menuAreas.first)
            let button = GameMenuButton(menu: UIMenu(children: []))
            button.frame = CGRect(x: area.x, y: area.y, width: area.width, height: area.height)
            button.configureWordmark(palette: .classic)
            button.layoutIfNeeded()
            let image = try XCTUnwrap(button.subviews.compactMap { ($0 as? UIImageView)?.image }.first)
            XCTAssertGreaterThan(image.size.width, 0)
            // The recessed image includes two points of canvas beyond its fitted lettering.
            XCTAssertLessThanOrEqual(image.size.width, button.bounds.width - 14 + 1)
        }
    }

    func testCloseGameWaitsForTheMenuDismissalAnimationToFinish() throws {
        let (gameplay, runtime, _) = makeGameplay()
        var closes = 0
        gameplay.onClose = { closes += 1 }
        let (button, interaction, configuration) = try showMenu(in: gameplay)
        let animator = MenuDismissalAnimator()
        button.contextMenuInteraction(interaction, willEndFor: configuration, animator: animator)

        try selectMenuAction("Close Game", in: gameplay)
        XCTAssertEqual(runtime.stops, 0)
        XCTAssertEqual(closes, 0, "the gameplay screen must stay while the menu animates back to its button")
        animator.complete()
        XCTAssertEqual(runtime.stops, 1)
        XCTAssertEqual(closes, 1)
    }

    func testAddToLibraryWaitsForTheMenuDismissalAnimationToFinish() throws {
        let (gameplay, runtime, _) = makeGameplay()
        var additions = 0
        gameplay.onAddToLibrary = { additions += 1 }
        let (button, interaction, configuration) = try showMenu(in: gameplay)

        try selectMenuAction("Add to Library…", in: gameplay)
        XCTAssertEqual(runtime.stops, 0)
        XCTAssertEqual(additions, 0)
        let animator = MenuDismissalAnimator()
        button.contextMenuInteraction(interaction, willEndFor: configuration, animator: animator)
        XCTAssertEqual(additions, 0, "willEnd is the start of dismissal, not its completion")
        animator.complete()
        XCTAssertEqual(runtime.stops, 1)
        XCTAssertEqual(additions, 1)
    }

    func testCloseGameFinishesWhenTheMenuDismissesWithoutAnimation() throws {
        let (gameplay, runtime, _) = makeGameplay()
        var closes = 0
        gameplay.onClose = { closes += 1 }
        let (button, interaction, configuration) = try showMenu(in: gameplay)

        try selectMenuAction("Close Game", in: gameplay)
        XCTAssertEqual(runtime.stops, 0)
        XCTAssertEqual(closes, 0)
        button.contextMenuInteraction(interaction, willEndFor: configuration, animator: nil)
        XCTAssertEqual(runtime.stops, 1)
        XCTAssertEqual(closes, 1)
    }

    /// Twice on iOS 27.2, Close Game after a file shared from Files was imported over the game
    /// crashed inside the menu's morph back to its button. A choice made in the menu waits even
    /// when the button never recorded its menu opening.
    func testCloseGameFromTheMenuWaitsEvenWhenTheButtonMissedItsMenuOpening() throws {
        let (gameplay, runtime, _) = makeGameplay()
        var closes = 0
        gameplay.onClose = { closes += 1 }
        gameplay.view.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        gameplay.view.layoutIfNeeded()
        let button = try XCTUnwrap(gameplay.view.subviews.compactMap { $0 as? GameMenuButton }.first)
        let interaction = try XCTUnwrap(button.contextMenuInteraction)
        let configuration = UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { _ in UIMenu(children: []) }

        try selectMenuAction("Close Game", in: gameplay)
        XCTAssertEqual(runtime.stops, 0)
        XCTAssertEqual(closes, 0, "the button must still be there for the menu to morph back into")
        let animator = MenuDismissalAnimator()
        button.contextMenuInteraction(interaction, willEndFor: configuration, animator: animator)
        XCTAssertEqual(closes, 0)
        animator.complete()
        XCTAssertEqual(runtime.stops, 1)
        XCTAssertEqual(closes, 1)
    }

    func testCloseGameFromTheMenuClosesAfterASecondWhenNoDismissalIsReported() throws {
        let (gameplay, runtime, _) = makeGameplay()
        let closed = expectation(description: "closed")
        gameplay.onClose = { closed.fulfill() }

        try selectMenuAction("Close Game", in: gameplay)
        XCTAssertEqual(runtime.stops, 0)
        wait(for: [closed], timeout: 3)
        XCTAssertEqual(runtime.stops, 1)
    }

    /// Issue #199: on iOS 27.2 the menu's morph back into its button crashed inside UIKit when an
    /// item was chosen. The morph reads the button as it was when the menu opened, so a layout
    /// change that arrives while the menu is open or closing, such as a rotation, a safe-area
    /// change or a controller connecting, waits until the menu has closed.
    func testTheMenuButtonHoldsItsPlaceWhileItsMenuIsOpenOrClosing() throws {
        let (gameplay, _, _) = makeGameplay()
        let (button, interaction, configuration) = try showMenu(in: gameplay)
        let portrait = button.frame
        XCTAssertFalse(button.isHidden)
        XCTAssertTrue(button.isMenuActive)

        gameplay.view.frame = CGRect(x: 0, y: 0, width: 844, height: 390)
        gameplay.view.layoutIfNeeded()
        XCTAssertEqual(button.frame, portrait, "the button holds still under an open menu")
        XCTAssertFalse(button.isHidden)

        let animator = MenuDismissalAnimator()
        button.contextMenuInteraction(interaction, willEndFor: configuration, animator: animator)
        XCTAssertTrue(button.isMenuActive)
        XCTAssertEqual(button.frame, portrait, "and while the menu morphs back into it")

        animator.complete()
        XCTAssertFalse(button.isMenuActive)
        let landscape = try menuButtonFrame(width: 844, height: 390)
        XCTAssertEqual(button.frame, landscape, "the waiting layout applies once the menu has closed")
        XCTAssertNotEqual(landscape, portrait)

        // With the menu closed, layout changes apply at once again.
        gameplay.view.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        gameplay.view.layoutIfNeeded()
        XCTAssertEqual(button.frame, portrait)
    }

    /// Start Recording is chosen in the menu, so the recording appears while the menu closes into
    /// the logo, which can't move then. The logo keeps its wordmark and size until the menu has
    /// closed, then grows into the recording in one animated move rather than showing it squeezed
    /// and jumping wider.
    func testAnActivityStartedFromTheMenuWaitsForItToCloseThenGrowsInOneMove() throws {
        let (button, interaction, configuration) = menuButtonInAWindow(palette: .classic)
        let small = button.frame
        let wide = CGRect(x: small.minX - 30, y: small.minY, width: small.width + 60, height: small.height)
        let recording = GameMenuActivity(kind: .recording, text: "0:00", shortText: "0:00", spokenText: "Recording, 0:00")
        button.contextMenuInteraction(interaction, willDisplayMenuFor: configuration, animator: nil)
        let animator = MenuDismissalAnimator()
        button.contextMenuInteraction(interaction, willEndFor: configuration, animator: animator)

        button.show(recording) { button.place(in: wide) }
        XCTAssertNil(button.activity, "the wordmark stays while the menu closes into it")
        XCTAssertEqual(button.frame, small)

        animator.complete()
        XCTAssertEqual(button.activity, recording)
        XCTAssertEqual(button.frame, wide)
        XCTAssertTrue(button.layer.animationKeys()?.contains { $0.hasPrefix("bounds") || $0 == "position" } == true,
            "the capsule grows rather than jumping")
    }

    func testTheMenuButtonKeepsItsLookWhileItsMenuIsOpenAndHidesOnlyAfterItCloses() throws {
        let button = GameMenuButton(menu: UIMenu(children: []))
        button.place(in: CGRect(x: 10, y: 20, width: 180, height: 44))
        button.configureWordmark(palette: .classic)
        button.layoutIfNeeded()
        // Only the button's own delegate callbacks are exercised, so any interaction will do.
        let interaction = button.contextMenuInteraction ?? UIContextMenuInteraction(delegate: button)
        let configuration = UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { _ in UIMenu(children: []) }
        button.contextMenuInteraction(interaction, willDisplayMenuFor: configuration, animator: nil)

        button.place(in: nil)
        button.configureWordmark(palette: nil)
        XCTAssertFalse(button.isHidden, "a layout with no area for the button waits for its menu")
        let wordmark = try XCTUnwrap(button.subviews.compactMap { $0 as? UIImageView }.first)
        XCTAssertFalse(wordmark.isHidden, "and so does a palette change")

        button.contextMenuInteraction(interaction, willEndFor: configuration, animator: nil)
        XCTAssertTrue(button.isHidden)
        XCTAssertTrue(wordmark.isHidden)
    }

    /// Issue #199: the menu closes into a capsule of the logo button on a clear background, rather
    /// than the shape the system derives, which is what crashed inside iOS 27.2.
    func testTheLogoButtonClosesItsMenuIntoACapsuleOfItself() throws {
        let (button, interaction, configuration) = menuButtonInAWindow(palette: .classic)

        let preview = try XCTUnwrap(
            button.contextMenuInteraction(interaction, previewForDismissingMenuWithConfiguration: configuration)
        )

        XCTAssertTrue(preview.view === button)
        XCTAssertEqual(preview.parameters.backgroundColor, .clear)
        let path = try XCTUnwrap(preview.parameters.visiblePath)
        XCTAssertEqual(path.bounds, button.bounds)
        XCTAssertTrue(path.contains(CGPoint(x: button.bounds.midX, y: button.bounds.midY)))
        XCTAssertFalse(path.contains(CGPoint(x: 0.5, y: 0.5)), "the corners are rounded off")
    }

    func testAButtonWithNothingToLandOnClosesItsMenuWithTheDefaultAnimation() {
        func preview(_ prepare: (GameMenuButton) -> Void, palette: ControllerPalette? = .classic) -> UITargetedPreview? {
            let (button, interaction, configuration) = menuButtonInAWindow(palette: palette)
            prepare(button)
            return button.contextMenuInteraction(interaction, previewForDismissingMenuWithConfiguration: configuration)
        }

        XCTAssertNil(preview({ $0.isHidden = true }), "hidden")
        XCTAssertNil(preview({ $0.alpha = 0 }), "clear")
        XCTAssertNil(preview({ $0.frame = CGRect(x: 2_000, y: 2_000, width: 180, height: 44) }), "off screen")
        XCTAssertNil(preview({ $0.removeFromSuperview() }), "out of its window")
        XCTAssertNil(preview({ _ in }, palette: nil), "the clear game-picture target is not a capsule")
    }

    /// A Focus or shortcut can switch Reduce Motion or Reduce Transparency while the menu is open.
    /// The button only logs it, and holds its place and its menu.
    func testADisplaySettingChangingUnderAnOpenMenuLeavesTheButtonAlone() {
        let (button, interaction, configuration) = menuButtonInAWindow(palette: .classic)
        button.contextMenuInteraction(interaction, willDisplayMenuFor: configuration, animator: nil)
        let frame = button.frame

        NotificationCenter.default.post(name: UIAccessibility.reduceMotionStatusDidChangeNotification, object: nil)
        NotificationCenter.default.post(name: UIAccessibility.reduceTransparencyStatusDidChangeNotification, object: nil)

        XCTAssertTrue(button.isMenuActive)
        XCTAssertEqual(button.frame, frame)
        XCTAssertFalse(button.isHidden)
    }

    /// A logo button, or the clear game-picture target for a nil `palette`, placed inside a window.
    private func menuButtonInAWindow(palette: ControllerPalette?)
        -> (GameMenuButton, UIContextMenuInteraction, UIContextMenuConfiguration) {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        let button = GameMenuButton(menu: UIMenu(children: []))
        window.addSubview(button)
        button.place(in: CGRect(x: 10, y: 20, width: 180, height: 44))
        button.configureWordmark(palette: palette)
        button.layoutIfNeeded()
        let interaction = button.contextMenuInteraction ?? UIContextMenuInteraction(delegate: button)
        let configuration = UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { _ in UIMenu(children: []) }
        windows.append(window)
        return (button, interaction, configuration)
    }

    /// Where the logo's menu button lands on a freshly laid-out gameplay screen of this size.
    private func menuButtonFrame(width: CGFloat, height: CGFloat) throws -> CGRect {
        let (gameplay, _, _) = makeGameplay()
        gameplay.view.frame = CGRect(x: 0, y: 0, width: width, height: height)
        gameplay.view.layoutIfNeeded()
        return try XCTUnwrap(gameplay.view.subviews.compactMap { $0 as? GameMenuButton }.first).frame
    }

    func testCloseGameWithoutAnOpenMenuSavesAndClosesImmediately() {
        let (gameplay, runtime, _) = makeGameplay()
        var closes = 0
        gameplay.onClose = { closes += 1 }
        gameplay.requestClose()
        XCTAssertEqual(runtime.stops, 1)
        XCTAssertEqual(closes, 1)
    }

    private func showMenu(in gameplay: GameplayViewController) throws
        -> (GameMenuButton, UIContextMenuInteraction, UIContextMenuConfiguration) {
        gameplay.view.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        gameplay.view.layoutIfNeeded()
        let button = try XCTUnwrap(gameplay.view.subviews.compactMap { $0 as? GameMenuButton }.first)
        let interaction = try XCTUnwrap(button.contextMenuInteraction)
        let configuration = UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { _ in UIMenu(children: []) }
        button.contextMenuInteraction(interaction, willDisplayMenuFor: configuration, animator: nil)
        return (button, interaction, configuration)
    }

    private func selectMenuAction(_ title: String, in gameplay: GameplayViewController) throws {
        let action = try XCTUnwrap(gameplay.prepareGameMenu().allActions.first { $0.title == title })
        let trigger = UIButton(type: .system)
        trigger.addAction(action, for: .touchUpInside)
        trigger.sendActions(for: .touchUpInside)
    }

    func testLoadingAStateWhilePausedShowsTheLoadedStatesPicture() throws {
        let runtime = StateMenuRuntime()
        let gameplay = GameplayViewController(runtime: runtime, autoResumePolicy: .always)
        gameplay.loadViewIfNeeded()
        gameplay.saveStateSlots = .three
        try selectMenuAction("Load Slot 2", in: gameplay)
        let before = try XCTUnwrap(runtime.refreshesBeforeLoad, "the slot's state loads")
        XCTAssertGreaterThan(runtime.pictureRefreshes, before, "the picture is drawn again after the load, not before it")
    }

    private func openGame(at state: ChosenState, in runtime: StateMenuRuntime) -> GameplayViewController {
        let gameplay = GameplayViewController(
            runtime: runtime, autoResumePolicy: .always, launchMessage: "Your progress moved over.",
            controllerMonitor: PhysicalControllerMonitor(connectedControllers: { [] })
        )
        gameplay.launchState = state
        gameplay.loadViewIfNeeded()
        return gameplay
    }

    func testAGameOpenedAtAStateLoadsItBeforeTheFirstFrameAndUndoGoesBack() throws {
        let runtime = StateMenuRuntime()
        let state = try XCTUnwrap(runtime.saveStates().first)
        let gameplay = openGame(at: ChosenState(state: state), in: runtime)
        defer { gameplay.sceneWillDeactivate() }
        XCTAssertEqual(runtime.loaded, state)
        XCTAssertEqual(runtime.framesBeforeLoad, 0)
        XCTAssertTrue(gameplay.isRunningFrames)
        XCTAssertFalse(gameplay.isShowingPaused)
        let notice = try XCTUnwrap(gameplay.noticeText)
        XCTAssertTrue(notice.hasPrefix("State loaded. Your progress moved over."), notice)
        try XCTUnwrap(gameplay.undoLoadedState)()
        XCTAssertEqual(runtime.undid, 1)
    }

    func testAGameOpenedAtAnOlderStateKeepsTheNewerSaveWithoutAskingAgain() throws {
        let runtime = StateMenuRuntime()
        runtime.rollsBackSave = true
        let state = try XCTUnwrap(runtime.saveStates().first)
        let gameplay = openGame(at: ChosenState(state: state, replacesNewerSave: true), in: runtime)
        defer { gameplay.sceneWillDeactivate() }
        XCTAssertEqual(runtime.loadedKeepingCopy, state)
        XCTAssertTrue(gameplay.isRunningFrames)
        XCTAssertNotNil(gameplay.undoLoadedState)
    }

    func testAGameOpenedAtAStateItHasNotAskedAboutAsksBeforeTakingTheSaveBack() throws {
        let runtime = StateMenuRuntime()
        runtime.rollsBackSave = true
        let gameplay = openGame(at: ChosenState(state: try XCTUnwrap(runtime.saveStates().first)), in: runtime)
        XCTAssertFalse(gameplay.isRunningFrames)
        XCTAssertNil(runtime.loaded)
        XCTAssertNil(runtime.loadedKeepingCopy)

        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = gameplay
        window.makeKeyAndVisible()
        defer {
            gameplay.sceneWillDeactivate()
            window.isHidden = true
        }
        let deadline = Date().addingTimeInterval(5)
        while gameplay.presentedViewController == nil, Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
        let alert = try XCTUnwrap(gameplay.presentedViewController as? UIAlertController)
        XCTAssertEqual(alert.title, "Load an Older State?")
        XCTAssertFalse(gameplay.isRunningFrames)
    }

    func testStatesListCallsTimedStatesAutoStatesAndKeepsTheirNote() throws {
        let gameplay = GameplayViewController(runtime: StateMenuRuntime(), autoResumePolicy: .always)
        let timed = try XCTUnwrap(gameplay.prepareGameMenu().allActions.first { $0.title == "Auto State" })
        XCTAssertTrue(timed.subtitle?.hasPrefix("Pinned · Timed · ") == true)
    }

    func testSlotsMenuIsOptInAndEmptyLoadIsDisabled() throws {
        let runtime = StateMenuRuntime()
        let gameplay = GameplayViewController(runtime: runtime, autoResumePolicy: .always)
        var items = gameplay.prepareGameMenu()
        XCTAssertFalse(items.allMenus.contains { $0.title == "Slots" })
        gameplay.saveStateSlots = .three
        items = gameplay.prepareGameMenu()
        let slots = try XCTUnwrap(items.allMenus.first { $0.title == "Slots" })
        XCTAssertEqual(slots.children.map(\.title), ["Slot 1", "Slot 2", "Slot 3"])
        let empty = try XCTUnwrap(slots.children.first as? UIMenu)
        XCTAssertEqual(empty.subtitle, "Empty")
        XCTAssertFalse(try XCTUnwrap(empty.children.allActions.first { $0.title == "Save to Slot 1" }).attributes.contains(.disabled))
        XCTAssertTrue(try XCTUnwrap(empty.children.allActions.first { $0.title == "Load Slot 1" }).attributes.contains(.disabled))
        let occupied = try XCTUnwrap(slots.children[1] as? UIMenu)
        XCTAssertNotEqual(occupied.subtitle, "Empty")
        XCTAssertFalse(try XCTUnwrap(occupied.children.allActions.first { $0.title == "Load Slot 2" }).attributes.contains(.disabled))
        XCTAssertNotNil(occupied.image)
        XCTAssertFalse(items.allActions.contains { $0.title == "Slot 2" }, "a configured slot does not repeat below the submenu")
        XCTAssertTrue(items.allActions.contains { $0.title == "Slot 5" }, "slots above the count remain loadable")
        let states = try XCTUnwrap(items.allMenus.first { $0.title == "States" })
        let saves = try XCTUnwrap(states.children.first as? UIMenu)
        XCTAssertEqual(saves.children.map(\.title), ["Save New State", "Slots"])
        gameplay.saveStateSlots = .five
        XCTAssertFalse(gameplay.prepareGameMenu().allActions.contains { $0.title == "Slot 5" })
        gameplay.saveStateSlots = .off
        XCTAssertTrue(gameplay.prepareGameMenu().allActions.contains { $0.title == "Slot 2" })
        let pinned = try XCTUnwrap(gameplay.prepareGameMenu().allActions.first { $0.title == "Pinned manual" })
        XCTAssertTrue(pinned.subtitle?.hasPrefix("Pinned · ") == true)
    }

    func testAGameBoyAdvanceGameHasItsControlsAndMenu() throws {
        let gameplay = GameplayViewController(
            runtime: LifecycleRuntime(), autoResumePolicy: .always, saveStateSlots: .three, console: .gameBoyAdvance
        )
        gameplay.onAddToLibrary = {}
        gameplay.view.frame = CGRect(x: 0, y: 0, width: 393, height: 852)
        gameplay.view.layoutIfNeeded()
        XCTAssertEqual(gameplay.gamePictureFrame.width / gameplay.gamePictureFrame.height, 1.5, accuracy: 0.001)
        XCTAssertNotNil(gameplay.touchControlLayout.l)
        gameplay.sendTouchInput(.init(l: true, r: true))
        XCTAssertEqual(gameplay.heldInput, .init(l: true, r: true))

        let items = gameplay.prepareGameMenu()
        XCTAssertEqual(items.menuRows.first?.title, "Add to Library…")
        let link = try XCTUnwrap(items.first { $0.title == "Link Cable" } as? UIAction)
        XCTAssertTrue(link.attributes.contains(.disabled))
    }

    func testTheGameMenuKeepsToItsRows() {
        XCTAssertEqual(menuRows(), ["States", "Cheats", "Speed", "Capture", "Link Cable", "Settings"])
        XCTAssertEqual(menuRows(console: .gameBoyAdvance), menuRows(), "every console has the same rows")
        XCTAssertEqual(menuRows(quickPlay: true), ["Add to Library…", "Speed", "Capture", "Link Cable", "Settings"])
        XCTAssertEqual(menuRows(lightSensor: true).first, "Sunlight")
    }

    func testTheGameMenuNeverGrowsPastSixRowsAndOneForTheCartridge() {
        for console in [TouchConsole.gameBoy, .gameBoyAdvance] {
            for ownsPlus in [true, false] {
                for quickPlay in [true, false] {
                    for lightSensor in [true, false] {
                        let rows = menuRows(console: console, ownsPlus: ownsPlus, quickPlay: quickPlay, lightSensor: lightSensor)
                        XCTAssertLessThanOrEqual(rows.count, lightSensor ? 7 : 6, "put the new feature inside a row: \(rows)")
                    }
                }
            }
        }
    }

    func testTheButtonsThatLeaveComeLastAndBeforeTheListInLandscape() {
        func buttonRows(_ gameplay: GameplayViewController) -> [Int: [String]] {
            var rows: [Int: [String]] = [:]
            for (index, element) in gameplay.prepareGameMenu().enumerated() {
                guard let menu = element as? UIMenu, menu.preferredElementSize == .medium else { continue }
                rows[index] = menu.children.map(\.title)
            }
            return rows
        }
        let (gameplay, _, _) = makeGameplay()
        let quick = ["2× Speed", "Quick Save", "Quick Load"], exits = ["Close Game", "Restart", "Resume"]
        gameplay.traitOverrides.verticalSizeClass = .regular
        XCTAssertEqual(buttonRows(gameplay), [0: quick, gameplay.prepareGameMenu().count - 1: exits])
        gameplay.traitOverrides.verticalSizeClass = .compact
        XCTAssertEqual(buttonRows(gameplay), [0: quick, 1: exits])
    }

    func testQuickSavePlaysOnOnceTheStateIsKept() throws {
        let runtime = StateMenuRuntime()
        let gameplay = GameplayViewController(
            runtime: runtime, autoResumePolicy: .always, controllerMonitor: PhysicalControllerMonitor(connectedControllers: { [] })
        )
        gameplay.loadViewIfNeeded()
        runtime.refusesQuickSave = true
        try selectMenuAction("Quick Save", in: gameplay)
        XCTAssertFalse(gameplay.isRunningFrames, "a save that failed leaves the game where it was")
        runtime.refusesQuickSave = false
        try selectMenuAction("Quick Save", in: gameplay)
        XCTAssertNotNil(runtime.quick)
        XCTAssertTrue(gameplay.isRunningFrames)
        XCTAssertFalse(gameplay.isShowingPaused)
    }

    /// The titles between the rows of buttons, for a game that offers everything it can.
    private func menuRows(
        console: TouchConsole = .gameBoy, ownsPlus: Bool = true, quickPlay: Bool = false, lightSensor: Bool = false
    ) -> [String] {
        let runtime: LifecycleRuntime = quickPlay ? LifecycleRuntime() : StateMenuRuntime()
        runtime.printerAvailable = console == .gameBoy
        runtime.lightSensorAvailable = lightSensor
        let gameplay = GameplayViewController(
            runtime: runtime, autoResumePolicy: .always, saveStateSlots: .three, console: console
        )
        gameplay.plus = .fixed(ownsPlus: ownsPlus)
        gameplay.onOpenSettings = {}
        gameplay.onCustomLayoutsChange = { _ in }
        if quickPlay {
            gameplay.onAddToLibrary = {}
        } else {
            gameplay.onOpenCheats = {}
            gameplay.linkCable = .unplugged(.init(makePicker: { _ in AnyView(EmptyView()) }, link: { _, _ in throw CancellationError() }))
        }
        return gameplay.prepareGameMenu().menuRows.map(\.title)
    }

    func testQuickPlayMenuOpensWithButtonsThenAddToLibrary() throws {
        let (gameplay, _, _) = makeGameplay()
        gameplay.onAddToLibrary = {}
        let items = gameplay.prepareGameMenu()
        let row = try XCTUnwrap(items.first as? UIMenu)
        XCTAssertEqual(row.children.map(\.title), ["2× Speed", "Quick Save", "Quick Load"])
        for title in ["Quick Save", "Quick Load"] {
            let action = try XCTUnwrap(items.allActions.first { $0.title == title })
            XCTAssertTrue(action.attributes.contains(.disabled), "\(title) needs a library game")
        }
        let add = try XCTUnwrap(items.dropFirst().first as? UIAction)
        XCTAssertEqual(add.title, "Add to Library…")
        XCTAssertFalse(add.attributes.contains(.disabled))
        XCTAssertEqual(add.subtitle, "To use states and cheats")
    }

    func testGameMenuOffersCheatsAfterStatesInTheLibraryOnly() throws {
        let library = GameplayViewController(runtime: StateMenuRuntime(), autoResumePolicy: .always)
        library.onOpenCheats = {}
        let items = library.prepareGameMenu()
        let states = try XCTUnwrap(items.firstIndex { $0.title == "States" })
        XCTAssertEqual(items[states + 1].title, "Cheats")
        let cheats = try XCTUnwrap(items[states + 1] as? UIAction)
        XCTAssertFalse(cheats.attributes.contains(.disabled))

        let quickPlay = GameplayViewController(runtime: LifecycleRuntime(), autoResumePolicy: .always)
        quickPlay.onAddToLibrary = {}
        XCTAssertFalse(quickPlay.prepareGameMenu().contains { ["States", "Cheats"].contains($0.title) })
    }

    func testCaptureMenuOffersRecordingOnlyWhereRecordingsAreKept() {
        let (without, _, _) = makeGameplay()
        XCTAssertFalse(without.prepareGameMenu().allActions.contains { $0.title == "Start Recording" })

        let gameplay = GameplayViewController(
            runtime: LifecycleRuntime(), autoResumePolicy: .always,
            controllerMonitor: PhysicalControllerMonitor(connectedControllers: { [] })
        )
        gameplay.recordings = GameplayRecordings(
            destination: .init(
                fileURL: { id, _ in FileManager.default.temporaryDirectory.appendingPathComponent("\(id.uuidString).recording") },
                keep: { _, _, _ in }, discard: { _ in }, keptMessage: "Kept"
            ),
            sampleRate: 48_000
        )
        gameplay.loadViewIfNeeded()
        let titles = gameplay.prepareGameMenu().allActions.map(\.title)
        XCTAssertTrue(titles.contains("Start Recording"))
        XCTAssertTrue(titles.contains("Start Recording from Earlier"))
        XCTAssertFalse(titles.contains("Stop Recording"))
    }

    func testARecordingLeftOpenWhenTheAppEndedShowsAsRecordingWithItsTimeSoFar() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).recording")
        defer { try? FileManager.default.removeItem(at: url) }
        let (gameplay, recordings) = try gameplayCarryingOnARecording(at: url)
        gameplay.loadViewIfNeeded()

        let titles = gameplay.prepareGameMenu().allActions.map(\.title)
        XCTAssertFalse(titles.contains("Start Recording"))
        let stop = try XCTUnwrap(gameplay.prepareGameMenu().allActions.first { $0.title == "Stop Recording" })
        XCTAssertEqual(stop.subtitle, "0:02", "the time counts on from what the file holds")
        recordings.finish()
    }

    func testTheLogoShowsARecordingWithAStopButtonThatEndsItWithoutTheMenu() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).recording")
        defer { try? FileManager.default.removeItem(at: url) }
        let (gameplay, recordings) = try gameplayCarryingOnARecording(at: url)
        defer { recordings.finish() }
        gameplay.view.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        gameplay.view.layoutIfNeeded()
        let logo = try XCTUnwrap(gameplay.view.subviews.compactMap { $0 as? GameMenuButton }.first)
        let stop = try XCTUnwrap(gameplay.view.subviews.compactMap { $0 as? GameMenuActivityActionButton }.first)

        XCTAssertEqual(logo.activity, GameMenuActivity(kind: .recording, text: "0:02", shortText: "0:02", spokenText: "Recording, 0:02"))
        XCTAssertEqual(logo.accessibilityLabel, "Game Menu")
        XCTAssertEqual(logo.accessibilityValue, "Recording, 0:02")
        XCTAssertFalse(stop.isHidden)
        XCTAssertEqual(stop.accessibilityLabel, "Stop Recording")
        XCTAssertTrue(logo.frame.contains(stop.frame), "Stop sits on the capsule's end")
        XCTAssertFalse(logo.isMenuPresented)

        stop.sendActions(for: .touchUpInside)
        XCTAssertNil(logo.activity, "the wordmark comes back")
        XCTAssertNil(logo.accessibilityValue)
        XCTAssertTrue(stop.isHidden)
        XCTAssertFalse(logo.isMenuPresented, "Stop never opens the menu")
        let started = expectation(description: "the recording stops")
        func check() {
            if gameplay.prepareGameMenu().allActions.contains(where: { $0.title == "Start Recording" }) {
                started.fulfill()
            } else {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { check() }
            }
        }
        check()
        wait(for: [started], timeout: 5)
    }

    func testInLandscapeTheLogoGrowsForARecordingWithACompactStopAndShrinksBackAfter() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).recording")
        defer { try? FileManager.default.removeItem(at: url) }
        let (gameplay, recordings) = try gameplayCarryingOnARecording(at: url)
        defer { recordings.finish() }
        gameplay.view.frame = CGRect(x: 0, y: 0, width: 667, height: 375)
        gameplay.view.layoutIfNeeded()
        let logo = try XCTUnwrap(gameplay.view.subviews.compactMap { $0 as? GameMenuButton }.first)
        let stop = try XCTUnwrap(gameplay.view.subviews.compactMap { $0 as? GameMenuActivityActionButton }.first)
        let wordmarkArea = try XCTUnwrap(gameplay.touchControlLayout.menuAreas.first)

        XCTAssertLessThan(wordmarkArea.width, 120, "the landscape wordmark alone is too narrow for the time and Stop")
        XCTAssertGreaterThanOrEqual(logo.frame.width, 130)
        XCTAssertEqual(Double(logo.frame.midX), wordmarkArea.x + wordmarkArea.width / 2, accuracy: 0.5, "it grows evenly from the logo")
        XCTAssertEqual(Double(logo.frame.minY), wordmarkArea.y, accuracy: 0.5)
        XCTAssertEqual(stop.frame.width, stop.frame.height, accuracy: 0.5, "a narrow capsule's Stop is a round symbol")
        XCTAssertNil(stop.configuration?.title)
        XCTAssertTrue(logo.frame.contains(stop.frame))

        stop.sendActions(for: .touchUpInside)
        XCTAssertEqual(Double(logo.frame.width), wordmarkArea.width, accuracy: 0.5, "the wordmark gets its own area back")
    }

    func testAStoppedRecordingSavesInTheLogoAndThenOffersView() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).recording")
        defer { try? FileManager.default.removeItem(at: url) }
        let (gameplay, recordings) = try gameplayCarryingOnARecording(at: url)
        defer { recordings.finish() }
        gameplay.makeCapturesView = { AnyView(EmptyView()) }
        gameplay.view.frame = CGRect(x: 0, y: 0, width: 667, height: 375)
        gameplay.view.layoutIfNeeded()
        let logo = try XCTUnwrap(gameplay.view.subviews.compactMap { $0 as? GameMenuButton }.first)
        let action = try XCTUnwrap(gameplay.view.subviews.compactMap { $0 as? GameMenuActivityActionButton }.first)
        let recordingFrame = logo.frame

        action.sendActions(for: .touchUpInside)
        XCTAssertEqual(logo.activity?.kind, .recordingSaving, "the logo keeps the recording's place while it saves")
        XCTAssertEqual(logo.frame, recordingFrame, "it doesn't shrink and grow again")
        XCTAssertTrue(action.isHidden)

        let saved = expectation(description: "the recording is saved")
        func check() {
            if logo.activity?.kind == .recordingSaved { saved.fulfill() } else {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { check() }
            }
        }
        check()
        wait(for: [saved], timeout: 5)
        XCTAssertEqual(logo.activity, GameplayViewController.savedRecordingActivity(atLimit: false, message: "Kept"))
        XCTAssertEqual(logo.accessibilityValue, "Kept", "VoiceOver hears the whole message")
        XCTAssertEqual(logo.frame, recordingFrame)
        XCTAssertFalse(action.isHidden)
        XCTAssertEqual(action.accessibilityLabel, "View Recording")
    }

    func testASavedRecordingSaysWhenItStoppedAtTheLimit() {
        XCTAssertEqual(GameplayViewController.savedRecordingActivity(atLimit: true, message: "").text, "Saved at 1:00")
        XCTAssertEqual(GameplayViewController.savedRecordingActivity(atLimit: false, message: "").text, "Recording saved")
        XCTAssertEqual(GameplayViewController.savedRecordingActivity(atLimit: true, message: "").shortText, "Saved")
    }

    func testTheLogoShowsTheRecordingBeforeAReadyPrintThenThePrintWithAViewButton() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).recording")
        defer { try? FileManager.default.removeItem(at: url) }
        let (gameplay, recordings) = try gameplayCarryingOnARecording(at: url)
        defer { recordings.finish() }
        gameplay.view.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        gameplay.view.layoutIfNeeded()
        let logo = try XCTUnwrap(gameplay.view.subviews.compactMap { $0 as? GameMenuButton }.first)
        let action = try XCTUnwrap(gameplay.view.subviews.compactMap { $0 as? GameMenuActivityActionButton }.first)

        gameplay.printerStatus.showActivity(.printing)
        XCTAssertEqual(logo.activity?.kind, .recording)
        XCTAssertEqual(logo.activity?.others, 1, "the printer waits behind the recording")
        gameplay.printerStatus.showReadyPrint()
        XCTAssertEqual(logo.activity?.others, 1)

        action.sendActions(for: .touchUpInside)
        XCTAssertEqual(logo.activity, GameMenuActivity(kind: .printReady, text: "Print ready", shortText: "Ready", spokenText: "Print ready"))
        XCTAssertFalse(action.isHidden)
        XCTAssertEqual(action.accessibilityLabel, "View Print")
        XCTAssertEqual(action.accessibilityIdentifier, "printer.viewPrint")

        gameplay.printerStatus.showActivity(.receiving)
        XCTAssertEqual(logo.activity, GameMenuActivity(kind: .printing, text: "Receiving print…", shortText: "Printing", spokenText: "Receiving print…"))
        XCTAssertTrue(action.isHidden, "a printer at work has nothing to act on")
        gameplay.printerStatus.dismissReadyPrint()
        XCTAssertNil(logo.activity)
    }

    /// A gameplay screen whose recording carries on from a file holding 150 frames, about 2.5
    /// seconds.
    private func gameplayCarryingOnARecording(at url: URL, runtime: LifecycleRuntime = LifecycleRuntime()) throws -> (GameplayViewController, GameplayRecordings) {
        let recorder = GameplayRecorder(header: GameplayRecordingHeader(sampleRate: 48_000), recentNanoseconds: 0)
        var file = try recorder.start(includingRecent: false)
        for n in 0..<150 {
            file.append(try recorder.append(RecordedFrame(
                video: EmulatorVideoFrame(width: 1, height: 1, bgra8888: Data([UInt8(truncatingIfNeeded: n), 0, 0, 255]),
                    emulatedNanoseconds: 16_742_706),
                input: EmulatorInputState(), samples: [], state: n == 0 ? Data([1]) : nil
            )))
        }
        file.append(try recorder.finishChunk())
        try file.write(to: url)

        let gameplay = GameplayViewController(
            runtime: runtime, autoResumePolicy: .always,
            controllerMonitor: PhysicalControllerMonitor(connectedControllers: { [] })
        )
        let recordings = GameplayRecordings(
            destination: .init(fileURL: { _, _ in url }, keep: { _, _, _ in }, discard: { _ in }, keptMessage: "Kept"),
            sampleRate: 48_000,
            continuing: RecordingLeftOpen(
                id: UUID(), context: LaunchContext(gameID: UUID(), buildID: UUID(), saveProfileID: UUID()),
                startedAt: Date(), fileURL: url
            )
        )
        gameplay.recordings = recordings
        return (gameplay, recordings)
    }

    func testCaptureMenuNeedsAFrameAndArtworkNeedsALibraryGame() throws {
        let (gameplay, runtime, _) = makeGameplay()
        let unavailable = gameplay.prepareGameMenu().allActions.filter {
            ["Take Screenshot", "Use Current Frame as Artwork"].contains($0.title)
        }
        XCTAssertEqual(unavailable.count, 2)
        XCTAssertTrue(unavailable.allSatisfy { $0.attributes.contains(.disabled) })
        let camera = try XCTUnwrap(pauseButtons(in: gameplay).first { $0.accessibilityLabel == "Take Screenshot" })
        XCTAssertFalse(camera.isEnabled)
        runtime.captureFrame = EmulatorVideoFrame(width: 160, height: 144, bgra8888: Data(count: 160 * 144 * 4), emulatedNanoseconds: 1)
        let items = gameplay.prepareGameMenu()
        let share = try XCTUnwrap(items.allActions.first { $0.title == "Take Screenshot" })
        XCTAssertFalse(share.attributes.contains(.disabled), "Quick Play can take a screenshot")
        XCTAssertFalse(items.allActions.contains { $0.title == "View Captures" }, "a game outside the library has no Captures")
        let artwork = try XCTUnwrap(items.allActions.first { $0.title == "Use Current Frame as Artwork" })
        XCTAssertTrue(artwork.attributes.contains(.disabled))
        XCTAssertEqual(artwork.subtitle, "Add to Library to use artwork")
        XCTAssertFalse(gameplay.isRunningFrames)
        XCTAssertTrue(gameplay.isShowingPaused)
    }

    func testTakingAScreenshotKeepsItInTheGamesCapturesAndOffersToShareIt() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let container = try AppContainer(rootURL: root)
        let now = Date()
        let game = Game(id: UUID(), primaryTitle: "Snap", systemFamily: "gameboy", createdAt: now, modifiedAt: now)
        try container.repositories.games.insertGame(game)
        let context = LaunchContext(gameID: game.id, buildID: UUID(), saveProfileID: UUID())
        let (gameplay, runtime, _) = makeGameplay()
        let frame = EmulatorVideoFrame(
            width: 160, height: 144,
            bgra8888: Data((0..<(160 * 144 * 4)).map { UInt8(truncatingIfNeeded: $0) }),
            emulatedNanoseconds: 1
        )
        runtime.captureFrame = frame
        let expected = try XCTUnwrap(UIImage(data: PNGFrameEncoder().encode(frame)))
        gameplay.screenshots = .library(captures: container.screenshotCaptures, context: context)
        let share = try XCTUnwrap(gameplay.prepareGameMenu().allActions.first { $0.title == "Take Screenshot" })
        XCTAssertEqual(share.subtitle, "Kept in the Game’s Captures")

        let previousNotice = gameplay.noticeText
        let button = UIButton(type: .system)
        button.addAction(share, for: .touchUpInside)
        button.sendActions(for: .touchUpInside)

        let kept = try container.printCaptures.captures(gameID: game.id)
        XCTAssertEqual(kept.map(\.kind), [.screenshot])
        XCTAssertEqual(kept.first?.buildID, context.buildID)
        let image = try XCTUnwrap(UIImage(data: Data(contentsOf: container.screenshotCaptures.imageURL(for: XCTUnwrap(kept.first)))))
        XCTAssertEqual(image.size, CGSize(width: 160, height: 144))
        gameplay.view.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        gameplay.view.layoutIfNeeded()
        let logo = try XCTUnwrap(gameplay.view.subviews.compactMap { $0 as? GameMenuButton }.first)
        let action = try XCTUnwrap(gameplay.view.subviews.compactMap { $0 as? GameMenuActivityActionButton }.first)
        XCTAssertEqual(logo.activity?.kind, .screenshotSaved)
        XCTAssertEqual(logo.accessibilityValue, "Screenshot saved.")
        XCTAssertEqual(action.accessibilityLabel, "Share Screenshot")
        XCTAssertEqual(action.accessibilityIdentifier, "gameMenu.shareScreenshot")
        XCTAssertFalse(action.isHidden)
        XCTAssertEqual(gameplay.noticeText, previousNotice)
        XCTAssertNil(gameplay.noticeAction)
        XCTAssertNil(gameplay.presentedViewController)
        XCTAssertTrue(gameplay.isShowingPaused)

        var sheets = 0
        gameplay.presentsShareSheet = { _ in sheets += 1 }
        action.sendActions(for: .touchUpInside)
        XCTAssertNil(logo.activity)
        XCTAssertNil(gameplay.captureTimer)
        XCTAssertEqual(sheets, 1)
        XCTAssertEqual(gameplay.noticeText, previousNotice)
        XCTAssertEqual(try container.printCaptures.captures(gameID: game.id).count, 1, "sharing keeps no second copy")

        let camera = try pauseButton("Take Screenshot", in: gameplay)
        camera.sendActions(for: .touchUpInside)
        let captures = try container.printCaptures.captures(gameID: game.id)
        XCTAssertEqual(logo.activity?.kind, .screenshotSaved)
        XCTAssertNil(gameplay.noticeAction)
        XCTAssertEqual(captures.count, 2)
        for capture in captures {
            XCTAssertEqual(capture.buildID, context.buildID)
            let data = try Data(contentsOf: container.screenshotCaptures.imageURL(for: capture))
            XCTAssertEqual(capture.saveProfileID, context.saveProfileID)
            XCTAssertEqual(try XCTUnwrap(UIImage(data: data)).pngData(), expected.pngData())
        }
        XCTAssertTrue(gameplay.isShowingPaused)
        XCTAssertFalse(gameplay.isRunningFrames)
    }

    func testRepeatedShotsAndAPrintEachGetTimeInTheLogoAfterRecording() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let container = try AppContainer(rootURL: root)
        let now = Date()
        let game = Game(id: UUID(), primaryTitle: "Shots", systemFamily: "gameboy", createdAt: now, modifiedAt: now)
        try container.repositories.games.insertGame(game)
        let runtime = LifecycleRuntime()
        runtime.captureFrame = EmulatorVideoFrame(width: 160, height: 144, bgra8888: Data(count: 92160), emulatedNanoseconds: 1)
        let (gameplay, recordings) = try gameplayCarryingOnARecording(at: root.appendingPathComponent("clip.recording"), runtime: runtime)
        defer { recordings.finish() }
        gameplay.makeCapturesView = { AnyView(EmptyView()) }
        gameplay.screenshots = .library(captures: container.screenshotCaptures,
            context: LaunchContext(gameID: game.id, buildID: UUID(), saveProfileID: UUID()))
        gameplay.view.frame = CGRect(x: 0, y: 0, width: 667, height: 375)
        gameplay.view.layoutIfNeeded()
        let logo = try XCTUnwrap(gameplay.view.subviews.compactMap { $0 as? GameMenuButton }.first)
        let action = try XCTUnwrap(gameplay.view.subviews.compactMap { $0 as? GameMenuActivityActionButton }.first)
        gameplay.takeScreenshot()
        gameplay.printerStatus.showReadyPrint()
        XCTAssertEqual(logo.activity?.kind, .recording)
        XCTAssertEqual(logo.activity?.others, 2)
        XCTAssertEqual(action.accessibilityLabel, "Stop Recording")
        XCTAssertNil(gameplay.captureTimer)
        action.sendActions(for: .touchUpInside)
        let deadline = Date().addingTimeInterval(5)
        while logo.activity?.kind == .recordingSaving, Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
        XCTAssertEqual(logo.activity?.kind, .recordingSaved)
        try XCTUnwrap(gameplay.captureTimer).fire()
        XCTAssertEqual(logo.activity?.kind, .screenshotSaved)
        XCTAssertEqual(action.accessibilityLabel, "Share Screenshot")
        let previous = try XCTUnwrap(gameplay.captureTimer)
        gameplay.takeScreenshot()
        XCTAssertFalse(previous.isValid)
        let current = try XCTUnwrap(gameplay.captureTimer)
        XCTAssertEqual(current.fireDate.timeIntervalSinceNow, 5, accuracy: 0.5)
        current.fire()
        XCTAssertEqual(logo.activity?.kind, .printReady)
        XCTAssertEqual(action.accessibilityLabel, "View Print")
        try XCTUnwrap(gameplay.captureTimer).fire()
        XCTAssertNil(logo.activity)
        XCTAssertNil(gameplay.captureTimer)
        XCTAssertEqual(try container.printCaptures.captures(gameID: game.id).count, 2)
    }

    func testDriverOutputOffersViewInTheLogoAndKeepsThePrintAfterTimeout() throws {
        let runtime = LifecycleRuntime()
        runtime.printerAvailable = true
        let page = try PrinterOutput(height: 8, luminance: Data(count: 1280), topMargin: 1, bottomMargin: 3, exposure: 64)
        runtime.enqueuePrint(page)
        let gameplay = GameplayViewController(runtime: runtime, autoResumePolicy: .always)
        let kept = expectation(description: "The printer saved the page")
        gameplay.prints = GameplayPrints(gameID: UUID()) { slip in
            XCTAssertEqual(slip.sections, [page])
            kept.fulfill()
        }
        gameplay.printerStatus.settleDelay = .milliseconds(10)
        gameplay.view.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        gameplay.view.layoutIfNeeded()
        let logo = try XCTUnwrap(gameplay.view.subviews.compactMap { $0 as? GameMenuButton }.first)
        wait(for: [kept], timeout: 3)
        let deadline = Date().addingTimeInterval(2)
        while logo.activity?.kind != .printReady, Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
        XCTAssertEqual(logo.accessibilityValue, "Print ready")
        XCTAssertNotEqual(gameplay.noticeText, "Print ready")
        XCTAssertNil(gameplay.presentedViewController)
        XCTAssertTrue(gameplay.isRunningFrames)
        try XCTUnwrap(gameplay.captureTimer).fire()
        XCTAssertNil(logo.activity)
        XCTAssertTrue(gameplay.isRunningFrames)
        let view = try XCTUnwrap(gameplay.prepareGameMenu().allActions.first { $0.title == "View Prints" })
        XCTAssertFalse(view.attributes.contains(.disabled))
    }

    private func pauseButtons(in gameplay: GameplayViewController) -> [UIButton] {
        gameplay.view.subviews.compactMap { $0 as? UIStackView }
            .flatMap(\.arrangedSubviews).compactMap { $0 as? UIButton }
    }

    private func pauseButton(_ label: String, in gameplay: GameplayViewController) throws -> UIButton {
        gameplay.view.frame = CGRect(x: 0, y: 0, width: 375, height: 667)
        gameplay.view.layoutIfNeeded()
        gameplay.view.layoutIfNeeded()
        let button = try XCTUnwrap(pauseButtons(in: gameplay).first { $0.accessibilityLabel == label })
        XCTAssertFalse(button.isHidden)
        XCTAssertTrue(button.isEnabled)
        XCTAssertGreaterThanOrEqual(button.bounds.width, 44)
        XCTAssertGreaterThanOrEqual(button.bounds.height, 44)
        return button
    }

    func testPauseEnablesCaptureWhenTheFirstFrameArrivesDuringStop() throws {
        let (gameplay, runtime, _) = makeGameplay()
        gameplay.view.frame = CGRect(x: 0, y: 0, width: 375, height: 667)
        gameplay.view.layoutIfNeeded()
        runtime.captureFrame = EmulatorVideoFrame(
            width: 160, height: 144, bgra8888: Data(count: 160 * 144 * 4), emulatedNanoseconds: 1
        )
        runtime.frameAvailable = { [weak gameplay] in gameplay?.isRunningFrames == false }
        XCTAssertTrue(gameplay.isRunningFrames)
        XCTAssertNil(runtime.currentFrame)

        let actions = gameplay.prepareGameMenu().allActions
        // A later layout pass refreshes the shortcut and would hide a stale first presentation.
        let camera = try XCTUnwrap(pauseButtons(in: gameplay).first { $0.accessibilityLabel == "Take Screenshot" })
        XCTAssertFalse(camera.isHidden)
        XCTAssertTrue(camera.isEnabled)
        let menu = try XCTUnwrap(actions.first { $0.title == "Take Screenshot" })
        XCTAssertFalse(menu.attributes.contains(.disabled))
        XCTAssertFalse(gameplay.isRunningFrames)
    }

    func testPauseCaptureRowFitsThePictureAtRegularAndAccessibilitySizes() throws {
        for (width, height) in [(375, 667), (402, 874)] {
            let (gameplay, runtime, _) = makeGameplay()
            gameplay.plus = .fixed(ownsPlus: true)
            gameplay.recordings = GameplayRecordings(
                destination: .init(fileURL: { _, _ in throw CocoaError(.fileWriteUnknown) },
                                   keep: { _, _, _ in }, discard: { _ in }, keptMessage: "Kept"),
                sampleRate: 48_000
            )
            runtime.captureFrame = EmulatorVideoFrame(
                width: 160, height: 144, bgra8888: Data(count: 160 * 144 * 4), emulatedNanoseconds: 1
            )
            let window = UIWindow(frame: CGRect(x: 0, y: 0, width: width, height: height))
            window.rootViewController = gameplay
            window.isHidden = false
            defer { window.isHidden = true }
            for category in [UIContentSizeCategory.large, .accessibilityExtraExtraExtraLarge] {
                window.traitOverrides.preferredContentSizeCategory = category
                _ = gameplay.prepareGameMenu()
                window.layoutIfNeeded()
                gameplay.view.layoutIfNeeded()
                gameplay.view.layoutIfNeeded()
                let buttons = pauseButtons(in: gameplay).filter { !$0.isHidden }
                XCTAssertEqual(buttons.compactMap(\.accessibilityLabel), [
                    "Rewind", "Resume Game", "Take Screenshot", "Start Recording",
                ])
                let resume = try XCTUnwrap(buttons.first { $0.accessibilityLabel == "Resume Game" })
                XCTAssertEqual(resume.configuration?.title, category.isAccessibilityCategory ? nil : "Resume")
                XCTAssertNotNil(resume.configuration?.image)
                var edge = gameplay.gamePictureFrame.minX
                for button in buttons {
                    let frame = button.convert(button.bounds, to: gameplay.view)
                    XCTAssertTrue(gameplay.gamePictureFrame.contains(frame))
                    XCTAssertGreaterThanOrEqual(frame.minX, edge)
                    XCTAssertGreaterThanOrEqual(frame.width, 44)
                    XCTAssertGreaterThanOrEqual(frame.height, 44)
                    edge = frame.maxX
                }
            }
        }
    }

    func testPauseRecordingResumesOnlyAfterStartAndStopsWithoutResuming() throws {
        for fail in [true, false] {
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            let recordings = GameplayRecordings(
                destination: .init(fileURL: { _, _ in
                    if fail { throw CocoaError(.fileWriteUnknown) }
                    return url
                }, keep: { _, _, _ in }, discard: { _ in }, keptMessage: "Kept"),
                sampleRate: 48_000
            )
            defer {
                recordings.finish()
                try? FileManager.default.removeItem(at: url)
            }
            let (gameplay, _, _) = makeGameplay()
            gameplay.recordings = recordings
            _ = gameplay.prepareGameMenu()
            let start = try pauseButton("Start Recording", in: gameplay)
            start.sendActions(for: .touchUpInside)
            XCTAssertEqual(gameplay.isShowingPaused, fail)
            XCTAssertEqual(gameplay.isRunningFrames, !fail)
            XCTAssertEqual(recordings.recordedNanoseconds != nil, !fail)
            guard !fail else { continue }
            start.sendActions(for: .touchUpInside)
            XCTAssertNotNil(recordings.recordedNanoseconds)
            _ = gameplay.prepareGameMenu()
            let stop = try pauseButton("Stop Recording", in: gameplay)
            stop.sendActions(for: .touchUpInside)
            XCTAssertFalse(stop.isEnabled)
            XCTAssertNil(recordings.finish(), "The queued stop already finished the recording")
            // The recording queue has drained. Its completion is still waiting on the main queue.
            let actions = gameplay.prepareGameMenu().allActions
            let saving = try XCTUnwrap(actions.first { $0.title == "Saving Recording" })
            XCTAssertTrue(saving.attributes.contains(.disabled))
            XCTAssertFalse(actions.contains { $0.title.hasPrefix("Start Recording") || $0.title == "Stop Recording" })
            XCTAssertTrue(gameplay.isShowingPaused)
            XCTAssertFalse(gameplay.isRunningFrames)
        }
    }

    func testAScreenshotThatCannotBeKeptCanStillBeShared() throws {
        let (gameplay, runtime, _) = makeGameplay()
        runtime.captureFrame = EmulatorVideoFrame(width: 160, height: 144, bgra8888: Data(count: 160 * 144 * 4), emulatedNanoseconds: 1)
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        // The library has no such Game.
        gameplay.screenshots = .library(
            captures: try AppContainer(rootURL: root).screenshotCaptures,
            context: LaunchContext(gameID: UUID(), buildID: UUID(), saveProfileID: UUID())
        )
        gameplay.takeScreenshot()
        XCTAssertNil(gameplay.captureTimer)
        XCTAssertEqual(gameplay.noticeText, "Couldn’t keep the screenshot. You can still share it.")
        var sheets = 0
        gameplay.presentsShareSheet = { _ in sheets += 1 }
        try XCTUnwrap(gameplay.noticeAction)()
        XCTAssertEqual(sheets, 1)
    }

    func testTheCaptureMenuOpensTheGamesCaptures() throws {
        let (gameplay, _, _) = makeGameplay()
        gameplay.makeCapturesView = { AnyView(Text("Captures")) }
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = gameplay
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        try selectMenuAction("View Captures", in: gameplay)
        XCTAssertNotNil(gameplay.presentedViewController)
        XCTAssertFalse(gameplay.isRunningFrames)
    }

    func testArtworkCaptureStoresAPausedFrameAndAsksBeforeReplacingIt() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let container = try AppContainer(rootURL: root)
        let now = Date()
        let game = Game(id: UUID(), primaryTitle: "Frame", systemFamily: "gameboy", createdAt: now, modifiedAt: now)
        try container.repositories.games.insertGame(game)
        let (gameplay, runtime, _) = makeGameplay()
        runtime.captureFrame = EmulatorVideoFrame(width: 160, height: 144, bgra8888: Data(count: 160 * 144 * 4), emulatedNanoseconds: 1)
        gameplay.artworkTarget = GameplayArtworkTarget(gameID: game.id, games: container.repositories.games, artwork: container.gameArtwork)
        let action = try XCTUnwrap(gameplay.prepareGameMenu().allActions.first { $0.title == "Use Current Frame as Artwork" })
        XCTAssertFalse(action.attributes.contains(.disabled))
        let button = UIButton(type: .system)
        button.addAction(action, for: .touchUpInside)
        button.sendActions(for: .touchUpInside)
        let saved = try XCTUnwrap(container.repositories.games.fetchGame(id: game.id)?.artworkAssetID)
        XCTAssertFalse(gameplay.isRunningFrames)
        XCTAssertTrue(gameplay.isShowingPaused)

        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = gameplay
        window.makeKeyAndVisible()
        defer {
            gameplay.sceneWillDeactivate()
            window.isHidden = true
        }
        gameplay.useCurrentFrameAsArtwork()
        let alert = try XCTUnwrap(gameplay.presentedViewController as? UIAlertController)
        XCTAssertEqual(alert.title, "Replace Artwork?")
        XCTAssertEqual(alert.actions.map(\.title), ["Cancel", "Replace"])
        XCTAssertEqual(try container.repositories.games.fetchGame(id: game.id)?.artworkAssetID, saved)
        XCTAssertFalse(gameplay.isRunningFrames)
        let frames = runtime.frames
        gameplay.dismiss(animated: false)
        RunLoop.main.run(until: Date().addingTimeInterval(0.06))
        XCTAssertEqual(runtime.frames, frames)
        XCTAssertEqual(try container.repositories.games.fetchGame(id: game.id)?.artworkAssetID, saved)
    }

    private func makeGameplay(
        policy: AutoResumePolicy = .always
    ) -> (GameplayViewController, LifecycleRuntime, PhysicalControllerMonitor) {
        let runtime = LifecycleRuntime()
        let monitor = PhysicalControllerMonitor(connectedControllers: { [] })
        let gameplay = GameplayViewController(runtime: runtime, autoResumePolicy: policy, controllerMonitor: monitor)
        gameplay.loadViewIfNeeded()
        return (gameplay, runtime, monitor)
    }

    func testCallMuteUsesAllConnectedCallsAndTheLatestSoundChoice() {
        let ringing = GameAudioCall(connected: false, ended: false)
        let connected = GameAudioCall(connected: true, ended: false)
        let ended = GameAudioCall(connected: true, ended: true)
        for mode in SoundMode.allCases {
            let normal: Float = mode == .alwaysOff ? 0 : 1
            XCTAssertEqual(GameAudioCall.mixerVolume(for: mode, calls: []), normal)
            XCTAssertEqual(GameAudioCall.mixerVolume(for: mode, calls: [ringing]), normal)
            XCTAssertEqual(GameAudioCall.mixerVolume(for: mode, calls: [connected]), 0)
            XCTAssertEqual(GameAudioCall.mixerVolume(for: mode, calls: [connected, connected]), 0)
            XCTAssertEqual(GameAudioCall.mixerVolume(for: mode, calls: [ended, connected]), 0)
            XCTAssertEqual(GameAudioCall.mixerVolume(for: mode, calls: [ended]), normal)
        }
        XCTAssertEqual(GameAudioCall.mixerVolume(for: .alwaysOn, calls: [connected]), 0)
        XCTAssertEqual(GameAudioCall.mixerVolume(for: .alwaysOff, calls: [connected]), 0)
        XCTAssertEqual(GameAudioCall.mixerVolume(for: .alwaysOff, calls: []), 0)
    }

    func testPresetAudioFilterChangesReachTheOpenGameWithoutRestarting() {
        let (gameplay, runtime, _) = makeGameplay()
        gameplay.setCoveredBySheet(true)
        gameplay.applyDisplaySettings(
            controlStyle: .gameBoy, screenScaling: .integer, lcdFilter: .off,
            frameBlending: .off, buttonBounce: false, audioFilter: .off
        )
        XCTAssertEqual(runtime.audioFilter, .off)
        gameplay.applyDisplaySettings(
            controlStyle: .gameBoy, screenScaling: .integer, lcdFilter: .lcd1x,
            frameBlending: .blend, buttonBounce: true, audioFilter: .accurate
        )
        XCTAssertEqual(runtime.audioFilter, .accurate)
        XCTAssertEqual(runtime.restarts, 0)
    }

    func testSuperGameBoyBordersReachTheOpenGameWithoutRestarting() {
        let (gameplay, runtime, _) = makeGameplay()
        gameplay.setCoveredBySheet(true)
        for borders in [true, false] {
            gameplay.applyDisplaySettings(
                controlStyle: .gameBoy, screenScaling: .integer, lcdFilter: .off,
                frameBlending: .off, superGameBoyBorders: borders
            )
            XCTAssertEqual(runtime.superGameBoyBorder, borders)
        }
        XCTAssertEqual(runtime.restarts, 0)
    }

    func testPresetButtonBounceChangesReachTheOpenGameWithoutRestarting() {
        let (gameplay, runtime, _) = makeGameplay()
        gameplay.setCoveredBySheet(true)
        gameplay.applyDisplaySettings(
            controlStyle: .gameBoy, screenScaling: .integer, lcdFilter: .off,
            frameBlending: .off, buttonBounce: false
        )
        XCTAssertEqual(runtime.buttonBounce, false)
        gameplay.applyDisplaySettings(
            controlStyle: .gameBoy, screenScaling: .integer, lcdFilter: .authenticGBC,
            frameBlending: .blend, buttonBounce: true
        )
        XCTAssertEqual(runtime.buttonBounce, true)
        XCTAssertEqual(runtime.restarts, 0)
        XCTAssertFalse(gameplay.isRunningFrames)
    }

    func testDisplaySettingsReachTheOpenGameWhileItStaysPaused() {
        let (gameplay, runtime, _) = makeGameplay()
        XCTAssertEqual(runtime.displaySettings?.correction, .balanced)
        XCTAssertEqual(runtime.displaySettings?.palette, .builtIn(.dmgGreen))
        gameplay.setCoveredBySheet(true)
        let frames = runtime.frames
        gameplay.applyDisplaySettings(
            controlStyle: .gameBoy, screenScaling: .integer, lcdFilter: .off,
            colorCorrection: .accurate, dmgPalette: .builtIn(.cgbUpA), frameBlending: .off
        )
        XCTAssertEqual(runtime.displaySettings?.correction, .accurate)
        XCTAssertEqual(runtime.displaySettings?.palette, .builtIn(.cgbUpA))
        gameplay.applyDisplaySettings(
            controlStyle: .gameBoy, screenScaling: .integer, lcdFilter: .off,
            colorCorrection: .off, dmgPalette: .builtIn(.cgbLeftB), frameBlending: .off
        )
        XCTAssertEqual(runtime.displaySettings?.correction, .off)
        XCTAssertEqual(runtime.displaySettings?.palette, .builtIn(.cgbLeftB))
        XCTAssertEqual(runtime.displaySettings?.advance, .gameBoyAdvance)
        gameplay.applyDisplaySettings(
            controlStyle: .gameBoy, screenScaling: .integer, lcdFilter: .off,
            colorCorrection: .off, dmgPalette: .builtIn(.cgbLeftB), advanceColors: .gameBoyColor, frameBlending: .off
        )
        XCTAssertEqual(runtime.displaySettings?.advance, .gameBoyColor, "Game Boy Advance colors reach it too")
        XCTAssertFalse(gameplay.isRunningFrames)
        XCTAssertEqual(runtime.frames, frames)
    }

    func testClosingSettingsWithAChangedModelRestartsTheGameOnIt() {
        let (gameplay, runtime, _) = makeGameplay()
        gameplay.onOpenSettings = {}
        var restarts = 0
        func openAndCloseSettings(choosing model: HardwareModel? = nil) {
            gameplay.openSettings()
            gameplay.setCoveredBySheet(true)
            if let model { runtime.chooseModel(model) }
            XCTAssertEqual(runtime.restarts, restarts, "nothing restarts while the sheet is open")
            gameplay.setCoveredBySheet(false)
        }

        openAndCloseSettings()
        XCTAssertEqual(runtime.restarts, 0, "nothing changed, so the game stays paused where it was")
        XCTAssertTrue(gameplay.isShowingPaused)

        openAndCloseSettings(choosing: .gameBoyAdvance)
        restarts = 1
        XCTAssertEqual(runtime.restarts, 1)
        XCTAssertNil(runtime.changedHardwareModel())
        XCTAssertFalse(gameplay.isShowingPaused, "it plays from its boot, as Restart does")

        openAndCloseSettings()
        XCTAssertEqual(runtime.restarts, 1, "once")

        runtime.chooseModel(.superGameBoy)
        gameplay.setCoveredBySheet(true)
        gameplay.setCoveredBySheet(false)
        XCTAssertEqual(runtime.restarts, 1, "closing another sheet, such as Cheats, never restarts the game")
    }

    func testResumingOnOtherHardwareSaysWhereThatPointLoads() {
        XCTAssertEqual(
            RootView.otherHardwareResumeMessage(family: .gameBoyColor, running: .gameBoy),
            "Where you left off was on a Game Boy Color, Game Boy Advance or Game Boy Player, so the game started on a Game Boy from its battery save. That point is kept in States, and loads once Model is set to one of those."
        )
    }

    func testControllerMenuOpensAndClosesWithTouchControlsHidden() throws {
        let (gameplay, runtime, monitor) = makeGameplay()
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = gameplay
        window.makeKeyAndVisible()
        gameplay.view.layoutIfNeeded()
        defer {
            gameplay.sceneWillDeactivate()
            window.isHidden = true
        }
        monitor.selectPlayerOne(GCController.withExtendedGamepad())
        XCTAssertFalse(gameplay.showsTouchControls)
        monitor.onMenuChanged?(true)
        let openDeadline = Date().addingTimeInterval(3)
        while !gameplay.isGameMenuOpen, Date() < openDeadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
        XCTAssertTrue(gameplay.isGameMenuOpen)
        XCTAssertTrue(gameplay.isShowingPaused)
        XCTAssertFalse(gameplay.isRunningFrames)
        XCTAssertFalse(gameplay.heldInput.start)
        monitor.onMenuChanged?(false)
        monitor.onMenuChanged?(true)
        let closeDeadline = Date().addingTimeInterval(3)
        while gameplay.isGameMenuOpen || !gameplay.isRunningFrames, Date() < closeDeadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
        XCTAssertFalse(gameplay.isGameMenuOpen)
        XCTAssertTrue(gameplay.isRunningFrames)
        XCTAssertFalse(gameplay.isShowingPaused)
        XCTAssertFalse(gameplay.heldInput.start)
        XCTAssertFalse(runtime.failedFrame)
    }

    func testASoundChangeReachesThePausedGame() {
        let session = AVAudioSession.sharedInstance()
        let (gameplay, _, _) = makeGameplay()
        _ = gameplay.prepareGameMenu()
        gameplay.applySoundMode(.alwaysOn)
        XCTAssertEqual(session.category, .playback)
        gameplay.applySoundMode(.followSilentSwitch)
        XCTAssertEqual(session.category, .ambient)
        XCTAssertFalse(gameplay.isRunningFrames)
    }

    func testBothGameplayLayoutsFollowOrientationWhileLibraryAndSheetsStayPortrait() {
        let gameplayMask: UIInterfaceOrientationMask = [.portrait, .landscapeLeft, .landscapeRight]
        XCTAssertEqual(GameplayOrientation.mask(style: .gameBoy, coveredBySheet: false), gameplayMask)
        XCTAssertEqual(GameplayOrientation.mask(style: .playtiles, coveredBySheet: false), gameplayMask)
        XCTAssertEqual(GameplayOrientation.mask(style: nil, coveredBySheet: false), .portrait, "the library")
        XCTAssertEqual(GameplayOrientation.mask(style: .gameBoy, coveredBySheet: true), .portrait)
        XCTAssertEqual(GameplayOrientation.mask(style: .gameBoy, orientation: .portrait, coveredBySheet: false), .portrait)
        XCTAssertEqual(GameplayOrientation.mask(style: .gameBoy, orientation: .landscape, coveredBySheet: false), .landscape)
        XCTAssertEqual(
            GameplayOrientation.mask(style: .playtiles, orientation: .landscape, coveredBySheet: false), .landscape,
            "Playtiles has a two-tile landscape layout"
        )
        XCTAssertEqual(
            GameplayOrientation.mask(style: .gameBoy, orientation: .landscape, coveredBySheet: true), .portrait,
            "sheets stay portrait"
        )
        XCTAssertEqual(
            GameplayOrientation.mask(style: .playtiles, controllerConnected: true, coveredBySheet: false), gameplayMask
        )
        XCTAssertEqual(
            GameplayOrientation.mask(style: nil, controllerConnected: true, coveredBySheet: false), .portrait,
            "the library stays portrait with a controller"
        )
        XCTAssertEqual(
            GameplayOrientation.mask(style: .playtiles, orientation: .landscape, controllerConnected: true, coveredBySheet: true),
            .portrait, "sheets stay portrait with a controller"
        )

        defer { GameplayOrientation.update(.portrait) }
        let delegate = AppDelegate()
        for mask in [gameplayMask, .portrait] {
            GameplayOrientation.update(mask)
            XCTAssertEqual(delegate.application(.shared, supportedInterfaceOrientationsFor: nil), mask)
        }
    }

    func testGameplayControllerFollowsLayoutAndSheetOrientationRestrictions() {
        let (gameplay, _, _) = makeGameplay()
        XCTAssertTrue(gameplay.supportedInterfaceOrientations.contains(.landscapeLeft))
        XCTAssertTrue(gameplay.supportedInterfaceOrientations.contains(.landscapeRight))
        gameplay.setCoveredBySheet(true)
        XCTAssertEqual(gameplay.supportedInterfaceOrientations, .portrait)
        gameplay.setCoveredBySheet(false)
        gameplay.applyDisplaySettings(controlStyle: .gameBoy, orientation: .landscape, screenScaling: .integer, lcdFilter: .off, frameBlending: .off)
        XCTAssertEqual(gameplay.supportedInterfaceOrientations, .landscape, "Orientation set to Landscape applies at once")
        gameplay.applyDisplaySettings(controlStyle: .gameBoy, orientation: .portrait, screenScaling: .integer, lcdFilter: .off, frameBlending: .off)
        XCTAssertEqual(gameplay.supportedInterfaceOrientations, .portrait)
        gameplay.applyDisplaySettings(controlStyle: .playtiles, screenScaling: .integer, lcdFilter: .off, frameBlending: .off)
        XCTAssertEqual(gameplay.supportedInterfaceOrientations, [.portrait, .landscapeLeft, .landscapeRight])
        gameplay.applyDisplaySettings(controlStyle: .playtiles, orientation: .portrait, screenScaling: .integer, lcdFilter: .off, frameBlending: .off)
        XCTAssertEqual(gameplay.supportedInterfaceOrientations, .portrait)
        gameplay.applyDisplaySettings(controlStyle: .playtiles, orientation: .landscape, screenScaling: .integer, lcdFilter: .off, frameBlending: .off)
        XCTAssertEqual(gameplay.supportedInterfaceOrientations, .landscape)
    }

    func testAControllerOverridesPlaytilesAndFollowsOrientationWithoutInterruptingPlay() {
        for orientation in ScreenOrientation.allCases {
            let (gameplay, runtime, monitor) = makeGameplay()
            gameplay.applyDisplaySettings(
                controlStyle: .playtiles, orientation: orientation, screenScaling: .integer,
                lcdFilter: .off, frameBlending: .off
            )
            XCTAssertEqual(gameplay.touchControlStyle, .playtiles)
            XCTAssertEqual(gameplay.supportedInterfaceOrientations,
                           GameplayOrientation.mask(style: .playtiles, orientation: orientation, coveredBySheet: false))
            monitor.selectPlayerOne(GCController.withExtendedGamepad())

            XCTAssertEqual(gameplay.touchControlStyle, .gameBoy)
            XCTAssertEqual(
                gameplay.supportedInterfaceOrientations,
                GameplayOrientation.mask(style: .gameBoy, orientation: orientation, coveredBySheet: false)
            )
            XCTAssertTrue(gameplay.isRunningFrames)
            XCTAssertFalse(gameplay.isShowingPaused)
            gameplay.setCoveredBySheet(true)
            XCTAssertEqual(gameplay.supportedInterfaceOrientations, .portrait)
            gameplay.applyDisplaySettings(
                controlStyle: .playtiles, orientation: orientation, screenScaling: .fill,
                lcdFilter: .off, frameBlending: .off
            )
            XCTAssertEqual(gameplay.touchControlStyle, .gameBoy)
            gameplay.setCoveredBySheet(false)
            XCTAssertFalse(gameplay.isRunningFrames)
            XCTAssertTrue(gameplay.isShowingPaused)
            XCTAssertFalse(runtime.failedFrame)
        }
    }

    func testDisconnectRestoresTheLayoutLastChosenWhileConnected() {
        let (gameplay, _, monitor) = makeGameplay()
        let controller = GCController.withExtendedGamepad()
        monitor.selectPlayerOne(controller)
        gameplay.applyDisplaySettings(
            controlStyle: .playtiles, screenScaling: .integer, lcdFilter: .off, frameBlending: .off
        )
        XCTAssertEqual(gameplay.touchControlStyle, .gameBoy)

        NotificationCenter.default.post(name: .GCControllerDidDisconnect, object: controller)

        XCTAssertEqual(gameplay.touchControlStyle, .playtiles)
        XCTAssertFalse(gameplay.isRunningFrames, "losing the controller pauses the game")
        XCTAssertTrue(gameplay.isShowingPaused)
    }

    func testAControllerConnectedBeforeLaunchOverridesPlaytilesEvenWithTouchControlsShown() {
        let monitor = PhysicalControllerMonitor(connectedControllers: { [] })
        monitor.selectPlayerOne(GCController.withExtendedGamepad())
        let gameplay = GameplayViewController(
            runtime: LifecycleRuntime(), autoResumePolicy: .always, controlStyle: .playtiles,
            orientation: .landscape, hidesTouchControlsWithController: false, controllerMonitor: monitor
        )
        gameplay.loadViewIfNeeded()
        XCTAssertEqual(gameplay.touchControlStyle, .gameBoy)
        XCTAssertEqual(gameplay.supportedInterfaceOrientations, .landscape)
        XCTAssertTrue(gameplay.showsTouchControls)
        XCTAssertTrue(gameplay.isRunningFrames)
    }

    func testResizingKeepsRunningOrPausedAndCentersResumeOnTheNewPicture() {
        let (gameplay, runtime, _) = makeGameplay()
        for paused in [false, true] {
            if paused { _ = gameplay.prepareGameMenu() }
            for size in [CGSize(width: 393, height: 852), CGSize(width: 852, height: 393)] {
                gameplay.view.frame = CGRect(origin: .zero, size: size)
                gameplay.view.setNeedsLayout()
                gameplay.view.layoutIfNeeded()
                gameplay.view.layoutIfNeeded()
                XCTAssertEqual(gameplay.isRunningFrames, !paused)
                XCTAssertEqual(gameplay.isShowingPaused, paused)
                let picture = gameplay.gamePictureFrame
                let overlay = gameplay.pausedOverlayFrame
                XCTAssertEqual(overlay.midX, picture.midX, accuracy: 0.5)
                XCTAssertEqual(overlay.midY, picture.midY, accuracy: 0.5)
                XCTAssertTrue(picture.contains(overlay))
            }
        }
        XCTAssertFalse(runtime.failedFrame)
    }

    func testResizingTouchControlsPublishesReleasedInput() {
        let controls = TouchControllerView(frame: CGRect(x: 0, y: 0, width: 393, height: 852))
        var published: [EmulatorInputState] = []
        controls.onInputChanged = { published.append($0) }
        controls.layoutIfNeeded()
        published.removeAll()
        controls.frame.size = CGSize(width: 852, height: 393)
        controls.setNeedsLayout()
        controls.layoutIfNeeded()
        XCTAssertEqual(published, [EmulatorInputState()])
    }

    func testAnOverlayPausesTheGameAndItPicksUpAfterward() {
        let (gameplay, runtime, _) = makeGameplay(policy: .never)
        XCTAssertTrue(gameplay.isRunningFrames)

        gameplay.sceneWillDeactivate()
        XCTAssertFalse(gameplay.isRunningFrames, "Control Center covers the game")
        XCTAssertFalse(gameplay.isShowingPaused, "nothing for the player to tap")

        gameplay.sceneDidActivate()
        XCTAssertTrue(gameplay.isRunningFrames, "an overlay isn't leaving the app, so even Never resumes")
        XCTAssertEqual(runtime.foregrounds, 0)
        XCTAssertFalse(runtime.failedFrame)
    }

    func testTheScreenStaysAwakeOnlyWhileTheGameRuns() {
        let runtime = LifecycleRuntime()
        let monitor = PhysicalControllerMonitor(connectedControllers: { [] })
        let gameplay = GameplayViewController(runtime: runtime, autoResumePolicy: .never, controllerMonitor: monitor)
        var awake: [Bool] = []
        gameplay.setsScreenAwake = { awake.append($0) }
        gameplay.loadViewIfNeeded()
        XCTAssertEqual(awake, [true], "playing keeps the phone from locking")

        gameplay.sceneWillDeactivate()
        gameplay.sceneDidActivate()
        XCTAssertEqual(awake, [true, false, true], "an overlay lets it lock until play picks up")

        gameplay.setCoveredBySheet(true)
        gameplay.setCoveredBySheet(false)
        XCTAssertFalse(gameplay.isRunningFrames)
        XCTAssertEqual(awake, [true, false, true, false], "paused, the phone may lock")

        gameplay.requestClose()
        XCTAssertEqual(runtime.stops, 1)
        XCTAssertEqual(awake, [true, false, true, false], "closing a paused game changes nothing")
    }

    func testClosingARunningGameLetsThePhoneLock() {
        let runtime = LifecycleRuntime()
        let monitor = PhysicalControllerMonitor(connectedControllers: { [] })
        let gameplay = GameplayViewController(runtime: runtime, autoResumePolicy: .always, controllerMonitor: monitor)
        var awake: [Bool] = []
        gameplay.setsScreenAwake = { awake.append($0) }
        gameplay.loadViewIfNeeded()
        gameplay.requestClose()
        XCTAssertEqual(awake, [true, false])
    }

    func testAfterTheBackgroundAlwaysResumesOnlyOnceActive() {
        let (gameplay, runtime, _) = makeGameplay(policy: .always)
        gameplay.sceneWillDeactivate()
        gameplay.sceneDidEnterBackground()
        XCTAssertEqual(runtime.backgrounds, 1, "saved on the way out")
        XCTAssertFalse(gameplay.isRunningFrames)

        gameplay.sceneDidActivate()
        XCTAssertEqual(runtime.foregrounds, 1)
        XCTAssertTrue(gameplay.isRunningFrames)
        XCTAssertFalse(runtime.failedFrame, "no frame ran while the session was paused")
    }

    func testNeverStaysPausedUntilThePlayerResumes() {
        let (gameplay, runtime, _) = makeGameplay(policy: .never)
        gameplay.sceneWillDeactivate()
        gameplay.sceneDidEnterBackground()
        gameplay.sceneDidActivate()

        XCTAssertFalse(gameplay.isRunningFrames)
        XCTAssertTrue(gameplay.isShowingPaused)
        gameplay.sceneWillDeactivate()
        gameplay.sceneDidActivate()
        XCTAssertFalse(gameplay.isRunningFrames, "a later overlay doesn't resume it either")
        XCTAssertFalse(runtime.failedFrame)
    }

    func testRepeatedNotificationsDoTheWorkOnce() {
        let (gameplay, runtime, _) = makeGameplay(policy: .always)
        gameplay.sceneWillDeactivate()
        gameplay.sceneWillDeactivate()
        gameplay.sceneDidEnterBackground()
        gameplay.sceneDidEnterBackground()
        XCTAssertEqual(runtime.backgrounds, 1)
        gameplay.sceneDidActivate()
        gameplay.sceneDidActivate()
        XCTAssertEqual(runtime.foregrounds, 1)
        XCTAssertTrue(gameplay.isRunningFrames)
    }

    func testAGamePausedByThePlayerStaysPausedThroughEveryInterruption() {
        let (gameplay, runtime, _) = makeGameplay(policy: .always)
        _ = gameplay.prepareGameMenu()
        XCTAssertFalse(gameplay.isRunningFrames)

        gameplay.sceneWillDeactivate()
        gameplay.sceneDidActivate()
        XCTAssertFalse(gameplay.isRunningFrames)
        gameplay.sceneWillDeactivate()
        gameplay.sceneDidEnterBackground()
        gameplay.sceneDidActivate()
        XCTAssertFalse(gameplay.isRunningFrames)
        XCTAssertTrue(gameplay.isShowingPaused)
        XCTAssertEqual(runtime.foregrounds, 0, "Resume Games doesn't apply to a game the player paused")
        XCTAssertFalse(runtime.failedFrame)
    }

    /// Posts what iOS posts for an audio interruption or route change, then lets the main queue
    /// deliver it: until `arrived` holds, or for a fixed wait when nothing is expected to change.
    private func postAudioNotification(
        _ name: Notification.Name,
        _ userInfo: [AnyHashable: Any],
        until arrived: @autoclosure () -> Bool = false
    ) {
        NotificationCenter.default.post(name: name, object: nil, userInfo: userInfo)
        let deadline = Date().addingTimeInterval(arrived() ? 0 : 0.2)
        while !arrived(), Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
    }

    func testAnAudioInterruptionPausesTheGameUntilThePlayerResumes() {
        let (gameplay, runtime, monitor) = makeGameplay(policy: .always)
        monitor.onInputChanged?(EmulatorInputState(start: true))
        XCTAssertTrue(gameplay.isRunningFrames)

        postAudioNotification(AVAudioSession.interruptionNotification, [
            AVAudioSessionInterruptionTypeKey: AVAudioSession.InterruptionType.began.rawValue,
        ], until: !gameplay.isRunningFrames)
        XCTAssertFalse(gameplay.isRunningFrames, "the scene is still active, but the sound is gone")
        XCTAssertTrue(gameplay.isShowingPaused)
        XCTAssertFalse(gameplay.heldInput.start)

        postAudioNotification(AVAudioSession.interruptionNotification, [
            AVAudioSessionInterruptionTypeKey: AVAudioSession.InterruptionType.ended.rawValue,
            AVAudioSessionInterruptionOptionKey: AVAudioSession.InterruptionOptions.shouldResume.rawValue,
        ])
        XCTAssertFalse(gameplay.isRunningFrames, "the player resumes, even when iOS says it may")
        XCTAssertTrue(gameplay.isShowingPaused)
        XCTAssertFalse(runtime.failedFrame)
    }

    #if DEBUG
    func testResumeDuringAnInterruptedCallAdvancesFramesSilentlyUntilTheLastCallEnds() throws {
        for mode in [SoundMode.alwaysOn, .alwaysOff] {
            let (gameplay, runtime, _) = makeGameplay(policy: .always)
            let audio = gameplay.audioForTesting
            audio.testCalls = []
            gameplay.applySoundMode(mode)
            let normal: Float = mode == .alwaysOff ? 0 : 1
            XCTAssertEqual(audio.testMixerVolume, normal)

            postAudioNotification(AVAudioSession.interruptionNotification, [
                AVAudioSessionInterruptionTypeKey: AVAudioSession.InterruptionType.began.rawValue,
            ], until: !gameplay.isRunningFrames)
            XCTAssertTrue(gameplay.isShowingPaused)
            gameplay.sceneWillDeactivate()
            gameplay.sceneDidEnterBackground()
            let connected = GameAudioCall(connected: true, ended: false)
            audio.testCalls = [connected]
            XCTAssertFalse(gameplay.isRunningFrames)
            gameplay.sceneDidActivate()
            XCTAssertFalse(gameplay.isRunningFrames, "The original interruption still needs Resume")
            XCTAssertEqual(audio.testMixerVolume, 0)

            let frozen = runtime.frames
            try pauseButton("Resume Game", in: gameplay).sendActions(for: .touchUpInside)
            XCTAssertTrue(gameplay.isRunningFrames)
            XCTAssertFalse(gameplay.isShowingPaused)
            let deadline = Date().addingTimeInterval(2)
            while runtime.frames == frozen, Date() < deadline {
                RunLoop.main.run(until: Date().addingTimeInterval(0.01))
            }
            XCTAssertGreaterThan(runtime.frames, frozen)
            XCTAssertFalse(runtime.failedFrame)
            XCTAssertEqual(audio.testMixerVolume, 0)

            audio.testCalls = [connected, connected]
            postAudioNotification(AVAudioSession.interruptionNotification, [
                AVAudioSessionInterruptionTypeKey: AVAudioSession.InterruptionType.ended.rawValue,
            ])
            audio.testCalls = [connected]
            XCTAssertTrue(gameplay.isRunningFrames)
            XCTAssertEqual(audio.testMixerVolume, 0)
            audio.testCalls = []
            XCTAssertEqual(audio.testMixerVolume, normal)
            XCTAssertTrue(gameplay.isRunningFrames)

            audio.testCalls = [connected]
            gameplay.sceneDidEnterBackground()
            audio.testCalls = []
            postAudioNotification(AVAudioSession.interruptionNotification, [
                AVAudioSessionInterruptionTypeKey: AVAudioSession.InterruptionType.ended.rawValue,
            ])
            XCTAssertFalse(gameplay.isRunningFrames, "Ending a call never starts a background game")
        }
    }
    #endif

    func testHeadphonesComingOutPauseButOtherRouteChangesDoNot() {
        let (gameplay, runtime, _) = makeGameplay(policy: .always)
        postAudioNotification(AVAudioSession.routeChangeNotification, [
            AVAudioSessionRouteChangeReasonKey: AVAudioSession.RouteChangeReason.newDeviceAvailable.rawValue,
        ])
        XCTAssertTrue(gameplay.isRunningFrames, "a device arriving doesn't interrupt play")

        postAudioNotification(AVAudioSession.routeChangeNotification, [
            AVAudioSessionRouteChangeReasonKey: AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue,
        ], until: !gameplay.isRunningFrames)
        XCTAssertFalse(gameplay.isRunningFrames)
        XCTAssertTrue(gameplay.isShowingPaused)
        XCTAssertFalse(runtime.failedFrame)
    }

    func testAnInterruptionReportedForAnEndedSuspensionDoesNotPause() {
        let (gameplay, _, _) = makeGameplay(policy: .always)
        postAudioNotification(AVAudioSession.interruptionNotification, [
            AVAudioSessionInterruptionTypeKey: AVAudioSession.InterruptionType.began.rawValue,
            AVAudioSessionInterruptionReasonKey: AVAudioSession.InterruptionReason.appWasSuspended.rawValue,
        ])
        XCTAssertTrue(gameplay.isRunningFrames)
        XCTAssertFalse(gameplay.isShowingPaused)
    }

    func testAnInterruptionInTheBackgroundLeavesResumeGamesInCharge() {
        let (gameplay, runtime, _) = makeGameplay(policy: .always)
        gameplay.sceneWillDeactivate()
        gameplay.sceneDidEnterBackground()
        postAudioNotification(AVAudioSession.interruptionNotification, [
            AVAudioSessionInterruptionTypeKey: AVAudioSession.InterruptionType.began.rawValue,
        ])
        gameplay.sceneDidActivate()
        XCTAssertEqual(runtime.foregrounds, 1)
        XCTAssertTrue(gameplay.isRunningFrames, "a call that sent the app away doesn't also pause it")
    }

    func testDeactivatingLetsGoOfHeldButtons() {
        let (gameplay, _, monitor) = makeGameplay()
        monitor.onInputChanged?(EmulatorInputState(a: true, start: true))
        XCTAssertTrue(gameplay.heldInput.a)

        gameplay.sceneWillDeactivate()
        XCTAssertEqual(gameplay.heldInput, EmulatorInputState())
    }

    func testOpeningGameMenuStopsFramesAndReleasesHeldButtons() {
        let (gameplay, runtime, monitor) = makeGameplay()
        let deadline = Date().addingTimeInterval(2)
        while runtime.frames == 0, Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.01))
        }
        XCTAssertGreaterThan(runtime.frames, 0, "the test starts with a running game")
        monitor.onInputChanged?(EmulatorInputState(a: true, start: true))

        let items = gameplay.prepareGameMenu()
        XCTAssertFalse(gameplay.isRunningFrames)
        XCTAssertTrue(gameplay.isShowingPaused)
        XCTAssertEqual(gameplay.heldInput, EmulatorInputState())
        XCTAssertTrue(items.allActions.contains { $0.title == "Resume" })
        XCTAssertFalse(items.allActions.contains { $0.title == "Pause" })
        let frozen = runtime.frames
        RunLoop.current.run(until: Date().addingTimeInterval(0.06))
        XCTAssertEqual(runtime.frames, frozen, "the game does not advance behind its menu")
        XCTAssertFalse(runtime.failedFrame)
    }

    func testMenuSettingsOpenOverThePausedGameAndApplyLive() throws {
        let (gameplay, runtime, _) = makeGameplay()
        XCTAssertFalse(
            gameplay.prepareGameMenu().contains { ($0 as? UIAction)?.title == "Settings" },
            "without a place to save settings the menu leaves them out"
        )
        var opened = 0
        gameplay.onOpenSettings = { opened += 1 }
        let settings = try XCTUnwrap(gameplay.prepareGameMenu().compactMap { $0 as? UIAction }.first { $0.title == "Settings" })
        let button = UIButton(type: .system)
        button.addAction(settings, for: .touchUpInside)
        button.sendActions(for: .touchUpInside)
        XCTAssertEqual(opened, 1)

        gameplay.setCoveredBySheet(true)
        gameplay.applyDisplaySettings(controlStyle: .playtiles, screenScaling: .fill, lcdFilter: .lcd1x, frameBlending: .blend)
        XCTAssertEqual(gameplay.touchControlStyle, .playtiles)
        let frozen = runtime.frames
        RunLoop.current.run(until: Date().addingTimeInterval(0.06))
        XCTAssertEqual(runtime.frames, frozen, "changing settings leaves the game paused")
        gameplay.setCoveredBySheet(false)
        XCTAssertFalse(gameplay.isRunningFrames, "the player resumes when ready")
        XCTAssertTrue(gameplay.isShowingPaused)
    }

    func testControllerFaceAndStartSelectButtonsResumeTheOverlayAndConsumeThePress() {
        for press in [EmulatorInputState(a: true), .init(b: true), .init(start: true), .init(select: true)] {
            let (gameplay, runtime, monitor) = makeGameplay()
            _ = gameplay.prepareGameMenu()
            monitor.onInputChanged?(press)
            XCTAssertTrue(gameplay.isRunningFrames)
            XCTAssertFalse(gameplay.isShowingPaused)
            XCTAssertEqual(gameplay.heldInput, .init())
            monitor.onInputChanged?(press)
            XCTAssertEqual(gameplay.heldInput, .init())
            monitor.onInputChanged?(.init())
            monitor.onInputChanged?(press)
            XCTAssertEqual(gameplay.heldInput, press)
            XCTAssertFalse(runtime.failedFrame)
        }
    }

    func testControllerResumeWaitsForSettingsToCloseAndAFreshPress() {
        let (gameplay, _, monitor) = makeGameplay()
        gameplay.setCoveredBySheet(true)
        monitor.onInputChanged?(.init(a: true))
        XCTAssertFalse(gameplay.isRunningFrames)
        gameplay.setCoveredBySheet(false)
        monitor.onInputChanged?(.init(right: true, a: true))
        XCTAssertFalse(gameplay.isRunningFrames)
        monitor.onInputChanged?(.init())
        monitor.onInputChanged?(.init(a: true))
        XCTAssertTrue(gameplay.isRunningFrames)
    }

    func testControllerResumeCannotClearAPauseWhileTheSceneIsInactive() {
        let (gameplay, _, monitor) = makeGameplay()
        _ = gameplay.prepareGameMenu()
        gameplay.sceneWillDeactivate()
        monitor.onInputChanged?(.init(start: true))
        gameplay.sceneDidActivate()
        XCTAssertFalse(gameplay.isRunningFrames)
        XCTAssertTrue(gameplay.isShowingPaused)
        monitor.onInputChanged?(.init(start: true))
        XCTAssertFalse(gameplay.isRunningFrames)
        monitor.onInputChanged?(.init())
        monitor.onInputChanged?(.init(start: true))
        XCTAssertTrue(gameplay.isRunningFrames)
    }

    func testControllerDirectionsLeaveTheResumeOverlayPaused() {
        let (gameplay, _, monitor) = makeGameplay()
        _ = gameplay.prepareGameMenu()
        monitor.onInputChanged?(.init(up: true, right: true))
        XCTAssertFalse(gameplay.isRunningFrames)
        XCTAssertTrue(gameplay.isShowingPaused)
    }

    func testAuxiliaryControllerButtonsResumeOnlyTheExposedOverlay() {
        let (gameplay, _, monitor) = makeGameplay()
        gameplay.setCoveredBySheet(true)
        monitor.onAuxiliaryButtonPressed?()
        XCTAssertFalse(gameplay.isRunningFrames)
        gameplay.setCoveredBySheet(false)
        gameplay.sceneWillDeactivate()
        monitor.onAuxiliaryButtonPressed?()
        gameplay.sceneDidActivate()
        XCTAssertFalse(gameplay.isRunningFrames)
        monitor.onAuxiliaryButtonPressed?()
        XCTAssertTrue(gameplay.isRunningFrames)
        XCTAssertFalse(gameplay.isShowingPaused)
        XCTAssertEqual(gameplay.heldInput, .init())
    }

    private func makeShortcutGameplay(
        console: TouchConsole = .gameBoy, _ choices: [ControllerShortcutButton: ControllerShortcut] = [:]
    ) -> (GameplayViewController, StateMenuRuntime, PhysicalControllerMonitor) {
        var shortcuts = ControllerShortcuts()
        for (button, shortcut) in choices { shortcuts[button] = shortcut }
        let runtime = StateMenuRuntime()
        let monitor = PhysicalControllerMonitor(connectedControllers: { [] })
        let gameplay = GameplayViewController(
            runtime: runtime, autoResumePolicy: .always, console: console, controllerShortcuts: shortcuts, controllerMonitor: monitor
        )
        gameplay.loadViewIfNeeded()
        return (gameplay, runtime, monitor)
    }

    func testTheRightTriggerFastForwardsWhileHeld() {
        let (gameplay, _, monitor) = makeShortcutGameplay()
        monitor.onShortcutButtonChanged?(.rightTrigger, true)
        XCTAssertTrue(gameplay.isFastForwarding)
        monitor.onShortcutButtonChanged?(.rightTrigger, false)
        XCTAssertFalse(gameplay.isFastForwarding)

        monitor.onShortcutButtonChanged?(.rightTrigger, true)
        gameplay.sceneWillDeactivate()
        gameplay.sceneDidActivate()
        XCTAssertFalse(gameplay.isFastForwarding, "a trigger let go while the app was away isn't reported")
    }

    func testLettingGoOfFastForwardReturnsToSlowMotion() {
        let (gameplay, _, monitor) = makeShortcutGameplay()
        gameplay.plus = .fixed(ownsPlus: true)
        gameplay.chooseSlowMotion(.half)
        monitor.onShortcutButtonChanged?(.rightTrigger, true)
        XCTAssertTrue(gameplay.isFastForwarding)
        monitor.onShortcutButtonChanged?(.rightTrigger, false)
        XCTAssertFalse(gameplay.isFastForwarding)
        XCTAssertEqual(gameplay.slowMotionSpeed, .half)
    }

    func testAFastForwardShortcutStaysOnUntilPressedAgain() {
        let (gameplay, _, monitor) = makeShortcutGameplay([.rightStick: .fastForward])
        for isOn in [true, false] {
            monitor.onShortcutButtonChanged?(.rightStick, true)
            monitor.onShortcutButtonChanged?(.rightStick, false)
            XCTAssertEqual(gameplay.isFastForwarding, isOn)
        }
    }

    func testShoulderShortcutsQuickSaveAndQuickLoadOncePerPress() {
        let (gameplay, runtime, monitor) = makeShortcutGameplay([.leftShoulder: .quickLoad, .rightShoulder: .quickSave])
        monitor.onInputChanged?(.init(l: true))
        XCTAssertNil(runtime.loaded, "there is no Quick Save yet")
        monitor.onInputChanged?(.init(r: true))
        let saved = runtime.quick
        XCTAssertNotNil(saved)
        monitor.onInputChanged?(.init(a: true, r: true))
        XCTAssertEqual(runtime.quick, saved, "a held shoulder saves once")
        monitor.onInputChanged?(.init(l: true))
        XCTAssertEqual(runtime.loaded, saved)
        XCTAssertTrue(gameplay.isRunningFrames)
        gameplay.undoLoadedState?()
        XCTAssertEqual(runtime.undid, 1)
        XCTAssertNil(gameplay.undoLoadedState, "one load has one Undo")
        XCTAssertTrue(gameplay.isRunningFrames)
    }

    func testShouldersStayLAndRInAGameBoyAdvanceGame() {
        let (gameplay, runtime, monitor) = makeShortcutGameplay(console: .gameBoyAdvance, [.leftShoulder: .fastForward, .rightShoulder: .quickSave])
        monitor.onInputChanged?(.init(l: true, r: true))
        XCTAssertEqual(gameplay.heldInput, .init(l: true, r: true))
        XCTAssertFalse(gameplay.isFastForwarding)
        XCTAssertNil(runtime.quick)
    }

    func testAShortcutButtonOnThePausedOverlayOnlyResumes() {
        let (gameplay, runtime, monitor) = makeShortcutGameplay([.rightShoulder: .quickSave, .leftStick: .quickSave])
        let presses: [() -> Void] = [
            { monitor.onInputChanged?(.init(r: true)) },
            { monitor.onShortcutButtonChanged?(.leftStick, true) },
        ]
        for press in presses {
            _ = gameplay.prepareGameMenu()
            press()
            XCTAssertTrue(gameplay.isRunningFrames)
            XCTAssertNil(runtime.quick)
            monitor.onInputChanged?(.init())
        }
        gameplay.setCoveredBySheet(true)
        monitor.onShortcutButtonChanged?(.leftStick, true)
        XCTAssertNil(runtime.quick, "nothing saves under a sheet")
        gameplay.setCoveredBySheet(false)
        monitor.onShortcutButtonChanged?(.leftStick, true)
        XCTAssertTrue(gameplay.isRunningFrames)
        XCTAssertNil(runtime.quick, "the sheet left the game paused, so this press resumes it")
        monitor.onShortcutButtonChanged?(.leftStick, true)
        XCTAssertNotNil(runtime.quick)
    }

    func testPhysicalStartMenuButtonResumesTheExposedOverlayOncePerPress() {
        let (gameplay, _, monitor) = makeGameplay()
        _ = gameplay.prepareGameMenu()
        monitor.onMenuChanged?(true)
        XCTAssertTrue(gameplay.isRunningFrames)
        XCTAssertFalse(gameplay.isShowingPaused)
        XCTAssertFalse(gameplay.isGameMenuOpen)
        _ = gameplay.prepareGameMenu()
        monitor.onMenuChanged?(true)
        XCTAssertFalse(gameplay.isRunningFrames)
        monitor.onMenuChanged?(false)
        monitor.onMenuChanged?(true)
        XCTAssertTrue(gameplay.isRunningFrames)
    }

    func testPhysicalStartMenuButtonCannotResumeBehindSettings() {
        let (gameplay, _, monitor) = makeGameplay()
        gameplay.setCoveredBySheet(true)
        monitor.onMenuChanged?(true)
        XCTAssertFalse(gameplay.isRunningFrames)
        gameplay.setCoveredBySheet(false)
        monitor.onMenuChanged?(true)
        XCTAssertFalse(gameplay.isRunningFrames)
        monitor.onMenuChanged?(false)
        monitor.onMenuChanged?(true)
        XCTAssertTrue(gameplay.isRunningFrames)
    }

    func testTouchButtonsResumeTheOverlayAndConsumeThePress() {
        for press in [EmulatorInputState(a: true), .init(b: true), .init(start: true), .init(select: true)] {
            let (gameplay, runtime, _) = makeGameplay()
            _ = gameplay.prepareGameMenu()
            gameplay.sendTouchInput(press)
            XCTAssertTrue(gameplay.isRunningFrames)
            XCTAssertFalse(gameplay.isShowingPaused)
            XCTAssertEqual(gameplay.heldInput, .init())
            gameplay.sendTouchInput(press)
            XCTAssertEqual(gameplay.heldInput, .init())
            gameplay.sendTouchInput(.init())
            gameplay.sendTouchInput(press)
            XCTAssertEqual(gameplay.heldInput, press)
            XCTAssertFalse(runtime.failedFrame)
        }
    }

    func testTouchDirectionsLeaveTheResumeOverlayPaused() {
        let (gameplay, _, _) = makeGameplay()
        _ = gameplay.prepareGameMenu()
        gameplay.sendTouchInput(.init(up: true, right: true))
        XCTAssertFalse(gameplay.isRunningFrames)
        XCTAssertTrue(gameplay.isShowingPaused)
    }

    func testTouchResumeWaitsForSettingsToCloseAndAFreshPress() {
        let (gameplay, _, _) = makeGameplay()
        gameplay.setCoveredBySheet(true)
        gameplay.sendTouchInput(.init(a: true))
        XCTAssertFalse(gameplay.isRunningFrames)
        gameplay.setCoveredBySheet(false)
        gameplay.sendTouchInput(.init(right: true, a: true))
        XCTAssertFalse(gameplay.isRunningFrames)
        gameplay.sendTouchInput(.init())
        gameplay.sendTouchInput(.init(a: true))
        XCTAssertTrue(gameplay.isRunningFrames)
    }

    func testResumeSitsOnTheGamePictureOnBothLayouts() {
        for style in [TouchControlStyle.gameBoy, .playtiles] {
            let (gameplay, _, _) = makeGameplay(policy: .never)
            gameplay.view.frame = CGRect(x: 0, y: 0, width: 393, height: 852)
            gameplay.applyDisplaySettings(controlStyle: style, screenScaling: .integer, lcdFilter: .off, frameBlending: .off)
            // The first pass lays out the controls, whose new layout moves the overlay.
            gameplay.view.layoutIfNeeded()
            gameplay.view.layoutIfNeeded()

            let picture = gameplay.gamePictureFrame
            let overlay = gameplay.pausedOverlayFrame
            XCTAssertGreaterThan(picture.width, 0, "\(style)")
            XCTAssertEqual(overlay.midX, picture.midX, accuracy: 0.5, "\(style)")
            XCTAssertEqual(overlay.midY, picture.midY, accuracy: 0.5, "\(style)")
            XCTAssertTrue(picture.contains(overlay), "\(style): Resume stays clear of the controls")
        }
    }

    func testMenuPauseSurvivesSceneChangesUntilResume() throws {
        let (gameplay, runtime, _) = makeGameplay(policy: .always)
        let items = gameplay.prepareGameMenu()
        gameplay.sceneWillDeactivate()
        gameplay.sceneDidActivate()
        gameplay.sceneWillDeactivate()
        gameplay.sceneDidEnterBackground()
        gameplay.sceneDidActivate()
        XCTAssertFalse(gameplay.isRunningFrames)
        XCTAssertTrue(gameplay.isShowingPaused)
        XCTAssertEqual(runtime.foregrounds, 0)

        let resume = try XCTUnwrap(items.allActions.first { $0.title == "Resume" })
        let button = UIButton(type: .system)
        button.addAction(resume, for: .touchUpInside)
        let frozen = runtime.frames
        button.sendActions(for: .touchUpInside)
        XCTAssertTrue(gameplay.isRunningFrames)
        XCTAssertFalse(gameplay.isShowingPaused)
        let deadline = Date().addingTimeInterval(2)
        while runtime.frames == frozen, Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.01))
        }
        XCTAssertGreaterThan(runtime.frames, frozen, "Resume advances frames again")
        XCTAssertFalse(runtime.failedFrame)
    }
}

final class GameplayPauseReasonsTests: XCTestCase {
    func testFramesRunOnlyWithNoReason() {
        var reasons = GameplayPauseReasons()
        XCTAssertTrue(reasons.shouldRun)
        reasons.inactive = true
        XCTAssertFalse(reasons.shouldRun)
        reasons.byPlayer = true
        reasons.inactive = false
        XCTAssertFalse(reasons.shouldRun, "becoming active doesn't undo the player's pause")
        XCTAssertTrue(reasons.showsPausedOverlay)
    }

    func testHoldsReleaseOnlyTheirOwn() {
        var reasons = GameplayPauseReasons()
        reasons.holds += 1
        reasons.holds += 1
        reasons.holds -= 1
        XCTAssertFalse(reasons.shouldRun, "one hold is still in place")
        XCTAssertFalse(reasons.showsPausedOverlay, "a hold is brief and needs no overlay")
        reasons.holds -= 1
        XCTAssertTrue(reasons.shouldRun)
    }
}

/// Allows access at once and records each request and start.
@MainActor
private final class LaunchCameraSource: GameplayCameraSource {
    var requests = 0
    var starts: [GameplayCameraPosition] = []

    func requestAccess() async -> Bool {
        requests += 1
        return true
    }

    func start(
        position: GameplayCameraPosition, rotationAngle: Double,
        receive: @escaping @Sendable (CameraFrame) -> Void,
        failure: @escaping @Sendable () -> Void
    ) {
        starts.append(position)
    }

    func stop() {}
}

/// Throws on a frame while paused, as the real sessions do, and counts lifecycle calls.
private class LifecycleRuntime: GameplayRuntime, @unchecked Sendable {
    var cameraAvailable = false
    var hasCamera: Bool { cameraAvailable }
    var lightSensorAvailable = false
    var hasLightSensor: Bool { lightSensorAvailable }
    private var paper: [PrinterOutput] = []
    func enqueuePrint(_ page: PrinterOutput) { lock.withLock { paper.append(page) } }
    func drainPrinterOutput() throws -> [PrinterOutput] {
        lock.withLock {
            defer { paper.removeAll() }
            return paper
        }
    }
    var printerAvailable = false
    var supportsPrinter: Bool { printerAvailable }
    private(set) var sunlight: Sunlight?
    func setSunlight(_ sunlight: Sunlight) throws { self.sunlight = sunlight }
    private let lock = NSLock()
    private var paused = false
    private var backgroundCount = 0
    private var foregroundCount = 0
    private var failed = false
    private var frameCount = 0
    private(set) var buttonBounce = true
    func setButtonBounce(_ enabled: Bool) throws { buttonBounce = enabled }
    private(set) var superGameBoyBorder = false
    func setSuperGameBoyBorder(_ enabled: Bool) throws { superGameBoyBorder = enabled }
    private(set) var audioFilter = AudioFilter.accurate
    func setAudioFilter(_ filter: AudioFilter) throws { audioFilter = filter }
    private var displayOptions: (correction: ColorCorrection, palette: ScreenPalette, advance: AdvanceColors)?
    var displaySettings: (correction: ColorCorrection, palette: ScreenPalette, advance: AdvanceColors)? {
        lock.withLock { displayOptions }
    }
    struct NotRunning: Error {}

    var backgrounds: Int { lock.withLock { backgroundCount } }
    var foregrounds: Int { lock.withLock { foregroundCount } }
    var failedFrame: Bool { lock.withLock { failed } }
    var frames: Int { lock.withLock { frameCount } }
    var captureFrame: EmulatorVideoFrame?
    var frameAvailable: () -> Bool = { true }
    var currentFrame: EmulatorVideoFrame? { frameAvailable() ? captureFrame : nil }
    var playtimeSeconds: Double { 0 }

    func stepFrame(input: EmulatorInputState) throws -> EmulatorVideoFrame {
        try lock.withLock {
            if paused {
                failed = true
                throw NotRunning()
            }
            frameCount += 1
        }
        return EmulatorVideoFrame(width: 160, height: 144, bgra8888: Data(count: 160 * 144 * 4), emulatedNanoseconds: 16_742_706)
    }

    func drainAudio(maxFrames: Int) throws -> [StereoSample] { [] }
    func serializedState() throws -> Data { Data() }
    func setSpeed(_ speed: EmulationSpeed) throws {}
    func setDisplaySettings(
        colorCorrection: ColorCorrection,
        dmgPalette: ScreenPalette,
        advanceColors: AdvanceColors
    ) throws -> EmulatorVideoFrame? {
        lock.withLock {
            displayOptions = (colorCorrection, dmgPalette, advanceColors)
            refreshes += 1
        }
        return nil
    }
    private var refreshes = 0
    /// How many times the picture was drawn again from the game as it stands.
    var pictureRefreshes: Int { lock.withLock { refreshes } }
    func consumeRumbleAmplitude() throws -> Double { 0 }
    func pause() throws { lock.withLock { paused = true } }
    func resume() throws { lock.withLock { paused = false } }
    func background() throws {
        lock.withLock {
            paused = true
            backgroundCount += 1
        }
    }
    func foreground(policy: AutoResumePolicy) throws -> Bool {
        lock.withLock {
            foregroundCount += 1
            if policy == .always { paused = false }
        }
        return policy == .always
    }
    private var stopCount = 0
    var stops: Int { lock.withLock { stopCount } }
    func stop(createAutoState: Bool) throws { lock.withLock { stopCount += 1 } }
    func stop(createAutoState: Bool, discardUnsaved: Bool) throws { lock.withLock { stopCount += 1 } }
    func flushBatteryIfChanged() throws -> Bool { false }
    private var restartCount = 0
    private var pendingModel: HardwareModel?
    var restarts: Int { lock.withLock { restartCount } }
    /// Stands in for a Model chosen in the settings sheet; a restart switches to it.
    func chooseModel(_ model: HardwareModel?) { lock.withLock { pendingModel = model } }
    func restart() throws {
        lock.withLock {
            restartCount += 1
            pendingModel = nil
        }
    }
    func changedHardwareModel() -> HardwareModel? { lock.withLock { pendingModel } }
}

@MainActor
private final class MenuDismissalAnimator: NSObject, UIContextMenuInteractionAnimating {
    var previewViewController: UIViewController? { nil }
    private var completions: [() -> Void] = []

    func addAnimations(_ animations: @escaping () -> Void) { animations() }
    func addCompletion(_ completion: @escaping () -> Void) { completions.append(completion) }

    func complete() {
        let pending = completions
        completions.removeAll()
        for completion in pending { completion() }
    }
}

private final class StateMenuRuntime: LifecycleRuntime, SaveStateRuntime, @unchecked Sendable {
    private let saved: [SaveState] = [
        SaveState(id: UUID(), buildID: UUID(), saveProfileID: UUID(), core: .init(identifier: "test", version: "1"),
            stateSerializationVersion: "1", stateAssetID: UUID(), kind: .auto, isPinned: true, isTimed: true, playtimeSeconds: 0, createdAt: Date()),
        SaveState(id: UUID(), buildID: UUID(), saveProfileID: UUID(), core: .init(identifier: "test", version: "1"),
            stateSerializationVersion: "1", stateAssetID: UUID(), kind: .slot, slot: 2, isPinned: true, playtimeSeconds: 0, createdAt: Date()),
        SaveState(id: UUID(), buildID: UUID(), saveProfileID: UUID(), core: .init(identifier: "test", version: "1"),
            stateSerializationVersion: "1", stateAssetID: UUID(), kind: .slot, slot: 5, playtimeSeconds: 0, createdAt: Date()),
        SaveState(id: UUID(), buildID: UUID(), saveProfileID: UUID(), core: .init(identifier: "test", version: "1"),
            stateSerializationVersion: "1", stateAssetID: UUID(), kind: .manual, isPinned: true, label: "Pinned manual", playtimeSeconds: 0, createdAt: Date()),
    ]
    func saveCrashRecoveryIfDue() throws -> Bool { false }
    func saveTimedStateIfDue() throws -> Bool { false }
    func resetTimedStateInterval() {}
    func saveManualState(label: String?) throws -> SaveState { throw NotRunning() }
    private(set) var quick: SaveState?
    var refusesQuickSave = false
    func saveQuickState() throws -> SaveState {
        if refusesQuickSave { throw NotRunning() }
        let state = SaveState(id: UUID(), buildID: UUID(), saveProfileID: UUID(), core: .init(identifier: "test", version: "1"),
            stateSerializationVersion: "1", stateAssetID: UUID(), kind: .quick, playtimeSeconds: 0, createdAt: Date())
        quick = state
        return state
    }
    func saveSlotState(slot: Int) throws -> SaveState { throw NotRunning() }
    func saveStates() throws -> [SaveState] { saved + [quick].compactMap { $0 } }
    private(set) var loaded: SaveState?
    private(set) var refreshesBeforeLoad: Int?
    private(set) var framesBeforeLoad: Int?
    var rollsBackSave = false
    private(set) var loadedKeepingCopy: SaveState?
    func loadState(_ saveState: SaveState) throws {
        refreshesBeforeLoad = pictureRefreshes
        framesBeforeLoad = frames
        loaded = saveState
    }
    private(set) var undid = 0
    func undoLoadingState() throws { undid += 1 }
    func loadingWouldRollBackSave(_ saveState: SaveState) throws -> Bool { rollsBackSave }
    func loadStateKeepingCopy(_ saveState: SaveState) throws -> SaveProfile? {
        guard rollsBackSave else { throw NotRunning() }
        loadedKeepingCopy = saveState
        return nil
    }
    func thumbnailData(for state: SaveState) -> Data? { nil }
}

private extension Array where Element == UIMenuElement {
    /// The full rows a player sees, in release builds, without the rows of buttons.
    var menuRows: [UIMenuElement] {
        flatMap { element -> [UIMenuElement] in
            guard let menu = element as? UIMenu, menu.options.contains(.displayInline) else { return [element] }
            return menu.preferredElementSize == .medium ? [] : menu.children
        }.filter { $0.title != "Crash App (Debug)" }
    }

    var allMenus: [UIMenu] {
        flatMap { element -> [UIMenu] in
            guard let menu = element as? UIMenu else { return [] }
            return [menu] + menu.children.allMenus
        }
    }

    /// Every action in the menu, including those in inline groups and submenus.
    var allActions: [UIAction] {
        flatMap { element -> [UIAction] in
            if let menu = element as? UIMenu { return menu.children.allActions }
            return (element as? UIAction).map { [$0] } ?? []
        }
    }
}
