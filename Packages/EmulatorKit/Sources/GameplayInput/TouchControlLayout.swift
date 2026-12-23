import Foundation

/// The built-in on-screen controller layouts. Raw values are stored in settings.
public enum TouchControlStyle: String, Codable, Sendable, CaseIterable {
    /// The original Game Boy's front panel: the screen on top, the D-pad left, A above and right
    /// of B, and SELECT and START side by side below them, at the hardware's sizes and angles.
    case gameBoy
    /// The Playtiles GBC skin's portrait layout, or two sideways tiles in landscape.
    case playtiles

    /// The 1242-pixel iPhone display class is the narrowest with at least 68 mm of screen width
    /// (1242 pixels at 458 ppi). Native dimensions keep availability independent of Display Zoom.
    public func isAvailable(nativeWidth: Double, nativeHeight: Double) -> Bool {
        self != .playtiles || min(nativeWidth, nativeHeight) >= 1242
    }

    public func forGameplay(controllerConnected: Bool, playtilesSupported: Bool = true) -> Self {
        controllerConnected || !playtilesSupported ? .gameBoy : self
    }
}

/// Which way gameplay may face. Raw values are stored in settings.
public enum ScreenOrientation: String, Codable, Sendable, CaseIterable {
    /// Follows the phone as it turns, within iOS's rotation lock.
    case automatic
    case portrait
    /// Either landscape direction, following the phone between them.
    case landscape
}

/// How the game picture is scaled into its frame. Raw values are stored in settings.
public enum ScreenScaling: String, Codable, Sendable, CaseIterable {
    /// The largest whole number of device pixels per Game Boy pixel, so every pixel is the same size.
    case integer
    /// As large as the frame allows at the Game Boy's shape, with pixel edges smoothed so the
    /// pixels still look even.
    case fill

    /// Where a `sourceWidth` by `sourceHeight` picture goes in `frame`, centered. Integer scaling
    /// snaps it to whole device pixels at `pixelsPerPoint`; a frame too small for one whole
    /// multiple falls back to fill.
    public func picture(sourceWidth: Double, sourceHeight: Double, in frame: TouchRect, pixelsPerPoint: Double) -> TouchRect {
        let pixels = max(pixelsPerPoint, 1)
        let fit = min(frame.width / sourceWidth, frame.height / sourceHeight)
        var width = sourceWidth * fit, height = sourceHeight * fit
        if self == .integer {
            let multiple = floor(fit * pixels + 1e-9)
            if multiple >= 1 {
                width = sourceWidth * multiple / pixels
                height = sourceHeight * multiple / pixels
            }
        }
        var x = frame.x + (frame.width - width) / 2
        var y = frame.y + (frame.height - height) / 2
        if self == .integer {
            x = (x * pixels).rounded(.down) / pixels
            y = (y * pixels).rounded(.down) / pixels
        }
        return TouchRect(x: x, y: y, width: width, height: height)
    }
}

/// The on-screen controller's colors, the same across layouts. Raw values are stored in settings.
public enum ControllerTheme: String, Codable, Sendable, CaseIterable {
    /// Classic in Light Mode, Dark in Dark Mode.
    case matchSystem
    /// Game Boy colors: a warm gray body, magenta A and B, and navy lettering.
    case classic
    /// The same design on a near-black body.
    case dark
}

/// The console whose picture and buttons a layout is for.
public enum TouchConsole: Sendable {
    /// A Game Boy or Game Boy Color.
    case gameBoy
    /// A Game Boy Advance, with its wider picture and L and R.
    case gameBoyAdvance

    var picture: (width: Double, height: Double) {
        switch self {
        case .gameBoy: (160, 144)
        case .gameBoyAdvance: (240, 160)
        }
    }
}

/// The hardware a layout recreates, which decides how its controls are drawn.
public enum TouchPanel: Sendable {
    case gameBoy
    case gameBoyAdvance
    case gameBoyAdvanceSP
    case playtiles
}

/// A drawn control, for looking up its artwork. Raw values are stored with edited layouts.
public enum TouchControl: String, Codable, CodingKeyRepresentable, CaseIterable, Hashable, Sendable {
    case dpad
    case a
    case b
    case start
    case select
    case l
    case r
}

