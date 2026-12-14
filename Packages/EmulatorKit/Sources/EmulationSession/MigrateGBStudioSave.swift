import EmulatorApplication
import EmulatorDomain
import Foundation

/// How a pending GB Studio save migration ended, or why it hasn't yet.
public enum GBStudioMigrationOutcome: Equatable, Sendable {
    /// The new Build hasn't written a save yet. The profile stays pending.
    case waitingForFirstSave
    case migrated(GBStudioSaveMigrationReport)
    /// The Build already has a copy made from this save. Nothing new was made, and that copy plays.
    case alreadyMigrated
    /// The migration can't be done. The new Build's own save is kept and the profile is no longer pending.
    case unavailable(Reason)

    public enum Reason: Equatable, Sendable {
        case missingVariableMap(buildID: UUID)
        /// The original profile, its save, or either Build's ROM is gone or unreadable.
        case sourceUnavailable
        /// The two builds store variables at different offsets, so a value moved between them would land wrong.
        case layoutMismatch
        /// A Build other than the one the migration was started for wrote the save, so it holds
        /// that Build's play.
        case savedByAnotherBuild(buildID: UUID)
        case cannotMigrate(GBStudioSaveMigrationError)
    }
}

/// Where Migrate a Copy leaves the player: the profile to play, and the result when the migration
/// finished at once because the new Build saved at boot.
public struct GBStudioMigrationStart: Equatable, Sendable {
    public let context: LaunchContext
    public let outcome: GBStudioMigrationOutcome?
}

/// A migration an import can start at once: the save to carry over, and the save the new Build wrote at boot.
public struct GBStudioMigrationOffer: Equatable, Sendable {
    public let context: LaunchContext
    /// The Save Profile whose progress would be carried over, and the Build that would take it.
    public let saveName: String
    public let buildName: String
    let bootSave: Data
}

/// A library save carried into a game that is only being Quick Played, with the save to start it on.
public struct GBStudioQuickPlayCarry: Equatable, Sendable {
    public let saveName: String
    /// The Build that wrote the save carried over.
    public let buildName: String
    public let battery: Data
    public let report: GBStudioSaveMigrationReport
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
    private let games: (any GameRepository)?
    private let profiles: any SaveProfileRepository
    private let maps: any BuildVariableMapRepository
    private let assets: any ManagedAssetRepository
    private let assetStore: any AssetStore
    private let images: any BuildImageResolving
    private let saves: PersistentSaveService
    private let bootSave: (@Sendable (UUID, GameSystem) throws -> Data?)?
    private let now: @Sendable () -> Date
    private let makeID: @Sendable () -> UUID

    public init(
        builds: any BuildRepository,
        games: (any GameRepository)? = nil,
        profiles: any SaveProfileRepository,
        maps: any BuildVariableMapRepository,
        assets: any ManagedAssetRepository,
        assetStore: any AssetStore,
        images: any BuildImageResolving,
        saves: PersistentSaveService,
        bootSave: (@Sendable (UUID, GameSystem) throws -> Data?)? = nil,
        now: @escaping @Sendable () -> Date = Date.init,
        makeID: @escaping @Sendable () -> UUID = UUID.init
    ) {
        self.builds = builds
        self.games = games
        self.profiles = profiles
        self.maps = maps
        self.assets = assets
        self.assetStore = assetStore
        self.images = images
        self.saves = saves
        self.bootSave = bootSave
        self.now = now
        self.makeID = makeID
    }

    /// Whether Migrate a Copy can be offered: another Build wrote the save, and both Builds have a
    /// GB Studio globals map.
    public func isAvailable(for context: LaunchContext) throws -> Bool {
        guard let profile = try profiles.fetchSaveProfile(id: context.saveProfileID),
              profile.persistentSaveAssetID != nil,
              let writerID = try writerID(of: profile), writerID != context.buildID
        else { return false }
        return try globalsMap(of: writerID) != nil && globalsMap(of: context.buildID) != nil
    }

    /// The Game's Builds that Migrate a Copy could carry a profile's save into: both Builds have a
    /// globals map and the Build can't read the save as it is.
    public func targets(for profile: SaveProfile) throws -> [Build] {
        guard profile.pendingMigrationFromProfileID == nil else { return [] }
        return try builds.fetchBuilds(gameID: profile.gameID).filter { build in
            let context = LaunchContext(gameID: profile.gameID, buildID: build.id, saveProfileID: profile.id)
            return ((try? isAvailable(for: context)) ?? false) && ((try? newBuildReadsSaveAsIs(context)) == false)
                && ((try? existingMigration(from: profile.id, into: build)) ?? nil) == nil
        }
    }

