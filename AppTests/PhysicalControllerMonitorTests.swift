import EmulationCore
import GameController
import GameplayInput
import XCTest
@testable import PressAny

@MainActor
final class PhysicalControllerMonitorTests: XCTestCase {
    func testTheAppDeclaresExtendedGamepadSupportForSystemCustomizations() throws {
        let bundle = Bundle(for: GameplayViewController.self)
        XCTAssertEqual(bundle.object(forInfoDictionaryKey: "GCSupportsControllerUserInteraction") as? Bool, true)
        let profiles = try XCTUnwrap(bundle.object(forInfoDictionaryKey: "GCSupportedGameControllers") as? [[String: String]])
        XCTAssertTrue(profiles.contains { $0["ProfileName"] == "ExtendedGamepad" })
    }

    func testTheAppIsAGameThatIsEligibleForGameMode() throws {
        let bundle = Bundle(for: GameplayViewController.self)
        XCTAssertEqual(bundle.object(forInfoDictionaryKey: "LSApplicationCategoryType") as? String, "public.app-category.games")
        XCTAssertEqual(bundle.object(forInfoDictionaryKey: "LSSupportsGameMode") as? Bool, true)
        XCTAssertEqual(bundle.object(forInfoDictionaryKey: "GCSupportsGameMode") as? Bool, true)
    }

    func testTheControllersAAndBButtonsAreGameBoyAAndB() throws {
        try assertInput(.init(a: true)) { $0.buttonA.setValue(1) }
        try assertInput(.init(b: true)) { $0.buttonB.setValue(1) }
        try assertInput(.init(a: true, b: true)) {
            $0.buttonB.setValue(1)
            $0.buttonA.setValue(1)
        }
    }

    func testTheStickAndDpadBothReachGameplay() throws {
        try assertInput(.init(up: true, right: true)) { $0.leftThumbstick.setValueForXAxis(0.8, yAxis: 0.8) }
        try assertInput(.init(up: true, left: true)) {
            $0.leftThumbstick.setValueForXAxis(-1, yAxis: 0)
            $0.dpad.setValueForXAxis(0, yAxis: 1)
        }
        try assertInput(.init()) { $0.leftThumbstick.setValueForXAxis(0.1, yAxis: 0.1) }
    }

    func testMenuIsSeparateAndXIsStartOptionsAndYAreSelectAndShouldersAreLAndR() throws {
        try assertInput(.init()) { $0.buttonMenu.setValue(1) }
        try assertInput(.init(start: true)) { $0.buttonX.setValue(1) }
        try assertInput(.init(select: true)) { try XCTUnwrap($0.buttonOptions).setValue(1) }
        try assertInput(.init(select: true)) { $0.buttonY.setValue(1) }
        try assertInput(.init(l: true)) { $0.leftShoulder.setValue(1) }
        try assertInput(.init(r: true)) { $0.rightShoulder.setValue(1) }
    }

    func testMenuPressAndReleaseReachTheGameMenuWithoutStart() throws {
        let controller = GCController.withExtendedGamepad()
        let pad = try XCTUnwrap(controller.extendedGamepad)
        let monitor = PhysicalControllerMonitor(connectedControllers: { [] })
        var menuChanges: [Bool] = []
        var input = EmulatorInputState()
        monitor.onMenuChanged = { menuChanges.append($0) }
        monitor.onInputChanged = { input = $0 }
        monitor.selectPlayerOne(controller)
        let handler = try XCTUnwrap(pad.buttonMenu.pressedChangedHandler)
        handler(pad.buttonMenu, 1, true)
        handler(pad.buttonMenu, 0, false)
        // Each change reaches the main actor in its own Task, which a busy runner can run late.
        let deadline = Date().addingTimeInterval(2)
        while menuChanges.count < 3, Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
        XCTAssertEqual(menuChanges, [false, true, false])
        XCTAssertFalse(input.start)
    }

    func testQueuedInputFromADisconnectedControllerCannotPressAButtonAgain() throws {
        let monitor = PhysicalControllerMonitor(connectedControllers: { [] })
        let controller = GCController.withExtendedGamepad()
        let pad = try XCTUnwrap(controller.extendedGamepad)
        var lastInput: EmulatorInputState?
        var publications = 0
        monitor.onInputChanged = {
            lastInput = $0
            publications += 1
        }
        monitor.selectPlayerOne(controller)
        pad.buttonB.setValue(1)
        try XCTUnwrap(pad.valueChangedHandler)(pad, pad.buttonB)
        NotificationCenter.default.post(name: .GCControllerDidDisconnect, object: controller)
        let releasedPublications = publications

        RunLoop.main.run(until: Date().addingTimeInterval(0.05))

        XCTAssertFalse(monitor.isConnected)
        XCTAssertEqual(lastInput, .init())
        XCTAssertEqual(publications, releasedPublications)
    }

