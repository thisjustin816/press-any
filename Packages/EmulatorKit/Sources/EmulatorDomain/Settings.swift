import Foundation

public enum SettingsScope: Hashable, Sendable {
    case app
    case system(GameSystem)
    case game(UUID)
    case build(UUID)

    public var databaseType: String {
        switch self {
        case .app: "app"
        case .system: "system"
        case .game: "game"
        case .build: "build"
        }
    }

    public var databaseID: String {
        switch self {
        case .app: "app"
        case .system(let system): system.rawValue
        case .game(let id), .build(let id): id.uuidString.lowercased()
        }
    }
}

public struct LaunchContext: Hashable, Sendable {
    public let gameID: UUID
    public let buildID: UUID
    public let saveProfileID: UUID

    public init(gameID: UUID, buildID: UUID, saveProfileID: UUID) {
        self.gameID = gameID
        self.buildID = buildID
        self.saveProfileID = saveProfileID
    }
}

/// Keys in the settings store. The raw values are stored, so renaming a case must not change them.
public enum SettingKey: String, Sendable, CaseIterable {
    /// Bool, unset means false. Library launches start past the boot logo when true; Quick Play
    /// always skips it.
    case skipBootAnimation
    /// `AutoResumePolicy`, unset means `.always`. Applies when a library game launches with a
    /// resumable Auto State and when the app returns to the foreground mid-session.
    case autoResumePolicy
    /// The on-screen controller layout's raw value (GameplayInput's `TouchControlStyle`), unset
    /// means `gameBoy`.
    case controllerLayout
    /// The controller theme's raw value (GameplayInput's `ControllerTheme`), unset means
    /// `matchSystem`.
    case controllerTheme
    /// The game picture's scaling (GameplayInput's `ScreenScaling`), unset means `integer`.
    case screenScaling
    /// `DisplayFilter`. Unset or unreadable means the standard gameplay preset's value for the
    /// hardware (`GameplayPresetValues.standard`). The key keeps its v1.0 name.
    case lcdFilter
    /// `ColorCorrection`. Unset means the standard gameplay preset's value for the hardware, or
    /// `.balanced` where the preset leaves it alone.
    case colorCorrection = "colorCorrection"
    /// `DMGPalette`, unset means `.dmgGreen`. Free to choose, and no gameplay preset changes it.
    case dmgPalette = "dmgPalette"
    /// `FrameBlending`. Unset means the standard gameplay preset's value for the hardware.
    case frameBlending
    /// `FastForwardSpeed`, unset means `.x2`.
    case fastForwardSpeed
    /// `FastForwardAudio`, unset means `.muted`.
    case fastForwardAudio
    /// `SlowMotionAudio`, unset means `.muted`.
    case slowMotionAudio
    /// `RewindLength`, unset means `.defaultValue`.
    case rewindLength
    /// `SoundMode`, unset means `.followSilentSwitch`.
    case soundMode
    /// Bool, unset means false. When true, tapping the game picture opens the game menu, as tapping
    /// the logo always does.
    case tapGameForMenu
    /// Bool, unset means false. When true, holding the game picture rewinds the game.
    case holdGameToRewind
    /// Bool, unset means true. With a controller connected the touch controls hide, and a touch
    /// brings them back until the next controller button press.
    case hideTouchControlsWithController
    /// `TouchHaptics`, unset means `.light`.
    case touchHaptics
    /// Which way gameplay faces (GameplayInput's `ScreenOrientation`), unset means `automatic`.
    case orientation
    /// `SaveStateSlots`, App scope only; unset means `.off`.
    case saveStateSlots
    /// Bool, App scope only; unset means false.
    case nameNewStates
    /// `KeepSaveStates`, App scope only; unset means `.all`.
    case keepSaveStates
    /// `KeepAutoStates`, App scope only; unset means `.five`.
    case keepAutoStates
    /// `KeepPrints`, App scope only; unset means `.fifty`.
    case keepPrints
    /// `TimedStates`, unset means `.off`.
    case timedStates
    /// `HardwareModel`, unset means `.automatic`. Read when a game starts or restarts.
    case hardwareModel
    /// Bool. Unset means the standard gameplay preset's value for the hardware. When true, a button
    /// chatters briefly after each press and release, as the hardware's contacts do. Also applied
    /// to an open game when its settings change.
    case buttonBounce
    /// `AdvanceColors`. Unset means the standard gameplay preset's value for the hardware, or
    /// `.gameBoyAdvance` where the preset leaves it alone.
    case advanceColors
    /// `AudioFilter`. Unset means the standard gameplay preset's value. Also applied to an open
    /// game when its settings change.
    case audioFilter
    /// `GameBoyCamera`, unset means `.rear`. Only camera cartridges read it. Test builds saved the
    /// game menu's choice under `gameBoyCamera`; this key leaves those behind.
    case gameBoyCamera = "gameBoyCameraSetting"
    /// `GameplayPreset`, never `.custom`; unset means no preset is chosen at this scope. A built-in
    /// preset chosen at a scope, whose values for each game's own hardware apply to every setting it
    /// controls that the scope doesn't store a value for.
    case gameplayPreset
    /// `HardwareModel`; Build scope only, and only the app writes it, the first time the Build
    /// starts. `.automatic` means Automatic follows the header rule for the Build; any other model
    /// is the hardware its newest save state was made on when it first started, which Automatic
    /// keeps so those states load.
    case automaticHardware
    /// Bool, unset means false. Super Game Boy borders, which nothing shows or changes yet. With
    /// them on, Automatic plays a Game Boy Color game that also supports the Super Game Boy on a
    /// Game Boy Player instead of a Game Boy Color.
    case superGameBoyBorders

