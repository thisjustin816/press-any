import EmulationCore
import Foundation
import GameplayInput
import XCTest

final class LayoutEditsTests: XCTestCase {
    private struct Screen {
        let name: String
        let console: TouchConsole
        let width: Double, height: Double
        let top: Double, bottom: Double, side: Double
        let scale: Double

        func layout(_ edits: LayoutEdits = .init(), style: TouchControlStyle = .gameBoy, scaling: ScreenScaling = .integer) -> TouchControlLayout {
            .make(style, console: console, width: width, height: height, safeTop: top, safeBottom: bottom,
                  safeLeft: side, safeRight: side, displayScale: scale, scaling: scaling, pictureOpensMenu: true, edits: edits)
        }
    }

    private let screens: [Screen] = [TouchConsole.gameBoy, .gameBoyAdvance].flatMap { console in
        [(375.0, 667.0, 0.0, 0.0, 2.0), (375, 812, 50, 34, 3), (393, 852, 59, 34, 3), (402, 874, 62, 34, 3), (440, 956, 62, 34, 3)]
            .flatMap { width, height, cutout, bottom, scale in
                [
                    Screen(name: "\(console) \(width) portrait", console: console, width: width, height: height,
                           top: cutout, bottom: bottom, side: 0, scale: scale),
                    Screen(name: "\(console) \(width) landscape", console: console, width: height, height: width,
                           top: 0, bottom: bottom == 0 ? 0 : 21, side: cutout, scale: scale),
                ]
            }
    }

    func testWithoutChangesTheLayoutIsTheBuiltInOne() {
        for screen in screens {
            let layout = screen.layout()
            XCTAssertTrue(layout.edits.isEmpty, screen.name)
            let expected: [TouchControl] = [.dpad, .a, .b, .start, .select]
                + (screen.console == .gameBoyAdvance ? [.l, .r] : [])
            XCTAssertEqual(layout.editableItems, expected.map(LayoutItem.control) + [.screen], screen.name)
        }
    }

    func testAMovedButtonTakesItsTouchAreaAlongAndLeavesTheOthers() throws {
        for screen in screens {
            let builtIn = screen.layout()
            var edits = LayoutEdits()
            edits[.control(.a)] = TouchPoint(x: -6, y: -30)
            let layout = screen.layout(edits)
            let before = try XCTUnwrap(builtIn.drawnRect(.a)), after = try XCTUnwrap(layout.drawnRect(.a))
            XCTAssertEqual(after.center.x, before.center.x - 6, accuracy: 0.001, screen.name)
            XCTAssertEqual(after.center.y, before.center.y - 30, accuracy: 0.001, screen.name)
            XCTAssertEqual(layout.edits, edits, screen.name)
            XCTAssertEqual(layout.drawnRect(.dpad), builtIn.drawnRect(.dpad), screen.name)
            XCTAssertEqual(layout.screen, builtIn.screen, screen.name)
            let resolver = TouchInputResolver(layout: layout)
            resolver.touchBegan(id: 1, point: after.center)
            XCTAssertEqual(resolver.input, EmulatorInputState(a: true), screen.name)
        }
    }

    func testTheMovedDPadStillReadsDirectionsFromItsCenter() throws {
        for screen in screens {
            var edits = LayoutEdits()
            edits[.control(.dpad)] = TouchPoint(x: 12, y: -20)
            let layout = screen.layout(edits)
            let pad = try XCTUnwrap(layout.drawnRect(.dpad))
            XCTAssertEqual(layout.dpad.center.x, pad.center.x, accuracy: 0.001, screen.name)
            XCTAssertEqual(layout.dpad.center.y, pad.center.y, accuracy: 0.001, screen.name)
            let resolver = TouchInputResolver(layout: layout)
            resolver.touchBegan(id: 1, point: TouchPoint(x: pad.center.x - pad.width * 0.4, y: pad.center.y))
            XCTAssertEqual(resolver.input, EmulatorInputState(left: true), screen.name)
        }
    }

