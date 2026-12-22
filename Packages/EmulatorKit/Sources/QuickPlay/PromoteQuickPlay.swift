import EmulationSession
import EmulatorApplication
import EmulatorDomain
import Foundation
import Importing

public enum QuickPlaySaveDisposition: Equatable, Sendable {
    case keepExisting
    case replaceExisting(profileID: UUID)
    case createProfile(name: String)
}

/// A step after the save that didn't finish. The Build and its save are in the library either way.
public enum QuickPlayPromotionShortfall: Equatable, Hashable, Sendable {
    /// The session's resume point couldn't be moved to the library, so the session is kept and
    /// can still be continued from Quick Play.
    case resumePointNotMoved
    /// The promoted Build couldn't be set to play the kept save, so Play may pick another one.
    case buildDefaultSaveNotSet
    /// Some of the session's prints couldn't be added to the Game's Captures, so the session is
    /// kept with them.
    case printsNotMoved
    /// Some of the session's recordings couldn't be added to the Game's Captures, so the session
    /// is kept with them.
    case recordingsNotMoved
    /// Some of the session's screenshots couldn't be added to the Game's Captures, so the session
    /// is kept with them.
    case screenshotsNotMoved
}

public struct QuickPlayPromotionResult: Equatable, Sendable {
    public let importResult: ROMImportResult
    /// The promoted Build as it stands now, with the kept save as its default.
    public let build: Build
    public let saveProfile: SaveProfile?
    /// The copy of a replaced profile taken before its save was overwritten.
    public let safetyCopy: SaveProfile?
    public let shortfalls: Set<QuickPlayPromotionShortfall>

    public init(
        importResult: ROMImportResult,
        build: Build? = nil,
        saveProfile: SaveProfile?,
        safetyCopy: SaveProfile? = nil,
        shortfalls: Set<QuickPlayPromotionShortfall> = []
    ) {
        self.importResult = importResult
        self.build = build ?? importResult.build
        self.saveProfile = saveProfile
        self.safetyCopy = safetyCopy
        self.shortfalls = shortfalls
    }
}

public enum PromoteQuickPlayError: Error, Equatable {
    /// The library doesn't hold games for the session's system.
    case unsupportedSystem(GameSystem)
    case temporaryBatteryMissing(UUID)
    case profileNotFound(UUID)
    /// A save can only replace a profile of the Game the Build is promoted into.
    case profileInDifferentGame(profileID: UUID)
    /// The Build is in the library but the save step failed. The session is kept, so promoting it
    /// again, from a fresh analysis, finds the Build already imported and only redoes the save.
    case importedButSaveFailed(gameID: UUID, buildID: UUID)
}

public struct PromoteQuickPlay: Sendable {
    private let analyzer: ROMImportAnalyzer
    private let committer: ImportCommitter
    private let workspace: QuickPlayWorkspace
    private let builds: any BuildRepository
    private let profiles: any SaveProfileRepository
    private let states: any SaveStateRepository
    private let assets: any ManagedAssetRepository
    private let assetStore: any AssetStore
    private let prints: PrintCaptures?
    private let recordings: RecordingCaptures?
    private let screenshots: ScreenshotCaptures?
    private let persistentSaveService: PersistentSaveService
    private let now: @Sendable () -> Date
    private let makeID: @Sendable () -> UUID

    public init(
        analyzer: ROMImportAnalyzer,
        committer: ImportCommitter,
        workspace: QuickPlayWorkspace,
        builds: any BuildRepository,
        profiles: any SaveProfileRepository,
        states: any SaveStateRepository,
        assets: any ManagedAssetRepository,
        assetStore: any AssetStore,
        prints: PrintCaptures? = nil,
        recordings: RecordingCaptures? = nil,
        screenshots: ScreenshotCaptures? = nil,
        now: @escaping @Sendable () -> Date = Date.init,
        makeID: @escaping @Sendable () -> UUID = UUID.init
    ) {
        self.prints = prints
        self.recordings = recordings
        self.screenshots = screenshots
        self.analyzer = analyzer
        self.committer = committer
        self.workspace = workspace
        self.builds = builds
        self.profiles = profiles
        self.states = states
        self.assets = assets
        self.assetStore = assetStore
        self.persistentSaveService = PersistentSaveService(profiles: profiles, assets: assets, assetStore: assetStore, now: now)
        self.now = now
        self.makeID = makeID
    }

    public func analyze(_ session: QuickPlaySession, targetGameID: UUID?) throws -> ROMImportAnalysis {
        guard session.canJoinLibrary else { throw PromoteQuickPlayError.unsupportedSystem(session.system) }
        return try analyzer.analyzeROM(at: session.imageURL, targetGameID: targetGameID, originalFilename: session.originalFilename)
    }

