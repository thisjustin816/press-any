import EmulatorApplication
import EmulatorDomain
import Foundation
import GRDB
@testable import PersistenceGRDB
import Testing

@Suite("Collection persistence")
struct GameCollectionPersistenceTests {
    private let now = Date(timeIntervalSince1970: 1_700_000_500)

    @Test("v26 adds empty collection tables to a populated library")
    func upgrade() throws {
        let database = try AppDatabase.inMemory()
        try AppDatabase.migrator.migrate(database.writer, upTo: "v1-v25-safety-copy-kind")
        let fixture = try legacyFixture(in: database)
        try database.migrate()
        let repositories = database.makeRepositories()
        #expect(try repositories.collections.fetchCollections().isEmpty)
        #expect(try repositories.games.fetchGame(id: fixture.game.id) != nil)
        #expect(try database.writer.read { db in try Row.fetchAll(db, sql: "PRAGMA foreign_key_check") }.isEmpty)
        try repositories.collections.insertCollection(collection("Hacks", [fixture.game.id]))
        #expect(try repositories.collections.fetchCollections().map(\.gameIDs) == [[fixture.game.id]])
    }

    @Test("names, dates and Games survive reopening, and deleting a collection keeps its Games")
    func saveAndReload() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("library.sqlite")
        let database = try AppDatabase(url: url)
        try database.migrate()
        let repositories = database.makeRepositories()
        let first = try insertGame("First", into: repositories.games)
        let second = try insertGame("Second", into: repositories.games)
        var hacks = collection("Hacks", [first.id])
        let empty = collection("Empty", [])
        try repositories.collections.insertCollection(hacks)
        try repositories.collections.insertCollection(empty)
        try repositories.collections.addGames([first.id, second.id], to: hacks.id)
        let later = now.addingTimeInterval(5)
        try repositories.collections.renameCollection(id: hacks.id, name: "ROM hacks", at: later)
        hacks.name = "ROM hacks"
        hacks.modifiedAt = later
        hacks.setGames([first.id, second.id])

        let reopened = try AppDatabase(url: url)
        try reopened.migrate()
        let reloaded = reopened.makeRepositories()
        #expect(try reloaded.collections.fetchCollections() == [empty, hacks])
        try reloaded.collections.removeGames([first.id], from: hacks.id)
        #expect(try reloaded.collections.fetchCollections().last?.gameIDs == [second.id])
        try reloaded.collections.deleteCollection(id: hacks.id)
        #expect(try reloaded.collections.fetchCollections() == [empty])
        #expect(try reloaded.games.fetchGames().count == 2)
        #expect(try memberships(in: reopened) == 0)
    }

    @Test("a Game in Recently Deleted leaves its collections, returns when restored and goes when purged")
    func deletionKeepsMemberships() throws {
        let database = try AppDatabase.inMemory()
        try database.migrate()
        let repositories = database.makeRepositories()
        let fixture = try Fixture.create(in: repositories)
        let other = try insertGame("Other", into: repositories.games)
        let hacks = collection("Hacks", [fixture.game.id, other.id])
        try repositories.collections.insertCollection(hacks)
        let deleted = LibraryDeletion(
            id: UUID(), kind: .game, title: fixture.game.primaryTitle, gameID: fixture.game.id, deletedAt: now,
            records: LibraryRecordSet(gameIDs: [fixture.game.id], buildIDs: [fixture.build.id, fixture.patchedBuild.id],
                saveProfileIDs: [fixture.profile.id], saveStateIDs: [fixture.state.id])
        )
        try repositories.deletions.insertDeletion(deleted)
        #expect(try repositories.collections.fetchCollections().map(\.gameIDs) == [[other.id]])
        #expect(throws: BuildOperationError.gameNotFound(fixture.game.id)) {
            try repositories.collections.addGames([fixture.game.id], to: hacks.id)
        }
        // A merge restore writes only live Games, and must leave the hidden membership alone.
        _ = try repositories.backup.commitSnapshot(replacingLibrary: false) { snapshot in
            #expect(snapshot.collections.map(\.gameIDs) == [[other.id]])
            return (snapshot, RestoreReport(restoredAt: now, added: 0, skipped: 0, resolutions: [], missingROMs: [], notCarriedOver: []), true)
        }
        try repositories.deletions.restoreDeletion(id: deleted.id)
        #expect(try repositories.collections.fetchCollections() == [hacks])

        try repositories.deletions.insertDeletion(deleted)
        _ = try repositories.deletions.purgeDeletion(id: deleted.id, at: now)
        #expect(try memberships(in: database) == 1)
    }

    @Test("an unknown Game or collection saves nothing")
    func unknownRecordsSaveNothing() throws {
        let database = try AppDatabase.inMemory()
        try database.migrate()
        let repositories = database.makeRepositories()
        let game = try insertGame("Game", into: repositories.games)
        let unknown = UUID()
        #expect(throws: BuildOperationError.gameNotFound(unknown)) {
            try repositories.collections.insertCollection(collection("Hacks", [game.id, unknown]))
        }
        #expect(throws: GameCollectionError.collectionNotFound(unknown)) {
            try repositories.collections.addGames([game.id], to: unknown)
        }
        #expect(throws: GameCollectionError.collectionNotFound(unknown)) {
            try repositories.collections.renameCollection(id: unknown, name: "New", at: now)
        }
        #expect(try repositories.collections.fetchCollections().isEmpty)
        #expect(try memberships(in: database) == 0)
    }

    @Test("moving memberships keeps the survivor in each collection once")
    func moveMemberships() throws {
        let database = try AppDatabase.inMemory()
        try database.migrate()
        let repositories = database.makeRepositories()
        let source = try insertGame("Source", into: repositories.games)
        let target = try insertGame("Target", into: repositories.games)
        try repositories.collections.insertCollection(collection("A", [source.id]))
        try repositories.collections.insertCollection(collection("B", [source.id, target.id]))
        try repositories.collections.insertCollection(collection("C", []))
        try repositories.collections.moveMemberships(from: source.id, to: target.id)
        #expect(try repositories.collections.fetchCollections().map(\.gameIDs) == [[target.id], [target.id], []])
    }

    private func collection(_ name: String, _ gameIDs: [UUID]) -> GameCollection {
        GameCollection(id: UUID(), name: name, gameIDs: gameIDs, createdAt: now, modifiedAt: now)
    }

    private func insertGame(_ title: String, into games: GRDBGameRepository) throws -> Game {
        let game = Game(id: UUID(), primaryTitle: title, systemFamily: "gameBoy", createdAt: now, modifiedAt: now)
        try games.insertGame(game)
        return game
    }

    private func memberships(in database: AppDatabase) throws -> Int? {
        try database.writer.read { db in try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM game_collection_members") }
    }
}