    func testTriggersAndStickPressesPublishPressesWithoutMappingThemToGameBoyInput() throws {
        let controller = GCController.withExtendedGamepad()
        let pad = try XCTUnwrap(controller.extendedGamepad)
        let monitor = PhysicalControllerMonitor(connectedControllers: { [] })
        var presses = 0
        var input = EmulatorInputState()
        monitor.onAuxiliaryButtonPressed = { presses += 1 }
        monitor.onInputChanged = { input = $0 }
        monitor.selectPlayerOne(controller)
        // The left trigger reports letting go too, since holding it rewinds.
        var leftTrigger: [Bool] = []
        monitor.onLeftTriggerChanged = { leftTrigger.append($0) }
        // So do the buttons shortcuts use, which can be held to fast forward.
        var shortcuts: [ControllerShortcutButton: [Bool]] = [:]
        monitor.onShortcutButtonChanged = { shortcuts[$0, default: []].append($1) }
        let sticks = [pad.leftThumbstickButton, pad.rightThumbstickButton].compactMap { $0 }
        for button in [pad.leftTrigger, pad.rightTrigger] + sticks {
            let handler = try XCTUnwrap(button.pressedChangedHandler)
            handler(button, 1, true)
            handler(button, 0, false)
        }
        let deadline = Date().addingTimeInterval(2)
        while shortcuts.count < 1 + sticks.count || leftTrigger.count < 2, Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
        XCTAssertEqual(presses, 0)
        XCTAssertEqual(shortcuts[.rightTrigger], [true, false])
        XCTAssertTrue(shortcuts.values.allSatisfy { $0 == [true, false] })
        XCTAssertEqual(leftTrigger, [true, false])
        XCTAssertEqual(input, .init())
        for button in [pad.dpad.up, pad.dpad.down, pad.dpad.left, pad.dpad.right,
                       pad.leftThumbstick.up, pad.leftThumbstick.down,
                       pad.rightThumbstick.left, pad.rightThumbstick.right] {
            XCTAssertNil(button.pressedChangedHandler, "directional input must not resume")
        }
    }

    func testQueuedAuxiliaryPressFromADisconnectedControllerCannotResume() throws {
        let controller = GCController.withExtendedGamepad()
        let pad = try XCTUnwrap(controller.extendedGamepad)
        let monitor = PhysicalControllerMonitor(connectedControllers: { [] })
        var presses = 0
        monitor.onShortcutButtonChanged = { if $1 { presses += 1 } }
        monitor.selectPlayerOne(controller)
        try XCTUnwrap(pad.rightTrigger.pressedChangedHandler)(pad.rightTrigger, 1, true)
        NotificationCenter.default.post(name: .GCControllerDidDisconnect, object: controller)
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        XCTAssertEqual(presses, 0)
    }

    func testDisconnectDoesNotReattachTheControllerStillInTheDiscoveryList() {
        let controller = GCController.withExtendedGamepad()
        let monitor = PhysicalControllerMonitor(connectedControllers: { [controller] })
        XCTAssertTrue(monitor.activeController === controller)

        NotificationCenter.default.post(name: .GCControllerDidDisconnect, object: controller)

        XCTAssertNil(monitor.activeController)
    }

    func testDisconnectUsesAnotherControllerFromTheDiscoveryList() throws {
        let old = GCController.withExtendedGamepad()
        let replacement = GCController.withExtendedGamepad()
        try XCTUnwrap(replacement.extendedGamepad).buttonB.setValue(1)
        let monitor = PhysicalControllerMonitor(connectedControllers: { [old, replacement] })
        var lastInput: EmulatorInputState?
        monitor.onInputChanged = { lastInput = $0 }

        NotificationCenter.default.post(name: .GCControllerDidDisconnect, object: old)

        XCTAssertTrue(monitor.activeController === replacement)
        XCTAssertEqual(lastInput, .init(b: true))
    }

    private func assertInput(
        _ expected: EmulatorInputState,
        file: StaticString = #filePath,
        line: UInt = #line,
        configure: (GCExtendedGamepad) throws -> Void
    ) throws {
        let controller = GCController.withExtendedGamepad()
        try configure(XCTUnwrap(controller.extendedGamepad))
        let monitor = PhysicalControllerMonitor(connectedControllers: { [] })
        var input: EmulatorInputState?
        monitor.onInputChanged = { input = $0 }
        monitor.selectPlayerOne(controller)
        XCTAssertEqual(input, expected, file: file, line: line)
    }
}