/// Marks where a physical controller overlay sits on the screen. Drawn only; it takes no touches.
public struct TouchAlignmentGuide: Equatable, Sendable {
    /// The guide's band before rotation. Its bottom edge meets the physical controller.
    public let bar: TouchRect
    /// A tab hanging from the bar, its bottom fully rounded.
    public let tab: TouchRect
    /// Clockwise rotation of the guide about the band's center, in radians.
    public let rotation: Double
    public let barCornerRadius: Double

    public init(bar: TouchRect, tab: TouchRect, rotation: Double = 0, barCornerRadius: Double = 0) {
        self.bar = bar
        self.tab = tab
        self.rotation = rotation
        self.barCornerRadius = barCornerRadius
    }
}

/// Another physical button sending the same input as a primary control.
public struct TouchButtonTarget: Equatable, Sendable {
    public let control: TouchControl
    public let area: TouchRect
    public let artwork: TouchRect

    public init(control: TouchControl, area: TouchRect, artwork: TouchRect) {
        self.control = control
        self.area = area
        self.artwork = artwork
    }
}

public struct TouchControlLayout: Equatable, Sendable {
    public let panel: TouchPanel
    /// Directions are measured from the D-pad's center.
    public internal(set) var dpad: TouchRect
    /// Where a touch counts as the D-pad.
    public internal(set) var dpadHitArea: TouchRect
    public internal(set) var a: TouchRect
    public internal(set) var b: TouchRect
    public internal(set) var start: TouchRect
    public internal(set) var select: TouchRect
    /// The Game Boy Advance's shoulder buttons. Nil on the other consoles' layouts.
    public internal(set) var l: TouchRect?
    public internal(set) var r: TouchRect?
    /// Where the game picture goes. Screen Scaling decides how the picture fills it.
    public internal(set) var screen: TouchRect
    /// Where a tap opens the app's menu: the logo, and the game picture when that's turned on.
    public internal(set) var menuAreas: [TouchRect]
    /// The glass around the game picture, when the layout draws one. Drawn only.
    public internal(set) var bezel: TouchRect?
    /// How far START and SELECT, and the lettering under them, tilt, in radians. Negative tilts
    /// rise to the right.
    public let selectStartTilt: Double
    /// Where a control is drawn, when that differs from where it responds to touches.
    public internal(set) var artwork: [TouchControl: TouchRect]
    public let alignmentGuide: TouchAlignmentGuide?
    public let additionalAlignmentGuides: [TouchAlignmentGuide]
    public let additionalButtons: [TouchButtonTarget]
    /// Where the Press Any logo is printed. Drawn only; it takes no touches.
    public let logo: TouchRect?
    /// Recessed plates carrying a control's name beside it, as the Game Boy Advance prints START
    /// and SELECT, turned by `labelPlateTilt` radians about their centers. Drawn only.
    public internal(set) var labelPlates: [TouchControl: TouchRect]
    public let labelPlateTilt: Double
    /// The barrel joining a Game Boy Advance SP's lid to its controls. Drawn only.
    public internal(set) var hinge: TouchRect?
    /// The speaker holes on a Game Boy Advance SP. Drawn only.
    public internal(set) var speaker: TouchRect?
    /// Where a capsule grown from the logo may reach past the bounds it's given, the view's safe
    /// area. Nil keeps it inside them.
    public let activityReach: TouchRect?
    public let dpadDeadZoneFraction: Double
    /// How large the weaker axis must be relative to the stronger one to count as a diagonal.
    public let dpadDiagonalRatio: Double
    /// What the player changed, as far as it could be applied. Empty in a built-in layout.
    public internal(set) var edits = LayoutEdits()
    /// The picture sizes the player can choose, in device pixels per game pixel. Nil when the layout
    /// can't be edited.
    public internal(set) var screenMultiples: ClosedRange<Int>?

