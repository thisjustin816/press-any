import GameplayInput
import UIKit

/// Covers the paused game while the player moves its buttons and picture. Each change shows at once
/// in the controller underneath, which keeps everything on the screen and off the logo.
@MainActor
final class LayoutEditorView: UIView {
    /// The changed layouts, or nil when the player cancels.
    var onFinish: ((CustomLayouts?) -> Void)?

    let controls: TouchControllerView
    private var selected: LayoutItem?
    private var drag: (touch: UITouch, item: LayoutItem, start: CGPoint, offset: TouchPoint)?
    private let panel = LayoutEditorPanel()
    /// Kept between changes, so VoiceOver stays on the one it is moving.
    private var elements: [LayoutItem: UIAccessibilityElement] = [:]

    init(controls: TouchControllerView) {
        self.controls = controls
        super.init(frame: controls.frame)
        isOpaque = false
        backgroundColor = .clear
        contentMode = .redraw
        accessibilityViewIsModal = true
        accessibilityIdentifier = "gameplay.layoutEditor"
        panel.onSmaller = { [weak self] in self?.resizeScreen(larger: false) }
        panel.onLarger = { [weak self] in self?.resizeScreen(larger: true) }
        panel.onCancel = { [weak self] in self?.onFinish?(nil) }
        panel.onReset = { [weak self] in self?.edits = LayoutEdits() }
        panel.onDone = { [weak self] in
            guard let self else { return }
            self.onFinish?(self.controls.customLayouts)
        }
        addSubview(panel)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private var layout: TouchControlLayout { controls.layout }
    private var isLandscape: Bool { controls.bounds.width > controls.bounds.height }
    private var displayScale: Double { Double(traitCollection.displayScale) }

    /// What changed in the layout on screen. Turning the phone while editing brings up the other one.
    private var edits: LayoutEdits {
        get { controls.customLayouts[controls.console, landscape: isLandscape] }
        set {
            controls.customLayouts[controls.console, landscape: isLandscape] = newValue
            controls.layoutIfNeeded()
            refresh()
        }
    }

    /// Follows the controller's layout, after a change or a rotation.
    func refresh() {
        panel.update(
            canShrink: nextSize(larger: false) != nil, canGrow: nextSize(larger: true) != nil, canReset: !edits.isEmpty
        )
        if drag == nil { placePanel() }
        accessibilityElements = layout.editableItems.compactMap(updatedElement) + [panel]
        setNeedsDisplay()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        refresh()
    }

    // MARK: Changes

    private func nextSize(larger: Bool) -> Int? {
        layout.screenMultiple(larger: larger, console: controls.console, displayScale: displayScale)
    }

    private func resizeScreen(larger: Bool) {
        guard let size = nextSize(larger: larger) else { return }
        edits.screenMultiple = size
        select(.screen)
    }

    private func select(_ item: LayoutItem?) {
        selected = item
        setNeedsDisplay()
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard drag == nil, let touch = touches.first else { return }
        let point = touch.location(in: self)
        guard let item = layout.item(at: TouchPoint(x: point.x, y: point.y)) else { return select(nil) }
        drag = (touch, item, point, layout.edits[item])
        select(item)
        UIView.animate(withDuration: 0.15) { self.panel.alpha = 0 }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let drag, touches.contains(drag.touch) else { return }
        let point = drag.touch.location(in: self)
        edits[drag.item] = TouchPoint(x: drag.offset.x + point.x - drag.start.x, y: drag.offset.y + point.y - drag.start.y)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        endDrag(touches)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        endDrag(touches)
    }

    private func endDrag(_ touches: Set<UITouch>) {
        guard let drag, touches.contains(drag.touch) else { return }
        self.drag = nil
        // Keeps where it stopped, not how far past the edge the finger went.
        if edits[drag.item] != .zero { edits[drag.item] = layout.edits[drag.item] }
        placePanel()
        UIView.animate(withDuration: 0.15) { self.panel.alpha = 1 }
    }

    // MARK: Drawing

    override func draw(_ rect: CGRect) {
        for item in layout.editableItems {
            guard let extent = layout.extent(of: item) else { continue }
            let margin: CGFloat = item == .screen ? -1 : 5
            let frame = CGRect(x: extent.x, y: extent.y, width: extent.width, height: extent.height).insetBy(dx: -margin, dy: -margin)
            let path = UIBezierPath(roundedRect: frame, cornerRadius: item == .screen ? 2 : 10)
            let isSelected = item == selected
            // White over black, so the outline shows on any controller theme and any game.
            path.lineWidth = isSelected ? 5 : 3
            UIColor.black.withAlphaComponent(0.55).setStroke()
            path.stroke()
            path.lineWidth = isSelected ? 3 : 1.5
            if !isSelected { path.setLineDash([6, 4], count: 2, phase: 0) }
            (isSelected ? AppBrand.Colors.accent : UIColor.white).setStroke()
            path.stroke()
        }
    }

    /// Over the picture, where it hides the fewest controls.
    private func placePanel() {
        let safe = bounds.inset(by: safeAreaInsets).insetBy(dx: 8, dy: 8)
        let size = panel.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
        let picture = CGRect(x: layout.screen.x, y: layout.screen.y, width: layout.screen.width, height: layout.screen.height)
        let drawn = layout.editableItems.filter { $0 != .screen }.compactMap(layout.extent)
            .map { CGRect(x: $0.x, y: $0.y, width: $0.width, height: $0.height) }
        func hidden(_ frame: CGRect) -> CGFloat {
            drawn.reduce(0) { total, control in
                let shared = control.intersection(frame)
                return total + (shared.isNull ? 0 : shared.width * shared.height)
            }
        }
        let frames = [picture.midY, picture.minY + size.height / 2 + 12, picture.maxY - size.height / 2 - 12].map { middle in
            CGRect(
                x: max(safe.minX, min(picture.midX - size.width / 2, safe.maxX - size.width)),
                y: max(safe.minY, min(middle - size.height / 2, safe.maxY - size.height)),
                width: size.width, height: size.height
            )
        }
        panel.frame = frames.min { hidden($0) < hidden($1) } ?? .zero
    }

    // MARK: VoiceOver

    private func updatedElement(for item: LayoutItem) -> UIAccessibilityElement? {
        guard let extent = layout.extent(of: item) else { return nil }
        let element = elements[item] ?? makeElement(for: item)
        elements[item] = element
        element.accessibilityFrameInContainerSpace = CGRect(x: extent.x, y: extent.y, width: extent.width, height: extent.height)
        return element
    }

    private func makeElement(for item: LayoutItem) -> UIAccessibilityElement {
        let element = UIAccessibilityElement(accessibilityContainer: self)
        element.accessibilityLabel = Self.name(of: item)
        element.accessibilityHint = "Drag to move, or use the actions."
        element.accessibilityCustomActions = [("Move Up", 0.0, -8.0), ("Move Down", 0, 8), ("Move Left", -8, 0), ("Move Right", 8, 0)]
            .map { name, x, y in
                UIAccessibilityCustomAction(name: name) { [weak self] _ in self?.nudge(item, x: x, y: y) ?? false }
            }
        return element
    }

    /// False when `item` is already as far as it goes, so VoiceOver says the action failed.
    @discardableResult
    func nudge(_ item: LayoutItem, x: Double, y: Double) -> Bool {
        let before = layout.edits[item]
        edits[item] = TouchPoint(x: before.x + x, y: before.y + y)
        edits[item] = layout.edits[item]
        select(item)
        return layout.edits[item] != before
    }

    static func name(of item: LayoutItem) -> String {
        switch item {
        case .screen: "Game Screen"
        case .control(.dpad): "D-Pad"
        case .control(.a): "A"
        case .control(.b): "B"
        case .control(.start): "START"
        case .control(.select): "SELECT"
        case .control(.l): "L"
        case .control(.r): "R"
        }
    }
}

/// The editor's buttons. Touches between them go to the controls underneath.
private final class LayoutEditorPanel: UIVisualEffectView {
    var onSmaller: (() -> Void)?
    var onLarger: (() -> Void)?
    var onCancel: (() -> Void)?
    var onReset: (() -> Void)?
    var onDone: (() -> Void)?

