import EmulationCore
import EmulatorDomain
import Foundation
import SameBoyBridge

public enum SameBoyAdapterError: Error, Equatable {
    case unsupportedSystem(GameSystem)
    case instanceCreationFailed
    case bootROMUnavailable(String)
    case bootROMLoadFailed
    case romLoadFailed
    case romNotLoaded
    case batterySaveFailed
    case stateSaveFailed
    case stateLoadFailed
    case frameRefreshFailed
    case printerQueueOverflow
    case cheatCodeRefused
    case knockAnswerRefused
    case linkCableFailed
    case unavailableWhileLinked
}

public final class SameBoyAdapter: EmulatorCore, RewindCapability, RumbleCapability, BootSkippingCapability, DisplaySettingsCapability, ButtonBounceCapability, AudioFilterCapability, PersistentSaveComparing,
    CheatCapability, HardwareModelCapability, CameraCapability, PrinterCapability, TiltCapability,
    LinkCableCapability, RemoteLightCapability, SuperGameBoyBorderCapability, ControllerColorsCapability {
    /// SameBoy at the `v1.0.5` release tag THIRD_PARTY_NOTICES.md records.
    public static let coreDescriptor = CoreDescriptor(identifier: "sameboy", version: "1.0.5")
    /// States from earlier pins load with the same registers and memory, so their Builds and states
    /// move to this one. "1.0.4" and "1.0.5-prerelease.53+19a7b14" are the previous pin, master
    /// commit `19a7b14`, under the two labels it shipped with.
    public static let replacedCoreDescriptors: Set<CoreDescriptor> = [
        CoreDescriptor(identifier: "sameboy", version: "1.0.3"),
        CoreDescriptor(identifier: "sameboy", version: "1.0.4"),
        CoreDescriptor(identifier: "sameboy", version: "1.0.5-prerelease.53+19a7b14"),
    ]
    public let descriptor = SameBoyAdapter.coreDescriptor
    public let replacedDescriptors = SameBoyAdapter.replacedCoreDescriptors
    public let supportedSystems: Set<GameSystem> = [.gameBoy, .gameBoyColor]
    public let stateSerializationVersion = "sameboy-bess-v1"

    private var instance: OpaquePointer?
    private var loadedSystem: GameSystem?
    /// Kept so a model change can load the game again on the new hardware.
    private var loadedImage: Data?
    private var hasFrame = false
    private weak var linkedConsole: SameBoyAdapter?
    private var isFirstLinkedConsole = false
    private var remotePort: (any RemoteLinkPort)?
    private var lightPort: (any RemoteLightPort)?
    public private(set) var hardwareModel: HardwareModel = .automatic
    /// The hardware the loaded game runs on.
    public private(set) var runningModel: HardwareModel?
    public private(set) var colorCorrection: ColorCorrection = .defaultValue
    public private(set) var dmgPalette: ScreenPalette = .defaultValue
    public private(set) var advanceColors: AdvanceColors = .gameBoyAdvance
    public private(set) var cheatCodes: [String] = []
    public private(set) var cheatsEnabled = true

    private let knockAnswer: KnockAnswer?

    /// `knockAnswer` is what a game that asks what it's running on is told.
    public init(knockAnswer: KnockAnswer? = nil) {
        self.knockAnswer = knockAnswer
    }

    public private(set) var printerConnected = false
    public private(set) var buttonBounce = true

    public func setButtonBounce(_ enabled: Bool) {
        buttonBounce = enabled
        if let instance { SBSetJoypadBouncing(instance, enabled) }
    }

    public private(set) var audioFilter = AudioFilter.accurate

    public func setAudioFilter(_ filter: AudioFilter) {
        audioFilter = filter
        if let instance { SBSetHighpassFilter(instance, Self.highpassFilter(filter)) }
    }

    public private(set) var superGameBoyBorder = false
    /// The border the loaded game sends a Super Game Boy, for a Game Boy Player.
    private var borderCapture: SuperGameBoyBorderCapture?
    /// The instance is a Game Boy Player that hasn't been given its game's border.
    private var awaitsBorder = false

    public func setSuperGameBoyBorder(_ enabled: Bool) {
        superGameBoyBorder = enabled
        if let instance, let runningModel { applyBorder(to: instance, model: runningModel) }
    }

    /// Shows the border on the television models. A game sends one only to a Super Game Boy, so for
    /// a Game Boy Player a hidden one runs it in the background, and the border shows once it's found.
    private func applyBorder(to instance: OpaquePointer, model: HardwareModel) {
        let shows = superGameBoyBorder && [.superGameBoy, .superGameBoy2, .gameBoyPlayer].contains(model)
        SBSetBorderShown(instance, shows)
        awaitsBorder = shows && model == .gameBoyPlayer
        guard awaitsBorder else { return }
        if borderCapture == nil, let loadedImage, CartridgeHints(image: loadedImage)?.supportsSuperGameBoy == true,
           let bootROM = try? Self.loadBootROM(for: .superGameBoy2) {
            borderCapture = SuperGameBoyBorderCapture(image: loadedImage, bootROM: bootROM)
        }
        takeCapturedBorder()
    }

    private func takeCapturedBorder() {
        guard awaitsBorder, let instance, let border = borderCapture?.foundBorder else { return }
        border.withUnsafeBytes { SBSetCapturedBorder(instance, $0.bindMemory(to: UInt8.self).baseAddress) }
        awaitsBorder = false
    }

    /// Waits until the hidden Super Game Boy has finished, for tests.
    func waitForBorderCapture() { borderCapture?.wait() }

    private static func highpassFilter(_ filter: AudioFilter) -> SBHighpassFilter {
        switch filter {
        case .off: SB_HIGHPASS_OFF
        case .accurate: SB_HIGHPASS_ACCURATE
        }
    }

    public func setPrinterConnected(_ connected: Bool) {
        guard printerConnected != connected else { return }
        printerConnected = connected
        if let instance { SBSetPrinterConnected(instance, connected) }
    }

    public var printerActivity: PrinterActivity {
        guard let instance else { return .idle }
        switch SBGetPrinterActivity(instance) {
        case SB_PRINTER_RECEIVING: return .receiving
        case SB_PRINTER_PRINTING: return .printing
        default: return .idle
        }
    }

    public func drainPrinterEvents() -> [PrinterEvent] {
        guard let instance else { return [] }
        var result: [PrinterEvent] = []
        var event = SBPrinterEvent()
        while SBPopPrinterEvent(instance, &event) {
            guard let kind = PrinterEvent.Kind(rawValue: event.kind) else { continue }
            result.append(PrinterEvent(
                time: event.seconds, kind: kind, command: event.command, compressed: event.compression != 0,
                length: Int(event.length), status: event.status, checksumMatched: event.checksum_ok,
                ignoredWhilePrinting: event.ignored
            ))
        }
        return result
    }

    public func drainPrinterOutput() throws -> [PrinterOutput] {
        guard let instance else { return [] }
        if SBConsumePrinterOverflow(instance) { throw SameBoyAdapterError.printerQueueOverflow }
        var result: [PrinterOutput] = []
        var output = SBPrinterOutput()
        while SBPopPrinterOutput(instance, &output) {
            let count = Int(output.height) * PrinterOutput.width
            guard let pixels = output.luminance else { continue }
            let luminance = Data(bytes: pixels, count: count)
            result.append(try PrinterOutput(
                height: Int(output.height), luminance: luminance,
                topMargin: Int(output.top_margin), bottomMargin: Int(output.bottom_margin), exposure: output.exposure,
                followsCopy: output.follows_copy
            ))
        }
        return result
    }

    public var hasTiltSensor: Bool {
        guard let instance else { return false }
        return SBHasAccelerometer(instance)
    }

    public func setTilt(x: Double, y: Double) {
        guard let instance else { return }
        SBSetAccelerometer(instance, x, y)
    }

    public var hasCamera: Bool {
        guard let instance, loadedImage != nil else { return false }
        return SBHasCamera(instance)
    }

    public func setCameraFrame(_ frame: CameraFrame?) {
        guard let instance else { return }
        if let frame {
            frame.rgb888.withUnsafeBytes { bytes in
                _ = SBSetCameraRGBFrame(instance, bytes.bindMemory(to: UInt8.self).baseAddress, bytes.count)
            }
        } else {
            _ = SBSetCameraFrame(instance, nil, 0)
        }
    }

    deinit {
        if let instance {
            SBDestroy(instance)
        }
    }

    public func loadImage(_ rom: Data, system: GameSystem) throws {
        guard supportedSystems.contains(system) else {
            throw SameBoyAdapterError.unsupportedSystem(system)
        }
        let model = hardwareModel.resolved(forImage: rom, system: system)
        let created = try makeInstance(rom, model: model)
        if let instance { SBDestroy(instance) }
        instance = created
        hasFrame = false
        loadedSystem = system
        if rom != loadedImage { borderCapture = nil }
        loadedImage = rom
        runningModel = model
        applyBorder(to: created, model: model)
    }

    public func setHardwareModel(_ model: HardwareModel) throws {
        guard model != hardwareModel else { return }
        guard let instance, let rom = loadedImage, let system = loadedSystem,
              model.resolved(forImage: rom, system: system) != runningModel else {
            hardwareModel = model
            return
        }
        let battery = try persistentSaveData()
        let resolved = model.resolved(forImage: rom, system: system)
        let created = try makeInstance(rom, model: resolved)
        battery.withUnsafeBytes { bytes in
            SBLoadBattery(created, bytes.bindMemory(to: UInt8.self).baseAddress, bytes.count)
        }
        let cable = isLinkCableConnected ? linkedConsole : nil
        SBDestroy(instance)
        self.instance = created
        hasFrame = false
        hardwareModel = model
        runningModel = resolved
        applyBorder(to: created, model: resolved)
        if let cable {
            // The cable went with the old hardware.
            try isFirstLinkedConsole ? connectLinkCable(to: cable) : cable.connectLinkCable(to: self)
        }
    }

    /// A new instance of `model` with the boot ROM, the image, the display settings and the cheats.
    /// The current instance is left alone, so a failure keeps the game that's running.
    private func makeInstance(_ rom: Data, model: HardwareModel) throws -> OpaquePointer {
        guard let created = SBCreate(Self.bridgeModel(model)) else {
            throw SameBoyAdapterError.instanceCreationFailed
        }
        do {
            let bootROM = try Self.loadBootROM(for: model)
            let bootLoaded = bootROM.withUnsafeBytes { bytes in
                SBLoadBootROM(created, bytes.bindMemory(to: UInt8.self).baseAddress, bytes.count)
            }
            guard bootLoaded else { throw SameBoyAdapterError.bootROMLoadFailed }

            let romLoaded = rom.withUnsafeBytes { bytes in
                SBLoadROM(created, bytes.bindMemory(to: UInt8.self).baseAddress, bytes.count)
            }
            guard romLoaded else { throw SameBoyAdapterError.romLoadFailed }
            applyDisplaySettings(to: created)
            // Every code was read when it was set, so a new instance reads them too.
            _ = Self.setCheats(cheatCodes, on: created)
            SBSetCheatsEnabled(created, cheatsEnabled)
            SBSetPrinterConnected(created, printerConnected)
            SBSetJoypadBouncing(created, buttonBounce)
            SBSetHighpassFilter(created, Self.highpassFilter(audioFilter))
            if let knockAnswer {
                let accepted = knockAnswer.bytes.withUnsafeBufferPointer { SBSetKnockAnswer(created, $0.baseAddress, $0.count) }
                guard accepted else { throw SameBoyAdapterError.knockAnswerRefused }
            }
            return created
        } catch {
            SBDestroy(created)
            throw error
        }
    }

    private static func bridgeModel(_ model: HardwareModel) -> SBModel {
        switch model {
        case .gameBoy: SB_MODEL_DMG
        case .automatic, .gameBoyPocket: SB_MODEL_MGB
        case .superGameBoy: SB_MODEL_SGB
        case .superGameBoy2: SB_MODEL_SGB2
        case .gameBoyColor: SB_MODEL_CGB
        case .gameBoyAdvance: SB_MODEL_AGB
        case .gameBoyPlayer: SB_MODEL_GBP
        }
    }

    public func loadPersistentSave(_ data: Data?) throws {
        guard let instance else { throw SameBoyAdapterError.romNotLoaded }
        guard let data, !data.isEmpty else { return }
        data.withUnsafeBytes { bytes in
            SBLoadBattery(instance, bytes.bindMemory(to: UInt8.self).baseAddress, bytes.count)
        }
    }

    /// An MBC3 cartridge's clock follows its RAM in the save and moves on every read, so a save whose
    /// RAM is the same and whose clock only moved with the time between the reads hasn't changed.
    public func persistentSaveChanged(from old: Data, to new: Data) -> Bool {
        guard old != new else { return false }
        guard hasCartridgeClock, old.count == new.count,
              let before = MBC3ClockTrailer(endOf: old), let after = MBC3ClockTrailer(endOf: new) else { return true }
        let ram = old.count - MBC3ClockTrailer.byteCount
        return old.prefix(ram) != new.prefix(ram) || !before.onlyAged(into: after)
    }

    /// MBC3+TIMER+BATTERY and MBC3+TIMER+RAM+BATTERY.
    private var hasCartridgeClock: Bool {
        guard let image = loadedImage, image.count > 0x147 else { return false }
        return [0x0f, 0x10].contains(image[image.startIndex + 0x147])
    }

    public func persistentSaveData() throws -> Data {
        guard let instance else { throw SameBoyAdapterError.romNotLoaded }
        let size = Int(SBBatterySize(instance))
        guard size > 0 else { return Data() }
        var data = Data(count: size)
        let saved = data.withUnsafeMutableBytes { bytes in
            SBSaveBattery(instance, bytes.bindMemory(to: UInt8.self).baseAddress, bytes.count)
        }
        guard saved else { throw SameBoyAdapterError.batterySaveFailed }
        return data
    }

    public func runFrame(input: EmulatorInputState) throws -> EmulatorVideoFrame {
        let instance = try unlinkedInstance()
        takeCapturedBorder()
        SBSetInput(instance, SBInputState(input))
        hasFrame = true
        return try videoFrame(SBRunFrame(instance))
    }

    public var isLinkCableConnected: Bool { instance.map { SBHasCable($0) } ?? false }

    public func connectLinkCable(to other: any EmulatorCore) throws {
        guard let other = other as? SameBoyAdapter, let instance, let otherInstance = other.instance,
              SBPlugCable(instance, otherInstance)
        else { throw SameBoyAdapterError.linkCableFailed }
        linkedConsole = other
        isFirstLinkedConsole = true
        other.linkedConsole = self
        other.isFirstLinkedConsole = false
    }

    public func disconnectLinkCable() {
        if let instance { SBUnplugCable(instance) }
    }

    public func runLinkedFrame(input: EmulatorInputState, otherInput: EmulatorInputState) throws -> LinkedVideoFrames {
        guard let instance, isLinkCableConnected, let other = linkedConsole, let otherInstance = other.instance else {
            throw SameBoyAdapterError.linkCableFailed
        }
        takeCapturedBorder()
        other.takeCapturedBorder()
        SBSetInput(instance, SBInputState(input))
        SBSetInput(otherInstance, SBInputState(otherInput))
        var frames = [SBFrameView](repeating: SBFrameView(), count: Int(SB_LINKED_CONSOLES))
        guard SBRunLinkedFrames(instance, &frames) else { throw SameBoyAdapterError.linkCableFailed }
        hasFrame = true
        other.hasFrame = true
        return LinkedVideoFrames(first: try videoFrame(frames[0]), second: try videoFrame(frames[1]))
    }

    public func connectRemoteCable(player: Int, port: any RemoteLinkPort) throws {
        let bridge = SBRemotePort(
            context: Unmanaged.passUnretained(self).toOpaque(),
            started: { context, transfer in
                let transfer = LinkTransfer(value: UInt32(transfer.value), mode: 0, time: transfer.time)
                return UInt8(truncatingIfNeeded: SameBoyAdapter.port(context)?.started(transfer) ?? .max)
            },
            next: { context, now, time in
                guard let transfer = SameBoyAdapter.port(context)?.nextTransfer(now: now) else { return false }
                time?.pointee = transfer.time
                return true
            },
            arrived: { context, value in
                UInt8(truncatingIfNeeded: SameBoyAdapter.port(context)?.arrived(answer: UInt32(value)) ?? .max)
            }
        )
        guard let instance, SBPlugRemoteCable(instance, bridge) else { throw SameBoyAdapterError.linkCableFailed }
        remotePort = port
    }

    private static func port(_ context: UnsafeMutableRawPointer?) -> (any RemoteLinkPort)? {
        context.flatMap { Unmanaged<SameBoyAdapter>.fromOpaque($0).takeUnretainedValue().remotePort }
    }

    public func disconnectRemoteCable() {
        if let instance { SBUnplugRemoteCable(instance) }
        remotePort = nil
        lightPort = nil
    }

    public var sensesInfrared: Bool { SBSensesInfrared(instance) }

    public func faceRemoteConsole(port: any RemoteLightPort) throws {
        let bridge = SBRemoteLightPort(
            context: Unmanaged.passUnretained(self).toOpaque(),
            changed: { context, time in SameBoyAdapter.lightPort(context)?.lightChanged(at: time) },
            change: { context, count in SameBoyAdapter.lightPort(context)?.otherLightChange(Int(count)) ?? .max },
            sent: { context in SameBoyAdapter.lightPort(context)?.sentWithoutCable() }
        )
        // A light that is already on reports to the port as this begins.
        guard let instance, !SBHasRemoteCable(instance) else { throw SameBoyAdapterError.linkCableFailed }
        lightPort = port
        guard SBFaceRemoteConsole(instance, bridge) else {
            lightPort = nil
            throw SameBoyAdapterError.linkCableFailed
        }
    }

    private static func lightPort(_ context: UnsafeMutableRawPointer?) -> (any RemoteLightPort)? {
        context.flatMap { Unmanaged<SameBoyAdapter>.fromOpaque($0).takeUnretainedValue().lightPort }
    }

    public var linkTime: UInt64 { instance.map { SBRemoteTime($0) } ?? 0 }
    public var linkCyclesPerFrame: UInt64 { 140_448 }
    /// A Game Boy can't see what the other one has its port set to.
    public var linkMode: Int32 { 0 }
    public func setOtherLinkMode(_ mode: Int32) {}

    private final class Snapshot: LinkSnapshot {
        let copy: OpaquePointer
        init(_ copy: OpaquePointer) { self.copy = copy }
        deinit { SBFreeSnapshot(copy) }
    }

    public func takeLinkSnapshot(reusing old: (any LinkSnapshot)?) throws -> any LinkSnapshot {
        let old = old as? Snapshot
        guard let copy = SBTakeSnapshot(instance, old?.copy) else { throw SameBoyAdapterError.stateSaveFailed }
        return old ?? Snapshot(copy)
    }

    public func restoreLinkSnapshot(_ snapshot: any LinkSnapshot) throws {
        guard let snapshot = snapshot as? Snapshot, SBRestoreSnapshot(instance, snapshot.copy) else {
            throw SameBoyAdapterError.stateLoadFailed
        }
    }

    private func unlinkedInstance() throws -> OpaquePointer {
        guard let instance else { throw SameBoyAdapterError.romNotLoaded }
        guard !isLinkCableConnected else { throw SameBoyAdapterError.unavailableWhileLinked }
        return instance
    }

    private func videoFrame(_ frame: SBFrameView) throws -> EmulatorVideoFrame {
        guard let pixels = frame.pixels else { throw SameBoyAdapterError.romNotLoaded }
        let byteCount = Int(frame.width) * Int(frame.height) * MemoryLayout<UInt32>.size
        return EmulatorVideoFrame(
            width: Int(frame.width),
            height: Int(frame.height),
            bgra8888: Data(bytes: pixels, count: byteCount),
            emulatedNanoseconds: frame.emulated_nanoseconds,
            bordered: frame.bordered_pixels.map { pixels in
                let width = Int(SB_BORDERED_WIDTH), height = Int(SB_BORDERED_HEIGHT)
                return EmulatorVideoFrame.BorderedPicture(
                    width: width, height: height,
                    bgra8888: Data(bytes: pixels, count: width * height * MemoryLayout<UInt32>.size)
                )
            }
        )
    }

    public func drainAudio(maxFrames: Int) -> [StereoSample] {
        guard let instance, maxFrames > 0 else { return [] }
        var samples = [SBStereoSample](repeating: SBStereoSample(left: 0, right: 0), count: maxFrames)
        let count = samples.withUnsafeMutableBufferPointer { buffer in
            SBDrainAudio(instance, buffer.baseAddress, buffer.count)
        }
        return samples.prefix(Int(count)).map { StereoSample(left: $0.left, right: $0.right) }
    }

    /// The bridge always runs the core unthrottled and reports each frame's emulated time; the
    /// gameplay driver applies the speed by pacing frames, so there is nothing to set here.
    public func setSpeed(_ speed: EmulationSpeed) {}

    public func reset() throws {
        guard let instance else { throw SameBoyAdapterError.romNotLoaded }
        SBReset(instance)
        hasFrame = false
    }

    public func setDisplaySettings(
        colorCorrection: ColorCorrection,
        dmgPalette: ScreenPalette,
        advanceColors: AdvanceColors
    ) throws -> EmulatorVideoFrame? {
        self.colorCorrection = colorCorrection
        self.dmgPalette = dmgPalette
        self.advanceColors = advanceColors
        guard let instance else { return nil }
        applyDisplaySettings(to: instance)
        return hasFrame ? try pictureOfLoadedState() : nil
    }

    public func pictureOfLoadedState() throws -> EmulatorVideoFrame {
        guard let instance else { throw SameBoyAdapterError.romNotLoaded }
        var frame = SBFrameView()
        guard SBRefreshFrame(instance, &frame) else { throw SameBoyAdapterError.frameRefreshFailed }
        return try videoFrame(frame)
    }

    private func applyDisplaySettings(to instance: OpaquePointer) {
        // The correction first, so Game Boy Color colors are worked out once, for the new one.
        SBSetColorCorrection(instance, colorCorrection.bridged)
        SBSetGBCColorsOnAGB(instance, advanceColors == .gameBoyColor)
        if let boot = dmgPalette.bootPalette {
            SBSetBootPalette(instance, boot.colors.flatMap { $0 })
            return
        }
        switch dmgPalette {
        case .builtIn(.dmgGreen): SBSetDMGPalette(instance, SB_DMG_PALETTE_DMG)
        case .builtIn(.pocket): SBSetDMGPalette(instance, SB_DMG_PALETTE_MGB)
        case .builtIn(.light): SBSetDMGPalette(instance, SB_DMG_PALETTE_GBL)
        case .builtIn, .boot: SBSetDMGPalette(instance, SB_DMG_PALETTE_GREY)
        case .custom(let palette): SBSetCustomPalette(instance, palette.colors.flatMap { $0 })
        }
    }

    /// Each Game Boy code stands alone, so how they're grouped makes no difference.
    public func setCheats(_ cheats: [[String]]) throws {
        try setCheatCodes(cheats.flatMap { $0 })
    }

    public func firstUnreadableCode(in codes: [String]) -> Int? {
        codes.firstIndex { !isValidCheatCode($0) }
    }

    public func setCheatCodes(_ codes: [String]) throws {
        if let instance {
            guard Self.setCheats(codes, on: instance) else { throw SameBoyAdapterError.cheatCodeRefused }
        } else {
            guard codes.allSatisfy(isValidCheatCode) else { throw SameBoyAdapterError.cheatCodeRefused }
        }
        cheatCodes = codes
    }

    public func setCheatsEnabled(_ enabled: Bool) {
        cheatsEnabled = enabled
        if let instance { SBSetCheatsEnabled(instance, enabled) }
    }

    public func isValidCheatCode(_ code: String) -> Bool {
        code.withCString { SBCheckCheat($0) }
    }

    private static func setCheats(_ codes: [String], on instance: OpaquePointer) -> Bool {
        let copies = codes.map { strdup($0) }
        defer { copies.forEach { free($0) } }
        let pointers = copies.map { $0.map { UnsafePointer($0) } }
        return pointers.withUnsafeBufferPointer { SBSetCheats(instance, $0.baseAddress, $0.count) }
    }

    /// The CPU registers, for tests.
    func registers() -> SBRegisters? {
        instance.map { SBReadRegisters($0) }
    }

    /// The byte the game would read at `address`, cheats included, for tests.
    func readMemory(_ address: UInt16) -> UInt8? {
        instance.map { SBReadMemory($0, address) }
    }

    public func serializeState() throws -> Data {
        let instance = try unlinkedInstance()
        let size = Int(SBStateSize(instance))
        guard size > 0 else { throw SameBoyAdapterError.stateSaveFailed }
        var data = Data(count: size)
        let saved = data.withUnsafeMutableBytes { bytes in
            SBSaveState(instance, bytes.bindMemory(to: UInt8.self).baseAddress, bytes.count)
        }
        guard saved else { throw SameBoyAdapterError.stateSaveFailed }
        return data
    }

    public func deserializeState(_ data: Data) throws {
        let instance = try unlinkedInstance()
        if let family = Self.stateFamily(data), let running = runningModel?.family, family != running {
            throw StateNeedsOtherHardware(family: family)
        }
        let loaded = data.withUnsafeBytes { bytes in
            SBLoadState(instance, bytes.bindMemory(to: UInt8.self).baseAddress, bytes.count)
        }
        guard loaded else { throw SameBoyAdapterError.stateLoadFailed }
    }

    public func hardwareFamily(ofState state: Data) -> HardwareFamily? {
        Self.stateFamily(state)
    }

    /// A Game Boy Advance and a Game Boy Player write the same model, so a state from either reads
    /// as a Game Boy Advance.
    public func hardwareModel(ofState state: Data) -> HardwareModel? {
        guard let model = Self.stateModelCode(state) else { return nil }
        return switch (model.family, model.model) {
        case (UInt8(ascii: "G"), UInt8(ascii: "D")): .gameBoy
        case (UInt8(ascii: "G"), UInt8(ascii: "M")): .gameBoyPocket
        case (UInt8(ascii: "S"), UInt8(ascii: "N")), (UInt8(ascii: "S"), UInt8(ascii: "P")): .superGameBoy
        case (UInt8(ascii: "S"), UInt8(ascii: "2")): .superGameBoy2
        case (UInt8(ascii: "C"), UInt8(ascii: "C")): .gameBoyColor
        case (UInt8(ascii: "C"), UInt8(ascii: "A")): .gameBoyAdvance
        default: nil
        }
    }

    /// The hardware family a state was made on, from the model its BESS CORE block names, or nil
    /// when the state has no readable BESS footer.
    static func stateFamily(_ state: Data) -> HardwareFamily? {
        switch stateModelCode(state)?.family {
        case UInt8(ascii: "G"): .gameBoy
        case UInt8(ascii: "S"): .superGameBoy
        case UInt8(ascii: "C"): .gameBoyColor
        default: nil
        }
    }

    /// The first two characters of the model the state's BESS CORE block names: the family, such
    /// as G, and the model within it, such as M for a Game Boy Pocket. Nil when the state has no
    /// readable BESS footer.
    private static func stateModelCode(_ state: Data) -> (family: UInt8, model: UInt8)? {
        state.withUnsafeBytes { bytes in
            func uint32LE(_ offset: Int) -> UInt32 {
                UInt32(bytes[offset]) | UInt32(bytes[offset + 1]) << 8
                    | UInt32(bytes[offset + 2]) << 16 | UInt32(bytes[offset + 3]) << 24
            }
            let footer = bytes.count - 8
            guard footer >= 0, uint32LE(footer + 4) == 0x5353_4542 else { return nil } // BESS
            var offset = Int(uint32LE(footer))
            // This is a hardware hint, so a state with an unusually long block list can skip it.
            // A normal BESS state names the hardware in the first few blocks.
            for _ in 0..<256 {
                guard offset <= footer - 8 else { return nil }
                let tag = uint32LE(offset)
                let size = Int(uint32LE(offset + 4))
                guard size <= footer - offset - 8 else { return nil }
                if tag == 0x2044_4e45 { return nil } // END
                if tag == 0x4552_4f43 { // CORE
                    // The payload starts with major and minor versions, then the model.
                    guard size >= 6 else { return nil }
                    return (bytes[offset + 12], bytes[offset + 13])
                }
                offset += 8 + size
            }
            return nil
        }
    }

    @discardableResult
    public func skipBootAnimation() throws -> Bool {
        guard let instance else { throw SameBoyAdapterError.romNotLoaded }
        // The CGB boot ROM's animation is most of its run time; the fast variant skips it. Other
        // models have no fast variant, and an older resource set without it falls back to the
        // regular boot ROM.
        let fastBootROM = runningModel == .gameBoyColor ? Self.bundledBootROM(named: "cgb_boot_fast") : nil
        guard let fastBootROM else { return SBSkipBootROM(instance, nil, 0) }
        return fastBootROM.withUnsafeBytes { bytes in
            SBSkipBootROM(instance, bytes.bindMemory(to: UInt8.self).baseAddress, bytes.count)
        }
    }

    public var controllerColors: ControllerColors? {
        var bytes = [UInt8](repeating: 0, count: Int(SB_CONTROLLER_COLORS_SIZE))
        guard let instance, SBGetControllerColors(instance, &bytes) else { return nil }
        return ControllerColors(bytes: bytes)
    }

    public func consumeRumbleAmplitude() -> Double {
        guard let instance else { return 0 }
        return SBConsumeRumbleAmplitude(instance)
    }

    private static func loadBootROM(for model: HardwareModel) throws -> Data {
        let resourceName = switch model {
        case .gameBoy: "dmg_boot"
        case .automatic, .gameBoyPocket: "mgb_boot"
        case .superGameBoy: "sgb_boot"
        case .superGameBoy2: "sgb2_boot"
        case .gameBoyColor: "cgb_boot"
        case .gameBoyAdvance, .gameBoyPlayer: "agb_boot"
        }
        guard let data = bundledBootROM(named: resourceName) else {
            throw SameBoyAdapterError.bootROMUnavailable("\(resourceName).bin")
        }
        return data
    }

    /// SwiftPM's `.process` rule flattens `Resources/BootROMs/` into the bundle root, so look there
    /// first; the subdirectory covers a bundle that keeps the folder.
    private static func bundledBootROM(named resourceName: String) -> Data? {
        let url = Bundle.module.url(forResource: resourceName, withExtension: "bin")
            ?? Bundle.module.url(forResource: resourceName, withExtension: "bin", subdirectory: "BootROMs")
        guard let url else { return nil }
        return try? Data(contentsOf: url)
    }
}

extension SBInputState {
    fileprivate init(_ input: EmulatorInputState) {
        self.init()
        up = input.up
        down = input.down
        left = input.left
        right = input.right
        a = input.a
        b = input.b
        start = input.start
        select = input.select
    }
}