    public var isAppOnly: Bool {
        switch self {
        case .saveStateSlots, .nameNewStates, .keepSaveStates, .keepAutoStates, .keepPrints: true
        default: false
        }
    }

    public var isBuildOnly: Bool { self == .automaticHardware }
}

/// How strongly the on-screen controls tap back when pressed. Off also silences the app's own taps
/// outside gameplay. Raw values are stored in settings.
public enum TouchHaptics: String, Codable, Sendable, CaseIterable {
    case off
    case light
    case medium
}

/// Whether game sound plays. Every mode plays alongside other apps' audio. Raw values are stored
/// in settings.
public enum SoundMode: String, Codable, Sendable, CaseIterable {
    /// Silent when the ring/silent switch is set to silent.
    case followSilentSwitch
    /// Plays even when the phone is set to silent.
    case alwaysOn
    /// Never plays.
    case alwaysOff

    public var displayName: String {
        switch self {
        case .followSilentSwitch: "Follow Silent Switch"
        case .alwaysOn: "Always On"
        case .alwaysOff: "Always Off"
        }
    }
}

/// Which iPhone camera a Game Boy Camera cartridge sees. Raw values are stored in settings.
public enum GameBoyCamera: String, Codable, Sendable, CaseIterable {
    case rear
    case front
    case off

    public static let defaultValue: Self = .rear
    public static let explanation = "The camera a Game Boy Camera game sees. Press Any asks for camera access when one of these games opens with a camera chosen."

    public var displayName: String {
        switch self {
        case .rear: "Rear"
        case .front: "Front"
        case .off: "Off"
        }
    }
}

public enum AutoResumePolicy: String, Codable, Sendable, CaseIterable {
    case always
    case ask
    case never
}

public enum ColorCorrection: String, Codable, Sendable, CaseIterable {
    case balanced = "balanced"
    case accurate = "accurate"
    /// Modern Accurate with gentler color and slightly lighter middle tones, as a bright modern
    /// backlit screen shows the game. Only Game Boy Color and Game Boy Advance colors
    /// change.
    case soft = "soft"
    case boostContrast = "boostContrast"
    case reduceContrast = "reduceContrast"
    case lowContrast = "lowContrast"
    case off = "off"

    public static let defaultValue: Self = .balanced
    public static let explanation = "Adjusts Game Boy Color and Game Boy Advance colors for a modern screen. Original shows them as the game stores them."

    public var displayName: String {
        switch self {
        case .balanced: "Balanced"
        case .accurate: "Modern Accurate"
        case .soft: "Soft"
        case .boostContrast: "Boost Contrast"
        case .reduceContrast: "Reduce Contrast"
        case .lowContrast: "Low Contrast"
        case .off: "Original"
        }
    }

