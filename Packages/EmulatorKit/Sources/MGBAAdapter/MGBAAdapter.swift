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
}

public final class MGBAAdapter: EmulatorCore {
    /// The mGBA commit THIRD_PARTY_NOTICES.md records, numbered by its place in mGBA's history.
    public static let coreDescriptor = CoreDescriptor(
        identifier: "mgba", version: "0.11.0-prerelease.9239+ebad43b"
    )
    public let descriptor = MGBAAdapter.coreDescriptor
    public let supportedSystems: Set<GameSystem> = [.gameBoyAdvance]
    /// mGBA's own state version, 11 at this pin.
    public let stateSerializationVersion = "mgba-v11"

    private var instance: OpaquePointer?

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
