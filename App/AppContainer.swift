import AssetStorage
import EmulationCore
import EmulationSession
import EmulatorApplication
import EmulatorDomain
import Foundation
import GameIdentity
import GameplayInput
import Importing
import MGBAAdapter
import Patching
import PersistenceGRDB
import QuickPlay
import SameBoyAdapter
import ToolchainDetection

@MainActor
final class AppContainer {
    let fileStore: ManagedFileStore
    let sharedFileInbox: SharedFileInbox
    let integrityChecker: ManagedAssetIntegrityChecker
    let database: AppDatabase
    let repositories: GRDBRepositorySet
    /// No-Intro's known dumps, bundled with the app. Nil only if the bundled file is unreadable,
    /// which its tests rule out; imports then go unmatched.
    let knownDumps: KnownDumpIndex?

    let importAnalyzer: ROMImportAnalyzer
    let importCommitter: ImportCommitter
    let buildOperations: BuildOperations
    let collections: GameCollectionOperations
    let tags: GameTagOperations
    let buildCheats: BuildCheatOperations
    let createBlankSaveProfile: CreateBlankSaveProfile
    let duplicateSaveProfile: DuplicateSaveProfile
    let setSaveProfileBadge: SetSaveProfileBadge
    let renameSaveProfile: RenameSaveProfile
    let libraryDeletion: LibraryDeletionOperations
    /// Prints kept in each Game's Captures.
    let printCaptures: PrintCaptures
    let recordingCaptures: RecordingCaptures
    let shareRecording: ShareRecording
    let screenshotCaptures: ScreenshotCaptures
    let importBatterySave: ImportBatterySave
    let replaceBatterySave: ReplaceBatterySave
    let acceptDamagedSave: AcceptDamagedSave
    let putBackSafetyCopy: PutBackSafetyCopy
    let preferredLaunchResolver: ResolvePreferredLaunchContext
    let patchCreator: CreatePatchedBuild
    let launchImageResolver: ResolveImageForLaunch
    let exportFiles: ExportLibraryFiles
    /// Where backups land: Documents/Exports, which Files shows in the Press Any folder.
    let exportsDirectory: URL
    let toolchainRefresh: RefreshToolchainReports
    let attachVariableMap: AttachVariableMap
    let saveCompatibility: AssessSaveCompatibility
    let chooseSaveForBuild: ChooseSaveForBuild
    let pinGBStudioBuildToSave: PinGBStudioBuildToSave
    let migrateGBStudioSave: MigrateGBStudioSave
    let evictGeneratedImage: EvictGeneratedImage
    let gameArtwork: GameArtwork
    private let artworkProvider: (any ArtworkProvider)?
    /// Tests await a lookup through here; the app only starts them.
    private(set) var artworkTasks: [UUID: Task<Void, Never>] = [:]
    private(set) var backgroundMaintenance: Task<Void, Error>?
    let quickPlayWorkspace: QuickPlayWorkspace
    let quickPlayPromoter: PromoteQuickPlay
    let coreRegistry: CoreRegistry
    let settingsResolver: SettingsResolver
    let launchHistory: SessionLaunchHistory
    /// Plus ownership. Model, Timed States, and Auto State and print history follow it; changing a
    /// preset setting by hand needs it.
    let plus: PlusStore
    /// Files an import or the running game is using, which cache trimming and Check Library Files
    /// leave alone.
    let inFlightFiles = InFlightFiles()

    private(set) var activeSession: EmulationSession?
    private var activeContext: LaunchContext?
    /// The open game and the one it is linked to, from when they are linked until either closes.
    private var linkedGames: LinkedGames?
    /// The recording the reopened session was making when iOS ended the app, held out of launch
    /// recovery until the next game starts and settles whether it carries on.
    private var recordingLeftOpen: RecordingLeftOpen?

    var storageUsage: MeasureLibraryStorage {
        MeasureLibraryStorage(assets: repositories.assets, assetStore: fileStore)
    }

    var libraryBackup: LibraryBackupService {
        LibraryBackupService(repository: repositories.backup, assetStore: fileStore, inFlight: inFlightFiles)
    }

    func clearPatchedROMCache() throws {
        let activeBuildID: UUID?
        switch activeSession?.state {
        case .loading(let context), .running(let context), .paused(let context):
            activeBuildID = context.buildID
        default:
            activeBuildID = nil
        }
        try ClearPatchedROMCache(assets: repositories.assets, builds: repositories.builds,
            recipes: repositories.patchRecipes, assetStore: fileStore, inFlight: inFlightFiles)
            .execute(activeBuildID: activeBuildID)
    }

    static func live(fileManager: FileManager = .default) throws -> AppContainer {
        let support = try fileManager.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        var root = ApplicationDataLocation.root(in: support)
        #if DEBUG
        // UI tests use separate libraries while file handoff still follows the production path.
        if let value = UserDefaults.standard.string(forKey: "UITestLibrary"),
           let id = UUID(uuidString: value) {
            root = root.appendingPathComponent("UITests/\(id.uuidString)", isDirectory: true)
        }
        #endif
        removeEmptyInbox()
        return try AppContainer(rootURL: root, plus: .live(), artworkProvider: LibretroArtworkProvider())
    }

