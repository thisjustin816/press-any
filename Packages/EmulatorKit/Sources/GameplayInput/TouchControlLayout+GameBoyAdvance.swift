import Foundation

extension TouchControlLayout {
    /// The Game Boy Advance (AGB-001) front panel, in millimeters, measured from a front photograph
    /// flattened against its 61.2 by 40.8 mm screen.
    enum GameBoyAdvancePanel {
        static let dpadSize = 19.4
        static let faceButtonSize = 9.1
        /// A's height above the D-pad's center, and from A left and down to B.
        static let aAboveDPad = 1.2
        static let aToB = (x: 13.1, y: 4.4)
        /// START and SELECT are small round buttons, START above SELECT, right of the D-pad's center
        /// and below it, each with its name on a slanted plate to its left. From the D-pad's center
        /// to START's, and from START down to SELECT.
        static let start = (x: 9.8, y: 20.1)
        static let selectBelowStart = 8.2
        /// The buttons are 4.5 mm; drawn a little larger so they read on a phone.
        static let buttonSize = 5.5
        /// Each plate's center from its button's, and its size.
        static let plate = (x: -7.4, y: -2.1, length: 11.0, width: 3.6)
        /// The plates fall about 15 degrees to the right.
        static let plateTilt = 15.0 * Double.pi / 180
    }

    /// The lower half of a Game Boy Advance SP (AGS-001), in millimeters, measured from a
    /// photograph flattened against its 82 mm width and round buttons.
    enum GameBoyAdvanceSPPanel {
        static let width = 82.0
        static let dpadX = 20.0
        static let dpadSize = 19.3
        static let aX = 67.8
        static let faceButtonSize = 8.2
        static let aAboveDPad = 2.3
        static let aToB = (x: 12.9, y: 4.0)
        /// The pill-shaped hollow A and B sit in.
        static let grooveWidth = 14.5
        /// START and SELECT are round, side by side at the bottom, each in a round hollow with its
        /// name above.
        static let smallButtonSize = 5.2
        static let smallHollowSize = 10.8
        static let selectToStart = 14.6
        static let selectBelowDPad = 37.1
    }

    /// The least space a landscape layout keeps between its parts and at the screen's sides.
    private static let gap = 8.0

