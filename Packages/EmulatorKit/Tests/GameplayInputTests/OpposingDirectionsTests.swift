import EmulationCore
import GameplayInput
import XCTest

final class OpposingDirectionsTests: XCTestCase {
    func testTheNewestOfTwoOppositeDirectionsWinsWhileBothAreHeld() {
        let left = EmulatorInputState(left: true), right = EmulatorInputState(right: true)
        let up = EmulatorInputState(up: true), down = EmulatorInputState(down: true)
        for (first, second) in [(left, right), (right, left), (up, down), (down, up)] {
            let both = EmulatorInputState(
                up: first.up || second.up, down: first.down || second.down,
                left: first.left || second.left, right: first.right || second.right
            )
            var directions = OpposingDirections()
            XCTAssertEqual(directions.resolve(first), first)
            XCTAssertEqual(directions.resolve(both), second)
            XCTAssertEqual(directions.resolve(both), second, "holding both changes nothing")
            XCTAssertEqual(directions.resolve(first), first, "the older one returns")
            XCTAssertEqual(directions.resolve(both), second, "pressing again wins again")
            XCTAssertEqual(directions.resolve(second), second)
            XCTAssertEqual(directions.resolve(both), first)
            XCTAssertEqual(directions.resolve(.init()), .init())
        }
    }

    func testTwoPressedAtOnceStillSendOnlyOne() {
        var directions = OpposingDirections()
        XCTAssertEqual(
            directions.resolve(.init(up: true, down: true, left: true, right: true)), .init(up: true, right: true)
        )
    }

    func testDiagonalsAndButtonsPassThrough() {
        var directions = OpposingDirections()
        let held = EmulatorInputState(up: true, left: true, a: true, b: true, start: true, select: true, l: true, r: true)
        XCTAssertEqual(directions.resolve(held), held)
        var slid = held
        slid.right = true
        var expected = held
        expected.left = false
        expected.right = true
        XCTAssertEqual(directions.resolve(slid), expected, "the other axis keeps its direction")
    }
}
