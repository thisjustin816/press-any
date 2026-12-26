import EmulatorDomain
import GameplayInput
import UIKit
import XCTest
@testable import PressAny

@MainActor
final class LayoutEditorTests: XCTestCase {
    func testMovingAButtonPausesTheGameAndSavesOnDone() throws {
        var saved: [CustomLayouts] = []
        let gameplay = makeGameplay { saved.append($0) }
        let picture = gameplay.gamePictureFrame
        XCTAssertNil(gameplay.layoutEditor)

        gameplay.editLayout()
        let editor = try XCTUnwrap(gameplay.layoutEditor)
        XCTAssertFalse(gameplay.isRunningFrames)
        let before = try XCTUnwrap(editor.controls.layout.drawnRect(.a))
        XCTAssertTrue(editor.nudge(.control(.a), x: -10, y: -20))
        let after = try XCTUnwrap(editor.controls.layout.drawnRect(.a))
        XCTAssertEqual(after.x, before.x - 10, accuracy: 0.001)
        XCTAssertEqual(after.y, before.y - 20, accuracy: 0.001)
        XCTAssertEqual(gameplay.gamePictureFrame, picture)
        XCTAssertTrue(saved.isEmpty, "nothing is stored before Done")

        editor.onFinish?(editor.controls.customLayouts)
        XCTAssertNil(gameplay.layoutEditor)
        XCTAssertNil(editor.superview)
        XCTAssertEqual(saved.count, 1)
        XCTAssertEqual(saved.last?[.gameBoy, landscape: false][.control(.a)], TouchPoint(x: -10, y: -20))
        XCTAssertFalse(gameplay.isRunningFrames, "the game waits for Resume")
    }

    func testMovingThePictureMovesTheGame() throws {
        let gameplay = makeGameplay { _ in }
        let picture = gameplay.gamePictureFrame
        gameplay.editLayout()
        XCTAssertTrue(try XCTUnwrap(gameplay.layoutEditor).nudge(.screen, x: 0, y: 30))
        XCTAssertEqual(gameplay.gamePictureFrame.minY, picture.minY + 30, accuracy: 0.5)
        XCTAssertEqual(gameplay.gamePictureFrame.size, picture.size)
    }

    func testCancelPutsTheLayoutBack() throws {
        let gameplay = makeGameplay { _ in XCTFail("Cancel stores nothing") }
        gameplay.editLayout()
        let editor = try XCTUnwrap(gameplay.layoutEditor)
        let before = editor.controls.layout
        editor.nudge(.control(.dpad), x: 16, y: 0)
        XCTAssertNotEqual(editor.controls.layout, before)
        editor.onFinish?(nil)
        XCTAssertNil(gameplay.layoutEditor)
        editor.controls.layoutIfNeeded()
        XCTAssertEqual(editor.controls.layout, before)
    }

    func testAFailedSaveKeepsTheEditorOpen() throws {
        let gameplay = makeGameplay { _ in throw CocoaError(.fileWriteOutOfSpace) }
        gameplay.editLayout()
        let editor = try XCTUnwrap(gameplay.layoutEditor)
        editor.nudge(.control(.b), x: 0, y: 8)
        editor.onFinish?(editor.controls.customLayouts)
        XCTAssertNotNil(gameplay.layoutEditor)
    }

    func testStoredLayoutsPlayOnlyWithPlus() throws {
        var layouts = CustomLayouts()
        layouts[.gameBoy, landscape: false][.screen] = TouchPoint(x: 0, y: 30)
        let builtIn = makeGameplay { _ in }.gamePictureFrame
        XCTAssertEqual(makeGameplay(layouts: layouts) { _ in }.gamePictureFrame.minY, builtIn.minY + 30, accuracy: 0.5)
        let locked = makeGameplay(ownsPlus: false, layouts: layouts) { _ in }
        XCTAssertEqual(locked.gamePictureFrame, builtIn)
        XCTAssertEqual(locked.customLayouts, layouts, "what the player made is kept")
        locked.editLayout()
        XCTAssertNil(locked.layoutEditor)
    }

    func testPlaytilesCannotBeEdited() {
        let gameplay = makeGameplay(style: .playtiles) { _ in }
        gameplay.editLayout()
        XCTAssertNil(gameplay.layoutEditor)
    }

    func testLayoutsAreStoredForTheAppAndResetRemovesThem() throws {
        let fixture = try LCDFixture(plus: .fixed(ownsPlus: true))
        defer { fixture.remove() }
        XCTAssertEqual(fixture.container.customLayouts(), CustomLayouts())
        var layouts = CustomLayouts()
        layouts[.gameBoyAdvance, landscape: true].screenMultiple = 4
        try fixture.container.setCustomLayouts(layouts)
        XCTAssertEqual(fixture.container.customLayouts(), layouts)
        try fixture.container.setCustomLayouts(CustomLayouts())
        XCTAssertNil(try fixture.container.repositories.settings.valueJSON(key: SettingKey.customLayouts.rawValue, scope: .app))
    }

    private func makeGameplay(
        ownsPlus: Bool = true, style: TouchControlStyle = .gameBoy, layouts: CustomLayouts = .init(),
        save: @escaping (CustomLayouts) throws -> Void
    ) -> GameplayViewController {
        let gameplay = GameplayViewController(
            runtime: RewindRuntime(), autoResumePolicy: .always, controlStyle: style,
            controllerMonitor: PhysicalControllerMonitor(connectedControllers: { [] })
        )
        gameplay.plus = .fixed(ownsPlus: ownsPlus)
        gameplay.customLayouts = layouts
        gameplay.onCustomLayoutsChange = save
        gameplay.view.frame = CGRect(x: 0, y: 0, width: 393, height: 852)
        gameplay.view.layoutIfNeeded()
        gameplay.view.layoutIfNeeded()
        return gameplay
    }
}
