import EmulatorDomain
import Foundation

/// Gives the Game's preferred save to one a Build was just given, when that Build is the Game's
/// preferred Build, since that is the Build Play launches. Every other Build that was playing the
/// Game's preferred save is pinned to the save it had, so none is handed a save it may not read.
/// For any other Build, nothing changes: the save stays that Build's own.
public struct MakeSaveGamePreferred: Sendable {
    private let games: any GameRepository
    private let builds: any BuildRepository
    private let now: @Sendable () -> Date

    public init(games: any GameRepository, builds: any BuildRepository, now: @escaping @Sendable () -> Date = Date.init) {
        self.games = games
        self.builds = builds
        self.now = now
    }

    public func execute(profileID: UUID, playedBy build: Build) throws {
        guard var game = try games.fetchGame(id: build.gameID),
              game.preferredBuildID == build.id, game.preferredSaveProfileID != profileID
        else { return }
        let timestamp = now()
        if let previous = game.preferredSaveProfileID {
            for var other in try builds.fetchBuilds(gameID: build.gameID)
            where other.id != build.id && other.preferredSaveProfileID == nil {
                other.preferredSaveProfileID = previous
                other.modifiedAt = timestamp
                try builds.updateBuildMetadata(other)
            }
        }
        game.preferredSaveProfileID = profileID
        game.modifiedAt = timestamp
        try games.updateGame(game)
    }
}
