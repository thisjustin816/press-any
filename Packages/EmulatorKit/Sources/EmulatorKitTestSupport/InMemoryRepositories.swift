import EmulatorApplication
import EmulatorDomain
import Foundation

// In-memory implementations of the library ports for tests. Fetches return the order the GRDB
// repositories use, so tests see the same order the app does.

public final class InMemoryGameRepository: GameRepository, @unchecked Sendable {
    private let lock = NSLock()
    private var provenance: [UUID: [MetadataField: MetadataProvenance]] = [:]
    private var values: [UUID: Game]
    /// Kept apart from `values`, as the database keeps it apart from `games`, so hiding a Game
    /// leaves its position for a restore.
    private var manualPositions: [UUID: Int] = [:]

    public init(_ games: [Game] = []) {
        values = Dictionary(uniqueKeysWithValues: games.map { ($0.id, $0) })
    }

    public func fetchGame(id: UUID) throws -> Game? { lock.withLock { values[id] } }

    public func fetchGames() throws -> [Game] {
        lock.withLock {
            values.values.sorted {
                let order = $0.primaryTitle.localizedCaseInsensitiveCompare($1.primaryTitle)
                return order == .orderedSame ? $0.createdAt < $1.createdAt : order == .orderedAscending
            }
        }
    }

    public func insertGame(_ game: Game) throws { lock.withLock { values[game.id] = game } }
    public func updateGame(_ game: Game) throws {
        lock.withLock {
            var updated = game
            if values[game.id]?.primaryTitle != game.primaryTitle {
                let previous = provenance[game.id]?[.title]
                provenance[game.id, default: [:]][.title] = previous?.playerOverride(recordedAt: game.modifiedAt)
                    ?? MetadataProvenance(field: .title, source: .player, providedValue: game.primaryTitle, recordedAt: game.modifiedAt)
                updated.hasPlayerTitle = true
            } else if let title = provenance[game.id]?[.title] {
                updated.hasPlayerTitle = title.source == .player
            }
            values[game.id] = updated
        }
    }

    public func fetchMetadataProvenance(ownerID: UUID) throws -> [MetadataProvenance] {
        lock.withLock {
            guard values[ownerID] != nil else { return [] }
            return (provenance[ownerID] ?? [:]).values.sorted { $0.field.rawValue < $1.field.rawValue }
        }
    }

    public func saveMetadataProvenance(_ row: MetadataProvenance, ownerID: UUID) throws {
        try lock.withLock {
            guard values[ownerID] != nil else { throw BuildOperationError.gameNotFound(ownerID) }
            guard row.field == .title else { throw InMemoryRepositoryError.invalidMetadataField(row.field) }
            provenance[ownerID, default: [:]][row.field] = row
            values[ownerID]?.hasPlayerTitle = row.source == .player
        }
    }

    public func fetchManualPositions() throws -> [UUID: Int] {
        lock.withLock { manualPositions.filter { values[$0.key] != nil } }
    }

    public func setManualOrder(_ gameIDs: [UUID]) throws {
        try lock.withLock {
            if let missing = gameIDs.first(where: { values[$0] == nil }) { throw BuildOperationError.gameNotFound(missing) }
            for (position, id) in gameIDs.enumerated() { manualPositions[id] = position }
        }
    }

    func hideGame(id: UUID) { _ = lock.withLock { values.removeValue(forKey: id) } }
    func purgeMetadata(gameID: UUID) {
        lock.withLock {
            provenance.removeValue(forKey: gameID)
            manualPositions.removeValue(forKey: gameID)
        }
    }
    public func deleteGame(id: UUID) throws {
        lock.withLock {
            values.removeValue(forKey: id)
            provenance.removeValue(forKey: id)
            manualPositions.removeValue(forKey: id)
        }
    }

    var all: [Game] { lock.withLock { Array(values.values) } }
}

public final class InMemoryBuildRepository: BuildRepository, @unchecked Sendable {
    private let lock = NSLock()
    private var provenance: [UUID: [MetadataField: MetadataProvenance]] = [:]
    private var values: [UUID: Build]
    private var declarations: [BuildSaveDeclaration] = []