    /// The profile an earlier migration made for a Build from a source profile, finished or still
    /// waiting for the Build's first save. A migration that moved nothing doesn't count.
    private func existingMigration(from sourceID: UUID, into build: Build) throws -> SaveProfile? {
        try profiles.fetchSaveProfiles(gameID: build.gameID).first {
            ($0.migratedFromProfileID == sourceID || $0.pendingMigrationFromProfileID == sourceID)
                && ($0.saveWrittenByBuildID == nil || $0.saveWrittenByBuildID == build.id)
        }
    }

    /// Whether a profile's save could be a GB Studio save worth offering Migrate to Build for: it holds
    /// a save, isn't waiting on a migration, and a Build of its Game has a globals map, which only a GB
    /// Studio Build gets.
    public func isMigrationCandidate(_ profile: SaveProfile) throws -> Bool {
        guard profile.persistentSaveAssetID != nil, profile.pendingMigrationFromProfileID == nil else { return false }
        return try builds.fetchBuilds(gameID: profile.gameID).contains { try globalsMap(of: $0.id) != nil }
    }

    /// A launch assessment for a save that records no writer, such as one imported as a file. The Build
    /// whose ROM holds the save's signature stands in as the writer. Nil when the save records a writer
    /// (the usual check covers it), no Build in the Game can read the save, the Build about to play can,
    /// or a declared share between the two says to use the save as it is.
    public func assessmentForUnrecordedSave(_ context: LaunchContext) throws -> SaveCompatibilityAssessment? {
        guard let profile = try profiles.fetchSaveProfile(id: context.saveProfileID),
              profile.saveWrittenByBuildID == nil, profile.persistentSaveAssetID != nil,
              let writerID = try writerID(of: profile), writerID != context.buildID,
              let writer = try builds.fetchBuild(id: writerID),
              try !newBuildReadsSaveAsIs(context)
        else { return nil }
        let declaration = try builds.fetchSaveDeclarations(buildID: writerID)
            .first { $0.otherBuildID(than: writerID) == context.buildID }
        if declaration?.compatibility == .sharesSaves { return nil }
        return SaveCompatibilityAssessment(writtenBy: writer, risks: [.gbStudio])
    }

    /// Whether the Build about to play already accepts the save as it is, because its ROM holds the
    /// signature the save was written under. No migration is needed then.
    public func newBuildReadsSaveAsIs(_ context: LaunchContext) throws -> Bool {
        guard let profile = try profiles.fetchSaveProfile(id: context.saveProfileID),
              let save = try saves.loadPersistentSave(for: profile),
              let image = try? images.readImage(buildID: context.buildID)
        else { return false }
        return GBStudioSaveMigration.isReadable(save: save, by: image)
    }

    /// The Builds without a GB Studio globals map, among the one that wrote the save and the one about
    /// to play, when the save is a GB Studio save the new Build can't read as it is: so attaching
    /// them is what would let it migrate. Empty for any other save.
    public func buildsMissingMaps(_ context: LaunchContext) throws -> [UUID] {
        guard let profile = try profiles.fetchSaveProfile(id: context.saveProfileID),
              let writerID = try writerID(of: profile), writerID != context.buildID,
              let save = try saves.loadPersistentSave(for: profile),
              let writerImage = try? images.readImage(buildID: writerID),
              let playingImage = try? images.readImage(buildID: context.buildID),
              GBStudioSaveMigration.isReadable(save: save, by: writerImage),
              !GBStudioSaveMigration.isReadable(save: save, by: playingImage)
        else { return [] }
        return try [writerID, context.buildID].filter { try globalsMap(of: $0) == nil }
    }

    /// Whether a pending profile has the new Build's first save, so finishing would move variables now.
    public func isReadyToFinish(profileID: UUID) throws -> Bool {
        guard let profile = try profiles.fetchSaveProfile(id: profileID), profile.pendingMigrationFromProfileID != nil
        else { return false }
        return profile.persistentSaveAssetID != nil && profile.saveWrittenByBuildID != nil
    }

