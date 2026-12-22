import EmulatorApplication
import EmulatorDomain
import Foundation

public enum ImportCommitterError: Error, Equatable {
    case gameNotFound(UUID)
    case buildNotFound(UUID)
    case sourceAssetMissing(UUID)
    /// A Game's Builds share its Save Profiles, and a Game Boy Advance game can't read a Game Boy
    /// game's saves, so one Game doesn't hold both.
    case gameHoldsOtherSystem(gameID: UUID)
}

extension ImportCommitterError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .gameHoldsOtherSystem:
            "A Game Boy Advance ROM can’t share a Game with Game Boy ROMs."
        case .gameNotFound, .buildNotFound, .sourceAssetMissing:
            nil
        }
    }
}

public struct ImportCommitter: Sendable {
    private let games: any GameRepository
    private let builds: any BuildRepository
    private let assets: any ManagedAssetRepository
    private let toolchainReports: any ToolchainReportRepository
    private let fingerprints: any ImageFingerprintRepository
    private let assetStore: any AssetStore
    private let transactions: any LibraryTransactionRunner
    private let inFlight: InFlightFiles?
    private let now: @Sendable () -> Date
    private let makeID: @Sendable () -> UUID

    public init(
        games: any GameRepository,
        builds: any BuildRepository,
        assets: any ManagedAssetRepository,
        toolchainReports: any ToolchainReportRepository,
        fingerprints: any ImageFingerprintRepository,
        assetStore: any AssetStore,
        transactions: any LibraryTransactionRunner,
        inFlight: InFlightFiles? = nil,
        now: @escaping @Sendable () -> Date = Date.init,
        makeID: @escaping @Sendable () -> UUID = UUID.init
    ) {
        self.games = games
        self.builds = builds
        self.assets = assets
        self.toolchainReports = toolchainReports
        self.fingerprints = fingerprints
        self.assetStore = assetStore
        self.transactions = transactions
        self.inFlight = inFlight
        self.now = now
        self.makeID = makeID
    }