    public func promote(
        session: QuickPlaySession,
        plan: ROMImportPlan,
        saveDisposition: QuickPlaySaveDisposition
    ) throws -> QuickPlayPromotionResult {
        guard session.canJoinLibrary else { throw PromoteQuickPlayError.unsupportedSystem(session.system) }
        // Check a replacement before committing, so a refused one leaves nothing half-imported.
        var replacement: (profile: SaveProfile, battery: Data)?
        if case .replaceExisting(let profileID) = saveDisposition {
            guard let profile = try profiles.fetchSaveProfile(id: profileID) else {
                throw PromoteQuickPlayError.profileNotFound(profileID)
            }
            switch plan.disposition {
            case .createGame:
                throw PromoteQuickPlayError.profileInDifferentGame(profileID: profileID)
            case .addBuild(let gameID) where gameID != profile.gameID:
                throw PromoteQuickPlayError.profileInDifferentGame(profileID: profileID)
            default:
                break
            }
            guard let battery = try workspace.temporaryBatteryData(sessionID: session.id) else {
                throw PromoteQuickPlayError.temporaryBatteryMissing(session.id)
            }
            replacement = (profile, battery)
        }

        let result = try committer.commit(plan)
        let promotedProfile: SaveProfile?
        var safetyCopy: SaveProfile?
        do {
            switch saveDisposition {
            case .keepExisting:
                promotedProfile = nil
            case .replaceExisting(let profileID):
                guard let replacement, replacement.profile.gameID == result.game.id else {
                    throw PromoteQuickPlayError.profileInDifferentGame(profileID: profileID)
                }
                let kept = try KeepSafetyCopy(profiles: profiles, assets: assets, assetStore: assetStore, now: now, makeID: makeID)
                    .execute(of: replacement.profile, kind: .beforeQuickPlay)
                safetyCopy = kept?.profile
                do {
                    promotedProfile = try persistentSaveService.replacePersistentSaveData(
                        replacement.battery,
                        profileID: profileID,
                        writtenByBuildID: result.build.id
                    )
                } catch {
                    // The profile still has its old save, so a copy made for it isn't needed.
                    if let kept, kept.isNew { profiles.discardNewProfile(kept.profile, assets: assets, files: assetStore) }
                    throw error
                }
            case .createProfile(let name):
                // A save copied into the session from the library is where the new one came from,
                // when it lands in the same Game.
                let source = try session.sourceSaveProfileID.flatMap { try profiles.fetchSaveProfile(id: $0) }
                promotedProfile = try createProfile(
                    gameID: result.game.id,
                    name: name,
                    copiedFromProfileID: source?.gameID == result.game.id ? source?.id : nil,
                    temporaryBattery: try workspace.temporaryBatteryData(sessionID: session.id),
                    writtenByBuildID: result.build.id
                )
            }
        } catch let error as PromoteQuickPlayError {
            throw error
        } catch {
            throw PromoteQuickPlayError.importedButSaveFailed(gameID: result.game.id, buildID: result.build.id)
        }
        // The Build and its save are in the library now, so what follows can't undo them. Each
        // step that doesn't finish is reported instead, and the session is kept while it still
        // holds the only copy of the resume point.
        var build = result.build
        var shortfalls: Set<QuickPlayPromotionShortfall> = []
        if let promotedProfile {
            do {
                try adoptAutoState(of: session, buildID: result.build.id, profileID: promotedProfile.id)
            } catch {
                shortfalls.insert(.resumePointNotMoved)
            }
            // Play on this Build continues what was kept, even when the Build was already in the
            // library. The Game's default and other Builds stay as they were.
            do {
                build = try setDefaultSave(promotedProfile.id, buildID: result.build.id)
            } catch {
                shortfalls.insert(.buildDefaultSaveNotSet)
            }
        }
        do {
            try adoptPrints(of: session, gameID: result.game.id, buildID: result.build.id, profileID: promotedProfile?.id)
        } catch {
            shortfalls.insert(.printsNotMoved)
        }
        do {
            try adoptRecordings(of: session, gameID: result.game.id, buildID: result.build.id, profileID: promotedProfile?.id)
        } catch {
            shortfalls.insert(.recordingsNotMoved)
        }
        do {
            try adoptScreenshots(of: session, gameID: result.game.id, buildID: result.build.id, profileID: promotedProfile?.id)
        } catch {
            shortfalls.insert(.screenshotsNotMoved)
        }
        let keepsSession: Set<QuickPlayPromotionShortfall> = [.resumePointNotMoved, .printsNotMoved, .recordingsNotMoved, .screenshotsNotMoved]
        if shortfalls.isDisjoint(with: keepsSession) {
            // Promotion is complete; a sandbox left behind is removed by retention.
            try? workspace.discard(sessionID: session.id)
        }
        return QuickPlayPromotionResult(
            importResult: result,
            build: build,
            saveProfile: promotedProfile,
            safetyCopy: safetyCopy,
            shortfalls: shortfalls
        )
    }