    /// A line under the choice's name in the picker, where its name alone doesn't say enough.
    public var summary: String? {
        switch self {
        case .soft: "Modern Accurate made softer, like a bright modern backlit screen"
        default: nil
        }
    }
}

public enum DMGPalette: String, Codable, Sendable, CaseIterable {
    case dmgGreen = "dmgGreen"
    case pocket = "pocket"
    case light = "light"
    case grey = "grey"
    case cgbUp = "cgbUp"
    case cgbUpA = "cgbUpA"
    case cgbUpB = "cgbUpB"
    case cgbDown = "cgbDown"
    case cgbDownA = "cgbDownA"
    case cgbDownB = "cgbDownB"
    case cgbLeft = "cgbLeft"
    case cgbLeftA = "cgbLeftA"
    case cgbLeftB = "cgbLeftB"
    case cgbRight = "cgbRight"
    case cgbRightA = "cgbRightA"
    case cgbRightB = "cgbRightB"
    case cgbOlive = "cgbOlive"
    case cgbZelda = "cgbZelda"
    case cgbMarioLand = "cgbMarioLand"
    case cgbMarioLand2 = "cgbMarioLand2"
    case cgbDonkeyKongLand = "cgbDonkeyKongLand"
    case cgbCamera = "cgbCamera"

    public static let defaultValue: Self = .dmgGreen

    /// What an unset palette shows on `hardware`: the Pocket's own screen on a Game Boy Pocket,
    /// the original Game Boy's everywhere else.
    public static func defaultValue(for hardware: HardwareModel) -> Self {
        hardware == .gameBoyPocket ? .pocket : .dmgGreen
    }
    public static let explanation = "Previews show background colors above the two sprite palettes. Button combos identify Game Boy Color boot palettes; no buttons need to be held."

    // The legacy grayscale value stays decodable for saved settings.
    public static var selectableCases: [Self] { allCases.filter { $0 != .grey } }
    public var selectionValue: Self { self == .grey ? .cgbLeftB : self }

    public var displayName: String {
        "\(colorName) (\(originDescription))"
    }

    public var colorName: String { label.name }
    public var originDescription: String { label.origin }

    private var label: (name: String, origin: String) {
        switch self {
        case .dmgGreen: ("Green", "DMG")
        case .pocket: ("Olive", "Pocket")
        case .light: ("Teal", "Light")
        case .grey, .cgbLeftB: ("Black & White", "Left + B")
        case .cgbUp: ("Brown", "Up")
        case .cgbUpA: ("Red", "Up + A")
        case .cgbUpB: ("Dark Brown", "Up + B")
        case .cgbDown: ("Pastel", "Down")
        case .cgbDownA: ("Orange", "Down + A")
        case .cgbDownB: ("Yellow", "Down + B")
        case .cgbLeft: ("Blue", "Left")
        case .cgbLeftA: ("Dark Blue", "Left + A")
        case .cgbRight: ("Green", "Right")
        case .cgbRightA: ("Dark Green", "Right + A")
        case .cgbRightB: ("Inverted", "Right + B")
        case .cgbOlive: ("Olive & Orange", "Mole Mania")
        case .cgbZelda: ("Red & Green", "Link's Awakening")
        case .cgbMarioLand: ("Tan & Red", "Super Mario Land")
        case .cgbMarioLand2: ("Pastel & Orange", "Super Mario Land 2")
        case .cgbDonkeyKongLand: ("Blue & Orange", "Donkey Kong Land")
        case .cgbCamera: ("Amber", "Game Boy Camera")
        }
    }

    /// The RGB888 color the screen shows while the game has the LCD switched off: SameBoy's fifth
    /// palette color for the monochrome palettes, and white for the Game Boy Color boot palettes,
    /// which the bridge sets that way.
    public var lcdOffColor: UInt32 {
        switch self {
        case .dmgGreen: 0xd2e6a6
        case .pocket: 0xcfdaac
        case .light: 0x91ead0
        default: 0xffffff
        }
    }

