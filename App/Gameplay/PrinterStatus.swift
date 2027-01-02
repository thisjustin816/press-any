import EmulationCore
import UIKit

/// What the Game Boy Printer is doing, for the game menu button to show: working on a job, then a
/// print ready to view once the printer stays idle.
@MainActor
final class PrinterStatus {
    enum State: Equatable {
        case hidden
        /// What the printer is doing, and from a job's second page the page it is on.
        case working(String, page: Int?)
        case ready
    }

    private(set) var state = State.hidden {
        didSet { if state != oldValue { onChange?(state) } }
    }
    var onChange: ((State) -> Void)?
    /// Multi-page prints go idle between pages, so "ready" waits for the printer to stay idle.
    var settleDelay: Duration = .milliseconds(1500)
    private var hasUnseenPrint = false
    private var activity = PrinterActivity.idle
    /// Pages finished since the last job was shown as ready or viewed. The game never says how
    /// many pages a job has, so only the current page number is shown.
    private var pagesReceived = 0
    private var settleTask: Task<Void, Never>?

    /// A finished page arrived. The status turns to ready once no more pages follow.
    func printReceived(pages: Int = 1) {
        // A complete page can arrive between activity polls. Retire the preceding job's
        // confirmation before starting the new settle delay so its timeout cannot cancel this job.
        if state == .ready { state = .hidden }
        pagesReceived += pages
        hasUnseenPrint = true
        if activity == .idle { scheduleReady() }
    }

    func showActivity(_ activity: PrinterActivity) {
        self.activity = activity
        guard activity != .idle else {
            if hasUnseenPrint { scheduleReady() }
            else if state != .ready { state = .hidden }
            return
        }
        settleTask?.cancel()
        let verb = activity == .receiving ? "Receiving" : "Printing"
        state = pagesReceived == 0
            ? .working(activity == .receiving ? "Receiving print…" : "Printing…", page: nil)
            : .working("\(verb) page \(pagesReceived + 1)…", page: pagesReceived + 1)
    }

    private func scheduleReady() {
        settleTask?.cancel()
        settleTask = Task { [weak self, settleDelay] in
            try? await Task.sleep(for: settleDelay)
            guard !Task.isCancelled else { return }
            self?.showReadyPrint()
        }
    }

    func showReadyPrint() {
        settleTask?.cancel()
        hasUnseenPrint = false
        pagesReceived = 0
        state = .ready
        UIAccessibility.post(notification: .announcement, argument: "Print ready")
    }

    func dismissReadyPrint() {
        settleTask?.cancel()
        hasUnseenPrint = false
        pagesReceived = 0
        state = .hidden
    }
}
