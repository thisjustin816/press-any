extension TouchPoint {
    public static let zero = TouchPoint(x: 0, y: 0)
}

extension TouchControlLayout {
    /// Everything the player can move, controls first.
    public var editableItems: [LayoutItem] {
        guard screenMultiples != nil else { return [] }
        return TouchControl.allCases.filter { drawnRect($0) != nil }.map(LayoutItem.control) + [.screen]
    }

    /// What `item` takes up, a control's name plate included.
    public func extent(of item: LayoutItem) -> TouchRect? {
        switch item {
        case .screen: screen
        case .control(let control):
            drawnRect(control).map { drawn in labelPlates[control].map(drawn.union) ?? drawn }
        }
    }

    /// The control under a finger at `point`, the nearest where several are close, or the picture.
    public func item(at point: TouchPoint) -> LayoutItem? {
        let fingerReach = 12.0
        func distance(_ item: LayoutItem) -> Double {
            guard let center = extent(of: item)?.center else { return .infinity }
            let x = center.x - point.x, y = center.y - point.y
            return x * x + y * y
        }
        let controls = editableItems.filter { item in
            item != .screen && extent(of: item)?.grown(by: fingerReach).contains(point) == true
        }
        if let nearest = controls.min(by: { distance($0) < distance($1) }) { return nearest }
        return editableItems.contains(.screen) && screen.contains(point) ? .screen : nil
    }

    /// The next picture size up or down, or nil at the end of the range.
    public func screenMultiple(larger: Bool, console: TouchConsole, displayScale: Double) -> Int? {
        guard let screenMultiples else { return nil }
        let current = screen.width * max(displayScale, 1) / console.picture.width
        let next = larger ? Int((current + 0.001).rounded(.down)) + 1 : Int((current - 0.001).rounded(.up)) - 1
        return screenMultiples.contains(next) ? next : nil
    }

    /// This built-in layout with the player's changes. Everything stays on the screen, inside the safe
    /// area or as far out as the built-in layout puts it, and clear of the logo, so the game menu is
    /// always reachable.
    func edited(
        _ edits: LayoutEdits, console: TouchConsole, width: Double, height: Double,
        safeTop: Double, safeBottom: Double, safeLeft: Double, safeRight: Double, displayScale: Double
    ) -> TouchControlLayout {
        var layout = self
        guard let menu = menuAreas.first, screen.width > 0 else { return layout }
        let safe = TouchRect(x: safeLeft, y: safeTop, width: max(0, width - safeLeft - safeRight),
                             height: max(0, height - safeTop - safeBottom))
        let pixels = max(displayScale, 1)
        let sizes = Self.screenMultiples(for: screen, console: console, in: safe.union(screen), avoiding: menu, pixels: pixels)
        layout.screenMultiples = sizes
        guard !edits.isEmpty else { return layout }

        layout.placeScreen(edits, sizes: sizes, console: console, bounds: safe.union(screen), menu: menu, pixels: pixels)
        for control in TouchControl.allCases {
            layout.move(control, by: edits[.control(control)], safe: safe, menu: menu)
        }
        layout.separateTouchAreas(
            in: TouchRect(x: 0, y: 0, width: width, height: height), menu: menu
        )
        layout.removeDecorationInTheWay()
        return layout
    }

    /// Whole sizes from one point per game pixel up to the largest that fits.
    private static func screenMultiples(
        for screen: TouchRect, console: TouchConsole, in bounds: TouchRect, avoiding menu: TouchRect, pixels: Double
    ) -> ClosedRange<Int> {
        let source = console.picture
        let builtIn = max(1, Int(screen.width * pixels / source.width + 0.001))
        let smallest = min(builtIn, Int(pixels.rounded(.up)))
        var largest = max(builtIn, Int(min(bounds.width / source.width, bounds.height / source.height) * pixels + 0.001))
        while largest > builtIn {
            let size = TouchRect(x: bounds.x, y: bounds.y, width: source.width * Double(largest) / pixels,
                                 height: source.height * Double(largest) / pixels)
            if size.placed(in: bounds, avoiding: menu) != nil { break }
            largest -= 1
        }
        return smallest...largest
    }

