import AssetStorage
import EmulatorApplication
import EmulatorDomain
import EmulatorKitTestSupport
import Foundation
import GameIdentity
@testable import Importing
import XCTest

final class ExportLibraryFilesTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_700_000_000)

    func testAROMExportsUnderItsCanonicalNameWithTheResolvedBytes() throws {
        let fixture = try Fixture(title: "Pokemon Crystal", region: "USA", revision: "1")
        let exported = try fixture.exporter.exportROM(buildID: fixture.build.id, to: fixture.exports)

        XCTAssertEqual(exported.lastPathComponent, "Pokemon Crystal (USA) (Rev 1).gbc")
        XCTAssertEqual(try Data(contentsOf: exported), fixture.romBytes)
        XCTAssertEqual(fixture.resolver.resolvedBuildIDs, [fixture.build.id], "a patched Build is rebuilt through the resolver")
    }

    func testLayeredCreditsSurviveTheDefaultROMExportAndAnExplicitVersionEdit() throws {
        let name = "Picross 2 (Japan) (SGB Enhanced) [T-En by Zed v1.0] [English text fixes by thisJUSTin816 v1.2].gb"
        let fixture = try Fixture(title: "Picross 2")
        let parsed = FilenameMetadataParser.parse(filename: name)
        XCTAssertNil(parsed.buildMetadata.versionString)
        XCTAssertEqual(parsed.suggestedBuildName, "En Translation")
        let original = try fixture.layeredBuild(originalFilename: name, metadata: parsed.buildMetadata)
        let exporter = fixture.exporter(builds: [original], knownDumps: nil)

        let exported = try exporter.exportROM(buildID: original.id, to: fixture.exports)
        XCTAssertEqual(exported.lastPathComponent, name)
        XCTAssertEqual(try Data(contentsOf: exported), fixture.romBytes)

        var edited = original
        edited.versionString = "1.2"
        let corrected = try fixture.exporter(builds: [edited], knownDumps: nil)
            .exportROM(buildID: edited.id, to: fixture.exports)
        XCTAssertEqual(corrected.lastPathComponent,
                       "Picross 2 (Japan) (v1.2) [T-En by Zed v1.0] [English text fixes by thisJUSTin816 v1.2].gb")
    }

    func testCatalogExportKeepsItsNameWhenTheOriginalHasLayeredCredits() throws {
        let fixture = try Fixture(title: "Orbit")
        let filename = "Orbit [Hack by Jane v1.2] [Colors by Jean v2.0].gb"
        let sha1 = String(repeating: "1", count: 40)
        let known = try fixture.layeredBuild(originalFilename: filename,
                                             metadata: BuildImportMetadata(versionString: "9.0"), sha1: sha1)
        let dump = KnownDump(name: "Orbit (World) (v9.0)", system: .gameBoy, title: "Orbit", region: "World",
                             version: "v9.0", files: [KnownDumpFile(sha1: sha1, size: 4)])
        let index = try KnownDumpIndex(catalog: KnownDumpCatalog(source: "test", generated: "", systems: [], games: [dump]))
        let file = try fixture.exporter(builds: [known], knownDumps: index).exportROM(buildID: known.id, to: fixture.exports)
        XCTAssertEqual(file.lastPathComponent, "Orbit (World) (v9.0) [!].gb")
    }

    func testASecondExportGetsANumberAndLeavesTheFirstAlone() throws {
        let fixture = try Fixture(title: "Pokemon Crystal", region: "USA")
        let first = try fixture.exporter.exportROM(buildID: fixture.build.id, to: fixture.exports)
        try Data([0xFF]).write(to: first)

        let second = try fixture.exporter.exportROM(buildID: fixture.build.id, to: fixture.exports)

        XCTAssertEqual(second.lastPathComponent, "Pokemon Crystal (USA) 2.gbc")
        XCTAssertEqual(try Data(contentsOf: first), Data([0xFF]))
        XCTAssertEqual(try Data(contentsOf: second), fixture.romBytes)
    }

    func testASaveExportsNamedForTheGameAndProfile() throws {
        let fixture = try Fixture(title: "Pokemon Crystal")
        let profile = try fixture.createProfile(name: "Main", battery: Data([1, 2, 3]))

        let exported = try fixture.exporter.exportSave(profileID: profile.id, to: fixture.exports)

        XCTAssertEqual(exported.lastPathComponent, "Pokemon Crystal - Main.sav")
        XCTAssertEqual(try Data(contentsOf: exported), Data([1, 2, 3]))
    }

    func testABlankProfileHasNoSaveToExport() throws {
        let fixture = try Fixture(title: "Pokemon Crystal")
        let blank = SaveProfile(id: UUID(), gameID: fixture.game.id, displayName: "New", createdAt: now, modifiedAt: now)
        try fixture.profiles.insertSaveProfile(blank)

        XCTAssertThrowsError(try fixture.exporter.exportSave(profileID: blank.id, to: fixture.exports)) {
            XCTAssertEqual($0 as? ExportLibraryFilesError, .noSave(blank.id))
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: fixture.exports.path), "nothing is written")
    }

    func testAKnownDumpExportsUnderNoIntrosNameAndAHackOfItAddsTheHack() throws {
        let fixture = try Fixture(title: "Moon Garden", region: "USA")
        let dump = KnownDump(
            name: "Moon Garden (USA) (Rev 1)", system: .gameBoyColor, title: "Moon Garden",
            files: [KnownDumpFile(sha1: String(repeating: "1", count: 40), size: 4)]
        )
        let badDump = KnownDump(
            name: "Moon Garden (Europe)", system: .gameBoyColor, title: "Moon Garden",
            files: [KnownDumpFile(sha1: String(repeating: "2", count: 40), size: 4, bad: true)]
        )
        let index = try KnownDumpIndex(catalog: KnownDumpCatalog(source: "test", generated: "", systems: [], games: [dump, badDump]))
        let base = fixture.build(sha1: String(repeating: "1", count: 40), kind: .importedImage)
        let bad = fixture.build(sha1: String(repeating: "2", count: 40), kind: .importedImage)
        let hack = fixture.build(
            kind: .patchRecipe, parent: base.id,
            baseTitle: "Moon Garden", hackTitle: "Night patch", author: "Jane", version: "0.3"
        )
        let bare = fixture.build(kind: .patchRecipe, parent: base.id)
        // Import Review titles a hack left blank with its Game's title, and records no base.
        let untitled = fixture.build(kind: .patchRecipe, parent: base.id, hackTitle: "Moon Garden", author: "Jane")
        // A hack moved to a Game of its own, titled as the hack.
        let ownGame = Game(id: UUID(), primaryTitle: "Moon Garden Night", systemFamily: "gameboy",
                           createdAt: fixture.now, modifiedAt: fixture.now)
        try fixture.games.insertGame(ownGame)
        var separate = fixture.build(kind: .patchRecipe, parent: base.id, baseTitle: "Moon Garden",
                                     hackTitle: "Moon Garden Night", author: "Jane", version: "2.7.8")
        separate.gameID = ownGame.id
        let exporter = fixture.exporter(builds: [base, bad, hack, bare, untitled, separate], knownDumps: index)
        let name = { (build: Build) in try exporter.exportROM(buildID: build.id, to: fixture.exports).lastPathComponent }

        XCTAssertEqual(try name(base), "Moon Garden (USA) (Rev 1) [!].gbc")
        XCTAssertEqual(try name(bad), "Moon Garden (Europe) [b].gbc")
        XCTAssertEqual(try name(hack), "Moon Garden (USA) (Rev 1) [Night patch by Jane v0.3].gbc")
        XCTAssertEqual(try name(bare), "Moon Garden (USA) (Rev 1) [Hack].gbc", "a patched copy never passes for the dump")
        XCTAssertEqual(try name(untitled), "Moon Garden (USA) (Rev 1) [Hack by Jane].gbc")
        XCTAssertEqual(try name(separate), "Moon Garden Night (v2.7.8) [by Jane].gbc", "named for the Game it was moved to")
    }

    func testAPackageHoldsTheROMTheSaveAndTheGlobalsUnderTheROMsName() throws {
        let fixture = try Fixture(title: "Moon Garden", region: "USA", revision: "1")
        let profile = try fixture.createProfile(name: "Main", battery: Data([1, 2, 3]))
        try fixture.attachMap("VAR_COINS = 4\nVAR_LIVES = 5\n", named: "game_globals.i")

        let package = try fixture.exporter.exportPackage(
            buildID: fixture.build.id, save: .init(profileID: profile.id), includesVariableMap: true, to: fixture.exports
        )

        XCTAssertEqual(package.lastPathComponent, "Moon Garden (USA) (Rev 1).zip")
        XCTAssertEqual(try ZipArchiveReader.backupEntries(in: Data(contentsOf: package)), [
            ZipArchiveEntry(relativePath: "Moon Garden (USA) (Rev 1).gbc", data: fixture.romBytes),
            ZipArchiveEntry(relativePath: "Moon Garden (USA) (Rev 1).sav", data: Data([1, 2, 3])),
            ZipArchiveEntry(relativePath: "globals.i", data: Data("VAR_COINS = 4\nVAR_LIVES = 5\n".utf8)),
        ])
    }

    func testAPackageHoldsOnlyWhatWasAskedForAndTheSaveAtTheChosenSize() throws {
        let fixture = try Fixture(title: "Moon Garden", rom: Self.rom(ram: 0x04))
        let battery = Self.battery(128 * 1024, writing: [0: 0x42])
        let profile = try fixture.createProfile(name: "Main", battery: battery, writtenBy: fixture.build.id)
        try fixture.attachMap("VAR_COINS = 4\n", named: "globals.i")

        let withSave = try fixture.exporter.exportPackage(
            buildID: fixture.build.id, save: .init(profileID: profile.id, size: .minimized),
            includesVariableMap: false, to: fixture.exports
        )
        let withMap = try fixture.exporter.exportPackage(
            buildID: fixture.build.id, save: nil, includesVariableMap: true, to: fixture.exports
        )

        let entries = try ZipArchiveReader.backupEntries(in: Data(contentsOf: withSave))
        XCTAssertEqual(entries.map(\.relativePath), ["Moon Garden.gbc", "Moon Garden.sav"])
        XCTAssertEqual(entries.last?.data, battery.prefix(8 * 1024))
        XCTAssertEqual(
            try ZipArchiveReader.backupEntries(in: Data(contentsOf: withMap)).map(\.relativePath),
            ["Moon Garden.gbc", "globals.i"]
        )
    }

    func testAPackageMissingWhatWasAskedForWritesNothing() throws {
        let fixture = try Fixture(title: "Moon Garden")
        let blank = SaveProfile(id: UUID(), gameID: fixture.game.id, displayName: "New", createdAt: now, modifiedAt: now)
        try fixture.profiles.insertSaveProfile(blank)
        // A symbol file is a variable map, but not one a GB Studio migration can use.
        try fixture.attachMap("00:C0A0 _coins\n", named: "game.sym")

        XCTAssertFalse(try fixture.exporter.hasVariableMap(buildID: fixture.build.id))
        XCTAssertThrowsError(try fixture.exporter.exportPackage(
            buildID: fixture.build.id, save: nil, includesVariableMap: true, to: fixture.exports
        )) { XCTAssertEqual($0 as? ExportLibraryFilesError, .noVariableMap(fixture.build.id)) }
        XCTAssertThrowsError(try fixture.exporter.exportPackage(
            buildID: fixture.build.id, save: .init(profileID: blank.id), includesVariableMap: false, to: fixture.exports
        )) { XCTAssertEqual($0 as? ExportLibraryFilesError, .noSave(blank.id)) }
        XCTAssertFalse(FileManager.default.fileExists(atPath: fixture.exports.path), "nothing is written")
    }

    func testANameCannotEscapeTheFolderOrHideTheFile() {
        XCTAssertEqual(ExportLibraryFiles.safeFilename("AC/DC: Live.gb"), "AC-DC- Live.gb")
        XCTAssertEqual(ExportLibraryFiles.safeFilename("..hidden.sav"), "hidden.sav")
        XCTAssertEqual(ExportLibraryFiles.safeFilename("..."), "Export")
    }

    func testASaveExportsAtAShrunkSizeUnderANameThatSaysSo() throws {
        let fixture = try Fixture(title: "Pokemon Crystal", rom: Self.rom(ram: 0x04))
        let battery = Self.battery(128 * 1024, writing: [0: 0x42, 1557: 0x01])
        let profile = try fixture.createProfile(name: "Main", battery: battery, writtenBy: fixture.build.id)
        let profileBefore = try fixture.profiles.fetchSaveProfile(id: profile.id)
        let assetBefore = try fixture.assets.fetchAsset(id: XCTUnwrap(profile.persistentSaveAssetID))

        let options = try fixture.exporter.saveExportOptions(profileID: profile.id)
        let smallest = try fixture.exporter.exportSave(profileID: profile.id, to: fixture.exports, size: .minimized)
        let middle = try fixture.exporter.exportSave(
            profileID: profile.id, to: fixture.exports, size: .custom(bytes: 32 * 1024)
        )
        let original = try fixture.exporter.exportSave(profileID: profile.id, to: fixture.exports, size: .original)

        XCTAssertEqual(options.minimizedBytes, 8 * 1024)
        XCTAssertEqual(options.customSizes, [32 * 1024, 64 * 1024])
        XCTAssertEqual(smallest.lastPathComponent, "Pokemon Crystal - Main (8 KB).sav")
        XCTAssertEqual(try Data(contentsOf: smallest), battery.prefix(8 * 1024))
        XCTAssertEqual(middle.lastPathComponent, "Pokemon Crystal - Main (32 KB).sav")
        XCTAssertEqual(try Data(contentsOf: middle), battery.prefix(32 * 1024))
        XCTAssertEqual(original.lastPathComponent, "Pokemon Crystal - Main.sav", "the original size keeps the plain name")
        XCTAssertEqual(try Data(contentsOf: original), battery)
        XCTAssertEqual(try fixture.profiles.fetchSaveProfile(id: profile.id), profileBefore, "an export leaves the profile alone")
        XCTAssertEqual(try fixture.assets.fetchAsset(id: XCTUnwrap(profile.persistentSaveAssetID)), assetBefore)
    }

    func testASaveExportsAtALargerSizePaddedWithErasedBytes() throws {
        let fixture = try Fixture(title: "Pokemon Crystal", rom: Self.rom(ram: 0x02))
        let battery = Self.battery(8 * 1024, writing: [0: 0x42, 0x1FFF: 0x01])
        let profile = try fixture.createProfile(name: "Main", battery: battery, writtenBy: fixture.build.id)
        let profileBefore = try fixture.profiles.fetchSaveProfile(id: profile.id)

        let options = try fixture.exporter.saveExportOptions(profileID: profile.id)
        let larger = try fixture.exporter.exportSave(
            profileID: profile.id, to: fixture.exports, size: .custom(bytes: 32 * 1024)
        )

        XCTAssertNil(options.minimizedBytes)
        XCTAssertEqual(options.largerSizes, [32 * 1024, 64 * 1024, 128 * 1024])
        XCTAssertEqual(larger.lastPathComponent, "Pokemon Crystal - Main (32 KB).sav")
        let written = try Data(contentsOf: larger)
        XCTAssertEqual(written.prefix(8 * 1024), battery)
        XCTAssertEqual(Set(written.dropFirst(8 * 1024)), [0xFF])
        XCTAssertEqual(written.count, 32 * 1024)
        XCTAssertEqual(try fixture.profiles.fetchSaveProfile(id: profile.id), profileBefore, "an export leaves the profile alone")
    }

    func testASizeThatIsNotOfferedWritesNothing() throws {
        let fixture = try Fixture(title: "Pokemon Crystal", rom: Self.rom(ram: 0x04))
        let profile = try fixture.createProfile(
            name: "Main", battery: Self.battery(128 * 1024, writing: [0x2000: 0x01]), writtenBy: fixture.build.id
        )

        for size: SaveExportSize in [.custom(bytes: 8 * 1024), .custom(bytes: 100)] {
            XCTAssertThrowsError(try fixture.exporter.exportSave(profileID: profile.id, to: fixture.exports, size: size)) {
                XCTAssertEqual($0 as? ExportLibraryFilesError, .sizeNotOffered)
            }
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: fixture.exports.path), "nothing is written")
    }

    func testASaveWithNoKnownHeaderOnlyExportsAtItsOriginalSize() throws {
        let fixture = try Fixture(title: "Pokemon Crystal")
        let profile = try fixture.createProfile(name: "Main", battery: Data([1, 2, 3]))

        XCTAssertEqual(try fixture.exporter.saveExportOptions(profileID: profile.id).minimizedBytes, nil)
        XCTAssertThrowsError(try fixture.exporter.exportSave(profileID: profile.id, to: fixture.exports, size: .minimized)) {
            XCTAssertEqual($0 as? ExportLibraryFilesError, .sizeNotOffered)
        }
    }

    func testTheHeaderComesFromTheBuildThatWroteTheSaveBeforeThePreferredBuild() {
        let writer = UUID(), preferred = UUID()
        let game = Game(
            id: UUID(), primaryTitle: "Pokemon Crystal", systemFamily: "gameboy", preferredBuildID: preferred,
            createdAt: now, modifiedAt: now
        )
        var profile = SaveProfile(id: UUID(), gameID: game.id, displayName: "Main", createdAt: now, modifiedAt: now)

        XCTAssertEqual(ExportLibraryFiles.headerBuildID(for: profile, in: game), preferred)
        profile.saveWrittenByBuildID = writer
        XCTAssertEqual(ExportLibraryFiles.headerBuildID(for: profile, in: game), writer)
    }

    private static func rom(ram: UInt8, type: UInt8 = 0x1B) -> Data {
        var rom = Data(count: 0x150)
        rom[0x147] = type
        rom[0x148] = 0x06
        rom[0x149] = ram
        return rom
    }

    private static func battery(_ size: Int, writing bytes: [Int: UInt8]) -> Data {
        var data = Data(repeating: 0xFF, count: size)
        for (offset, byte) in bytes { data[offset] = byte }
        return data
    }

    private final class RecordingResolver: BuildImageResolving, @unchecked Sendable {
        let url: URL
        private(set) var resolvedBuildIDs: [UUID] = []

        init(url: URL) { self.url = url }

        func resolveImageURL(buildID: UUID) throws -> URL {
            resolvedBuildIDs.append(buildID)
            return url
        }
    }

    private struct Fixture {
        let game: Game
        let build: Build
        let games: InMemoryGameRepository
        let profiles = InMemorySaveProfileRepository()
        let maps = InMemoryBuildVariableMapRepository()
        let assets = InMemoryAssetRepository()
        let store: ManagedFileStore
        let resolver: RecordingResolver
        let exports: URL
        let romBytes: Data
        let now = Date(timeIntervalSince1970: 1_700_000_000)

        init(
            title: String, region: String? = nil, revision: String? = nil,
            rom: Data = Data([0x00, 0xC3, 0x50, 0x01])
        ) throws {
            romBytes = rom
            let root = FileManager.default.temporaryDirectory.appendingPathComponent("export-tests-\(UUID())", isDirectory: true)
            store = try ManagedFileStore(rootURL: root.appendingPathComponent("Library", isDirectory: true))
            exports = root.appendingPathComponent("Exports", isDirectory: true)
            game = Game(id: UUID(), primaryTitle: title, systemFamily: "gameboy", createdAt: now, modifiedAt: now)
            games = InMemoryGameRepository([game])
            build = Build(
                id: UUID(),
                gameID: game.id,
                system: .gameBoyColor,
                displayName: "Original",
                imageAssetID: UUID(),
                imageSHA256: String(repeating: "a", count: 64),
                sourceKind: .patchRecipe,
                region: region,
                revision: revision,
                createdAt: now,
                modifiedAt: now
            )
            let image = root.appendingPathComponent("resolved.gbc")
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            try romBytes.write(to: image)
            resolver = RecordingResolver(url: image)
        }

        var exporter: ExportLibraryFiles { exporter(builds: [build], knownDumps: nil) }

        func exporter(builds: [Build], knownDumps: KnownDumpIndex?) -> ExportLibraryFiles {
            ExportLibraryFiles(
                games: games,
                builds: InMemoryBuildRepository(builds),
                profiles: profiles,
                maps: maps,
                assets: assets,
                assetStore: store,
                images: resolver,
                knownDumps: knownDumps
            )
        }

        func build(
            sha1: String? = nil, kind: BuildSourceKind, parent: UUID? = nil,
            baseTitle: String? = nil, hackTitle: String? = nil, author: String? = nil, version: String? = nil
        ) -> Build {
            Build(
                id: UUID(), gameID: game.id, system: .gameBoyColor, displayName: "Build", imageAssetID: UUID(),
                imageSHA256: String(repeating: "a", count: 64), imageSHA1: sha1, sourceKind: kind,
                parentBuildID: parent, versionString: version, baseTitle: baseTitle, hackTitle: hackTitle,
                author: author, createdAt: now, modifiedAt: now
            )
        }

        func layeredBuild(originalFilename: String, metadata: BuildImportMetadata, sha1: String? = nil) throws -> Build {
            let asset = ManagedAsset(id: UUID(), kind: .sourceImage, storageClass: .source,
                                     contentSHA256: String(repeating: "a", count: 64), byteLength: Int64(romBytes.count),
                                     relativePath: "Source/fixture.gb", originalFilename: originalFilename, createdAt: now)
            try assets.insertAsset(asset)
            return Build(id: UUID(), gameID: game.id, system: .gameBoy, displayName: "Layered",
                         imageAssetID: asset.id, imageSHA256: asset.contentSHA256, imageSHA1: sha1, sourceKind: .importedImage,
                         region: metadata.region, language: metadata.language, revision: metadata.revision,
                         versionString: metadata.versionString, baseTitle: metadata.baseTitle, hackTitle: metadata.hackTitle,
                         author: metadata.author, translation: metadata.translation, status: metadata.status,
                         createdAt: now, modifiedAt: now)
        }

        func attachMap(_ text: String, named filename: String) throws {
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let source = folder.appendingPathComponent(filename)
            try Data(text.utf8).write(to: source)
            _ = try AttachVariableMap(
                builds: InMemoryBuildRepository([build]), maps: maps, assets: assets, assetStore: store,
                transactions: PassthroughTransactionRunner()
            ).execute(buildID: build.id, sourceURL: source)
        }

        /// `writtenBy` records the Build that last wrote the save, as a played profile has.
        func createProfile(name: String, battery: Data, writtenBy buildID: UUID? = nil) throws -> SaveProfile {
            let source = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).sav")
            try battery.write(to: source)
            var profile = try ImportBatterySave(
                games: games, profiles: profiles, assets: assets, assetStore: store, now: { now }
            ).execute(gameID: game.id, sourceURL: source, name: name)
            if let buildID {
                profile.saveWrittenByBuildID = buildID
                try profiles.updateSaveProfile(profile)
            }
            return profile
        }
    }
}