    /// Production services are supplied by `live`; tests use StoreKit and artwork networking
    /// only when those services are injected.
    init(rootURL: URL, plus: PlusStore? = nil, artworkProvider: (any ArtworkProvider)? = nil) throws {
        self.plus = plus ?? .fixed(ownsPlus: false)
        self.artworkProvider = artworkProvider
        fileStore = try ManagedFileStore(rootURL: rootURL)
        sharedFileInbox = SharedFileInbox(store: fileStore)
        database = try AppDatabase(url: rootURL.appendingPathComponent("Library.sqlite"))
        try database.migrate()
        repositories = database.makeRepositories()

        integrityChecker = ManagedAssetIntegrityChecker(assets: repositories.assets, assetStore: fileStore,
            inFlight: inFlightFiles)
        knownDumps = try? KnownDumpIndex.bundled()
        importAnalyzer = ROMImportAnalyzer(builds: repositories.builds, games: repositories.games,
            assets: repositories.assets, fingerprints: repositories.fingerprints,
            toolchainReports: repositories.toolchainReports,
            assetStore: fileStore, knownDumps: knownDumps)
        importCommitter = ImportCommitter(
            games: repositories.games,
            builds: repositories.builds,
            assets: repositories.assets,
            toolchainReports: repositories.toolchainReports,
            fingerprints: repositories.fingerprints,
            assetStore: fileStore,
            transactions: repositories.transactions,
            inFlight: inFlightFiles
        )
        let releaseGBStudioPins = ReleaseGBStudioPins(builds: repositories.builds, reports: repositories.toolchainReports)
        buildOperations = BuildOperations(
            games: repositories.games,
            builds: repositories.builds,
            profiles: repositories.saveProfiles,
            states: repositories.saveStates,
            recipes: repositories.patchRecipes,
            cheats: repositories.cheats,
            collections: repositories.collections,
            assets: repositories.assets,
            assetStore: fileStore,
            transactions: repositories.transactions,
            releasePins: releaseGBStudioPins
        )
        collections = GameCollectionOperations(collections: repositories.collections, transactions: repositories.transactions)
        tags = GameTagOperations(games: repositories.games, transactions: repositories.transactions)
        buildCheats = BuildCheatOperations(
            builds: repositories.builds,
            cheats: repositories.cheats,
            transactions: repositories.transactions
        )
        createBlankSaveProfile = CreateBlankSaveProfile(
            games: repositories.games,
            profiles: repositories.saveProfiles
        )
        setSaveProfileBadge = SetSaveProfileBadge(profiles: repositories.saveProfiles)
        renameSaveProfile = RenameSaveProfile(profiles: repositories.saveProfiles)
        libraryDeletion = LibraryDeletionOperations(
            games: repositories.games,
            builds: repositories.builds,
            profiles: repositories.saveProfiles,
            states: repositories.saveStates,
            captures: repositories.captures,
            recipes: repositories.patchRecipes,
            deletions: repositories.deletions,
            assetStore: fileStore,
            transactions: repositories.transactions,
            settings: SettingsResolver(store: repositories.settings)
        )
        let ownership = self.plus.ownership
        printCaptures = PrintCaptures(
            captures: repositories.captures,
            assets: repositories.assets,
            assetStore: fileStore,
            transactions: repositories.transactions,
            deletion: libraryDeletion,
            settings: SettingsResolver(store: repositories.settings),
            keepsPrintHistory: { ownership.keepsHistory }
        )
        recordingCaptures = RecordingCaptures(
            captures: repositories.captures,
            assets: repositories.assets,
            assetStore: fileStore,
            transactions: repositories.transactions
        )
        shareRecording = ShareRecording(
            recordings: recordingCaptures, builds: repositories.builds, games: repositories.games
        )
        let keptPrints = printCaptures
        screenshotCaptures = ScreenshotCaptures(
            captures: repositories.captures,
            assets: repositories.assets,
            assetStore: fileStore,
            transactions: repositories.transactions,
            deletion: libraryDeletion,
            keptCaptures: { keptPrints.keptPrints() }
        )
        duplicateSaveProfile = DuplicateSaveProfile(
            profiles: repositories.saveProfiles,
            assets: repositories.assets,
            assetStore: fileStore
        )
        importBatterySave = ImportBatterySave(
            games: repositories.games,
            profiles: repositories.saveProfiles,
            assets: repositories.assets,
            assetStore: fileStore,
            releasePins: releaseGBStudioPins
        )
        replaceBatterySave = ReplaceBatterySave(
            profiles: repositories.saveProfiles,
            assets: repositories.assets,
            assetStore: fileStore
        )
        acceptDamagedSave = AcceptDamagedSave(
            profiles: repositories.saveProfiles,
            assets: repositories.assets,
            assetStore: fileStore
        )
        putBackSafetyCopy = PutBackSafetyCopy(
            profiles: repositories.saveProfiles,
            assets: repositories.assets,
            assetStore: fileStore
        )
        preferredLaunchResolver = ResolvePreferredLaunchContext(
            games: repositories.games,
            builds: repositories.builds,
            profiles: repositories.saveProfiles
        )
        let volume = rootURL
        let trimCache = TrimPatchedROMCache(
            assets: repositories.assets,
            builds: repositories.builds,
            recipes: repositories.patchRecipes,
            profiles: repositories.saveProfiles,
            states: repositories.saveStates,
            assetStore: fileStore,
            inFlight: inFlightFiles,
            freeBytes: {
                try volume.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
                    .volumeAvailableCapacityForImportantUsage
            }
        )
        patchCreator = CreatePatchedBuild(
            games: repositories.games,
            builds: repositories.builds,
            recipes: repositories.patchRecipes,
            assets: repositories.assets,
            toolchainReports: repositories.toolchainReports,
            assetStore: fileStore,
            transactions: repositories.transactions,
            trimCache: trimCache,
            inFlight: inFlightFiles
        )
        launchImageResolver = ResolveImageForLaunch(
            builds: repositories.builds,
            recipes: repositories.patchRecipes,
            assets: repositories.assets,
            assetStore: fileStore,
            trimCache: trimCache,
            inFlight: inFlightFiles
        )
        exportFiles = ExportLibraryFiles(
            games: repositories.games,
            builds: repositories.builds,
            profiles: repositories.saveProfiles,
            maps: repositories.variableMaps,
            assets: repositories.assets,
            assetStore: fileStore,
            images: launchImageResolver,
            knownDumps: knownDumps
        )
        exportsDirectory = URL.documentsDirectory.appendingPathComponent("Exports", isDirectory: true)
        toolchainRefresh = RefreshToolchainReports(
            reports: repositories.toolchainReports,
            images: launchImageResolver,
            detect: { ToolchainDetectorRegistry.standard.detect(image: $0, system: $1) }
        )
        attachVariableMap = AttachVariableMap(
            builds: repositories.builds,
            maps: repositories.variableMaps,
            assets: repositories.assets,
            assetStore: fileStore,
            transactions: repositories.transactions,
            inFlight: inFlightFiles
        )
        saveCompatibility = AssessSaveCompatibility(
            builds: repositories.builds,
            profiles: repositories.saveProfiles,
            reports: repositories.toolchainReports,
            images: launchImageResolver,
            assetStore: fileStore
        )
        chooseSaveForBuild = ChooseSaveForBuild(
            games: repositories.games,
            builds: repositories.builds,
            profiles: repositories.saveProfiles,
            assets: repositories.assets,
            assetStore: fileStore
        )
        pinGBStudioBuildToSave = PinGBStudioBuildToSave(
            builds: repositories.builds,
            profiles: repositories.saveProfiles,
            reports: repositories.toolchainReports
        )
        evictGeneratedImage = EvictGeneratedImage(
            builds: repositories.builds,
            assets: repositories.assets,
            assetStore: fileStore
        )
        gameArtwork = GameArtwork(
            games: repositories.games,
            assets: repositories.assets,
            assetStore: fileStore,
            transactions: repositories.transactions,
            settings: repositories.settings
        )
        quickPlayWorkspace = QuickPlayWorkspace(
            profiles: repositories.saveProfiles,
            assets: repositories.assets,
            assetStore: fileStore
        )
        quickPlayPromoter = PromoteQuickPlay(
            analyzer: importAnalyzer,
            committer: importCommitter,
            workspace: quickPlayWorkspace,
            builds: repositories.builds,
            profiles: repositories.saveProfiles,
            states: repositories.saveStates,
            assets: repositories.assets,
            assetStore: fileStore,
            prints: printCaptures,
            recordings: recordingCaptures,
            screenshots: screenshotCaptures
        )
        coreRegistry = CoreRegistry(factories: [
            SameBoyCoreFactory(knockAnswer: KnockAnswer(name: AppBrand.nameForGames, version: AppBrand.version)),
            MGBACoreFactory(),
        ])
        let bootSaveProbe = ProbeBootSave(
            images: launchImageResolver,
            cores: ResolveCoreForBuild(builds: repositories.builds, registry: coreRegistry)
        )
        migrateGBStudioSave = MigrateGBStudioSave(
            builds: repositories.builds,
            games: repositories.games,
            profiles: repositories.saveProfiles,
            maps: repositories.variableMaps,
            assets: repositories.assets,
            assetStore: fileStore,
            images: launchImageResolver,
            saves: PersistentSaveService(
                profiles: repositories.saveProfiles, assets: repositories.assets, assetStore: fileStore
            ),
            bootSave: { try bootSaveProbe.execute(buildID: $0, system: $1) }
        )
        settingsResolver = SettingsResolver(store: ScreenshotScene.settingsStore(repositories.settings))
        launchHistory = SessionLaunchHistory(store: repositories.settings)

        // Nothing has started yet, so this cleanup can't reach a Quick Play session, import or
        // game in progress. Cleanup that runs alongside them goes through inFlightFiles.
        _ = try? QuickPlayRetention(assetStore: fileStore).removeExpiredSessions()
        _ = try? libraryDeletion.purgeExpired()
        // Trim the patched ROM cache if space is short, and backfill source-image evidence, off
        // the main thread. Unreadable files are retried next launch; import suggestions use only
        // the records already filled.
        let fillSHA1 = FillImageSHA1(builds: repositories.builds, assetStore: fileStore)
        let fillFingerprints = imageFingerprintFiller
        let metadataRefresh = knownDumps.map {
            RefreshKnownDumpMetadata(builds: repositories.builds, settings: repositories.settings,
                index: $0, transactions: repositories.transactions)
        }
        let clearGBDKRevisions = ClearGBDKHeaderRevisions(builds: repositories.builds, assets: repositories.assets,
            reports: repositories.toolchainReports, images: launchImageResolver, knownDumps: knownDumps,
            transactions: repositories.transactions)
        let fillVersions = FillFilenameVersions(builds: repositories.builds, assets: repositories.assets,
            knownDumps: knownDumps, transactions: repositories.transactions)
        let recordings = recordingCaptures
        let launchedAt = Date()
        let leftOpen = (try? launchHistory.reopeningContext()).flatMap {
            recordings.leftOpen(reopening: $0, startedBefore: launchedAt)
        }
        recordingLeftOpen = leftOpen
        backgroundMaintenance = Task.detached(priority: .utility) {
            recordings.recoverUnfinished(startedBefore: launchedAt, except: leftOpen?.id)
            _ = try? trimCache.execute()
            _ = try? fillSHA1.execute()
            _ = try? fillFingerprints.execute()
            try metadataRefresh?.execute()
            // After the No-Intro refresh, which can replace a header Revision with No-Intro's.
            try clearGBDKRevisions.execute()
            try fillVersions.execute()
        }
        try? fileStore.removeStagedFiles()
    }

