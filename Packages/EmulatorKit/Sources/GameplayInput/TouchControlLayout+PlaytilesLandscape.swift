import Foundation

extension TouchControlLayout {
    /// Two copies of the measured Playtiles control band, turned clockwise so each D-pad is above
    /// its face buttons. The software-only portrait START and SELECT pills are outside this band.
    /// For a Game Boy Advance, L and R sit at the top of the screen beside each tile's guide, clear
    /// of both tiles, where index fingers reach over the top.
    static func playtilesLandscape(
        console: TouchConsole,
        width: Double, height: Double,
        safeTop: Double, safeBottom: Double,
        displayScale: Double, scaling: ScreenScaling, pictureOpensMenu: Bool
    ) -> TouchControlLayout {
        let portrait = playtiles(console: .gameBoy, width: height, height: width, safeBottom: 0,
                                 displayScale: displayScale, scaling: scaling, pictureOpensMenu: false)
        let scale = min(height / 1080, width / 2340)
        // Include the extended D-pad hit area, down to the skin's y=1719 line.
        let bandBottom = 1719 * scale
        let bandWidth = (1719 - 1129) * scale
        // A tile is 40 mm tall in portrait; that becomes its horizontal depth when turned.
        let physicalTileWidth = 40 * pointsPerMillimeter
        // The controller seats below the portrait guide's band; the nub enters its notch.
        let tileAndGuideWidth = physicalTileWidth + portrait.alignmentGuide!.bar.height
        let pictureLeft = max(tileAndGuideWidth, bandWidth) + 8
        let pictureRight = width - max(tileAndGuideWidth, bandWidth) - 8
        let pictureWidth = max(1, pictureRight - pictureLeft)
        let bottom = height - safeBottom
        let logoWidth = min(180, max(1, pictureWidth - 20))
        let proposedLogo = TouchRect(x: pictureLeft + (pictureWidth - logoWidth) / 2, y: bottom - 28,
                                     width: logoWidth, height: 24)
        let menuTop = menuAreas(logo: proposedLogo, screen: portrait.screen, pictureOpensMenu: false)[0].y
        let frame = TouchRect(x: pictureLeft, y: safeTop + 8, width: pictureWidth,
                              height: max(1, menuTop - 8 - safeTop - 8))
        let source = console.picture
        let screen = scaling.picture(sourceWidth: source.width, sourceHeight: source.height, in: frame, pixelsPerPoint: displayScale)
        let fittedLogoWidth = min(logoWidth, max(1, screen.width - 20))
        let logo = TouchRect(x: screen.center.x - fittedLogoWidth / 2, y: proposedLogo.y,
                             width: fittedLogoWidth, height: proposedLogo.height)
        let left = screen.x - 8 - bandWidth
        // Clockwise rotation puts the tile's alignment edge on its right. Its 40 mm body extends left.
        let right = screen.x + screen.width + 8 + tileAndGuideWidth - bandWidth

        func rotated(_ rect: TouchRect, at x: Double) -> TouchRect {
            TouchRect(x: x + bandBottom - rect.y - rect.height, y: rect.x,
                      width: rect.height, height: rect.width)
        }
        func art(_ control: TouchControl, at x: Double) -> TouchRect {
            rotated(portrait.drawnRect(control)!, at: x)
        }
        let dpadHit = rotated(portrait.dpadHitArea, at: left)
        let dpadHitLeft = max(0, dpadHit.x)
        func guide(at x: Double) -> TouchAlignmentGuide {
            let source = portrait.alignmentGuide!
            let center = rotated(source.bar, at: x).center
            let barWidth = source.tab.width * 6
            let bar = TouchRect(x: center.x - barWidth / 2, y: center.y - source.bar.height / 2,
                                width: barWidth, height: source.bar.height)
            let tab = TouchRect(x: center.x + source.tab.x - source.bar.center.x,
                                y: bar.y + source.tab.y - source.bar.y,
                                width: source.tab.width, height: source.tab.height)
            return TouchAlignmentGuide(bar: bar, tab: tab, rotation: .pi / 2,
                                       barCornerRadius: bar.height / 2)
        }

        let rightPad = art(.dpad, at: right)
        let diameter = rightPad.height * 121 / 347
        func circle(x: Double, y: Double) -> TouchRect {
            TouchRect(x: x - diameter / 2, y: y - diameter / 2, width: diameter, height: diameter)
        }
        let up = circle(x: rightPad.center.x, y: rightPad.y + diameter / 2)
        let down = circle(x: rightPad.center.x, y: rightPad.y + rightPad.height - diameter / 2)
        let leftButton = circle(x: rightPad.x + diameter / 2, y: rightPad.center.y)
        let rightButton = circle(x: rightPad.x + rightPad.width - diameter / 2, y: rightPad.center.y)
        func reach(_ rect: TouchRect) -> TouchRect {
            TouchRect(x: rect.x - 10 * scale, y: rect.y - 10 * scale,
                      width: rect.width + 20 * scale, height: rect.height + 20 * scale)
        }

        var artwork: [TouchControl: TouchRect] = [
            .dpad: art(.dpad, at: left), .a: rightButton, .b: down,
            .start: art(.a, at: left), .select: art(.b, at: left),
        ]
        var l: TouchRect?, r: TouchRect?
        if console == .gameBoyAdvance {
            // In line with each guide, in the space between its end and the top of the screen. The
            // top gap keeps R out of the screen's rounded corner.
            func shoulder(at x: Double) -> TouchRect {
                let bar = guide(at: x).bar
                let top = safeTop + 28, bottom = bar.center.y - bar.width / 2 - 6
                return TouchRect(x: bar.center.x - bar.height / 2, y: top, width: bar.height, height: bottom - top)
            }
            func shoulderReach(_ button: TouchRect) -> TouchRect {
                let right = min(button.x + button.width + 8, width)
                return TouchRect(x: button.x, y: safeTop, width: right - button.x, height: button.y + button.height + 4 - safeTop)
            }
            let leftShoulder = shoulder(at: left), rightShoulder = shoulder(at: right)
            artwork[.l] = leftShoulder
            artwork[.r] = rightShoulder
            l = shoulderReach(leftShoulder)
            r = shoulderReach(rightShoulder)
        }

        return TouchControlLayout(
            panel: .playtiles,
            dpad: rotated(portrait.dpad, at: left),
            dpadHitArea: TouchRect(x: dpadHitLeft, y: dpadHit.y,
                                   width: dpadHit.x + dpadHit.width - dpadHitLeft, height: dpadHit.height),
            a: reach(rightButton), b: reach(down),
            start: rotated(portrait.a, at: left), select: rotated(portrait.b, at: left),
            l: l, r: r,
            screen: screen,
            menuAreas: menuAreas(logo: logo, screen: screen, pictureOpensMenu: pictureOpensMenu),
            artwork: artwork,
            alignmentGuide: guide(at: left),
            additionalAlignmentGuides: [guide(at: right)],
            additionalButtons: [
                TouchButtonTarget(control: .a, area: reach(up), artwork: up),
                TouchButtonTarget(control: .b, area: reach(leftButton), artwork: leftButton),
                TouchButtonTarget(control: .start, area: rotated(portrait.a, at: right), artwork: art(.a, at: right)),
                TouchButtonTarget(control: .select, area: rotated(portrait.b, at: right), artwork: art(.b, at: right)),
            ],
            logo: logo
        )
    }
}