    public init(
        panel: TouchPanel = .gameBoy,
        dpad: TouchRect,
        dpadHitArea: TouchRect? = nil,
        a: TouchRect,
        b: TouchRect,
        start: TouchRect,
        select: TouchRect,
        l: TouchRect? = nil,
        r: TouchRect? = nil,
        screen: TouchRect = .init(x: 0, y: 0, width: 0, height: 0),
        menuAreas: [TouchRect] = [],
        bezel: TouchRect? = nil,
        selectStartTilt: Double = 0,
        artwork: [TouchControl: TouchRect] = [:],
        alignmentGuide: TouchAlignmentGuide? = nil,
        additionalAlignmentGuides: [TouchAlignmentGuide] = [],
        additionalButtons: [TouchButtonTarget] = [],
        logo: TouchRect? = nil,
        labelPlates: [TouchControl: TouchRect] = [:],
        labelPlateTilt: Double = 0,
        hinge: TouchRect? = nil,
        speaker: TouchRect? = nil,
        activityReach: TouchRect? = nil,
        dpadDeadZoneFraction: Double = 0.16,
        dpadDiagonalRatio: Double = 0.67
    ) {
        self.panel = panel
        self.dpad = dpad
        self.dpadHitArea = dpadHitArea ?? dpad
        self.a = a
        self.b = b
        self.start = start
        self.select = select
        self.l = l
        self.r = r
        self.screen = screen
        self.menuAreas = menuAreas
        self.bezel = bezel
        self.selectStartTilt = selectStartTilt
        self.artwork = artwork
        self.alignmentGuide = alignmentGuide
        self.additionalAlignmentGuides = additionalAlignmentGuides
        self.additionalButtons = additionalButtons
        self.logo = logo
        self.labelPlates = labelPlates
        self.labelPlateTilt = labelPlateTilt
        self.hinge = hinge
        self.speaker = speaker
        self.activityReach = activityReach
        self.dpadDeadZoneFraction = min(max(dpadDeadZoneFraction, 0), 0.49)
        self.dpadDiagonalRatio = min(max(dpadDiagonalRatio, 0), 1)
    }

    /// Whether a tap at `point` opens the menu: it's in a menu area and not on a control, which
    /// takes precedence where they overlap.
    public func opensMenu(at point: TouchPoint) -> Bool {
        !isOnControl(point) && menuAreas.contains { $0.contains(point) }
    }

    /// Whether `point` is on the D-pad or a button.
    public func isOnControl(_ point: TouchPoint) -> Bool {
        ([dpadHitArea, a, b, start, select] + [l, r].compactMap { $0 } + additionalButtons.map(\.area))
            .contains { $0.contains(point) }
    }

    /// Where `control` is drawn.
    public func drawnRect(_ control: TouchControl) -> TouchRect? {
        if let art = artwork[control] { return art }
        switch control {
        case .dpad: return dpad
        case .a: return a
        case .b: return b
        case .start: return start
        case .select: return select
        case .l: return l
        case .r: return r
        }
    }
}

extension TouchControlLayout {
    /// The layout for `style` and the view's orientation, in points.
    /// Safe-area insets keep the picture and controls clear of screen cutouts and the home indicator;
    /// physical Playtiles in landscape use the full width to accommodate their bodies.
    /// `displayScale` lets the layouts size the picture to whole device pixels under
    /// `scaling`. `pictureOpensMenu` makes a tap on the game picture open the menu as well as one
    /// on the logo. For a Game Boy Advance, the Game Boy style recreates that console in landscape
    /// and a Game Boy Advance SP in portrait, and both styles gain L and R. `edits` are the player's
    /// changes, which the Playtiles style ignores: its controls sit under the physical ones.
    public static func make(
        _ style: TouchControlStyle,
        console: TouchConsole = .gameBoy,
        width: Double,
        height: Double,
        safeTop: Double = 0,
        safeBottom: Double = 0,
        safeLeft: Double = 0,
        safeRight: Double = 0,
        displayScale: Double = 3,
        scaling: ScreenScaling = .integer,
        pictureOpensMenu: Bool = false,
        edits: LayoutEdits = .init()
    ) -> TouchControlLayout {
        let builtIn = builtIn(
            style, console: console, width: width, height: height,
            safeTop: safeTop, safeBottom: safeBottom, safeLeft: safeLeft, safeRight: safeRight,
            displayScale: displayScale, scaling: scaling, pictureOpensMenu: pictureOpensMenu
        )
        guard style == .gameBoy else { return builtIn }
        // The portrait layouts don't use the side insets.
        let isLandscape = width > height
        return builtIn.edited(
            edits, console: console, width: width, height: height, safeTop: safeTop, safeBottom: safeBottom,
            safeLeft: isLandscape ? safeLeft : 0, safeRight: isLandscape ? safeRight : 0,
            displayScale: displayScale
        )
    }

