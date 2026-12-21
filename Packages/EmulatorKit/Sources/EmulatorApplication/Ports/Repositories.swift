import Foundation
import EmulatorDomain

public protocol GameRepository: MetadataProvenanceRepository {
    func fetchGame(id: UUID) throws -> Game?
    func fetchGames() throws -> [Game]
    func insertGame(_ game: Game) throws
    func updateGame(_ game: Game) throws
    func deleteGame(id: UUID) throws
    /// Each live Game's place in the player's manual order. A Game never placed has none.
    func fetchManualPositions() throws -> [UUID: Int]
    /// Places these Games in this order, all or none. Every other Game keeps its position,
    /// including one waiting in Recently Deleted, so a restore gives it back its old position.
    func setManualOrder(_ gameIDs: [UUID]) throws
}

public protocol BuildRepository: MetadataProvenanceRepository {
    /// Declarations with both Builds live, including a pair separated by a Game move.
    func fetchSaveDeclarations(buildID: UUID) throws -> [BuildSaveDeclaration]
    /// Sets or replaces the pair's declaration. Both Builds must be live in the same Game.
    func setSaveCompatibility(between first: UUID, and second: UUID, compatibility: BuildSaveCompatibility) throws
    func removeSaveCompatibility(between first: UUID, and second: UUID) throws
    func fetchBuild(id: UUID) throws -> Build?
    func fetchBuilds(gameID: UUID) throws -> [Build]
    func fetchAllBuilds() throws -> [Build]
    func fetchBuild(gameID: UUID, imageSHA256: String) throws -> Build?
    func fetchBuild(imageSHA256: String) throws -> Build?
    /// Live Builds whose image has one of these SHA-1s.
    func fetchBuilds(imageSHA1s: [String]) throws -> [Build]
    /// Live imported Builds whose SHA-1 hasn't been computed yet.
    func fetchImportedBuildsMissingImageSHA1() throws -> [Build]
    /// Every live imported Build, oldest first.
    func fetchImportedBuilds() throws -> [Build]
    func setImageSHA1(buildID: UUID, sha1: String) throws
    func insertBuild(_ build: Build) throws
    /// Updates presentation and preferences, leaving accumulated playtime intact.
    /// Changes to tracked presentation fields record player overrides.
    func updateBuildMetadata(_ build: Build) throws
    func addPlaytime(buildID: UUID, seconds: Double) throws
    /// Sets the Build's Cheats On switch alone. Metadata updates leave it as it is.
    func setCheatsEnabled(buildID: UUID, enabled: Bool) throws
    func moveBuild(id: UUID, toGameID: UUID) throws
}

/// The player's collections. A Game in Recently Deleted is left out of its collections until it is
/// restored, and purging it removes it from them.
public protocol GameCollectionRepository: Sendable {
    /// In name order.
    func fetchCollections() throws -> [GameCollection]
    /// Saves the collection with its Games, which must be live.
    func insertCollection(_ collection: GameCollection) throws
    func renameCollection(id: UUID, name: String, at date: Date) throws
    func deleteCollection(id: UUID) throws
    /// The Games must be live. One already in the collection is left alone.
    func addGames(_ gameIDs: Set<UUID>, to collectionID: UUID) throws
    func removeGames(_ gameIDs: Set<UUID>, from collectionID: UUID) throws
    /// Puts `targetGameID` in every collection that holds `sourceGameID`, and takes the source out.
    func moveMemberships(from sourceGameID: UUID, to targetGameID: UUID) throws
}

/// Each Build's cheats. A Build in Recently Deleted keeps its cheats hidden until it is restored,
/// and purging the Build removes them.
public protocol BuildCheatRepository: Sendable {
    /// In list order.
    func fetchCheats(buildID: UUID) throws -> [BuildCheat]
    func fetchCheat(id: UUID) throws -> BuildCheat?
    /// The cheat's Build must be live.
    func insertCheat(_ cheat: BuildCheat) throws
    func updateCheat(_ cheat: BuildCheat) throws
    func deleteCheat(id: UUID) throws
}

public protocol SaveProfileRepository: Sendable {
    func fetchSaveProfile(id: UUID) throws -> SaveProfile?
    func fetchSaveProfiles(gameID: UUID) throws -> [SaveProfile]
    func fetchAllSaveProfiles() throws -> [SaveProfile]
    func insertSaveProfile(_ profile: SaveProfile) throws
    func updateSaveProfile(_ profile: SaveProfile) throws
    func deleteSaveProfile(id: UUID) throws
}

