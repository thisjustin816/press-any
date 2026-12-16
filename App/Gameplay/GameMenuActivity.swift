import UIKit

/// Something going on in the game that the logo button shows in place of the wordmark. The pink
/// A stays as the key that opens the menu, and the rest of the capsule shows the activity.
struct GameMenuActivity: Equatable {
    enum Kind: Equatable {
        case recording
        case printing
        case printReady
    }

    var kind: Kind
    var text: String
    /// What VoiceOver reads as the menu button's value.
    var spokenText: String
    /// How many other activities are going on behind this one.
    var others = 0

    /// The button at the capsule's end that acts on the activity, if it has one.
    var action: Action? {
        switch kind {
        case .recording:
            return Action(title: nil, image: "stop.fill", label: "Stop Recording",
                          identifier: "gameMenu.stopRecording", color: .systemRed)
        case .printing:
            return nil
        case .printReady:
            return Action(title: "View", image: nil, label: "View Print",
                          identifier: "printer.viewPrint", color: AppBrand.Colors.button)
        }
    }

    struct Action {
        var title: String?
        var image: String?
        /// What VoiceOver reads for the button.
        var label: String
        var identifier: String
        var color: UIColor
    }
}

/// The capsule drawn over the wordmark while an activity shows. It takes no touches: the logo
/// button under it opens the menu, and the action button sits beside it in the superview.
final class GameMenuActivityFace: UIView {
    /// The capsule's fill on every controller theme, so red, amber and white read the same.
    static let fill = UIColor(red: 0.17, green: 0.18, blue: 0.27, alpha: 1)

    private let key = UIView()
    private let keyFace = CAGradientLayer()
    private let letter = UIImageView()
    private let mark = UIImageView()
    private let spinner = UIActivityIndicatorView(style: .medium)
    let label = UILabel()
    private let more = UILabel()
    private let content = UIStackView()
    private var palette: ControllerPalette?
    private var drawnLetterHeight: CGFloat?
    /// Room at the trailing end left for the action button.
    var trailingInset: CGFloat = 0 { didSet { setNeedsLayout() } }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        backgroundColor = Self.fill
        layer.borderColor = UIColor.white.withAlphaComponent(0.08).cgColor
        layer.borderWidth = 1
        key.layer.addSublayer(keyFace)
        key.layer.borderColor = UIColor.black.withAlphaComponent(0.12).cgColor
        key.layer.borderWidth = 1
        key.clipsToBounds = true
        letter.contentMode = .center
        key.addSubview(letter)
        addSubview(key)
        mark.contentMode = .scaleAspectFit
        mark.tintColor = .white
        spinner.color = .white
        spinner.hidesWhenStopped = true
        label.textColor = .white
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.7
        more.font = .systemFont(ofSize: 10, weight: .bold)
        more.textColor = .white
        more.textAlignment = .center
        more.backgroundColor = UIColor.white.withAlphaComponent(0.18)
        more.layer.cornerRadius = 6
        more.clipsToBounds = true
        for view in [mark, spinner, label, more] { content.addArrangedSubview(view) }
        content.spacing = 6
        content.alignment = .center
        content.setCustomSpacing(4, after: label)
        addSubview(content)
        NSLayoutConstraint.activate([
            mark.widthAnchor.constraint(equalToConstant: 16),
            mark.heightAnchor.constraint(equalToConstant: 16),
            more.widthAnchor.constraint(greaterThanOrEqualToConstant: 22),
            more.heightAnchor.constraint(equalToConstant: 16),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// The key takes the controller's body colors, so it reads as the logo's own A.
    func configure(palette: ControllerPalette) {
        self.palette = palette
        keyFace.colors = [palette.bodyTop.cgColor, palette.bodyBottom.cgColor]
        drawnLetterHeight = nil
        setNeedsLayout()
    }

    func show(_ activity: GameMenuActivity) {
        let recording = activity.kind == .recording
        label.text = activity.text
        label.font = recording
            ? .monospacedDigitSystemFont(ofSize: 15, weight: .semibold)
            : .systemFont(ofSize: 14, weight: .semibold)
        more.text = "+\(activity.others)"
        more.isHidden = activity.others == 0
        if activity.kind == .printing {
            mark.isHidden = true
            spinner.startAnimating()
        } else {
            spinner.stopAnimating()
            mark.isHidden = false
            let symbol = recording ? "circle.fill" : "printer.fill"
            mark.image = UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: recording ? 10 : 13))
            mark.tintColor = recording ? .systemRed : .white
        }
        pulse(recording)
    }

    /// The recording dot breathes slowly, as the system's own recording indicators do, unless
    /// Reduce Motion is on.
    private func pulse(_ on: Bool) {
        let key = "pulse"
        guard on, !UIAccessibility.isReduceMotionEnabled else {
            mark.layer.removeAnimation(forKey: key)
            return
        }
        guard mark.layer.animation(forKey: key) == nil else { return }
        let animation = CABasicAnimation(keyPath: "opacity")
        animation.fromValue = 1
        animation.toValue = 0.35
        animation.duration = 0.9
        animation.autoreverses = true
        animation.repeatCount = .infinity
        animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        mark.layer.add(animation, forKey: key)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.cornerRadius = bounds.height / 2
        let inset: CGFloat = 4
        let side = max(0, bounds.height - inset * 2)
        key.frame = CGRect(x: inset, y: inset, width: side, height: side)
        key.layer.cornerRadius = side / 2
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        keyFace.frame = key.bounds
        CATransaction.commit()
        letter.frame = key.bounds
        if let palette, drawnLetterHeight != side {
            letter.image = AppBrand.Wordmark.accentLetter(size: side * 0.6, appearance: palette.wordmarkAppearance)
            drawnLetterHeight = side
        }
        let left = key.frame.maxX + 8
        let right = bounds.width - trailingInset - 8
        content.frame = CGRect(x: left, y: 0, width: max(0, right - left), height: bounds.height)
    }
}

/// The button at the end of the activity capsule, such as Stop. It lives beside the logo button
/// rather than inside it, so a tap on it never reaches the logo button's menu.
final class GameMenuActivityActionButton: UIButton {
    /// Whether a point in the superview belongs to something under the button instead.
    var yieldsTouch: ((CGPoint) -> Bool)?

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        guard super.point(inside: point, with: event) else { return false }
        return !(yieldsTouch?(convert(point, to: superview)) ?? false)
    }

    func configure(for activity: GameMenuActivity) {
        guard let action = activity.action else { return }
        var configuration = UIButton.Configuration.filled()
        configuration.cornerStyle = .capsule
        configuration.baseBackgroundColor = action.color
        configuration.baseForegroundColor = .white
        configuration.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 12, bottom: 0, trailing: 12)
        configuration.image = action.image.flatMap {
            UIImage(systemName: $0, withConfiguration: UIImage.SymbolConfiguration(pointSize: 12, weight: .bold))
        }
        configuration.attributedTitle = action.title.map {
            AttributedString($0, attributes: AttributeContainer([.font: UIFont.systemFont(ofSize: 14, weight: .semibold)]))
        }
        self.configuration = configuration
        accessibilityLabel = action.label
        accessibilityIdentifier = action.identifier
    }
}
