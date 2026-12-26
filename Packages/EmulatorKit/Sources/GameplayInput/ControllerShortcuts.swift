/// What a controller shortcut does, as the game menu's item of the same name does.
public enum ControllerShortcut: String, CaseIterable, Sendable {
    case none
    /// Runs fast until the button is let go.
    case holdFastForward
    /// Turns Fast Forward on or off.
    case fastForward
    case quickSave
    case quickLoad
}

/// A controller button that no Game Boy button needs, named by its place on the controller.
public enum ControllerShortcutButton: String, CaseIterable, Sendable {
    case leftShoulder, rightShoulder, rightTrigger, leftStick, rightStick

    /// Whether games on this console play with the button, which leaves it no shortcut there.
    public func isPlayed(on console: TouchConsole) -> Bool {
        switch self {
        case .leftShoulder, .rightShoulder: console == .gameBoyAdvance
        case .rightTrigger, .leftStick, .rightStick: false
        }
    }
}

/// The player's choice for each button. Only choices that differ from the built-in ones are stored.
public struct ControllerShortcuts: Codable, Equatable, Sendable {
    private var changes: [String: String] = [:]

    public init() {}

    /// Only the right trigger does something from the start, across from the left one, which rewinds.
    /// Quick Save and Quick Load wait to be chosen, since a button pressed by accident would replace
    /// a state or lose progress.
    public static func builtIn(_ button: ControllerShortcutButton) -> ControllerShortcut {
        button == .rightTrigger ? .holdFastForward : .none
    }

    public subscript(button: ControllerShortcutButton) -> ControllerShortcut {
        get {
            guard let stored = changes[button.rawValue] else { return Self.builtIn(button) }
            return ControllerShortcut(rawValue: stored) ?? .none
        }
        set { changes[button.rawValue] = newValue == Self.builtIn(button) ? nil : newValue.rawValue }
    }

    /// What pressing the button does in a game on this console.
    public func action(for button: ControllerShortcutButton, on console: TouchConsole) -> ControllerShortcut {
        button.isPlayed(on: console) ? .none : self[button]
    }
}
