import Foundation
import XCTest
@testable import PressAny

final class WelcomeScreenTests: XCTestCase {
    private var defaults: UserDefaults!
    private var suiteName: String!

    override func setUp() {
        suiteName = "WelcomeScreenTests-\(UUID())"
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
    }

    func testItShowsOnceAndNeverAfterAnUpdate() {
        XCTAssertTrue(WelcomeScreen.showsAtLaunch(defaults: defaults, environment: [:]))
        WelcomeScreen.markShown(defaults: defaults)
        XCTAssertFalse(WelcomeScreen.showsAtLaunch(defaults: defaults, environment: [:]))

        defaults.set(1, forKey: WelcomeScreen.shownVersionKey)
        XCTAssertFalse(WelcomeScreen.showsAtLaunch(defaults: defaults, environment: [:]), "someone who saw the first version")
    }

    func testWhatsNewIsUnreadOnlyAfterAnUpdate() {
        defaults.set(3, forKey: WelcomeScreen.shownVersionKey)
        XCTAssertTrue(WhatsNew.isUnread(defaults: defaults), "someone who had the app before")
        WhatsNew.markRead(defaults: defaults)
        XCTAssertFalse(WhatsNew.isUnread(defaults: defaults))

        defaults.removeObject(forKey: WhatsNew.readVersionKey)
        WelcomeScreen.markShown(defaults: defaults)
        XCTAssertFalse(WhatsNew.isUnread(defaults: defaults), "a new player has nothing to catch up on")
    }

    func testWhatsNewReadsEveryVersionsNotesNewestFirst() throws {
        let releases = WhatsNew.releases()
        let version = try XCTUnwrap(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String)
        XCTAssertTrue(version.hasPrefix(try XCTUnwrap(releases.first).version), "this version has notes")
        XCTAssertEqual(releases.map(\.version).last, "1.1")
        XCTAssertTrue(releases.allSatisfy { !$0.notes.isEmpty })

        XCTAssertEqual(WhatsNew.notes(in: "Prints\nThey work.\n\nFixes\n- One\n- Two\n"), [
            .init(title: "Prints", text: "They work."), .init(title: "Fixes", text: "• One\n• Two"),
        ])
    }

    func testAutomatedRunsNeverSeeItAndLaterLaunchesDont() {
        XCTAssertFalse(WelcomeScreen.showsAtLaunch(defaults: defaults, environment: ["XCTestConfigurationFilePath": "/tmp/x"]))
        XCTAssertFalse(WelcomeScreen.showsAtLaunch(defaults: defaults, environment: [:]), "the system relaunching a test's app")

        let uiTest = UserDefaults(suiteName: "\(suiteName!)-ui")!
        defer { uiTest.removePersistentDomain(forName: "\(suiteName!)-ui") }
        uiTest.set(UUID().uuidString, forKey: "UITestLibrary")
        XCTAssertFalse(WelcomeScreen.showsAtLaunch(defaults: uiTest, environment: [:]))
    }
}