    /// However far something is dragged, it stays on the screen and the logo stays free to open the menu.
    func testNothingLeavesTheScreenOrCoversTheLogo() throws {
        for screen in screens {
            let builtIn = screen.layout()
            let logo = try XCTUnwrap(builtIn.menuAreas.first)
            for item in builtIn.editableItems {
                let home = try XCTUnwrap(builtIn.extent(of: item)).center
                let targets = [(-2000.0, -2000.0), (2000, -2000), (-2000, 2000), (2000, 2000),
                               (logo.center.x - home.x, logo.center.y - home.y)]
                for (x, y) in targets {
                    var edits = LayoutEdits()
                    edits[item] = TouchPoint(x: x, y: y)
                    let layout = screen.layout(edits)
                    let place = try XCTUnwrap(layout.extent(of: item))
                    let name = "\(screen.name) \(item) \(x), \(y)"
                    XCTAssertGreaterThanOrEqual(place.x, -0.001, name)
                    XCTAssertGreaterThanOrEqual(place.y, -0.001, name)
                    XCTAssertLessThanOrEqual(place.x + place.width, screen.width + 0.001, name)
                    XCTAssertLessThanOrEqual(place.y + place.height, screen.height + 0.001, name)
                    XCTAssertFalse(overlaps(place, logo), name)
                    for step in stride(from: 0.02, through: 0.98, by: 0.12) {
                        let point = TouchPoint(x: logo.x + logo.width * step, y: logo.center.y)
                        // A built-in area may meet the logo's on a narrow screen; a moved one may not.
                        if !builtIn.isOnControl(point) { XCTAssertTrue(layout.opensMenu(at: point), name) }
                    }
                    XCTAssertEqual(screen.layout(layout.edits).extent(of: item)?.center.x ?? 0, place.center.x, accuracy: 0.5, name)
                }
            }
        }
    }

    func testNeighborsDrawnApartNeverPressTogether() throws {
        for screen in screens {
            let builtIn = screen.layout()
            let a = try XCTUnwrap(builtIn.drawnRect(.a)), start = try XCTUnwrap(builtIn.extent(of: .control(.start)))
            var edits = LayoutEdits()
            // A just above START, 4 points apart.
            edits[.control(.a)] = TouchPoint(x: start.center.x - a.center.x, y: start.y - 4 - a.height - a.y)
            let layout = screen.layout(edits)
            XCTAssertFalse(overlaps(layout.a, layout.start), screen.name)
            let resolver = TouchInputResolver(layout: layout)
            resolver.touchBegan(id: 1, point: try XCTUnwrap(layout.drawnRect(.start)).center)
            XCTAssertTrue(resolver.input.start, screen.name)
            XCTAssertFalse(resolver.input.a, screen.name)
        }
    }

    func testThePictureResizesInWholeStepsAndKeepsItsShape() throws {
        for scaling in ScreenScaling.allCases {
            for screen in screens {
                let builtIn = screen.layout(scaling: scaling)
                let shape = builtIn.screen.width / builtIn.screen.height
                let source = screen.console == .gameBoy ? 160.0 : 240.0
                for larger in [false, true] {
                    var edits = LayoutEdits(), layout = builtIn
                    while let next = layout.screenMultiple(larger: larger, console: screen.console, displayScale: screen.scale) {
                        edits.screenMultiple = next
                        let resized = screen.layout(edits, scaling: scaling)
                        let name = "\(screen.name) \(scaling) \(next)"
                        XCTAssertEqual(resized.screen.width * screen.scale, source * Double(next), accuracy: 0.001, name)
                        XCTAssertEqual(resized.screen.width / resized.screen.height, shape, accuracy: 0.001, name)
                        XCTAssertEqual(resized.screen.width > layout.screen.width, larger, name)
                        XCTAssertEqual(resized.menuAreas.last, resized.screen, "\(name): a tap on the picture follows it")
                        XCTAssertFalse(overlaps(resized.screen, try XCTUnwrap(resized.menuAreas.first)), name)
                        for value in [resized.screen.x, resized.screen.y] {
                            XCTAssertEqual((value * screen.scale).rounded(), value * screen.scale, accuracy: 0.01, name)
                        }
                        layout = resized
                    }
                    XCTAssertGreaterThanOrEqual(layout.screen.width, min(source, builtIn.screen.width) - 0.001, screen.name)
                }
            }
        }
    }

