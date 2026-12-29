import EmulatorApplication
import EmulatorDomain
import Foundation
import GameIdentity

public enum ExportLibraryFilesError: LocalizedError, Equatable {
    case buildNotFound(UUID)
    case gameNotFound(UUID)
    case saveProfileNotFound(UUID)
    /// The profile is blank: the game hasn't saved to it yet.
    case noSave(UUID)
    /// The Build has no GB Studio globals file attached, or its file is gone.
    case noVariableMap(UUID)
    /// The size isn't one this save can be exported at.
    case sizeNotOffered

    public var errorDescription: String? {
        switch self {
        case .buildNotFound, .gameNotFound, .saveProfileNotFound:
            "It’s no longer in the library."
        case .noSave:
            "There’s no save to export yet. The game hasn’t saved to this profile."
        case .noVariableMap:
            "This Build’s variable map isn’t in the library."
        case .sizeNotOffered:
            "That size isn’t available for this save."
        }
    }
}

/// Copies a Build's ROM or a Save Profile's battery save out of the library into a folder the
/// caller chooses. The library's own files keep their content-addressed names; exports get readable
/// ones.
public struct ExportLibraryFiles: Sendable {
    private let games: any GameRepository
    private let builds: any BuildRepository
    private let profiles: any SaveProfileRepository
    private let maps: any BuildVariableMapRepository
    private let assets: any ManagedAssetRepository
    private let assetStore: any AssetStore
    private let images: any BuildImageResolving
    private let knownDumps: KnownDumpIndex?

    public init(
        games: any GameRepository,
        builds: any BuildRepository,
        profiles: any SaveProfileRepository,
        maps: any BuildVariableMapRepository,
        assets: any ManagedAssetRepository,
        assetStore: any AssetStore,
        images: any BuildImageResolving,
        knownDumps: KnownDumpIndex? = nil
    ) {
        self.games = games
        self.builds = builds
        self.profiles = profiles
        self.maps = maps
        self.assets = assets
        self.assetStore = assetStore
        self.images = images
        self.knownDumps = knownDumps
    }

    /// The Build's exact ROM, rebuilt first when it's patched. A good copy of a known dump takes
    /// No-Intro's name with GoodTools' verified mark, "[!]", a bad copy "[b]", and a hack or
    /// translation of one takes that name with the modification after it, as in
    /// "Pokemon - Crystal Version (USA, Europe) (Rev 1) [Clear patch by Jane v2.0].gbc". Anything
    /// else is named from its metadata the same way, as Import Review suggests.
    public func exportROM(buildID: UUID, to directory: URL) throws -> URL {
        let name = try romFilename(buildID: buildID)
        // Read through the resolver, which holds a patched ROM until it's read, so cache trimming
        // can't remove it first.
        return try write(try images.readImage(buildID: buildID), named: name, into: directory)
    }

    /// A save to put in a package, and the size to write it at.
    public struct PackagedSave: Equatable, Sendable {
        public let profileID: UUID
        public let size: SaveExportSize

        public init(profileID: UUID, size: SaveExportSize = .original) {
            self.profileID = profileID
            self.size = size
        }
    }

    /// The Build's ROM in a ZIP with a save, its GB Studio globals file, or both. The ZIP and the
    /// save take the ROM's name, so an emulator that pairs files by name loads the save. The globals
    /// file is always `globals.i`, since ZIP import finds a variable map by that name.
    public func exportPackage(
        buildID: UUID, save: PackagedSave?, includesVariableMap: Bool, to directory: URL
    ) throws -> URL {
        let romName = Self.safeFilename(try romFilename(buildID: buildID))
        let stem = (romName as NSString).deletingPathExtension
        var entries = [ZipArchiveEntry(relativePath: romName, data: try images.readImage(buildID: buildID))]
        if let save {
            entries.append(ZipArchiveEntry(relativePath: "\(stem).sav", data: try saveData(profileID: save.profileID, size: save.size)))
        }
        if includesVariableMap {
            entries.append(ZipArchiveEntry(relativePath: "globals.i", data: try variableMapData(buildID: buildID)))
        }
        return try write(try ZipArchiveWriter.archive(entries: entries), named: "\(stem).zip", into: directory)
    }