    /// Rebuilds the fingerprints Import Review matches a new Build to its Game with. A backup leaves
    /// them out, so a restore runs this too instead of waiting for the next launch.
    var imageFingerprintFiller: FillImageFingerprints {
        FillImageFingerprints(assets: repositories.assets, fingerprints: repositories.fingerprints, assetStore: fileStore)
    }

    /// iOS leaves Documents/Inbox behind after handing over a shared file, and Files would show it
    /// in the Press Any folder. Each receipt removes its own copy, so an empty one can go. Only
    /// launch sweeps it: Documents isn't under a container's root, and tests share it.
    private static func removeEmptyInbox() {
        let inbox = URL.documentsDirectory.appendingPathComponent("Inbox", isDirectory: true)
        guard let contents = try? FileManager.default.contentsOfDirectory(atPath: inbox.path), contents.isEmpty else { return }
        try? FileManager.default.removeItem(at: inbox)
    }

    /// The file behind a Game's artwork, or nil when it has none or the file is missing.
    func artworkURL(for game: Game) -> URL? {
        guard let assetID = game.artworkAssetID,
              let asset = try? repositories.assets.fetchAsset(id: assetID),
              let url = try? fileStore.managedURL(relativePath: asset.relativePath),
              fileStore.fileExists(at: url) else { return nil }
        return url
    }

    /// The import is already committed. Artwork failure leaves it playable and retryable from
    /// the Game's artwork menu; a chosen image is never rechecked automatically.
    func fetchArtworkAfterImport(_ build: Build) {
        guard let artworkProvider, artworkTasks[build.id] == nil,
              let request = artworkLookup(gameID: build.gameID, importedBuild: build) else { return }
        let automatic = FindMissingGameArtwork(games: repositories.games, artwork: gameArtwork,
            settings: repositories.settings, providers: [artworkProvider], transactions: repositories.transactions)
        artworkTasks[build.id] = Task(priority: .utility) { [weak self] in
            defer { self?.artworkTasks[build.id] = nil }
            if (try? await automatic.execute(gameID: build.gameID, lookup: request.lookup,
                expectedPreferredBuildID: request.preferredBuildID)) == true {
                NotificationCenter.default.post(name: .libraryDidChange, object: nil)
            }
        }
    }

    /// Explicit checks work even when automatic artwork is off, and don't save the download.
    func findArtwork(gameID: UUID) async throws -> ProvidedArtwork? {
        guard let artworkProvider, let request = artworkLookup(gameID: gameID) else { return nil }
        return try await artworkProvider.artwork(for: request.lookup)
    }