    /// Adds the session's prints to the Game's Captures, oldest first, with the Build and any
    /// profile the save was kept in. A retry after a failure finds the ones already added.
    private func adoptPrints(of session: QuickPlaySession, gameID: UUID, buildID: UUID, profileID: UUID?) throws {
        guard let prints else { return }
        for (slip, printedAt) in try QuickPlayPrints(session: session, files: assetStore).slips() {
            try prints.save(slip, gameID: gameID, buildID: buildID, saveProfileID: profileID, printedAt: printedAt)
        }
    }

    /// Adds the session's recordings to the Game's Captures, oldest first, with the Build and any
    /// profile the save was kept in. A retry after a failure finds the ones already added.
    private func adoptRecordings(of session: QuickPlaySession, gameID: UUID, buildID: UUID, profileID: UUID?) throws {
        guard let recordings else { return }
        for recording in try QuickPlayRecordings(session: session, files: assetStore).recordings() {
            do {
                try recordings.save(
                    recordingAt: recording.url, id: recording.id, gameID: gameID, buildID: buildID,
                    saveProfileID: profileID, recordedAt: recording.recordedAt
                )
            } catch RecordingCapturesError.emptyRecording {
                // Nothing was recorded, so nothing is lost by leaving it behind.
            }
        }
    }

    /// Adds the session's screenshots to the Game's Captures, oldest first, with the Build and any
    /// profile the save was kept in. A retry after a failure finds the ones already added.
    private func adoptScreenshots(of session: QuickPlaySession, gameID: UUID, buildID: UUID, profileID: UUID?) throws {
        guard let screenshots else { return }
        for screenshot in try QuickPlayScreenshots(session: session, files: assetStore).screenshots() {
            try screenshots.save(
                png: assetStore.readData(at: screenshot.url), id: screenshot.id, gameID: gameID, buildID: buildID,
                saveProfileID: profileID, takenAt: screenshot.takenAt
            )
        }
    }

    private func setDefaultSave(_ profileID: UUID, buildID: UUID) throws -> Build {
        struct BuildMissing: Error {}
        guard var build = try builds.fetchBuild(id: buildID) else { throw BuildMissing() }
        guard build.preferredSaveProfileID != profileID else { return build }
        build.preferredSaveProfileID = profileID
        build.modifiedAt = now()
        try builds.updateBuildMetadata(build)
        return build
    }

    /// Brings the session's autosave in as the Build's Auto State for the promoted profile, so the
    /// first launch resumes there under the usual Resume Games policy. An autosave taken before
    /// the session's battery save was last written is left out, as it would roll that save back.
    private func adoptAutoState(of session: QuickPlaySession, buildID: UUID, profileID: UUID) throws {
        guard assetStore.fileExists(at: session.autoStateURL),
              let record = session.autoStateRecord(files: assetStore),
              !session.autoStateIsUnsafeToRestore(files: assetStore)
        else { return }
        let payload = try assetStore.readData(at: session.autoStateURL)
        let stateID = makeID()
        let destination = assetStore.stateURL(stateID: stateID)
        let relativePath = try assetStore.managedRelativePath(for: destination)
        try assetStore.writeDataAtomically(payload, to: destination)

        // Taken after the save was written, so the newer-save check offers it.
        let timestamp = now()
        let asset = ManagedAsset(
            id: makeID(),
            kind: .saveState,
            storageClass: .userData,
            contentSHA256: assetStore.hashData(payload),
            byteLength: Int64(payload.count),
            relativePath: relativePath,
            integrityStatus: .verified,
            createdAt: timestamp
        )
        do {
            try assets.insertAsset(asset)
            do {
                let existing = try states.fetchSaveStates(buildID: buildID, saveProfileID: profileID)
                try states.insertSaveState(SaveState(
                    id: stateID,
                    buildID: buildID,
                    saveProfileID: profileID,
                    core: record.core,
                    stateSerializationVersion: record.stateSerializationVersion,
                    stateAssetID: asset.id,
                    kind: .auto,
                    autoSequence: (existing.compactMap(\.autoSequence).max() ?? 0) + 1,
                    playtimeSeconds: record.playtimeSeconds,
                    createdAt: timestamp
                ))
            } catch {
                try? assets.deleteAsset(id: asset.id)
                throw error
            }
        } catch {
            try? assetStore.removeIfExists(destination)
            throw error
        }
    }

    private func createProfile(
        gameID: UUID, name: String, copiedFromProfileID: UUID?, temporaryBattery: Data?, writtenByBuildID: UUID
    ) throws -> SaveProfile {
        let timestamp = now()
        var profile = SaveProfile(
            id: makeID(),
            gameID: gameID,
            displayName: name,
            copiedFromProfileID: copiedFromProfileID,
            createdAt: timestamp,
            modifiedAt: timestamp
        )
        try profiles.insertSaveProfile(profile)
        do {
            if let temporaryBattery, !temporaryBattery.isEmpty {
                profile = try persistentSaveService.replacePersistentSaveData(
                    temporaryBattery,
                    profileID: profile.id,
                    writtenByBuildID: writtenByBuildID
                )
            }
            return profile
        } catch {
            try? profiles.deleteSaveProfile(id: profile.id)
            throw error
        }
    }
}