    /// Whether the Build has a GB Studio globals file to put in a package.
    public func hasVariableMap(buildID: UUID) throws -> Bool {
        try maps.fetchGlobalsMap(buildID: buildID) != nil
    }

    private func variableMapData(buildID: UUID) throws -> Data {
        guard let map = try maps.fetchGlobalsMap(buildID: buildID), let asset = try assets.fetchAsset(id: map.assetID) else {
            throw ExportLibraryFilesError.noVariableMap(buildID)
        }
        let source = try assetStore.managedURL(relativePath: asset.relativePath)
        guard assetStore.fileExists(at: source) else { throw ExportLibraryFilesError.noVariableMap(buildID) }
        return try assetStore.readData(at: source)
    }

    private func romFilename(buildID: UUID) throws -> String {
        guard let build = try builds.fetchBuild(id: buildID) else {
            throw ExportLibraryFilesError.buildNotFound(buildID)
        }
        guard let game = try games.fetchGame(id: build.gameID) else {
            throw ExportLibraryFilesError.gameNotFound(build.gameID)
        }
        let metadata = BuildImportMetadata(
            region: build.region,
            language: build.language,
            revision: build.revision,
            versionString: build.versionString,
            baseTitle: build.baseTitle,
            hackTitle: build.hackTitle,
            author: build.author,
            translation: build.translation,
            status: build.status
        )
        let fileExtension = build.system.rawValue
        switch knownDumps?.verification(of: build, sha1: \.imageSHA1, lookup: { try? builds.fetchBuild(id: $0) }) {
        case .verified(let dump):
            return "\(dump.name) [!].\(fileExtension)"
        case .badDump(let dump):
            return "\(dump.name) [b].\(fileExtension)"
        case .modified(let dump):
            // A hack without a recorded base is a hack of its Game, so a hack title that repeats
            // the Game's is no title of its own: "[Hack by Jane]". One in a Game of its own is named
            // for that Game, as canonicalFilename names it.
            var modification = metadata
            modification.baseTitle = modification.baseTitle ?? game.primaryTitle
            if FilenameMetadataParser.ownGameTitle(game.primaryTitle, for: modification) != nil {
                return FilenameMetadataParser.canonicalFilename(
                    fileExtension: fileExtension, title: game.primaryTitle, metadata: modification, unknownGroups: []
                )
            } else {
                let groups = FilenameMetadataParser.modificationGroups(for: modification)
                return "\(([dump.name] + groups).joined(separator: " ")).\(fileExtension)"
            }
        case .unknown, nil:
            if build.sourceKind == .importedImage,
               let original = try assets.fetchAsset(id: build.imageAssetID)?.originalFilename,
               let name = FilenameMetadataParser.parse(filename: original).filenamePreservingLayeredCredits(
                   fileExtension: fileExtension, title: game.primaryTitle, metadata: metadata
               ) {
                return name
            }
            return FilenameMetadataParser.canonicalFilename(
                fileExtension: fileExtension,
                title: game.primaryTitle,
                metadata: metadata,
                unknownGroups: []
            )
        }
    }

    /// The profile's battery save, named for the Game and the profile.
    public func exportSave(profileID: UUID, to directory: URL) throws -> URL {
        try exportSave(profileID: profileID, to: directory, size: .original)
    }

    /// The sizes the profile's save can be exported at.
    public func saveExportOptions(profileID: UUID) throws -> SaveExportOptions {
        let save = try batterySave(profileID: profileID)
        return BatterySaveSizing.options(
            for: try Data(contentsOf: save.source), header: header(for: save.profile, in: save.game)
        )
    }

