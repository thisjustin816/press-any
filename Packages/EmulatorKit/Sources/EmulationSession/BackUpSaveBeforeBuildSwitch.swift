import EmulatorApplication
import EmulatorDomain
import Foundation

/// Before a Build plays a save another Build wrote, keeps that save as "<name> before switching
/// Builds", so the switch can be undone with Put Back. Each Build that wrote the profile's save has
/// its own such copy, refreshed when the same switch comes again.
public struct BackUpSaveBeforeBuildSwitch: Sendable {
    private let profiles: any SaveProfileRepository
    private let assets: any ManagedAssetRepository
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
        self.keeper = KeepSafetyCopy(profiles: profiles, assets: assets, assetStore: assetStore, now: now, makeID: makeID)
    }

    /// `battery` is the profile's save as just loaded and verified. `inferredWriterID` stands in for
    /// a save that records no writer, such as one imported as a file. Returns the copy, or nil when
    /// the Build that wrote the save is the one about to play, the profile is itself a copy kept
    /// before switching Builds, which would only nest the names, or the save is already kept as it is.
    @discardableResult
    public func execute(
        profile: SaveProfile, battery: Data, playingBuildID: UUID, inferredWriterID: UUID? = nil
    ) throws -> SaveProfile? {
        guard !battery.isEmpty, let writerID = profile.saveWrittenByBuildID ?? inferredWriterID, writerID != playingBuildID,
              let assetID = profile.persistentSaveAssetID, let hash = try assets.fetchAsset(id: assetID)?.contentSHA256,
              profile.safetyCopyKind != .beforeSwitchingBuilds, try !isKept(hash, in: profile.copiedFromProfileID) else { return nil }
        return try keeper.execute(of: profile, kind: .beforeSwitchingBuilds, writtenByBuildID: writerID)?.profile
    }

    /// Whether another profile holds a save with this content, as the source of a fresh Play
    /// with a Copy does.
    private func isKept(_ hash: String, in profileID: UUID?) throws -> Bool {
        guard let profileID, let other = try profiles.fetchSaveProfile(id: profileID),
              let assetID = other.persistentSaveAssetID else { return false }
        return try assets.fetchAsset(id: assetID)?.contentSHA256 == hash
    }
}