    func proposeImportArtwork(_ plan: ROMImportPlan) async throws -> ImportArtworkProposal? {
        guard let artworkProvider,
              try AutomaticArtworkSetting(store: repositories.settings).load() else { return nil }
        let gameID: UUID?
        switch plan.disposition {
        case .createGame: gameID = nil
        case .addBuild(let id): gameID = id
        case .duplicateExisting: return nil
        }
        let game = try gameID.flatMap { try repositories.games.fetchGame(id: $0) }
        if gameID != nil, game == nil { return nil }
        let incoming = Build(id: plan.analysis.transactionID, gameID: gameID ?? plan.analysis.transactionID,
            system: plan.analysis.header.system, displayName: plan.buildDisplayName,
            imageAssetID: plan.analysis.transactionID, imageSHA256: plan.analysis.sha256,
            imageSHA1: plan.analysis.imageSHA1, sourceKind: .importedImage,
            baseGameReference: plan.baseGameReference, createdAt: .distantPast, modifiedAt: .distantPast)
        let builds = try gameID.map { try repositories.builds.fetchBuilds(gameID: $0) } ?? []
        let incomingIsPreferred = gameID == nil || plan.markAsPreferred
        let preferred = incomingIsPreferred ? incoming : builds.first { $0.id == game?.preferredBuildID }
        let ordered = [preferred, incoming].compactMap { $0 } + builds
        guard let lookup = artworkLookup(in: ordered) else { return nil }
        let provided: ProvidedArtwork?
        if let game {
            provided = try await missingArtworkFinder.find(gameID: game.id, lookup: lookup,
                expectedPreferredBuildID: game.preferredBuildID)
        } else {
            provided = try await artworkProvider.artwork(for: lookup)
        }
        try Task.checkCancellation()
        guard let provided, try AutomaticArtworkSetting(store: repositories.settings).load() else { return nil }
        return ImportArtworkProposal(artwork: provided, destinationGameID: gameID,
            preferredBuildID: game?.preferredBuildID, incomingIsPreferred: incomingIsPreferred)
    }

    func applyImportArtworkProposal(_ result: ROMImportResult, _ proposal: ImportArtworkProposal) throws {
        guard result.createdNewBuild,
              proposal.destinationGameID.map({ $0 == result.build.gameID }) ?? result.createdNewGame else { return }
        let preferred = proposal.incomingIsPreferred ? result.build.id : proposal.preferredBuildID
        try missingArtworkFinder.apply(proposal.artwork, gameID: result.build.gameID, expectedPreferredBuildID: preferred)
    }

    struct MissingArtworkProgress: Sendable {
        let total: Int
        var checked = 0
        var found = 0
        var failed = 0
        var serviceUnavailable = 0
    }

    struct MissingArtworkProposal: Identifiable, Sendable {
        let id: UUID
        let gameTitle: String
        let preferredBuildID: UUID?
        let artworkChoice: String?
        let imageURL: URL
        let provenance: ArtworkProvenance
    }

    struct MissingArtworkSearch: Sendable {
        let progress: MissingArtworkProgress
        let proposals: [MissingArtworkProposal]
    }

    private var missingArtworkFinder: FindMissingGameArtwork {
        FindMissingGameArtwork(games: repositories.games, artwork: gameArtwork,
            settings: repositories.settings, providers: artworkProvider.map { [$0] } ?? [],
            transactions: repositories.transactions)
    }

    func findMissingArtwork(proposalDirectory: URL,
                            onProgress: (MissingArtworkProgress) -> Void = { _ in }) async throws -> MissingArtworkSearch {
        let games = try repositories.games.fetchGames().filter { $0.artworkAssetID == nil }
        let finder = missingArtworkFinder
        try FileManager.default.createDirectory(at: proposalDirectory, withIntermediateDirectories: true)
        var progress = MissingArtworkProgress(total: games.count)
        var proposals: [MissingArtworkProposal] = []
        onProgress(progress)
        for game in games {
            try Task.checkCancellation()
            if let request = artworkLookup(gameID: game.id) {
                do {
                    let choice = try gameArtwork.choiceToken(gameID: game.id)
                    if let provided = try await finder.find(gameID: game.id, lookup: request.lookup,
                        expectedPreferredBuildID: request.preferredBuildID, trigger: .userRequested) {
                        try Task.checkCancellation()
                        let image = try ArtworkImage.downscaled(provided.data, fileExtension: provided.fileExtension)
                        let url = proposalDirectory.appendingPathComponent(game.id.uuidString).appendingPathExtension("png")
                        try image.data.write(to: url, options: .atomic)
                        proposals.append(MissingArtworkProposal(id: game.id, gameTitle: game.primaryTitle,
                            preferredBuildID: request.preferredBuildID, artworkChoice: choice,
                            imageURL: url, provenance: provided.provenance))
                        progress.found += 1
                    }
                } catch is CancellationError {
                    throw CancellationError()
                } catch let error as ArtworkDownloadError where error.isServiceUnavailable {
                    try Task.checkCancellation()
                    progress.serviceUnavailable += 1
                } catch {
                    try Task.checkCancellation()
                    progress.failed += 1
                }
            }
            progress.checked += 1
            onProgress(progress)
            await Task.yield()
        }
        return MissingArtworkSearch(progress: progress, proposals: proposals)
    }

    func applyMissingArtwork(_ proposal: MissingArtworkProposal) throws -> Bool {
        let provided = ProvidedArtwork(data: try fileStore.readData(at: proposal.imageURL), fileExtension: "png",
            provenance: proposal.provenance)
        return try missingArtworkFinder.apply(provided, gameID: proposal.id,
            expectedPreferredBuildID: proposal.preferredBuildID, trigger: .userRequested,
            expectedArtworkChoice: proposal.artworkChoice)
    }

    private func artworkLookup(gameID: UUID, importedBuild: Build? = nil) -> (lookup: ArtworkLookup, preferredBuildID: UUID?)? {
        guard let game = try? repositories.games.fetchGame(id: gameID),
              let builds = try? repositories.builds.fetchBuilds(gameID: gameID) else { return nil }
        let preferred = builds.first { $0.id == game.preferredBuildID }
        let ordered = [preferred, importedBuild].compactMap { $0 } + builds
        guard let lookup = artworkLookup(in: ordered) else { return nil }
        return (lookup, game.preferredBuildID)
    }

    private func artworkLookup(in builds: [Build]) -> ArtworkLookup? {
        guard let knownDumps else { return nil }
        var visited: Set<UUID> = []
        for build in builds where visited.insert(build.id).inserted {
            if let lookup = knownDumps.artworkLookup(for: build, lookup: { try? repositories.builds.fetchBuild(id: $0) }) {
                return lookup
            }
        }
        return nil
    }

    /// Checks one cheat's codes with the core that plays the Build, without applying them, and
    /// returns the index of the first it can't read. With no core that takes cheats, none reads.
    func cheatCodeChecker(buildID: UUID) -> ([String]) -> Int? {
        guard let build = try? repositories.builds.fetchBuild(id: buildID) else { return { _ in 0 } }
        let factory = build.corePin.flatMap { try? coreRegistry.factory(for: $0.descriptor) }
            ?? (try? coreRegistry.latestFactory(system: build.system))
        guard let core = try? factory?.makeCore(), let cheats = core as? any CheatCapability else { return { _ in 0 } }
        return { cheats.firstUnreadableCode(in: $0) }
    }