    public func commit(_ plan: ROMImportPlan) throws -> ROMImportResult {
        if case .duplicateExisting(let buildID) = plan.disposition {
            defer { try? assetStore.removeIfExists(plan.analysis.stagedURL.deletingLastPathComponent()) }
            guard var build = try builds.fetchBuild(id: buildID) else {
                throw ImportCommitterError.buildNotFound(buildID)
            }
            guard var game = try games.fetchGame(id: build.gameID) else {
                throw ImportCommitterError.gameNotFound(build.gameID)
            }
            guard let asset = try assets.fetchAsset(id: build.imageAssetID) else {
                throw ImportCommitterError.sourceAssetMissing(build.imageAssetID)
            }
            // Importing the same image again is how a damaged or missing source file gets
            // repaired: committing checks the stored file and replaces it if it doesn't match.
            if asset.storageClass == .source {
                _ = try assetStore.commitSourceROM(stagedURL: plan.analysis.stagedURL, sha256: plan.analysis.sha256)
                if let fingerprint = plan.analysis.fingerprint { try fingerprints.saveFingerprint(fingerprint) }
            }
            // The same image gives the same findings, but a newer detector may find more.
            for report in plan.analysis.toolchainReports {
                try toolchainReports.saveReport(report, buildID: build.id, detectedAt: now())
            }
            if build.imageSHA1 == nil, let sha1 = plan.analysis.imageSHA1 {
                try builds.setImageSHA1(buildID: build.id, sha1: sha1)
                build.imageSHA1 = sha1
            }
            let previousAliases = game.aliases
            game.addAliases(plan.analysis.familyTitles)
            if game.aliases != previousAliases {
                game.modifiedAt = now()
                try games.updateGame(game)
            }
            return ROMImportResult(
                game: game,
                build: build,
                sourceAsset: asset,
                createdNewGame: false,
                createdNewBuild: false
            )
        }

        if case .addBuild(let gameID) = plan.disposition, let game = try games.fetchGame(id: gameID),
           !game.holds(plan.analysis.header.system) {
            try? assetStore.removeIfExists(plan.analysis.stagedURL.deletingLastPathComponent())
            throw ImportCommitterError.gameHoldsOtherSystem(gameID: gameID)
        }

        let existingAsset = try assets.fetchSourceAsset(kind: .sourceImage, sha256: plan.analysis.sha256)
        let destination = try assetStore.sourceImageURL(sha256: plan.analysis.sha256)
        // Held until the records are in, so Check Library Files doesn't take the placed file for
        // an orphan.
        let lease = inFlight?.lease()
        defer { lease?.end() }
        lease?.hold(try assetStore.managedRelativePath(for: destination))
        let fileExistedBeforeCommit = assetStore.fileExists(at: destination)
        let committedURL = try assetStore.commitSourceROM(
            stagedURL: plan.analysis.stagedURL,
            sha256: plan.analysis.sha256
        )
        let createdUnreferencedFile = existingAsset == nil && !fileExistedBeforeCommit

        do {
            let result = try transactions.run { [games, builds, assets, toolchainReports, fingerprints, assetStore, now, makeID] in
                let timestamp = now()
                let sourceAsset: ManagedAsset
                if let existingAsset {
                    sourceAsset = existingAsset
                } else {
                    sourceAsset = ManagedAsset(
                        id: makeID(),
                        kind: .sourceImage,
                        storageClass: .source,
                        contentSHA256: plan.analysis.sha256,
                        byteLength: plan.analysis.byteLength,
                        relativePath: try assetStore.managedRelativePath(for: committedURL),
                        originalFilename: plan.analysis.originalFilename,
                        integrityStatus: .verified,
                        createdAt: timestamp
                    )
                    try assets.insertAsset(sourceAsset)
                }

                if let fingerprint = plan.analysis.fingerprint { try fingerprints.saveFingerprint(fingerprint) }

                let game: Game
                let createdNewGame: Bool
                switch plan.disposition {
                case .createGame(let title):
                    let titleProvenance = plan.titleProvenance(value: title, at: timestamp)
                    var newGame = Game(
                        id: makeID(),
                        primaryTitle: title,
                        systemFamily: plan.analysis.header.system.family,
                        hasPlayerTitle: titleProvenance.source == .player,
                        createdAt: timestamp,
                        modifiedAt: timestamp
                    )
                    // A title typed over the suggested one keeps the suggestion as an alias, as Rename
                    // Game keeps a former title, so the next file with that name still finds the Game.
                    // A generic suggestion such as "game" would match unrelated files, so it's dropped.
                    if titleProvenance.source == .player, let offered = titleProvenance.providedValue,
                       DevelopmentBuildMatcher.isDistinctiveTitle(offered),
                       GameMatcher.normalized(offered) != GameMatcher.normalized(title) {
                        newGame.addAliases([offered])
                    }
                    game = newGame
                    try games.insertGame(game)
                    try games.saveMetadataProvenance(titleProvenance, ownerID: game.id)
                    createdNewGame = true
                case .addBuild(let gameID):
                    guard let existingGame = try games.fetchGame(id: gameID) else {
                        throw ImportCommitterError.gameNotFound(gameID)
                    }
                    game = existingGame
                    createdNewGame = false
                case .duplicateExisting:
                    preconditionFailure("Handled before transaction")
                }

                if plan.markAsBase {
                    try builds.demoteOtherBaseBuilds(
                        gameID: game.id,
                        keeping: nil,
                        modifiedAt: timestamp
                    )
                }

                let build = Build(
                    id: makeID(),
                    gameID: game.id,
                    system: plan.analysis.header.system,
                    displayName: plan.buildDisplayName,
                    imageAssetID: sourceAsset.id,
                    imageSHA256: plan.analysis.sha256,
                    imageSHA1: plan.analysis.imageSHA1,
                    sourceKind: .importedImage,
                    isBase: plan.markAsBase,
                    region: plan.metadata.region,
                    language: plan.metadata.language,
                    revision: plan.metadata.revision,
                    versionString: plan.metadata.versionString,
                    versionSortKey: plan.metadata.versionSortKey,
                    baseGameReference: plan.baseGameReference,
                    baseTitle: plan.metadata.baseTitle,
                    hackTitle: plan.metadata.hackTitle,
                    author: plan.metadata.author,
                    translation: plan.metadata.translation,
                    status: plan.metadata.status,
                    createdAt: timestamp,
                    modifiedAt: timestamp
                )
                try builds.insertBuild(build)
                for row in plan.buildProvenance(at: timestamp) {
                    try builds.saveMetadataProvenance(row, ownerID: build.id)
                }
                for report in plan.analysis.toolchainReports {
                    try toolchainReports.saveReport(report, buildID: build.id, detectedAt: timestamp)
                }

                var returnedGame = game
                returnedGame.addAliases(plan.analysis.familyTitles)
                var titleProvenance: MetadataProvenance?
                if let title = plan.proposedGameTitle?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !title.isEmpty, plan.proposedGameTitleIsPlayers || plan.metadata.hackTitle == title || !returnedGame.hasPlayerTitle {
                    returnedGame.addAliases([returnedGame.primaryTitle])
                    returnedGame.primaryTitle = title
                    let offered = plan.titleProvenance(value: title, proposed: true, at: timestamp)
                    let previous = try games.fetchMetadataProvenance(ownerID: game.id).first { $0.field == .title }
                    titleProvenance = offered.source == .player ? previous?.playerOverride(recordedAt: timestamp) ?? offered : offered
                    returnedGame.hasPlayerTitle = titleProvenance?.source == .player
                }
                if createdNewGame || plan.markAsPreferred {
                    returnedGame.preferredBuildID = build.id
                }
                returnedGame.modifiedAt = timestamp
                try games.updateGame(returnedGame)
                if let titleProvenance {
                    try games.saveMetadataProvenance(titleProvenance, ownerID: returnedGame.id)
                }

                return ROMImportResult(
                    game: returnedGame,
                    build: build,
                    sourceAsset: sourceAsset,
                    createdNewGame: createdNewGame,
                    createdNewBuild: true
                )
            }
            try? assetStore.removeIfExists(plan.analysis.stagedURL.deletingLastPathComponent())
            return result
        } catch {
            if createdUnreferencedFile {
                try? assetStore.removeIfExists(committedURL)
            }
            try? assetStore.removeIfExists(plan.analysis.stagedURL.deletingLastPathComponent())
            throw error
        }
    }
}
