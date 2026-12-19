import GameplayInput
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
    /// A shorter banner, with small buttons, for a layout whose only free space is a thin gap.
    var isCompact = false { didSet { if isCompact != oldValue { applySize() } } }
    private let stack = UIStackView()
    private var actionTitle: String?
    private var regularConstraints: [NSLayoutConstraint] = []
    private var compactConstraints: [NSLayoutConstraint] = []

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .secondarySystemBackground
        layer.cornerRadius = 16
        layer.shadowOpacity = 0.15
        layer.shadowRadius = 8
        layer.shadowOffset = CGSize(width: 0, height: 2)
        message.adjustsFontForContentSizeCategory = true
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
        ])
        regularConstraints = [
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 8),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8),
            heightAnchor.constraint(greaterThanOrEqualToConstant: 44),
            action.heightAnchor.constraint(greaterThanOrEqualToConstant: 44),
            dismissButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44),
            dismissButton.widthAnchor.constraint(equalToConstant: 44),
        ]
        compactConstraints = [
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 2),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -2),
            dismissButton.widthAnchor.constraint(equalToConstant: 28),
        ]
        applySize()
    }

    private func applySize() {
        NSLayoutConstraint.deactivate(isCompact ? regularConstraints : compactConstraints)
        NSLayoutConstraint.activate(isCompact ? compactConstraints : regularConstraints)
        message.font = .preferredFont(forTextStyle: isCompact ? .footnote : .subheadline)
        message.numberOfLines = isCompact ? 2 : 3
        message.adjustsFontSizeToFitWidth = isCompact
        message.minimumScaleFactor = 0.75
        action.configuration?.buttonSize = isCompact ? .mini : .medium
        // A compact action shows only its symbol; `setAction` keeps its title as its label.
        action.configuration?.title = isCompact ? nil : actionTitle
        layer.cornerRadius = isCompact ? 12 : 16
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// Puts a mark, such as a spinner or a recording dot, before the message.
    func setMark(_ mark: UIView) {
        stack.insertArrangedSubview(mark, at: 0)
    }

    func setAction(_ title: String, image: String) {
        actionTitle = title
        action.configuration?.title = isCompact ? nil : title
        action.configuration?.image = UIImage(systemName: image)
        action.accessibilityLabel = title
    }
}

/// Where gameplay notices stack. It is placed from the controller layout in free space: never over
/// the game picture or its frame, and clear of the controls. Touches between notices reach the
/// controls beneath.
@MainActor
final class GameplayNoticeArea: UIStackView {
    /// Where the notices go: their top center, the widest they may be, and whether they must be
    /// compact to fit.
    struct Placement: Equatable {
        var top: CGPoint
        var maxWidth: CGFloat
        var isCompact: Bool
    }

    /// The room a notice needs, with a gap around it.
    static let regularHeight: CGFloat = 60
    static let compactHeight: CGFloat = 28
    static let regularWidth: CGFloat = 180
    static let compactWidth: CGFloat = 130
    /// How much further off a regular notice may be before a compact one beside the frame wins.
    static let compactPenalty: CGFloat = 40
    static let gap: CGFloat = 8
    static let compactGap: CGFloat = 2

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

    /// Where notices go in `layout`, within `bounds` (the safe area), clear of every control and
    /// of the lettering beneath START and SELECT, which is drawn below their rects.
    static func placement(for layout: TouchControlLayout, in bounds: CGRect) -> Placement? {
        func rect(_ r: TouchRect) -> CGRect { CGRect(x: r.x, y: r.y, width: r.width, height: r.height) }
        var drawn: [TouchRect] = [layout.dpad, layout.a, layout.b]
        if let logo = layout.logo { drawn.append(logo) }
        drawn += layout.menuAreas
        for button in layout.additionalButtons { drawn += [button.area, button.artwork] }
        // A Playtile covers the screen past its guide: below the bar in portrait, and to both sides
        // of the picture in landscape. Notices stay in what it leaves visible; in portrait that
        // takes in the bar itself, though not the tab the tile's nub fits.
        var visible = bounds
        var guides = layout.additionalAlignmentGuides
        if let guide = layout.alignmentGuide { guides.append(guide) }
        for guide in guides {
            drawn.append(guide.tab)
            if guide.rotation == 0 {
                visible.size.height = min(visible.maxY, guide.bar.y + guide.bar.height) - visible.minY
            } else {
                let left = max(visible.minX, layout.screen.x)
                visible = CGRect(x: left, y: visible.minY, width: min(visible.maxX, layout.screen.x + layout.screen.width) - left, height: visible.height)
            }
        }
        drawn += Array(layout.artwork.values)
        drawn += Array(layout.labelPlates.values)
        var obstacles = drawn.map(rect)
        for lettered in [layout.start, layout.select] {
            var below = rect(lettered)
            below.size.height += 24
            obstacles.append(below)
        }
        return placement(frame: rect(layout.bezel ?? layout.screen), obstacles: obstacles, bounds: visible)
    }

    /// The free space nearest the bottom center of the picture's frame that holds a notice: the
    /// band below the screen in most portrait layouts, an open corner beside the controls in
    /// landscape. Nil when nothing fits.
    static func placement(frame: CGRect, obstacles: [CGRect], bounds: CGRect) -> Placement? {
        let blocked = [frame] + obstacles
        let edges = [frame.maxY, bounds.minY] + obstacles.map(\.maxY)
        let target = CGPoint(x: frame.midX, y: frame.maxY)
        // Nearest the frame wins, and a compact notice right beside it beats a regular one further
        // off, which on a Playtile can be under the controller's body.
        var best: (placement: Placement, score: CGFloat)?
        let sizes = [(regularHeight, regularWidth, gap, false), (compactHeight, compactWidth, compactGap, true)]
        for (height, width, margin, compact) in sizes {
            for top in edges.map({ $0 + margin }) where top + height + margin <= bounds.maxY {
                let band = CGRect(x: bounds.minX, y: top, width: bounds.width, height: height)
                for span in freeSpans(in: band, around: blocked, margin: margin) where span.width >= width {
                    let score = hypot(span.midX - target.x, top - target.y) + (compact ? compactPenalty : 0)
                    let placement = Placement(top: CGPoint(x: span.midX, y: top), maxWidth: span.width, isCompact: compact)
                    if best == nil || score < best!.score { best = (placement, score) }
                }
            }
        }
        return best?.placement
    }

    /// The horizontal stretches of `band` that no blocked rect, with a gap around it, overlaps.
    private static func freeSpans(in band: CGRect, around blocked: [CGRect], margin: CGFloat) -> [CGRect] {
        let cuts = blocked
            .map { $0.insetBy(dx: -margin, dy: -margin) }
            // Strictly overlapping: a rect that only shares an edge with the band leaves it free.
            .filter { $0.minY < band.maxY && $0.maxY > band.minY && $0.minX < band.maxX && $0.maxX > band.minX }
            .map { (max($0.minX, band.minX), min($0.maxX, band.maxX)) }
            .sorted { $0.0 < $1.0 }
        var spans: [CGRect] = []
        var start = band.minX
        for (minX, maxX) in cuts {
            if minX > start { spans.append(CGRect(x: start, y: band.minY, width: minX - start, height: band.height)) }
            start = max(start, maxX)
        }
        if band.maxX > start { spans.append(CGRect(x: start, y: band.minY, width: band.maxX - start, height: band.height)) }
        return spans
    }
}
