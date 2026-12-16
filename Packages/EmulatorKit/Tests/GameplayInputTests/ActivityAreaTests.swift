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

                    XCTAssertGreaterThanOrEqual(area.width, 130, "\(name) leaves room for the A, the time and a round Stop")
                    XCTAssertEqual(area.x + area.width / 2, logo.x + logo.width / 2, accuracy: 0.001, "\(name) grows evenly from the logo")
                    XCTAssertGreaterThanOrEqual(area.width, logo.width, name)
                    XCTAssertEqual(area.y, logo.y, name)
                    XCTAssertEqual(area.height, logo.height, name)
                    // The logo's own tap area may reach into the safe area; the growth never goes further.
                    XCTAssertGreaterThanOrEqual(area.x, min(bounds.x, logo.x), name)
                    XCTAssertLessThanOrEqual(area.x + area.width, max(bounds.x + bounds.width, logo.x + logo.width), name)
                    let drawn = [layout.screen] + [layout.bezel].compactMap { $0 }
                        + [TouchControl.dpad, .a, .b, .start, .select].compactMap(layout.drawnRect)
                    for rect in drawn where !overlaps(rect, logo) {
                        XCTAssertFalse(overlaps(rect, area.insetBy(-11.999)), "\(name) grows to within 12 points of \(rect)")
                    }
                }
            }
        }
    }

    func testTheGameBoyLandscapeLogoCentersInTheColumnBesideThePicture() throws {
        for phone in landscape {
            let layout = TouchControlLayout.make(.gameBoy, width: phone.width, height: phone.height,
                safeBottom: phone.bottom, safeLeft: phone.side, safeRight: phone.side)
            let bezel = try XCTUnwrap(layout.bezel)
            let logo = try XCTUnwrap(layout.logo)
            let column = (bezel.x + bezel.width + phone.width - phone.side) / 2
            XCTAssertEqual(logo.x + logo.width / 2, column, accuracy: 0.001, "\(phone.width) centers between the bezel and the safe edge")
        }
    }

    func testTheTighterSideSetsHowFarTheCapsuleGrowsSoItStaysCentered() throws {
        let layout = TouchControlLayout.make(.gameBoy, width: 852, height: 393, safeBottom: 21, safeLeft: 59, safeRight: 59)
        let bezel = try XCTUnwrap(layout.bezel)
        let logo = try XCTUnwrap(layout.menuAreas.first)
        let center = logo.x + logo.width / 2
        // More room on the right than the bezel leaves on the left.
        let wide = try XCTUnwrap(layout.activityArea(width: 200, within: TouchRect(x: 0, y: 0, width: 852, height: 372)))
        XCTAssertEqual(wide.x, bezel.x + bezel.width + 12, accuracy: 0.001)
        XCTAssertEqual(wide.x + wide.width / 2, center, accuracy: 0.001)
        // Less room on the right than on the left.
        let edge = center + 66
        let narrow = try XCTUnwrap(layout.activityArea(width: 200, within: TouchRect(x: 0, y: 0, width: edge + 12, height: 372)))
        XCTAssertEqual(narrow.x + narrow.width, edge, accuracy: 0.001)
        XCTAssertEqual(narrow.x + narrow.width / 2, center, accuracy: 0.001)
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

private extension TouchRect {
    func insetBy(_ amount: Double) -> TouchRect {
        TouchRect(x: x - amount, y: y - amount, width: width + amount * 2, height: height + amount * 2)
    }
}
