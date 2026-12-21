import EmulatorApplication
import EmulatorDomain
import Foundation
import GRDB

public final class GRDBGameCollectionRepository: GameCollectionRepository, GRDBRepositoryBacking, @unchecked Sendable {
    let writer: any DatabaseWriter

    init(writer: any DatabaseWriter) {
        self.writer = writer
    }

    public func fetchCollections() throws -> [GameCollection] {
        try read { db in
            let rows = try Row.fetchAll(db, sql: """
                SELECT member.collection_id, member.game_id FROM game_collection_members member
                JOIN games game ON game.id = member.game_id
                WHERE game.deletion_id IS NULL
                """)
            var members: [String: [UUID]] = [:]
            for row in rows {
                members[row["collection_id"], default: []].append(try PersistenceCodec.uuid(row["game_id"] as String))
            }
            return try Row.fetchAll(db, sql: "SELECT * FROM game_collections").map { row in
                let id: String = row["id"]
                return GameCollection(id: try PersistenceCodec.uuid(id), name: row["name"], gameIDs: members[id] ?? [],
                    createdAt: try PersistenceCodec.date(row["created_at"] as String),
                    modifiedAt: try PersistenceCodec.date(row["modified_at"] as String))
            }.sorted(by: GameCollection.nameOrder)
        }
    }

    public func insertCollection(_ collection: GameCollection) throws {
        try write { db in
            try Self.save(collection, db: db)
            try Self.addGames(collection.gameIDs, to: collection.id, db: db)
        }
    }

    public func renameCollection(id: UUID, name: String, at date: Date) throws {
        try write { db in
            try db.execute(sql: "UPDATE game_collections SET name = ?, modified_at = ? WHERE id = ?",
                arguments: [name, PersistenceCodec.date(date), PersistenceCodec.uuid(id)])
            guard db.changesCount == 1 else { throw GameCollectionError.collectionNotFound(id) }
        }
    }

    public func deleteCollection(id: UUID) throws {
        try write { db in
            try db.execute(sql: "DELETE FROM game_collections WHERE id = ?", arguments: [PersistenceCodec.uuid(id)])
        }
    }

    public func addGames(_ gameIDs: Set<UUID>, to collectionID: UUID) throws {
        try write { db in
            guard try Bool.fetchOne(db, sql: "SELECT 1 FROM game_collections WHERE id = ?",
                arguments: [PersistenceCodec.uuid(collectionID)]) == true else {
                throw GameCollectionError.collectionNotFound(collectionID)
            }
            try Self.addGames(gameIDs, to: collectionID, db: db)
        }
    }

    public func removeGames(_ gameIDs: Set<UUID>, from collectionID: UUID) throws {
        try write { db in
            for id in gameIDs {
                try db.execute(sql: "DELETE FROM game_collection_members WHERE collection_id = ? AND game_id = ?",
                    arguments: [PersistenceCodec.uuid(collectionID), PersistenceCodec.uuid(id)])
            }
        }
    }

    public func moveMemberships(from sourceGameID: UUID, to targetGameID: UUID) throws {
        try write { db in
            let source = PersistenceCodec.uuid(sourceGameID)
            try db.execute(sql: """
                INSERT OR IGNORE INTO game_collection_members (collection_id, game_id)
                SELECT collection_id, ? FROM game_collection_members WHERE game_id = ?
                """, arguments: [PersistenceCodec.uuid(targetGameID), source])
            try db.execute(sql: "DELETE FROM game_collection_members WHERE game_id = ?", arguments: [source])
        }
    }

    /// Writes the collection's own row, inserting or replacing its name and dates, and leaves its
    /// Games alone.
    static func save(_ collection: GameCollection, db: Database) throws {
        try db.execute(sql: """
            INSERT INTO game_collections (id, name, created_at, modified_at) VALUES (?, ?, ?, ?)
            ON CONFLICT(id) DO UPDATE SET name = excluded.name, created_at = excluded.created_at,
                modified_at = excluded.modified_at
            """, arguments: [PersistenceCodec.uuid(collection.id), collection.name,
                PersistenceCodec.date(collection.createdAt), PersistenceCodec.date(collection.modifiedAt)])
    }

    static func addGames(_ gameIDs: some Sequence<UUID>, to collectionID: UUID, db: Database) throws {
        for id in gameIDs {
            guard try Bool.fetchOne(db, sql: "SELECT 1 FROM games WHERE id = ? AND deletion_id IS NULL",
                arguments: [PersistenceCodec.uuid(id)]) == true else { throw BuildOperationError.gameNotFound(id) }
            try db.execute(sql: "INSERT OR IGNORE INTO game_collection_members (collection_id, game_id) VALUES (?, ?)",
                arguments: [PersistenceCodec.uuid(collectionID), PersistenceCodec.uuid(id)])
        }
    }
}
