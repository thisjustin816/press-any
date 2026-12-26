import EmulationCore
import EmulatorDomain
import Foundation

// Test doubles for the core boundary. This target is never linked into the app.

public enum FakeEmulatorCoreError: Error {
    case unsupportedSystem(GameSystem)
    case romNotLoaded
    case stateLoadFailedPartway
    case cheatCodeRefused
    case linkCableFailed
}

public struct FakeCoreFactory: EmulatorCoreFactory {
    public let descriptor: CoreDescriptor
    public let replacedDescriptors: Set<CoreDescriptor>
    public let supportedSystems: Set<GameSystem>
    /// A save the game writes when it reaches this frame, as a game does at its first boot.
    public let batteryWrittenAtFrame: (frame: UInt64, data: Data)?

    public init(
        descriptor: CoreDescriptor,
        replacedDescriptors: Set<CoreDescriptor> = [],
        supportedSystems: Set<GameSystem> = [.gameBoy, .gameBoyColor],
        batteryWrittenAtFrame: (frame: UInt64, data: Data)? = nil
    ) {
        self.descriptor = descriptor
        self.replacedDescriptors = replacedDescriptors
        self.supportedSystems = supportedSystems
        self.batteryWrittenAtFrame = batteryWrittenAtFrame
    }

    public func makeCore() throws -> any EmulatorCore {
        let core = FakeEmulatorCore(descriptor: descriptor, replacedDescriptors: replacedDescriptors, supportedSystems: supportedSystems)
        core.batteryWrittenAtFrame = batteryWrittenAtFrame
        return core
    }
}

