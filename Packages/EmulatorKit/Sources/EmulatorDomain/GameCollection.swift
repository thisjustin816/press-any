import Foundation

/// A group of Games the player named. A Game can be in any number of them, and a collection can
/// hold none.
public struct GameCollection: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public var name: String
    /// The live Games in it, ordered by ID. A collection has no order of its own; the library's
    /// Sort By orders its Games.
    public private(set) var gameIDs: [UUID]
    public let createdAt: Date
    public var modifiedAt: Date

    public init(id: UUID, name: String, gameIDs: some Sequence<UUID> = [], createdAt: Date, modifiedAt: Date) {
        self.id = id
        self.name = name
        self.gameIDs = Self.ordered(gameIDs)
        self.createdAt = createdAt
        self.modifiedAt = modifiedAt
    }

    /// Whether the player would read the two names as the same one.
    public func isNamed(_ other: String) -> Bool {
        name.localizedCaseInsensitiveCompare(other) == .orderedSame
    }

    public static func nameOrder(_ left: GameCollection, _ right: GameCollection) -> Bool {
        let order = left.name.localizedStandardCompare(right.name)
        return order == .orderedSame ? left.id.uuidString < right.id.uuidString : order == .orderedAscending
    }

    public mutating func setGames(_ ids: some Sequence<UUID>) {
        gameIDs = Self.ordered(ids)
    }

    private static func ordered(_ ids: some Sequence<UUID>) -> [UUID] {
        Set(ids).sorted { $0.uuidString < $1.uuidString }
    }
}
