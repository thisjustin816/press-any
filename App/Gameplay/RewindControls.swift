import EmulationSession
import UIKit

/// Rewinds for as long as it's held. VoiceOver, whose double tap can't hold, rewinds for a moment.
final class RewindButton: UIButton {
    static let activationSeconds: TimeInterval = 1

    var onHoldChanged: ((Bool) -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        var configuration = UIButton.Configuration.filled()
        configuration.image = UIImage(systemName: "backward.fill")
        configuration.cornerStyle = .capsule
        configuration.buttonSize = .large
        self.configuration = configuration
        accessibilityLabel = "Rewind"
        accessibilityHint = "Goes back a little. Hold to keep going back."
        addAction(UIAction { [weak self] _ in self?.onHoldChanged?(true) }, for: .touchDown)
        addAction(UIAction { [weak self] _ in self?.onHoldChanged?(false) }, for: [.touchUpInside, .touchUpOutside, .touchCancel])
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

/// Shows how far back the game has gone, and how much further it can go.
final class RewindBadge: UIView {
    private let label = UILabel()
    var text: String? { label.text }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = UIColor.black.withAlphaComponent(0.7)
        isUserInteractionEnabled = false
        label.textColor = .white
        label.font = .monospacedDigitSystemFont(ofSize: 15, weight: .semibold)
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

    static func text(_ progress: RewindProgress) -> String {
        "−\(GameplayViewController.recordingTime(progress.rewoundNanoseconds)) · "
            + "\(GameplayViewController.recordingTime(progress.remainingNanoseconds)) left"
    }
}