    /// A Game Boy Advance held in both hands: L and R at the top corners, the picture centered in
    /// its bezel, the D-pad on the left with START and SELECT under it, and A and B on the right
    /// above the logo.
    static func gameBoyAdvance(
        width: Double, height: Double,
        safeTop: Double, safeBottom: Double, safeLeft: Double, safeRight: Double,
        displayScale: Double, scaling: ScreenScaling, pictureOpensMenu: Bool
    ) -> TouchControlLayout {
        let panel = GameBoyAdvancePanel.self
        let mm = pointsPerMillimeter
        let dpadSize = panel.dpadSize * mm
        let faceSize = panel.faceButtonSize * mm
        let smallSize = panel.buttonSize * mm
        // The bezel is deeper below the picture, as on the hardware.
        let bezelPadding = 12.0, bezelChin = 24.0
        let bottom = height - safeBottom
        // Wide enough for the D-pad, and for A and B a little closer together than the hardware's.
        let controlsWidth = 125.0
        let side = max(safeLeft, safeRight) + gap + controlsWidth + gap + bezelPadding
        let frame = TouchRect(x: side, y: safeTop + 4 + bezelPadding, width: max(1, width - 2 * side),
                              height: max(1, bottom - 4 - bezelChin - safeTop - 4 - bezelPadding))
        let source = TouchConsole.gameBoyAdvance.picture
        let screen = scaling.picture(sourceWidth: source.width, sourceHeight: source.height, in: frame, pixelsPerPoint: displayScale)
        let bezel = TouchRect(x: screen.x - bezelPadding, y: screen.y - bezelPadding,
                              width: screen.width + 2 * bezelPadding, height: screen.height + bezelPadding + bezelChin)
        let leftEdge = safeLeft + gap, leftEnd = bezel.x - gap
        let rightEdge = bezel.x + bezel.width + gap, rightEnd = width - safeRight - gap

        // L and R come down from the top edge, as the hardware's show past the front of its case.
        let shoulderSize = (width: controlsWidth - 5, height: 40.0)
        let shoulderY = safeTop
        let l = TouchRect(x: leftEdge, y: shoulderY, width: shoulderSize.width, height: shoulderSize.height)
        let r = TouchRect(x: rightEnd - shoulderSize.width, y: shoulderY, width: shoulderSize.width, height: shoulderSize.height)
        let shoulderBottom = shoulderY + shoulderSize.height + 6

        let startBelow = panel.start.y * mm
        let selectBelow = startBelow + panel.selectBelowStart * mm
        let dpadReach = dpadSize / 2 + 10
        let dpadY = max(shoulderBottom + dpadReach, min((safeTop + bottom) / 2 - 24, bottom - selectBelow - 22))
        let dpad = TouchPoint(x: (leftEdge + leftEnd) / 2, y: dpadY)
        // Toward the picture, but short of the bezel.
        let small = min(dpad.x + panel.start.x * mm, leftEnd - smallSize / 2 - 2)
        let start = TouchPoint(x: small, y: dpadY + startBelow), select = TouchPoint(x: small, y: dpadY + selectBelow)

        let spread = min(1, (rightEnd - rightEdge - faceSize) / (panel.aToB.x * mm))
        let aToB = (x: panel.aToB.x * mm * spread, y: panel.aToB.y * mm * spread)
        let a = TouchPoint(x: (rightEdge + rightEnd + aToB.x) / 2, y: dpadY - panel.aAboveDPad * mm)
        let b = TouchPoint(x: a.x - aToB.x, y: a.y + aToB.y)
        let faceReach = min(faceSize + 16, aToB.x - 2)

        // The side insets leave room for a cutout at mid-height. The logo's row is below it, so
        // there only the screen's rounded corner limits a capsule grown from the logo.
        let logoRowEnd = width - min(safeRight, 12)
        let logoWidth = min(160, rightEnd - rightEdge - 32)
        let logo = TouchRect(x: (bezel.x + bezel.width + logoRowEnd - logoWidth) / 2, y: bottom - 48,
                             width: logoWidth, height: 24)

        func plate(_ button: TouchPoint) -> TouchRect {
            centered(TouchPoint(x: button.x + panel.plate.x * mm, y: button.y + panel.plate.y * mm),
                     panel.plate.length * mm, panel.plate.width * mm)
        }
        // A touch on the plate counts too, so each button reaches across its name.
        func smallReach(_ button: TouchPoint) -> TouchRect {
            let left = max(plate(button).x, safeLeft), right = min(button.x + smallSize / 2 + 10, leftEnd)
            return TouchRect(x: left, y: button.y - 26, width: right - left, height: 48)
        }
        func shoulderReach(_ button: TouchRect) -> TouchRect {
            let left = max(button.x - gap, 0), right = min(button.x + button.width + gap, width)
            return TouchRect(x: left, y: safeTop, width: right - left, height: shoulderBottom - safeTop)
        }

        return TouchControlLayout(
            panel: .gameBoyAdvance,
            dpad: centered(dpad, dpadSize, dpadSize),
            dpadHitArea: centered(dpad, min(2 * dpadReach, leftEnd - leftEdge + gap), 2 * dpadReach),
            a: centered(a, faceReach, faceSize + 20),
            b: centered(b, faceReach, faceSize + 20),
            start: smallReach(start),
            select: smallReach(select),
            l: shoulderReach(l),
            r: shoulderReach(r),
            screen: screen,
            menuAreas: menuAreas(logo: logo, screen: screen, pictureOpensMenu: pictureOpensMenu),
            bezel: bezel,
            artwork: [
                .dpad: centered(dpad, dpadSize, dpadSize),
                .a: centered(a, faceSize, faceSize), .b: centered(b, faceSize, faceSize),
                .start: centered(start, smallSize, smallSize), .select: centered(select, smallSize, smallSize),
                .l: l, .r: r,
            ],
            logo: logo,
            labelPlates: [.start: plate(start), .select: plate(select)],
            labelPlateTilt: panel.plateTilt,
            activityReach: TouchRect(x: min(safeLeft, 12), y: safeTop,
                                     width: logoRowEnd - min(safeLeft, 12), height: bottom - safeTop)
        )
    }