    public init(_ builds: [Build] = []) {
        values = Dictionary(uniqueKeysWithValues: builds.map { ($0.id, $0) })
    }

    public func fetchBuild(id: UUID) throws -> Build? { lock.withLock { values[id] } }

    public func fetchBuilds(gameID: UUID) throws -> [Build] {
        try fetchAllBuilds().filter { $0.gameID == gameID }
    }

    public func fetchAllBuilds() throws -> [Build] {
        lock.withLock {
            values.values.sorted {
                if $0.isBase != $1.isBase { return $0.isBase }
                if $0.createdAt != $1.createdAt { return $0.createdAt < $1.createdAt }
                return $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending
            }
        }
    }

    public func fetchBuild(gameID: UUID, imageSHA256: String) throws -> Build? {
        lock.withLock {
            values.values.filter { $0.gameID == gameID && $0.imageSHA256 == imageSHA256 }
                .min { $0.createdAt < $1.createdAt }
        }
    }

    public func fetchBuild(imageSHA256: String) throws -> Build? {
        lock.withLock { values.values.filter { $0.imageSHA256 == imageSHA256 }.min { $0.createdAt < $1.createdAt } }
    }

    public func fetchBuilds(imageSHA1s: [String]) throws -> [Build] {
        let wanted = Set(imageSHA1s.map { $0.lowercased() })
        return lock.withLock { values.values.filter { $0.imageSHA1.map(wanted.contains) == true }.sorted { $0.createdAt < $1.createdAt } }
    }

    public func fetchImportedBuildsMissingImageSHA1() throws -> [Build] {
        lock.withLock { values.values.filter { $0.imageSHA1 == nil && $0.sourceKind == .importedImage }.sorted { $0.createdAt < $1.createdAt } }
    }

    public func fetchImportedBuilds() throws -> [Build] {
        lock.withLock { values.values.filter { $0.sourceKind == .importedImage }.sorted { $0.createdAt < $1.createdAt } }
    }

    public func setImageSHA1(buildID: UUID, sha1: String) throws {
        lock.withLock { values[buildID]?.imageSHA1 = sha1.lowercased() }
    }

    public func insertBuild(_ build: Build) throws { lock.withLock { values[build.id] = build } }
    public func updateBuildMetadata(_ build: Build) throws {
        lock.withLock {
            if let previous = values[build.id] {
                for field in MetadataField.allCases where field != .title && field.value(in: previous) != field.value(in: build) {
                    provenance[build.id, default: [:]][field] = provenance[build.id]?[field]?.playerOverride(recordedAt: build.modifiedAt)
                        ?? MetadataProvenance(field: field, source: .player, providedValue: field.value(in: build), recordedAt: build.modifiedAt)
                }
            }
            var updated = build
            updated.totalPlaytimeSeconds = values[build.id]?.totalPlaytimeSeconds ?? build.totalPlaytimeSeconds
            updated.cheatsEnabled = values[build.id]?.cheatsEnabled ?? build.cheatsEnabled
            values[build.id] = updated
        }
    }

    public func fetchMetadataProvenance(ownerID: UUID) throws -> [MetadataProvenance] {
        lock.withLock {
            guard values[ownerID] != nil else { return [] }
            return (provenance[ownerID] ?? [:]).values.sorted { $0.field.rawValue < $1.field.rawValue }
        }
    }

    public func saveMetadataProvenance(_ row: MetadataProvenance, ownerID: UUID) throws {
        try lock.withLock {
            guard values[ownerID] != nil else { throw BuildOperationError.buildNotFound(ownerID) }
            guard row.field != .title else { throw InMemoryRepositoryError.invalidMetadataField(row.field) }
            provenance[ownerID, default: [:]][row.field] = row
        }
    }

    func purgeMetadata(buildID: UUID) { _ = lock.withLock { provenance.removeValue(forKey: buildID) } }

    public func addPlaytime(buildID: UUID, seconds: Double) throws {
        try lock.withLock {
            guard values[buildID] != nil else { throw BuildOperationError.buildNotFound(buildID) }
            values[buildID]?.totalPlaytimeSeconds += seconds
        }
    }