    private static func builtIn(
        _ style: TouchControlStyle, console: TouchConsole, width: Double, height: Double,
        safeTop: Double, safeBottom: Double, safeLeft: Double, safeRight: Double,
        displayScale: Double, scaling: ScreenScaling, pictureOpensMenu: Bool
    ) -> TouchControlLayout {
        switch (style, console, width > height) {
        case (.playtiles, _, true):
            playtilesLandscape(
                console: console, width: width, height: height,
                safeTop: safeTop, safeBottom: safeBottom,
                displayScale: displayScale, scaling: scaling, pictureOpensMenu: pictureOpensMenu
            )
        case (.playtiles, _, false):
            playtiles(
                console: console, width: width, height: height, safeBottom: safeBottom,
                displayScale: displayScale, scaling: scaling, pictureOpensMenu: pictureOpensMenu
            )
        case (.gameBoy, .gameBoy, true):
            gameBoyLandscape(
                width: width, height: height,
                safeTop: safeTop, safeBottom: safeBottom, safeLeft: safeLeft, safeRight: safeRight,
                displayScale: displayScale, scaling: scaling, pictureOpensMenu: pictureOpensMenu
            )
        case (.gameBoy, .gameBoy, false):
            gameBoy(
                width: width, height: height, safeTop: safeTop, safeBottom: safeBottom,
                displayScale: displayScale, scaling: scaling, pictureOpensMenu: pictureOpensMenu
            )
        case (.gameBoy, .gameBoyAdvance, true):
            gameBoyAdvance(
                width: width, height: height,
                safeTop: safeTop, safeBottom: safeBottom, safeLeft: safeLeft, safeRight: safeRight,
                displayScale: displayScale, scaling: scaling, pictureOpensMenu: pictureOpensMenu
            )
        case (.gameBoy, .gameBoyAdvance, false):
            gameBoyAdvanceSP(
                width: width, height: height, safeTop: safeTop, safeBottom: safeBottom,
                displayScale: displayScale, scaling: scaling, pictureOpensMenu: pictureOpensMenu
            )
        }
    }

    /// The logo's tap area, 44 points tall and grown upward, away from the home indicator, and the
    /// picture when it opens the menu too.
    static func menuAreas(logo: TouchRect, screen: TouchRect, pictureOpensMenu: Bool) -> [TouchRect] {
        let logoArea = TouchRect(x: logo.x - 10, y: logo.y - 16, width: logo.width + 20, height: logo.height + 20)
        return pictureOpensMenu ? [logoArea, screen] : [logoArea]
    }

    /// The logo's box, centered just above the home indicator, or the bottom edge without one.
    static func logo(width: Double, height: Double, safeBottom: Double) -> TouchRect {
        TouchRect(x: width / 2 - 90, y: height - max(safeBottom, 12) - 28, width: 180, height: 24)
    }

    /// The original Game Boy (DMG-01) front panel, in millimeters from its left edge and from the
    /// top of the screen window, measured from a photograph of the hardware and scaled so the
    /// body is its specified 90 mm wide.
    enum GameBoyPanel {
        static let width = 90.0
        static let dpad = (x: 18.2, y: 84.9)
        static let dpadSize = 22.9
        static let a = (x: 79.7, y: 80.4)
        static let b = (x: 64.4, y: 87.4)
        static let buttonSize = 10.8
        static let select = (x: 32.5, y: 107.7)
        static let start = (x: 48.6, y: 107.7)
        static let pillSize = (length: 10.3, width: 3.3)
        /// START and SELECT rise about 18 degrees to the right.
        static let pillTilt = -18.0 * Double.pi / 180
    }

    /// Points per millimeter on an iPhone screen, near enough on every model (153 to 163 points
    /// per inch), so the controls come out at the Game Boy's own size.
    static let pointsPerMillimeter = 6.1

