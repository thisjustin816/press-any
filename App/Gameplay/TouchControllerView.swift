import EmulationCore
import EmulatorDomain
import GameplayInput
import UIKit

@MainActor
final class TouchControllerView: UIView {
    var onInputChanged: ((EmulatorInputState) -> Void)?
    /// Called with every new layout, so the game picture can follow the layout's screen frame.
    var onLayoutChanged: ((TouchControlLayout) -> Void)?
    /// How hard a new press taps back, or nil for no haptics.
    var hapticIntensity: CGFloat? = 0.55
    var style: TouchControlStyle = .gameBoy {
        didSet { setNeedsLayout() }
    }
    var console: TouchConsole = .gameBoy {
        didSet { setNeedsLayout() }
    }
    /// Adds the game picture to the layout's menu areas, which the gameplay screen covers with its
    /// menu buttons.
    var pictureOpensMenu = false {
        didSet { setNeedsLayout() }
    }
    var scaling: ScreenScaling = .integer {
        didSet { setNeedsLayout() }
    }
    /// The player's changes to the layouts.
    var customLayouts = CustomLayouts() {
        didSet { if customLayouts != oldValue { setNeedsLayout() } }
    }
    var theme: ControllerTheme = .matchSystem {
        didSet { setNeedsDisplay() }
    }
    /// With a game controller connected only the body is drawn, and touches pass through.
    var showsControls = true {
        didSet {
            guard showsControls != oldValue else { return }
            isUserInteractionEnabled = showsControls
            if !showsControls { cancelInput() }
            setNeedsDisplay()
        }
    }
    /// The colors the game gave the controller, over the theme's.
    private(set) var gameColors: ControllerColors? {
        didSet { setNeedsDisplay() }
    }
    private var palette: ControllerPalette {
        let palette = ControllerPalette.resolve(theme, for: traitCollection)
        return gameColors.map(palette.wearing) ?? palette
    }
    var layout: TouchControlLayout { resolver.layout }

    // Replaced with a layout for the real bounds in layoutSubviews, before any touch arrives.
    private var resolver = TouchInputResolver(layout: .make(.gameBoy, width: 0, height: 0))
    private var touchIDs: [ObjectIdentifier: Int] = [:]
    private var nextTouchID = 1
    /// The input the controls are drawn holding.
    var lastInput = EmulatorInputState()
    private let feedback = UIImpactFeedbackGenerator(style: .light)

    override init(frame: CGRect) {
        super.init(frame: frame)
        isMultipleTouchEnabled = true
        isOpaque = false
        backgroundColor = .clear
        accessibilityIdentifier = "gameplay.touchControls"
        feedback.prepare()
        registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (view: TouchControllerView, _: UITraitCollection) in
            view.setNeedsDisplay()
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        resolver = TouchInputResolver(layout: .make(
            style,
            console: console,
            width: Double(bounds.width),
            height: Double(bounds.height),
            safeTop: Double(safeAreaInsets.top),
            safeBottom: Double(safeAreaInsets.bottom),
            safeLeft: Double(safeAreaInsets.left),
            safeRight: Double(safeAreaInsets.right),
            displayScale: Double(traitCollection.displayScale),
            scaling: scaling,
            pictureOpensMenu: pictureOpensMenu,
            edits: customLayouts[console, landscape: bounds.width > bounds.height]
        ))
        touchIDs.removeAll()
        lastInput = .init()
        onInputChanged?(lastInput)
        onLayoutChanged?(resolver.layout)
        setNeedsDisplay()
    }

    override func safeAreaInsetsDidChange() {
        super.safeAreaInsetsDidChange()
        setNeedsLayout()
    }