    private lazy var smaller = button(image: "minus", label: "Smaller Screen") { [weak self] in self?.onSmaller?() }
    private lazy var larger = button(image: "plus", label: "Larger Screen") { [weak self] in self?.onLarger?() }
    private lazy var cancel = button(title: "Cancel") { [weak self] in self?.onCancel?() }
    private lazy var reset = button(title: "Reset") { [weak self] in self?.onReset?() }
    private lazy var done = button(title: "Done", isProminent: true) { [weak self] in self?.onDone?() }

    init() {
        super.init(effect: UIBlurEffect(style: .systemMaterial))
        layer.cornerRadius = 18
        layer.cornerCurve = .continuous
        clipsToBounds = true
        let title = UILabel()
        title.text = "Screen Size"
        title.font = .preferredFont(forTextStyle: .subheadline)
        title.adjustsFontForContentSizeCategory = true
        // Both sizes say what they do, so VoiceOver skips the title.
        title.isAccessibilityElement = false
        let sizes = UIStackView(arrangedSubviews: [smaller, title, larger])
        sizes.spacing = 10
        sizes.alignment = .center
        let actions = UIStackView(arrangedSubviews: [cancel, reset, done])
        actions.spacing = 8
        let rows = UIStackView(arrangedSubviews: [sizes, actions])
        rows.axis = .vertical
        rows.alignment = .center
        rows.spacing = 8
        rows.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(rows)
        NSLayoutConstraint.activate([
            rows.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 12),
            rows.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -12),
            rows.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 10),
            rows.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -10),
        ])
        // The two rows fit over the narrowest iPhone's picture at this size.
        maximumContentSizeCategory = .accessibilityMedium
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func update(canShrink: Bool, canGrow: Bool, canReset: Bool) {
        smaller.isEnabled = canShrink
        larger.isEnabled = canGrow
        reset.isEnabled = canReset
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard let view = super.hitTest(point, with: event) else { return nil }
        return [smaller, larger, cancel, reset, done].contains { view.isDescendant(of: $0) } ? view : nil
    }

    private func button(
        title: String? = nil, image: String? = nil, label: String? = nil, isProminent: Bool = false, action: @escaping () -> Void
    ) -> UIButton {
        var configuration: UIButton.Configuration = isProminent ? .filled() : .gray()
        configuration.title = title
        // One line each, so the panel is as wide as the words need.
        configuration.titleLineBreakMode = .byClipping
        configuration.image = image.flatMap { UIImage(systemName: $0) }
        configuration.cornerStyle = .capsule
        if isProminent { configuration.baseBackgroundColor = AppBrand.Colors.button }
        let button = UIButton(configuration: configuration, primaryAction: UIAction { _ in action() })
        button.accessibilityLabel = label ?? title
        button.setContentCompressionResistancePriority(.required, for: .horizontal)
        button.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        button.widthAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        return button
    }
}