    /// Without `recordsLaunch` the game isn't the one that reopens or recovers with the app.
    func makeEmulationSession(recordsLaunch: Bool = true) -> EmulationSession {
        let ownership = plus.ownership
        return EmulationSession(
            builds: repositories.builds,
            profiles: repositories.saveProfiles,
            states: repositories.saveStates,
            assets: repositories.assets,
            assetStore: fileStore,
            imageResolver: launchImageResolver,
            coreRegistry: coreRegistry,
            settings: settingsResolver,
            launchHistory: recordsLaunch ? launchHistory : nil,
            transactions: repositories.transactions,
            thumbnails: PNGFrameEncoder(),
            deletion: libraryDeletion,
            inFlight: inFlightFiles,
            cheats: repositories.cheats,
            keepsAutoStateHistory: { ownership.keepsHistory },
            writesTimedStates: { ownership.isOwned },
            choosesHardwareModel: { ownership.appliesHardwareModel },
            drawsSuperGameBoyBorders: { ownership.drawsSuperGameBoyBorders }
        )
    }

    /// Stops any running library session first, since its final battery flush decides whether
    /// the new context's Auto State is still safe to restore.
    func prepareLaunch(context: LaunchContext, start: LaunchStart = .resumeGames) -> PreparedLaunch {
        stopActiveSession(createAutoState: true)
        let session = makeEmulationSession()
        let policy = session.autoResumePolicy(for: context)
        // A chosen state needs the safe resume point for Undo even when ordinary Play ignores it.
        let keepResumePoint = policy != .never || start.chosenState != nil
        let autoState = keepResumePoint ? (try? session.resumableAutoState(for: context)) : nil
        return PreparedLaunch(
            context: context, session: session, policy: policy, autoState: autoState,
            autoStateNeedsOtherHardware: autoState.flatMap(session.hardwareFamilyNeeded) != nil
        )
    }

    /// Starts the game, and returns how its Auto State restore went with the recording it carries
    /// on, if any.
    func start(
        _ launch: PreparedLaunch, resume: Bool
    ) throws -> (restore: AutoStateRestore, continuedRecording: RecordingLeftOpen?) {
        let restore = try launch.session.start(
            context: launch.context,
            resumeFrom: resume ? launch.autoState : nil
        )
        activeSession = launch.session
        activeContext = launch.context
        return (restore, settleRecordingLeftOpen(started: launch.context, restore: restore))
    }

    /// Where a game to link to would resume from, and the policy that decides it. Nil when it
    /// starts from its save.
    func linkedAutoState(for context: LaunchContext) -> (state: SaveState, policy: AutoResumePolicy)? {
        let session = makeEmulationSession(recordsLaunch: false)
        let policy = session.autoResumePolicy(for: context)
        guard policy != .never, let state = (try? session.resumableAutoState(for: context)) ?? nil,
              session.hardwareFamilyNeeded(for: state) == nil else { return nil }
        return (state, policy)
    }

    /// Opens a second game and plugs the link cable into the open one, whose frame loop is
    /// stopped. On failure the open game is left as it was.
    func linkGame(_ context: LaunchContext, resume: Bool) throws -> LinkedGames {
        guard let activeSession else { throw EmulationSessionError.noActiveSession }
        _ = try? pinGBStudioBuildToSave.execute(context)
        let session = makeEmulationSession(recordsLaunch: false)
        _ = try session.start(context: context, resumeFrom: resume ? linkedAutoState(for: context)?.state : nil)
        do {
            let games = try LinkedGames(first: activeSession, second: session)
            linkedGames = games
            return games
        } catch {
            try? session.stop(createAutoState: false, discardUnsaved: true)
            throw error
        }
    }

    /// The recording left open carries on in the game it was made in when that game resumed from an
    /// Auto State taken after the recording started. Any other first game keeps it in Captures, as
    /// launch recovery would have.
    private func settleRecordingLeftOpen(started context: LaunchContext, restore: AutoStateRestore) -> RecordingLeftOpen? {
        guard let leftOpen = recordingLeftOpen else { return nil }
        recordingLeftOpen = nil
        var restored: SaveState?
        if case .restored(let state) = restore { restored = state }
        if leftOpen.continues(in: context, restoring: restored) { return leftOpen }
        let recordings = recordingCaptures
        Task.detached(priority: .utility) { _ = try? recordings.finishRecording(id: leftOpen.id) }
        return nil
    }

    func launchRestoration() throws -> SessionLaunchAction {
        guard let context = try launchHistory.context() else { return .library }
        guard let build = try repositories.builds.fetchBuild(id: context.buildID), build.gameID == context.gameID,
              let profile = try repositories.saveProfiles.fetchSaveProfile(id: context.saveProfileID),
              profile.gameID == context.gameID else {
            try launchHistory.closed()
            return .library
        }
        let checkpoint = try repositories.saveStates.fetchSaveStates(
            buildID: context.buildID, saveProfileID: context.saveProfileID
        ).filter { $0.kind == .crashRecovery }.max { $0.createdAt < $1.createdAt }
        return try launchHistory.launchAction(checkpoint: checkpoint)
    }

    func prepareRecovery(context: LaunchContext, checkpoint: SaveState) -> PreparedLaunch {
        let session = makeEmulationSession()
        return PreparedLaunch(
            context: context, session: session, policy: session.autoResumePolicy(for: context), autoState: checkpoint
        )
    }

    func startNormallyAfterCrash() throws {
        try launchHistory.closed()
    }

    /// Unset, unreadable or incompatible layouts use Game Boy without changing stored settings.
    func controllerStyle(system: GameSystem, gameID: UUID? = nil, buildID: UUID? = nil) -> TouchControlStyle {
        let style = launchSetting(
            TouchControlStyle.self, .controllerLayout, system: system, gameID: gameID, buildID: buildID
        )
        return (ScreenshotScene.layoutOverride ?? style ?? .gameBoy).forGameplay(
            controllerConnected: false, playtilesSupported: ControllerLayoutAvailability.supportsPlaytiles
        )
    }

    func controllerStyle(for context: LaunchContext) -> TouchControlStyle {
        (ScreenshotScene.layoutOverride ?? launchSetting(TouchControlStyle.self, .controllerLayout, for: context) ?? .gameBoy)
            .forGameplay(controllerConnected: false, playtilesSupported: ControllerLayoutAvailability.supportsPlaytiles)
    }

    /// The console whose picture and buttons the controller has.
    func console(for context: LaunchContext) -> TouchConsole {
        TouchConsole((try? repositories.builds.fetchBuild(id: context.buildID))?.system ?? .gameBoy)
    }