    /// Starts a migration: a new profile for the Build, made its default. It waits for the Build's
    /// first save, unless the game writes one at boot: then that save is the donor, and the
    /// variables move at once. The profile it comes from isn't touched.
    public func begin(_ context: LaunchContext) throws -> GBStudioMigrationStart {
        try begin(context, donor: nil)
    }

    /// Starts the migration an import offered, using the save the probe already found.
    public func begin(_ offer: GBStudioMigrationOffer) throws -> GBStudioMigrationStart {
        try begin(offer.context, donor: offer.bootSave)
    }

    /// Whether a Build just imported into a Game that already has a save from another Build can carry
    /// that save over at once: both Builds have globals maps, the new one can't read the save as it
    /// is, and it writes a save at boot. Nil otherwise. Changes nothing.
    public func offerOnImport(buildID: UUID) throws -> GBStudioMigrationOffer? {
        guard let build = try builds.fetchBuild(id: buildID), let bootSave else { return nil }
        // Newest first, taking the first save this Build can actually carry over, so a newer profile
        // that can't migrate doesn't hide an older one that can.
        let sources = try profiles.fetchSaveProfiles(gameID: build.gameID)
            .filter { $0.persistentSaveAssetID != nil && $0.pendingMigrationFromProfileID == nil && !Self.isSafetyCopy($0) }
            .sorted { $0.modifiedAt > $1.modifiedAt }
        for source in sources {
            guard ((try? writerID(of: source)) ?? nil).map({ $0 != buildID }) == true,
                  ((try? existingMigration(from: source.id, into: build)) ?? nil) == nil
            else { continue }
            let context = LaunchContext(gameID: build.gameID, buildID: buildID, saveProfileID: source.id)
            guard (try? isAvailable(for: context)) == true, (try? newBuildReadsSaveAsIs(context)) == false else { continue }
            guard let donor = (try? bootSave(buildID, build.system)) ?? nil else { return nil }
            return GBStudioMigrationOffer(
                context: context, saveName: source.displayName, buildName: build.displayName, bootSave: donor
            )
        }
        return nil
    }

    /// A copy made by a safety step ("before switching Builds", "before loading state", "before
    /// import", "before playing"), which holds a save to go back to rather than one to carry forward.
    private static func isSafetyCopy(_ profile: SaveProfile) -> Bool {
        guard profile.copiedFromProfileID != nil else { return false }
        return [BackUpSaveBeforeBuildSwitch.suffix, " before loading state", " before import", " before playing"]
            .contains { profile.displayName.hasSuffix($0) }
    }

    /// Carries the newest save of a Game in the library into a ROM that is only being Quick Played,
    /// using the first-boot save and variable file that came with it. The library isn't changed.
    /// Nil when nothing can be carried: the variable file has no variables, the first-boot save isn't
    /// one the ROM can read, the ROM already reads the library save, or no save's Build has a map.
    public func carryIntoQuickPlay(
        gameID: UUID, romImage: Data, globals text: Data, donor: Data
    ) throws -> GBStudioQuickPlayCarry? {
        guard let text = String(data: text, encoding: .utf8), let destinationGlobals = try? GBStudioGlobals(parsing: text),
              let destinationSignature = try? GBStudioSaveMigration.signature(save: donor, romImage: romImage)
        else { return nil }
        let sources = try profiles.fetchSaveProfiles(gameID: gameID)
            .filter { $0.persistentSaveAssetID != nil && $0.pendingMigrationFromProfileID == nil && !Self.isSafetyCopy($0) }
            .sorted { $0.modifiedAt > $1.modifiedAt }
        for source in sources {
            guard let writerID = try writerID(of: source), let writer = try builds.fetchBuild(id: writerID),
                  let sourceSave = try saves.loadPersistentSave(for: source),
                  let writerImage = try? images.readImage(buildID: writerID),
                  !GBStudioSaveMigration.isReadable(save: sourceSave, by: romImage),
                  let sourceGlobals = try globals(of: writerID),
                  let sourceSignature = try? GBStudioSaveMigration.signature(save: sourceSave, romImage: writerImage),
                  let result = try? GBStudioSaveMigration.migrate(
                      source: sourceSave, sourceSignature: sourceSignature, destination: donor,
                      destinationSignature: destinationSignature, sourceGlobals: sourceGlobals,
                      destinationGlobals: destinationGlobals
                  )
            else { continue }
            return GBStudioQuickPlayCarry(
                saveName: source.displayName, buildName: writer.displayName, battery: result.save, report: result.report
            )
        }
        return nil
    }

