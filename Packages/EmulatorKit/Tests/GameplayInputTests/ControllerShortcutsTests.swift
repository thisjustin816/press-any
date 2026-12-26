import Foundation
import GameplayInput
import XCTest

final class ControllerShortcutsTests: XCTestCase {
    func testOnlyTheRightTriggerDoesSomethingFromTheStart() {
        let shortcuts = ControllerShortcuts()
        for button in ControllerShortcutButton.allCases {
            XCTAssertEqual(shortcuts[button], button == .rightTrigger ? .holdFastForward : .none, "\(button)")
        }
    }

    func testChoicesSurviveStorageAndTheBuiltInOnesLeaveNothingBehind() throws {
        var shortcuts = ControllerShortcuts()
        shortcuts[.leftShoulder] = .quickSave
        shortcuts[.rightTrigger] = .none
        let stored = try JSONDecoder().decode(ControllerShortcuts.self, from: JSONEncoder().encode(shortcuts))
        XCTAssertEqual(stored[.leftShoulder], .quickSave)
        XCTAssertEqual(stored[.rightTrigger], .none, "turning the built-in shortcut off is a choice too")
        XCTAssertEqual(stored, shortcuts)

        shortcuts[.leftShoulder] = .none
        shortcuts[.rightTrigger] = .holdFastForward
        XCTAssertEqual(shortcuts, ControllerShortcuts())
    }

    func testAnActionThisVersionDoesNotKnowDoesNothing() throws {
        let stored = Data(#"{"changes":{"rightTrigger":"somethingNewer","leftStick":"quickLoad"}}"#.utf8)
        let shortcuts = try JSONDecoder().decode(ControllerShortcuts.self, from: stored)
        XCTAssertEqual(shortcuts[.rightTrigger], .none)
        XCTAssertEqual(shortcuts[.leftStick], .quickLoad)
    }

    func testShouldersAreShortcutsOnlyWhereTheGameHasNoLAndR() {
        var shortcuts = ControllerShortcuts()
        for button in ControllerShortcutButton.allCases { shortcuts[button] = .quickSave }
        let advance = ControllerShortcutButton.allCases.filter { shortcuts.action(for: $0, on: .gameBoyAdvance) == .quickSave }
        XCTAssertEqual(advance, [.rightTrigger, .leftStick, .rightStick])
        XCTAssertTrue(ControllerShortcutButton.allCases.allSatisfy { shortcuts.action(for: $0, on: .gameBoy) == .quickSave })
    }

    func testStoredNamesAreStable() {
        XCTAssertEqual(ControllerShortcut.allCases.map(\.rawValue), ["none", "holdFastForward", "fastForward", "quickSave", "quickLoad"])
        XCTAssertEqual(
            ControllerShortcutButton.allCases.map(\.rawValue),
            ["leftShoulder", "rightShoulder", "rightTrigger", "leftStick", "rightStick"]
        )
    }
}
