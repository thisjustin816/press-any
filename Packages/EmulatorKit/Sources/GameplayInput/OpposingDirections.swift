import EmulationCore

/// Lets the newest of two opposite directions win while both are held, as when two thumbs or a
/// controller and the on-screen D-pad press against each other. A D-pad can't press both, and games
/// don't expect it. The older direction returns if the newer one is released first.
public struct OpposingDirections: Sendable {
    private var previous = EmulatorInputState()
    private var downWins = false
    private var leftWins = false

    public init() {}

    /// Takes everything held now, and is called at every change so it knows what came last. Two
    /// pressed at the same moment resolve to Up and Right.
    public mutating func resolve(_ held: EmulatorInputState) -> EmulatorInputState {
        if held.up && !previous.up {
            downWins = false
        } else if held.down && !previous.down {
            downWins = true
        }
        if held.right && !previous.right {
            leftWins = false
        } else if held.left && !previous.left {
            leftWins = true
        }
        previous = held

        var resolved = held
        if held.up && held.down {
            resolved.up = !downWins
            resolved.down = downWins
        }
        if held.left && held.right {
            resolved.left = leftWins
            resolved.right = !leftWins
        }
        return resolved
    }
}