    private mutating func placeScreen(
        _ edits: LayoutEdits, sizes: ClosedRange<Int>, console: TouchConsole, bounds: TouchRect, menu: TouchRect, pixels: Double
    ) {
        guard edits.screenMultiple != nil || edits.screen != nil else { return }
        let builtIn = screen
        var width = builtIn.width, height = builtIn.height
        if let multiple = edits.screenMultiple {
            let size = Double(min(max(multiple, sizes.lowerBound), sizes.upperBound))
            width = console.picture.width * size / pixels
            height = console.picture.height * size / pixels
            self.edits.screenMultiple = Int(size)
        }
        let center = builtIn.moved(by: edits[.screen]).center
        let wanted = TouchRect(x: center.x - width / 2, y: center.y - height / 2, width: width, height: height)
        let place = wanted.placed(in: bounds, avoiding: menu) ?? wanted
        // Rounded down to whole device pixels, unless that leaves the bounds.
        func snapped(_ value: Double, _ least: Double) -> Double {
            max(least, (value * pixels + 0.001).rounded(.down) / pixels)
        }
        let picture = TouchRect(x: snapped(place.x, bounds.x), y: snapped(place.y, bounds.y), width: width, height: height)
        self.edits[.screen] = TouchPoint(x: picture.center.x - builtIn.center.x, y: picture.center.y - builtIn.center.y)
        bezel = bezel.map { glass in
            TouchRect(
                x: picture.x - (builtIn.x - glass.x), y: picture.y - (builtIn.y - glass.y),
                width: picture.width + glass.width - builtIn.width, height: picture.height + glass.height - builtIn.height
            )
        }
        menuAreas = menuAreas.map { $0 == builtIn ? picture : $0 }
        screen = picture
    }

    private mutating func move(_ control: TouchControl, by wanted: TouchPoint, safe: TouchRect, menu: TouchRect) {
        guard wanted != .zero, let extent = extent(of: .control(control)), let drawn = drawnRect(control),
              let place = extent.moved(by: wanted).placed(in: safe.union(extent), avoiding: menu) else { return }
        let offset = TouchPoint(x: place.x - extent.x, y: place.y - extent.y)
        edits[.control(control)] = offset
        artwork[control] = drawn.moved(by: offset)
        labelPlates[control] = labelPlates[control]?.moved(by: offset)
        if control == .dpad { dpad = dpad.moved(by: offset) }
        touchAreas[control] = touchAreas[control]?.moved(by: offset)
    }

    /// Where each control responds.
    private var touchAreas: [TouchControl: TouchRect] {
        get {
            var areas: [TouchControl: TouchRect] = [.dpad: dpadHitArea, .a: a, .b: b, .start: start, .select: select]
            areas[.l] = l
            areas[.r] = r
            return areas
        }
        set {
            dpadHitArea = newValue[.dpad] ?? dpadHitArea
            a = newValue[.a] ?? a
            b = newValue[.b] ?? b
            start = newValue[.start] ?? start
            select = newValue[.select] ?? select
            l = newValue[.l] ?? l
            r = newValue[.r] ?? r
        }
    }

    /// Touch areas reach past the drawn controls. A moved one stops at the screen's edges, at the
    /// logo's area and halfway to its neighbors, so one touch doesn't press two buttons that are
    /// drawn apart.
    private mutating func separateTouchAreas(in view: TouchRect, menu: TouchRect) {
        var areas = touchAreas
        let controls = TouchControl.allCases.filter { areas[$0] != nil }
        let moved = Set(edits.controls.keys)
        for control in controls where moved.contains(control) {
            guard let area = areas[control], let drawn = extent(of: .control(control)) else { continue }
            areas[control] = area.cut(to: view).split(from: menu, drawn: drawn, otherDrawn: menu).0
        }
        for (index, control) in controls.enumerated() {
            for other in controls.dropFirst(index + 1) where moved.contains(control) || moved.contains(other) {
                guard let first = areas[control], let second = areas[other], first.overlaps(second),
                      let drawn = extent(of: .control(control)), let otherDrawn = extent(of: .control(other)) else { continue }
                (areas[control], areas[other]) = first.split(from: second, drawn: drawn, otherDrawn: otherDrawn)
            }
        }
        touchAreas = areas
    }