    static func gameBoyLandscape(
        width: Double, height: Double,
        safeTop: Double, safeBottom: Double, safeLeft: Double, safeRight: Double,
        displayScale: Double, scaling: ScreenScaling, pictureOpensMenu: Bool
    ) -> TouchControlLayout {
        let panel = GameBoyPanel.self
        let mm = pointsPerMillimeter
        let dpadSize = panel.dpadSize * mm
        let buttonSize = panel.buttonSize * mm
        let margin = 8.0
        let bezelPadding = 12.0
        let bottom = height - safeBottom
        // A centered picture reserves equal space for both sides, including the larger cutout inset.
        let sideSpace = max(safeLeft, safeRight) + margin + dpadSize + bezelPadding
        let pictureWidth = max(1, width - 2 * (sideSpace + margin))
        let pictureTop = safeTop + 4 + bezelPadding
        let pictureBottom = bottom - 4 - bezelPadding
        let frame = TouchRect(x: (width - pictureWidth) / 2, y: pictureTop,
                              width: pictureWidth, height: max(1, pictureBottom - pictureTop))
        let source = TouchConsole.gameBoy.picture
        let screen = scaling.picture(sourceWidth: source.width, sourceHeight: source.height, in: frame, pixelsPerPoint: displayScale)
        let bezel = TouchRect(x: screen.x - bezelPadding, y: screen.y - bezelPadding,
                              width: screen.width + 2 * bezelPadding, height: screen.height + 2 * bezelPadding)
        let leftEdge = safeLeft + margin
        let leftEnd = bezel.x - margin
        let rightEdge = bezel.x + bezel.width + margin
        let rightEnd = width - safeRight - margin

        func centered(_ center: TouchPoint, width: Double, height: Double) -> TouchRect {
            TouchRect(x: center.x - width / 2, y: center.y - height / 2, width: width, height: height)
        }
        func square(_ center: TouchPoint, _ size: Double) -> TouchRect {
            centered(center, width: size, height: size)
        }
        func clipped(_ rect: TouchRect, left: Double, right: Double) -> TouchRect {
            let x = max(rect.x, left), y = max(rect.y, safeTop)
            return TouchRect(x: x, y: y, width: min(rect.x + rect.width, right) - x,
                             height: min(rect.y + rect.height, bottom) - y)
        }

        let advance = GameBoyAdvancePanel.self
        let smallButton = advance.buttonSize * mm
        // The hardware's offsets from its smaller D-pad, kept from the edge of this one.
        let startBelow = dpadSize / 2 + (advance.start.y - advance.dpadSize / 2) * mm
        let selectBelow = startBelow + advance.selectBelowStart * mm
        let dpadY = min((safeTop + bottom) / 2 - 24, bottom - selectBelow - 22)
        let dpad = TouchPoint(x: (leftEdge + leftEnd) / 2, y: dpadY)
        let aToBX = min((panel.a.x - panel.b.x) * mm, rightEnd - rightEdge - buttonSize)
        let aToBY = aToBX * (panel.b.y - panel.a.y) / (panel.a.x - panel.b.x)
        let a = TouchPoint(x: rightEnd - buttonSize / 2, y: dpadY + (panel.a.y - panel.dpad.y) * mm)
        let b = TouchPoint(x: a.x - aToBX, y: a.y + aToBY)
        let buttonReach = min(buttonSize + 14, aToBX - 4)
        let menuWidth = min(180, rightEnd - rightEdge - 32)
        // The side insets leave room for a Dynamic Island or notch, which sits at mid-height on
        // either side and never comes down to the logo's row, so there only the rounded corner
        // limits a capsule grown from the logo. It cuts 9 to 12 points into that row, and the
        // capsule keeps the same 12-point gap from it as from everything else.
        let logoRowEnd = width - min(safeRight, 12)
        // Centered between the bezel and the corner, so the capsule has the same room on both sides.
        let menuCenterX = (bezel.x + bezel.width + logoRowEnd) / 2
        let logo = TouchRect(x: menuCenterX - (menuWidth - 20) / 2, y: bezel.y + bezel.height - 28,
                             width: menuWidth - 20, height: 24)
        // Right of the D-pad's center, toward the picture, but never into the bezel.
        let smallX = min(dpad.x + advance.start.x * mm, leftEnd - smallButton / 2 - 6)
        let start = TouchPoint(x: smallX, y: dpadY + startBelow)
        let select = TouchPoint(x: smallX, y: dpadY + selectBelow)
        func plate(_ button: TouchPoint) -> TouchRect {
            centered(TouchPoint(x: button.x + advance.plate.x * mm, y: button.y + advance.plate.y * mm),
                     width: advance.plate.length * mm, height: advance.plate.width * mm)
        }
        // A touch on the plate counts too, so each button reaches across its name.
        func reach(_ button: TouchPoint) -> TouchRect {
            let left = plate(button).x
            let right = button.x + smallButton / 2 + 10
            return TouchRect(x: left, y: button.y - 22, width: right - left, height: 44)
        }
        let dpadRect = square(dpad, dpadSize)
        let artwork: [TouchControl: TouchRect] = [
            .dpad: dpadRect, .a: square(a, buttonSize), .b: square(b, buttonSize),
            .start: square(start, smallButton), .select: square(select, smallButton),
        ]

        return TouchControlLayout(
            dpad: dpadRect,
            dpadHitArea: clipped(square(dpad, dpadSize + 24), left: leftEdge, right: leftEnd),
            a: clipped(square(a, buttonReach), left: rightEdge - margin, right: width - safeRight),
            b: clipped(square(b, buttonReach), left: rightEdge - margin, right: width - safeRight),
            start: clipped(reach(start), left: leftEdge, right: leftEnd),
            select: clipped(reach(select), left: leftEdge, right: leftEnd),
            screen: screen,
            menuAreas: menuAreas(logo: logo, screen: screen, pictureOpensMenu: pictureOpensMenu),
            bezel: bezel,
            artwork: artwork,
            logo: logo,
            labelPlates: [.start: plate(start), .select: plate(select)],
            labelPlateTilt: advance.plateTilt,
            activityReach: TouchRect(x: min(safeLeft, 12), y: safeTop,
                                     width: logoRowEnd - min(safeLeft, 12), height: bottom - safeTop)
        )
    }

