extension TouchControlLayout {
    /// The logo's tap area grown evenly on both sides toward `width`, for the activity capsule that
    /// replaces the wordmark, as far as the free space in its row allows on the nearer side, so it
    /// stays centered where the logo is. It keeps `gap` from `bounds`, the view's safe area, or
    /// from `activityReach` where that reaches further, and from the game picture, its bezel and
    /// every drawn control, and it never shrinks below the logo's own area. Nil when the layout
    /// has no logo.
    public func activityArea(width: Double, within bounds: TouchRect) -> TouchRect? {
        guard let area = menuAreas.first else { return nil }
        let gap = 12.0
        var left = min(bounds.x, activityReach?.x ?? .infinity) + gap
        var right = max(bounds.x + bounds.width, activityReach.map { $0.x + $0.width } ?? -.infinity) - gap
        let controls = [TouchControl.dpad, .a, .b, .start, .select, .l, .r].compactMap(drawnRect)
        let obstacles = [screen] + [bezel].compactMap { $0 } + controls
            + additionalButtons.map(\.artwork) + Array(labelPlates.values)
        for obstacle in obstacles
        where obstacle.y < area.y + area.height && obstacle.y + obstacle.height > area.y {
            if obstacle.x + obstacle.width <= area.x {
                left = max(left, obstacle.x + obstacle.width + gap)
            } else if obstacle.x >= area.x + area.width {
                right = min(right, obstacle.x - gap)
            }
        }
        let center = area.x + area.width / 2
        let half = max(area.width / 2, min(width / 2, center - left, right - center))
        return TouchRect(x: center - half, y: area.y, width: half * 2, height: area.height)
    }
}