public protocol SaveStateRepository: Sendable {
    func insertSaveState(_ state: SaveState) throws
    func updateSaveState(_ state: SaveState) throws
    func fetchSaveStates(buildID: UUID, saveProfileID: UUID) throws -> [SaveState]
    /// Every state made with the profile, on any Build.
    func fetchSaveStates(saveProfileID: UUID) throws -> [SaveState]
    func fetchSaveState(id: UUID) throws -> SaveState?
    /// Names the state, or clears its name with nil.
    func renameSaveState(id: UUID, label: String?) throws
    /// Moves the Build's states made with one profile over to another.
    func reassignSaveStates(buildID: UUID, fromSaveProfileID: UUID, toSaveProfileID: UUID) throws
    func deleteSaveState(id: UUID) throws
}

/// Prints a Game keeps in its Captures. Reads leave out anything in Recently Deleted.
public protocol CaptureRepository: Sendable {
    func insertCapture(_ capture: Capture) throws
    func updateCapture(_ capture: Capture) throws
    /// Newest first.
    func fetchCaptures(gameID: UUID) throws -> [Capture]
    func fetchCapture(id: UUID) throws -> Capture?
}

/// Each Build keeps one report per detector, the latest it ran.
public protocol ToolchainReportRepository: Sendable {
    /// Inserts the report, or replaces the Build's earlier report from the same detector.
    func saveReport(_ report: ToolchainDetectionReport, buildID: UUID, detectedAt: Date) throws
    func fetchReports(buildID: UUID) throws -> [ToolchainDetectionReport]
    func fetchAllReports() throws -> [UUID: [ToolchainDetectionReport]]
}

public protocol BuildVariableMapRepository: Sendable {
    func insertVariableMap(_ map: BuildVariableMap) throws
    func fetchVariableMaps(buildID: UUID) throws -> [BuildVariableMap]
}

extension BuildVariableMapRepository {
    /// The GB Studio globals file attached to the Build most recently.
    public func fetchGlobalsMap(buildID: UUID) throws -> BuildVariableMap? {
        try fetchVariableMaps(buildID: buildID).last { $0.format == .gbStudioGlobals }
    }
}

public protocol PatchRecipeRepository: Sendable {
    func insertPatchRecipe(_ recipe: PatchRecipe) throws
    func fetchPatchRecipe(resultBuildID: UUID) throws -> PatchRecipe?
    /// The recipes that patch this Build, whose results are rebuilt from it.
    func fetchPatchRecipes(baseBuildID: UUID) throws -> [PatchRecipe]
}

/// Recently Deleted. Every other repository read leaves out a deletion's records until it is
/// restored, and purging removes them for good.
public protocol LibraryDeletionRepository: Sendable {
    /// Records the deletion and hides its records.
    func insertDeletion(_ deletion: LibraryDeletion) throws
    /// Newest first.
    func fetchDeletions() throws -> [LibraryDeletion]
    /// Brings the records back. A restored Base Build stays Base only while its Game has no other.
    func restoreDeletion(id: UUID) throws
    /// Removes the deletion's records for good, with any deleted patched Build that can no longer
    /// be rebuilt without them, and leaves a tombstone for each. Returns the assets those records
    /// used that nothing uses now; their rows are gone, and the caller removes their files.
    func purgeDeletion(id: UUID, at date: Date) throws -> [ManagedAsset]
    func fetchTombstones() throws -> [Tombstone]
}

public protocol ManagedAssetRepository: Sendable {
    func fetchAsset(id: UUID) throws -> ManagedAsset?
    func fetchSourceAsset(kind: ManagedAssetKind, sha256: String) throws -> ManagedAsset?
    /// Managed paths are unique, so this finds the record a content-addressed file already has.
    func fetchAsset(relativePath: String) throws -> ManagedAsset?
    func insertAsset(_ asset: ManagedAsset) throws
    func updateMutableAsset(_ asset: ManagedAsset) throws
    func deleteAsset(id: UUID) throws
}

/// Adds full inventory access for maintenance jobs such as library integrity scans.
/// Normal use cases intentionally depend on `ManagedAssetRepository` instead.
public protocol ManagedAssetInventoryRepository: ManagedAssetRepository {
    func fetchAssets() throws -> [ManagedAsset]
}
