import EmulationCore
import EmulatorDomain
import Foundation
import MGBABridge
import SameBoyAdapter

public enum MGBAAdapterError: Error, Equatable {
    case unsupportedSystem(GameSystem)
    case instanceCreationFailed
    case romLoadFailed
    case romNotLoaded
    case batterySaveFailed
    case stateSaveFailed
    case stateLoadFailed
    case cheatCodeRefused
    case displaySettingsFailed
    case linkCableFailed
    case unavailableWhileLinked
}

public final class MGBAAdapter: EmulatorCore, RewindCapability, CheatCapability, DisplaySettingsCapability, RumbleCapability, TiltCapability,
    TurnCapability, LightSensorCapability, LinkCableCapability, RemoteLinkCapability {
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
    private var colorCorrection = ColorCorrection.off
    private var sunlight = Sunlight(level: 0)
    private var hasFrame = false
    private weak var linkedConsole: MGBAAdapter?
    private var remotePort: (any RemoteLinkPort)?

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
        hasFrame = false
        try applyColorCorrection(to: created)
        MGSetSunlight(created, UInt32(sunlight.level))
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
        hasFrame = false
    }

    public func persistentSaveData() throws -> Data {
        let instance = try loadedInstance()
        return try Self.copy(size: MGSaveSize(instance), or: .batterySaveFailed) { MGCopySave(instance, $0, $1) }
    }

    public func runFrame(input: EmulatorInputState) throws -> EmulatorVideoFrame {
        let instance = try unlinkedInstance()
        MGSetInput(instance, MGInputState(input))
        let frame = try videoFrame(MGRunFrame(instance))
        hasFrame = true
        return frame
    }

    public var isLinkCableConnected: Bool { instance.map { MGHasCable($0) } ?? false }

    public func connectLinkCable(to other: any EmulatorCore) throws {
        guard let other = other as? MGBAAdapter,
              MGPlugCable(try loadedInstance(), try other.loadedInstance())
        else { throw MGBAAdapterError.linkCableFailed }
        linkedConsole = other
    }

    public func disconnectLinkCable() {
        if let instance { MGUnplugCable(instance) }
    }

    public func runLinkedFrame(input: EmulatorInputState, otherInput: EmulatorInputState) throws -> LinkedVideoFrames {
        let instance = try loadedInstance()
        guard isLinkCableConnected, let other = linkedConsole else { throw MGBAAdapterError.linkCableFailed }
        MGSetInput(instance, MGInputState(input))
        MGSetInput(try other.loadedInstance(), MGInputState(otherInput))
        var frames = [MGFrameView](repeating: MGFrameView(), count: Int(MG_LINKED_CONSOLES))
        guard MGRunLinkedFrames(instance, &frames) else { throw MGBAAdapterError.linkCableFailed }
        hasFrame = true
        other.hasFrame = true
        return LinkedVideoFrames(first: try videoFrame(frames[0]), second: try videoFrame(frames[1]))
    }

    public func connectRemoteCable(player: Int, port: any RemoteLinkPort) throws {
        let instance = try loadedInstance()
        let bridge = MGRemotePort(
            context: Unmanaged.passUnretained(self).toOpaque(),
            started: { context, transfer in
                MGBAAdapter.port(context)?.started(LinkTransfer(transfer)) ?? .max
            },
            next: { context, now, next in
                guard let transfer = MGBAAdapter.port(context)?.nextTransfer(now: now) else { return false }
                next?.pointee = MGRemoteTransfer(value: transfer.value, mode: transfer.mode, time: transfer.time)
                return true
            },
            arrived: { context, value in MGBAAdapter.port(context)?.arrived(answer: value) ?? .max }
        )
        guard MGPlugRemoteCable(instance, Int32(player), bridge) else { throw MGBAAdapterError.linkCableFailed }
        remotePort = port
    }

    private static func port(_ context: UnsafeMutableRawPointer?) -> (any RemoteLinkPort)? {
        context.flatMap { Unmanaged<MGBAAdapter>.fromOpaque($0).takeUnretainedValue().remotePort }
    }

    public func disconnectRemoteCable() {
        if let instance { MGUnplugRemoteCable(instance) }
        remotePort = nil
    }

    public var linkTime: UInt64 { instance.map { MGRemoteTime($0) } ?? 0 }
    public var linkCyclesPerFrame: UInt64 { 280_896 }
    public var linkMode: Int32 { instance.map { MGRemoteMode($0) } ?? -1 }

    public func setOtherLinkMode(_ mode: Int32) {
        if let instance { MGSetOtherRemoteMode(instance, mode) }
    }

    private final class Snapshot: LinkSnapshot {
        let copy: OpaquePointer
        init(_ copy: OpaquePointer) { self.copy = copy }
        deinit { MGFreeSnapshot(copy) }
    }

    public func takeLinkSnapshot(reusing old: (any LinkSnapshot)?) throws -> any LinkSnapshot {
        let instance = try loadedInstance()
        let old = old as? Snapshot
        guard let copy = MGTakeSnapshot(instance, old?.copy) else { throw MGBAAdapterError.stateSaveFailed }
        return old ?? Snapshot(copy)
    }

    public func restoreLinkSnapshot(_ snapshot: any LinkSnapshot) throws {
        guard let snapshot = snapshot as? Snapshot, MGRestoreSnapshot(try loadedInstance(), snapshot.copy) else {
            throw MGBAAdapterError.stateLoadFailed
        }
    }

    /// A Game Boy's palette and a Game Boy Color's look don't apply to a Game Boy Advance game.
    public func setDisplaySettings(
        colorCorrection: ColorCorrection,
        dmgPalette: ScreenPalette,
        advanceColors: AdvanceColors
    ) throws -> EmulatorVideoFrame? {
        let changed = colorCorrection != self.colorCorrection
        self.colorCorrection = colorCorrection
        guard let instance else { return nil }
        if changed { try applyColorCorrection(to: instance) }
        return hasFrame ? try pictureOfLoadedState() : nil
    }

    public func pictureOfLoadedState() throws -> EmulatorVideoFrame {
        var frame = MGFrameView()
        guard MGRefreshFrame(try loadedInstance(), &frame) else { throw MGBAAdapterError.displaySettingsFailed }
        return try videoFrame(frame)
    }

    private func applyColorCorrection(to instance: OpaquePointer) throws {
        let table = AdvanceColorTable.colors(for: colorCorrection)
        guard table != nil || colorCorrection == .off, MGSetColorTable(instance, table) else {
            throw MGBAAdapterError.displaySettingsFailed
        }
    }

    private func videoFrame(_ frame: MGFrameView) throws -> EmulatorVideoFrame {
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

    public var hasLightSensor: Bool { instance.map { MGHasLightSensor($0) } ?? false }

    public func setSunlight(_ sunlight: Sunlight) {
        self.sunlight = sunlight
        if let instance { MGSetSunlight(instance, UInt32(sunlight.level)) }
    }

    /// The gameplay driver applies the speed by pacing frames, so there is nothing to set here.
    public func setSpeed(_ speed: EmulationSpeed) {}

    public func reset() throws {
        MGReset(try loadedInstance())
        hasFrame = false
    }

    public func serializeState() throws -> Data {
        let instance = try unlinkedInstance()
        let size = MGMakeState(instance)
        guard size > 0 else { throw MGBAAdapterError.stateSaveFailed }
        return try Self.copy(size: size, or: .stateSaveFailed) { MGCopyState(instance, $0, $1) }
    }

    public func deserializeState(_ data: Data) throws {
        let instance = try unlinkedInstance()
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

    private func unlinkedInstance() throws -> OpaquePointer {
        guard !isLinkCableConnected else { throw MGBAAdapterError.unavailableWhileLinked }
        return try loadedInstance()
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

extension LinkTransfer {
    fileprivate init(_ transfer: MGRemoteTransfer) {
        self.init(value: transfer.value, mode: transfer.mode, time: transfer.time)
    }
}

extension MGInputState {
    fileprivate init(_ input: EmulatorInputState) {
        self.init(
            up: input.up, down: input.down, left: input.left, right: input.right,
            a: input.a, b: input.b, l: input.l, r: input.r, start: input.start, select: input.select
        )
    }
}