    public func setCheatsEnabled(buildID: UUID, enabled: Bool) throws {
        try lock.withLock {
            guard values[buildID] != nil else { throw BuildOperationError.buildNotFound(buildID) }
            values[buildID]?.cheatsEnabled = enabled
        }
    }

    public func moveBuild(id: UUID, toGameID: UUID) throws {
        lock.withLock { values[id]?.gameID = toGameID }
    }

    public func fetchSaveDeclarations(buildID: UUID) throws -> [BuildSaveDeclaration] {
        lock.withLock {
            declarations.filter {
                $0.otherBuildID(than: buildID) != nil && values[$0.firstBuildID] != nil && values[$0.secondBuildID] != nil
            }.sorted {
                if $0.firstBuildID != $1.firstBuildID { return $0.firstBuildID.uuidString < $1.firstBuildID.uuidString }
                return $0.secondBuildID.uuidString < $1.secondBuildID.uuidString
            }
        }
    }

    public func setSaveCompatibility(between first: UUID, and second: UUID, compatibility: BuildSaveCompatibility) throws {
        try lock.withLock {
            guard first != second else { throw SaveDeclarationError.sameBuild }
            guard let firstBuild = values[first] else { throw BuildOperationError.buildNotFound(first) }
            guard let secondBuild = values[second] else { throw BuildOperationError.buildNotFound(second) }
            guard firstBuild.gameID == secondBuild.gameID else { throw SaveDeclarationError.differentGames }
            declarations.removeAll { $0.otherBuildID(than: first) == second }
            declarations.append(BuildSaveDeclaration(between: first, and: second, compatibility: compatibility))
        }
    }

    public func removeSaveCompatibility(between first: UUID, and second: UUID) throws {
        lock.withLock { declarations.removeAll { $0.otherBuildID(than: first) == second } }
    }

    func purgeSaveDeclarations(buildID: UUID) {
        lock.withLock { declarations.removeAll { $0.otherBuildID(than: buildID) != nil } }
    }

    var all: [Build] { lock.withLock { Array(values.values) } }
    func removeBuild(id: UUID) { _ = lock.withLock { values.removeValue(forKey: id) } }
}

public final class InMemorySaveProfileRepository: SaveProfileRepository, @unchecked Sendable {
    private let lock = NSLock()
    private var values: [UUID: SaveProfile]

    public init(_ profiles: [SaveProfile] = []) {
        values = Dictionary(uniqueKeysWithValues: profiles.map { ($0.id, $0) })
    }

    public func fetchSaveProfile(id: UUID) throws -> SaveProfile? { lock.withLock { values[id] } }

    public func fetchSaveProfiles(gameID: UUID) throws -> [SaveProfile] {
        try fetchAllSaveProfiles().filter { $0.gameID == gameID }
    }

    public func fetchAllSaveProfiles() throws -> [SaveProfile] {
        lock.withLock {
            values.values.sorted {
                if $0.createdAt != $1.createdAt { return $0.createdAt < $1.createdAt }
                return $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending
            }
        }
    }

    public func insertSaveProfile(_ profile: SaveProfile) throws { lock.withLock { values[profile.id] = profile } }
    public func updateSaveProfile(_ profile: SaveProfile) throws { lock.withLock { values[profile.id] = profile } }
    public func deleteSaveProfile(id: UUID) throws { _ = lock.withLock { values.removeValue(forKey: id) } }

    var all: [SaveProfile] { lock.withLock { Array(values.values) } }
}

public enum InMemorySaveStateError: Error { case slotOccupied }

public final class InMemorySaveStateRepository: SaveStateRepository, @unchecked Sendable {
    private let lock = NSLock()
    private var values: [UUID: SaveState] = [:]

    public init() {}

    public func insertSaveState(_ state: SaveState) throws { try store(state) }

    private func store(_ state: SaveState) throws {
        try lock.withLock {
            if let slot = state.slot, values.values.contains(where: {
                $0.id != state.id && $0.buildID == state.buildID && $0.saveProfileID == state.saveProfileID && $0.slot == slot
            }) { throw InMemorySaveStateError.slotOccupied }
            values[state.id] = state
        }
    }