    /// RGB888 swatches in Game Boy shade order (0-3), with background, OBJ0 and OBJ1 rows.
    /// Boot colors are uncorrected.
    public var previewColors: [[UInt32]] {
        let brown: [UInt16] = [0x7fff, 0x32bf, 0x00d0, 0x0000]
        let red: [UInt16] = [0x7fff, 0x421f, 0x1cf2, 0x0000]
        let green: [UInt16] = [0x7fff, 0x1bef, 0x0200, 0x0000]
        let blue: [UInt16] = [0x7fff, 0x7e8c, 0x7c00, 0x0000]
        let colors: [[UInt16]]
        switch self {
        case .dmgGreen:
            return Array(repeating: [0xc6de8c, 0x84a563, 0x396139, 0x081810], count: 3)
        case .pocket:
            return Array(repeating: [0xc2ce93, 0x818d66, 0x3a4c3a, 0x07100e], count: 3)
        case .light:
            return Array(repeating: [0x7fe2c3, 0x56b495, 0x357862, 0x0a1c15], count: 3)
        case .grey:
            return Array(repeating: [0xffffff, 0xaaaaaa, 0x555555, 0x000000], count: 3)
        case .cgbUp: colors = [brown, brown, brown]
        case .cgbUpA: colors = [red, green, blue]
        case .cgbUpB: colors = [[0x639f, 0x4279, 0x15b0, 0x04cb], brown, brown]
        case .cgbDown: colors = Array(repeating: [0x53ff, 0x4a5f, 0x7e52, 0x0000], count: 3)
        case .cgbDownA: colors = Array(repeating: [0x7fff, 0x03ff, 0x001f, 0x0000], count: 3)
        case .cgbDownB: colors = [[0x7fff, 0x03ff, 0x012f, 0x0000], blue, green]
        case .cgbLeft: colors = [blue, red, green]
        case .cgbLeftA: colors = [[0x7fff, 0x6e31, 0x454a, 0x0000], red, brown]
        case .cgbLeftB: colors = Array(repeating: [0x7fff, 0x5294, 0x294a, 0x0000], count: 3)
        case .cgbRight: colors = Array(repeating: [0x7fff, 0x03ea, 0x011f, 0x0000], count: 3)
        case .cgbRightA: colors = [[0x7fff, 0x1bef, 0x6180, 0x0000], red, red]
        case .cgbRightB: colors = Array(repeating: [0x0000, 0x4200, 0x037f, 0x7fff], count: 3)
        case .cgbOlive:
            colors = [[0x7fff, 0x42b5, 0x3dc8, 0x0000],
                      [0x7fff, 0x01df, 0x0112, 0x0000],
                      [0x7fff, 0x01df, 0x0112, 0x0000]]
        case .cgbZelda:
            colors = [red, [0x7fff, 0x03e0, 0x0206, 0x0120], blue]
        case .cgbMarioLand:
            colors = [[0x7ed6, 0x4bff, 0x2175, 0x0000],
                      [0x0000, 0x7fff, 0x421f, 0x1cf2],
                      [0x0000, 0x7fff, 0x421f, 0x1cf2]]
        case .cgbMarioLand2:
            colors = [[0x67ff, 0x77ac, 0x1a13, 0x2d6b], [0x7fff, 0x01df, 0x0112, 0x0000], blue]
        case .cgbDonkeyKongLand:
            colors = [[0x7fff, 0x6e31, 0x454a, 0x0000],
                      [0x231f, 0x035f, 0x00f2, 0x0009],
                      [0x7fff, 0x7eeb, 0x001f, 0x7c00]]
        case .cgbCamera:
            colors = Array(repeating: [0x7fff, 0x033f, 0x0193, 0x0000], count: 3)
        }
        return colors.map { $0.map { color in
            func channel(_ shift: UInt16) -> UInt32 {
                let value = UInt32((color >> shift) & 31)
                return (value << 3) | (value >> 2)
            }
            return channel(0) << 16 | channel(5) << 8 | channel(10)
        } }
    }
}

/// How fast the game menu's Fast Forward runs the game. Raw values are stored in settings.
public enum FastForwardSpeed: String, Codable, Sendable, CaseIterable {
    case x1_5
    case x2
    case x3
    case x4
    case x8
    case unlimited

