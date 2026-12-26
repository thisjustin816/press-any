import EmulationSession
import UIKit

/// Rewinds for as long as it's held. VoiceOver, whose double tap can't hold, rewinds for a moment.
final class RewindButton: UIButton {
    static let activationSeconds: TimeInterval = 1
    /// A shorter touch goes back too little to see.
    static let tapSeconds: TimeInterval = 0.3

    var onHoldChanged: ((Bool) -> Void)?
    /// Called after a touch too short to rewind visibly.
    var onTapped: (() -> Void)?
    private var touchedAt: Date?

    override init(frame: CGRect) {
        super.init(frame: frame)
        var configuration = UIButton.Configuration.filled()
        configuration.image = UIImage(systemName: "backward.fill")
        configuration.cornerStyle = .capsule
        configuration.buttonSize = .large
        self.configuration = configuration
        accessibilityLabel = "Rewind"
        accessibilityHint = "Goes back a little. Hold to keep going back."
        addAction(UIAction { [weak self] _ in
            self?.touchedAt = Date()
            self?.onHoldChanged?(true)
        }, for: .touchDown)
        addAction(UIAction { [weak self] _ in self?.onHoldChanged?(false) }, for: [.touchUpInside, .touchUpOutside, .touchCancel])
        addAction(UIAction { [weak self] _ in
            guard let self, let touchedAt = self.touchedAt, Date().timeIntervalSince(touchedAt) < Self.tapSeconds else { return }
            onTapped?()
        }, for: .touchUpInside)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func accessibilityActivate() -> Bool {
        onHoldChanged?(true)
        Timer.scheduledTimer(withTimeInterval: Self.activationSeconds, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.onHoldChanged?(false) }
        }
        return true
    }
}

/// Shows how far back the game has gone, and how much further it can go, or that Rewind has to be held.
final class RewindBadge: UIView {
    private let label = UILabel()
    var text: String? { label.text }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = UIColor.black.withAlphaComponent(0.7)
        isUserInteractionEnabled = false
        label.textColor = .white
        label.font = UIFontMetrics(forTextStyle: .subheadline).scaledFont(
            for: .monospacedDigitSystemFont(ofSize: 15, weight: .semibold), maximumPointSize: 26
        )
        label.adjustsFontForContentSizeCategory = true
        label.translatesAutoresizingMaskIntoConstraints = false
        addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            label.topAnchor.constraint(equalTo: topAnchor, constant: 5),
            label.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -5),
        ])
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.cornerRadius = bounds.height / 2
    }

    func show(_ progress: RewindProgress) {
        label.text = Self.text(progress)
    }

    func showHint() {
        label.text = "Hold to rewind"
    }

    /// What VoiceOver says once a rewind ends.
    static func announcement(_ progress: RewindProgress) -> String {
        func spoken(_ nanoseconds: UInt64) -> String {
            let seconds = Duration.seconds(Int64((Double(nanoseconds) / 1_000_000_000).rounded()))
            return seconds.formatted(.units(allowed: [.minutes, .seconds], width: .wide))
        }
        let back = "Went back \(spoken(progress.rewoundNanoseconds))."
        return progress.remainingNanoseconds == 0
            ? "\(back) That’s as far as Rewind goes." : "\(back) \(spoken(progress.remainingNanoseconds)) left."
    }

    static func text(_ progress: RewindProgress) -> String {
        "−\(GameplayViewController.recordingTime(progress.rewoundNanoseconds)) · "
            + "\(GameplayViewController.recordingTime(progress.remainingNanoseconds)) left"
    }
}