    /// The least space between a portrait layout's picture or controls and the screen's sides.
    static let edgeMargin = 8.0

    /// A portrait layout's picture and the bezel around it. The picture fits inside the edge
    /// margins, which limit only its width: the height given is more than it can use. The bezel
    /// takes up to 12 points of what's left on each side.
    static func portraitPicture(
        _ console: TouchConsole, width: Double, safeTop: Double, displayScale: Double, scaling: ScreenScaling
    ) -> (screen: TouchRect, bezel: TouchRect) {
        let available = TouchRect(x: edgeMargin, y: 0, width: max(width - 2 * edgeMargin, 1), height: width)
        let source = console.picture
        let fitted = scaling.picture(sourceWidth: source.width, sourceHeight: source.height, in: available, pixelsPerPoint: displayScale)
        let padding = min(12, (width - fitted.width) / 2)
        let screen = TouchRect(x: (width - fitted.width) / 2, y: max(safeTop, 20) + edgeMargin + padding,
                               width: fitted.width, height: fitted.height)
        return (screen, screen.grown(by: padding))
    }

    /// The Game Boy layout. The D-pad, buttons and START and SELECT are drawn at the hardware's
    /// size, with its spacing and angles. Across the width they keep the Game Boy's proportions,
    /// pulled in as needed so nothing leaves the screen, and START and SELECT center under the
    /// logo. The game picture sits at the top, as wide as the edge margins allow, or at a whole
    /// number of device pixels per Game Boy pixel under integer scaling. The controls are centered
    /// between its bezel and the logo, and touch areas reach past them without overlapping.
    static func gameBoy(
        width: Double,
        height: Double,
        safeTop: Double,
        safeBottom: Double,
        displayScale: Double,
        scaling: ScreenScaling,
        pictureOpensMenu: Bool
    ) -> TouchControlLayout {
        let mm = pointsPerMillimeter
        let panel = GameBoyPanel.self

        let (screen, bezel) = portraitPicture(
            .gameBoy, width: width, safeTop: safeTop, displayScale: displayScale, scaling: scaling
        )
        let logo = logo(width: width, height: height, safeBottom: safeBottom)

        let dpadSize = panel.dpadSize * mm
        let buttonSize = panel.buttonSize * mm
        let pill = (length: panel.pillSize.length * mm, width: panel.pillSize.width * mm)

        // Across: the Game Boy's proportions of the width, kept clear of the edges.
        let dpadX = max(width * panel.dpad.x / panel.width, edgeMargin + dpadSize / 2)
        let aX = min(width * panel.a.x / panel.width, width - edgeMargin - buttonSize / 2)
        // A to B at the hardware's spacing and angle, closed up only if B would crowd the D-pad.
        var aToB = (x: (panel.a.x - panel.b.x) * mm, y: (panel.b.y - panel.a.y) * mm)
        let bLimit = dpadX + dpadSize / 2 + 12 + buttonSize / 2
        if aX - aToB.x < bLimit {
            let shrink = max((aX - bLimit) / aToB.x, (buttonSize + 6) / (aToB.x * aToB.x + aToB.y * aToB.y).squareRoot())
            aToB = (aToB.x * shrink, aToB.y * shrink)
        }
        // The hardware puts START and SELECT a little left of center; here they center under the logo.
        let pillsX = width / 2
        let pillSpacing = (panel.start.x - panel.select.x) * mm

        // Down, relative to the D-pad's center: A and B a little higher and lower, START and
        // SELECT well below. The block runs from the D-pad's top to the lettering under the pills.
        let aY = (panel.a.y - panel.dpad.y) * mm
        let lettering = 26.0
        let controlsTop = bezel.y + bezel.height
        let space = logo.y - controlsTop
        var pillsY = (panel.select.y - panel.dpad.y) * mm
        let blockHeight = dpadSize / 2 + pillsY + lettering
        if space < blockHeight { pillsY = max(100, pillsY - (blockHeight - space)) }
        let dpadY = controlsTop + max(0, (space - (dpadSize / 2 + pillsY + lettering)) / 2) + dpadSize / 2

        let dpad = TouchPoint(x: dpadX, y: dpadY)
        let a = TouchPoint(x: aX, y: dpadY + aY)
        let b = TouchPoint(x: aX - aToB.x, y: a.y + aToB.y)
        let select = TouchPoint(x: pillsX - pillSpacing / 2, y: dpadY + pillsY)
        let start = TouchPoint(x: pillsX + pillSpacing / 2, y: dpadY + pillsY)

        // Touch areas stop at the screen's edges.
        func onScreen(_ r: TouchRect) -> TouchRect {
            let minX = max(r.x, 0), maxX = min(r.x + r.width, width)
            return TouchRect(x: minX, y: r.y, width: maxX - minX, height: r.height)
        }
        func centered(_ center: TouchPoint, _ width: Double, _ height: Double) -> TouchRect {
            TouchRect(x: center.x - width / 2, y: center.y - height / 2, width: width, height: height)
        }
        func square(_ center: TouchPoint, _ size: Double) -> TouchRect { centered(center, size, size) }
        // Buttons take touches 10 points past their edge, the D-pad 12, and START and SELECT a
        // 44-point-tall band, each narrower where it would meet its neighbor.
        let buttonReach = min(buttonSize + 20, (aToB.x * aToB.x + aToB.y * aToB.y).squareRoot() - 2)
        let pillReach = (length: min(pill.length + 24, pillSpacing - 4), width: 44.0)
        let dpadRect = square(dpad, dpadSize)
        let artwork: [TouchControl: TouchRect] = [
            .dpad: dpadRect,
            .a: square(a, buttonSize),
            .b: square(b, buttonSize),
            // Unrotated; drawn turned by `selectStartTilt` about the center.
            .select: centered(select, pill.length, pill.width),
            .start: centered(start, pill.length, pill.width),
        ]

        return TouchControlLayout(
            dpad: dpadRect,
            dpadHitArea: onScreen(square(dpad, dpadSize + 24)),
            a: onScreen(square(a, buttonReach)),
            b: onScreen(square(b, buttonReach)),
            start: onScreen(centered(start, pillReach.length, pillReach.width)),
            select: onScreen(centered(select, pillReach.length, pillReach.width)),
            screen: screen,
            menuAreas: menuAreas(logo: logo, screen: screen, pictureOpensMenu: pictureOpensMenu),
            bezel: bezel,
            selectStartTilt: panel.pillTilt,
            artwork: artwork,
            logo: logo
        )
    }

