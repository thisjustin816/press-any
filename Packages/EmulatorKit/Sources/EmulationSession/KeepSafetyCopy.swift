import EmulatorApplication
import EmulatorDomain
import Foundation

/// A safety step's copy of a save, and whether this step made it, so a step that fails can take
/// back a copy it made and leave one an earlier step kept.
public struct KeptSafetyCopy: Equatable, Sendable {
    public let profile: SaveProfile
    public let isNew: Bool
}

/// Keeps a Save Profile's save as it is now in its copy of one kind, before a step changes it. A
/// profile has one copy of each kind, which the next step of that kind refreshes, so safety copies
/// never pile up into a history. Before switching Builds, each Build that wrote a save has its own,
/// so switching from A to B and back to A still keeps A's save.
public struct KeepSafetyCopy: Sendable {
    private let profiles: any SaveProfileRepository
    private let assets: any ManagedAssetRepository
    private let assetStore: any AssetStore
    private let persistentSaves: PersistentSaveService
    private let now: @Sendable () -> Date
    private let makeID: @Sendable () -> UUID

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
        self.now = now
        self.makeID = makeID
    }

    /// `writtenByBuildID` names the Build that wrote the save when the profile doesn't record one.
    /// Returns nil when the profile has no save to keep. The save is read from its file as it is,
    /// so a file that no longer matches its recorded hash is kept as found.
    public func execute(
        of profile: SaveProfile, kind: SafetyCopyKind, writtenByBuildID: UUID? = nil
    ) throws -> KeptSafetyCopy? {
        guard let assetID = profile.persistentSaveAssetID, let asset = try assets.fetchAsset(id: assetID) else { return nil }
        let battery = try assetStore.readData(at: try assetStore.managedURL(relativePath: asset.relativePath))
        guard !battery.isEmpty else { return nil }
        let writer = profile.saveWrittenByBuildID ?? writtenByBuildID
        let name = kind.copyName(of: profile)
        guard var existing = try copy(of: profile, kind: kind, writtenBy: writer) else {
            var copy = try DuplicateSaveProfile(profiles: profiles, assets: assets, assetStore: assetStore, now: now, makeID: makeID)
                .execute(sourceProfileID: profile.id, name: name, safetyCopyKind: kind)
            if copy.saveWrittenByBuildID == nil, let writer {
                copy.saveWrittenByBuildID = writer
                try profiles.updateSaveProfile(copy)
            }
            return KeptSafetyCopy(profile: copy, isNew: true)
        }
        let kept = try existing.persistentSaveAssetID.flatMap { try assets.fetchAsset(id: $0)?.contentSHA256 }
        if kept != assetStore.hashData(battery) {
            existing = try persistentSaves.replacePersistentSaveData(battery, profileID: existing.id, writtenByBuildID: writer)
        }
        if existing.displayName != name || existing.rtcContextJSON != profile.rtcContextJSON || existing.saveWrittenByBuildID != writer {
            existing.displayName = name
            existing.rtcContextJSON = profile.rtcContextJSON
            existing.saveWrittenByBuildID = writer
            try profiles.updateSaveProfile(existing)
        }
        return KeptSafetyCopy(profile: existing, isNew: false)
    }

    /// The profile's copy of this kind. Before switching Builds, only the copy of a save the same
    /// Build wrote counts.
    private func copy(of profile: SaveProfile, kind: SafetyCopyKind, writtenBy writer: UUID?) throws -> SaveProfile? {
        try profiles.fetchSaveProfiles(gameID: profile.gameID).first {
            $0.copiedFromProfileID == profile.id && $0.safetyCopyKind == kind
                && (kind != .beforeSwitchingBuilds || $0.saveWrittenByBuildID == writer)
        }
    }
}
