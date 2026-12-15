import EmulationCore
import UIKit

@MainActor
final class PrinterStatusView: GameplayBanner {
    var onViewPrint: (() -> Void)?
    let spinner = UIActivityIndicatorView(style: .medium)
    var viewPrint: UIButton { action }
    /// Multi-page prints go idle between pages, so "ready" waits for the printer to stay idle.
    var settleDelay: Duration = .milliseconds(1500)
    private var hasReadyPrint = false
    private var hasUnseenPrint = false
    private var activity = PrinterActivity.idle
    /// Pages finished since the last job was shown as ready or viewed. The game never says how
    /// many pages a job has, so only the current page number is shown.
    private var pagesReceived = 0
    private var settleTask: Task<Void, Never>?

    override init(frame: CGRect) {
        super.init(frame: frame)
        setMark(spinner)
        setAction("View Print", image: "printer")
        viewPrint.accessibilityIdentifier = "printer.viewPrint"
        onAction = { [weak self] in self?.onViewPrint?() }
        dismissButton.accessibilityLabel = "Dismiss print notification"
        onDismiss = { [weak self] in self?.dismissReadyPrint() }
        showActivity(.idle)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// A finished page arrived. The banner turns to View Print once no more pages follow.
    func printReceived(pages: Int = 1) {
        pagesReceived += pages
        hasUnseenPrint = true
        if activity == .idle { scheduleReady() }
    }

    func showActivity(_ activity: PrinterActivity) {
        self.activity = activity
        guard activity != .idle else {
            if hasUnseenPrint { scheduleReady() }
            else if !hasReadyPrint { isHidden = true }
            return
        }
        settleTask?.cancel()
        hasReadyPrint = false
        isHidden = false
        let verb = activity == .receiving ? "Receiving" : "Printing"
        message.text = pagesReceived == 0 ? (activity == .receiving ? "Receiving print..." : "Printing...")
            : "\(verb) page \(pagesReceived + 1)..."
        viewPrint.isHidden = true
        dismissButton.isHidden = true
        spinner.isHidden = false
        spinner.startAnimating()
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
        hasReadyPrint = true
        isHidden = false
        message.text = "Print ready"
        pagesReceived = 0
        UIAccessibility.post(notification: .announcement, argument: "Print ready")
        spinner.stopAnimating()
        spinner.isHidden = true
        viewPrint.isHidden = false
        dismissButton.isHidden = false
    }

    func dismissReadyPrint() {
        settleTask?.cancel()
        hasUnseenPrint = false
        hasReadyPrint = false
        pagesReceived = 0
        isHidden = true
    }
}