    public func updateSaveState(_ state: SaveState) throws { try store(state) }

    /// Newest first.
    public func fetchSaveStates(buildID: UUID, saveProfileID: UUID) throws -> [SaveState] {
        lock.withLock {
            values.values.filter { $0.buildID == buildID && $0.saveProfileID == saveProfileID }.sorted {
                $0.createdAt != $1.createdAt ? $0.createdAt > $1.createdAt : $0.id.uuidString < $1.id.uuidString
            }
        }
    }

    public func fetchSaveStates(saveProfileID: UUID) throws -> [SaveState] {
        lock.withLock { values.values.filter { $0.saveProfileID == saveProfileID }.sorted { $0.createdAt > $1.createdAt } }
    }

    public func fetchSaveState(id: UUID) throws -> SaveState? { lock.withLock { values[id] } }

    public func renameSaveState(id: UUID, label: String?) throws { lock.withLock { values[id]?.label = label } }

    public func reassignSaveStates(buildID: UUID, fromSaveProfileID: UUID, toSaveProfileID: UUID) throws {
        guard fromSaveProfileID != toSaveProfileID else { return }
        lock.withLock {
            let target = values.values.filter { $0.buildID == buildID && $0.saveProfileID == toSaveProfileID }
            for var state in Array(values.values) where state.buildID == buildID && state.saveProfileID == fromSaveProfileID {
                if (state.kind == .quick && target.contains { $0.kind == .quick }) ||
                    (state.slot != nil && target.contains { $0.slot == state.slot }) {
                    state.kind = .manual
                    state.slot = nil
                }
                values[state.id] = SaveState(
                    id: state.id,
                    buildID: state.buildID,
                    saveProfileID: toSaveProfileID,
                    core: state.core,
                    stateSerializationVersion: state.stateSerializationVersion,
                    stateAssetID: state.stateAssetID,
                    screenshotAssetID: state.screenshotAssetID,
                    kind: state.kind,
                    slot: state.slot,
                    isPinned: state.isPinned,
                    isTimed: state.isTimed,
                    autoSequence: state.autoSequence,
                    label: state.label,
                    playtimeSeconds: state.playtimeSeconds,
                    createdAt: state.createdAt
                )
            }
        }
    }

    public func deleteSaveState(id: UUID) throws { _ = lock.withLock { values.removeValue(forKey: id) } }

    var all: [SaveState] { lock.withLock { Array(values.values) } }
}

public final class InMemoryToolchainReportRepository: ToolchainReportRepository, @unchecked Sendable {
    private let lock = NSLock()
    private var values: [UUID: [String: ToolchainDetectionReport]] = [:]

    public init() {}

    public func saveReport(_ report: ToolchainDetectionReport, buildID: UUID, detectedAt: Date) throws {
        lock.withLock { values[buildID, default: [:]][report.detector] = report }
    }

    public func fetchReports(buildID: UUID) throws -> [ToolchainDetectionReport] {
        lock.withLock { (values[buildID] ?? [:]).values.sorted { $0.detector < $1.detector } }
    }

    public func fetchAllReports() throws -> [UUID: [ToolchainDetectionReport]] {
        lock.withLock { values.mapValues { $0.values.sorted { $0.detector < $1.detector } } }
    }
}

public final class InMemoryBuildVariableMapRepository: BuildVariableMapRepository, @unchecked Sendable {
    private let lock = NSLock()
    private var values: [UUID: BuildVariableMap] = [:]

    public init() {}

    public func insertVariableMap(_ map: BuildVariableMap) throws { lock.withLock { values[map.id] = map } }

    public func fetchVariableMaps(buildID: UUID) throws -> [BuildVariableMap] {
        lock.withLock { values.values.filter { $0.buildID == buildID }.sorted { $0.attachedAt < $1.attachedAt } }
    }

    var all: [BuildVariableMap] { lock.withLock { Array(values.values) } }
    func removeMaps(buildID: UUID) { lock.withLock { values = values.filter { $0.value.buildID != buildID } } }
}

