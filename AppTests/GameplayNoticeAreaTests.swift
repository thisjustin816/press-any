import XCTest
@testable import PressAny

@MainActor
final class GameplayNoticeAreaTests: XCTestCase {
    private let screen = CGRect(x: 20, y: 80, width: 320, height: 288)
    private let bezel = CGRect(x: 10, y: 70, width: 340, height: 310)

    func testNoticesSitBelowTheScreenWhenTheControlsLeaveRoom() {
        let dpad = CGRect(x: 20, y: 480, width: 120, height: 120)
        let anchor = GameplayNoticeArea.anchor(screen: screen, frame: bezel, controls: [dpad], viewHeight: 800)
        XCTAssertEqual(anchor, CGPoint(x: screen.midX, y: bezel.maxY + 12))
    }

    func testNoticesMoveInsideThePictureWhenTheControlsCrowdTheScreen() {
        let dpad = CGRect(x: 20, y: bezel.maxY + 40, width: 120, height: 120)
        let anchor = GameplayNoticeArea.anchor(screen: screen, frame: bezel, controls: [dpad], viewHeight: 800)
        XCTAssertEqual(anchor, CGPoint(x: screen.midX, y: screen.minY + 8))
    }

    func testWithoutAFrameTheScreenItselfIsMeasured() {
        let dpad = CGRect(x: 20, y: screen.maxY + 100, width: 120, height: 120)
        let anchor = GameplayNoticeArea.anchor(screen: screen, frame: nil, controls: [dpad], viewHeight: 800)
        XCTAssertEqual(anchor, CGPoint(x: screen.midX, y: screen.maxY + 12))
    }

    func testControlsBesideOrAboveTheScreenDontCount() {
        // Landscape: the controls flank a picture that fills the height.
        let tall = CGRect(x: 200, y: 0, width: 400, height: 360)
        let beside = CGRect(x: 20, y: 120, width: 120, height: 120)
        let anchor = GameplayNoticeArea.anchor(screen: tall, frame: nil, controls: [beside], viewHeight: 390)
        XCTAssertEqual(anchor, CGPoint(x: tall.midX, y: tall.minY + 8))
    }

    func testTouchesBetweenNoticesReachTheControlsBeneath() {
        let area = GameplayNoticeArea(frame: CGRect(x: 0, y: 0, width: 300, height: 100))
        XCTAssertNil(area.hitTest(CGPoint(x: 150, y: 50), with: nil))
    }
}