    /// The game picture's scaling for a launch. Unset or unreadable means integer scaling.
    /// Unset or unreadable means following the phone.
    func orientation(system: GameSystem, gameID: UUID? = nil, buildID: UUID? = nil) -> ScreenOrientation {
        launchSetting(ScreenOrientation.self, .orientation, system: system, gameID: gameID, buildID: buildID) ?? .automatic
    }

    func orientation(for context: LaunchContext) -> ScreenOrientation {
        launchSetting(ScreenOrientation.self, .orientation, for: context) ?? .automatic
    }

    func screenScaling(system: GameSystem, gameID: UUID? = nil, buildID: UUID? = nil) -> ScreenScaling {
        launchSetting(ScreenScaling.self, .screenScaling, system: system, gameID: gameID, buildID: buildID) ?? .integer
    }

    func screenScaling(for context: LaunchContext) -> ScreenScaling {
        launchSetting(ScreenScaling.self, .screenScaling, for: context) ?? .integer
    }

    /// What games play on, as EmulationSession resolves it: the Model setting with Plus, otherwise
    /// Automatic, which picks for each Build.
    var hardware: GameplayHardware {
        let ownership = plus.ownership
        return GameplayHardware(
            builds: repositories.builds,
            settings: settingsResolver,
            automatic: AutomaticHardware(
                builds: repositories.builds,
                profiles: repositories.saveProfiles,
                states: repositories.saveStates,
                assets: repositories.assets,
                assetStore: fileStore,
                coreRegistry: coreRegistry,
                settings: settingsResolver.store,
                drawsBorders: { ownership.drawsSuperGameBoyBorders }
            ),
            choosesModel: { ownership.appliesHardwareModel }
        )
    }

    /// The hardware a game plays on: a Build's own, or where several games share the scope, the
    /// first of the models they play on. Quick Play passes the hardware its game runs on.
    func gameplayHardware(system: GameSystem, gameID: UUID? = nil, buildID: UUID? = nil) -> HardwareModel {
        hardware.hardware(system: system, gameID: gameID, buildID: buildID).first
            ?? HardwareModel.automaticFallback(for: system)
    }

    /// Whether the Build a library launch plays shows its Super Game Boy border.
    func superGameBoyBorders(for context: LaunchContext) -> Bool {
        guard let build = try? repositories.builds.fetchBuild(id: context.buildID) else { return false }
        return hardware.superGameBoyBorders(system: build.system, gameID: build.gameID, buildID: build.id)
    }

    func gameplayHardware(for context: LaunchContext) -> HardwareModel {
        guard let build = try? repositories.builds.fetchBuild(id: context.buildID) else { return .gameBoy }
        return gameplayHardware(system: build.system, gameID: build.gameID, buildID: build.id)
    }

    /// The preset-controlled settings a game plays with. Unset or unreadable values take the
    /// standard preset's for the hardware. Stored values apply with or without Plus; Plus only
    /// gates editing them. `hardware` is the model Automatic picked, as Quick Play passes it;
    /// without it the scope's first model decides, as `gameplayHardware` gives it.
    func gameplayValues(
        system: GameSystem, gameID: UUID? = nil, buildID: UUID? = nil, hardware: HardwareModel? = nil
    ) -> GameplayEffectiveValues {
        let presetHardware = hardware.map { PresetHardware(automatic: $0) }
            ?? self.hardware.presetHardware(system: system, gameID: gameID, buildID: buildID).first
            ?? PresetHardware(HardwareModel.automaticFallback(for: system))
        var values = GameplayPresetSettings(store: repositories.settings).effectiveValues(
            system: system, gameID: gameID, buildID: buildID, hardware: presetHardware
        )
        if let filter = ScreenshotScene.lcdFilterOverride { values.displayFilter = filter }
        return values
    }

    func gameplayValues(for context: LaunchContext) -> GameplayEffectiveValues {
        guard let build = try? repositories.builds.fetchBuild(id: context.buildID) else {
            return gameplayValues(system: .gameBoy, hardware: .gameBoy)
        }
        return gameplayValues(system: build.system, gameID: build.gameID, buildID: build.id)
    }

    func colorCorrection(system: GameSystem, gameID: UUID? = nil, buildID: UUID? = nil) -> ColorCorrection {
        gameplayValues(system: system, gameID: gameID, buildID: buildID).colorCorrection
    }

    func colorCorrection(for context: LaunchContext) -> ColorCorrection {
        gameplayValues(for: context).colorCorrection
    }

    /// Free, and no preset changes it. Unset, it follows the hardware the game plays on.
    func dmgPalette(system: GameSystem, gameID: UUID? = nil, buildID: UUID? = nil) -> ScreenPalette {
        launchSetting(ScreenPaletteChoice.self, .dmgPalette, system: system, gameID: gameID, buildID: buildID)?
            .resolved(in: CustomPalettes(store: repositories.settings).all)
            ?? .builtIn(.defaultValue(for: gameplayHardware(system: system, gameID: gameID, buildID: buildID)))
    }

    func dmgPalette(for context: LaunchContext) -> ScreenPalette {
        guard let build = try? repositories.builds.fetchBuild(id: context.buildID) else { return .defaultValue }
        return dmgPalette(system: build.system, gameID: build.gameID, buildID: build.id)
    }

    /// A Game's Builds, for suggesting a new one's name and roles. Unreadable means none.
    func builds(in gameID: UUID) -> [Build] {
        (try? repositories.builds.fetchBuilds(gameID: gameID)) ?? []
    }

    func fastForwardSpeed(for context: LaunchContext) -> FastForwardSpeed {
        launchSetting(FastForwardSpeed.self, .fastForwardSpeed, for: context) ?? .x2
    }

    func fastForwardSpeed(system: GameSystem, gameID: UUID? = nil, buildID: UUID? = nil) -> FastForwardSpeed {
        launchSetting(FastForwardSpeed.self, .fastForwardSpeed, system: system, gameID: gameID, buildID: buildID) ?? .x2
    }

    func fastForwardAudio(for context: LaunchContext) -> FastForwardAudio {
        launchSetting(FastForwardAudio.self, .fastForwardAudio, for: context) ?? .muted
    }

    func fastForwardAudio(system: GameSystem, gameID: UUID? = nil, buildID: UUID? = nil) -> FastForwardAudio {
        launchSetting(FastForwardAudio.self, .fastForwardAudio, system: system, gameID: gameID, buildID: buildID) ?? .muted
    }

    func slowMotionAudio(for context: LaunchContext) -> SlowMotionAudio {
        launchSetting(SlowMotionAudio.self, .slowMotionAudio, for: context) ?? .muted
    }

    func slowMotionAudio(system: GameSystem, gameID: UUID? = nil, buildID: UUID? = nil) -> SlowMotionAudio {
        launchSetting(SlowMotionAudio.self, .slowMotionAudio, system: system, gameID: gameID, buildID: buildID) ?? .muted
    }

