import Combine
import EmulationSession
import EmulatorApplication
import EmulatorDomain
import Foundation
import Importing
import Patching

/// The sizes a save can be exported at, as the buttons of the size prompt: every real size, smallest
/// first, from the smallest that holds the data to the most the cartridge's mapper reaches, with the
/// first marked minimum when it is smaller than the original, and the original marked as such.
struct SaveExportChoice: Identifiable {
    struct Entry: Identifiable {
        let title: String
        let size: SaveExportSize
        var id: String { title }
    }

    let profile: SaveProfile
    let entries: [Entry]
    var id: UUID { profile.id }

    init(profile: SaveProfile, options: SaveExportOptions) {
        self.profile = profile
        func text(_ bytes: Int) -> String { GBROMHeader.sizeDescription(bytes) }
        var entries: [Entry] = []
        for (index, bytes) in options.smallerSizes.enumerated() {
            entries.append(index == 0
                ? Entry(title: "\(text(bytes)) (minimum)", size: .minimized)
                : Entry(title: text(bytes), size: .custom(bytes: bytes)))
        }
        entries.append(Entry(title: "\(text(options.originalBytes)) (original)", size: .original))
        entries += options.largerSizes.map { Entry(title: text($0), size: .custom(bytes: $0)) }
        self.entries = entries
    }
}

@MainActor
final class GameDetailViewModel: ObservableObject {
    @Published private(set) var game: Game?
    @Published private(set) var builds: [Build] = []
    @Published private(set) var saveProfiles: [SaveProfile] = []
    @Published private(set) var otherGames: [Game] = []
    @Published private(set) var collections: [GameCollection] = []
    /// Every tag in the library, in name order.
    @Published private(set) var tags: [GameTag] = []
    @Published private(set) var errorMessage: String?
    @Published private(set) var infoMessage: String?
    /// Set once a move leaves this Game deleted, so the screen can close.
    @Published private(set) var gameRemoved = false
    /// Patches refused because they expect a different base, waiting on Apply Anyway.
    @Published var baseMismatch: PendingPatch?
    /// A deletion waiting on its confirmation, with everything it takes.
    @Published var pendingDeletion: DeletionPlan?
    /// Set while a save that can be exported at another size waits for the player to pick one.
    @Published var saveExportChoice: SaveExportChoice?
    /// Set while Export ROM asks what to bundle with the ROM.
    @Published var romExport: ROMExportViewModel?
    /// The exported ROM or save the share sheet is showing.
    @Published var sharedExport: SharedExport?
    @Published var selection = ItemSelection<LibraryDeletionTarget>()
    @Published var pendingBatchDeletion: BatchDeletionPlan?

    struct PendingPatch: Identifiable {
        let id = UUID()
        let urls: [URL]
        let build: Build
        let details: String
    }

    let gameID: UUID

    private let games: any GameRepository
    private let buildRepository: any BuildRepository
    private let profiles: any SaveProfileRepository
    private let buildOperations: BuildOperations
    private let createBlank: CreateBlankSaveProfile
    private let duplicateProfile: DuplicateSaveProfile
    private let badges: SetSaveProfileBadge
    private let renames: RenameSaveProfile
    private let deletion: LibraryDeletionOperations
    private let saveImporter: ImportBatterySave
    private let patchCreator: CreatePatchedBuild
    private let evictImage: EvictGeneratedImage
    private let artwork: GameArtwork
    private let variableMaps: AttachVariableMap
    private let saveReplacer: ReplaceBatterySave
    private let safetyCopyPutBack: PutBackSafetyCopy
    private let exporter: ExportLibraryFiles
    private let collectionOperations: GameCollectionOperations
    private let tagOperations: GameTagOperations