    /// The Playtiles GBC Delta skin (`info.json`, iPhone edge-to-edge portrait) in its 1080x2340
    /// mapping space, scaled to fit the view and centered across it. Touch areas are the skin's
    /// frames joined with its artwork; drawing follows the artwork, measured from the skin's PDF.
    /// The picture is sized by `scaling` inside the skin's screen frame, and the bezel fills the
    /// rest of that frame. For a Game Boy Advance the frame is as tall as its wider picture needs,
    /// and L and R sit on the alignment guide, just above the physical controller.
    static func playtiles(
        console: TouchConsole,
        width: Double,
        height: Double,
        safeBottom: Double,
        displayScale: Double,
        scaling: ScreenScaling,
        pictureOpensMenu: Bool
    ) -> TouchControlLayout {
        let scale = min(width / 1080, height / 2340)
        let originX = (width - 1080 * scale) / 2
        func frame(_ x: Double, _ y: Double, _ w: Double, _ h: Double) -> TouchRect {
            TouchRect(x: originX + x * scale, y: y * scale, width: w * scale, height: h * scale)
        }
        func union(_ lhs: TouchRect, _ rhs: TouchRect) -> TouchRect {
            let minX = min(lhs.x, rhs.x), minY = min(lhs.y, rhs.y)
            let maxX = max(lhs.x + lhs.width, rhs.x + rhs.width), maxY = max(lhs.y + lhs.height, rhs.y + rhs.height)
            return TouchRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
        }

        // A is the larger button in the artwork: 190 across to B's 157.
        let aArt = frame(796, 1461, 190, 191)
        let bArt = frame(688, 1297, 157, 158)
        let dpadArt = frame(83, 1297, 347, 354)
        // The skin draws START at the left pill and SELECT at the right; they are swapped into
        // Game Boy order, frames and artwork together.
        let selectArt = frame(691, 1924, 134, 53)
        let startArt = frame(847, 1924, 135, 53)
        let source = console.picture
        let screenFrame = frame(11, 167, 1058, console == .gameBoyAdvance ? 705.33 : 951.8717683557)
        let screen = scaling.picture(sourceWidth: source.width, sourceHeight: source.height, in: screenFrame, pixelsPerPoint: displayScale)
        let logo = logo(width: width, height: height, safeBottom: safeBottom)
        var artwork: [TouchControl: TouchRect] = [
            .dpad: dpadArt, .a: aArt, .b: bArt, .start: startArt, .select: selectArt,
        ]
        var l: TouchRect?, r: TouchRect?
        if console == .gameBoyAdvance {
            artwork[.l] = frame(67, 1138, 227, 65)
            artwork[.r] = frame(786, 1138, 227, 65)
            // Nothing else is above the guide, so touches there count, out to the screen's edges.
            l = frame(0, 1069, 374, 143)
            r = frame(706, 1069, 374, 143)
        }

        return TouchControlLayout(
            panel: .playtiles,
            dpad: frame(70, 1283, 376, 376),
            // The skin extends the D-pad's touch area by 60 above, 60 below, 26 left and 60 right.
            dpadHitArea: frame(70 - 26, 1283 - 60, 376 + 26 + 60, 376 + 60 + 60),
            a: union(frame(800, 1469, 184, 184), aArt),
            b: union(frame(662, 1269, 184, 184), bArt),
            start: union(frame(863, 1900, 108, 108), startArt),
            select: union(frame(702, 1901, 108, 108), selectArt),
            l: l,
            r: r,
            screen: screen,
            // The skin's Menu button and tap-the-game Fast Forward are left out: the logo opens
            // the menu, as on the Game Boy layout.
            menuAreas: menuAreas(logo: logo, screen: screen, pictureOpensMenu: pictureOpensMenu),
            bezel: screenFrame,
            artwork: artwork,
            // The Playtiles controller lines up against the skin's teal bar and the U-shaped tab
            // hanging from its center, measured from the skin's PDF.
            alignmentGuide: TouchAlignmentGuide(
                bar: frame(0, 1129, 1080, 83),
                tab: frame(494, 1129, 92, 182)
            ),
            logo: logo
        )
    }
}