    override func draw(_ rect: CGRect) {
        guard let context = UIGraphicsGetCurrentContext() else { return }
        let layout = resolver.layout
        let palette = self.palette
        drawBody(around: layout.screen, palette: palette, in: context)
        if let bezel = layout.bezel { drawBezel(bezel, around: layout.screen, panel: layout.panel, palette: palette, in: context) }
        guard showsControls else { return }

        switch layout.panel {
        case .gameBoy:
            if let dpad = layout.drawnRect(.dpad) { drawCrossDPad(dpad, face: palette.dpad, input: lastInput, palette: palette, in: context) }
            drawButtonGroove(palette: palette, in: context)
            drawRoundButton(.a, label: "A", active: lastInput.a, palette: palette, in: context)
            drawRoundButton(.b, label: "B", active: lastInput.b, palette: palette, in: context)
            if layout.labelPlates.isEmpty {
                drawTiltedPill(.select, label: "SELECT", active: lastInput.select, palette: palette, in: context)
                drawTiltedPill(.start, label: "START", active: lastInput.start, palette: palette, in: context)
            } else {
                drawPlatedButton(.select, label: "SELECT", active: lastInput.select, palette: palette, in: context)
                drawPlatedButton(.start, label: "START", active: lastInput.start, palette: palette, in: context)
            }
        case .gameBoyAdvance, .gameBoyAdvanceSP:
            drawAdvanceControls(layout, palette: palette, in: context)
        case .playtiles:
            if let guide = layout.alignmentGuide { drawAlignmentGuide(guide, palette: palette, in: context) }
            for guide in layout.additionalAlignmentGuides { drawAlignmentGuide(guide, palette: palette, in: context) }
            drawPill(layout.drawnRect(.l), label: "L", labelScale: 0.55, active: lastInput.l, palette: palette, in: context)
            drawPill(layout.drawnRect(.r), label: "R", labelScale: 0.55, active: lastInput.r, palette: palette, in: context)
            if let dpad = layout.drawnRect(.dpad) { drawCircleDPad(dpad, input: lastInput, palette: palette, in: context) }
            if bounds.width > bounds.height {
                for control in [TouchControl.a, .b, .start, .select] {
                    if let rect = layout.drawnRect(control) {
                        drawMappedButton(control, rect: rect, palette: palette, in: context)
                    }
                }
                for button in layout.additionalButtons {
                    drawMappedButton(button.control, rect: button.artwork, palette: palette, in: context)
                }
                break
            }
            drawRoundButton(.a, label: nil, active: lastInput.a, palette: palette, in: context)
            drawRoundButton(.b, label: nil, active: lastInput.b, palette: palette, in: context)
            drawPill(layout.drawnRect(.select), label: "SELECT", active: lastInput.select, palette: palette, in: context)
            drawPill(layout.drawnRect(.start), label: "START", active: lastInput.start, palette: palette, in: context)
        }
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            resolver.touchBegan(id: id(for: touch), point: point(for: touch))
        }
        publish()
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            guard let id = touchIDs[ObjectIdentifier(touch)] else { continue }
            resolver.touchMoved(id: id, point: point(for: touch))
        }
        publish()
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        end(touches)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        end(touches)
    }

    func cancelInput() {
        resolver.cancelAllTouches()
        touchIDs.removeAll()
        publish()
    }

    private func end(_ touches: Set<UITouch>) {
        for touch in touches {
            let key = ObjectIdentifier(touch)
            guard let id = touchIDs.removeValue(forKey: key) else { continue }
            resolver.touchEnded(id: id)
        }
        publish()
    }

    private func id(for touch: UITouch) -> Int {
        let key = ObjectIdentifier(touch)
        if let existing = touchIDs[key] { return existing }
        let id = nextTouchID
        nextTouchID += 1
        touchIDs[key] = id
        return id
    }

    private func point(for touch: UITouch) -> TouchPoint {
        let location = touch.location(in: self)
        return TouchPoint(x: location.x, y: location.y)
    }

    private func publish() {
        let next = resolver.input
        if let hapticIntensity, hasNewPress(previous: lastInput, next: next) {
            feedback.impactOccurred(intensity: hapticIntensity)
            feedback.prepare()
        }
        lastInput = next
        onInputChanged?(next)
        setNeedsDisplay()
    }

    private func hasNewPress(previous: EmulatorInputState, next: EmulatorInputState) -> Bool {
        (!previous.up && next.up) || (!previous.down && next.down)
            || (!previous.left && next.left) || (!previous.right && next.right)
            || (!previous.a && next.a) || (!previous.b && next.b)
            || (!previous.start && next.start) || (!previous.select && next.select)
            || (!previous.l && next.l) || (!previous.r && next.r)
    }

    /// Puts the controller in the game's colors. The first time they fade in under a glint of light,
    /// with a tap back when touch haptics are on.
    func wear(_ colors: ControllerColors) {
        guard colors != gameColors else { return }
        guard gameColors == nil, showsControls, window != nil else {
            gameColors = colors
            return
        }
        UIView.transition(with: self, duration: 0.35, options: [.transitionCrossDissolve, .allowUserInteraction]) {
            self.gameColors = colors
            self.layer.displayIfNeeded()
        }
        if !UIAccessibility.isReduceMotionEnabled { glint() }
        if let hapticIntensity { feedback.impactOccurred(intensity: hapticIntensity) }
    }

    /// Sweeps a band of light across the buttons, and nowhere else.
    private func glint() {
        let buttons = CAShapeLayer()
        buttons.path = controlsPath.cgPath
        let width = bounds.width * 0.35
        let band = CAGradientLayer()
        band.colors = [0, 0.65, 0].map { UIColor.white.withAlphaComponent($0).cgColor }
        band.startPoint = CGPoint(x: 0, y: 0.45)
        band.endPoint = CGPoint(x: 1, y: 0.55)
        band.frame = CGRect(x: -width, y: 0, width: width, height: bounds.height)
        let light = CALayer()
        light.frame = bounds
        light.mask = buttons
        light.addSublayer(band)
        layer.addSublayer(light)
        CATransaction.begin()
        CATransaction.setCompletionBlock { light.removeFromSuperlayer() }
        let sweep = CABasicAnimation(keyPath: "position.x")
        sweep.fromValue = -width / 2
        sweep.toValue = bounds.width + width / 2
        sweep.duration = 0.9
        sweep.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        band.add(sweep, forKey: "glint")
        CATransaction.commit()
    }

    /// The outline of every control on a Game Boy game's layouts.
    private var controlsPath: UIBezierPath {
        let layout = resolver.layout
        let isPlaytiles = layout.panel == .playtiles
        let roundNames = !layout.labelPlates.isEmpty || (isPlaytiles && bounds.width > bounds.height)
        let path = UIBezierPath()
        for control in [TouchControl.a, .b] {
            if let rect = layout.drawnRect(control) { path.append(UIBezierPath(ovalIn: cgRect(rect))) }
        }
        for control in [TouchControl.start, .select] {
            guard let rect = layout.drawnRect(control).map(cgRect) else { continue }
            guard !roundNames else {
                path.append(UIBezierPath(ovalIn: rect))
                continue
            }
            let pill = UIBezierPath(
                roundedRect: CGRect(x: -rect.width / 2, y: -rect.height / 2, width: rect.width, height: rect.height),
                cornerRadius: min(rect.width, rect.height) / 2
            )
            if !isPlaytiles { pill.apply(CGAffineTransform(rotationAngle: CGFloat(layout.selectStartTilt))) }
            pill.apply(CGAffineTransform(translationX: rect.midX, y: rect.midY))
            path.append(pill)
        }
        if let dpad = layout.drawnRect(.dpad).map(cgRect) {
            if isPlaytiles {
                for circle in dpadCircles(in: dpad) { path.append(UIBezierPath(ovalIn: circle)) }
            } else {
                path.append(crossPath(in: dpad))
            }
        }
        if isPlaytiles {
            for button in layout.additionalButtons { path.append(UIBezierPath(ovalIn: cgRect(button.artwork))) }
        }
        return path
    }

    /// The controller's body, everywhere but the game picture, which shows through from below.
    private func drawBody(around screen: TouchRect, palette: ControllerPalette, in context: CGContext) {
        context.saveGState()
        let path = UIBezierPath(rect: bounds)
        path.append(UIBezierPath(rect: cgRect(screen)))
        path.usesEvenOddFillRule = true
        path.addClip()
        fillVerticalGradient(bounds, from: palette.bodyTop, to: palette.bodyBottom, in: context)
        context.restoreGState()
    }

    /// The glass around the game picture, rounded more at the bottom right, as on a Game Boy. That
    /// corner's arc passes the picture's corner at half the border's width: with radius r and border
    /// b the gap is r - √2 (r - b), so r = (√2 - 1/2) b / (√2 - 1), about 2.2 b.
    /// A Game Boy Advance's bows out above and below, and an SP's has small even corners.
    private func drawBezel(_ bezelRect: TouchRect, around screen: TouchRect, panel: TouchPanel, palette: ControllerPalette, in context: CGContext) {
        let picture = cgRect(screen)
        let bezel = cgRect(bezelRect)
        // Playtiles under Fill scaling fills its whole frame, leaving no border to draw.
        let border = picture.minY - bezel.minY
        guard border >= 1 else { return }
        let path: UIBezierPath
        switch panel {
        case .gameBoyAdvance:
            path = bowedBezel(bezel)
        case .gameBoyAdvanceSP:
            path = UIBezierPath(roundedRect: bezel, cornerRadius: border * 0.4)
        case .gameBoy, .playtiles:
            let bottomRightRadius = (2.0.squareRoot() - 0.5) * border / (2.0.squareRoot() - 1)
            path = roundedRect(bezel, radius: border * 0.8, bottomRightRadius: bottomRightRadius)
        }
        path.append(UIBezierPath(rect: picture))
        path.usesEvenOddFillRule = true
        context.saveGState()
        path.addClip()
        fillVerticalGradient(bezel, from: palette.bezelTop, to: palette.bezelBottom, in: context)
        context.restoreGState()
    }

    /// A Game Boy Advance's lens: a little narrower at the top, its top and bottom edges curving
    /// outward between rounded corners.
    private func bowedBezel(_ rect: CGRect) -> UIBezierPath {
        let taper: CGFloat = 4, topBow: CGFloat = 5, bottomBow: CGFloat = 9
        let topRadius: CGFloat = 16, bottomRadius: CGFloat = 24
        let topLeft = CGPoint(x: rect.minX + taper, y: rect.minY + topBow)
        let topRight = CGPoint(x: rect.maxX - taper, y: rect.minY + topBow)
        let bottomRight = CGPoint(x: rect.maxX, y: rect.maxY - bottomBow)
        let bottomLeft = CGPoint(x: rect.minX, y: rect.maxY - bottomBow)
        let path = CGMutablePath()
        // Each curve's control point sits a bow beyond the edge, so its middle just reaches it.
        path.move(to: CGPoint(x: topLeft.x + topRadius, y: topLeft.y))
        path.addQuadCurve(to: CGPoint(x: topRight.x - topRadius, y: topRight.y), control: CGPoint(x: rect.midX, y: rect.minY - topBow))
        path.addArc(tangent1End: topRight, tangent2End: bottomRight, radius: topRadius)
        path.addArc(tangent1End: bottomRight, tangent2End: bottomLeft, radius: bottomRadius)
        path.addQuadCurve(to: CGPoint(x: bottomLeft.x + bottomRadius, y: bottomLeft.y), control: CGPoint(x: rect.midX, y: rect.maxY + bottomBow))
        path.addArc(tangent1End: bottomLeft, tangent2End: topLeft, radius: bottomRadius)
        path.addArc(tangent1End: topLeft, tangent2End: topRight, radius: topRadius)
        path.closeSubpath()
        return UIBezierPath(cgPath: path)
    }

    /// A Game Boy Advance's or SP's controls: all one gray, with A, B, L and R pressed into the
    /// buttons' faces.
    private func drawAdvanceControls(_ layout: TouchControlLayout, palette: ControllerPalette, in context: CGContext) {
        let isSP = layout.panel == .gameBoyAdvanceSP
        if let hinge = layout.hinge { drawHinge(cgRect(hinge), palette: palette, in: context) }
        drawShoulder(.l, label: "L", active: lastInput.l, palette: palette, in: context)
        drawShoulder(.r, label: "R", active: lastInput.r, palette: palette, in: context)
        if let dpad = layout.drawnRect(.dpad) {
            if isSP {
                let rect = cgRect(dpad)
                drawHollow(UIBezierPath(ovalIn: rect.insetBy(dx: -rect.width * 0.12, dy: -rect.width * 0.12)), palette: palette, in: context)
            }
            drawCrossDPad(dpad, face: palette.pill, input: lastInput, palette: palette, in: context)
        }
        if isSP { drawButtonGroove(margin: 16, palette: palette, in: context) }
        drawFaceButton(.a, label: "A", active: lastInput.a, palette: palette, in: context)
        drawFaceButton(.b, label: "B", active: lastInput.b, palette: palette, in: context)
        if let speaker = layout.speaker { drawSpeaker(cgRect(speaker), palette: palette, in: context) }
        for (control, label, active) in [(TouchControl.select, "SELECT", lastInput.select), (.start, "START", lastInput.start)] {
            guard isSP else {
                drawPlatedButton(control, label: label, active: active, palette: palette, in: context)
                continue
            }
            guard let button = layout.drawnRect(control) else { continue }
            let rect = cgRect(button)
            let hollow = rect.insetBy(dx: -rect.width / 2, dy: -rect.height / 2)
            drawHollow(UIBezierPath(ovalIn: hollow), palette: palette, in: context)
            drawFaceButton(control, label: nil, active: active, palette: palette, in: context)
            drawLettering(label, size: 11, at: CGPoint(x: rect.midX, y: rect.midY), distance: -hollow.height / 2 - 17, tilt: 0, in: context, palette: palette)
        }
    }

    /// A dish pressed into the body: shade under its top edge, light along its bottom.
    private func drawHollow(_ path: UIBezierPath, palette: ControllerPalette, in context: CGContext) {
        context.setFillColor(palette.groove.cgColor)
        context.addPath(path.cgPath)
        context.fillPath()
        drawEdges(path, top: palette.edgeShade, bottom: palette.edgeLight, in: context)
    }

    /// A round gray button, its letter pressed into the face.
    private func drawFaceButton(_ control: TouchControl, label: String?, active: Bool, palette: ControllerPalette, in context: CGContext) {
        guard let button = resolver.layout.drawnRect(control) else { return }
        let face = cgRect(button).offsetBy(dx: 0, dy: active ? Self.pressDepth : 0)
        drawRaised(UIBezierPath(ovalIn: face), top: lighter(palette.pill, by: 0.3), bottom: darker(palette.pill, by: 0.1), pressedFace: palette.pillPressed, pressed: active, palette: palette, in: context)
        if let label { drawPressedLettering(label, size: face.height * 0.42, in: face, palette: palette) }
    }

    /// L or R, square where it meets the screen's edge: the top for a Game Boy Advance's, whose outer
    /// corner is broad like the console's own, and the side for an SP's.
    private func drawShoulder(_ control: TouchControl, label: String, active: Bool, palette: ControllerPalette, in context: CGContext) {
        guard let button = resolver.layout.drawnRect(control) else { return }
        let face = cgRect(button).offsetBy(dx: 0, dy: active ? Self.pressDepth : 0)
        let isSP = resolver.layout.panel == .gameBoyAdvanceSP
        var outer: (top: CGFloat, bottom: CGFloat) = isSP ? (0, 0) : (0, face.height * 0.5)
        var inner: (top: CGFloat, bottom: CGFloat) = isSP ? (9, 9) : (0, face.height * 0.25)
        // Moved off that edge, it's round all the way.
        if resolver.layout.edits[.control(control)] != .zero { (outer, inner) = ((9, 9), (9, 9)) }
        let left = control == .l ? outer : inner, right = control == .l ? inner : outer
        let path = CGMutablePath()
        path.move(to: CGPoint(x: face.midX, y: face.minY))
        path.addArc(tangent1End: CGPoint(x: face.maxX, y: face.minY), tangent2End: CGPoint(x: face.maxX, y: face.maxY), radius: right.top)
        path.addArc(tangent1End: CGPoint(x: face.maxX, y: face.maxY), tangent2End: CGPoint(x: face.minX, y: face.maxY), radius: right.bottom)
        path.addArc(tangent1End: CGPoint(x: face.minX, y: face.maxY), tangent2End: CGPoint(x: face.minX, y: face.minY), radius: left.bottom)
        path.addArc(tangent1End: CGPoint(x: face.minX, y: face.minY), tangent2End: CGPoint(x: face.maxX, y: face.minY), radius: left.top)
        path.closeSubpath()
        drawRaised(UIBezierPath(cgPath: path), top: lighter(palette.pill, by: 0.45), bottom: darker(palette.pill, by: 0.2), pressedFace: palette.pillPressed, pressed: active, palette: palette, in: context)
        drawPressedLettering(label, size: face.height * 0.5, in: face, palette: palette)
    }

    /// The SP's hinge: a barrel in the body's color, in three sections.
    private func drawHinge(_ rect: CGRect, palette: ControllerPalette, in context: CGContext) {
        let end = rect.width * 0.14
        for section in [
            CGRect(x: rect.minX, y: rect.minY, width: end, height: rect.height),
            CGRect(x: rect.minX + end + 2, y: rect.minY, width: rect.width - 2 * end - 4, height: rect.height),
            CGRect(x: rect.maxX - end, y: rect.minY, width: end, height: rect.height),
        ] {
            drawRaised(UIBezierPath(roundedRect: section, cornerRadius: 4), top: lighter(palette.bodyTop, by: 0.25), bottom: darker(palette.bodyBottom, by: 0.12), pressedFace: palette.bodyBottom, pressed: false, palette: palette, in: context)
        }
    }

    /// Four rows of four small holes.
    private func drawSpeaker(_ rect: CGRect, palette: ControllerPalette, in context: CGContext) {
        let hole: CGFloat = 4
        let step = (rect.width - hole) / 3
        for row in 0..<4 {
            for column in 0..<4 {
                let origin = CGPoint(x: rect.minX + CGFloat(column) * step, y: rect.minY + CGFloat(row) * step)
                context.setFillColor(palette.edgeLight.cgColor)
                context.fillEllipse(in: CGRect(x: origin.x, y: origin.y + 1, width: hole, height: hole))
                context.setFillColor(palette.dpadDimple.cgColor)
                context.fillEllipse(in: CGRect(origin: origin, size: CGSize(width: hole, height: hole)))
            }
        }
    }

    /// Where the physical controller lines up: a band joined to a rounded tab, lit from above
    /// with a shadow below.
    private func drawAlignmentGuide(_ guide: TouchAlignmentGuide, palette: ControllerPalette, in context: CGContext) {
        let tab = cgRect(guide.tab)
        let path = UIBezierPath(roundedRect: cgRect(guide.bar), cornerRadius: guide.barCornerRadius)
        path.append(UIBezierPath(
            roundedRect: tab,
            byRoundingCorners: [.bottomLeft, .bottomRight],
            cornerRadii: CGSize(width: tab.width / 2, height: tab.width / 2)
        ))
        let center = guide.bar.center
        path.apply(CGAffineTransform(translationX: -center.x, y: -center.y))
        path.apply(CGAffineTransform(rotationAngle: guide.rotation))
        path.apply(CGAffineTransform(translationX: center.x, y: center.y))
        func fill(_ color: UIColor, offsetBy dy: CGFloat) {
            context.saveGState()
            context.translateBy(x: 0, y: dy)
            context.setFillColor(color.cgColor)
            context.addPath(path.cgPath)
            context.fillPath()
            context.restoreGState()
        }
        fill(palette.guideShadow, offsetBy: 1.5)
        context.saveGState()
        context.addPath(path.cgPath)
        context.clip()
        fill(palette.guideHighlight, offsetBy: 0)
        fill(palette.guide, offsetBy: 1)
        context.restoreGState()
    }

    /// A Game Boy's D-pad: one raised cross with an arrow pressed into each arm and a shallow dip
    /// at the center. Held, the whole pad tilts toward the held side: that end sinks away from the
    /// well around it and darkens, and the far end comes up and catches the light.
    private func drawCrossDPad(_ touchRect: TouchRect, face: UIColor, input: EmulatorInputState, palette: ControllerPalette, in context: CGContext) {
        let rect = cgRect(touchRect)
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let tilt = DPadTilt(input: input, rect: rect)
        let level = crossPath(in: rect)
        let path = tilt?.tilting(level) ?? level
        if tilt != nil {
            context.setFillColor(Self.dpadWell.cgColor)
            context.addPath(level.cgPath)
            context.fillPath()
            drawEdges(level, top: palette.edgeShade, bottom: nil, in: context)
            drawRim(level, palette: palette, in: context)
        }
        drawRaised(path, top: lighter(face), bottom: face, pressedFace: face, pressed: false, palette: palette, in: context)

        let dimpleColor = face == palette.dpad ? palette.dpadDimple : darker(face, by: 0.2)
        // Each arm's outer end, and the angle its arrow points.
        let sides: [(end: CGPoint, angle: CGFloat)] = [
            (CGPoint(x: rect.midX, y: rect.minY), -.pi / 2),
            (CGPoint(x: rect.midX, y: rect.maxY), .pi / 2),
            (CGPoint(x: rect.minX, y: rect.midY), .pi),
            (CGPoint(x: rect.maxX, y: rect.midY), 0),
        ]
        // Each arrow sits in the middle of its arm, two thirds of the way out from the center.
        for side in sides {
            let point = CGPoint(x: (side.end.x * 2 + center.x) / 3, y: (side.end.y * 2 + center.y) / 3)
            drawArrow(pointing: side.angle, at: tilt?.tilting(point) ?? point, size: rect.width / 7, color: dimpleColor, palette: palette, in: context)
        }

        if let tilt, let light = CGGradient(
            colorsSpace: CGColorSpaceCreateDeviceRGB(),
            colors: [
                UIColor.black.withAlphaComponent(0.3).cgColor, UIColor.black.withAlphaComponent(0.22).cgColor, UIColor.black.withAlphaComponent(0).cgColor,
                UIColor.white.withAlphaComponent(0).cgColor, UIColor.white.withAlphaComponent(0.12).cgColor,
            ] as CFArray,
            locations: [0, 0.32, 0.5, 0.5, 1]
        ) {
            context.saveGState()
            context.addPath(path.cgPath)
            context.clip()
            context.drawLinearGradient(light, start: tilt.lowEnd, end: tilt.highEnd, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
            context.restoreGState()
        }

        let dimple = rect.width / 3 * 0.62
        let dip = UIBezierPath(ovalIn: CGRect(x: center.x - dimple / 2, y: center.y - dimple / 2, width: dimple, height: dimple))
        context.setFillColor(dimpleColor.cgColor)
        context.addPath(dip.cgPath)
        context.fillPath()
        // Hollowed out, so lit the other way round: shade under its top edge, light along its bottom.
        drawEdges(dip, top: palette.edgeShade, bottom: palette.edgeLight, in: context)
    }

    /// An arrow pressed into a D-pad arm, pointing outward. Like the menu button's wordmark, lit from
    /// above: its floor is in shade and light catches the edge below it.
    private func drawArrow(pointing angle: CGFloat, at point: CGPoint, size: CGFloat, color: UIColor, palette: ControllerPalette, in context: CGContext) {
        let triangle = UIBezierPath()
        triangle.move(to: CGPoint(x: size / 2, y: 0))
        triangle.addLine(to: CGPoint(x: -size / 2, y: -size * 0.55))
        triangle.addLine(to: CGPoint(x: -size / 2, y: size * 0.55))
        triangle.close()
        triangle.apply(CGAffineTransform(rotationAngle: angle))
        triangle.apply(CGAffineTransform(translationX: point.x, y: point.y))
        context.saveGState()
        context.translateBy(x: 0, y: 1)
        context.setFillColor(palette.edgeLight.cgColor)
        context.addPath(triangle.cgPath)
        context.fillPath()
        context.restoreGState()
        context.setFillColor(color.cgColor)
        context.addPath(triangle.cgPath)
        context.fillPath()
    }

    /// One outline, so the rim follows the cross's edge and not the two bars inside it.
    private func crossPath(in rect: CGRect) -> UIBezierPath {
        let arm = rect.width / 3
        let corner = arm * 0.18
        return UIBezierPath(cgPath: UIBezierPath(roundedRect: rect.insetBy(dx: 0, dy: arm), cornerRadius: corner).cgPath
            .union(UIBezierPath(roundedRect: rect.insetBy(dx: arm, dy: 0), cornerRadius: corner).cgPath))
    }

    /// Up, down, left and right on the Playtiles D-pad.
    private func dpadCircles(in rect: CGRect) -> [CGRect] {
        let diameter = min(rect.width, rect.height) * 121 / 347
        return [
            CGPoint(x: rect.midX - diameter / 2, y: rect.minY),
            CGPoint(x: rect.midX - diameter / 2, y: rect.maxY - diameter),
            CGPoint(x: rect.minX, y: rect.midY - diameter / 2),
            CGPoint(x: rect.maxX - diameter, y: rect.midY - diameter / 2),
        ].map { CGRect(origin: $0, size: CGSize(width: diameter, height: diameter)) }
    }

    /// The Playtiles D-pad: four circles, each about a third of the pad across.
    private func drawCircleDPad(_ touchRect: TouchRect, input: EmulatorInputState, palette: ControllerPalette, in context: CGContext) {
        let pressedSides = [input.up, input.down, input.left, input.right]
        for (circle, pressed) in zip(dpadCircles(in: cgRect(touchRect)), pressedSides) {
            let circle = circle.offsetBy(dx: 0, dy: pressed ? Self.pressDepth : 0)
            drawRaised(UIBezierPath(ovalIn: circle), top: lighter(palette.dpad), bottom: palette.dpad, pressedFace: palette.dpadPressed, pressed: pressed, palette: palette, in: context)
        }
    }

    /// Labels identify the remapped inputs under each sideways tile's physical buttons.
    private func drawMappedButton(_ control: TouchControl, rect: TouchRect, palette: ControllerPalette, in context: CGContext) {
        let label: String
        let active: Bool
        switch control {
        case .a: label = "A"; active = lastInput.a
        case .b: label = "B"; active = lastInput.b
        case .start: label = "START"; active = lastInput.start
        case .select: label = "SELECT"; active = lastInput.select
        case .dpad, .l, .r: return
        }
        let face = cgRect(rect).offsetBy(dx: 0, dy: active ? Self.pressDepth : 0)
        let isFaceButton = control == .a || control == .b
        drawRaised(UIBezierPath(ovalIn: face),
                   top: isFaceButton ? palette.buttonTop : lighter(palette.pill),
                   bottom: isFaceButton ? palette.buttonBottom : palette.pill,
                   pressedFace: isFaceButton ? palette.buttonPressed : palette.pillPressed,
                   pressed: active, palette: palette, in: context)
        let text = NSAttributedString(string: label, attributes: [
            .font: UIFont.systemFont(ofSize: min(14, face.width / CGFloat(label.count + 1)), weight: .bold),
            .foregroundColor: isFaceButton ? palette.buttonText ?? palette.pillText : palette.pillText,
        ])
        let size = text.size()
        text.draw(at: CGPoint(x: face.midX - size.width / 2, y: face.midY - size.height / 2))
    }

    /// START or SELECT as the Game Boy Advance has them: a small round button, with its name on a
    /// slanted plate pressed into the body beside it.
    private func drawPlatedButton(_ control: TouchControl, label: String, active: Bool, palette: ControllerPalette, in context: CGContext) {
        let layout = resolver.layout
        guard let button = layout.drawnRect(control), let plate = layout.labelPlates[control] else { return }
        let plateRect = cgRect(plate)
        context.saveGState()
        context.translateBy(x: plateRect.midX, y: plateRect.midY)
        context.rotate(by: CGFloat(layout.labelPlateTilt))
        let local = CGRect(x: -plateRect.width / 2, y: -plateRect.height / 2, width: plateRect.width, height: plateRect.height)
        context.setFillColor(palette.groove.cgColor)
        context.addPath(UIBezierPath(roundedRect: local, cornerRadius: local.height / 2).cgPath)
        context.fillPath()
        let string = NSAttributedString(string: label, attributes: [
            .font: UIFont.systemFont(ofSize: local.height * 0.62, weight: .heavy),
            .kern: local.height * 0.08,
            .foregroundColor: palette.lettering,
        ])
        let size = string.size()
        string.draw(at: CGPoint(x: -size.width / 2, y: -size.height / 2))
        context.restoreGState()

        let face = cgRect(button).offsetBy(dx: 0, dy: active ? Self.pressDepth : 0)
        drawRaised(UIBezierPath(ovalIn: face), top: lighter(palette.pill, by: 0.45), bottom: darker(palette.pill, by: 0.2), pressedFace: palette.pillPressed, pressed: active, palette: palette, in: context)
    }

    /// The recessed channel A and B sit in, along the line between them, reaching half of `margin`
    /// past each.
    private func drawButtonGroove(margin: CGFloat = 10, palette: ControllerPalette, in context: CGContext) {
        // A and B moved apart leave the channel that joined them.
        let edits = resolver.layout.edits
        guard edits[.control(.a)] == edits[.control(.b)],
              let a = resolver.layout.drawnRect(.a), let b = resolver.layout.drawnRect(.b) else { return }
        let from = CGPoint(x: b.center.x, y: b.center.y)
        let to = CGPoint(x: a.center.x, y: a.center.y)
        let length = hypot(to.x - from.x, to.y - from.y)
        let height = CGFloat(a.width) + margin
        context.saveGState()
        context.translateBy(x: (from.x + to.x) / 2, y: (from.y + to.y) / 2)
        context.rotate(by: atan2(to.y - from.y, to.x - from.x))
        let groove = CGRect(x: -length / 2 - height / 2, y: -height / 2, width: length + height, height: height)
        context.setFillColor(palette.groove.cgColor)
        context.addPath(UIBezierPath(roundedRect: groove, cornerRadius: height / 2).cgPath)
        context.fillPath()
        context.restoreGState()
    }

    /// A or B: a domed button, lit from above. On a Game Boy the letter is printed below it.
    private func drawRoundButton(_ control: TouchControl, label: String?, active: Bool, palette: ControllerPalette, in context: CGContext) {
        guard let touchRect = resolver.layout.drawnRect(control) else { return }
        let rect = cgRect(touchRect)
        let face = rect.offsetBy(dx: 0, dy: active ? Self.pressDepth : 0)
        drawRaised(UIBezierPath(ovalIn: face), top: palette.buttonTop, bottom: palette.buttonBottom, pressedFace: palette.buttonPressed, pressed: active, palette: palette, in: context)
        guard let label else { return }
        drawLettering(label, size: 15, at: CGPoint(x: rect.midX, y: rect.midY), distance: rect.height / 2 + 5, tilt: buttonTilt, in: context, palette: palette)
    }

    /// START and SELECT on the Game Boy layout: a pill turned by the layout's tilt, its name
    /// printed level below it, as on a Game Boy.
    private func drawTiltedPill(_ control: TouchControl, label: String, active: Bool, palette: ControllerPalette, in context: CGContext) {
        guard let touchRect = resolver.layout.drawnRect(control) else { return }
        let rect = cgRect(touchRect)
        let tilt = CGFloat(resolver.layout.selectStartTilt)
        let origin = CGPoint(x: rect.midX, y: rect.midY)
        context.saveGState()
        context.translateBy(x: origin.x, y: origin.y)
        context.rotate(by: tilt)
        let pill = CGRect(x: -rect.width / 2, y: -rect.height / 2, width: rect.width, height: rect.height)
            .offsetBy(dx: 0, dy: active ? Self.pressDepth : 0)
        drawRaised(UIBezierPath(roundedRect: pill, cornerRadius: pill.height / 2), top: lighter(palette.pill, by: 0.45), bottom: darker(palette.pill, by: 0.2), pressedFace: palette.pillPressed, pressed: active, palette: palette, in: context)
        context.restoreGState()
        // Just below the tilted pill's lowest point.
        let drop = abs(sin(tilt)) * rect.width / 2 + cos(tilt) * rect.height / 2
        drawLettering(label, size: 11, at: origin, distance: drop + 4, tilt: 0, in: context, palette: palette)
    }

    /// A pill with its label inside, as in the Playtiles artwork.
    private func drawPill(_ touchRect: TouchRect?, label: String, labelScale: CGFloat = 0.36, active: Bool, palette: ControllerPalette, in context: CGContext) {
        guard let touchRect else { return }
        let rect = cgRect(touchRect).offsetBy(dx: 0, dy: active ? Self.pressDepth : 0)
        // A rubber pill is rounded across its height, so its top catches more light than a flat face.
        drawRaised(UIBezierPath(roundedRect: rect, cornerRadius: min(rect.width, rect.height) / 2), top: lighter(palette.pill, by: 0.45), bottom: darker(palette.pill, by: 0.2), pressedFace: palette.pillPressed, pressed: active, palette: palette, in: context)
        drawPressedLettering(label, size: max(9, min(rect.width, rect.height) * labelScale), kern: 1, in: rect, palette: palette)
    }

    /// Lettering pressed into a face like the menu button's wordmark: the top edge of each letter's
    /// recess throws shade over it, and light catches the edge below it.
    private func drawPressedLettering(_ label: String, size fontSize: CGFloat, kern: CGFloat = 0, in rect: CGRect, palette: ControllerPalette) {
        func lettering(_ color: UIColor) -> NSAttributedString {
            NSAttributedString(string: label, attributes: [
                .font: UIFont.systemFont(ofSize: fontSize, weight: .bold),
                .kern: kern,
                .foregroundColor: color,
            ])
        }
        let size = lettering(palette.pillText).size()
        let origin = CGPoint(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2)
        lettering(palette.edgeLight).draw(at: CGPoint(x: origin.x, y: origin.y + 1))
        lettering(palette.edgeShade).draw(at: CGPoint(x: origin.x, y: origin.y - 1.5))
        lettering(palette.pillText).draw(at: origin)
    }

    /// The Game Boy layout's printed lettering: small spaced capitals, `distance` below `origin`
    /// in a frame turned by `tilt`.
    private func drawLettering(_ label: String, size: CGFloat, at origin: CGPoint, distance: CGFloat, tilt: CGFloat, in context: CGContext, palette: ControllerPalette) {
        context.saveGState()
        context.translateBy(x: origin.x, y: origin.y)
        context.rotate(by: tilt)
        let string = NSAttributedString(string: label, attributes: [
            .font: UIFont.systemFont(ofSize: size, weight: .heavy),
            .kern: size * 0.12,
            .foregroundColor: palette.lettering,
        ])
        let textSize = string.size()
        // Kerning adds space after the last letter too; centering ignores it.
        string.draw(at: CGPoint(x: -(textSize.width - size * 0.12) / 2, y: distance))
        context.restoreGState()
    }

    /// The tilt of the line from B to A, which the channel and the A and B lettering follow.
    private var buttonTilt: CGFloat {
        let layout = resolver.layout
        guard let a = layout.drawnRect(.a)?.center, let b = layout.drawnRect(.b)?.center else { return 0 }
        // The built-in slope, wherever the player moved the two.
        let movedA = layout.edits[.control(.a)], movedB = layout.edits[.control(.b)]
        return atan2(CGFloat((a.y - movedA.y) - (b.y - movedB.y)), CGFloat((a.x - movedA.x) - (b.x - movedB.x)))
    }

    /// How far a pressed control's face sinks, as the menu button's wordmark does.
    private static let pressDepth: CGFloat = 1

    /// The hole a tilted D-pad's held side leaves in the body.
    private static let dpadWell = UIColor.black.withAlphaComponent(0.42)

    /// A control raised from the body like the menu button: a face lit from above, with light along
    /// its top edge and shade along its bottom, a thin rim, and a shadow below. Pressed, the face goes flat and the shadow shrinks; callers move the path
    /// down by `pressDepth` so it sinks too.
    private func drawRaised(
        _ path: UIBezierPath,
        top: UIColor,
        bottom: UIColor,
        pressedFace: UIColor,
        pressed: Bool,
        palette: ControllerPalette,
        in context: CGContext
    ) {
        context.saveGState()
        // A shadow offset is in device space, so it falls straight down even on a tilted pill.
        context.setShadow(
            offset: CGSize(width: 0, height: pressed ? 1 : 3),
            blur: 4,
            color: UIColor.black.withAlphaComponent(pressed ? 0.15 : 0.4).cgColor
        )
        context.setFillColor((pressed ? pressedFace : bottom).cgColor)
        context.addPath(path.cgPath)
        context.fillPath()
        context.restoreGState()
        if !pressed {
            context.saveGState()
            context.addPath(path.cgPath)
            context.clip()
            fillVerticalGradient(path.bounds, from: top, to: bottom, in: context)
            context.restoreGState()
        }
        // Raised, light catches the top edge and the bottom edge is in shade. Pressed in, the top
        // edge shades the face instead.
        if pressed {
            drawEdges(path, top: palette.edgeShade, bottom: nil, in: context)
        } else {
            drawEdges(path, top: palette.edgeLight, bottom: palette.edgeShade, in: context)
        }
        drawRim(path, palette: palette, in: context)
    }

    private func drawRim(_ path: UIBezierPath, palette: ControllerPalette, in context: CGContext) {
        context.setStrokeColor(palette.logo.withAlphaComponent(0.35).cgColor)
        context.setLineWidth(1)
        context.addPath(path.cgPath)
        context.strokePath()
    }

    /// Light or shade just inside a shape's top and bottom edges, fading inward. Each is the shadow
    /// cast into the shape by what's outside it, so it follows any outline. Shadow offsets are in
    /// device space, so a tilted pill is still lit from above.
    private func drawEdges(_ path: UIBezierPath, top: UIColor?, bottom: UIColor?, in context: CGContext) {
        let outside = UIBezierPath(rect: path.bounds.insetBy(dx: -8, dy: -8))
        outside.append(path)
        outside.usesEvenOddFillRule = true
        // Deeper on bigger controls, so a short pill and the D-pad both read as shaped.
        let depth = min(max(path.bounds.height * 0.15, 1.5), 3)
        for (color, offset) in [(top, depth), (bottom, -depth)] as [(UIColor?, CGFloat)] {
            guard let color else { continue }
            context.saveGState()
            context.addPath(path.cgPath)
            context.clip()
            context.setShadow(offset: CGSize(width: 0, height: offset), blur: depth + 0.5, color: color.cgColor)
            context.setFillColor(UIColor.black.cgColor)
            context.addPath(outside.cgPath)
            context.drawPath(using: .eoFill)
            context.restoreGState()
        }
    }

    /// The shaded bottom of a face: `color` moved `amount` of the way toward black.
    private func darker(_ color: UIColor, by amount: CGFloat) -> UIColor {
        color.darker(by: amount)
    }

    /// The lit top of a face: `color` moved `amount` of the way toward white.
    private func lighter(_ color: UIColor, by amount: CGFloat = 0.12) -> UIColor {
        color.lighter(by: amount)
    }

    private func fillVerticalGradient(_ rect: CGRect, from top: UIColor, to bottom: UIColor, in context: CGContext) {
        guard let gradient = CGGradient(
            colorsSpace: CGColorSpaceCreateDeviceRGB(),
            colors: [top.cgColor, bottom.cgColor] as CFArray,
            locations: [0, 1]
        ) else { return }
        context.drawLinearGradient(
            gradient,
            start: CGPoint(x: rect.midX, y: rect.minY),
            end: CGPoint(x: rect.midX, y: rect.maxY),
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
        )
    }

    private func roundedRect(_ rect: CGRect, radius: CGFloat, bottomRightRadius: CGFloat) -> UIBezierPath {
        let path = UIBezierPath()
        path.move(to: CGPoint(x: rect.minX + radius, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - radius, y: rect.minY))
        path.addArc(withCenter: CGPoint(x: rect.maxX - radius, y: rect.minY + radius), radius: radius, startAngle: -.pi / 2, endAngle: 0, clockwise: true)
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - bottomRightRadius))
        path.addArc(withCenter: CGPoint(x: rect.maxX - bottomRightRadius, y: rect.maxY - bottomRightRadius), radius: bottomRightRadius, startAngle: 0, endAngle: .pi / 2, clockwise: true)
        path.addLine(to: CGPoint(x: rect.minX + radius, y: rect.maxY))
        path.addArc(withCenter: CGPoint(x: rect.minX + radius, y: rect.maxY - radius), radius: radius, startAngle: .pi / 2, endAngle: .pi, clockwise: true)
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + radius))
        path.addArc(withCenter: CGPoint(x: rect.minX + radius, y: rect.minY + radius), radius: radius, startAngle: .pi, endAngle: .pi * 1.5, clockwise: true)
        path.close()
        return path
    }

    private func cgRect(_ rect: TouchRect) -> CGRect {
        CGRect(x: rect.x, y: rect.y, width: rect.width, height: rect.height)
    }
}