    /// The save at `size`. The original size is the file as the library holds it, under the plain
    /// name. A smaller size is the start of it, and its name ends with the size, as in
    /// "Moon Garden - Main (8 KB).sav", so exports of different sizes stay apart.
    public func exportSave(profileID: UUID, to directory: URL, size: SaveExportSize) throws -> URL {
        let save = try batterySave(profileID: profileID)
        let name = "\(save.game.primaryTitle) - \(save.profile.displayName)"
        let data = try saveData(profileID: profileID, size: size)
        let suffix = size == .original ? "" : " (\(GBROMHeader.sizeDescription(data.count)))"
        return try write(data, named: "\(name)\(suffix).sav", into: directory)
    }

    private func saveData(profileID: UUID, size: SaveExportSize) throws -> Data {
        let save = try batterySave(profileID: profileID)
        let data = try Data(contentsOf: save.source)
        guard size != .original else { return data }
        let options = BatterySaveSizing.options(for: data, header: header(for: save.profile, in: save.game))
        do {
            return try BatterySaveSizing.bytes(of: data, size: size, options: options)
        } catch {
            throw ExportLibraryFilesError.sizeNotOffered
        }
    }

    /// The Build whose header says how big the save's RAM is: the one that last wrote the save,
    /// else the Game's preferred Build.
    static func headerBuildID(for profile: SaveProfile, in game: Game) -> UUID? {
        profile.saveWrittenByBuildID ?? game.preferredBuildID
    }

    /// Nil when that Build's image can't be read or is a Game Boy Advance game's, whose header doesn't
    /// size its save. Either leaves the save at its original size.
    private func header(for profile: SaveProfile, in game: Game) -> GBROMHeader? {
        guard let buildID = Self.headerBuildID(for: profile, in: game),
              let build = try? builds.fetchBuild(id: buildID), build.system != .gameBoyAdvance,
              let image = try? images.readImage(buildID: buildID) else { return nil }
        return try? GBROMHeaderParser.parse(image)
    }

    private func batterySave(profileID: UUID) throws -> (profile: SaveProfile, game: Game, source: URL) {
        guard let profile = try profiles.fetchSaveProfile(id: profileID) else {
            throw ExportLibraryFilesError.saveProfileNotFound(profileID)
        }
        guard let assetID = profile.persistentSaveAssetID, let asset = try assets.fetchAsset(id: assetID) else {
            throw ExportLibraryFilesError.noSave(profileID)
        }
        guard let game = try games.fetchGame(id: profile.gameID) else {
            throw ExportLibraryFilesError.gameNotFound(profile.gameID)
        }
        let source = try assetStore.managedURL(relativePath: asset.relativePath)
        guard assetStore.fileExists(at: source) else { throw ExportLibraryFilesError.noSave(profileID) }
        return (profile, game, source)
    }

    private func write(_ data: Data, named name: String, into directory: URL) throws -> URL {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let destination = Self.availableURL(for: Self.safeFilename(name), in: directory)
        try data.write(to: destination, options: .withoutOverwriting)
        return destination
    }

    /// A title can hold a slash or colon, which would name another folder or fail, and a leading
    /// dot would hide the file in Files.
    static func safeFilename(_ name: String) -> String {
        let replaced = name.map { "/\\:".contains($0) || $0.isNewline ? "-" : $0 }
        let trimmed = String(replaced).trimmingCharacters(in: .whitespaces)
        let visible = trimmed.drop { $0 == "." }
        return visible.isEmpty ? "Export" : String(visible)
    }

    /// "Name.gbc", then "Name 2.gbc" and so on, so an export never replaces an earlier one.
    static func availableURL(for name: String, in directory: URL) -> URL {
        let first = directory.appendingPathComponent(name)
        guard FileManager.default.fileExists(atPath: first.path) else { return first }
        let stem = (name as NSString).deletingPathExtension
        let fileExtension = (name as NSString).pathExtension
        var number = 2
        while true {
            let candidate = fileExtension.isEmpty ? "\(stem) \(number)" : "\(stem) \(number).\(fileExtension)"
            let url = directory.appendingPathComponent(candidate)
            if !FileManager.default.fileExists(atPath: url.path) { return url }
            number += 1
        }
    }
}