public final class FakeEmulatorCore: EmulatorCore, RewindCapability, BootSkippingCapability, CheatCapability, HardwareModelCapability, ButtonBounceCapability, AudioFilterCapability, SuperGameBoyBorderCapability, PersistentSaveComparing, CameraCapability, PrinterCapability, LinkCableCapability,
    RemoteLinkCapability {
    public let descriptor: CoreDescriptor
    public let replacedDescriptors: Set<CoreDescriptor>
    public let supportedSystems: Set<GameSystem>
    public let stateSerializationVersion = "fake-json-v1"
    public private(set) var hardwareModel: HardwareModel = .automatic
    /// Each model asked for, in order, including ones that change nothing.
    public private(set) var hardwareModelRequests: [HardwareModel] = []

    /// See `FakeCoreFactory`.
    public var batteryWrittenAtFrame: (frame: UInt64, data: Data)?
    /// Every frame run since the image loaded, for a test that counts them.
    public var framesRun: UInt64 { frameCounter }

    private var loadedSystem: GameSystem?
    private var loadedImage: Data?
    private var battery = Data()
    private var frameCounter: UInt64 = 0
    private var pendingAudio = [StereoSample]()
    private var speed: EmulationSpeed = .normal
    public private(set) var bootAnimationSkips = 0
    public private(set) var cheatCodes: [String] = []
    public private(set) var cheatsEnabled = true
    /// The frames run since the image loaded at each change to the codes or their switch.
    public private(set) var framesRunAtCheatChanges: [UInt64] = []
    /// Makes the next state load write the state's cartridge RAM and then fail, as SameBoy does
    /// with a state that ends early.
    public var failsNextStateLoadPartway = false
    public private(set) var printerConnected = false
    public var printerOutput: [PrinterOutput] = []
    public var printerActivity = PrinterActivity.idle
    public func setPrinterConnected(_ connected: Bool) { printerConnected = connected }
    public func drainPrinterOutput() throws -> [PrinterOutput] {
        defer { printerOutput.removeAll() }
        return printerOutput
    }
    public private(set) weak var linkedCore: FakeEmulatorCore?
    /// The buttons of the last frame run.
    public private(set) var lastInput = EmulatorInputState()
    public var isLinkCableConnected: Bool { linkedCore != nil }

    public func connectLinkCable(to other: any EmulatorCore) throws {
        guard let other = other as? FakeEmulatorCore, other !== self, !isLinkCableConnected, !other.isLinkCableConnected else {
            throw FakeEmulatorCoreError.linkCableFailed
        }
        linkedCore = other
        other.linkedCore = self
    }

    public func disconnectLinkCable() {
        linkedCore?.linkedCore = nil
        linkedCore = nil
    }

    public func runLinkedFrame(input: EmulatorInputState, otherInput: EmulatorInputState) throws -> LinkedVideoFrames {
        guard let linkedCore else { throw FakeEmulatorCoreError.linkCableFailed }
        return LinkedVideoFrames(first: try runFrame(input: input), second: try linkedCore.runFrame(input: otherInput))
    }

    /// A cable to another device, over which this game sends nothing.
    public private(set) var hasRemoteCable = false
    public let linkCyclesPerFrame: UInt64 = 1000
    public var linkTime: UInt64 { frameCounter * linkCyclesPerFrame }
    public let linkMode: Int32 = 0

    public func connectRemoteCable(player: Int, port: any RemoteLinkPort) throws {
        guard !hasRemoteCable, !isLinkCableConnected else { throw FakeEmulatorCoreError.linkCableFailed }
        hasRemoteCable = true
    }

    public func disconnectRemoteCable() { hasRemoteCable = false }
    public func setOtherLinkMode(_ mode: Int32) {}

    private final class Snapshot: LinkSnapshot {
        let frameCounter: UInt64
        let battery: Data
        init(frameCounter: UInt64, battery: Data) {
            self.frameCounter = frameCounter
            self.battery = battery
        }
    }

    public func takeLinkSnapshot(reusing old: (any LinkSnapshot)?) throws -> any LinkSnapshot {
        Snapshot(frameCounter: frameCounter, battery: battery)
    }

    public func restoreLinkSnapshot(_ snapshot: any LinkSnapshot) throws {
        guard let snapshot = snapshot as? Snapshot else { throw FakeEmulatorCoreError.linkCableFailed }
        frameCounter = snapshot.frameCounter
        battery = snapshot.battery
    }

    public var hasCamera = false
    public private(set) var cameraFrame: CameraFrame?

    public func setCameraFrame(_ frame: CameraFrame?) { cameraFrame = frame }

    public init(
        descriptor: CoreDescriptor = .init(identifier: "fake", version: "1.0.0"),
        replacedDescriptors: Set<CoreDescriptor> = [],
        supportedSystems: Set<GameSystem> = [.gameBoy, .gameBoyColor]
    ) {
        self.descriptor = descriptor
        self.replacedDescriptors = replacedDescriptors
        self.supportedSystems = supportedSystems
    }

    public func loadImage(_ rom: Data, system: GameSystem) throws {
        guard supportedSystems.contains(system) else {
            throw FakeEmulatorCoreError.unsupportedSystem(system)
        }
        loadedSystem = system
        loadedImage = rom
        frameCounter = 0
        pendingAudio.removeAll(keepingCapacity: true)
    }

    public func loadPersistentSave(_ data: Data?) throws {
        battery = data ?? Data()
    }

    public func persistentSaveData() throws -> Data {
        battery
    }

    /// Stands in for the game writing its cartridge RAM.
    public func writeBattery(_ data: Data) {
        battery = data
    }

    /// How the core tells a changed save from one that only aged; unset compares bytes.
    public var saveChanged: ((Data, Data) -> Bool)?

    public func persistentSaveChanged(from old: Data, to new: Data) -> Bool {
        saveChanged?(old, new) ?? (old != new)
    }

    public func runFrame(input: EmulatorInputState) throws -> EmulatorVideoFrame {
        guard loadedSystem != nil else { throw FakeEmulatorCoreError.romNotLoaded }
        frameCounter &+= 1
        lastInput = input
        if let write = batteryWrittenAtFrame, frameCounter == write.frame { battery = write.data }

        let sampleValue = Int16(truncatingIfNeeded: frameCounter)
        pendingAudio.append(StereoSample(left: sampleValue, right: -sampleValue))
        return picture(input: input, lasting: 16_742_706)
    }

    public func pictureOfLoadedState() throws -> EmulatorVideoFrame {
        picture(input: .init(), lasting: 0)
    }

    /// The first pixel's blue is the frame count.
    private func picture(input: EmulatorInputState, lasting nanoseconds: UInt64) -> EmulatorVideoFrame {
        let width = 160
        let height = 144
        var pixels = Data(repeating: 0, count: width * height * 4)
        pixels[0] = UInt8(truncatingIfNeeded: frameCounter)
        pixels[1] = input.a ? 0xff : 0
        pixels[2] = input.b ? 0xff : 0
        pixels[3] = 0xff

        return EmulatorVideoFrame(
            width: width,
            height: height,
            bgra8888: pixels,
            emulatedNanoseconds: nanoseconds
        )
    }

    /// The largest `maxFrames` ever asked for. A real core sizes a buffer from it.
    public private(set) var largestAudioDrainRequest = 0

    public func drainAudio(maxFrames: Int) -> [StereoSample] {
        largestAudioDrainRequest = max(largestAudioDrainRequest, maxFrames)
        guard maxFrames > 0, !pendingAudio.isEmpty else { return [] }
        let count = min(maxFrames, pendingAudio.count)
        let drained = Array(pendingAudio.prefix(count))
        pendingAudio.removeFirst(count)
        return drained
    }

    public func setSpeed(_ speed: EmulationSpeed) {
        self.speed = speed
    }

    public func reset() throws {
        guard loadedSystem != nil else { throw FakeEmulatorCoreError.romNotLoaded }
        frameCounter = 0
        pendingAudio.removeAll(keepingCapacity: true)
    }

    public func serializeState() throws -> Data {
        // JSONEncoder doesn't promise a key order, so two encodes of one state could differ.
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return try encoder.encode(SerializedState(
            frameCounter: frameCounter, battery: battery, system: loadedSystem, hardwareModel: runningModel
        ))
    }

    public func deserializeState(_ data: Data) throws {
        let state = try JSONDecoder().decode(SerializedState.self, from: data)
        // As SameBoy does, a state from another hardware family is refused before anything loads.
        if let made = state.hardwareModel?.family, let running = runningModel?.family, made != running {
            throw StateNeedsOtherHardware(family: made)
        }
        if failsNextStateLoadPartway {
            failsNextStateLoadPartway = false
            battery = state.battery
            throw FakeEmulatorCoreError.stateLoadFailedPartway
        }
        frameCounter = state.frameCounter
        battery = state.battery
        loadedSystem = state.system
        pendingAudio.removeAll(keepingCapacity: true)
    }

    public func setCheats(_ cheats: [[String]]) throws {
        try setCheatCodes(cheats.flatMap { $0 })
    }

    public func firstUnreadableCode(in codes: [String]) -> Int? {
        codes.firstIndex { !isValidCheatCode($0) }
    }

    public func setCheatCodes(_ codes: [String]) throws {
        guard codes.allSatisfy(isValidCheatCode) else { throw FakeEmulatorCoreError.cheatCodeRefused }
        cheatCodes = codes
        framesRunAtCheatChanges.append(frameCounter)
    }

    public func setCheatsEnabled(_ enabled: Bool) {
        cheatsEnabled = enabled
        framesRunAtCheatChanges.append(frameCounter)
    }

    /// Reads any code of hex digits and dashes.
    public func isValidCheatCode(_ code: String) -> Bool {
        !code.isEmpty && code.allSatisfy { $0.isHexDigit || $0 == "-" }
    }

    @discardableResult
    public func skipBootAnimation() throws -> Bool {
        guard loadedSystem != nil else { throw FakeEmulatorCoreError.romNotLoaded }
        bootAnimationSkips += 1
        return true
    }

    public private(set) var buttonBounce = true

    public func setButtonBounce(_ enabled: Bool) { buttonBounce = enabled }

    public private(set) var audioFilter = AudioFilter.accurate

    public func setAudioFilter(_ filter: AudioFilter) { audioFilter = filter }

    public private(set) var superGameBoyBorder = false

    public func setSuperGameBoyBorder(_ enabled: Bool) { superGameBoyBorder = enabled }

    public func setHardwareModel(_ model: HardwareModel) throws {
        hardwareModelRequests.append(model)
        hardwareModel = model
    }

    /// The hardware the loaded game runs on.
    public var runningModel: HardwareModel? {
        guard let loadedSystem, let loadedImage else { return nil }
        return hardwareModel.resolved(forImage: loadedImage, system: loadedSystem)
    }

    public func hardwareFamily(ofState state: Data) -> HardwareFamily? {
        hardwareModel(ofState: state)?.family
    }

    public func hardwareModel(ofState state: Data) -> HardwareModel? {
        (try? JSONDecoder().decode(SerializedState.self, from: state))?.hardwareModel
    }

    public var configuredSpeed: EmulationSpeed {
        speed
    }
}

private struct SerializedState: Codable {
    let frameCounter: UInt64
    let battery: Data
    let system: GameSystem?
    var hardwareModel: HardwareModel?
}
