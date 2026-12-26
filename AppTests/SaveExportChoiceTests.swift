import EmulatorApplication
import EmulatorDomain
import Foundation
import Importing
import XCTest
@testable import PressAny

@MainActor
final class SaveExportChoiceTests: XCTestCase {
    func testASaveThatCanShrinkAsksForASizeBeforeAnythingIsWritten() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let container = try AppContainer(rootURL: root)
        let build = try importROM(into: container, root: root, ramSizeCode: 0x04)
        var save = Data(repeating: 0xFF, count: 128 * 1024)
        save[0] = 0x42
        let profile = try savedProfile(in: container, root: root, build: build, save: save)
        let model = detailModel(container, gameID: build.gameID)
        model.reload()

        model.exportSave(of: profile)

        XCTAssertEqual(
            model.saveExportChoice?.entries.map(\.title),
            ["8 KB (minimum)", "32 KB", "64 KB", "128 KB (original)"]
        )
        XCTAssertNil(model.sharedExport, "nothing is shared until a size is chosen")

        model.exportSave(of: profile, size: .minimized)

        let file = try XCTUnwrap(model.sharedExport).file.url
        XCTAssertTrue(file.lastPathComponent.hasSuffix(" (8 KB).sav"), file.lastPathComponent)
        XCTAssertEqual(try Data(contentsOf: file), save.prefix(8 * 1024))
    }

    func testAnInBetweenSizeExportsAtThatSize() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let container = try AppContainer(rootURL: root)
        let build = try importROM(into: container, root: root, ramSizeCode: 0x04)
        var save = Data(repeating: 0xFF, count: 128 * 1024)
        save[0] = 0x42
        let profile = try savedProfile(in: container, root: root, build: build, save: save)
        let model = detailModel(container, gameID: build.gameID)
        model.reload()
        model.exportSave(of: profile)
        let choice = try XCTUnwrap(model.saveExportChoice)
        let entry = try XCTUnwrap(choice.entries.first { $0.title == "32 KB" })

        model.exportSave(of: choice.profile, size: entry.size)

        let file = try XCTUnwrap(model.sharedExport).file.url
        XCTAssertTrue(file.lastPathComponent.hasSuffix(" (32 KB).sav"), file.lastPathComponent)
        XCTAssertEqual(try Data(contentsOf: file), save.prefix(32 * 1024))
    }

    func testTheOriginalSizeKeepsThePlainName() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let container = try AppContainer(rootURL: root)
        let build = try importROM(into: container, root: root, ramSizeCode: 0x04)
        var save = Data(repeating: 0xFF, count: 128 * 1024)
        save[0] = 0x42
        let profile = try savedProfile(in: container, root: root, build: build, save: save)
        let model = detailModel(container, gameID: build.gameID)
        model.reload()
        model.exportSave(of: profile)
        let choice = try XCTUnwrap(model.saveExportChoice)
        let entry = try XCTUnwrap(choice.entries.first { $0.title == "128 KB (original)" })

        model.exportSave(of: choice.profile, size: entry.size)

        let file = try XCTUnwrap(model.sharedExport).file.url
        XCTAssertTrue(file.lastPathComponent.hasSuffix(" - Main.sav"), file.lastPathComponent)
        XCTAssertEqual(try Data(contentsOf: file), save)
    }

    func testAMinimumOf32KBListsEverySizeFromThere() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let container = try AppContainer(rootURL: root)
        let build = try importROM(into: container, root: root, ramSizeCode: 0x04)
        var save = Data(repeating: 0xFF, count: 128 * 1024)
        save[0x2000] = 0x42
        let profile = try savedProfile(in: container, root: root, build: build, save: save)
        let model = detailModel(container, gameID: build.gameID)
        model.reload()

        model.exportSave(of: profile)

        XCTAssertEqual(
            model.saveExportChoice?.entries.map(\.title),
            ["32 KB (minimum)", "64 KB", "128 KB (original)"]
        )
    }

    func testAnMBC5SaveOf32KBListsTheSmallerAndTheLargerSizes() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let container = try AppContainer(rootURL: root)
        let build = try importROM(into: container, root: root, ramSizeCode: 0x03)
        var save = Data(repeating: 0xFF, count: 32 * 1024)
        save[0] = 0x42
        let profile = try savedProfile(in: container, root: root, build: build, save: save)
        let model = detailModel(container, gameID: build.gameID)
        model.reload()

        model.exportSave(of: profile)

        XCTAssertEqual(
            model.saveExportChoice?.entries.map(\.title),
            ["8 KB (minimum)", "32 KB (original)", "64 KB", "128 KB"]
        )
    }

    func testAnMBC1SaveOf8KBOffersOnlyTheNextSizeUp() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let container = try AppContainer(rootURL: root)
        let build = try importROM(into: container, root: root, ramSizeCode: 0x02, cartridgeType: 0x03)
        var save = Data(repeating: 0xFF, count: 8 * 1024)
        save[0] = 0x42
        let profile = try savedProfile(in: container, root: root, build: build, save: save)
        let model = detailModel(container, gameID: build.gameID)
        model.reload()

        model.exportSave(of: profile)

        let choice = try XCTUnwrap(model.saveExportChoice, "an 8 KB save is asked about when it can grow")
        XCTAssertEqual(choice.entries.map(\.title), ["8 KB (original)", "32 KB"])
        XCTAssertNil(model.sharedExport, "nothing is shared until a size is chosen")

        model.exportSave(of: choice.profile, size: try XCTUnwrap(choice.entries.last).size)

        let file = try XCTUnwrap(model.sharedExport).file.url
        XCTAssertTrue(file.lastPathComponent.hasSuffix(" (32 KB).sav"), file.lastPathComponent)
        let written = try Data(contentsOf: file)
        XCTAssertEqual(written, save + Data(repeating: 0xFF, count: 24 * 1024))
    }

    func testASaveOfAMapperWithNoKnownLimitOf8KBExportsStraightAway() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let container = try AppContainer(rootURL: root)
        // A Pocket Camera cartridge, whose RAM isn't one of the mappers with a known limit.
        let build = try importROM(into: container, root: root, ramSizeCode: 0x02, cartridgeType: 0xFC)
        let profile = try savedProfile(
            in: container, root: root, build: build, save: Data(repeating: 0xFF, count: 8 * 1024)
        )
        let model = detailModel(container, gameID: build.gameID)
        model.reload()

        model.exportSave(of: profile)

        XCTAssertNil(model.saveExportChoice)
        XCTAssertNotNil(model.sharedExport)
    }

    func testASaveThatCannotShrinkExportsStraightAway() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let container = try AppContainer(rootURL: root)
        let build = try importROM(into: container, root: root, ramSizeCode: 0x04)
        // Not the 128 KB the header declares, so it is exported as it is.
        let profile = try savedProfile(in: container, root: root, build: build, save: Data([1, 2, 3]))
        let model = detailModel(container, gameID: build.gameID)
        model.reload()

        model.exportSave(of: profile)

        XCTAssertNil(model.saveExportChoice)
        let file = try XCTUnwrap(model.sharedExport).file.url
        XCTAssertTrue(file.lastPathComponent.hasSuffix(" - Main.sav"), "the original size keeps the plain name: \(file.lastPathComponent)")
        XCTAssertEqual(try Data(contentsOf: file), Data([1, 2, 3]))
    }

    func testABuildWithNothingToBundleSharesItsROMStraightAway() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let container = try AppContainer(rootURL: root)
        let build = try importROM(into: container, root: root, ramSizeCode: 0x04)
        _ = try container.createBlankSaveProfile.execute(gameID: build.gameID, name: "Main")
        let model = detailModel(container, gameID: build.gameID)
        model.reload()

        model.exportROM(of: build)

        XCTAssertNil(model.romExport, "a blank save is nothing to bundle")
        let file = try XCTUnwrap(model.sharedExport).file.url
        XCTAssertEqual(file.pathExtension, "gb")
        XCTAssertEqual(try Data(contentsOf: file).count, 0x8000)
    }

    func testExportROMSharesTheROMAloneUntilASaveIsIncluded() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let container = try AppContainer(rootURL: root)
        let build = try importROM(into: container, root: root, ramSizeCode: 0x04)
        var save = Data(repeating: 0xFF, count: 128 * 1024)
        save[0] = 0x42
        let profile = try savedProfile(in: container, root: root, build: build, save: save)
        let model = detailModel(container, gameID: build.gameID)
        model.reload()

        model.exportROM(of: build)

        XCTAssertNil(model.sharedExport)
        let export = try XCTUnwrap(model.romExport)
        XCTAssertEqual(export.profileID, profile.id)
        XCTAssertFalse(export.hasVariableMap)
        XCTAssertEqual(export.sizeTitle, "128 KB (original)")
        export.share()
        XCTAssertEqual(try XCTUnwrap(export.shared).file.url.pathExtension, "gb")

        export.includesSave = true
        export.sizeTitle = "8 KB (minimum)"
        export.share()

        let package = try XCTUnwrap(export.shared).file.url
        XCTAssertEqual(package.pathExtension, "zip")
        let entries = try ZipArchiveReader.backupEntries(in: Data(contentsOf: package))
        XCTAssertEqual(entries.map { ($0.relativePath as NSString).pathExtension }, ["gb", "sav"])
        XCTAssertEqual(entries.last?.data, save.prefix(8 * 1024))
    }

    func testExportROMOffersTheBuildsPreferredSaveFirstAndItsGlobalsFile() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let container = try AppContainer(rootURL: root)
        var build = try importROM(into: container, root: root, ramSizeCode: 0x04)
        _ = try savedProfile(in: container, root: root, build: build, save: Data([1]))
        let second = try savedProfile(in: container, root: root, build: build, save: Data([2]))
        build.preferredSaveProfileID = second.id
        let globals = root.appendingPathComponent("globals.i")
        try Data("VAR_COINS = 4\n".utf8).write(to: globals)
        _ = try container.attachVariableMap.execute(buildID: build.id, sourceURL: globals)
        let model = detailModel(container, gameID: build.gameID)
        model.reload()

        model.exportROM(of: build)

        let export = try XCTUnwrap(model.romExport)
        XCTAssertEqual(export.saves.count, 2)
        XCTAssertEqual(export.profileID, second.id)
        XCTAssertTrue(export.hasVariableMap)
        XCTAssertTrue(export.sizes.isEmpty, "a save that can't change size has no size to pick")
        export.includesVariableMap = true
        export.share()
        let package = try XCTUnwrap(export.shared).file.url
        let entries = try ZipArchiveReader.backupEntries(in: Data(contentsOf: package))
        XCTAssertEqual(entries.last?.relativePath, "globals.i")
        XCTAssertEqual(entries.count, 2)
    }

    /// A profile that holds `save`, last written by `build` as a played profile is.
    private func savedProfile(in container: AppContainer, root: URL, build: Build, save: Data) throws -> SaveProfile {
        let source = root.appendingPathComponent("\(UUID()).sav")
        try save.write(to: source)
        var profile = try container.importBatterySave.execute(gameID: build.gameID, sourceURL: source, name: "Main")
        profile.saveWrittenByBuildID = build.id
        try container.repositories.saveProfiles.updateSaveProfile(profile)
        return profile
    }

    /// A 32 KB image whose header declares `cartridgeType` (MBC5 with RAM and a battery unless
    /// given) and `ramSizeCode` of RAM.
    private func importROM(
        into container: AppContainer, root: URL, ramSizeCode: UInt8, cartridgeType: UInt8 = 0x1B
    ) throws -> Build {
        let file = root.appendingPathComponent("Example.gb")
        var data = Data(repeating: 0, count: 0x8000)
        data[0x147] = cartridgeType
        data[0x149] = ramSizeCode
        try data.write(to: file)
        let coordinator = ImportCoordinator(analyzer: container.importAnalyzer, committer: container.importCommitter, assetStore: container.fileStore)
        let review = ImportReviewViewModel(analysis: try coordinator.analyzeROM(at: file), games: [], coordinator: coordinator)
        return try review.commit().build
    }

    private func detailModel(_ container: AppContainer, gameID: UUID) -> GameDetailViewModel {
        GameDetailViewModel(
            gameID: gameID, games: container.repositories.games, builds: container.repositories.builds,
            profiles: container.repositories.saveProfiles, buildOperations: container.buildOperations,
            createBlank: container.createBlankSaveProfile, duplicateProfile: container.duplicateSaveProfile,
            badges: container.setSaveProfileBadge, renames: container.renameSaveProfile,
            deletion: container.libraryDeletion,
            importSave: container.importBatterySave, patchCreator: container.patchCreator,
            evictImage: container.evictGeneratedImage, artwork: container.gameArtwork,
            variableMaps: container.attachVariableMap, replaceSave: container.replaceBatterySave, putBack: container.putBackSafetyCopy,
            exporter: container.exportFiles,
            collections: container.collections,
            tags: container.tags
        )
    }
}
