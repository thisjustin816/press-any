import EmulatorDomain
import Foundation

public enum SaveDeclarationError: Error, Equatable {
    case sameBuild
    case differentGames
}

/// Why a Save Profile's battery save may not work with a Build other than the one that wrote it.
public enum SaveCompatibilityRisk: Equatable, Sendable {
    case declaredNonShare
    case differentRegionOrLanguage(writtenRegion: String, playingRegion: String, writtenLanguage: String?, playingLanguage: String?)
    /// The Build about to play has an older version than the one that wrote the save, which may
    /// not read what a later version saved.
    case olderVersion(writtenVersion: String, playingVersion: String)
    /// One of the Builds was made with GB Studio, whose builds can move saved variables around
    /// even at the same engine version.
    case gbStudio
    /// The Builds were made with different tools or tool versions, named as detected.
    case differentTools(writtenWith: [String], playingWith: [String])
    /// The cartridge headers declare different save hardware: mapper type or save RAM size.
    case differentSaveHardware
}

public struct SaveCompatibilityAssessment: Equatable, Sendable {
    /// The Build that last wrote the save, when it isn't the one about to play.
    public let writtenBy: Build?
    public let risks: [SaveCompatibilityRisk]

    public var isRisky: Bool { !risks.isEmpty }

    public init(writtenBy: Build?, risks: [SaveCompatibilityRisk]) {
        self.writtenBy = writtenBy
        self.risks = risks
    }

    public static let safe = SaveCompatibilityAssessment(writtenBy: nil, risks: [])
}

/// Checks a launch's save before it plays: a save written by another Build is risky
/// according to the pair's declaration, or their detected tools, save hardware and release
/// metadata. A save with no recorded writer isn't flagged.
public struct AssessSaveCompatibility: Sendable {
    private let builds: any BuildRepository
    private let profiles: any SaveProfileRepository
    private let reports: any ToolchainReportRepository
    private let images: any BuildImageResolving
    private let assetStore: any AssetStore

    public init(
        builds: any BuildRepository,
        profiles: any SaveProfileRepository,
        reports: any ToolchainReportRepository,
        images: any BuildImageResolving,
        assetStore: any AssetStore
    ) {
        self.builds = builds
        self.profiles = profiles
        self.reports = reports
        self.images = images
        self.assetStore = assetStore
    }

    public func execute(context: LaunchContext) throws -> SaveCompatibilityAssessment {
        guard let profile = try profiles.fetchSaveProfile(id: context.saveProfileID),
              profile.persistentSaveAssetID != nil,
              let writerID = profile.saveWrittenByBuildID, writerID != context.buildID,
              let writer = try builds.fetchBuild(id: writerID),
              let playing = try builds.fetchBuild(id: context.buildID)
        else { return .safe }

        let declaration = try builds.fetchSaveDeclarations(buildID: writer.id)
            .first { $0.otherBuildID(than: writer.id) == playing.id }
        if declaration?.compatibility == .sharesSaves { return .safe }
        var risks: [SaveCompatibilityRisk] = declaration?.compatibility == .doesNotShareSaves ? [.declaredNonShare] : []
        if let writtenRegion = Self.recorded(writer.region), let playingRegion = Self.recorded(playing.region) {
            let writtenLanguage = Self.recorded(writer.language)
            let playingLanguage = Self.recorded(playing.language)
            let languagesDiffer = writtenLanguage.flatMap { written in
                playingLanguage.map { !Self.overlap(written, $0) }
            } ?? false
            if !Self.overlap(writtenRegion, playingRegion) || languagesDiffer {
                risks.append(.differentRegionOrLanguage(
                    writtenRegion: writtenRegion, playingRegion: playingRegion,
                    writtenLanguage: writtenLanguage, playingLanguage: playingLanguage
                ))
            }
        }
        if writer.gameID == playing.gameID, let writtenVersion = writer.versionString, let playingVersion = playing.versionString,
           let writtenKey = Self.releaseKey(writer.versionSortKey), let playingKey = Self.releaseKey(playing.versionSortKey),
           playingKey < writtenKey {
            risks.append(.olderVersion(writtenVersion: writtenVersion, playingVersion: playingVersion))
        }
        if declaration?.compatibility == .doesNotShareSaves {
            return SaveCompatibilityAssessment(writtenBy: writer, risks: risks)
        }
        let writerReports: [ToolchainDetectionReport]
        let playingReports: [ToolchainDetectionReport]
        do {
            writerReports = try reports.fetchReports(buildID: writer.id)
            playingReports = try reports.fetchReports(buildID: playing.id)
        } catch {
            guard !risks.isEmpty else { throw error }
            return SaveCompatibilityAssessment(writtenBy: writer, risks: risks)
        }
        let writerTools = Self.tools(in: writerReports)
        let playingTools = Self.tools(in: playingReports)
        if (writerTools + playingTools).contains(where: Self.isGBStudio) {
            risks.append(.gbStudio)
        } else if playing.system != .gameBoyAdvance, !writerReports.isEmpty, !playingReports.isEmpty, writerTools != playingTools {
            // A GBA game's marks come and go with the functions a version uses, so a difference there
            // doesn't mean other tools.
            risks.append(.differentTools(writtenWith: writerTools, playingWith: playingTools))
        }
        // Unreadable images skip this check rather than block the launch; the launch itself
        // reports a missing image.
        if let writerHardware = saveHardware(of: writer), let playingHardware = saveHardware(of: playing),
           writerHardware != playingHardware {
            risks.append(.differentSaveHardware)
        }
        return SaveCompatibilityAssessment(writtenBy: writer, risks: risks)
    }

