import EmulationCore
import EmulatorApplication
import EmulatorDomain
import Foundation

/// Runs a GB Studio Build headless with no save, to see whether it writes one as it boots.
///
/// A game that does can have a save from another build migrated into the new one at once, without
/// the player first playing until the game saves. Nothing is kept: the core is dropped when the
/// probe ends, and no Save Profile, state or playtime is touched.
public struct ProbeBootSave: Sendable {
    /// Emulated frames to try before deciding the game doesn't save at boot: ten seconds.
    public static let frameLimit = 600
    private static let checkInterval = 15
    private static let audioChunk = 4096

    private let images: any BuildImageResolving
    private let cores: ResolveCoreForBuild
    private let onCore: (@Sendable (any EmulatorCore) -> Void)?

    public init(
        images: any BuildImageResolving,
        cores: ResolveCoreForBuild,
        onCore: (@Sendable (any EmulatorCore) -> Void)? = nil
    ) {
        self.images = images
        self.cores = cores
        self.onCore = onCore
    }

    /// The save the Build wrote at boot, with its signature in the Build's own ROM, once it has
    /// stopped changing, or nil when the game hasn't written one within `frameLimit` frames. A save
    /// that was still changing when the limit came is returned as it stood.
    public func execute(buildID: UUID, system: GameSystem = .gameBoyColor) throws -> Data? {
        let image = try images.readImage(buildID: buildID)
        let core = try cores.execute(buildID: buildID)
        onCore?(core)
        try core.loadImage(image, system: system)
        try core.loadPersistentSave(nil)
        _ = try (core as? any BootSkippingCapability)?.skipBootAnimation()
        var candidate: Data?
        for frame in 1...Self.frameLimit {
            _ = try core.runFrame(input: EmulatorInputState())
            // Audio is drained each frame, in the same chunk the gameplay driver uses, so the
            // core's buffer never fills. The adapter allocates a buffer as large as the request.
            _ = core.drainAudio(maxFrames: Self.audioChunk)
            guard frame % Self.checkInterval == 0 else { continue }
            let save = try core.persistentSaveData()
            guard GBStudioSaveMigration.isReadable(save: save, by: image) else { continue }
            // The signature can land before the rest of the save does, so the save counts once two
            // checks in a row see the same bytes.
            if save == candidate { return save }
            candidate = save
        }
        return candidate
    }
}
