import EmulatorDomain
import Foundation

public enum GameTagError: LocalizedError, Equatable {
    case invalidName
    case nameTaken(String)

    public var errorDescription: String? {
        switch self {
        case .invalidName: "A tag name can't be blank."
        case .nameTaken(let name): "You already have a tag named \(name)."
        }
    }
}

public struct GameTagOperations: Sendable {
    private let games: any GameRepository
    private let transactions: any LibraryTransactionRunner
    private let now: @Sendable () -> Date

    public init(
        games: any GameRepository,
        transactions: any LibraryTransactionRunner = PassthroughTransactionRunner(),
        now: @escaping @Sendable () -> Date = Date.init
    ) {
        self.games = games
        self.transactions = transactions
        self.now = now
    }

    /// Tags the Games, all or none, in the spelling the library already uses for the tag.
    public func add(_ name: String, to gameIDs: Set<UUID>) throws {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw GameTagError.invalidName }
        try transactions.run { [games] in
            let tag = GameTag.all(in: try games.fetchGames()).first { $0.id == GameTag.key(trimmed) }?.name ?? trimmed
            try update(gameIDs) { $0.addTags([tag]) }
        }
    }

    public func remove(_ name: String, from gameIDs: Set<UUID>) throws {
        try transactions.run { try update(gameIDs) { $0.removeTag(name) } }
    }

    /// Renames the tag on every Game that has it.
    public func rename(_ name: String, to newName: String) throws {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw GameTagError.invalidName }
        try transactions.run { [games] in
            let tags = GameTag.all(in: try games.fetchGames())
            if let taken = tags.first(where: { $0.id == GameTag.key(trimmed) && $0.id != GameTag.key(name) }) {
                throw GameTagError.nameTaken(taken.name)
            }
            guard let tag = tags.first(where: { $0.id == GameTag.key(name) }) else { return }
            try update(Set(tag.gameIDs)) {
                $0.removeTag(name)
                $0.addTags([trimmed])
            }
        }
    }

    /// Takes the tag off every Game that has it.
    public func delete(_ name: String) throws {
        try transactions.run { [games] in
            let tag = GameTag.all(in: try games.fetchGames()).first { $0.id == GameTag.key(name) }
            try update(Set(tag?.gameIDs ?? [])) { $0.removeTag(name) }
        }
    }

    private func update(_ gameIDs: Set<UUID>, _ change: (inout Game) -> Void) throws {
        for id in gameIDs {
            guard var game = try games.fetchGame(id: id) else { throw BuildOperationError.gameNotFound(id) }
            let tags = game.tags
            change(&game)
            guard game.tags != tags else { continue }
            game.modifiedAt = now()
            try games.updateGame(game)
        }
    }
}
