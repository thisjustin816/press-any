import XCTest
@testable import PressAny

final class PlusPriceNoticeTests: XCTestCase {
    func testItShowsOnlyToSomeoneKnownNotToOwnPlusUntilClosed() {
        XCTAssertTrue(shows())
        XCTAssertFalse(shows(closed: true))
        XCTAssertFalse(shows(ownership: PlusOwnership(true)))
        XCTAssertFalse(shows(ownership: PlusOwnership(false, resolved: false)), "the App Store hasn't answered yet")
    }

    func testItLeavesAnEmptyLibraryAndAutomatedRunsAlone() {
        XCTAssertFalse(shows(hasGames: false))
        XCTAssertFalse(shows(isAutomated: true))
    }

    /// Prices differ by country, so the notice never names one.
    func testItNamesNoAmount() {
        XCTAssertNil(PlusPriceNotice.message.rangeOfCharacter(from: CharacterSet(charactersIn: "$€£¥")))
    }

    private func shows(
        closed: Bool = false, ownership: PlusOwnership = PlusOwnership(false), hasGames: Bool = true, isAutomated: Bool = false
    ) -> Bool {
        PlusPriceNotice.shows(closed: closed, ownership: ownership, hasGames: hasGames, isAutomated: isAutomated)
    }
}
