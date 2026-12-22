import EmulationCore
import EmulatorDomain
import Foundation
import MGBABridge

public enum MGBAAdapterError: Error, Equatable {
    case unsupportedSystem(GameSystem)
    case instanceCreationFailed
    case romLoadFailed
    case romNotLoaded
    case batterySaveFailed
    case stateSaveFailed
    case stateLoadFailed
    case cheatCodeRefused
}

public final class MGBAAdapter: EmulatorCore, CheatCapability, RumbleCapability, TiltCapability, TurnCapability {
    /// The mGBA commit THIRD_PARTY_NOTICES.md records, numbered by its place in mGBA's history.
    public static let coreDescriptor = CoreDescriptor(
        identifier: "mgba", version: "0.11.0-prerelease.9239+ebad43b"
    )
    public let descriptor = MGBAAdapter.coreDescriptor
    public let supportedSystems: Set<GameSystem> = [.gameBoyAdvance]
    /// mGBA's own state version, 11 at this pin.
    public let stateSerializationVersion = "mgba-v11"

    private var instance: OpaquePointer?
    private var cheats: [[String]] = []
    private var cheatsEnabled = true

    public init() {}

    deinit {
        if let instance { MGDestroy(instance) }
    }

    public func loadImage(_ rom: Data, system: GameSystem) throws {
        guard supportedSystems.contains(system) else { throw MGBAAdapterError.unsupportedSystem(system) }
        guard let created = MGCreate() else { throw MGBAAdapterError.instanceCreationFailed }
        let loaded = rom.withUnsafeBytes { bytes in
            MGLoadROM(created, bytes.bindMemory(to: UInt8.self).baseAddress, bytes.count)
        }
        guard loaded else {
            MGDestroy(created)
            throw MGBAAdapterError.romLoadFailed
        }
        if let instance { MGDestroy(instance) }
        instance = created
        try applyCheats(cheats)
    }

    /// Restarts the game, which mGBA needs to read the save's kind and clock.
    public func loadPersistentSave(_ data: Data?) throws {
        let instance = try loadedInstance()
        guard let data, !data.isEmpty else { return }
        let loaded = data.withUnsafeBytes { bytes in
            MGLoadSave(instance, bytes.bindMemory(to: UInt8.self).baseAddress, bytes.count)
        }
        guard loaded else { throw MGBAAdapterError.batterySaveFailed }
    }

    public func persistentSaveData() throws -> Data {
        let instance = try loadedInstance()
        return try Self.copy(size: MGSaveSize(instance), or: .batterySaveFailed) { MGCopySave(instance, $0, $1) }
    }

    public func runFrame(input: EmulatorInputState) throws -> EmulatorVideoFrame {
        let instance = try loadedInstance()
        MGSetInput(instance, MGInputState(
            up: input.up, down: input.down, left: input.left, right: input.right,
            a: input.a, b: input.b, l: input.l, r: input.r, start: input.start, select: input.select
        ))
        let frame = MGRunFrame(instance)
        guard let pixels = frame.pixels else { throw MGBAAdapterError.romNotLoaded }
        let byteCount = Int(frame.width) * Int(frame.height) * MemoryLayout<UInt32>.size
        return EmulatorVideoFrame(
            width: Int(frame.width),
            height: Int(frame.height),
            bgra8888: Data(bytes: pixels, count: byteCount),
            emulatedNanoseconds: frame.emulated_nanoseconds
        )
    }

    public func drainAudio(maxFrames: Int) -> [StereoSample] {
        guard let instance, maxFrames > 0 else { return [] }
        var samples = [MGStereoSample](repeating: MGStereoSample(left: 0, right: 0), count: maxFrames)
        let count = samples.withUnsafeMutableBufferPointer { MGDrainAudio(instance, $0.baseAddress, $0.count) }
        return samples.prefix(count).map { StereoSample(left: $0.left, right: $0.right) }
    }

    public func consumeRumbleAmplitude() -> Double {
        instance.map { MGConsumeRumble($0) } ?? 0
    }