    func rewindLength(for context: LaunchContext) -> RewindLength {
        launchSetting(RewindLength.self, .rewindLength, for: context) ?? .defaultValue
    }

    func rewindLength(system: GameSystem, gameID: UUID? = nil, buildID: UUID? = nil) -> RewindLength {
        launchSetting(RewindLength.self, .rewindLength, system: system, gameID: gameID, buildID: buildID) ?? .defaultValue
    }

    /// The scope an open game's settings sheet edits: the Game for a library game, the system for
    /// Quick Play, which has no Game yet. Display settings still resolve through the Build.
    func gameplaySettingsTarget(for context: LaunchContext) -> GameplaySettingsTarget? {
        guard let build = try? repositories.builds.fetchBuild(id: context.buildID) else { return nil }
        return GameplaySettingsTarget(
            title: "Game Settings",
            scope: .game(build.gameID),
            system: build.system,
            gameID: build.gameID,
            buildID: build.id
        )
    }

    /// Quick Play's: it has no Game yet and always runs on Automatic, which picks `hardware` for
    /// its game. Before the game starts, the model Automatic picks for most games of the system
    /// stands in.
    func gameplaySettingsTarget(system: GameSystem, hardware: HardwareModel? = nil) -> GameplaySettingsTarget {
        GameplaySettingsTarget(
            title: "\(system.displayName) Settings",
            scope: .system(system),
            system: system,
            gameID: nil,
            buildID: nil,
            hardware: hardware ?? HardwareModel.automaticFallback(for: system)
        )
    }

    /// Whether a game's header marks it for a Game Boy Color only (CGB flag 0xC0). With no Build
    /// given, every Build of the Game must be marked. A Build without a stored header counts as no.
    func marksGameBoyColorOnly(gameID: UUID?, buildID: UUID?) -> Bool {
        let headers = buildHeaders(gameID: gameID, buildID: buildID)
        return !headers.isEmpty && headers.allSatisfy { $0?.cgbFlag == 0xC0 }
    }

    /// Whether a game is a Game Boy Camera cartridge (type 0xFC), so its settings show Game Boy
    /// Camera. With no Build given, any Build of the Game counts.
    func hasCameraCartridge(gameID: UUID?, buildID: UUID?) -> Bool {
        buildHeaders(gameID: gameID, buildID: buildID).contains { $0?.cartridgeType == 0xFC }
    }

    /// The stored header of the Build, or of each Build of the Game, nil where none is stored.
    private func buildHeaders(gameID: UUID?, buildID: UUID?) -> [ImageFingerprint?] {
        let builds: [Build]
        if let buildID {
            builds = (try? repositories.builds.fetchBuild(id: buildID)).map { [$0] } ?? []
        } else if let gameID {
            builds = (try? repositories.builds.fetchBuilds(gameID: gameID)) ?? []
        } else {
            builds = []
        }
        guard !builds.isEmpty,
              let fingerprints = try? repositories.fingerprints.fetchFingerprints(imageSHA256s: builds.map(\.imageSHA256))
        else { return [] }
        return builds.map { fingerprints[$0.imageSHA256] }
    }

    /// The display settings for an open game, resolved down to its Build.
    func gameplayDisplay(for target: GameplaySettingsTarget) -> GameplayDisplaySettings {
        let values = gameplayValues(
            system: target.system, gameID: target.gameID, buildID: target.buildID, hardware: target.hardware
        )
        return GameplayDisplaySettings(
            controlStyle: controllerStyle(system: target.system, gameID: target.gameID, buildID: target.buildID),
            console: TouchConsole(target.system),
            orientation: orientation(system: target.system, gameID: target.gameID, buildID: target.buildID),
            screenScaling: screenScaling(system: target.system, gameID: target.gameID, buildID: target.buildID),
            lcdFilter: values.displayFilter,
            colorCorrection: values.colorCorrection,
            dmgPalette: dmgPalette(system: target.system, gameID: target.gameID, buildID: target.buildID),
            hardware: target.hardware ?? gameplayHardware(system: target.system, gameID: target.gameID, buildID: target.buildID),
            advanceColors: values.advanceColors,
            frameBlending: values.frameBlending,
            buttonBounce: values.buttonBounce,
            audioFilter: values.audioFilter,
            superGameBoyBorders: hardware.superGameBoyBorders(
                system: target.system, gameID: target.gameID, buildID: target.buildID
            ),
            fastForwardSpeed: fastForwardSpeed(system: target.system, gameID: target.gameID, buildID: target.buildID),
            fastForwardAudio: fastForwardAudio(system: target.system, gameID: target.gameID, buildID: target.buildID),
            slowMotionAudio: slowMotionAudio(system: target.system, gameID: target.gameID, buildID: target.buildID),
            rewindLength: rewindLength(system: target.system, gameID: target.gameID, buildID: target.buildID),
            camera: gameBoyCamera(system: target.system, gameID: target.gameID, buildID: target.buildID)
        )
    }

    /// Unset or unreadable means the rear camera.
    func gameBoyCamera(system: GameSystem, gameID: UUID? = nil, buildID: UUID? = nil) -> GameBoyCamera {
        launchSetting(GameBoyCamera.self, .gameBoyCamera, system: system, gameID: gameID, buildID: buildID) ?? .defaultValue
    }

    func gameBoyCamera(for context: LaunchContext) -> GameBoyCamera {
        launchSetting(GameBoyCamera.self, .gameBoyCamera, for: context) ?? .defaultValue
    }

    func saveStateSlots() -> SaveStateSlots { appSetting(SaveStateSlots.self, .saveStateSlots) ?? .off }
    func nameNewStates() -> Bool { appSetting(Bool.self, .nameNewStates) ?? false }

    /// App-wide. Unset or unreadable means following the silent switch.
    func soundMode() -> SoundMode {
        appSetting(SoundMode.self, .soundMode) ?? .followSilentSwitch
    }

    func setSoundMode(_ mode: SoundMode) throws {
        try repositories.settings.set(mode, key: SettingKey.soundMode.rawValue, scope: .app)
    }

    /// App-wide. Unset or unreadable means the built-in layouts.
    func customLayouts() -> CustomLayouts {
        appSetting(CustomLayouts.self, .customLayouts) ?? .init()
    }

    func setCustomLayouts(_ layouts: CustomLayouts) throws {
        guard layouts != .init() else {
            return try repositories.settings.removeValue(key: SettingKey.customLayouts.rawValue, scope: .app)
        }
        try repositories.settings.set(layouts, key: SettingKey.customLayouts.rawValue, scope: .app)
    }