/// Reads only the Games the Game repository still has, so a Game moved to Recently Deleted leaves
/// its collections and returns to them as it does in the database.
public final class InMemoryGameCollectionRepository: GameCollectionRepository, @unchecked Sendable {
    private let lock = NSLock()
    private let games: InMemoryGameRepository
    private var values: [UUID: GameCollection] = [:]

    public init(games: InMemoryGameRepository) {
        self.games = games
    }

    public func fetchCollections() throws -> [GameCollection] {
        let live = Set(games.all.map(\.id))
        return lock.withLock { Array(values.values) }.map { collection in
            var collection = collection
            collection.setGames(collection.gameIDs.filter(live.contains))
            return collection
        }.sorted(by: GameCollection.nameOrder)
    }

    public func insertCollection(_ collection: GameCollection) throws {
        try requireLive(collection.gameIDs)
        lock.withLock { values[collection.id] = collection }
    }

    public func renameCollection(id: UUID, name: String, at date: Date) throws {
        try update(id) {
            $0.name = name
            $0.modifiedAt = date
        }
    }

    public func deleteCollection(id: UUID) throws { _ = lock.withLock { values.removeValue(forKey: id) } }

    public func addGames(_ gameIDs: Set<UUID>, to collectionID: UUID) throws {
        try requireLive(gameIDs)
        try update(collectionID) { $0.setGames($0.gameIDs + gameIDs) }
    }

    public func removeGames(_ gameIDs: Set<UUID>, from collectionID: UUID) throws {
        try update(collectionID) { $0.setGames($0.gameIDs.filter { !gameIDs.contains($0) }) }
    }

    public func moveMemberships(from sourceGameID: UUID, to targetGameID: UUID) throws {
        lock.withLock {
            for (id, collection) in values where collection.gameIDs.contains(sourceGameID) {
                values[id]?.setGames(collection.gameIDs.filter { $0 != sourceGameID } + [targetGameID])
            }
        }
    }

    private func requireLive(_ gameIDs: some Sequence<UUID>) throws {
        for id in gameIDs where try games.fetchGame(id: id) == nil { throw BuildOperationError.gameNotFound(id) }
    }

    private func update(_ id: UUID, _ change: (inout GameCollection) -> Void) throws {
        try lock.withLock {
            guard var collection = values[id] else { throw GameCollectionError.collectionNotFound(id) }
            change(&collection)
            values[id] = collection
        }
    }
}

/// Reads only the cheats of Builds the Build repository still has, so a Build moved to Recently
/// Deleted hides its cheats as the database does.
public final class InMemoryBuildCheatRepository: BuildCheatRepository, @unchecked Sendable {
    private let lock = NSLock()
    private let builds: InMemoryBuildRepository
    private var values: [UUID: BuildCheat] = [:]

    public init(builds: InMemoryBuildRepository) {
        self.builds = builds
    }

    public func fetchCheats(buildID: UUID) throws -> [BuildCheat] {
        guard try builds.fetchBuild(id: buildID) != nil else { return [] }
        return lock.withLock {
            values.values.filter { $0.buildID == buildID }
                .sorted { ($0.position, $0.createdAt, $0.id.uuidString) < ($1.position, $1.createdAt, $1.id.uuidString) }
        }
    }

    public func fetchCheat(id: UUID) throws -> BuildCheat? {
        guard let cheat = lock.withLock({ values[id] }), try builds.fetchBuild(id: cheat.buildID) != nil else { return nil }
        return cheat
    }

    public func insertCheat(_ cheat: BuildCheat) throws {
        guard try builds.fetchBuild(id: cheat.buildID) != nil else { throw BuildOperationError.buildNotFound(cheat.buildID) }
        lock.withLock { values[cheat.id] = cheat }
    }

    public func updateCheat(_ cheat: BuildCheat) throws {
        guard try fetchCheat(id: cheat.id) != nil else { throw BuildCheatError.cheatNotFound(cheat.id) }
        lock.withLock { values[cheat.id] = cheat }
    }

    public func deleteCheat(id: UUID) throws { _ = lock.withLock { values.removeValue(forKey: id) } }

    func removeCheats(buildID: UUID) { lock.withLock { values = values.filter { $0.value.buildID != buildID } } }

