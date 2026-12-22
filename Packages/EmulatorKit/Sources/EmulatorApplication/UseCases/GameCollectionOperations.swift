import EmulatorDomain
import Foundation

public enum GameCollectionError: LocalizedError, Equatable {
    case invalidName
    case nameTaken(String)
    case collectionNotFound(UUID)

    public var errorDescription: String? {
        switch self {
        case .invalidName: "A collection name can't be blank."
        case .nameTaken(let name): "You already have a collection named \(name)."
        case .collectionNotFound: "That collection is no longer in the library."
        }
    }
}

public struct GameCollectionOperations: Sendable {
    private let collections: any GameCollectionRepository
    private let transactions: any LibraryTransactionRunner
    private let now: @Sendable () -> Date
    private let makeID: @Sendable () -> UUID

    public init(
        collections: any GameCollectionRepository,
        transactions: any LibraryTransactionRunner = PassthroughTransactionRunner(),
        now: @escaping @Sendable () -> Date = Date.init,
        makeID: @escaping @Sendable () -> UUID = UUID.init
    ) {
        self.collections = collections
        self.transactions = transactions
        self.now = now
        self.makeID = makeID
    }

    /// In name order.
    public func fetchAll() throws -> [GameCollection] {
        try collections.fetchCollections()
    }

    /// Creates a collection holding these Games, all or none.
    @discardableResult
    public func create(name: String, gameIDs: Set<UUID> = []) throws -> GameCollection {
        try transactions.run { [collections, now, makeID] in
            let timestamp = now()
            let collection = GameCollection(id: makeID(), name: try availableName(name, for: nil),
                gameIDs: gameIDs, createdAt: timestamp, modifiedAt: timestamp)
            try collections.insertCollection(collection)
            return collection
        }
    }

    public func rename(collectionID: UUID, to name: String) throws {
        try transactions.run { [collections, now] in
            try collections.renameCollection(id: collectionID, name: availableName(name, for: collectionID), at: now())
        }
    }

    /// Deletes the collection and leaves its Games in the library.
    public func delete(collectionID: UUID) throws {
        try collections.deleteCollection(id: collectionID)
    }

    /// Games already in the collection stay in it.
    public func add(_ gameIDs: Set<UUID>, to collectionID: UUID) throws {
        try transactions.run { [collections] in try collections.addGames(gameIDs, to: collectionID) }
    }

    public func remove(_ gameIDs: Set<UUID>, from collectionID: UUID) throws {
        try transactions.run { [collections] in try collections.removeGames(gameIDs, from: collectionID) }
    }

    public func setMembership(of gameID: UUID, in collectionID: UUID, _ isMember: Bool) throws {
        if isMember {
            try add([gameID], to: collectionID)
        } else {
            try remove([gameID], from: collectionID)
        }
    }

    /// The name without surrounding spaces, once it isn't blank and no other collection has it.
    private func availableName(_ name: String, for collectionID: UUID?) throws -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw GameCollectionError.invalidName }
        if let taken = try collections.fetchCollections().first(where: { $0.id != collectionID && $0.isNamed(trimmed) }) {
            throw GameCollectionError.nameTaken(taken.name)
        }
        return trimmed
    }
}