    /// App-wide. Unset or unreadable means matching Light or Dark Mode.
    func controllerTheme() -> ControllerTheme {
        appSetting(ControllerTheme.self, .controllerTheme) ?? .matchSystem
    }

    /// App-wide. Unset or unreadable means off: only the logo opens the menu.
    func tapGameForMenu() -> Bool {
        appSetting(Bool.self, .tapGameForMenu) ?? false
    }

    /// App-wide. Unset or unreadable means off: the Rewind button and a controller rewind.
    func holdGameToRewind() -> Bool {
        appSetting(Bool.self, .holdGameToRewind) ?? false
    }

    /// App-wide. Unset or unreadable means on: a controller hides the touch controls until a touch.
    func hidesTouchControlsWithController() -> Bool {
        appSetting(Bool.self, .hideTouchControlsWithController) ?? true
    }

    /// App-wide. Unset or unreadable means the built-in shortcuts.
    func controllerShortcuts() -> ControllerShortcuts {
        appSetting(ControllerShortcuts.self, .controllerShortcuts) ?? .init()
    }

    /// App-wide. Unset or unreadable means light.
    func touchHaptics() -> TouchHaptics {
        appSetting(TouchHaptics.self, .touchHaptics) ?? .light
    }

    /// A setting stored at the app scope only, or nil when it's unset or unreadable.
    private func appSetting<Value: Decodable>(_ type: Value.Type, _ key: SettingKey) -> Value? {
        guard let json = try? repositories.settings.valueJSON(key: key.rawValue, scope: .app) else { return nil }
        return try? JSONDecoder().decode(type, from: Data(json.utf8))
    }

    /// A setting resolved through the App, System, Game and Build scopes, or nil when none sets it
    /// or it's unreadable.
    private func launchSetting<Value: Decodable>(
        _ type: Value.Type,
        _ key: SettingKey,
        system: GameSystem,
        gameID: UUID?,
        buildID: UUID?
    ) -> Value? {
        try? settingsResolver.decode(type, key: key.rawValue, system: system, gameID: gameID, buildID: buildID)
    }

    /// The same, for the Build a library launch plays.
    private func launchSetting<Value: Decodable>(
        _ type: Value.Type,
        _ key: SettingKey,
        for context: LaunchContext
    ) -> Value? {
        guard let build = try? repositories.builds.fetchBuild(id: context.buildID) else { return nil }
        return launchSetting(type, key, system: build.system, gameID: build.gameID, buildID: build.id)
    }

    func quickPlayButtonBounce(system: GameSystem) -> Bool {
        gameplayDisplay(for: gameplaySettingsTarget(system: system)).buttonBounce
    }

    func quickPlayAudioFilter(system: GameSystem) -> AudioFilter {
        gameplayDisplay(for: gameplaySettingsTarget(system: system)).audioFilter
    }

    func quickPlayAutoResumePolicy(system: GameSystem) -> AutoResumePolicy {
        launchSetting(AutoResumePolicy.self, .autoResumePolicy, system: system, gameID: nil, buildID: nil) ?? .always
    }

    /// Stops the open game, which saves it. When the game was a pending GB Studio migration, its first
    /// save is the one the old variables move into, so the result is returned for the player to see.
    @discardableResult
    func stopActiveSession(createAutoState: Bool = true) -> GBStudioMigrationSummary? {
        guard let activeSession else { return nil }
        let context = activeContext
        // Closing the gameplay screen or unplugging has already closed the second game.
        try? linkedGames?.second.stop(createAutoState: createAutoState)
        linkedGames = nil
        try? activeSession.stop(createAutoState: createAutoState)
        self.activeSession = nil
        activeContext = nil
        return context.flatMap { finishPendingMigration(profileID: $0.saveProfileID) }
    }

    /// What to tell the player about a migration that finished, was still waiting, or couldn't be
    /// finished. Nil when the profile isn't waiting on a migration. Waiting is left out when
    /// `includeWaiting` is false, for a launch that has nothing new to say. A failure leaves the
    /// profile pending, so the next launch tries again.
    func finishPendingMigration(profileID: UUID, includeWaiting: Bool = true) -> GBStudioMigrationSummary? {
        do {
            guard let outcome = try migrateGBStudioSave.finish(profileID: profileID) else { return nil }
            if outcome == .waitingForFirstSave, !includeWaiting { return nil }
            return outcome.summary
        } catch {
            return GBStudioMigrationSummary(
                title: "Couldn’t Finish Carrying Progress Over",
                message: "\(error.localizedDescription)\nIt will try again the next time you play this save. Your original save is unchanged."
            )
        }
    }
}

extension Notification.Name {
    /// Posted when library records or play statistics change outside the screen showing them.
    static let libraryDidChange = Notification.Name("libraryDidChange")
}

/// Where an open game's settings sheet saves, and the Game and Build its settings resolve for.
struct GameplaySettingsTarget {
    let title: String
    let scope: SettingsScope
    let system: GameSystem
    let gameID: UUID?
    let buildID: UUID?
    /// The hardware the game runs on whatever Model says, or nil to follow Model.
    var hardware: HardwareModel?
}

/// The settings an open game applies as they change.
struct GameplayDisplaySettings: Equatable {
    var controlStyle: TouchControlStyle
    /// The console whose picture and buttons the controller has.
    var console: TouchConsole = .gameBoy
    var orientation: ScreenOrientation = .automatic
    var screenScaling: ScreenScaling
    var lcdFilter: DisplayFilter
    var colorCorrection: ColorCorrection
    var dmgPalette: ScreenPalette
    /// The hardware the game plays on, resolved, as the palette and presets resolve it.
    var hardware: HardwareModel = .gameBoy
    var advanceColors: AdvanceColors = .gameBoyAdvance
    var frameBlending: FrameBlending
    var buttonBounce: Bool = true
    var audioFilter: AudioFilter = .accurate
    var superGameBoyBorders = false
    var fastForwardSpeed: FastForwardSpeed
    var fastForwardAudio: FastForwardAudio
    var slowMotionAudio: SlowMotionAudio = .muted
    var rewindLength: RewindLength = .defaultValue
    /// Only camera cartridges read it.
    var camera: GameBoyCamera = .defaultValue
}

extension TouchConsole {
    init(_ system: GameSystem) { self = system == .gameBoyAdvance ? .gameBoyAdvance : .gameBoy }
}

struct PreparedLaunch {
    let context: LaunchContext
    let session: EmulationSession
    let policy: AutoResumePolicy
    /// Nil without a safe resume point, or for ordinary Play with Resume Games set to Never.
    let autoState: SaveState?
    /// The Auto State was made on hardware of another family than the game now runs on, so it
    /// can't resume and isn't offered.
    var autoStateNeedsOtherHardware = false
}
