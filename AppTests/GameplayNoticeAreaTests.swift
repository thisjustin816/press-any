import GameplayInput
import XCTest
@testable import PressAny

@MainActor
final class GameplayNoticeAreaTests: XCTestCase {
    private struct Phone {
        let width: Double, height: Double, top: Double, bottom: Double
    }

    /// An SE, a 6.1-inch and a 6.9-inch iPhone.
    private let phones = [
        Phone(width: 375, height: 667, top: 20, bottom: 0),
        Phone(width: 393, height: 852, top: 59, bottom: 34),
        Phone(width: 440, height: 956, top: 62, bottom: 34),
    ]

    func testNoticesSitBelowTheBezelInATallPortraitLayout() throws {
        let layout = TouchControlLayout.make(.gameBoy, width: 440, height: 956, safeTop: 62, safeBottom: 34)
        let bezel = try XCTUnwrap(layout.bezel)
        let placement = try XCTUnwrap(GameplayNoticeArea.placement(for: layout, in: bounds(440, 956, top: 62, bottom: 34)))
        XCTAssertEqual(placement.top.y, bezel.y + bezel.height + GameplayNoticeArea.gap)
        XCTAssertEqual(placement.top.x, layout.screen.x + layout.screen.width / 2, accuracy: 1)
        XCTAssertFalse(placement.isCompact)
    }

    /// A Playtile on a small phone, or across a wide one, leaves no visible room beside the
    /// picture, so those layouts may show no notices; every Game Boy layout has room.
    func testNoticesNeverCoverThePictureOrTheControls() throws {
        for console in [TouchConsole.gameBoy, .gameBoyAdvance] {
            for phone in phones {
                for style in [TouchControlStyle.gameBoy, .playtiles] {
                    for landscape in [false, true] {
                        let (width, height) = landscape ? (phone.height, phone.width) : (phone.width, phone.height)
                        let layout = landscape
                            ? TouchControlLayout.make(style, console: console, width: width, height: height, safeBottom: 21, safeLeft: phone.top, safeRight: phone.top)
                            : TouchControlLayout.make(style, console: console, width: width, height: height, safeTop: phone.top, safeBottom: phone.bottom)
                        let safe = landscape
                            ? CGRect(x: phone.top, y: 0, width: width - 2 * phone.top, height: height - 21)
                            : bounds(width, height, top: phone.top, bottom: phone.bottom)
                        let name = "\(console) \(style) \(Int(width))×\(Int(height))"
                        guard let placement = GameplayNoticeArea.placement(for: layout, in: safe) else {
                            XCTAssertEqual(style, .playtiles, "\(name) has room for notices")
                            continue
                        }
                        if style == .playtiles, let guide = layout.alignmentGuide, guide.rotation == 0 {
                            XCTAssertLessThanOrEqual(placement.top.y + GameplayNoticeArea.compactHeight, guide.bar.y + guide.bar.height,
                                                     "\(name) stays above the tile")
                        }
                        let noticeHeight = placement.isCompact ? GameplayNoticeArea.compactHeight : GameplayNoticeArea.regularHeight
                        let notice = CGRect(x: placement.top.x - placement.maxWidth / 2, y: placement.top.y, width: placement.maxWidth, height: noticeHeight)
                        XCTAssertTrue(safe.contains(notice), name)
                        for drawn in [layout.bezel ?? layout.screen, layout.screen, layout.dpad, layout.a, layout.b, layout.start, layout.select] + [TouchControl.l, .r].compactMap(layout.drawnRect) {
                            XCTAssertFalse(notice.intersects(rect(drawn)), "\(name) covers \(drawn)")
                        }
                    }
                }
            }
        }
    }

    func testAThinGapTakesACompactNotice() throws {
        let frame = CGRect(x: 0, y: 0, width: 400, height: 300)
        let controls = [CGRect(x: 0, y: frame.maxY + 50, width: 400, height: 400)]
        let placement = try XCTUnwrap(GameplayNoticeArea.placement(frame: frame, obstacles: controls, bounds: CGRect(x: 0, y: 0, width: 400, height: 800)))
        XCTAssertTrue(placement.isCompact)
        XCTAssertEqual(placement.top.y, frame.maxY + GameplayNoticeArea.compactGap)
    }

    func testWithNoRoomAnywhereThereIsNoPlacement() {
        let frame = CGRect(x: 0, y: 0, width: 400, height: 790)
        XCTAssertNil(GameplayNoticeArea.placement(frame: frame, obstacles: [], bounds: CGRect(x: 0, y: 0, width: 400, height: 800)))
    }

    func testTouchesBetweenNoticesReachTheControlsBeneath() {
        let area = GameplayNoticeArea(frame: CGRect(x: 0, y: 0, width: 300, height: 100))
        XCTAssertNil(area.hitTest(CGPoint(x: 150, y: 50), with: nil))
    }

    private func bounds(_ width: Double, _ height: Double, top: Double, bottom: Double) -> CGRect {
        CGRect(x: 0, y: top, width: width, height: height - top - bottom)
    }

    private func rect(_ r: TouchRect) -> CGRect { CGRect(x: r.x, y: r.y, width: r.width, height: r.height) }
}
