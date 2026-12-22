import EmulationCore
import GameplayInput
import XCTest

final class GameBoyAdvanceLayoutTests: XCTestCase {
    private let phones: [(width: Double, height: Double, cutout: Double, bottom: Double, scale: Double)] = [
        (375, 667, 0, 0, 2), (375, 812, 50, 34, 3), (393, 852, 59, 34, 3), (402, 874, 62, 34, 3), (440, 956, 62, 34, 3),
    ]

    func testThePictureKeepsTheConsolesShapeAndEveryControlHasItsOwnPlace() throws {
        for (name, layout, size, scale) in layouts() {
            XCTAssertEqual(layout.screen.width / layout.screen.height, 1.5, accuracy: 0.001, name)
            XCTAssertGreaterThanOrEqual(layout.screen.width * scale / 240, 1, name)
            let l = try XCTUnwrap(layout.l, name), r = try XCTUnwrap(layout.r, name)
            let touches = [layout.dpadHitArea, layout.a, layout.b, layout.start, layout.select, l, r] + layout.menuAreas
            let bezel = try XCTUnwrap(layout.bezel, name)
            for (index, rect) in touches.enumerated() {
                XCTAssertGreaterThanOrEqual(rect.x, 0, name)
                XCTAssertGreaterThanOrEqual(rect.y, 0, name)
                XCTAssertLessThanOrEqual(rect.x + rect.width, size.width + 0.001, name)
                XCTAssertLessThanOrEqual(rect.y + rect.height, size.height + 0.001, name)
                XCTAssertFalse(overlaps(rect, layout.screen), "\(name) \(index)")
                for (other, neighbor) in touches.enumerated().dropFirst(index + 1) {
                    XCTAssertFalse(overlaps(rect, neighbor), "\(name) \(index), \(other)")
                }
            }
            for control in [TouchControl.l, .r] {
                let drawn = try XCTUnwrap(layout.drawnRect(control), name)
                XCTAssertFalse(overlaps(drawn, bezel), name)
                XCTAssertLessThan(drawn.y + drawn.height, layout.dpad.y, name)
            }
            XCTAssertLessThan(l.center.x, size.width / 2, name)
            XCTAssertGreaterThan(r.center.x, size.width / 2, name)
        }
    }

    func testTouchingLAndRHoldsThemAlongWithOtherButtons() throws {
        for (name, layout, _, _) in layouts() {
            let resolver = TouchInputResolver(layout: layout)
            resolver.touchBegan(id: 1, point: try XCTUnwrap(layout.l).center)
            XCTAssertEqual(resolver.input, .init(l: true), name)
            resolver.touchBegan(id: 2, point: try XCTUnwrap(layout.r).center)
            resolver.touchBegan(id: 3, point: layout.a.center)
            XCTAssertEqual(resolver.input, .init(a: true, l: true, r: true), name)
            resolver.touchEnded(id: 1)
            XCTAssertEqual(resolver.input, .init(a: true, r: true), name)
        }
    }

    func testOnlyTheGameBoyAdvanceHasShoulderButtonsAndItNeverUsesPlaytiles() {
        for (width, height) in [(393.0, 852.0), (852.0, 393.0)] {
            for style in TouchControlStyle.allCases {
                let layout = TouchControlLayout.make(style, width: width, height: height)
                XCTAssertNil(layout.l)
                XCTAssertNil(layout.r)
                XCTAssertNil(layout.drawnRect(.l))
            }
            XCTAssertEqual(
                TouchControlLayout.make(.playtiles, console: .gameBoyAdvance, width: width, height: height),
                TouchControlLayout.make(.gameBoy, console: .gameBoyAdvance, width: width, height: height)
            )
        }
    }

    private func layouts() -> [(String, TouchControlLayout, (width: Double, height: Double), Double)] {
        phones.flatMap { phone in
            ScreenScaling.allCases.flatMap { scaling in
                [
                    ("portrait \(phone.width) \(scaling)", TouchControlLayout.make(
                        .gameBoy, console: .gameBoyAdvance, width: phone.width, height: phone.height,
                        safeTop: max(phone.cutout, 20), safeBottom: phone.bottom, displayScale: phone.scale, scaling: scaling
                    ), (phone.width, phone.height), phone.scale),
                    ("landscape \(phone.height) \(scaling)", TouchControlLayout.make(
                        .gameBoy, console: .gameBoyAdvance, width: phone.height, height: phone.width,
                        safeBottom: phone.bottom == 0 ? 0 : 21, safeLeft: phone.cutout, safeRight: phone.cutout,
                        displayScale: phone.scale, scaling: scaling
                    ), (phone.height, phone.width), phone.scale),
                ]
            }
        }
    }

    private func overlaps(_ first: TouchRect, _ second: TouchRect) -> Bool {
        first.x < second.x + second.width - 0.001 && second.x < first.x + first.width - 0.001
            && first.y < second.y + second.height - 0.001 && second.y < first.y + first.height - 0.001
    }
}
