import EmulatorApplication
import EmulatorDomain
import EmulationSession
import Foundation

/// How a library launch begins: as Resume Games says, or from the game's save, with the place the
/// player left off kept for later, or from a state the player chose.
enum LaunchStart: Equatable {
    case resumeGames
    case startOver
    case state(ChosenState)

    var chosenState: ChosenState? {
        if case .state(let chosen) = self { return chosen }
        return nil
    }
}

/// A save state to open a game with.
struct ChosenState: Equatable {
    let state: SaveState
    /// The player was told that the state is older than the save.
    var replacesNewerSave = false
}

/// What the app asks before a state older than the game's save is loaded.
enum OlderStateQuestion {
    static let title = "Load an Older State?"
    static let message = "This state is older than the game’s save, so loading it takes the save back to then. The current save is kept as a copy named “before loading state”."
    static let load = "Load State"
}

struct RiskyLaunch {
    let context: LaunchContext
    let assessment: SaveCompatibilityAssessment
    let profileName: String
    /// The save is itself a copy kept before switching Builds, which isn't copied again.
    var profileIsBuildSwitchCopy = false
    var start: LaunchStart = .resumeGames
    /// Both Builds have a GB Studio globals map and this Build can't read the save as it is, so
    /// Migrate a Copy is the way forward: a copy, a shared save or the save as it stands would all
    /// start the game with no progress.
    var canMigrate = false
    /// Builds with no GB Studio globals map, when attaching one would let this save migrate.
    var buildsMissingMaps: [String] = []

    var canDeclareCompatibility: Bool {
        assessment.writtenBy?.gameID == context.gameID
    }

    var message: String {
        if start.chosenState != nil {
            return "“\(profileName)” was last saved by \(assessment.writtenBy?.displayName ?? "another Build"). If the state can’t load or you undo the load, the game may use this save. Cancel to keep it closed."
        }
        if canMigrate {
            return [
                "“\(profileName)” was last saved by \(assessment.writtenBy?.displayName ?? "another Build").",
                "A GB Studio build only reads saves it wrote itself, so this Build can’t read it as it is. \(assessment.writtenBy?.displayName ?? "That Build") still plays “\(profileName)” as it is, so you can go back to it any time.",
                "Migrate a Copy moves your saved variables into this Build by name. If this Build saves when it starts, that happens right away. If not, play until it saves, which depends on the game, and you’ll be told when your progress can move over. Your original save isn’t changed.",
            ].joined(separator: "\n")
        }
        var lines = ["“\(profileName)” was last saved by \(assessment.writtenBy?.displayName ?? "another Build")."]
        for risk in assessment.risks {
            switch risk {
            case .declaredNonShare:
                lines.append("These Builds are declared not to share saves.")
            case .differentRegionOrLanguage(let writtenRegion, let playingRegion, let writtenLanguage, let playingLanguage):
                lines.append("This save was last written by the \(writtenRegion) release. This Build is the \(playingRegion) release.")
                if let writtenLanguage, let playingLanguage, writtenLanguage != playingLanguage {
                    lines.append("The save's language is \(writtenLanguage); this Build's is \(playingLanguage).")
                }
            case .olderVersion(let writtenVersion, let playingVersion):
                lines.append("This Build is version \(playingVersion), older than the version \(writtenVersion) that last saved. An older version may not read a newer save.")
            case .gbStudio:
                lines.append("A GB Studio game can lay out its saved data differently from one Build to the next, even with the same GB Studio version.")
            case .differentTools(let writtenWith, let playingWith):
                lines.append("That Build was made with \(Self.list(writtenWith)); this one with \(Self.list(playingWith)).")
            case .differentSaveHardware:
                lines.append("The two Builds declare different save hardware in their cartridge headers.")
            }
        }
        if !buildsMissingMaps.isEmpty {
            lines.append("This Build can’t read the save as it is, but your progress can carry over. Attach the game’s variables file (game_globals.i) to \(Self.list(buildsMissingMaps)) with Attach Variable Map, in the Build’s menu under ROM and Patches, then launch again.")
        }
        if profileIsBuildSwitchCopy {
            lines.append("A copy keeps the original save safe.")
        } else {
            lines.append("A copy keeps the original save safe. Using “\(profileName)” here first keeps its current save as “\(profileName)\(SafetyCopyKind.beforeSwitchingBuilds.nameSuffix)”.")
        }
        return lines.joined(separator: "\n")
    }

    private static func list(_ tools: [String]) -> String {
        tools.isEmpty ? "unrecognized tools" : tools.formatted(.list(type: .and))
    }
}