    /// Whether a tool entry from `tools(in:)` is GB Studio.
    static func isGBStudio(_ tool: String) -> Bool {
        tool.lowercased().filter(\.isLetter).hasPrefix("gbstudio")
    }

    /// The toolchain and engine components, as "Name Version", sorted.
    static func tools(in reports: [ToolchainDetectionReport]) -> [String] {
        reports.flatMap(\.components)
            .filter { $0.kind == .toolchain || $0.kind == .engine }
            .map { [$0.name, $0.version].compactMap { $0 }.joined(separator: " ") }
            .sorted()
    }

    /// Whether two region or language lists, as No-Intro writes them ("USA, Europe", "En, Fr"),
    /// share an entry. World covers every region, so a "USA, Europe" save on a "USA" or "World"
    /// Build isn't flagged.
    private static func overlap(_ first: String, _ second: String) -> Bool {
        func entries(_ list: String) -> Set<String> {
            Set(list.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces).lowercased() })
        }
        let firstEntries = entries(first)
        let secondEntries = entries(second)
        return firstEntries.contains("world") || secondEntries.contains("world") || !firstEntries.isDisjoint(with: secondEntries)
    }

    /// A version sort key without its build metadata, which semver gives no precedence: "0.3.0+live1"
    /// and "0.3.0+live2" are the same release.
    private static func releaseKey(_ sortKey: String?) -> Substring? {
        guard let sortKey else { return nil }
        return sortKey[..<(sortKey.firstIndex(of: "+") ?? sortKey.endIndex)]
    }

    private static func recorded(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }
        return trimmed
    }

    /// The header's cartridge type and RAM size bytes, at 0x147 and 0x149.
    private func saveHardware(of build: Build) -> [UInt8]? {
        guard let image = try? images.readImage(buildID: build.id), image.count > 0x149 else { return nil }
        return [image[image.startIndex + 0x147], image[image.startIndex + 0x149]]
    }
}

/// Pins a GB Studio Build to the Save Profile it plays, so it keeps that save when the Game's
/// default profile moves and is never pointed at a save another Build wrote.
///
/// Revisit this when GB Studio ships a major update. It rests on today's behavior: a build rejects a
/// save signed by any other build, so a GB Studio save belongs to the one build that wrote it and
/// only a migration moves it. If GB Studio ever makes saves portable between builds, following the
/// Game's default profile may be right again.
public struct PinGBStudioBuildToSave: Sendable {
    private let builds: any BuildRepository
    private let profiles: any SaveProfileRepository
    private let reports: any ToolchainReportRepository

    public init(
        builds: any BuildRepository,
        profiles: any SaveProfileRepository,
        reports: any ToolchainReportRepository
    ) {
        self.builds = builds
        self.profiles = profiles
        self.reports = reports
    }

    /// Pins an unpinned GB Studio Build to the launch's profile when that profile has no save yet or
    /// the Build wrote its save. A save with no recorded writer isn't assumed to be the Build's own. Returns whether it pinned. A save another Build wrote isn't pinned: the launch
    /// prompt handles it, and Migrate a Copy or Start a New Save pins the Build then.
    @discardableResult
    public func execute(_ context: LaunchContext) throws -> Bool {
        guard var build = try builds.fetchBuild(id: context.buildID), build.preferredSaveProfileID == nil,
              let profile = try profiles.fetchSaveProfile(id: context.saveProfileID), profile.gameID == build.gameID,
              profile.persistentSaveAssetID == nil || profile.saveWrittenByBuildID == build.id,
              try AssessSaveCompatibility.tools(in: reports.fetchReports(buildID: build.id)).contains(where: AssessSaveCompatibility.isGBStudio)
        else { return false }
        build.preferredSaveProfileID = profile.id
        build.modifiedAt = Date()
        try builds.updateBuildMetadata(build)
        return true
    }
}