    init(
        gameID: UUID,
        games: any GameRepository,
        builds: any BuildRepository,
        profiles: any SaveProfileRepository,
        buildOperations: BuildOperations,
        createBlank: CreateBlankSaveProfile,
        duplicateProfile: DuplicateSaveProfile,
        badges: SetSaveProfileBadge,
        renames: RenameSaveProfile,
        deletion: LibraryDeletionOperations,
        importSave: ImportBatterySave,
        patchCreator: CreatePatchedBuild,
        evictImage: EvictGeneratedImage,
        artwork: GameArtwork,
        variableMaps: AttachVariableMap,
        replaceSave: ReplaceBatterySave,
        putBack: PutBackSafetyCopy,
        exporter: ExportLibraryFiles,
        collections: GameCollectionOperations,
        tags: GameTagOperations
    ) {
        self.gameID = gameID
        self.games = games
        self.buildRepository = builds
        self.profiles = profiles
        self.buildOperations = buildOperations
        self.createBlank = createBlank
        self.duplicateProfile = duplicateProfile
        self.badges = badges
        self.renames = renames
        self.deletion = deletion
        self.saveImporter = importSave
        self.patchCreator = patchCreator
        self.evictImage = evictImage
        self.artwork = artwork
        self.variableMaps = variableMaps
        self.saveReplacer = replaceSave
        self.safetyCopyPutBack = putBack
        self.exporter = exporter
        self.collectionOperations = collections
        self.tagOperations = tags
    }

    var preferredBuild: Build? {
        guard let preferred = game?.preferredBuildID else { return builds.first }
        return builds.first { $0.id == preferred } ?? builds.first
    }

    var statistics: GameStatistics? {
        guard let game else { return nil }
        return GameStatistics.rollup(games: [game], builds: builds, profiles: saveProfiles)[game.id]
    }

    /// The save Play uses when the Build names none: the Game's default, or else its oldest, as
    /// `ResolvePreferredSaveProfile` picks it.
    var defaultSaveProfile: SaveProfile? {
        saveProfiles.first { $0.id == game?.preferredSaveProfileID } ?? saveProfiles.first
    }

    /// The save Play starts, or nil before the Game has any.
    var playedSave: SaveProfile? {
        let own = preferredBuild?.preferredSaveProfileID
        return saveProfiles.first { $0.id == own } ?? defaultSaveProfile
    }

    /// The Build and save Play starts, without creating the blank profile Play makes when the
    /// Game has none.
    var playSummary: String? {
        guard let build = preferredBuild else { return nil }
        return "\(build.displayName) · \(playedSave?.title ?? "New Save")"
    }

    /// Whether the Game's page lists its Builds and saves, which one of each has no use for.
    var showsLists: Bool { builds.count > 1 || listedSaveProfiles.count > 1 || selection.isSelecting }

    /// The Builds with the one Play starts first.
    var listedBuilds: [Build] {
        let played = preferredBuild?.id
        return builds.filter { $0.id == played } + builds.filter { $0.id != played }
    }

    /// The listed saves with the one Play starts first.
    var savesWithPlayedFirst: [SaveProfile] {
        let played = playedSave?.id
        return listedSaveProfiles.filter { $0.id == played } + listedSaveProfiles.filter { $0.id != played }
    }

    /// The Builds that start with `profile` though Play doesn't mark it for them: the ones that pick
    /// it, and for the Game's preferred save, every other Build when the played one picks its own.
    func otherBuilds(playing profile: SaveProfile) -> String? {
        let others = builds.filter { $0.id != preferredBuild?.id }
        let picking = others.filter { $0.preferredSaveProfileID == profile.id }
        if !picking.isEmpty { return picking.map(\.displayName).formatted() }
        guard profile.id == defaultSaveProfile?.id, playedSave?.id != profile.id else { return nil }
        let following = others.filter { profileName(id: $0.preferredSaveProfileID) == nil }
        return following.isEmpty ? nil : following.map(\.displayName).formatted()
    }