    func testTheGlassFollowsThePicture() throws {
        for screen in screens {
            let builtIn = screen.layout()
            var edits = LayoutEdits()
            edits.screenMultiple = builtIn.screenMultiple(larger: false, console: screen.console, displayScale: screen.scale)
            guard edits.screenMultiple != nil else { continue }
            let layout = screen.layout(edits)
            let before = try XCTUnwrap(builtIn.bezel), after = try XCTUnwrap(layout.bezel)
            XCTAssertEqual(layout.screen.y - after.y, builtIn.screen.y - before.y, accuracy: 0.001, screen.name)
            XCTAssertEqual(after.width - layout.screen.width, before.width - builtIn.screen.width, accuracy: 0.001, screen.name)
        }
    }

    func testASizeFromALargerPhoneIsKeptWithinThisOne() {
        for screen in screens {
            var edits = LayoutEdits()
            edits.screenMultiple = 40
            let layout = screen.layout(edits)
            XCTAssertEqual(layout.edits.screenMultiple, layout.screenMultiples?.upperBound, screen.name)
            XCTAssertLessThanOrEqual(layout.screen.width, screen.width, screen.name)
        }
    }

    func testPlaytilesStaysLinedUpWithTheTiles() {
        for screen in screens {
            var edits = LayoutEdits()
            edits[.control(.a)] = TouchPoint(x: -20, y: -20)
            edits.screenMultiple = 3
            let layout = screen.layout(edits, style: .playtiles)
            XCTAssertEqual(layout, screen.layout(style: .playtiles), screen.name)
            XCTAssertTrue(layout.editableItems.isEmpty, screen.name)
            XCTAssertNil(layout.item(at: layout.a.center), screen.name)
        }
    }

    func testAFingerPicksTheNearestControlThenThePicture() throws {
        for screen in screens {
            let layout = screen.layout()
            for item in layout.editableItems {
                XCTAssertEqual(layout.item(at: try XCTUnwrap(layout.extent(of: item)).center), item, screen.name)
            }
            XCTAssertNil(layout.item(at: try XCTUnwrap(layout.menuAreas.first).center), screen.name)
        }
    }

    func testTheHingeGoesOnceLMovesAwayFromIt() throws {
        let screen = try XCTUnwrap(screens.first { $0.console == .gameBoyAdvance && $0.width == 393 })
        XCTAssertNotNil(screen.layout().hinge)
        var edits = LayoutEdits()
        edits[.control(.l)] = TouchPoint(x: 0, y: 40)
        XCTAssertNil(screen.layout(edits).hinge)
    }

    func testEachConsoleAndOrientationKeepsItsOwnChangesWhenStored() throws {
        var layouts = CustomLayouts()
        var edits = LayoutEdits()
        edits[.control(.start)] = TouchPoint(x: 5, y: -8)
        edits[.screen] = TouchPoint(x: 0, y: 12)
        edits.screenMultiple = 6
        layouts[.gameBoy, landscape: true] = edits
        let stored = try JSONDecoder().decode(CustomLayouts.self, from: JSONEncoder().encode(layouts))
        XCTAssertEqual(stored, layouts)
        XCTAssertEqual(stored[.gameBoy, landscape: true], edits)
        XCTAssertTrue(stored[.gameBoy, landscape: false].isEmpty)
        XCTAssertTrue(stored[.gameBoyAdvance, landscape: true].isEmpty)
        layouts[.gameBoy, landscape: true] = LayoutEdits()
        XCTAssertEqual(layouts, CustomLayouts(), "a reset layout leaves nothing behind")
    }

    private func overlaps(_ a: TouchRect, _ b: TouchRect) -> Bool {
        let slack = 0.001
        return a.x + slack < b.x + b.width && b.x + slack < a.x + a.width
            && a.y + slack < b.y + b.height && b.y + slack < a.y + a.height
    }
}