    /// Every cheat, including those of hidden Builds.
    public var all: [BuildCheat] { lock.withLock { Array(values.values) } }
}

public final class InMemoryPatchRecipeRepository: PatchRecipeRepository, @unchecked Sendable {
    private let lock = NSLock()
    private var values: [UUID: PatchRecipe] = [:]

    public init() {}

    public func insertPatchRecipe(_ recipe: PatchRecipe) throws { lock.withLock { values[recipe.id] = recipe } }

    public func fetchPatchRecipe(resultBuildID: UUID) throws -> PatchRecipe? {
        lock.withLock { values.values.first { $0.resultBuildID == resultBuildID } }
    }

    public func fetchPatchRecipes(baseBuildID: UUID) throws -> [PatchRecipe] {
        lock.withLock { values.values.filter { $0.baseBuildID == baseBuildID }.sorted { $0.createdAt < $1.createdAt } }
    }

    var all: [PatchRecipe] { lock.withLock { Array(values.values) } }
    func removeRecipe(resultBuildID: UUID) { lock.withLock { values = values.filter { $0.value.resultBuildID != resultBuildID } } }
}

public final class InMemoryAssetRepository: ManagedAssetInventoryRepository, @unchecked Sendable {
    private let lock = NSLock()
    private var values: [UUID: ManagedAsset] = [:]

    private let fingerprints: (any ImageFingerprintRepository)?

    public init(fingerprints: (any ImageFingerprintRepository)? = nil) { self.fingerprints = fingerprints }

    public func fetchAsset(id: UUID) throws -> ManagedAsset? { lock.withLock { values[id] } }

    public func fetchAssets() throws -> [ManagedAsset] {
        lock.withLock {
            values.values.sorted {
                $0.createdAt != $1.createdAt ? $0.createdAt < $1.createdAt : $0.id.uuidString < $1.id.uuidString
            }
        }
    }

    public func fetchSourceAsset(kind: ManagedAssetKind, sha256: String) throws -> ManagedAsset? {
        lock.withLock { values.values.first { $0.kind == kind && $0.contentSHA256 == sha256 } }
    }

    public func fetchAsset(relativePath: String) throws -> ManagedAsset? {
        lock.withLock { values.values.first { $0.relativePath == relativePath } }
    }

    /// Enforces the database's unique relative_path, so tests catch a second record for one file.
    public func insertAsset(_ asset: ManagedAsset) throws {
        try lock.withLock {
            if values.values.contains(where: { $0.relativePath == asset.relativePath && $0.id != asset.id }) {
                throw InMemoryRepositoryError.duplicateRelativePath(asset.relativePath)
            }
            values[asset.id] = asset
        }
    }
    public func updateMutableAsset(_ asset: ManagedAsset) throws { lock.withLock { values[asset.id] = asset } }
    public func deleteAsset(id: UUID) throws {
        let removed = lock.withLock { values.removeValue(forKey: id) }
        if let removed, removed.kind == .sourceImage,
           !lock.withLock({ values.values.contains { $0.kind == .sourceImage && $0.contentSHA256 == removed.contentSHA256 } }) {
            try fingerprints?.deleteFingerprint(imageSHA256: removed.contentSHA256)
        }
    }
}

public final class InMemorySettingsStore: SettingsStore, @unchecked Sendable {
    private struct Key: Hashable {
        let key: String
        let scope: SettingsScope
    }

    private let lock = NSLock()
    private var values: [Key: String] = [:]

    public init() {}

    public func valueJSON(key: String, scope: SettingsScope) throws -> String? {
        lock.withLock { values[Key(key: key, scope: scope)] }
    }

    public func setValueJSON(_ valueJSON: String, key: String, scope: SettingsScope) throws {
        lock.withLock { values[Key(key: key, scope: scope)] = valueJSON }
    }

    public func removeValue(key: String, scope: SettingsScope) throws {
        _ = lock.withLock { values.removeValue(forKey: Key(key: key, scope: scope)) }
    }
}

public enum InMemoryRepositoryError: Error, Equatable {
    case duplicateRelativePath(String)
    case invalidMetadataField(MetadataField)
}