    private func begin(_ context: LaunchContext, donor cached: Data?) throws -> GBStudioMigrationStart {
        guard var build = try builds.fetchBuild(id: context.buildID) else {
            throw BuildOperationError.buildNotFound(context.buildID)
        }
        guard let source = try profiles.fetchSaveProfile(id: context.saveProfileID) else {
            throw SaveProfileOperationError.sourceProfileNotFound(context.saveProfileID)
        }
        if let existing = try existingMigration(from: source.id, into: build) {
            if build.preferredSaveProfileID != existing.id {
                build.preferredSaveProfileID = existing.id
                build.modifiedAt = now()
                try builds.updateBuildMetadata(build)
            }
            makeGamePreferred(existing.id, playedBy: build)
            return GBStudioMigrationStart(
                context: LaunchContext(gameID: build.gameID, buildID: build.id, saveProfileID: existing.id),
                outcome: .alreadyMigrated
            )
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
        makeGamePreferred(pending.id, playedBy: build)
        let started = LaunchContext(gameID: build.gameID, buildID: build.id, saveProfileID: pending.id)
        // A probe that fails only means the migration waits for the game's own first save.
        if let donor = cached ?? ((try? bootSave?(build.id, build.system)) ?? nil) {
            try saves.replacePersistentSaveData(donor, profileID: pending.id, writtenByBuildID: build.id)
            return GBStudioMigrationStart(context: started, outcome: try finish(profileID: pending.id))
        }
        return GBStudioMigrationStart(context: started, outcome: nil)
    }

    /// The migrated save becomes the Game's preferred save when the Build it was made for is the
    /// Game's preferred Build, since that is the Build Play launches. When another Build is the
    /// preferred one, Play would launch it with a save it can't read, so only the new Build is
    /// pinned to the save. A failure to record this never fails the migration.
    private func makeGamePreferred(_ profileID: UUID, playedBy build: Build) {
        guard let games, var game = try? games.fetchGame(id: build.gameID),
              game.preferredBuildID == build.id, game.preferredSaveProfileID != profileID
        else { return }
        game.preferredSaveProfileID = profileID
        game.modifiedAt = now()
        try? games.updateGame(game)
    }

    /// Completes a pending migration once the Build has saved. Nil when the profile isn't pending.
    public func finish(profileID: UUID) throws -> GBStudioMigrationOutcome? {
        guard let profile = try profiles.fetchSaveProfile(id: profileID),
              let sourceProfileID = profile.pendingMigrationFromProfileID
        else { return nil }
        guard profile.persistentSaveAssetID != nil, let destinationBuildID = profile.saveWrittenByBuildID else {
            return .waitingForFirstSave
        }

        // Starting a migration makes the profile its new Build's default, which is how finishing
        // knows the Build it was meant for.
        let outcome: GBStudioMigrationOutcome
        if try builds.fetchBuild(id: destinationBuildID)?.preferredSaveProfileID == profileID {
            outcome = try migrate(sourceProfileID: sourceProfileID, destinationProfile: profile, destinationBuildID: destinationBuildID)
        } else {
            outcome = .unavailable(.savedByAnotherBuild(buildID: destinationBuildID))
        }
        guard var current = try profiles.fetchSaveProfile(id: profileID) else { return outcome }
        current.pendingMigrationFromProfileID = nil
        if case .migrated = outcome { current.migratedFromProfileID = sourceProfileID }
        current.modifiedAt = now()
        try profiles.updateSaveProfile(current)
        return outcome
    }

    private func migrate(
        sourceProfileID: UUID, destinationProfile: SaveProfile, destinationBuildID: UUID
    ) throws -> GBStudioMigrationOutcome {
        guard let sourceProfile = try profiles.fetchSaveProfile(id: sourceProfileID),
              let sourceBuildID = try writerID(of: sourceProfile),
              let sourceSave = try saves.loadPersistentSave(for: sourceProfile),
              let destinationSave = try saves.loadPersistentSave(for: destinationProfile),
              let sourceImage = try? images.readImage(buildID: sourceBuildID),
              let destinationImage = try? images.readImage(buildID: destinationBuildID)
        else { return .unavailable(.sourceUnavailable) }
        // Variables only ever move between Builds of one Game, whatever the profiles point at.
        let gameID = destinationProfile.gameID
        guard sourceProfile.gameID == gameID, try builds.fetchBuild(id: destinationBuildID)?.gameID == gameID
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

    /// The Build that wrote a profile's save. A save imported as a file records none, so the Build in
    /// the Game whose ROM holds the save's signature stands in: GB Studio writes that signature into
    /// every save, and each build's ROM holds only its own. A recorded writer from another Game
    /// counts as none, so one Game's ROM and map never read another's save.
    private func writerID(of profile: SaveProfile) throws -> UUID? {
        if let recorded = profile.saveWrittenByBuildID {
            return try builds.fetchBuild(id: recorded)?.gameID == profile.gameID ? recorded : nil
        }
        guard profile.persistentSaveAssetID != nil, let save = try saves.loadPersistentSave(for: profile) else { return nil }
        return try builds.fetchBuilds(gameID: profile.gameID).first { build in
            guard let image = try? images.readImage(buildID: build.id) else { return false }
            return GBStudioSaveMigration.isReadable(save: save, by: image)
        }?.id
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

/// What to tell the player when a migration finishes or can't.
public struct GBStudioMigrationSummary: Equatable, Sendable {
    public let title: String
    public let message: String

    public init(title: String, message: String) {
        self.title = title
        self.message = message
    }
}

extension GBStudioMigrationOutcome {
    public var summary: GBStudioMigrationSummary {
        let unchanged = "Your original save is unchanged."
        switch self {
        case .waitingForFirstSave:
            return GBStudioMigrationSummary(
                title: "Waiting for This Build to Save",
                message: "Your progress carries over once this build has saved. Keep playing until the game saves, which depends on the game, then close it."
            )
        case .migrated(let report):
            let moved = report.slots.map(\.migratedVariables).max() ?? 0
            var lines = ["Moved \(moved) saved variables over by name."]
            if !report.droppedNames.isEmpty {
                let count = report.droppedNames.count
                lines.append("\(count) variable\(count == 1 ? "" : "s") from the old build \(count == 1 ? "has" : "have") no match in this one.")
            }
            if !report.orphanedSourceBanks.isEmpty {
                let slots = report.orphanedSourceBanks.map { String($0 + 1) }.joined(separator: ", ")
                lines.append("Save slot \(slots) of the old build has no counterpart in this one, so it stays behind.")
            }
            if report.carriedCheckpoint {
                lines.append("This game keeps its own place in the save, so it should put you back where you left off. If it can't, it starts you at its usual restart point with your progress kept.")
            } else {
                lines.append("The place you were standing wasn't kept. This game starts from its own restart point with your progress carried over, because scenes and scripts sit at different addresses in each build.")
            }
            lines.append(unchanged)
            return GBStudioMigrationSummary(title: "Progress Carried Over", message: lines.joined(separator: "\n"))
        case .alreadyMigrated:
            return GBStudioMigrationSummary(
                title: "Already Carried Over",
                message: "This build already has a copy made from that save, and it plays that copy now.\n\(unchanged)"
            )
        case .unavailable(let reason):
            let why: String
            switch reason {
            case .missingVariableMap:
                why = "A build has no variables file attached, so variables can’t be matched by name."
            case .sourceUnavailable:
                // The original may be what's gone, so this one doesn't say it is unchanged.
                return GBStudioMigrationSummary(
                    title: "Couldn’t Carry Progress Over",
                    message: "The original save or a build’s ROM couldn’t be read. This build keeps its own save."
                )
            case .layoutMismatch:
                why = "The two builds store their variables in different ways, so moving values could scramble them."
            case .savedByAnotherBuild:
                why = "A different build saved into it first, so it holds that build’s play rather than a fresh start to carry progress into."
            case .cannotMigrate(.noCommonSlots):
                why = "The old save has progress only in slots this build hasn’t saved to yet. Save once in the slot you want to carry over, then migrate again."
            case .cannotMigrate:
                why = "The saves don’t have the shape a migration needs."
            }
            return GBStudioMigrationSummary(
                title: "Couldn’t Carry Progress Over",
                message: "\(why) This build keeps its own save. \(unchanged)"
            )
        }
    }
}
