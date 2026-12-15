import UIKit

/// A notice over the game: an optional mark, a message, an optional action and an optional close
/// button. Every notice in gameplay uses it, so the printer, a recording and a brief message look
/// alike and share one place on screen.
@MainActor
class GameplayBanner: UIView {
    let message = UILabel()
    let action = UIButton(type: .system)
    let dismissButton = UIButton(type: .system)
    var onAction: (() -> Void)?
    /// Called by the close button. Without it the button only hides the banner.
    var onDismiss: (() -> Void)?
    private let stack = UIStackView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .secondarySystemBackground
        layer.cornerRadius = 16
        layer.shadowOpacity = 0.15
        layer.shadowRadius = 8
        layer.shadowOffset = CGSize(width: 0, height: 2)
        message.font = .preferredFont(forTextStyle: .subheadline)
        message.adjustsFontForContentSizeCategory = true
        message.numberOfLines = 2
        var configuration = UIButton.Configuration.filled()
        configuration.imagePadding = 6
        configuration.cornerStyle = .capsule
        action.configuration = configuration
        action.isHidden = true
        action.addAction(UIAction { [weak self] _ in self?.onAction?() }, for: .touchUpInside)
        dismissButton.setImage(UIImage(systemName: "xmark"), for: .normal)
        dismissButton.accessibilityLabel = "Dismiss"
        dismissButton.isHidden = true
        dismissButton.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            if let onDismiss { onDismiss() } else { isHidden = true }
        }, for: .touchUpInside)
        for view in [message, action, dismissButton] { stack.addArrangedSubview(view) }
        stack.spacing = 10
        stack.alignment = .center
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 8),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8),
            heightAnchor.constraint(greaterThanOrEqualToConstant: 44),
            action.heightAnchor.constraint(greaterThanOrEqualToConstant: 44),
            dismissButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44),
            dismissButton.widthAnchor.constraint(equalToConstant: 44),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// Puts a mark, such as a spinner or a recording dot, before the message.
    func setMark(_ mark: UIView) {
        stack.insertArrangedSubview(mark, at: 0)
    }

    func setAction(_ title: String, image: String) {
        action.configuration?.title = title
        action.configuration?.image = UIImage(systemName: image)
    }
}

/// Where gameplay notices stack. It is placed from the controller layout: centered on the game
/// picture, in the space below the screen when the layout leaves room there, and otherwise just
/// inside the top of the picture. Touches between notices reach the controls beneath.
@MainActor
final class GameplayNoticeArea: UIStackView {
    /// The band below the screen needs this much height to hold a notice, with a gap above and
    /// below, clear of the controls.
    static let roomBelowScreen: CGFloat = 84

    override init(frame: CGRect) {
        super.init(frame: frame)
        axis = .vertical
        alignment = .center
        spacing = 8
    }

    required init(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let view = super.hitTest(point, with: event)
        return view === self ? nil : view
    }

    /// The top-center point for notices: below the screen's frame when the band between it and the
    /// nearest control beneath is tall enough, and otherwise inside the top of the picture.
    static func anchor(screen: CGRect, frame: CGRect?, controls: [CGRect], viewHeight: CGFloat) -> CGPoint {
        let surround = frame ?? screen
        let below = controls.map(\.minY).filter { $0 >= surround.maxY }.min() ?? viewHeight
        if below - surround.maxY >= roomBelowScreen {
            return CGPoint(x: screen.midX, y: surround.maxY + 12)
        }
        return CGPoint(x: screen.midX, y: screen.minY + 8)
    }
}
