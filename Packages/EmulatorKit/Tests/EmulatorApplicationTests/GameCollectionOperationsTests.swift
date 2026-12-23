import EmulatorApplication
import EmulatorDomain
import EmulatorKitTestSupport
import Foundation
import Testing

@Suite("Collections")
struct GameCollectionOperationsTests {
    private let date = Date(timeIntervalSince1970: 1_700_000_000)

    @Test func createsWithATrimmedNameAndListsByName() throws {
        let game = makeGame("Game")
        let operations = makeOperations([game])
        let second = try operations.create(name: "  Part 10 ", gameIDs: [game.id])
        let first = try operations.create(name: "part 2")
        #expect(second.name == "Part 10")
        #expect(try operations.fetchAll().map(\.id) == [first.id, second.id])
        #expect(try operations.fetchAll().map(\.gameIDs) == [[], [game.id]])
    }

    @Test func refusesBlankAndRepeatedNames() throws {
        let operations = makeOperations([])
        let hacks = try operations.create(name: "Hacks")
        let other = try operations.create(name: "Other")
        #expect(throws: GameCollectionError.invalidName) { try operations.create(name: " \n") }
        #expect(throws: GameCollectionError.nameTaken("Hacks")) { try operations.create(name: "hacks") }
        #expect(throws: GameCollectionError.nameTaken("Hacks")) { try operations.rename(collectionID: other.id, to: "HACKS ") }
        #expect(throws: GameCollectionError.invalidName) { try operations.rename(collectionID: hacks.id, to: "") }
        // Changing only a name's case is still a rename.
        try operations.rename(collectionID: hacks.id, to: "HACKS")
        #expect(try operations.fetchAll().map(\.name) == ["HACKS", "Other"])
        let missing = UUID()
        #expect(throws: GameCollectionError.collectionNotFound(missing)) { try operations.rename(collectionID: missing, to: "New") }
    }

    @Test func explainsWhyANameCannotBeUsed() throws {
        let operations = makeOperations([])
        let hacks = try operations.create(name: "Hacks")
        let all = try operations.fetchAll()
        #expect(GameCollectionOperations.nameError("", for: nil, among: all) == .invalidName)
        #expect(GameCollectionOperations.nameError(" hacks ", for: nil, among: all) == .nameTaken("Hacks"))
        #expect(GameCollectionOperations.nameError("HACKS", for: hacks.id, among: all) == nil)
        #expect(GameCollectionOperations.nameError("Hacks 2", for: nil, among: all) == nil)
    }

    @Test func aGameJoinsSeveralCollectionsAndLeavesOne() throws {
        let first = makeGame("First"), second = makeGame("Second")
        let operations = makeOperations([first, second])
        let hacks = try operations.create(name: "Hacks", gameIDs: [first.id])
        let playing = try operations.create(name: "In progress")
        try operations.add([first.id, second.id], to: hacks.id)
        try operations.add([first.id], to: playing.id)
        try operations.remove([first.id], from: hacks.id)
        #expect(try operations.fetchAll().map(\.gameIDs) == [[second.id], [first.id]])
        let unknown = UUID()
        #expect(throws: BuildOperationError.gameNotFound(unknown)) { try operations.add([unknown], to: hacks.id) }
        #expect(throws: GameCollectionError.collectionNotFound(unknown)) { try operations.add([first.id], to: unknown) }
        try operations.delete(collectionID: hacks.id)
        #expect(try operations.fetchAll().map(\.id) == [playing.id])
    }

    private func makeOperations(_ games: [Game]) -> GameCollectionOperations {
        GameCollectionOperations(collections: InMemoryGameCollectionRepository(games: InMemoryGameRepository(games)))
    }

    private func makeGame(_ title: String) -> Game {
        Game(id: UUID(), primaryTitle: title, systemFamily: "gameBoy", createdAt: date, modifiedAt: date)
    }
}
