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

    func testOnlyTheGameBoyAdvanceHasShoulderButtons() {
        for (width, height) in [(440.0, 956.0), (956.0, 440.0)] {
            for style in TouchControlStyle.allCases {
                let layout = TouchControlLayout.make(style, width: width, height: height)
                XCTAssertNil(layout.l)
                XCTAssertNil(layout.r)
                XCTAssertNil(layout.drawnRect(.l))
            }
        }
    }

    func testLandscapeRecreatesAGameBoyAdvance() throws {
        for (name, layout, size, _) in layouts() where size.width > size.height {
            XCTAssertEqual(layout.panel, .gameBoyAdvance, name)
            let l = try XCTUnwrap(layout.drawnRect(.l)), r = try XCTUnwrap(layout.drawnRect(.r))
            XCTAssertEqual(l.y, 0, name)
            XCTAssertEqual(r.y, 0, name)
            let start = try XCTUnwrap(layout.drawnRect(.start)), select = try XCTUnwrap(layout.drawnRect(.select))
            XCTAssertEqual(start.center.x, select.center.x, accuracy: 0.001, name)
            XCTAssertLessThan(start.y, select.y, name)
            XCTAssertGreaterThan(start.center.x, layout.dpad.center.x, name)
            XCTAssertLessThan(layout.labelPlates[.start]!.center.x, start.x, name)
            assertButtonSlope(layout, degrees: 18.6, name)
            let bezel = try XCTUnwrap(layout.bezel)
            XCTAssertGreaterThan(bezel.y + bezel.height - layout.screen.y - layout.screen.height, layout.screen.y - bezel.y, name)
        }
    }

    func testPortraitRecreatesAGameBoyAdvanceSP() throws {
        for (name, layout, size, _) in layouts() where size.width < size.height {
            XCTAssertEqual(layout.panel, .gameBoyAdvanceSP, name)
            let l = try XCTUnwrap(layout.drawnRect(.l)), r = try XCTUnwrap(layout.drawnRect(.r))
            let hinge = try XCTUnwrap(layout.hinge), bezel = try XCTUnwrap(layout.bezel)
            XCTAssertEqual(l.x, 0, name)
            XCTAssertEqual(r.x + r.width, size.width, accuracy: 0.001, name)
            XCTAssertFalse(overlaps(hinge, l) || overlaps(hinge, r) || overlaps(hinge, bezel), name)
            let start = try XCTUnwrap(layout.drawnRect(.start)), select = try XCTUnwrap(layout.drawnRect(.select))
            XCTAssertEqual(start.center.y, select.center.y, accuracy: 0.001, name)
            XCTAssertEqual((start.center.x + select.center.x) / 2, size.width / 2, accuracy: 0.001, name)
            XCTAssertLessThan(select.x, start.x, name)
            assertButtonSlope(layout, degrees: 17.2, name)
            if let speaker = layout.speaker {
                XCTAssertFalse([layout.dpad, layout.a, layout.b, layout.start, layout.select].contains { overlaps($0, speaker) }, name)
            }
        }
    }

    func testPlaytilesHasLAndRClearOfThePhysicalTiles() throws {
        // The phones wide enough for a Playtiles.
        for (width, height) in [(414.0, 896.0), (428, 926), (430, 932), (440, 956)] {
            for scaling in ScreenScaling.allCases {
                let portrait = TouchControlLayout.make(
                    .playtiles, console: .gameBoyAdvance, width: width, height: height, safeTop: 59, safeBottom: 34, scaling: scaling
                )
                let landscape = TouchControlLayout.make(
                    .playtiles, console: .gameBoyAdvance, width: height, height: width,
                    safeBottom: 21, safeLeft: 59, safeRight: 59, scaling: scaling
                )
                for (layout, size) in [(portrait, (width, height)), (landscape, (height, width))] {
                    let name = "\(size) \(scaling)"
                    XCTAssertEqual(layout.screen.width / layout.screen.height, 1.5, accuracy: 0.001, name)
                    let l = try XCTUnwrap(layout.l), r = try XCTUnwrap(layout.r)
                    XCTAssertLessThan(l.center.x, layout.screen.center.x, name)
                    XCTAssertGreaterThan(r.center.x, layout.screen.center.x, name)
                    let others = [layout.dpadHitArea, layout.a, layout.b, layout.start, layout.select, layout.screen]
                        + layout.additionalButtons.map(\.area) + layout.menuAreas
                    for (rect, control) in [(l, TouchControl.l), (r, .r)] {
                        XCTAssertGreaterThanOrEqual(rect.x, 0, name)
                        XCTAssertGreaterThanOrEqual(rect.y, 0, name)
                        XCTAssertLessThanOrEqual(rect.x + rect.width, size.0 + 0.001, name)
                        XCTAssertFalse(others.contains { overlaps($0, rect) }, "\(name) \(control)")
                        XCTAssertGreaterThanOrEqual(try XCTUnwrap(layout.drawnRect(control)).height, 20, name)
                    }
                    let resolver = TouchInputResolver(layout: layout)
                    resolver.touchBegan(id: 1, point: l.center)
                    resolver.touchBegan(id: 2, point: r.center)
                    XCTAssertEqual(resolver.input, .init(l: true, r: true), name)
                }
                // The tile's body starts at the guide's far edge: below it in portrait, and in
                // landscape 40 mm to the left of each guide.
                let bar = try XCTUnwrap(portrait.alignmentGuide).bar
                for control in [TouchControl.l, .r] {
                    let drawn = try XCTUnwrap(portrait.drawnRect(control))
                    XCTAssertGreaterThanOrEqual(drawn.y, bar.y)
                    XCTAssertLessThanOrEqual(drawn.y + drawn.height, bar.y + bar.height)
                }
                let guides = [try XCTUnwrap(landscape.alignmentGuide)] + landscape.additionalAlignmentGuides
                for (guide, control) in zip(guides, [TouchControl.l, .r]) {
                    let drawn = try XCTUnwrap(landscape.drawnRect(control))
                    XCTAssertEqual(drawn.center.x, guide.bar.center.x, accuracy: 0.001)
                    XCTAssertEqual(drawn.width, guide.bar.height, accuracy: 0.001)
                    XCTAssertLessThan(drawn.y + drawn.height, guide.bar.center.y - guide.bar.width / 2)
                }
                // L and R are all that a Game Boy Advance adds to the tiles' own buttons.
                let gameBoy = TouchControlLayout.make(
                    .playtiles, width: height, height: width, safeBottom: 21, safeLeft: 59, safeRight: 59, scaling: scaling
                )
                XCTAssertEqual(landscape.additionalButtons.map(\.control), gameBoy.additionalButtons.map(\.control))
            }
        }
    }

    private func assertButtonSlope(_ layout: TouchControlLayout, degrees: Double, _ name: String) {
        let a = layout.drawnRect(.a)!.center, b = layout.drawnRect(.b)!.center
        XCTAssertEqual(atan2(b.y - a.y, a.x - b.x) * 180 / .pi, degrees, accuracy: 0.5, name)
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