    /// The SP's hinge joins its lid, L and R, and its speaker sits among the controls. Either goes
    /// once something moved breaks that.
    private mutating func removeDecorationInTheWay() {
        let drawn = editableItems.compactMap(extent) + [bezel].compactMap { $0 }
        if let hinge, edits.controls[.l] != nil || edits.controls[.r] != nil || drawn.contains(where: hinge.overlaps) {
            self.hinge = nil
        }
        if let speaker, drawn.contains(where: speaker.overlaps) { self.speaker = nil }
    }
}

private extension TouchRect {
    /// This rect moved the least to lie in `bounds` and clear of `obstacle`, or nil when it can't.
    func placed(in bounds: TouchRect, avoiding obstacle: TouchRect) -> TouchRect? {
        let rounding = 0.001
        guard width <= bounds.width + rounding, height <= bounds.height + rounding else { return nil }
        func inside(_ rect: TouchRect) -> TouchRect {
            TouchRect(x: max(bounds.x, min(rect.x, bounds.maxX - width)), y: max(bounds.y, min(rect.y, bounds.maxY - height)),
                      width: width, height: height)
        }
        let nearest = inside(self)
        guard nearest.overlaps(obstacle) else { return nearest }
        func distance(_ rect: TouchRect) -> Double { abs(rect.x - x) + abs(rect.y - y) }
        return [
            TouchRect(x: nearest.x, y: obstacle.y - height, width: width, height: height),
            TouchRect(x: nearest.x, y: obstacle.maxY, width: width, height: height),
            TouchRect(x: obstacle.x - width, y: nearest.y, width: width, height: height),
            TouchRect(x: obstacle.maxX, y: nearest.y, width: width, height: height),
        ]
        .filter { inside($0) == $0 }
        .min { distance($0) < distance($1) }
    }

    func cut(to bounds: TouchRect) -> TouchRect {
        let left = max(x, bounds.x), top = max(y, bounds.y)
        return TouchRect(x: left, y: top, width: max(0, min(maxX, bounds.maxX) - left), height: max(0, min(maxY, bounds.maxY) - top))
    }

    /// This touch area and `other`, both cut back to the middle of the wider gap between what's drawn
    /// in them. Two that are drawn over each other stay as they are.
    func split(from other: TouchRect, drawn: TouchRect, otherDrawn: TouchRect) -> (TouchRect, TouchRect) {
        guard overlaps(other) else { return (self, other) }
        let across = max(otherDrawn.x - drawn.maxX, drawn.x - otherDrawn.maxX)
        let down = max(otherDrawn.y - drawn.maxY, drawn.y - otherDrawn.maxY)
        guard max(across, down) >= 0 else { return (self, other) }
        if across >= down {
            let isLeft = drawn.x < otherDrawn.x
            let middle = isLeft ? (drawn.maxX + otherDrawn.x) / 2 : (otherDrawn.maxX + drawn.x) / 2
            return isLeft ? (endingAt(x: middle), other.startingAt(x: middle)) : (startingAt(x: middle), other.endingAt(x: middle))
        }
        let isAbove = drawn.y < otherDrawn.y
        let middle = isAbove ? (drawn.maxY + otherDrawn.y) / 2 : (otherDrawn.maxY + drawn.y) / 2
        return isAbove ? (endingAt(y: middle), other.startingAt(y: middle)) : (startingAt(y: middle), other.endingAt(y: middle))
    }

    private func startingAt(x left: Double) -> TouchRect {
        let left = max(x, left)
        return TouchRect(x: left, y: y, width: max(0, maxX - left), height: height)
    }

    private func endingAt(x right: Double) -> TouchRect {
        TouchRect(x: x, y: y, width: max(0, min(maxX, right) - x), height: height)
    }

    private func startingAt(y top: Double) -> TouchRect {
        let top = max(y, top)
        return TouchRect(x: x, y: top, width: width, height: max(0, maxY - top))
    }

    private func endingAt(y bottom: Double) -> TouchRect {
        TouchRect(x: x, y: y, width: width, height: max(0, min(maxY, bottom) - y))
    }
}
