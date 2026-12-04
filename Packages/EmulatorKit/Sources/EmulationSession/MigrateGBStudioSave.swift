import EmulatorApplication
import EmulatorDomain
import Foundation

/// How a pending GB Studio save migration ended, or why it hasn't yet.
public enum GBStudioMigrationOutcome: Equatable, Sendable {
    /// The new Build hasn't written a save yet. The profile stays pending.
    case waitingForFirstSave
    case migrated(GBStudioSaveMigrationReport)
    /// The migration can't be done. The new Build's own save is kept and the profile is no longer pending.
    case unavailable(Reason)

    public enum Reason: Equatable, Sendable {
        case missingVariableMap(buildID: UUID)
        /// The original profile, its save, or either Build's ROM is gone or unreadable.
        case sourceUnavailable
        /// The two builds store variables at different offsets, so a value moved between them would land wrong.
        case layoutMismatch
        case cannotMigrate(GBStudioSaveMigrationError)
    }
}

/// Moves a GB Studio save's named variables into a newer Build's own save.
///
/// A GB Studio build rejects a save written under another build's signature, and its engine state holds
/// absolute addresses that differ between builds. So the new Build runs first and writes its own
/// save, which supplies the signature and valid runtime state, and the old save's variables are then
/// matched by name through each Build's globals map and written over that save's. The original
/// profile is never changed.
///
/// The approach follows the Save Migration Tool by Jaboc.gb and the Save Carry idea from Playtiles.
public struct MigrateGBStudioSave: Sendable {
    private let builds: any BuildRepository
    private let profiles: any SaveProfileRepository
    private let maps: any BuildVariableMapRepository
    private let assets: any ManagedAssetRepository
    private let assetStore: any AssetStore
    private let images: any BuildImageResolving
    private let saves: PersistentSaveService
    private let now: @Sendable () -> Date
    private let makeID: @Sendable () -> UUID

    public init(
        builds: any BuildRepository,
        profiles: any SaveProfileRepository,
        maps: any BuildVariableMapRepository,
        assets: any ManagedAssetRepository,
        assetStore: any AssetStore,
        images: any BuildImageResolving,
        saves: PersistentSaveService,
        now: @escaping @Sendable () -> Date = Date.init,
        makeID: @escaping @Sendable () -> UUID = UUID.init
    ) {
        self.builds = builds
        self.profiles = profiles
        self.maps = maps
        self.assets = assets
        self.assetStore = assetStore
        self.images = images
        self.saves = saves
        self.now = now
        self.makeID = makeID
    }

    /// Whether Migrate a Copy can be offered: another Build wrote the save, and both Builds have a
    /// GB Studio globals map.
    public func isAvailable(for context: LaunchContext) throws -> Bool {
        guard let profile = try profiles.fetchSaveProfile(id: context.saveProfileID),
              profile.persistentSaveAssetID != nil,
              let writerID = profile.saveWrittenByBuildID, writerID != context.buildID
        else { return false }
        return try globalsMap(of: writerID) != nil && globalsMap(of: context.buildID) != nil
    }

    /// Starts a migration: a new empty profile that waits for the Build's first save, made the
    /// Build's default. The profile it comes from isn't touched.
    public func begin(_ context: LaunchContext) throws -> LaunchContext {
        guard var build = try builds.fetchBuild(id: context.buildID) else {
            throw BuildOperationError.buildNotFound(context.buildID)
        }
        guard let source = try profiles.fetchSaveProfile(id: context.saveProfileID) else {
            throw SaveProfileOperationError.sourceProfileNotFound(context.saveProfileID)
        }
        let timestamp = now()
        let pending = SaveProfile(
            id: makeID(), gameID: build.gameID, displayName: "\(source.displayName) for \(build.displayName)",
            badge: source.badge, pendingMigrationFromProfileID: source.id, createdAt: timestamp, modifiedAt: timestamp
        )
        try profiles.insertSaveProfile(pending)
        do {
            build.preferredSaveProfileID = pending.id
            build.modifiedAt = timestamp
            try builds.updateBuildMetadata(build)
        } catch {
            try? profiles.deleteSaveProfile(id: pending.id)
            throw error
        }
        return LaunchContext(gameID: build.gameID, buildID: build.id, saveProfileID: pending.id)
    }

    /// Completes a pending migration once the Build has saved. Nil when the profile isn't pending.
    public func finish(profileID: UUID) throws -> GBStudioMigrationOutcome? {
        guard let profile = try profiles.fetchSaveProfile(id: profileID),
              let sourceProfileID = profile.pendingMigrationFromProfileID
        else { return nil }
        guard profile.persistentSaveAssetID != nil, let destinationBuildID = profile.saveWrittenByBuildID else {
            return .waitingForFirstSave
        }

        let outcome = try migrate(sourceProfileID: sourceProfileID, destinationProfile: profile, destinationBuildID: destinationBuildID)
        guard var current = try profiles.fetchSaveProfile(id: profileID) else { return outcome }
        current.pendingMigrationFromProfileID = nil
        current.modifiedAt = now()
        try profiles.updateSaveProfile(current)
        return outcome
    }

    private func migrate(
        sourceProfileID: UUID, destinationProfile: SaveProfile, destinationBuildID: UUID
    ) throws -> GBStudioMigrationOutcome {
        guard let sourceProfile = try profiles.fetchSaveProfile(id: sourceProfileID),
              let sourceBuildID = sourceProfile.saveWrittenByBuildID,
              let sourceSave = try saves.loadPersistentSave(for: sourceProfile),
              let destinationSave = try saves.loadPersistentSave(for: destinationProfile),
              let sourceImage = try? images.readImage(buildID: sourceBuildID),
              let destinationImage = try? images.readImage(buildID: destinationBuildID)
        else { return .unavailable(.sourceUnavailable) }
        guard let sourceGlobals = try globals(of: sourceBuildID) else {
            return .unavailable(.missingVariableMap(buildID: sourceBuildID))
        }
        guard let destinationGlobals = try globals(of: destinationBuildID) else {
            return .unavailable(.missingVariableMap(buildID: destinationBuildID))
        }

        do {
            let result = try GBStudioSaveMigration.migrate(
                source: sourceSave,
                sourceSignature: GBStudioSaveMigration.signature(save: sourceSave, romImage: sourceImage),
                destination: destinationSave,
                destinationSignature: GBStudioSaveMigration.signature(save: destinationSave, romImage: destinationImage),
                sourceGlobals: sourceGlobals,
                destinationGlobals: destinationGlobals
            )
            try saves.replacePersistentSaveData(result.save, profileID: destinationProfile.id, writtenByBuildID: destinationBuildID)
            return .migrated(result.report)
        } catch GBStudioSaveMigrationError.layoutMismatch {
            return .unavailable(.layoutMismatch)
        } catch let error as GBStudioSaveMigrationError {
            return .unavailable(.cannotMigrate(error))
        }
    }

    private func globalsMap(of buildID: UUID) throws -> BuildVariableMap? {
        try maps.fetchVariableMaps(buildID: buildID).last { $0.format == .gbStudioGlobals }
    }

    private func globals(of buildID: UUID) throws -> GBStudioGlobals? {
        guard let map = try globalsMap(of: buildID), let asset = try assets.fetchAsset(id: map.assetID) else { return nil }
        let data = try assetStore.readData(at: try assetStore.managedURL(relativePath: asset.relativePath))
        guard let text = String(data: data, encoding: .utf8) else { return nil }
        return try? GBStudioGlobals(parsing: text)
    }
}
