import EmulatorApplication
import EmulatorDomain
import Foundation

public enum PutBackSafetyCopyError: Error, Equatable, LocalizedError {
    case profileNotFound(UUID)
    case notASafetyCopy(UUID)
    case sourceNotFound(UUID)
    case noSave(UUID)

    public var errorDescription: String? {
        switch self {
        case .sourceNotFound:
            "The save this copy was kept from is gone, so there's nothing to put it back into."
        case .noSave:
            "This copy has no save to put back."
        default:
            nil
        }
    }
}

/// The save a Put Back restored, and the copy that now holds the save it replaced.
public struct SafetyCopyPutBack: Equatable, Sendable {
    public let profile: SaveProfile
    public let replacedSaveCopy: SaveProfile?
}

/// Puts a safety copy's save back into the profile it was kept from. The profile's save until then
/// is kept in its "<name> before putting back" copy first, so putting that copy back undoes it. The
/// copy put back stays as it is.
public struct PutBackSafetyCopy: Sendable {
    private let profiles: any SaveProfileRepository
    private let assets: any ManagedAssetRepository
    private let assetStore: any AssetStore
    private let persistentSaves: PersistentSaveService
    private let keeper: KeepSafetyCopy

    public init(
        profiles: any SaveProfileRepository,
        assets: any ManagedAssetRepository,
        assetStore: any AssetStore,
        now: @escaping @Sendable () -> Date = Date.init,
        makeID: @escaping @Sendable () -> UUID = UUID.init
    ) {
        self.profiles = profiles
        self.assets = assets
        self.assetStore = assetStore
        self.persistentSaves = PersistentSaveService(profiles: profiles, assets: assets, assetStore: assetStore, now: now)
        self.keeper = KeepSafetyCopy(profiles: profiles, assets: assets, assetStore: assetStore, now: now, makeID: makeID)
    }

    public func execute(copyID: UUID) throws -> SafetyCopyPutBack {
        guard let copy = try profiles.fetchSaveProfile(id: copyID) else { throw PutBackSafetyCopyError.profileNotFound(copyID) }
        guard copy.safetyCopyKind != nil, let sourceID = copy.copiedFromProfileID else {
            throw PutBackSafetyCopyError.notASafetyCopy(copyID)
        }
        guard let source = try profiles.fetchSaveProfile(id: sourceID) else { throw PutBackSafetyCopyError.sourceNotFound(sourceID) }
        guard let assetID = copy.persistentSaveAssetID, let asset = try assets.fetchAsset(id: assetID) else {
            throw PutBackSafetyCopyError.noSave(copyID)
        }
        // Read before keeping the source's save, which writes over this copy when it is the source's
        // "before putting back" copy.
        let battery = try assetStore.readData(at: try assetStore.managedURL(relativePath: asset.relativePath))
        guard !battery.isEmpty else { throw PutBackSafetyCopyError.noSave(copyID) }
        let actual = assetStore.hashData(battery)
        guard actual == asset.contentSHA256 else {
            throw PersistentSaveServiceError.hashMismatch(assetID: asset.id, expected: asset.contentSHA256, actual: actual)
        }
        let writer = copy.saveWrittenByBuildID
        let rtc = copy.rtcContextJSON

        let kept = try keeper.execute(of: source, kind: .beforePuttingBack)
        do {
            var restored = try persistentSaves.replacePersistentSaveData(battery, profileID: source.id, writtenByBuildID: writer)
            if restored.rtcContextJSON != rtc {
                restored.rtcContextJSON = rtc
                try profiles.updateSaveProfile(restored)
            }
            return SafetyCopyPutBack(profile: restored, replacedSaveCopy: kept?.profile)
        } catch {
            // The profile still has its save, so a copy made for it isn't needed.
            if let kept, kept.isNew { profiles.discardNewProfile(kept.profile, assets: assets, files: assetStore) }
            throw error
        }
    }
}
