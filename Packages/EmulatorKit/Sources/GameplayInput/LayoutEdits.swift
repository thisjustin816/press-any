/// Something the layout editor can move.
public enum LayoutItem: Hashable, Sendable {
    case control(TouchControl)
    case screen
}

/// What the player changed in one built-in layout. Offsets are in points from the built-in place, so
/// a change carries over to a phone of another size.
public struct LayoutEdits: Codable, Equatable, Sendable {
    public private(set) var controls: [TouchControl: TouchPoint] = [:]
    /// How far the picture's center moved.
    public private(set) var screen: TouchPoint?
    /// Device pixels per game pixel, or nil for the built-in size.
    public var screenMultiple: Int?

    public init() {}

    public var isEmpty: Bool { controls.isEmpty && screen == nil && screenMultiple == nil }

    /// How far `item` moved. Zero is its built-in place.
    public subscript(item: LayoutItem) -> TouchPoint {
        get {
            switch item {
            case .control(let control): controls[control] ?? .zero
            case .screen: screen ?? .zero
            }
        }
        set {
            let offset = newValue == .zero ? nil : newValue
            switch item {
            case .control(let control): controls[control] = offset
            case .screen: screen = offset
            }
        }
    }
}

/// The player's changes to each layout that can be edited. A Game Boy's and a Game Boy Advance's
/// have different controls and pictures, and portrait and landscape different room, so each keeps
/// its own.
public struct CustomLayouts: Codable, Equatable, Sendable {
    private var gameBoyPortrait: LayoutEdits?
    private var gameBoyLandscape: LayoutEdits?
    private var gameBoyAdvancePortrait: LayoutEdits?
    private var gameBoyAdvanceLandscape: LayoutEdits?

    public init() {}

    public subscript(console: TouchConsole, landscape landscape: Bool) -> LayoutEdits {
        get { self[keyPath: Self.path(console, landscape)] ?? .init() }
        set { self[keyPath: Self.path(console, landscape)] = newValue.isEmpty ? nil : newValue }
    }

    private static func path(_ console: TouchConsole, _ landscape: Bool) -> WritableKeyPath<Self, LayoutEdits?> {
        switch (console, landscape) {
        case (.gameBoy, false): \.gameBoyPortrait
        case (.gameBoy, true): \.gameBoyLandscape
        case (.gameBoyAdvance, false): \.gameBoyAdvancePortrait
        case (.gameBoyAdvance, true): \.gameBoyAdvanceLandscape
        }
    }
}
