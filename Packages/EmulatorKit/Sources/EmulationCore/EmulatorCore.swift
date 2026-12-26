import EmulatorDomain
import Foundation

public protocol EmulatorCore: AnyObject {
    var descriptor: CoreDescriptor { get }
    /// Earlier versions this core replaces with the same behavior for saves and the same state
    /// format: Builds pinned to them run on it, and their states load.
    var replacedDescriptors: Set<CoreDescriptor> { get }
    var supportedSystems: Set<GameSystem> { get }
    var stateSerializationVersion: String { get }

    func loadImage(_ rom: Data, system: GameSystem) throws
    func loadPersistentSave(_ data: Data?) throws
    func persistentSaveData() throws -> Data

    func runFrame(input: EmulatorInputState) throws -> EmulatorVideoFrame
    func drainAudio(maxFrames: Int) -> [StereoSample]

    func setSpeed(_ speed: EmulationSpeed)
    func reset() throws

    func serializeState() throws -> Data
    func deserializeState(_ data: Data) throws
}

public protocol RumbleCapability: AnyObject {
    func consumeRumbleAmplitude() -> Double
}

public protocol ControllerColorsCapability: AnyObject {
    /// The colors the game last gave the on-screen controller, or nil when it hasn't.
    var controllerColors: ControllerColors? { get }
}

public protocol DisplaySettingsCapability: AnyObject {
    /// Applies the display settings and returns a refreshed picture without advancing gameplay.
    /// Before the first frame, there is no picture to refresh.
    func setDisplaySettings(
        colorCorrection: ColorCorrection,
        dmgPalette: ScreenPalette,
        advanceColors: AdvanceColors
    ) throws -> EmulatorVideoFrame?
}

/// A core that can start a freshly loaded image past its boot animation.
public protocol BootSkippingCapability: AnyObject {
    /// Runs the boot sequence to its hand-off without presenting it. Returns false if the boot
    /// sequence did not finish, in which case the game continues from wherever it stopped.
    @discardableResult
    func skipBootAnimation() throws -> Bool
}

/// A core that can run a game on hardware other than its system's own.
public protocol ButtonBounceCapability: AnyObject {
    /// Whether a button chatters briefly after each press and release, as the hardware's contacts
    /// do. Takes effect on the next button change and lasts through resets and state loads.
    func setButtonBounce(_ enabled: Bool)
}

/// A core whose battery save holds more than the game writes, such as a cartridge clock that moves
/// on its own, and can tell a save the game changed from one that only aged. A core without it is
/// compared byte for byte.
public protocol PersistentSaveComparing: AnyObject {
    /// Whether `new` holds anything the game wrote since `old` was read.
    func persistentSaveChanged(from old: Data, to new: Data) -> Bool
}

/// A core whose sound output can pass through the hardware's output filter.
public protocol AudioFilterCapability: AnyObject {
    /// Takes effect on the next sample and lasts through resets, state loads and model changes.
    func setAudioFilter(_ filter: AudioFilter)
}

/// A core that can draw the border a Super Game Boy puts around the picture.
public protocol SuperGameBoyBorderCapability: AnyObject {
    /// Whether frames come with their border (`EmulatorVideoFrame.bordered`), on the models that
    /// play on a television. Takes effect on the next frame and lasts through image loads, resets,
    /// state loads and model changes. A game that has no border, or hasn't sent one, plays without.
    func setSuperGameBoyBorder(_ enabled: Bool)
}

public protocol HardwareModelCapability: AnyObject {
    /// The model the next image loads on, and with an image loaded, the model it switches to: the
    /// game starts again from its boot on the new hardware, keeping its battery save, cheats and
    /// display settings. If the switch fails, the game keeps running as it was.
    func setHardwareModel(_ model: HardwareModel) throws
    /// The hardware the loaded game runs on, never Automatic, or nil with no image loaded.
    var runningModel: HardwareModel? { get }
    /// The family of the hardware a state from this core was made on, or nil when it doesn't say.
    func hardwareFamily(ofState state: Data) -> HardwareFamily?
    /// The model a state from this core was made on, or nil when it doesn't say. Where the state
    /// can't tell two models apart, it names the first of them in `HardwareModel.allCases`.
    func hardwareModel(ofState state: Data) -> HardwareModel?
}

/// A save state made on hardware of another family than the game runs on, which won't load until
/// the game runs on that family again.
public struct StateNeedsOtherHardware: Error, Equatable, LocalizedError {
    public let family: HardwareFamily

    public init(family: HardwareFamily) {
        self.family = family
    }

    public var errorDescription: String? {
        "It was made on a \(family.modelList). Set Model to one of those to load it."
    }
}

public protocol EmulatorCoreFactory: Sendable {
    var descriptor: CoreDescriptor { get }
    /// Earlier versions whose pinned Builds this factory's core runs; see `EmulatorCore`.
    var replacedDescriptors: Set<CoreDescriptor> { get }
    var supportedSystems: Set<GameSystem> { get }
    func makeCore() throws -> any EmulatorCore
}

extension EmulatorCore {
    public var replacedDescriptors: Set<CoreDescriptor> { [] }

    /// Whether a state or pin made with `other` belongs to this core.
    public func serves(_ other: CoreDescriptor) -> Bool {
        other == descriptor || replacedDescriptors.contains(other)
    }
}

extension EmulatorCoreFactory {
    public var replacedDescriptors: Set<CoreDescriptor> { [] }
}
