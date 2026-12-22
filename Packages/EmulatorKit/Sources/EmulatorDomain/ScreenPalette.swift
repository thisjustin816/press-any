import Foundation

/// Colors the player picked for a Game Boy screen, shown exactly as picked.
public struct CustomPalette: Hashable, Sendable, Codable, Identifiable {
    public static let maximumNameLength = 40

    public let id: UUID
    public var name: String
    /// RGB888 in Game Boy shade order (0-3), with background, OBJ0 and OBJ1 rows.
    public private(set) var colors: [[UInt32]]

    /// Nil unless `colors` holds three rows of four colors.
    public init?(id: UUID = UUID(), name: String, colors: [[UInt32]]) {
        guard Self.isComplete(colors) else { return nil }
        self.id = id
        self.name = name
        self.colors = colors
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        name = try values.decode(String.self, forKey: .name)
        colors = try values.decode([[UInt32]].self, forKey: .colors)
        guard Self.isComplete(colors) else {
            throw DecodingError.dataCorruptedError(
                forKey: .colors, in: values, debugDescription: "A palette has three rows of four RGB888 colors"
            )
        }
    }

    public mutating func setColor(_ rgb: UInt32, row: Int, shade: Int) {
        colors[row][shade] = rgb & 0xffffff
    }

    private static func isComplete(_ colors: [[UInt32]]) -> Bool {
        colors.count == 3 && colors.allSatisfy { $0.count == 4 && $0.allSatisfy { $0 <= 0xffffff } }
    }
}

/// The Screen Colors a Game Boy game plays with.
public enum ScreenPalette: Hashable, Sendable {
    case builtIn(DMGPalette)
    case boot(BootPalette)
    case custom(CustomPalette)

    public static let defaultValue: Self = .builtIn(.defaultValue)

    /// RGB888 in Game Boy shade order (0-3), with background, OBJ0 and OBJ1 rows, before any color
    /// correction.
    public var colors: [[UInt32]] {
        switch self {
        case .builtIn(let palette): palette.previewColors
        case .boot(let palette): palette.colors.map { $0.map(rgb888) }
        case .custom(let palette): palette.colors
        }
    }

    /// The RGB888 color the screen shows while the game has the LCD switched off.
    public var lcdOffColor: UInt32 {
        switch self {
        case .builtIn(let palette): palette.lcdOffColor
        case .boot: 0xffffff
        case .custom(let palette): palette.colors[0][0]
        }
    }

    /// The Game Boy Color boot ROM combination this shows, whose colors go through Color Correction.
    public var bootPalette: BootPalette? {
        switch self {
        case .builtIn(let palette): palette.bootNumber.flatMap(BootPalette.init)
        case .boot(let palette): palette
        case .custom: nil
        }
    }
}

/// The value Screen Colors stores: a built-in palette's raw value, `boot:` and a combination number,
/// or `custom:` and the ID of a palette in `SettingKey.customPalettes`.
public enum ScreenPaletteChoice: Hashable, Sendable, Codable {
    case builtIn(DMGPalette)
    case boot(BootPalette)
    case custom(UUID)

    private static let bootPrefix = "boot:"
    private static let customPrefix = "custom:"

    /// The choice for a combination, which is the built-in palette where one shows it, so the same
    /// colors are never two choices.
    public init(_ palette: BootPalette) {
        self = DMGPalette.selectableCases.first { $0.bootNumber == palette.number }.map(Self.builtIn) ?? .boot(palette)
    }

    public init?(rawValue: String) {
        if let palette = DMGPalette(rawValue: rawValue) {
            self = .builtIn(palette)
        } else if rawValue.hasPrefix(Self.bootPrefix),
                  let palette = Int(rawValue.dropFirst(Self.bootPrefix.count)).flatMap(BootPalette.init) {
            self = .boot(palette)
        } else if rawValue.hasPrefix(Self.customPrefix),
                  let id = UUID(uuidString: String(rawValue.dropFirst(Self.customPrefix.count))) {
            self = .custom(id)
        } else {
            return nil
        }
    }

    public var rawValue: String {
        switch self {
        case .builtIn(let palette): palette.rawValue
        case .boot(let palette): "\(Self.bootPrefix)\(palette.number)"
        case .custom(let id): "\(Self.customPrefix)\(id.uuidString)"
        }
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let rawValue = try container.decode(String.self)
        guard let value = Self(rawValue: rawValue) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unknown palette \(rawValue)")
        }
        self = value
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }

    /// The same choice as the list shows it: one of each pair with the same colors.
    public var selectionValue: Self {
        switch self {
        case .builtIn(let palette): .builtIn(palette.selectionValue)
        case .boot(let palette): Self(palette)
        case .custom: self
        }
    }

    /// The palette to show, or nil when `customPalettes` no longer has the one chosen.
    public func resolved(in customPalettes: [CustomPalette]) -> ScreenPalette? {
        switch self {
        case .builtIn(let palette): .builtIn(palette)
        case .boot(let palette): .boot(palette)
        case .custom(let id): customPalettes.first { $0.id == id }.map(ScreenPalette.custom)
        }
    }
}

/// An RGB555 color, red in the low bits, as RGB888.
func rgb888(_ color: UInt16) -> UInt32 {
    func channel(_ shift: UInt16) -> UInt32 {
        let value = UInt32((color >> shift) & 31)
        return (value << 3) | (value >> 2)
    }
    return channel(0) << 16 | channel(5) << 8 | channel(10)
}
