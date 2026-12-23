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

    /// Why a collection can't have this name: it's blank, or another collection has it. Nil when it
    /// can. `collectionID` is the collection being renamed, which may keep its own name.
    public static func nameError(
        _ name: String, for collectionID: UUID?, among collections: [GameCollection]
    ) -> GameCollectionError? {
        let trimmed = Self.trimmed(name)
        guard !trimmed.isEmpty else { return .invalidName }
        return collections.first { $0.id != collectionID && $0.isNamed(trimmed) }.map { .nameTaken($0.name) }
    }

    /// The name without surrounding spaces, once it's one the collection can have.
    private func availableName(_ name: String, for collectionID: UUID?) throws -> String {
        if let error = Self.nameError(name, for: collectionID, among: try collections.fetchCollections()) { throw error }
        return Self.trimmed(name)
    }

    private static func trimmed(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
