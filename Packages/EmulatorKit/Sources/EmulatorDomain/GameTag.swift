import Foundation

/// A short label the player gave some Games. It lasts as long as a Game has it.
public struct GameTag: Identifiable, Equatable, Sendable {
    public let name: String
    /// Ordered by ID.
    public let gameIDs: [UUID]

    public init(name: String, gameIDs: [UUID]) {
        self.name = name
        self.gameIDs = gameIDs.sorted { $0.uuidString < $1.uuidString }
    }

    /// The same for every spelling the player would read as one tag.
    public var id: String { Self.key(name) }

    public static func key(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    /// Every tag these Games have, in name order.
    public static func all(in games: [Game]) -> [GameTag] {
        var names: [String: String] = [:]
        var members: [String: [UUID]] = [:]
        for game in games {
            for tag in game.tags {
                let key = key(tag)
                // Restored Games can spell a tag their own way, so one spelling stands for it.
                names[key] = names[key].map { min($0, tag) } ?? tag
                members[key, default: []].append(game.id)
            }
        }
        return names.map { key, name in GameTag(name: name, gameIDs: members[key] ?? []) }.sorted(by: nameOrder)
    }

    /// Trims the names, leaves out blank and repeated ones, and puts the rest in name order.
    static func cleaned(_ names: [String]) -> [String] {
        var seen: Set<String> = []
        return names.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && seen.insert(key($0)).inserted }
            .sorted(by: isOrderedBefore)
    }

    public static func nameOrder(_ left: GameTag, _ right: GameTag) -> Bool { isOrderedBefore(left.name, right.name) }

    private static func isOrderedBefore(_ left: String, _ right: String) -> Bool {
        let order = left.localizedStandardCompare(right)
        return order == .orderedSame ? left < right : order == .orderedAscending
    }
}