/// A D-pad tilted about its center toward the held side, seen from above: the held end is farther
/// away, so it's drawn smaller, and the far end is nearer, so it's drawn bigger.
private struct DPadTilt {
    /// How much smaller the held end is drawn, and how much bigger the far end is.
    private static let depth: CGFloat = 0.06
    /// How far down the held end moves, like a pressed button.
    private static let sink: CGFloat = 1

    private let center: CGPoint
    private let radius: CGFloat
    /// Points from the center to the held side. Its length is 1.
    private let direction: CGVector

    /// Nil when no direction is held, or when opposite ones cancel out.
    init?(input: EmulatorInputState, rect: CGRect) {
        let across: CGFloat = (input.right ? 1 : 0) - (input.left ? 1 : 0)
        let along: CGFloat = (input.down ? 1 : 0) - (input.up ? 1 : 0)
        let length = hypot(across, along)
        guard length > 0 else { return nil }
        center = CGPoint(x: rect.midX, y: rect.midY)
        radius = rect.width / 2
        direction = CGVector(dx: across / length, dy: along / length)
    }

    var lowEnd: CGPoint { CGPoint(x: center.x + direction.dx * radius, y: center.y + direction.dy * radius) }
    var highEnd: CGPoint { CGPoint(x: center.x - direction.dx * radius, y: center.y - direction.dy * radius) }