    func reload() {
        do {
            guard let fetched = try games.fetchGame(id: gameID) else {
                gameRemoved = true
                builds = []
                saveProfiles = []
                selection.reconcile(with: [])
                return
            }
            game = fetched
            collections = try collectionOperations.fetchAll()
            builds = try buildRepository.fetchBuilds(gameID: gameID).sorted(by: Self.buildSort)
            saveProfiles = try profiles.fetchSaveProfiles(gameID: gameID).sorted {
                $0.createdAt < $1.createdAt
            }
            selection.reconcile(with: selectableItems)
            let library = try games.fetchGames()
            tags = GameTag.all(in: library)
            otherGames = library
                .filter { $0.id != gameID && $0.isOfSameFamily(as: fetched) }
                .sorted { $0.primaryTitle.localizedCaseInsensitiveCompare($1.primaryTitle) == .orderedAscending }
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func launchContext(build: Build? = nil, saveProfile: SaveProfile? = nil) throws -> LaunchContext {
        guard let selectedBuild = build ?? preferredBuild else {
            throw ResolvePreferredLaunchContextError.noBuilds(gameID)
        }
        let selectedProfile: SaveProfile
        if let saveProfile {
            selectedProfile = saveProfile
        } else {
            let resolver = ResolvePreferredSaveProfile(
                games: games,
                builds: buildRepository,
                profiles: profiles,
                createBlank: createBlank
            )
            selectedProfile = try resolver.execute(gameID: gameID, buildID: selectedBuild.id)
        }
        return LaunchContext(
            gameID: gameID,
            buildID: selectedBuild.id,
            saveProfileID: selectedProfile.id
        )
    }

    func buildName(id: UUID?) -> String? {
        guard let id else { return nil }
        return builds.first { $0.id == id }?.displayName
    }

    /// The Game's saves for a list, the one used most recently first. A save never played counts from
    /// when it was made. `saveProfiles` keeps its order, which the default-save fallback relies on.
    var recentSaveProfiles: [SaveProfile] {
        saveProfiles.sorted {
            let (lhs, rhs) = ($0.lastPlayedAt ?? $0.createdAt, $1.lastPlayedAt ?? $1.createdAt)
            return lhs == rhs ? $0.createdAt > $1.createdAt : lhs > rhs
        }
    }

    /// The saves listed on their own: every save except a safety copy whose save is still here,
    /// which is listed under that save instead.
    var listedSaveProfiles: [SaveProfile] {
        recentSaveProfiles.filter { !isKeptCopy($0) }
    }

    /// The safety copies kept of a save, most recent first.
    func keptCopies(of profile: SaveProfile) -> [SaveProfile] {
        recentSaveProfiles.filter { isKeptCopy($0) && $0.copiedFromProfileID == profile.id }
    }

    private func isKeptCopy(_ profile: SaveProfile) -> Bool {
        guard profile.safetyCopyKind != nil, let source = profile.copiedFromProfileID else { return false }
        return saveProfiles.contains { $0.id == source }
    }

    func putBack(_ copy: SaveProfile) {
        perform {
            let result = try safetyCopyPutBack.execute(copyID: copy.id)
            infoMessage = if let replaced = result.replacedSaveCopy {
                "Put back the save kept in \(copy.displayName). The save it replaced is in \(replaced.displayName)."
            } else {
                "Put back the save kept in \(copy.displayName)."
            }
        }
    }

    func profileName(id: UUID?) -> String? {
        guard let id else { return nil }
        return saveProfiles.first { $0.id == id }?.title
    }

    func setPreferredBuild(_ build: Build) {
        perform { try buildOperations.setPreferredBuild(gameID: gameID, buildID: build.id) }
    }

    func setPreferredSave(_ profile: SaveProfile) {
        perform { try buildOperations.setPreferredSaveProfile(gameID: gameID, profileID: profile.id) }
    }

    func setFavorite(_ isFavorite: Bool) {
        do {
            try buildOperations.setFavorite(gameID: gameID, isFavorite: isFavorite)
            reload()
            NotificationCenter.default.post(name: .libraryDidChange, object: nil)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func setMembership(in collection: GameCollection, _ isMember: Bool) throws {
        try collectionOperations.setMembership(of: gameID, in: collection.id, isMember)
        reload()
        NotificationCenter.default.post(name: .libraryDidChange, object: nil)
    }

    /// Creates a collection holding this Game.
    func createCollection(named name: String) throws {
        try collectionOperations.create(name: name, gameIDs: [gameID])
        reload()
        NotificationCenter.default.post(name: .libraryDidChange, object: nil)
    }

    func setTag(_ name: String, _ isTagged: Bool) throws {
        if isTagged {
            try tagOperations.add(name, to: [gameID])
        } else {
            try tagOperations.remove(name, from: [gameID])
        }
        reload()
        NotificationCenter.default.post(name: .libraryDidChange, object: nil)
    }

    func renameGame(to title: String) {
        do {
            try buildOperations.renameGame(gameID: gameID, title: title)
            reload()
            NotificationCenter.default.post(name: .libraryDidChange, object: nil)
        } catch BuildOperationError.invalidGameTitle {
            errorMessage = "A Game title can't be blank."
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func rename(_ build: Build, to displayName: String) {
        do {
            try buildOperations.renameBuild(buildID: build.id, displayName: displayName)
            reload()
        } catch BuildOperationError.invalidBuildName {
            errorMessage = "A Build name can’t be blank."
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Sharing a profile between Builds is this choice: each Build names the profile it plays.
    func setDefaultProfile(_ profile: SaveProfile?, for build: Build) {
        perform { try buildOperations.setPreferredSaveProfile(buildID: build.id, profileID: profile?.id) }
    }

    func createBlankProfile(name: String) {
        perform { _ = try createBlank.execute(gameID: gameID, name: name) }
    }

    func renameProfile(_ profile: SaveProfile, to name: String) {
        do {
            _ = try renames.execute(profileID: profile.id, name: name)
            reload()
        } catch SaveProfileOperationError.invalidProfileName {
            errorMessage = "A save name can’t be blank."
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func setBadge(_ badge: String, of profile: SaveProfile) {
        do {
            _ = try badges.execute(profileID: profile.id, badge: badge)
            reload()
        } catch SaveProfileOperationError.invalidBadge {
            errorMessage = "A badge is a single emoji."
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    var selectableItems: Set<LibraryDeletionTarget> {
        Set(builds.map { LibraryDeletionTarget(kind: .build, id: $0.id) }
            + saveProfiles.map { LibraryDeletionTarget(kind: .saveProfile, id: $0.id) })
    }

    func requestSelectedDeletion() {
        pendingBatchDeletion = deletion.planDeletion(of: selection.ids.intersection(selectableItems).sorted { $0.id.uuidString < $1.id.uuidString })
    }

    func confirm(_ batch: BatchDeletionPlan) {
        let result = deletion.delete(batch)
        reload()
        selection.ids = Set(result.skipped.map(\.target)).intersection(selectableItems)
        NotificationCenter.default.post(name: .libraryDidChange, object: nil)
        if let message = result.failureMessage(after: batch) { errorMessage = message }
    }

    func requestGameDeletion() {
        requestDeletion { try deletion.planGameDeletion(gameID: gameID) }
    }

    func requestDeletion(of build: Build) {
        requestDeletion { try deletion.planBuildDeletion(buildID: build.id) }
    }

    func requestDeletion(of profile: SaveProfile) {
        requestDeletion { try deletion.planProfileDeletion(profileID: profile.id) }
    }

    func confirm(_ plan: DeletionPlan) {
        perform { _ = try deletion.delete(plan) }
        NotificationCenter.default.post(name: .libraryDidChange, object: nil)
    }

    /// What goes along with the deletion, and where it waits.
    func deletionMessage(for plan: DeletionPlan) -> String {
        let records = plan.records
        var counts: [(Int, String)] = []
        if plan.kind == .game {
            counts = [(records.buildIDs.count, "Build"), (records.saveProfileIDs.count, "Save Profile")]
        }
        counts.append((records.saveStateIDs.count, "save state"))
        var along = counts.filter { $0.0 > 0 }.map { "\($0.0) \($0.1)\($0.0 == 1 ? "" : "s")" }
        var total = counts.reduce(0) { $0 + $1.0 }
        if plan.kind == .saveProfile,
           saveProfiles.first(where: { $0.id == records.saveProfileIDs.first })?.persistentSaveAssetID != nil {
            along.insert("the battery save", at: 0)
            total += 1
        }

        var sentences: [String] = []
        if !along.isEmpty {
            let list = along.formatted(.list(type: .and))
            let capitalized = list.prefix(1).uppercased() + String(list.dropFirst())
            sentences.append("\(capitalized) \(total == 1 ? "goes" : "go") with it.")
        }
        if !plan.dependentBuilds.isEmpty {
            let one = plan.dependentBuilds.count == 1
            let names = plan.dependentBuilds.map(\.displayName).formatted(.list(type: .and))
            sentences.append("\(names) \(one ? "is" : "are") patched from it, so \(one ? "it goes" : "they go") too.")
        }
        for game in plan.emptiedGames {
            sentences.append("\(game.primaryTitle) has no other Builds, so it goes too, with its Save Profiles.")
        }
        sentences.append("Recently Deleted in Settings keeps \(plan.kind == .game ? "everything" : "it") for 30 days.")
        return sentences.joined(separator: " ")
    }

    func duplicate(_ profile: SaveProfile) {
        let name = SaveProfileNaming.duplicateName(of: profile.displayName, existing: saveProfiles.map(\.displayName))
        perform { _ = try duplicateProfile.execute(sourceProfileID: profile.id, name: name) }
    }

    /// Copies a picked save file somewhere the import form can read it after the picker's access
    /// ends. The form imports it, then the copy is removed with `discardStagedSave`.
    func stageSave(from url: URL) -> SharedFile? {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let staged = directory.appendingPathComponent(url.lastPathComponent)
            try FileManager.default.copyItem(at: url, to: staged)
            return SharedFile(id: UUID(), url: staged, originalFilename: url.lastPathComponent, kind: .save)
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }

    func discardStagedSave(_ file: SharedFile) {
        try? FileManager.default.removeItem(at: file.url.deletingLastPathComponent())
        reload()
    }

    func replaceSave(of profile: SaveProfile, from url: URL) {
        perform {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let result = try saveReplacer.execute(profileID: profile.id, sourceURL: url)
            infoMessage = if let copy = result.safetyCopy {
                "Imported \(url.lastPathComponent) into \(profile.displayName). Its previous save is in \(copy.displayName)."
            } else {
                "Imported \(url.lastPathComponent) into \(profile.displayName)."
            }
        }
    }

    /// Goes straight to the share sheet when the Build has nothing to bundle with its ROM, and
    /// otherwise asks what to include first.
    func exportROM(of build: Build) {
        perform {
            let export = try ROMExportViewModel(
                build: build, saves: listedSaveProfiles.filter { $0.persistentSaveAssetID != nil },
                preferredSaveID: build.preferredSaveProfileID ?? defaultSaveProfile?.id, exporter: exporter
            )
            if export.hasChoices {
                romExport = export
            } else {
                sharedExport = SharedExport(file: try ExportedFile { try exporter.exportROM(buildID: build.id, to: $0) })
            }
        }
    }

    /// A save that can be exported at another size asks which size first. Any other save goes
    /// straight to the share sheet.
    func exportSave(of profile: SaveProfile) {
        perform {
            let options = try exporter.saveExportOptions(profileID: profile.id)
            guard options.hasChoices else {
                try share(profile, size: .original)
                return
            }
            saveExportChoice = SaveExportChoice(profile: profile, options: options)
        }
    }

    func exportSave(of profile: SaveProfile, size: SaveExportSize) {
        perform { try share(profile, size: size) }
    }

    private func share(_ profile: SaveProfile, size: SaveExportSize) throws {
        sharedExport = SharedExport(file: try ExportedFile {
            try exporter.exportSave(profileID: profile.id, to: $0, size: size)
        })
    }

    func attachVariableMap(from url: URL, to build: Build) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let map = try variableMaps.execute(buildID: build.id, sourceURL: url)
            infoMessage = "Attached \(map.originalFilename) to \(build.displayName)."
        } catch AttachVariableMapError.unrecognizedFormat {
            errorMessage = "\(url.lastPathComponent) isn’t a GB Studio globals file or a symbol file."
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func applyPatches(_ urls: [URL], to build: Build, ignoringBaseMismatch: Bool = false) {
        guard !urls.isEmpty else { return }
        let scoped = urls.map { $0.startAccessingSecurityScopedResource() }
        defer {
            for (url, didStart) in zip(urls, scoped) where didStart {
                url.stopAccessingSecurityScopedResource()
            }
        }
        do {
            let naming = urls.map { FilenameMetadataParser.parse(filename: $0.lastPathComponent) }
            let displayName: String
            let metadata: BuildImportMetadata
            if let first = naming.first, naming.count == 1 {
                displayName = BuildNaming.distinctName(
                    BuildNaming.patchBuildName(for: first, gameTitle: game?.primaryTitle),
                    existing: builds.map(\.displayName),
                    addedAt: .now
                )
                metadata = BuildNaming.patchMetadata(for: first)
            } else {
                displayName = BuildNaming.distinctName(
                    urls.map { $0.deletingPathExtension().lastPathComponent }.joined(separator: " + "),
                    existing: builds.map(\.displayName),
                    addedAt: .now
                )
                metadata = BuildImportMetadata()
            }
            let patched = try patchCreator.execute(.init(
                gameID: gameID,
                baseBuildID: build.id,
                patches: urls.map { .init(url: $0, ignoreBaseMismatch: ignoringBaseMismatch) },
                displayName: displayName,
                makePreferred: true,
                metadata: metadata,
                suggestedDisplayName: displayName
            ))
            reload()
            infoMessage = "Created \(patched.displayName) from \(build.displayName)."
        } catch let error as PatchError where error.baseMismatchDescription != nil {
            baseMismatch = PendingPatch(urls: urls, build: build, details: error.baseMismatchDescription ?? "")
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func removeGeneratedImage(of build: Build) {
        perform {
            let removed = try evictImage.execute(buildID: build.id)
            infoMessage = removed
                ? "Removed the generated image. The next launch rebuilds it and checks its hash."
                : "The generated image wasn’t cached. The next launch rebuilds it."
        }
    }

    func setArtwork(from url: URL) {
        perform {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            try artwork.set(gameID: gameID, fileAt: url)
        }
    }

    func setArtwork(_ data: Data, fileExtension: String) {
        perform { try artwork.set(gameID: gameID, imageData: data, fileExtension: fileExtension) }
    }

    func removeArtwork() {
        perform { try artwork.remove(gameID: gameID) }
    }

    func setBase(_ build: Build, isBase: Bool) {
        perform { try buildOperations.setBase(buildID: build.id, isBase: isBase) }
    }

    /// The review step's first selection; when it can't be worked out, nothing is selected.
    func suggestedCarryOver(promoting build: Build) -> GameCarryOver {
        (try? buildOperations.suggestedCarryOver(promoting: build.id)) ?? .nothing
    }

    func suggestedCarryOver(mergingInto target: Game) -> GameCarryOver {
        (try? buildOperations.suggestedCarryOver(merging: gameID, into: target.id)) ?? .nothing
    }

    func promote(_ build: Build, title: String, mode: ReorganizationMode, carryOver: GameCarryOver) {
        perform {
            let newGame = try buildOperations.promoteBuild(buildID: build.id, title: title, mode: mode, carryOver: carryOver)
            infoMessage = "\(build.displayName) is now the Game \(newGame.primaryTitle)."
        }
    }

    func merge(into target: Game, mode: ReorganizationMode, carryOver: GameCarryOver) {
        do {
            try buildOperations.mergeGame(sourceGameID: gameID, into: target.id, mode: mode, carryOver: carryOver)
            reload()
            infoMessage = "Merged into \(target.primaryTitle)."
        } catch BuildOperationError.duplicateImagesInTarget(let buildIDs) {
            let names = buildIDs.compactMap { buildName(id: $0) }.formatted(.list(type: .and))
            errorMessage = "\(target.primaryTitle) already has the same ROM as \(names). Move can’t combine them without losing that Build’s save states. Use Copy, or remove one first."
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func report(_ error: Error) {
        errorMessage = error.localizedDescription
    }

    func clearMessages() {
        errorMessage = nil
        infoMessage = nil
    }

    private func requestDeletion(_ plan: () throws -> DeletionPlan) {
        do {
            pendingDeletion = try plan()
        } catch {
            errorMessage = deletion.failureMessage(for: error)
        }
    }

    private func perform(_ operation: () throws -> Void) {
        do {
            try operation()
            reload()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// The Base first, then newest first: higher versions, then Builds without a version, most
    /// recently added first.
    nonisolated static func buildSort(_ lhs: Build, _ rhs: Build) -> Bool {
        if lhs.isBase != rhs.isBase { return lhs.isBase }
        switch (lhs.versionSortKey, rhs.versionSortKey) {
        case let (left?, right?) where left != right: return left > right
        case (_?, nil): return true
        case (nil, _?): return false
        default: return lhs.createdAt > rhs.createdAt
        }
    }
}
