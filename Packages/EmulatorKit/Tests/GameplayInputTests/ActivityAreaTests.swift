import GameplayInput
import XCTest

final class ActivityAreaTests: XCTestCase {
    private let landscape: [(width: Double, height: Double, side: Double, bottom: Double)] = [
        (667, 375, 0, 0), (852, 393, 59, 21), (874, 402, 62, 21), (956, 440, 62, 21),
    ]

    func testTheLogoGrowsIntoFreeSpaceInLandscapeWithoutCoveringThePictureOrAControl() throws {
        for style in TouchControlStyle.allCases {
            for phone in landscape {
                for scaling in ScreenScaling.allCases {
                    let layout = TouchControlLayout.make(style, width: phone.width, height: phone.height,
                        safeBottom: phone.bottom, safeLeft: phone.side, safeRight: phone.side, scaling: scaling)
                    let bounds = TouchRect(x: phone.side, y: 0, width: phone.width - phone.side * 2,
                                           height: phone.height - phone.bottom)
                    let name = "\(style) \(phone.width)x\(phone.height) \(scaling)"
                    let logo = try XCTUnwrap(layout.menuAreas.first)
                    let area = try XCTUnwrap(layout.activityArea(width: 200, within: bounds))

                    XCTAssertGreaterThanOrEqual(area.width, 139, "\(name) leaves room for the time and Stop")
                    XCTAssertGreaterThanOrEqual(area.width, logo.width, name)
                    XCTAssertEqual(area.y, logo.y, name)
                    XCTAssertEqual(area.height, logo.height, name)
                    // The logo's own tap area may reach into the safe area; the growth never goes further.
                    XCTAssertGreaterThanOrEqual(area.x, min(bounds.x, logo.x), name)
                    XCTAssertLessThanOrEqual(area.x + area.width, max(bounds.x + bounds.width, logo.x + logo.width), name)
                    let drawn = [layout.screen] + [layout.bezel].compactMap { $0 }
                        + [TouchControl.dpad, .a, .b, .start, .select].compactMap(layout.drawnRect)
                    for rect in drawn where !overlaps(rect, logo) {
                        XCTAssertFalse(overlaps(rect, area), "\(name) grows over \(rect)")
                    }
                }
            }
        }
    }

    func testAPortraitLogoAlreadyWideEnoughStaysAsItIs() throws {
        let layout = TouchControlLayout.make(.gameBoy, width: 393, height: 852, safeTop: 59, safeBottom: 34)
        let bounds = TouchRect(x: 0, y: 59, width: 393, height: 852 - 59 - 34)
        XCTAssertEqual(layout.activityArea(width: 200, within: bounds), layout.menuAreas.first)
        XCTAssertEqual(layout.activityArea(width: 120, within: bounds), layout.menuAreas.first, "it never shrinks")
    }

    private func overlaps(_ a: TouchRect, _ b: TouchRect) -> Bool {
        a.x < b.x + b.width && a.x + a.width > b.x && a.y < b.y + b.height && a.y + a.height > b.y
    }
}