    public var displayName: String {
        switch self {
        case .x1_5: "1.5×"
        case .x2: "2×"
        case .x3: "3×"
        case .x4: "4×"
        case .x8: "8×"
        case .unlimited: "Unlimited"
        }
    }

    /// The speed as a multiple of normal, or nil for as fast as the device can run.
    public var multiplier: Double? {
        switch self {
        case .x1_5: 1.5
        case .x2: 2
        case .x3: 3
        case .x4: 4
        case .x8: 8
        case .unlimited: nil
        }
    }
}

/// What game sound does while Fast Forward runs. Raw values are stored in settings.
public enum FastForwardAudio: String, Codable, Sendable, CaseIterable {
    case muted
    /// Plays sped up with the game, its pitch rising with it. Only up to 4×; faster speeds and
    /// Unlimited stay muted.
    case accelerated

    public var displayName: String {
        switch self {
        case .muted: "Muted"
        case .accelerated: "Accelerated"
        }
    }
}

/// What the game's sound does in slow motion. Raw values are stored in settings.
public enum SlowMotionAudio: String, Codable, Sendable, CaseIterable {
    case muted
    /// Plays slowed down with the game, its pitch falling with it.
    case slowed

    public var displayName: String {
        switch self {
        case .muted: "Muted"
        case .slowed: "Slowed"
        }
    }
}

/// The speeds slow motion plays at. Chosen in an open game and never stored.
public enum SlowMotionSpeed: Double, Sendable, CaseIterable {
    case quarter = 0.25
    case half = 0.5
    case threeQuarters = 0.75

    public var displayName: String {
        switch self {
        case .quarter: "0.25×"
        case .half: "0.5×"
        case .threeQuarters: "0.75×"
        }
    }
}

/// How many seconds of play an open game can rewind. Raw values are stored in settings.
public enum RewindLength: Int, Codable, Sendable, CaseIterable {
    case off = 0
    case fiveSeconds = 5
    case fifteenSeconds = 15
    case thirtySeconds = 30
    case oneMinute = 60
    case twoMinutes = 120
    case fiveMinutes = 300

    public static let defaultValue: Self = .thirtySeconds

    public var displayName: String {
        switch self {
        case .off: "Off"
        case .fiveSeconds, .fifteenSeconds, .thirtySeconds: "\(rawValue) Seconds"
        case .oneMinute: "1 Minute"
        case .twoMinutes, .fiveMinutes: "\(rawValue / 60) Minutes"
        }
    }
}

/// The filter on the game's sound output. A real Game Boy passes its sound through an output
/// capacitor, which removes the constant level a sound channel left on at volume 0 holds; without
/// it that level reaches the speaker, and any pause in playback clicks. Raw values are stored in
/// settings.
public enum AudioFilter: String, Codable, Sendable, CaseIterable {
    /// The emulated output as the sound hardware produces it, constant level included.
    case off
    /// The hardware's output capacitor.
    case accurate

    public var displayName: String {
        switch self {
        case .off: "Off"
        case .accurate: "Accurate"
        }
    }
}

/// How each shown picture mixes in the frames before it. Raw values are stored in settings.
public enum FrameBlending: String, Codable, Sendable, CaseIterable {
    case off
    /// Each frame averaged with the one before. Games that draw a sprite on alternate frames to
    /// make it look see-through rely on the screen doing this.
    case blend
    /// A fading trail of the two frames before, like a slow LCD.
    case ghosting

    public var displayName: String {
        switch self {
        case .off: "Off"
        case .blend: "Blend"
        case .ghosting: "LCD Ghosting"
        }
    }

    /// The weights of the newest frame and the two before it, summing to 1. With fewer earlier
    /// frames held, as just after a game starts, the missing frames' share goes to the rest.
    public func weights(heldFrames: Int) -> [Double] {
        let full: [Double] = switch self {
        case .off: [1, 0, 0]
        case .blend: [0.5, 0.5, 0]
        case .ghosting: [0.5, 0.3, 0.2]
        }
        let available = min(max(heldFrames, 1), full.count)
        let total = full.prefix(available).reduce(0, +)
        return full.indices.map { $0 < available ? full[$0] / total : 0 }
    }
}


public enum SaveStateSlots: Int, Codable, Sendable, CaseIterable {
    case off = 0
    case three = 3
    case five = 5
    case ten = 10

