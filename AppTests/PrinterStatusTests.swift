import EmulationCore
import XCTest
@testable import PressAny

@MainActor
final class PrinterStatusTests: XCTestCase {
    func testActivityTransitionsToAReadyPrintThatSurvivesIdleUntilDismissed() {
        let status = PrinterStatus()
        var changes: [PrinterStatus.State] = []
        status.onChange = { changes.append($0) }
        XCTAssertEqual(status.state, .hidden)
        status.showActivity(.receiving)
        XCTAssertEqual(status.state, .working("Receiving print…", page: nil))
        status.showActivity(.printing)
        XCTAssertEqual(status.state, .working("Printing…", page: nil))
        status.showReadyPrint()
        status.showActivity(.idle)
        XCTAssertEqual(status.state, .ready)
        status.dismissReadyPrint()
        XCTAssertEqual(status.state, .hidden)
        XCTAssertEqual(changes, [.working("Receiving print…", page: nil), .working("Printing…", page: nil), .ready, .hidden])
    }

    func testANewJobReplacesTheReadyPrintAndIdleClearsProgress() {
        let status = PrinterStatus()
        status.showReadyPrint()
        status.showActivity(.printing)
        XCTAssertEqual(status.state, .working("Printing…", page: nil))
        status.showActivity(.idle)
        XCTAssertEqual(status.state, .hidden)
    }

    func testReadyWaitsOutTheIdleGapBetweenPages() async throws {
        let status = PrinterStatus()
        status.settleDelay = .milliseconds(50)
        status.showActivity(.printing)
        status.showActivity(.idle)
        status.printReceived()
        status.showActivity(.receiving)
        try await Task.sleep(for: .milliseconds(120))
        XCTAssertEqual(status.state, .working("Receiving page 2…", page: 2))
        status.printReceived()
        status.showActivity(.printing)
        XCTAssertEqual(status.state, .working("Printing page 3…", page: 3))
        status.showActivity(.idle)
        try await Task.sleep(for: .milliseconds(120))
        XCTAssertEqual(status.state, .ready)
        status.showActivity(.receiving)
        XCTAssertEqual(status.state, .working("Receiving print…", page: nil))
    }

    func testNewOutputBetweenActivityPollsRetiresThePreviousReadyMessage() async throws {
        let status = PrinterStatus()
        status.settleDelay = .milliseconds(10)
        status.showReadyPrint()
        status.printReceived()
        XCTAssertEqual(status.state, .hidden)
        try await Task.sleep(for: .milliseconds(120))
        XCTAssertEqual(status.state, .ready)
    }

    func testOpeningThePrintsCancelsAPendingReadyPrint() async throws {
        let status = PrinterStatus()
        status.settleDelay = .milliseconds(50)
        status.printReceived()
        status.dismissReadyPrint()
        try await Task.sleep(for: .milliseconds(120))
        XCTAssertEqual(status.state, .hidden)
    }
}
