extension TouchControlLayout {
    /// The logo's tap area grown sideways toward `width`, for the activity capsule that replaces
    /// the wordmark, as far as the free space in its row allows. It stays inside `bounds`, the
    /// view's safe area, and clear of the game picture, its bezel and every drawn control, and it
    /// never shrinks below the logo's own area. Nil when the layout has no logo.
    public func activityArea(width: Double, within bounds: TouchRect) -> TouchRect? {
        guard let area = menuAreas.first else { return nil }
        let gap = 8.0
        var left = bounds.x + gap
        var right = bounds.x + bounds.width - gap
        let controls = [TouchControl.dpad, .a, .b, .start, .select].compactMap(drawnRect)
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
        left = min(left, area.x)
        right = max(right, area.x + area.width)
        let target = min(max(width, area.width), right - left)
        // Grow evenly from the logo's center, then shift away from whichever side ran out of room.
        var x = area.x + area.width / 2 - target / 2
        x = min(max(x, left), right - target)
        return TouchRect(x: x, y: area.y, width: target, height: area.height)
    }
}