    public var displayName: String { self == .off ? "Off" : String(rawValue) }
}

public enum KeepSaveStates: Int, Codable, Sendable, CaseIterable {
    case all = 0
    case ten = 10
    case twentyFive = 25
    case fifty = 50

    public var displayName: String { self == .all ? "All" : String(rawValue) }
    public var keepCount: Int? { self == .all ? nil : rawValue }
}

public enum KeepAutoStates: Int, Codable, Sendable, CaseIterable {
    case three = 3
    case five = 5
    case ten = 10

    public var displayName: String { String(rawValue) }
}

/// How many unpinned prints each Game keeps in its Captures while it keeps print history.
public enum KeepPrints: Int, Codable, Sendable, CaseIterable {
    case twentyFive = 25
    case fifty = 50
    case oneHundred = 100

    public static let defaultValue: Self = .fifty
    /// Unpinned prints a Game keeps without print history.
    public static let withoutHistory = 10

    public var displayName: String { String(rawValue) }
}

public enum TimedStates: Int, Codable, Sendable, CaseIterable {
    case off = 0
    case oneMinute = 1
    case twoMinutes = 2
    case fiveMinutes = 5
    case tenMinutes = 10

    public var displayName: String {
        switch self {
        case .off: "Off"
        case .oneMinute: "Every 1 Minute"
        default: "Every \(rawValue) Minutes"
        }
    }
}

/// The hardware a game runs on. Raw values are stored in settings.
public enum HardwareModel: String, Codable, Sendable, CaseIterable {
    /// A Game Boy Advance for a game with Game Boy Advance features (`GameBoyAdvanceFeatures`),
    /// otherwise the hardware the game's header suits
    /// (`CartridgeHints.automaticModel(superGameBoyBorders:)`), or for a Build that had save states
    /// when Automatic began reading the header, the hardware its newest state was made on.
    case automatic
    case gameBoy = "dmg"
    case gameBoyPocket = "mgb"
    case superGameBoy = "sgb"
    case superGameBoy2 = "sgb2"
    case gameBoyColor = "cgb"
    case gameBoyAdvance = "agb"
    /// A Game Boy Advance inside the GameCube's Game Boy Player.
    case gameBoyPlayer = "gbp"

    /// Under the Model row.
    public static let settingSummary = "Model is the hardware games run on. An open game restarts on the new hardware when its settings close, keeping its save."
    /// Under the Model picker.
    public static let settingExplanation = settingSummary + " A save state loads only on the kind of hardware it was made on. " + automaticKeepsStates
    /// Under the Model picker, with or without Plus.
    public static let automaticKeepsStates = "On Automatic, a game with save states from an earlier version stays on the Game Boy or Game Boy Color its newest state was made on, so they keep loading."

    /// What Automatic picks, under it in the Model picker.
    public static let automaticSummary = "Game Boy Color for color and Nintendo games, Game Boy Advance for color games with extras there, Super Game Boy 2 for Super Game Boy games, Game Boy Pocket for the rest"

    /// What Automatic plays a game on when its header can't be read: a Game Boy Color for a Game
    /// Boy Color game, and a Game Boy Pocket for the rest.
    public static func automaticFallback(for system: GameSystem) -> HardwareModel {
        switch system {
        case .gameBoy: .gameBoyPocket
        case .gameBoyColor: .gameBoyColor
        case .gameBoyAdvance: .gameBoyAdvance
        }
    }

    /// The models Automatic picks among for games of `system`, the one it picks for most games
    /// first: those their headers suit, and for Game Boy Color games the Game Boy Advance it picks
    /// for the few with Game Boy Advance features.
    public static func automaticChoices(for system: GameSystem, superGameBoyBorders: Bool = false) -> [HardwareModel] {
        switch system {
        case .gameBoy: [.gameBoyPocket, .superGameBoy2, .gameBoyColor]
        case .gameBoyColor:
            superGameBoyBorders ? [.gameBoyColor, .gameBoyPlayer, .gameBoyAdvance] : [.gameBoyColor, .gameBoyAdvance]
        case .gameBoyAdvance: [.gameBoyAdvance]
        }
    }

