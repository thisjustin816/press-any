import EmulatorApplication
import EmulatorDomain
import EmulatorKitTestSupport
import Foundation
import Testing

@Suite("Tags")
struct GameTagOperationsTests {
    private let date = Date(timeIntervalSince1970: 1_700_000_000)

    @Test func aGameKeepsOneSpellingOfEachTagInNameOrder() throws {
        let first = makeGame("First"), second = makeGame("Second")
        let games = InMemoryGameRepository([first, second])
        let operations = makeOperations(games)
        try operations.add(" Zelda-like ", to: [first.id])
        try operations.add("Part 10", to: [first.id])
        try operations.add("part 2", to: [first.id])
        try operations.add("zelda-LIKE", to: [first.id, second.id])
        #expect(try tags(first, games) == ["part 2", "Part 10", "Zelda-like"])
        #expect(try tags(second, games) == ["Zelda-like"], "a tag is spelled as the library already spells it")
        #expect(try GameTag.all(in: games.fetchGames()).map(\.gameIDs.count) == [1, 1, 2])
        #expect(throws: GameTagError.invalidName) { try operations.add(" \n", to: [first.id]) }
        let unknown = UUID()
        #expect(throws: BuildOperationError.gameNotFound(unknown)) { try operations.add("RPG", to: [unknown]) }
    }

    @Test func aTagLastsAsLongAsAGameHasIt() throws {
        let first = makeGame("First"), second = makeGame("Second")
        let games = InMemoryGameRepository([first, second])
        let operations = makeOperations(games)
        try operations.add("RPG", to: [first.id, second.id])
        try operations.remove("rpg", from: [first.id])
        #expect(try GameTag.all(in: games.fetchGames()).map(\.gameIDs) == [[second.id]])
        try operations.delete("RPG")
        #expect(try GameTag.all(in: games.fetchGames()).isEmpty)
    }

    @Test func renamingReachesEveryGameAndRefusesAnotherTagsName() throws {
        let first = makeGame("First"), second = makeGame("Second")
        let games = InMemoryGameRepository([first, second])
        let operations = makeOperations(games)
        try operations.add("Platfomer", to: [first.id, second.id])
        try operations.add("RPG", to: [second.id])
        #expect(throws: GameTagError.nameTaken("RPG")) { try operations.rename("Platfomer", to: "rpg ") }
        #expect(throws: GameTagError.invalidName) { try operations.rename("RPG", to: "") }
        try operations.rename("Platfomer", to: "Platformer")
        try operations.rename("RPG", to: "Rpg")
        #expect(try tags(first, games) == ["Platformer"])
        #expect(try tags(second, games) == ["Platformer", "Rpg"])
    }

    @Test func onlyAGameWhoseTagsChangeCountsAsChanged() throws {
        let first = makeGame("First"), second = makeGame("Second")
        let games = InMemoryGameRepository([first, second])
        try makeOperations(games, now: date + 1).add("RPG", to: [first.id])
        try makeOperations(games, now: date + 2).add("RPG", to: [first.id, second.id])
        #expect(try games.fetchGame(id: first.id)?.modifiedAt == date + 1)
        #expect(try games.fetchGame(id: second.id)?.modifiedAt == date + 2)
    }

    @Test func searchFindsAGameByItsTag() throws {
        var game = makeGame("First")
        game.addTags(["Pokémon-like"])
        #expect(game.matchesSearch("pokemon"))
        #expect(!game.matchesSearch("racing"))
    }

    private func tags(_ game: Game, _ games: InMemoryGameRepository) throws -> [String] {
        try games.fetchGame(id: game.id)?.tags ?? []
    }

    private func makeOperations(_ games: InMemoryGameRepository, now: Date? = nil) -> GameTagOperations {
        GameTagOperations(games: games, now: { now ?? date })
    }

    private func makeGame(_ title: String) -> Game {
        Game(id: UUID(), primaryTitle: title, systemFamily: "gameBoy", createdAt: date, modifiedAt: date)
    }
}