    func tilting(_ point: CGPoint) -> CGPoint {
        let x = point.x - center.x, y = point.y - center.y
        // 1 at the held end, 0 across the center, -1 at the far end.
        let lowness = (x * direction.dx + y * direction.dy) / radius
        let scale = 1 - Self.depth * lowness
        return CGPoint(x: center.x + x * scale, y: center.y + y * scale + Self.sink * max(lowness, 0))
    }

    func tilting(_ path: UIBezierPath) -> UIBezierPath {
        let tilted = CGMutablePath()
        path.cgPath.applyWithBlock { element in
            let points = element.pointee.points
            switch element.pointee.type {
            case .moveToPoint: tilted.move(to: tilting(points[0]))
            case .addLineToPoint: tilted.addLine(to: tilting(points[0]))
            case .addQuadCurveToPoint: tilted.addQuadCurve(to: tilting(points[1]), control: tilting(points[0]))
            case .addCurveToPoint: tilted.addCurve(to: tilting(points[2]), control1: tilting(points[0]), control2: tilting(points[1]))
            case .closeSubpath: tilted.closeSubpath()
            @unknown default: break
            }
        }
        return UIBezierPath(cgPath: tilted)
    }
}

extension TouchHaptics {
    /// The impact intensity for a press, or nil when haptics are off.
    var intensity: CGFloat? {
        switch self {
        case .off: nil
        case .light: 0.55
        case .medium: 0.9
        }
    }
}
