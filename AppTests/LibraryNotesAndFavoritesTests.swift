import EmulatorDomain
import Foundation
import Importing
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
            collections: container.collections,
            tags: container.tags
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

        try library.createCollection(named: "Hacks", gameIDs: [alpha, gamma])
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

        // Chosen Games stay chosen while a search or another collection hides them, or after leaving
        // the collection on screen.
        library.selection.toggleMode()
        library.selection.ids = [alpha, gamma]
        library.searchText = "Nothing"
        library.collectionID = nil
        library.selection.toggle(beta)
        library.searchText = ""
        library.collectionID = hacks.id
        try library.setMembership(of: [alpha], in: hacks, false)
        XCTAssertEqual(library.selection.ids, [alpha, beta, gamma])
        XCTAssertEqual(library.visibleGames.map(\.id), [gamma])
        // A list reports only its own rows.
        library.listSelection = []
        XCTAssertEqual(library.selection.ids, [alpha, beta], "a list keeps what isn't among its rows")
        library.selection.toggleAll([gamma])
        XCTAssertEqual(library.selection.ids, [alpha, beta, gamma])
        library.selection.toggleAll([gamma])
        XCTAssertEqual(library.selection.ids, [alpha, beta])
        library.requestSelectedDeletion()
        XCTAssertEqual(library.pendingBatchDeletion?.items.count, 2)
        XCTAssertEqual(library.deletionNote, "Includes Alpha and Beta, not on screen.")
        library.pendingBatchDeletion = nil

        library.deleteCollection(hacks)
        XCTAssertNil(library.collectionID, "deleting the collection on screen shows All Games")
        XCTAssertEqual(library.visibleGames.count, 3)
    }

    func testTagsNarrowTheLibraryWithTheOtherFilters() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let container = try AppContainer(rootURL: root)
        let alpha = try importROM(into: container, root: root, title: "Alpha").gameID
        let beta = try importROM(into: container, root: root, title: "Beta", byte: 1).gameID
        let gamma = try importROM(into: container, root: root, title: "Gamma", byte: 2).gameID
        let library = libraryModel(container)
        library.reload()
        try library.setTag("RPG", on: [alpha, beta], true)
        try library.setTag("Short", on: [beta, gamma], true)
        XCTAssertEqual(library.tags.map(\.name), ["RPG", "Short"])
        XCTAssertEqual(library.visibleGames.count, 3, "tagging hides nothing")

        let rpg = library.tags[0], short = library.tags[1]
        library.tagFilter = [rpg.id]
        XCTAssertEqual(library.visibleGames.map(\.id), [alpha, beta])
        library.tagFilter = [rpg.id, short.id]
        XCTAssertEqual(library.visibleGames.map(\.id), [beta], "a Game needs every chosen tag")
        library.tagFilter = [rpg.id]
        try library.createCollection(named: "Hacks", gameIDs: [beta, gamma])
        library.collectionID = library.collections.first?.id
        XCTAssertEqual(library.visibleGames.map(\.id), [beta], "tags narrow the collection on screen")
        library.collectionID = nil

        try library.renameTag(rpg, to: "Role-Playing")
        XCTAssertEqual(library.filterTags.map(\.name), ["Role-Playing"], "a renamed tag goes on filtering")
        XCTAssertEqual(library.visibleGames.map(\.id), [alpha, beta])
        XCTAssertThrowsError(try library.renameTag(library.tags[0], to: "short"))

        let details = detailModel(container, gameID: gamma)
        details.reload()
        XCTAssertEqual(details.game?.tags, ["Short"])
        try details.setTag("role-playing", true)
        XCTAssertEqual(details.game?.tags, ["Role-Playing", "Short"])
        try details.setTag("Short", false)
        library.reload()
        XCTAssertEqual(library.visibleGames.map(\.id), [alpha, beta, gamma])

        let delta = try importROM(into: container, root: root, title: "Delta", byte: 3).gameID
        library.reload()
        XCTAssertTrue(library.tagFilter.isEmpty, "a new Game isn't hidden by the tags")
        XCTAssertTrue(library.visibleGames.contains { $0.id == delta })
        library.tagFilter = Set(library.tags.map(\.id))
        try library.deleteTag(library.tags[0])
        XCTAssertEqual(library.filterTags.map(\.name), ["Short"], "a deleted tag stops filtering")
        XCTAssertEqual(library.games.count, 4)
    }

    func testAddGamesFillsACollectionAndRemovingCanBeUndone() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let container = try AppContainer(rootURL: root)
        let alpha = try importROM(into: container, root: root, title: "Alpha").gameID
        let beta = try importROM(into: container, root: root, title: "Beta", byte: 1).gameID
        let gamma = try importROM(into: container, root: root, title: "Gamma", byte: 2).gameID
        let library = libraryModel(container)
        library.reload()
        try library.createCollection(named: "Hacks")
        let hacks = try XCTUnwrap(library.currentCollection)
        library.favoritesOnly = true
        library.searchText = "Gamma"
        XCTAssertEqual(library.sortedGames.map(\.id), [alpha, beta, gamma], "Add Games chooses from every Game")
        XCTAssertTrue(library.canAddGames(to: hacks))
        XCTAssertNil(library.notice)
        try library.addGames([alpha, beta], to: hacks)
        XCTAssertEqual(library.notice?.text, "Added 2 Games to Hacks")
        XCTAssertNil(library.notice?.removal)
        XCTAssertTrue(library.favoritesOnly, "adding Games leaves Favorites Only alone")
        XCTAssertEqual(library.searchText, "", "a search that would hide the added Games is cleared")
        library.favoritesOnly = false
        library.searchText = ""
        XCTAssertEqual(library.visibleGames.map(\.id), [alpha, beta])

        library.searchText = "Gam"
        try library.addGames([gamma], to: hacks)
        XCTAssertEqual(library.searchText, "Gam", "a search that shows the added Game stays")
        library.searchText = ""
        XCTAssertFalse(library.canAddGames(to: try XCTUnwrap(library.currentCollection)))
        XCTAssertEqual(library.notice?.text, "Hacks already has every Game")
        try library.setMembership(of: [gamma], in: hacks, false)

        // Only Games in the collection leave it, and Undo puts back only those.
        library.selection.toggleMode()
        library.selection.ids = [alpha, beta, gamma]
        library.remove(library.selection.ids, from: try XCTUnwrap(library.currentCollection))
        XCTAssertFalse(library.selection.isSelecting)
        XCTAssertEqual(library.notice?.text, "Removed 2 Games from Hacks")
        XCTAssertTrue(library.visibleGames.isEmpty)
        XCTAssertEqual(library.games.count, 3, "the Games stay in the library")
        let removal = try XCTUnwrap(library.notice?.removal)
        try container.libraryDeletion.delete(container.libraryDeletion.planGameDeletion(gameID: beta))
        library.reload()
        library.undo(removal)
        XCTAssertNil(library.errorMessage)
        XCTAssertEqual(library.visibleGames.map(\.id), [alpha], "a Game deleted since isn't put back")

        library.remove([alpha], from: try XCTUnwrap(library.currentCollection))
        XCTAssertNotNil(library.notice?.removal)
        library.deleteCollection(try XCTUnwrap(library.currentCollection))
        XCTAssertNil(library.notice, "Undo goes with its collection")
    }

    func testChoosingAPartlyCheckedCollectionComesBackToItsOwnGames() {
        let kept = UUID()
        let chosen: Set<UUID> = [kept, UUID()]
        func next(held: Set<UUID>, original: Set<UUID>?) -> CollectionMembershipChange {
            .next(for: chosen, held: held, original: original)
        }
        XCTAssertEqual(next(held: [kept], original: [kept]), .init(gameIDs: chosen, isMember: true))
        XCTAssertEqual(next(held: chosen, original: [kept]), .init(gameIDs: chosen, isMember: false))
        XCTAssertEqual(next(held: [], original: [kept]), .init(gameIDs: [kept], isMember: true))
        XCTAssertEqual(next(held: [], original: nil), .init(gameIDs: chosen, isMember: true))
    }

    func testANewGameIsNeverHidden() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let container = try AppContainer(rootURL: root)
        let alpha = try importROM(into: container, root: root, title: "Alpha").gameID
        let library = libraryModel(container)
        library.reload()
        try library.createCollection(named: "Hacks", gameIDs: [alpha])
        let hacks = try XCTUnwrap(library.collections.first)
        library.collectionID = hacks.id
        library.searchText = "Alpha"
        library.reload()
        XCTAssertEqual(library.collectionID, hacks.id, "a change that adds no Game stays in the collection")
        XCTAssertEqual(library.searchText, "Alpha")

        let beta = try importROM(into: container, root: root, title: "Beta", byte: 1).gameID
        library.reload()
        XCTAssertNil(library.collectionID)
        XCTAssertEqual(library.visibleGames.map(\.id), [alpha, beta])

        // A Game that arrives already in the collection needs only the filters cleared.
        library.collectionID = hacks.id
        library.favoritesOnly = true
        let gamma = try importROM(into: container, root: root, title: "Gamma", byte: 2).gameID
        try container.collections.add([gamma], to: hacks.id)
        library.reload()
        XCTAssertEqual(library.collectionID, hacks.id)
        XCTAssertEqual(library.visibleGames.map(\.id), [alpha, gamma])
    }

    func testTheLibraryOpensAtTheLastCollectionIfItStillExists() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let container = try AppContainer(rootURL: root)
        _ = try importROM(into: container, root: root, title: "Alpha")
        let hacks = try container.collections.create(name: "Hacks")
        let library = libraryModel(container)
        library.collectionID = hacks.id
        library.reload()
        XCTAssertEqual(library.currentCollection?.id, hacks.id)

        try container.collections.delete(collectionID: hacks.id)
        let reopened = libraryModel(container)
        reopened.collectionID = hacks.id
        reopened.reload()
        XCTAssertNil(reopened.collectionID)
        XCTAssertEqual(reopened.visibleGames.count, 1)
    }

    func testGameDetailsChangesCollectionsAndNamesMustBeUnique() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let container = try AppContainer(rootURL: root)
        let gameID = try importROM(into: container, root: root, title: "Alpha").gameID
        let library = libraryModel(container)
        library.reload()
        try library.createCollection(named: "In progress")
        let empty = try XCTUnwrap(library.currentCollection, "a new empty collection is shown at once")
        XCTAssertTrue(library.visibleGames.isEmpty)

        let details = detailModel(container, gameID: gameID)
        details.reload()
        try details.setMembership(in: empty, true)
        try details.createCollection(named: "Hacks")
        XCTAssertEqual(details.collections.map(\.name), ["Hacks", "In progress"])
        XCTAssertEqual(details.collections.map(\.gameIDs), [[gameID], [gameID]])
        library.reload()
        XCTAssertEqual(library.visibleGames.map(\.id), [gameID])
        try details.setMembership(in: empty, false)
        library.reload()
        XCTAssertTrue(library.visibleGames.isEmpty)

        XCTAssertThrowsError(try library.renameCollection(empty, to: "hacks")) {
            XCTAssertEqual($0.localizedDescription, "You already have a collection named Hacks.")
        }
        try library.renameCollection(empty, to: " Done ")
        XCTAssertEqual(library.currentCollection?.name, "Done")
        XCTAssertThrowsError(try details.createCollection(named: " ")) {
            XCTAssertEqual($0.localizedDescription, "A collection name can't be blank.")
        }
        let reopened = try AppContainer(rootURL: root)
        XCTAssertEqual(try reopened.collections.fetchAll().map(\.name), ["Done", "Hacks"])
    }

    func testTheGamePageListsBuildsAndSavesOnlyOnceThereIsAChoiceAndMarksWhatPlayStarts() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let container = try AppContainer(rootURL: root)
        let first = try importROM(into: container, root: root, title: "Alpha")
        let details = detailModel(container, gameID: first.gameID)
        details.reload()
        XCTAssertFalse(details.showsLists)
        XCTAssertNil(details.playedSave, "Play makes the first save")

        details.createBlankProfile(name: "New Save")
        XCTAssertFalse(details.showsLists)
        let main = try XCTUnwrap(details.playedSave)
        details.createBlankProfile(name: "New Save")
        XCTAssertNil(details.errorMessage)
        XCTAssertTrue(details.showsLists, "a second save with the default name brings the lists")
        XCTAssertEqual(details.saveProfiles.map(\.displayName), ["New Save", "New Save"])
        XCTAssertEqual(details.playedSave?.id, main.id)
        let run = try XCTUnwrap(details.saveProfiles.first { $0.id != main.id })
        details.requestDeletion(of: run)
        details.confirm(try XCTUnwrap(details.pendingDeletion))
        XCTAssertFalse(details.showsLists)

        let file = root.appendingPathComponent("Alpha 2.gb")
        var data = Data(repeating: 0, count: 0x8000)
        data[0x200] = 2
        try data.write(to: file)
        let analysis = try container.importAnalyzer.analyzeROM(at: file, targetGameID: first.gameID)
        let second = try container.importCommitter.commit(ROMImportPlan(
            analysis: analysis, disposition: .addBuild(gameID: first.gameID), buildDisplayName: "v2", markAsBase: false
        )).build
        details.reload()
        XCTAssertTrue(details.showsLists, "a second Build brings the lists")
        details.setPreferredBuild(second)
        XCTAssertEqual(details.listedBuilds.map(\.id), [second.id, first.id], "the played Build comes first")

        details.createBlankProfile(name: "Second")
        let own = try XCTUnwrap(details.saveProfiles.first { $0.id != main.id })
        details.setPreferredSave(main)
        details.setDefaultProfile(own, for: second)
        XCTAssertEqual(details.playedSave?.id, own.id, "a Build's own save is the one Play starts")
        XCTAssertEqual(details.savesWithPlayedFirst.first?.id, own.id)
        XCTAssertEqual(details.playSummary, "v2 · Second")
        XCTAssertEqual(details.otherBuilds(playing: main), first.displayName)
        XCTAssertNil(details.otherBuilds(playing: own))
        details.setPreferredBuild(first)
        XCTAssertEqual(details.playedSave?.id, main.id)
        XCTAssertEqual(details.otherBuilds(playing: own), "v2")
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
            collections: container.collections,
            tags: container.tags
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
            collections: container.collections,
            tags: container.tags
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
            collections: container.collections,
            tags: container.tags
        )
    }
}
