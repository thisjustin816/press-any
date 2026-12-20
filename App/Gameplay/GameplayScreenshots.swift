import EmulatorApplication
import EmulatorDomain
import Foundation
import QuickPlay

/// Where a screenshot taken in a game is kept: the Game's Captures in library play, or the Quick
/// Play session, which moves it to Captures on Add to Library.
struct GameplayScreenshots: Sendable {
    /// Shown under Share Screenshot in the game menu.
    let keptWhere: String
    private let save: @Sendable (Data, UUID) throws -> Void

    /// Keeps `png` under a new ID.
    func keep(_ png: Data) throws {
        try save(png, UUID())
    }

    static func library(captures: ScreenshotCaptures, context: LaunchContext) -> GameplayScreenshots {
        GameplayScreenshots(keptWhere: "Kept in the Game’s Captures") { png, id in
            _ = try captures.save(png: png, id: id, gameID: context.gameID, buildID: context.buildID, saveProfileID: context.saveProfileID)
        }
    }

    static func quickPlay(session: QuickPlaySession, files: any AssetStore) -> GameplayScreenshots {
        let screenshots = QuickPlayScreenshots(session: session, files: files)
        return GameplayScreenshots(keptWhere: "Kept with this Quick Play") { png, id in
            try screenshots.save(png: png, id: id)
        }
    }
}
