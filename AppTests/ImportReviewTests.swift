import EmulatorApplication
import EmulatorDomain
import Foundation
import GameIdentity
import Importing
import XCTest
@testable import PressAny

@MainActor
final class ImportReviewTests: XCTestCase {
    func testReviewEditsSurviveReopeningTheLibrary() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let container = try AppContainer(rootURL: root)
        let file = root.appendingPathComponent("Example (Europe) (En,Fr) (Rev A) [v1.10].gb")
        // A generated header is enough for import; no core execution is needed.
        try Data(repeating: 0, count: 0x8000).write(to: file)
        let coordinator = ImportCoordinator(analyzer: container.importAnalyzer, committer: container.importCommitter, assetStore: container.fileStore)
        let review = ImportReviewViewModel(analysis: try coordinator.analyzeROM(at: file), games: [], coordinator: coordinator)
        XCTAssertEqual(review.gameTitle, "Example")
        XCTAssertEqual(review.region, "Europe")
        XCTAssertEqual(review.language, "En, Fr")
        XCTAssertEqual(review.revision, "A")
        XCTAssertEqual(review.version, "1.10")
        XCTAssertEqual(review.normalizedFilename, "Example (Europe) (En,Fr) (Rev A) (v1.10).gb")
        review.region = " Japan "
        review.language = " "
        review.revision = ""
        review.version = "2.0"
        XCTAssertEqual(review.normalizedFilename, "Example (Japan) (v2.0).gb")
        let result = try review.commit()
        let reopened = try AppContainer(rootURL: root)
        let build = try XCTUnwrap(reopened.repositories.builds.fetchBuild(id: result.build.id))
        XCTAssertEqual(build.region, "Japan")
        XCTAssertNil(build.language)
        XCTAssertNil(build.revision)
        XCTAssertEqual(build.versionString, "2.0")
        XCTAssertEqual(build.versionSortKey, BuildImportMetadata(versionString: "2.0").versionSortKey)
    }

    func testMalformedFilenameIsShownOnce() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let container = try AppContainer(rootURL: root)
        let name = "Orbit [Broken.gb"
        let file = root.appendingPathComponent(name)
        try Data(repeating: 0, count: 0x8000).write(to: file)
        let coordinator = ImportCoordinator(analyzer: container.importAnalyzer, committer: container.importCommitter, assetStore: container.fileStore)
        let review = ImportReviewViewModel(analysis: try coordinator.analyzeROM(at: file), games: [], coordinator: coordinator)

        XCTAssertEqual(review.normalizedFilename, name)
        review.version = "2"
        XCTAssertEqual(review.normalizedFilename, "Orbit [Broken (v2).gb")
    }

    func testLayeredFilenameLeavesVersionEmptyUntilThePlayerSuppliesIt() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let container = try AppContainer(rootURL: root)
        let name = "Orbit (Japan) [T-En by Jane v1.0] [Text fixes by Jean v1.2].gb"
        let file = root.appendingPathComponent(name)
        try Data(repeating: 0, count: 0x8000).write(to: file)
        let coordinator = ImportCoordinator(analyzer: container.importAnalyzer, committer: container.importCommitter, assetStore: container.fileStore)
        let review = ImportReviewViewModel(analysis: try coordinator.analyzeROM(at: file), games: [], coordinator: coordinator)

        XCTAssertEqual(review.version, "")
        XCTAssertEqual(review.buildDisplayName, "En Translation")
        XCTAssertEqual(review.normalizedFilename, name)
        review.version = "1.2"
        XCTAssertEqual(review.normalizedFilename, "Orbit (Japan) (v1.2) [T-En by Jane v1.0] [Text fixes by Jean v1.2].gb")
        let result = try review.commit()
        XCTAssertEqual(result.build.versionString, "1.2")
        XCTAssertEqual(result.sourceAsset.originalFilename, name)
        let provenance = try container.repositories.builds.fetchMetadataProvenance(ownerID: result.build.id)
        XCTAssertEqual(provenance.first { $0.field == .versionString }?.source, .player)
    }

    func testArtworkChosenInReviewIsSetOnTheNewGame() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let container = try AppContainer(rootURL: root)
        let file = root.appendingPathComponent("Artwork Example.gb")
        try Data(repeating: 0, count: 0x8000).write(to: file)
        let coordinator = ImportCoordinator(analyzer: container.importAnalyzer, committer: container.importCommitter, assetStore: container.fileStore)
        var artworkLookups = 0
        let review = ImportReviewViewModel(
            analysis: try coordinator.analyzeROM(at: file),
            games: [],
            coordinator: coordinator,
            setArtwork: { _ = try container.gameArtwork.set(gameID: $0, imageData: $1, fileExtension: $2) },
            fetchArtwork: { _ in artworkLookups += 1 }
        )
        XCTAssertTrue(review.canChooseArtwork)

        review.chooseArtwork(Data("not an image".utf8), fileExtension: "png")
        XCTAssertNil(review.artwork, "an unreadable image is refused in review")
        XCTAssertNotNil(review.errorMessage)

        let png = ArtworkTestLibrary.png()
        review.chooseArtwork(png, fileExtension: "png")
        XCTAssertNotNil(review.artwork)
        XCTAssertNil(review.errorMessage)

        let result = try review.commit()
        XCTAssertNil(review.artworkFailure)
        let game = try XCTUnwrap(container.repositories.games.fetchGame(id: result.build.gameID))
        XCTAssertNotNil(game.artworkAssetID)
        XCTAssertEqual(artworkLookups, 0, "a manual choice skips automatic lookup")

        // The same ROM again changes nothing, so review doesn't offer artwork for it.
        let duplicate = ImportReviewViewModel(
            analysis: try coordinator.analyzeROM(at: file),
            games: [game],
            coordinator: coordinator,
            setArtwork: { _ = try container.gameArtwork.set(gameID: $0, imageData: $1, fileExtension: $2) },
            fetchArtwork: { _ in artworkLookups += 1 }
        )
        XCTAssertFalse(duplicate.canChooseArtwork)
        _ = try duplicate.commit()
        XCTAssertEqual(artworkLookups, 0, "an exact duplicate skips automatic lookup")
    }

    func testImportWithoutChosenArtworkStartsALookupAfterCommit() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let container = try AppContainer(rootURL: root)
        let file = root.appendingPathComponent("Example.gb")
        try Data(repeating: 0, count: 0x8000).write(to: file)
        let coordinator = ImportCoordinator(analyzer: container.importAnalyzer, committer: container.importCommitter, assetStore: container.fileStore)
        var lookedUp: [UUID] = []
        let review = ImportReviewViewModel(analysis: try coordinator.analyzeROM(at: file), games: [], coordinator: coordinator,
            fetchArtwork: { build in
                XCTAssertNotNil(try? container.repositories.builds.fetchBuild(id: build.id))
                lookedUp.append(build.id)
            })
        let result = try review.commit()
        XCTAssertEqual(lookedUp, [result.build.id])
    }

    func testRemovingAnArtworkChoiceDoesNotStartAnotherAutomaticLookup() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let container = try AppContainer(rootURL: root)
        let file = root.appendingPathComponent("Example.gb")
        try Data(repeating: 0, count: 0x8000).write(to: file)
        let coordinator = ImportCoordinator(analyzer: container.importAnalyzer, committer: container.importCommitter, assetStore: container.fileStore)
        var lookups = 0
        let review = ImportReviewViewModel(analysis: try coordinator.analyzeROM(at: file), games: [], coordinator: coordinator,
            setArtwork: { _ = try container.gameArtwork.set(gameID: $0, imageData: $1, fileExtension: $2) },
            fetchArtwork: { _ in lookups += 1 })
        review.chooseArtwork(ArtworkTestLibrary.png(), fileExtension: "png")
        review.removeArtwork()

        let result = try review.commit()

        XCTAssertNil(try container.repositories.games.fetchGame(id: result.build.gameID)?.artworkAssetID)
        XCTAssertEqual(lookups, 0, "Removing the import's artwork must not start another lookup")
    }

    func testFailedImportDoesNotStartArtworkLookup() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let container = try AppContainer(rootURL: root)
        let file = root.appendingPathComponent("Example.gb")
        try Data(repeating: 0, count: 0x8000).write(to: file)
        let coordinator = ImportCoordinator(analyzer: container.importAnalyzer, committer: container.importCommitter, assetStore: container.fileStore)
        let review = ImportReviewViewModel(analysis: try coordinator.analyzeROM(at: file), games: [], coordinator: coordinator,
            fetchArtwork: { _ in XCTFail("A failed import must not request artwork") })
        review.cancel()
        XCTAssertThrowsError(try review.commit(), "the staged ROM has been discarded")
        XCTAssertNotNil(review.errorMessage)
    }

    func testASecondImportedBuildCanFindArtworkWhileTheFirstLookupIsPending() async throws {
        // Fresh libraries exercise startup work and teardown without sharing a warmed database.
        for _ in 0..<30 {
            try await checkConcurrentArtworkLookups()
        }
    }

    private func checkConcurrentArtworkLookups() async throws {
        let firstRequest = expectation(description: "First lookup starts")
        let secondRequest = expectation(description: "Second lookup starts before the first completes")
        let provider = PendingArtworkProvider { _, number in
            if number == 1 { firstRequest.fulfill() }
            if number == 2 { secondRequest.fulfill() }
        }
        let library = try await ArtworkTestLibrary(provider: provider)
        defer { library.removeFiles() }
        let container = library.container
        var game = Game(id: UUID(), primaryTitle: "Example", systemFamily: "gameboy", createdAt: .distantPast, modifiedAt: .distantPast)
        try container.repositories.games.insertGame(game)
        let first = try library.addBuild(to: game, dump: library.dumps[0], marker: 1)
        let second = try library.addBuild(to: game, dump: library.dumps[1], marker: 2)
        game.preferredBuildID = first.id
        try container.repositories.games.updateGame(game)
        container.fetchArtworkAfterImport(first)
        let firstLookup = try XCTUnwrap(container.artworkTasks[first.id])
        await fulfillment(of: [firstRequest], timeout: 2)
        game.preferredBuildID = second.id
        try container.repositories.games.updateGame(game)
        container.fetchArtworkAfterImport(second)
        let secondLookup = try XCTUnwrap(container.artworkTasks[second.id])
        await fulfillment(of: [secondRequest], timeout: 2)

        let stored = expectation(description: "Current Preferred Build's artwork is stored")
        let games = container.repositories.games
        let gameID = game.id
        let observer = NotificationCenter.default.addObserver(forName: .libraryDidChange, object: nil, queue: nil) { _ in
            if (try? games.fetchGame(id: gameID))?.artworkAssetID != nil { stored.fulfill() }
        }
        defer { NotificationCenter.default.removeObserver(observer) }
        let png = ArtworkTestLibrary.png()
        await provider.finish(with: ProvidedArtwork(data: png, fileExtension: "png", provenance: .init(provider: "test",
            sourceURL: URL(string: "https://example.com/art.png")!, fetchedAt: .distantPast, rights: "Synthetic test data")))
        // Storing the artwork flushes its file to disk and commits before the notification, so a
        // clock here measured the CI runner's disk. Waiting for both lookups also lets the stale one
        // finish before the fixture closes its database. The notification is posted before a lookup
        // ends, so the expectation is already met when these return.
        await secondLookup.value
        await firstLookup.value
        await fulfillment(of: [stored], timeout: 2)
        XCTAssertNotNil(try games.fetchGame(id: gameID)?.artworkAssetID)
    }

    func testDevelopmentAndHackNamesSuggestDifferentBaseRolesAndBothPreferTheNewBuild() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let container = try AppContainer(rootURL: root)
        let coordinator = ImportCoordinator(
            analyzer: container.importAnalyzer,
            committer: container.importCommitter,
            assetStore: container.fileStore
        )

        var developmentBytes = Data(repeating: 0, count: 0x8000)
        developmentBytes[0x200] = 1
        let developmentFile = root.appendingPathComponent("Example v2.0.gb")
        try developmentBytes.write(to: developmentFile)
        let development = ImportReviewViewModel(
            analysis: try coordinator.analyzeROM(at: developmentFile),
            games: [],
            coordinator: coordinator
        )
        XCTAssertEqual(development.buildDisplayName, "v2.0")
        XCTAssertTrue(development.markAsBase)
        XCTAssertTrue(development.markAsPreferred)

        let original = try development.commit()
        var hackBytes = developmentBytes
        hackBytes[0x201] = 2
        let hackFile = root.appendingPathComponent("Example - Better [Hack] [by Jane] [v1.3] [Beta].gb")
        try hackBytes.write(to: hackFile)
        let hack = ImportReviewViewModel(
            analysis: try container.importAnalyzer.analyzeROM(at: hackFile, targetGameID: original.game.id),
            games: [original.game],
            coordinator: coordinator
        )

        XCTAssertEqual(hack.destination, .existing(original.game.id))
        XCTAssertEqual(hack.gameTitle, "Better")
        XCTAssertEqual(hack.buildDisplayName, "Better v1.3 · Beta", "the Game keeps its title, so the Build carries the hack's")
        XCTAssertFalse(hack.markAsBase)
        XCTAssertTrue(hack.markAsPreferred)
        XCTAssertEqual(hack.baseTitle, "Example")
        XCTAssertEqual(hack.hackTitle, "Better")
        XCTAssertEqual(hack.author, "Jane")
        XCTAssertEqual(hack.status, "Beta")
        // "Better" doesn't continue Example's title, so it names the Build and leaves the Game alone.
        XCTAssertNil(hack.offeredGameTitle)

        let result = try hack.commit()
        XCTAssertFalse(result.build.isBase)
        XCTAssertEqual(result.game.preferredBuildID, result.build.id)
        XCTAssertEqual(result.game.primaryTitle, "Example")
    }

    func testDestinationListPutsLikelyGamesFirstAndSearchesTitlesAndAliases() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let container = try AppContainer(rootURL: root)
        let coordinator = ImportCoordinator(
            analyzer: container.importAnalyzer,
            committer: container.importCommitter,
            assetStore: container.fileStore
        )
        func review(_ filename: String, marker: UInt8) throws -> ImportReviewViewModel {
            var bytes = Data(repeating: 0, count: 0x8000)
            bytes[0x200] = marker
            let file = root.appendingPathComponent(filename)
            try bytes.write(to: file)
            return ImportReviewViewModel(
                analysis: try coordinator.analyzeROM(at: file),
                games: try container.repositories.games.fetchGames(),
                coordinator: coordinator,
                existingBuilds: { container.builds(in: $0) }
            )
        }
        for (index, title) in ["Apple Orchard", "Moon Garden", "Zebra Run"].enumerated() {
            let new = try review("\(title) v1.0.gb", marker: UInt8(index + 1))
            new.choose(.newGame)
            _ = try new.commit()
        }
        var orchard = try XCTUnwrap(container.repositories.games.fetchGames().first { $0.primaryTitle == "Apple Orchard" })
        orchard.aliases = ["Fruit Farm"]
        try container.repositories.games.updateGame(orchard)

        let update = try review("Moon Garden v2.0.gb", marker: 9)
        XCTAssertEqual(update.likelyGames.map(\.primaryTitle), ["Moon Garden"])
        XCTAssertEqual(update.otherGames.map(\.primaryTitle), ["Apple Orchard", "Zebra Run"])
        XCTAssertEqual(update.games.matching(" garden ").map(\.primaryTitle), ["Moon Garden"])
        XCTAssertEqual(update.games.matching("fruit").map(\.primaryTitle), ["Apple Orchard"])
        XCTAssertTrue(update.games.matching("Nothing Here").isEmpty)

        update.choose(.existing(orchard.id))
        XCTAssertEqual(update.destinationGame?.id, orchard.id)
        update.buildDisplayName = "Mine"
        update.choose(.newGame)
        XCTAssertNil(update.destinationGame)
        XCTAssertEqual(update.buildDisplayName, "Mine", "a name the player typed stays")
        update.choose(.existing(orchard.id))
        let result = try update.commit()
        XCTAssertEqual(result.game.id, orchard.id)
        XCTAssertEqual(container.builds(in: orchard.id).count, 2)
        XCTAssertEqual(result.build.displayName, "Mine")

        let beta = try review("burger_time_deluxe_dx_beta2_easy_mode.gbc", marker: 10)
        beta.choose(.newGame)
        XCTAssertEqual(beta.buildDisplayName, "Beta 2 Easy Mode")
        beta.choose(.existing(orchard.id))
        XCTAssertEqual(try beta.commit().build.displayName, "Beta 2 Easy Mode")
    }

    func testANewHomebrewBuildJoinsTheMatchingGameAsBaseAndPreferred() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let container = try AppContainer(rootURL: root)
        let coordinator = ImportCoordinator(
            analyzer: container.importAnalyzer,
            committer: container.importCommitter,
            assetStore: container.fileStore
        )

        var firstBytes = Data(repeating: 0, count: 0x8000)
        firstBytes[0x200] = 1
        let firstFile = root.appendingPathComponent("pixel-pond.gb")
        try firstBytes.write(to: firstFile)
        let first = try ImportReviewViewModel(
            analysis: coordinator.analyzeROM(at: firstFile),
            games: [],
            coordinator: coordinator
        ).commit()

        var updateBytes = firstBytes
        updateBytes[0x201] = 2
        let updateFile = root.appendingPathComponent("Pixel Pond (World) (Rev 0.2.0).gb")
        try updateBytes.write(to: updateFile)
        let update = ImportReviewViewModel(
            analysis: try coordinator.analyzeROM(at: updateFile),
            games: [first.game],
            coordinator: coordinator
        )

        XCTAssertEqual(update.destination, .existing(first.game.id))
        XCTAssertTrue(update.markAsBase)
        XCTAssertTrue(update.markAsPreferred)
        let result = try update.commit()
        XCTAssertTrue(result.build.isBase)
        XCTAssertEqual(try container.repositories.builds.fetchBuild(id: first.build.id)?.isBase, false)
    }

    func testRolesThePlayerSetSurviveChangingTheDestination() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let container = try AppContainer(rootURL: root)
        let coordinator = ImportCoordinator(
            analyzer: container.importAnalyzer,
            committer: container.importCommitter,
            assetStore: container.fileStore
        )
        let file = root.appendingPathComponent("Example v1.0.gb")
        try Data(repeating: 0, count: 0x8000).write(to: file)
        let review = ImportReviewViewModel(analysis: try coordinator.analyzeROM(at: file), games: [], coordinator: coordinator)
        XCTAssertTrue(review.markAsBase)
        review.markAsBase = false
        review.destination = .existing(UUID())
        review.destinationChanged()
        review.destination = .newGame
        review.destinationChanged()
        XCTAssertFalse(review.markAsBase, "the player turned Base off")
        XCTAssertTrue(review.markAsPreferred)
    }

    func testANoIntroBaseStaysAndAHomebrewBaseMovesToTheNewestBuild() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let container = try AppContainer(rootURL: root)
        var byte: UInt8 = 0
        func image() -> Data {
            byte += 1
            var bytes = Data(repeating: 0, count: 0x8000)
            bytes[0x200] = byte
            return bytes
        }
        let retailImages = [image(), image()]
        let dumps = zip(["Example (USA)", "Example (USA) (Rev 1)"], retailImages).map { name, bytes in
            KnownDump(name: name, system: .gameBoy, title: "Example", region: "USA", languages: "En",
                parent: name == "Example (USA)" ? nil : "Example (USA)",
                files: [KnownDumpFile(sha1: SHA1Digest.data(bytes), size: Int64(bytes.count))])
        }
        let index = try KnownDumpIndex(catalog: KnownDumpCatalog(source: "synthetic", generated: "", systems: [], games: dumps))
        let coordinator = ImportCoordinator(
            analyzer: ROMImportAnalyzer(builds: container.repositories.builds, games: container.repositories.games,
                fingerprints: container.repositories.fingerprints,
                toolchainReports: container.repositories.toolchainReports,
                assetStore: container.fileStore, knownDumps: index),
            committer: container.importCommitter,
            assetStore: container.fileStore
        )
        func review(_ filename: String, _ bytes: Data, games: [Game]) throws -> ImportReviewViewModel {
            let file = root.appendingPathComponent(filename)
            try bytes.write(to: file)
            return ImportReviewViewModel(
                analysis: try coordinator.analyzeROM(at: file),
                games: games,
                coordinator: coordinator,
                existingBuilds: { container.builds(in: $0) },
                knownDumps: index
            )
        }

        let retail = try review("Example (USA).gb", retailImages[0], games: []).commit()
        XCTAssertTrue(retail.build.isBase, "a new Game's first Build is its Base")
        let revision = try review("Example (USA) (Rev 1).gb", retailImages[1], games: [retail.game])
        XCTAssertEqual(revision.destination, .existing(retail.game.id))
        XCTAssertEqual(revision.normalizedFilename, "Example (USA) (Rev 1) [!].gb", "the name Export ROM gives it")
        XCTAssertFalse(revision.markAsBase, "a No-Intro revision leaves the clean Base alone")
        let unknown = try review("Example v9.gb", image(), games: [retail.game])
        unknown.destination = .existing(retail.game.id)
        unknown.destinationChanged()
        XCTAssertFalse(unknown.markAsBase, "an unknown file doesn't replace a No-Intro Base")

        let homebrew = try review("Homebrew v1.2.gb", image(), games: []).commit()
        let games = [retail.game, homebrew.game]
        XCTAssertFalse(try review("Homebrew v1.1.gb", image(), games: games).markAsBase, "an older release")
        XCTAssertTrue(try review("Homebrew v1.10.gb", image(), games: games).markAsBase, "a newer release")
        XCTAssertTrue(try review("Homebrew 2026-10-06.gb", image(), games: games).markAsBase, "a dated release sorts after v1")
        XCTAssertTrue(try review("Homebrew (Beta).gb", image(), games: games).markAsBase, "an unversioned build is the newest")
    }
}