    /// An open Game Boy Advance SP: the picture on top, the hinge below it with L and R at its ends,
    /// the D-pad left, A and B right, and SELECT and START side by side at the bottom. The controls
    /// are the hardware's size, at its proportions of the width.
    static func gameBoyAdvanceSP(
        width: Double, height: Double,
        safeTop: Double, safeBottom: Double,
        displayScale: Double, scaling: ScreenScaling, pictureOpensMenu: Bool
    ) -> TouchControlLayout {
        let panel = GameBoyAdvanceSPPanel.self
        let mm = pointsPerMillimeter
        let dpadSize = panel.dpadSize * mm
        let faceSize = panel.faceButtonSize * mm
        let smallSize = panel.smallButtonSize * mm
        let hollow = panel.smallHollowSize * mm
        let (screen, bezel) = portraitPicture(
            .gameBoyAdvance, width: width, safeTop: safeTop, displayScale: displayScale, scaling: scaling
        )
        let logo = logo(width: width, height: height, safeBottom: safeBottom)
        let menuAreas = menuAreas(logo: logo, screen: screen, pictureOpensMenu: pictureOpensMenu)

        // L and R come in from the screen's sides, as the hardware's stand out from its back corners.
        let shoulderSize = (width: 84.0, height: 36.0)
        let shoulderY = bezel.y + bezel.height + gap
        let l = TouchRect(x: 0, y: shoulderY, width: shoulderSize.width, height: shoulderSize.height)
        let r = TouchRect(x: width - shoulderSize.width, y: shoulderY, width: shoulderSize.width, height: shoulderSize.height)
        let hinge = TouchRect(x: shoulderSize.width + gap, y: shoulderY + 5,
                              width: width - 2 * (shoulderSize.width + gap), height: shoulderSize.height - 10)

        // The block runs from the D-pad's round hollow to the bottom of START's, and closes up on a
        // short screen by moving SELECT and START toward the D-pad.
        let dpadHollow = dpadSize * 0.65
        let controlsTop = shoulderY + shoulderSize.height + gap
        let space = menuAreas[0].y - controlsTop
        let overflow = max(0, dpadHollow + panel.selectBelowDPad * mm + hollow / 2 - space)
        let smallBelow = max(130, panel.selectBelowDPad * mm - overflow)
        let dpadY = controlsTop + dpadHollow + max(0, (space - dpadHollow - smallBelow - hollow / 2) / 2)

        let dpad = TouchPoint(x: max(width * panel.dpadX / panel.width, edgeMargin + dpadHollow), y: dpadY)
        let a = TouchPoint(x: min(width * panel.aX / panel.width, width - edgeMargin - panel.grooveWidth * mm / 2),
                           y: dpadY - panel.aAboveDPad * mm)
        let b = TouchPoint(x: a.x - panel.aToB.x * mm, y: a.y + panel.aToB.y * mm)
        let select = TouchPoint(x: width / 2 - panel.selectToStart * mm / 2, y: dpadY + smallBelow)
        let start = TouchPoint(x: width / 2 + panel.selectToStart * mm / 2, y: dpadY + smallBelow)
        let faceReach = faceSize + 20

        func shoulderReach(_ button: TouchRect) -> TouchRect {
            TouchRect(x: button.x == 0 ? 0 : button.x - gap, y: button.y - gap + 1,
                      width: button.width + gap, height: button.height + 2 * gap - 2)
        }

        return TouchControlLayout(
            panel: .gameBoyAdvanceSP,
            dpad: centered(dpad, dpadSize, dpadSize),
            dpadHitArea: centered(dpad, 2 * dpadHollow, 2 * dpadHollow),
            a: centered(a, faceReach, faceReach),
            b: centered(b, faceReach, faceReach),
            start: centered(start, hollow + 10, hollow),
            select: centered(select, hollow + 10, hollow),
            l: shoulderReach(l),
            r: shoulderReach(r),
            screen: screen,
            menuAreas: menuAreas,
            bezel: bezel,
            artwork: [
                .dpad: centered(dpad, dpadSize, dpadSize),
                .a: centered(a, faceSize, faceSize), .b: centered(b, faceSize, faceSize),
                .start: centered(start, smallSize, smallSize), .select: centered(select, smallSize, smallSize),
                .l: l, .r: r,
            ],
            logo: logo,
            hinge: hinge,
            // A short screen has no room for it between the D-pad and SELECT.
            speaker: smallBelow > 200 ? centered(TouchPoint(x: width / 2, y: dpadY + smallBelow * 0.49), 54, 54) : nil
        )
    }

    private static func centered(_ center: TouchPoint, _ width: Double, _ height: Double) -> TouchRect {
        TouchRect(x: center.x - width / 2, y: center.y - height / 2, width: width, height: height)
    }
}