    public var hasTiltSensor: Bool { instance.map { MGHasTiltSensor($0) } ?? false }

    public func setTilt(x: Double, y: Double) {
        // The bridge measures toward the opposite edges.
        if let instance { MGSetTilt(instance, -x, -y) }
    }

    public var hasTurnSensor: Bool { instance.map { MGHasTurnSensor($0) } ?? false }

    public func setTurnRate(_ radiansPerSecond: Double) {
        if let instance { MGSetTurn(instance, radiansPerSecond) }
    }

    /// The gameplay driver applies the speed by pacing frames, so there is nothing to set here.
    public func setSpeed(_ speed: EmulationSpeed) {}

    public func reset() throws {
        MGReset(try loadedInstance())
    }

    public func serializeState() throws -> Data {
        let instance = try loadedInstance()
        let size = MGMakeState(instance)
        guard size > 0 else { throw MGBAAdapterError.stateSaveFailed }
        return try Self.copy(size: size, or: .stateSaveFailed) { MGCopyState(instance, $0, $1) }
    }

    public func deserializeState(_ data: Data) throws {
        let instance = try loadedInstance()
        let loaded = data.withUnsafeBytes { bytes in
            MGLoadState(instance, bytes.bindMemory(to: UInt8.self).baseAddress, bytes.count)
        }
        guard loaded else { throw MGBAAdapterError.stateLoadFailed }
    }

    public func setCheats(_ cheats: [[String]]) throws {
        guard cheats.allSatisfy({ firstUnreadableCode(in: $0) == nil }) else { throw MGBAAdapterError.cheatCodeRefused }
        try applyCheats(cheats)
        self.cheats = cheats
    }

    public func setCheatsEnabled(_ enabled: Bool) {
        guard enabled != cheatsEnabled else { return }
        cheatsEnabled = enabled
        // The core has read these before, so it takes them again.
        try? applyCheats(cheats)
    }

    public func firstUnreadableCode(in codes: [String]) -> Int? {
        let index = Self.withCheats([codes]) { MGCheckCheat($0[0]) }
        return index == codes.count ? nil : index
    }

    private func applyCheats(_ cheats: [[String]]) throws {
        guard let instance else { return }
        let applied = Self.withCheats(cheatsEnabled ? cheats : []) { MGSetCheats(instance, $0.baseAddress, $0.count) }
        guard applied else { throw MGBAAdapterError.cheatCodeRefused }
    }

    private static func withCheats<Result>(
        _ cheats: [[String]], _ body: (UnsafeBufferPointer<MGCheat>) -> Result
    ) -> Result {
        var lists: [UnsafeMutableBufferPointer<UnsafePointer<CChar>?>] = []
        defer {
            for list in lists {
                list.forEach { free(UnsafeMutablePointer(mutating: $0)) }
                list.deallocate()
            }
        }
        let bridged = cheats.map { codes in
            let list = UnsafeMutableBufferPointer<UnsafePointer<CChar>?>.allocate(capacity: codes.count)
            _ = list.initialize(from: codes.map { strdup($0).map { UnsafePointer($0) } })
            lists.append(list)
            return MGCheat(codes: UnsafePointer(list.baseAddress), count: codes.count)
        }
        return bridged.withUnsafeBufferPointer(body)
    }

    /// A byte of the game's memory, for tests.
    func readMemory(_ address: UInt32) -> UInt8? {
        instance.map { MGReadMemory($0, address) }
    }

    private func loadedInstance() throws -> OpaquePointer {
        guard let instance else { throw MGBAAdapterError.romNotLoaded }
        return instance
    }

    private static func copy(
        size: Int, or error: MGBAAdapterError, _ read: (UnsafeMutablePointer<UInt8>?, Int) -> Bool
    ) throws -> Data {
        guard size > 0 else { return Data() }
        var data = Data(count: size)
        let copied = data.withUnsafeMutableBytes { bytes in
            read(bytes.bindMemory(to: UInt8.self).baseAddress, bytes.count)
        }
        guard copied else { throw error }
        return data
    }
}
