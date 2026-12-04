import EmulatorApplication
import EmulatorDomain
import EmulationSession
import Foundation

/// How a library launch begins: as Resume Games says, or from the game's save, with the place the
/// player left off kept for later.
enum LaunchStart {
    case resumeGames
    case startOver
}

struct RiskyLaunch {
    let context: LaunchContext
    let assessment: SaveCompatibilityAssessment
    let profileName: String
    var start: LaunchStart = .resumeGames
    /// Both Builds have a GB Studio globals map, so Migrate a Copy can carry named variables over.
    var canMigrate = false

    var canDeclareCompatibility: Bool {
        assessment.writtenBy?.gameID == context.gameID
    }

    var message: String {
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
        if canMigrate {
            lines.append("Migrate a Copy moves your saved variables into this Build by name, so progress carries over. This Build hasn’t saved yet: play until it does, usually after leaving a scene, then close the game, and your progress moves over then. Your original save isn’t changed.")
        }
        if profileName.hasSuffix(BackUpSaveBeforeBuildSwitch.suffix) {
            lines.append("A copy keeps the original save safe.")
        } else {
            lines.append("A copy keeps the original save safe. Using “\(profileName)” here first keeps its current save as “\(profileName)\(BackUpSaveBeforeBuildSwitch.suffix)”.")
        }
        return lines.joined(separator: "\n")
    }

    private static func list(_ tools: [String]) -> String {
        tools.isEmpty ? "unrecognized tools" : tools.formatted(.list(type: .and))
    }
}