    public var displayName: String {
        switch self {
        case .automatic: "Automatic"
        case .gameBoy: "Game Boy"
        case .gameBoyPocket: "Game Boy Pocket"
        case .superGameBoy: "Super Game Boy"
        case .superGameBoy2: "Super Game Boy 2"
        case .gameBoyColor: "Game Boy Color"
        case .gameBoyAdvance: "Game Boy Advance"
        case .gameBoyPlayer: "Game Boy Player"
        }
    }

    /// The hardware a game runs on: this model, or for Automatic the one it picks for `image`'s
    /// header. A Game Boy Advance game runs only on a Game Boy Advance.
    public func resolved(forImage image: Data, system: GameSystem, superGameBoyBorders: Bool = false) -> HardwareModel {
        guard system != .gameBoyAdvance else { return .gameBoyAdvance }
        guard self == .automatic else { return self }
        return CartridgeHints(image: image)?.automaticModel(superGameBoyBorders: superGameBoyBorders)
            ?? Self.automaticFallback(for: system)
    }

    /// This model, or `automaticModel` for Automatic.
    public func resolved(automatic automaticModel: HardwareModel) -> HardwareModel {
        self == .automatic ? automaticModel : self
    }

    /// The console this model is a version of, which the Model picker groups by. Nil for Automatic.
    public var console: HardwareConsole? {
        switch self {
        case .automatic: nil
        case .gameBoy, .gameBoyPocket, .superGameBoy, .superGameBoy2: .gameBoy
        case .gameBoyColor: .gameBoyColor
        case .gameBoyAdvance, .gameBoyPlayer: .gameBoyAdvance
        }
    }

    /// A Game Boy Advance, alone or in a Game Boy Player, whose darker screen Game Boy Advance
    /// Colors can undo.
    public var isGameBoyAdvance: Bool {
        self == .gameBoyAdvance || self == .gameBoyPlayer
    }

    /// Models whose save states load on one another. A state made on one family doesn't load on
    /// another.
    public var family: HardwareFamily? {
        switch self {
        case .automatic: nil
        case .gameBoy, .gameBoyPocket: .gameBoy
        case .superGameBoy, .superGameBoy2: .superGameBoy
        case .gameBoyColor, .gameBoyAdvance, .gameBoyPlayer: .gameBoyColor
        }
    }
}

/// The consoles the Model picker groups its models under. Save states follow `HardwareFamily`
/// instead: a Super Game Boy is a Game Boy here, but its states don't load on one.
public enum HardwareConsole: CaseIterable, Sendable {
    case gameBoy
    case gameBoyColor
    case gameBoyAdvance

    public var displayName: String {
        switch self {
        case .gameBoy: "Game Boy"
        case .gameBoyColor: "Game Boy Color"
        case .gameBoyAdvance: "Game Boy Advance"
        }
    }

    public var models: [HardwareModel] {
        HardwareModel.allCases.filter { $0.console == self }
    }
}

/// How a game running on a Game Boy Advance or Game Boy Player is colored. Raw values are stored
/// in settings.
public enum AdvanceColors: String, Codable, Sendable, CaseIterable {
    /// Darker, as the Game Boy Advance's screen shows a Game Boy Color game.
    case gameBoyAdvance
    /// As a Game Boy Color's screen shows the same colors. The game still runs on a Game Boy
    /// Advance and can tell.
    case gameBoyColor

    public static let explanation = "A Game Boy Advance's screen is darker than a Game Boy Color's, so games made for it brighten their colors there. As on a Game Boy Color shows the game's colors as a Game Boy Color would, while the game still runs on a Game Boy Advance."

    public var displayName: String {
        switch self {
        case .gameBoyAdvance: "As on a Game Boy Advance"
        case .gameBoyColor: "As on a Game Boy Color"
        }
    }
}

public enum HardwareFamily: Sendable {
    case gameBoy
    case superGameBoy
    case gameBoyColor

    public var models: [HardwareModel] {
        HardwareModel.allCases.filter { $0.family == self }
    }

    /// "Game Boy Color, Game Boy Advance or Game Boy Player".
    public var modelList: String {
        let names = models.map(\.displayName)
        return names.dropLast().joined(separator: ", ") + " or " + names.last!
    }
}
