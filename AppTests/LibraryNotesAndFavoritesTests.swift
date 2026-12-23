import EmulatorDomain
import Foundation
import XCTest
@testable import PressAny

@MainActor
final class LibraryNotesAndFavoritesTests: XCTestCase {
    func testBuildDetailsSavesPlainTextCancelsAndClearsNotes() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let container = try AppContainer(rootURL: root)
        let build = try importROM(into: container, root: root, title: "Example")
        let model = BuildDetailViewModel(buildID: build.id, builds: container.repositories.builds, operations: container.buildOperations)
        model.reload()
        model.editNotes()
        model.notesDraft = "  Route A\n**plain text**  "
        model.saveNotes()
        XCTAssertFalse(model.isEditingNotes)
        XCTAssertEqual(model.build?.notes, model.notesDraft)

        model.editNotes()
        model.notesDraft = "Canceled change"
        model.isEditingNotes = false
        model.reload()
        XCTAssertEqual(model.build?.notes, "  Route A\n**plain text**  ")

        try container.repositories.builds.addPlaytime(buildID: build.id, seconds: 125)
        model.editNotes()
        model.notesDraft = ""
        model.saveNotes()
        XCTAssertEqual(model.build?.notes, "")
        XCTAssertEqual(model.build?.totalPlaytimeSeconds, 125)
        let reopened = try AppContainer(rootURL: root)
        XCTAssertEqual(try reopened.repositories.builds.fetchBuild(id: build.id)?.notes, "")
        XCTAssertEqual(try reopened.repositories.builds.fetchBuild(id: build.id)?.totalPlaytimeSeconds, 125)
        XCTAssertFalse(BuildPlaytime.formatted(125).isEmpty)
        XCTAssertFalse(BuildPlaytime.formatted(0).isEmpty)
    }

    func testGameDetailsAndLibraryMenuToggleFavoritesAndFilterWithSearch() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let container = try AppContainer(rootURL: root)
        let first = try importROM(into: container, root: root, title: "Alpha")
        let second = try importROM(into: container, root: root, title: "Beta", byte: 1)
        let details = detailModel(container, gameID: second.gameID)
        details.reload()
        details.setFavorite(true)
        XCTAssertTrue(try XCTUnwrap(details.game).isFavorite)

        let library = LibraryViewModel(
            gameRepository: container.repositories.games, buildRepository: container.repositories.builds,
            profiles: container.repositories.saveProfiles,
            launchResolver: container.preferredLaunchResolver, buildOperations: container.buildOperations,
            deletion: container.libraryDeletion,
            collections: container.collections
        )
        library.reload()
        library.favoritesOnly = true
        XCTAssertEqual(library.visibleGames.map(\.id), [second.gameID])
        library.searchText = "Alpha"
        XCTAssertTrue(library.visibleGames.isEmpty)
        library.searchText = "Beta"
        XCTAssertEqual(library.visibleGames.map(\.id), [second.gameID])
        library.searchText = ""
        let alpha = try XCTUnwrap(container.repositories.games.fetchGame(id: first.gameID))
        library.toggleFavorite(alpha)
        XCTAssertEqual(library.visibleGames.map(\.id), [first.gameID, second.gameID])
        let beta = try XCTUnwrap(container.repositories.games.fetchGame(id: second.gameID))
        library.toggleFavorite(beta)
        XCTAssertEqual(library.visibleGames.map(\.id), [first.gameID])
        var favorite = try XCTUnwrap(container.repositories.games.fetchGame(id: first.gameID))
        favorite.addAliases(["Alternate Alpha"])
        try container.repositories.games.updateGame(favorite)
        library.reload()
        library.searchText = "Alternate"
        XCTAssertEqual(library.visibleGames.map(\.id), [first.gameID])
        library.searchText = ""
        library.toggleFavorite(alpha)
        XCTAssertTrue(library.visibleGames.isEmpty)
        library.toggleFavorite(alpha)
        library.favoritesOnly = false
        XCTAssertEqual(library.visibleGames.count, 2)
        let reopened = try AppContainer(rootURL: root)
        XCTAssertEqual(try reopened.repositories.games.fetchGame(id: first.gameID)?.isFavorite, true)
        XCTAssertEqual(try reopened.repositories.games.fetchGame(id: second.gameID)?.isFavorite, false)
    }

    func testCollectionsFilterTheLibraryWithSearchSortAndFavorites() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let container = try AppContainer(rootURL: root)
        let alpha = try importROM(into: container, root: root, title: "Alpha").gameID
        let beta = try importROM(into: container, root: root, title: "Beta", byte: 1).gameID
        let gamma = try importROM(into: container, root: root, title: "Gamma", byte: 2).gameID
        let library = libraryModel(container)
        library.reload()

        // Selecting several Games adds them all to a new collection and ends selecting.
        library.selection.toggleMode()
        library.selection.ids = [alpha, gamma]
        library.createCollection(named: "Hacks", gameIDs: library.selection.ids)
        XCTAssertFalse(library.selection.isSelecting)
        XCTAssertNil(library.collectionID, "adding Games leaves the library where it was")
        let hacks = try XCTUnwrap(library.collections.first)
        XCTAssertEqual(library.visibleGames.map(\.id), [alpha, beta, gamma])

        library.collectionID = hacks.id
        XCTAssertEqual(library.visibleGames.map(\.id), [alpha, gamma])
        library.searchText = "Gam"
        XCTAssertEqual(library.visibleGames.map(\.id), [gamma])
        library.searchText = "Beta"
        XCTAssertTrue(library.visibleGames.isEmpty)
        library.searchText = ""
        try container.repositories.builds.addPlaytime(
            buildID: try XCTUnwrap(container.repositories.builds.fetchBuilds(gameID: gamma).first).id, seconds: 125)
        library.sort = .playtime
        library.reload()
        XCTAssertEqual(library.visibleGames.map(\.id), [gamma, alpha])
        library.toggleFavorite(try XCTUnwrap(library.games.first { $0.id == alpha }))
        library.toggleFavorite(try XCTUnwrap(library.games.first { $0.id == beta }))
        library.favoritesOnly = true
        XCTAssertEqual(library.visibleGames.map(\.id), [alpha])
        library.favoritesOnly = false

        // A selected Game that leaves the collection on screen is no longer selected.
        library.selection.toggleMode()
        library.selection.ids = [alpha, gamma]
        library.setMembership(of: alpha, in: hacks, false)
        XCTAssertEqual(library.selection.ids, [gamma])
        XCTAssertEqual(library.visibleGames.map(\.id), [gamma])

        library.deleteCollection(hacks)
        XCTAssertNil(library.collectionID, "deleting the collection on screen shows All Games")
        XCTAssertEqual(library.visibleGames.count, 3)
    }

    func testAddGamesFillsACollectionAndRemovingKeepsTheGames() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let container = try AppContainer(rootURL: root)
        let alpha = try importROM(into: container, root: root, title: "Alpha").gameID
        let beta = try importROM(into: container, root: root, title: "Beta", byte: 1).gameID
        let gamma = try importROM(into: container, root: root, title: "Gamma", byte: 2).gameID
        let library = libraryModel(container)
        library.reload()
        library.createCollection(named: "Hacks")
        let hacks = try XCTUnwrap(library.currentCollection)
        library.favoritesOnly = true

        library.chooseGames(for: hacks)
        XCTAssertEqual(library.addingTo?.id, hacks.id)
        XCTAssertTrue(library.selection.isSelecting)
        XCTAssertEqual(library.visibleGames.map(\.id), [alpha, beta, gamma], "Add Games chooses from every Game")
        // Searching for one Game after another keeps those already chosen, even past a search with no match.
        library.selection.toggle(alpha)
        library.searchText = "Beta"
        library.selection.toggle(beta)
        library.searchText = "Nothing"
        XCTAssertEqual(library.selection.ids, [alpha, beta])
        library.addSelection(to: hacks)
        XCTAssertFalse(library.selection.isSelecting)
        XCTAssertNil(library.addingTo)
        XCTAssertEqual(library.collectionID, hacks.id, "adding returns to the collection")
        XCTAssertEqual(library.notice?.text, "Added 2 Games to Hacks")
        XCTAssertEqual(library.searchText, "", "the last search doesn't hide what was added")
        XCTAssertEqual(library.visibleGames.map(\.id), [alpha, beta])

        // Games already there can't be chosen, and canceling returns without a change.
        library.chooseGames(for: try XCTUnwrap(library.currentCollection))
        XCTAssertEqual(library.visibleGames.map { library.isAlreadyAdded($0) }, [true, true, false])
        XCTAssertEqual(library.selectableIDs, [gamma])
        library.selection.toggle(gamma)
        // A list reports only the rows a search leaves on screen.
        library.searchText = "Alpha"
        library.listSelection = []
        XCTAssertEqual(library.selection.ids, [gamma], "a list keeps what the search hides")
        library.searchText = ""
        library.listSelection = []
        XCTAssertTrue(library.selection.ids.isEmpty, "a list can still clear what it shows")
        library.selection.toggle(gamma)
        library.selection.toggleMode()
        XCTAssertNil(library.addingTo)
        XCTAssertEqual(library.collectionID, hacks.id)
        XCTAssertEqual(library.visibleGames.map(\.id), [alpha, beta])

        library.setMembership(of: gamma, in: hacks, true)
        library.chooseGames(for: try XCTUnwrap(library.currentCollection))
        XCTAssertNil(library.addingTo, "there is nothing left to choose")
        XCTAssertEqual(library.notice?.text, "Hacks already has every Game")
        library.setMembership(of: gamma, in: hacks, false)

        library.selection.toggleMode()
        library.selection.ids = [alpha, beta]
        library.removeSelection(from: hacks)
        XCTAssertFalse(library.selection.isSelecting)
        XCTAssertEqual(library.notice?.text, "Removed 2 Games from Hacks")
        XCTAssertTrue(library.visibleGames.isEmpty)
        XCTAssertEqual(library.games.count, 3, "the Games stay in the library")
    }

    func testANewGameOutsideTheCollectionShowsAllGames() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let container = try AppContainer(rootURL: root)
        let alpha = try importROM(into: container, root: root, title: "Alpha").gameID
        let library = libraryModel(container)
        library.reload()
        library.createCollection(named: "Hacks", gameIDs: [alpha])
        XCTAssertEqual(library.notice?.text, "Added to Hacks")
        let hacks = try XCTUnwrap(library.collections.first)
        library.collectionID = hacks.id
        library.reload()
        XCTAssertEqual(library.collectionID, hacks.id, "a change that adds no Game stays in the collection")

        let beta = try importROM(into: container, root: root, title: "Beta", byte: 1).gameID
        library.reload()
        XCTAssertNil(library.collectionID)
        XCTAssertEqual(library.visibleGames.map(\.id), [alpha, beta])

        // A Game that arrives already in the collection is on screen, so the view stays.
        library.collectionID = hacks.id
        let gamma = try importROM(into: container, root: root, title: "Gamma", byte: 2).gameID
        try container.collections.add([gamma], to: hacks.id)
        library.reload()
        XCTAssertEqual(library.collectionID, hacks.id)
        library.selection.toggleMode()
        library.selection.ids = [alpha]
        library.addSelection(to: try XCTUnwrap(library.currentCollection))
        XCTAssertEqual(library.notice?.text, "Already in Hacks")
    }

    func testGameDetailsChangesCollectionsAndNamesMustBeUnique() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let container = try AppContainer(rootURL: root)
        let gameID = try importROM(into: container, root: root, title: "Alpha").gameID
        let library = libraryModel(container)
        library.reload()
        library.createCollection(named: "In progress")
        let empty = try XCTUnwrap(library.currentCollection, "a new empty collection is shown at once")
        XCTAssertTrue(library.visibleGames.isEmpty)

        let details = detailModel(container, gameID: gameID)
        details.reload()
        details.setMembership(in: empty, true)
        XCTAssertEqual(details.notice?.text, "Added to In progress")
        details.createCollection(named: "Hacks")
        XCTAssertEqual(details.collections.map(\.name), ["Hacks", "In progress"])
        XCTAssertEqual(details.collections.map(\.gameIDs), [[gameID], [gameID]])
        library.reload()
        XCTAssertEqual(library.visibleGames.map(\.id), [gameID])
        details.setMembership(in: empty, false)
        XCTAssertEqual(details.notice?.text, "Removed from In progress")
        library.reload()
        XCTAssertTrue(library.visibleGames.isEmpty)

        library.renameCollection(empty, to: "hacks")
        XCTAssertEqual(library.errorMessage, "You already have a collection named Hacks.")
        library.renameCollection(empty, to: " Done ")
        XCTAssertEqual(library.currentCollection?.name, "Done")
        details.createCollection(named: " ")
        XCTAssertEqual(details.errorMessage, "A collection name can't be blank.")
        let reopened = try AppContainer(rootURL: root)
        XCTAssertEqual(try reopened.collections.fetchAll().map(\.name), ["Done", "Hacks"])
    }

    func testLibraryAndGameStatisticsRefreshAndSortingPreservesFilters() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let container = try AppContainer(rootURL: root)
        let first = try importROM(into: container, root: root, title: "Alpha")
        let second = try importROM(into: container, root: root, title: "Beta", byte: 1)
        let details = detailModel(container, gameID: second.gameID)
        details.reload()
        XCTAssertFalse(try XCTUnwrap(details.statistics).hasBeenPlayed)
        let library = LibraryViewModel(
            gameRepository: container.repositories.games, buildRepository: container.repositories.builds,
            profiles: container.repositories.saveProfiles,
            launchResolver: container.preferredLaunchResolver, buildOperations: container.buildOperations,
            deletion: container.libraryDeletion,
            collections: container.collections
        )
        library.reload()
        XCTAssertEqual(library.visibleGames.map(\.id), [first.gameID, second.gameID])
        try container.repositories.builds.addPlaytime(buildID: second.id, seconds: 125)
        // Import makes no Save Profile; the first Play does. Record the one a played session leaves.
        let profile = SaveProfile(
            id: UUID(), gameID: second.gameID, displayName: "Main",
            totalPlaytimeSeconds: 125, sessionCount: 2,
            // Whole seconds survive the database's millisecond dates unchanged.
            lastPlayedAt: Date(timeIntervalSince1970: 1_800_000_000),
            createdAt: Date(), modifiedAt: Date()
        )
        try container.repositories.saveProfiles.insertSaveProfile(profile)
        library.sort = .playtime
        library.reload()
        details.reload()
        XCTAssertEqual(library.visibleGames.map(\.id), [second.gameID, first.gameID])
        XCTAssertEqual(library.statistics[second.gameID], details.statistics)
        XCTAssertEqual(details.statistics?.totalPlaytimeSeconds, 125)
        XCTAssertEqual(details.statistics?.sessionCount, 2)
        XCTAssertEqual(details.statistics?.lastPlayedAt, profile.lastPlayedAt)
        XCTAssertEqual(details.saveProfiles.first?.totalPlaytimeSeconds, 125)
        library.searchText = "Alpha"
        XCTAssertEqual(library.visibleGames.map(\.id), [first.gameID])
        library.searchText = ""
        library.toggleFavorite(try XCTUnwrap(details.game))
        library.favoritesOnly = true
        XCTAssertEqual(library.visibleGames.map(\.id), [second.gameID])
        XCTAssertFalse(PlayStatisticsDisplay.played(profile.lastPlayedAt).isEmpty)
        XCTAssertEqual(PlayStatisticsDisplay.played(nil), "Never Played")
        XCTAssertEqual(PlayStatisticsDisplay.played(nil, hasBeenPlayed: true), "Last Played Unknown")
        XCTAssertEqual(PlayStatisticsDisplay.lastPlayed(nil), "Unknown")
    }

    func testBuildSortsAndManualReorderKeepHiddenGamesInPlaceAndPersist() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let container = try AppContainer(rootURL: root)
        let alpha = try importROM(into: container, root: root, title: "Alpha")
        let beta = try importROM(into: container, root: root, title: "Beta", byte: 1)
        let gamma = try importROM(into: container, root: root, title: "Gamma", byte: 2)
        try container.buildOperations.setMetadata(buildID: beta.id, field: .author, value: "Ann")
        try container.buildOperations.setMetadata(buildID: gamma.id, field: .versionString, value: "1.2")
        let library = libraryModel(container)
        library.reload()
        library.sort = .hackAuthor
        XCTAssertEqual(library.visibleGames.map(\.id), [beta.gameID, alpha.gameID, gamma.gameID])
        library.sort = .version
        XCTAssertEqual(library.visibleGames.map(\.id), [gamma.gameID, alpha.gameID, beta.gameID])
        library.sort = .recentlyChanged
        XCTAssertEqual(library.visibleGames.first?.id, gamma.gameID)

        library.sort = .manual
        XCTAssertEqual(library.visibleGames.map(\.id), [alpha.gameID, beta.gameID, gamma.gameID])
        library.reorder(visible: [gamma.gameID, alpha.gameID, beta.gameID])
        XCTAssertEqual(library.visibleGames.map(\.id), [gamma.gameID, alpha.gameID, beta.gameID])
        library.toggleFavorite(try XCTUnwrap(container.repositories.games.fetchGame(id: alpha.gameID)))
        library.toggleFavorite(try XCTUnwrap(container.repositories.games.fetchGame(id: beta.gameID)))
        library.favoritesOnly = true
        library.reorder(visible: [beta.gameID, alpha.gameID])
        library.favoritesOnly = false
        XCTAssertEqual(library.visibleGames.map(\.id), [gamma.gameID, beta.gameID, alpha.gameID])

        let delta = try importROM(into: container, root: root, title: "Delta", byte: 3)
        let reopened = libraryModel(try AppContainer(rootURL: root))
        reopened.sort = .manual
        reopened.reload()
        XCTAssertEqual(reopened.visibleGames.map(\.id), [gamma.gameID, beta.gameID, alpha.gameID, delta.gameID])
    }

    private func libraryModel(_ container: AppContainer) -> LibraryViewModel {
        LibraryViewModel(
            gameRepository: container.repositories.games, buildRepository: container.repositories.builds,
            profiles: container.repositories.saveProfiles,
            launchResolver: container.preferredLaunchResolver, buildOperations: container.buildOperations,
            deletion: container.libraryDeletion,
            collections: container.collections
        )
    }

    private func importROM(into container: AppContainer, root: URL, title: String, byte: UInt8 = 0) throws -> Build {
        let file = root.appendingPathComponent("\(title).gb")
        var data = Data(repeating: 0, count: 0x8000)
        data[0x200] = byte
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
            collections: container.collections
        )
    }
}