/// Lets GB Studio Builds follow a save the player has just made the Game's preferred save. A Build's
/// own pin outranks the Game's preferred save when Play picks a save, and a GB Studio Build is pinned
/// to its save on its first launch without the player choosing it, so without this a save marked
/// preferred, or imported as preferred, would be skipped and Play would go on with the old save.
/// A Build with no pin follows the Game's preferred save. The launch check still stops a Build that
/// can't read it, and the Build is pinned again when it is safe to.
public struct ReleaseGBStudioPins: Sendable {
    private let builds: any BuildRepository
    private let reports: any ToolchainReportRepository
    private let now: @Sendable () -> Date

    public init(
        builds: any BuildRepository,
        reports: any ToolchainReportRepository,
        now: @escaping @Sendable () -> Date = Date.init
    ) {
        self.builds = builds
        self.reports = reports
        self.now = now
    }

    /// Clears the pin of each GB Studio Build in the Game that is pinned to another save. Returns how
    /// many it cleared. A Build that isn't GB Studio keeps its pin, which only the player sets.
    @discardableResult
    public func execute(gameID: UUID, preferring profileID: UUID) throws -> Int {
        var released = 0
        for var build in try builds.fetchBuilds(gameID: gameID) {
            guard let pinned = build.preferredSaveProfileID, pinned != profileID,
                  try AssessSaveCompatibility.tools(in: reports.fetchReports(buildID: build.id))
                      .contains(where: AssessSaveCompatibility.isGBStudio)
            else { continue }
            build.preferredSaveProfileID = nil
            build.modifiedAt = now()
            try builds.updateBuildMetadata(build)
            released += 1
        }
        return released
    }
}

/// Chooses a save for a risky launch: a copy, a blank save, or a declared share of the current
/// profile. A copy or blank save becomes the Build's default profile, and the Game's preferred save
/// when the Build is the Game's preferred Build.
public struct ChooseSaveForBuild: Sendable {
    private let games: any GameRepository
    private let builds: any BuildRepository
    private let profiles: any SaveProfileRepository
    private let assets: any ManagedAssetRepository
    private let assetStore: any AssetStore
    private let now: @Sendable () -> Date
    private let makeID: @Sendable () -> UUID

    public init(
        games: any GameRepository,
        builds: any BuildRepository,
        profiles: any SaveProfileRepository,
        assets: any ManagedAssetRepository,
        assetStore: any AssetStore,
        now: @escaping @Sendable () -> Date = Date.init,
        makeID: @escaping @Sendable () -> UUID = UUID.init
    ) {
        self.games = games
        self.builds = builds
        self.profiles = profiles
        self.assets = assets
        self.assetStore = assetStore
        self.now = now
        self.makeID = makeID
    }

    /// Copies the launch's save into a new profile for the Build; the original isn't touched. The copy
    /// is named after the save its lineage started at (`SaveProfileNaming`).
    public func playWithCopy(_ context: LaunchContext) throws -> LaunchContext {
        let (build, profile) = try fetch(context)
        let name = try SaveProfileNaming.copyName(of: profile, for: build, parent: { try profiles.fetchSaveProfile(id: $0) })
        let copy = try DuplicateSaveProfile(profiles: profiles, assets: assets, assetStore: assetStore, now: now, makeID: makeID)
            .execute(sourceProfileID: profile.id, name: name)
        return try makeDefault(copy, for: build)
    }

    /// Starts a blank profile for the Build, named "New Save" as Play names one, numbered when the
    /// Game already has that name.
    public func playWithNewSave(_ context: LaunchContext) throws -> LaunchContext {
        let (build, _) = try fetch(context)
        let name = SaveProfileNaming.availableName(
            "New Save", existing: try profiles.fetchSaveProfiles(gameID: build.gameID).map(\.displayName)
        )
        let blank = try CreateBlankSaveProfile(games: games, profiles: profiles, now: now, makeID: makeID)
            .execute(gameID: build.gameID, name: name)
        return try makeDefault(blank, for: build)
    }

    public func playSharingSaves(_ context: LaunchContext, writtenByBuildID: UUID) throws -> LaunchContext {
        _ = try fetch(context)
        try builds.setSaveCompatibility(between: context.buildID, and: writtenByBuildID, compatibility: .sharesSaves)
        return context
    }

    private func fetch(_ context: LaunchContext) throws -> (Build, SaveProfile) {
        guard let build = try builds.fetchBuild(id: context.buildID) else {
            throw BuildOperationError.buildNotFound(context.buildID)
        }
        guard let profile = try profiles.fetchSaveProfile(id: context.saveProfileID) else {
            throw SaveProfileOperationError.sourceProfileNotFound(context.saveProfileID)
        }
        return (build, profile)
    }

    private func makeDefault(_ profile: SaveProfile, for build: Build) throws -> LaunchContext {
        var updated = build
        updated.preferredSaveProfileID = profile.id
        updated.modifiedAt = now()
        try builds.updateBuildMetadata(updated)
        try MakeSaveGamePreferred(games: games, builds: builds, now: now).execute(profileID: profile.id, playedBy: updated)
        return LaunchContext(gameID: build.gameID, buildID: build.id, saveProfileID: profile.id)
    }
}
