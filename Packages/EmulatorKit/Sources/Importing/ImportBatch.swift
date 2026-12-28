import EmulatorDomain
import Foundation

/// One ROM of several picked together, as the import list compares it with the others.
public struct ImportBatchROM: Equatable, Sendable {
    public let id: UUID
    public let sha256: String
    public let system: GameSystem
    /// The No-Intro family of a known dump, which names a game exactly.
    public let familyKey: String?
    public let title: String
    /// Whether it would become a new Game on its own. A ROM that joins a Game in the library, or is
    /// already there, needs nothing from the others.
    public let startsNewGame: Bool
    /// The player asked for this ROM to be a Game of its own.
    public let staysSeparate: Bool

    public init(id: UUID, sha256: String, system: GameSystem, familyKey: String?, title: String,
                startsNewGame: Bool, staysSeparate: Bool = false) {
        self.id = id
        self.sha256 = sha256
        self.system = system
        self.familyKey = familyKey
        self.title = title
        self.startsNewGame = startsNewGame
        self.staysSeparate = staysSeparate
    }

    public init(id: UUID, analysis: ROMImportAnalysis, title: String, startsNewGame: Bool, staysSeparate: Bool = false) {
        self.init(
            id: id, sha256: analysis.sha256, system: analysis.header.system,
            familyKey: analysis.knownDump.map { $0.parent ?? $0.name }, title: title,
            startsNewGame: startsNewGame, staysSeparate: staysSeparate
        )
    }
}

/// How several ROMs picked together relate. Each is analyzed against the library before any of them
/// is in it, so two versions of one game would otherwise make two Games.
public enum ImportBatch {
    public enum Role: Equatable, Sendable {
        case onItsOwn
        /// The same bytes as an earlier ROM in the list, so there is nothing more to import.
        case sameFile(as: UUID)
        /// Another Build of the Game an earlier ROM in the list makes.
        case build(of: UUID)
    }

    /// A ROM joins the first one before it that makes a Game of the same family, or of the same
    /// distinctive title when No-Intro doesn't tell the two apart.
    public static func roles(of roms: [ImportBatchROM]) -> [UUID: Role] {
        var roles: [UUID: Role] = [:]
        var firstWithBytes: [String: UUID] = [:]
        var leaders: [ImportBatchROM] = []
        for rom in roms {
            if let first = firstWithBytes[rom.sha256] {
                roles[rom.id] = .sameFile(as: first)
                continue
            }
            firstWithBytes[rom.sha256] = rom.id
            guard rom.startsNewGame else {
                roles[rom.id] = .onItsOwn
                continue
            }
            if !rom.staysSeparate, let leader = leaders.first(where: { isSameGame($0, rom) }) {
                roles[rom.id] = .build(of: leader.id)
            } else {
                roles[rom.id] = .onItsOwn
                leaders.append(rom)
            }
        }
        return roles
    }

    /// The ROM each save was named after, the way emulators name one. A name two ROMs share, or two
    /// saves share, is left for the player.
    public static func ownerIDs(ofSaves saves: [(id: UUID, filename: String)],
                                among roms: [(id: UUID, filename: String)]) -> [UUID: UUID] {
        let romsByName = Dictionary(grouping: roms) { baseName($0.filename) }
        let savesByName = Dictionary(grouping: saves) { baseName($0.filename) }
        var owners: [UUID: UUID] = [:]
        for (name, named) in savesByName {
            guard named.count == 1, let owner = romsByName[name], owner.count == 1 else { continue }
            owners[named[0].id] = owner[0].id
        }
        return owners
    }

    private static func isSameGame(_ first: ImportBatchROM, _ second: ImportBatchROM) -> Bool {
        guard (first.system == .gameBoyAdvance) == (second.system == .gameBoyAdvance) else { return false }
        if let family = first.familyKey, let other = second.familyKey { return family == other }
        return DevelopmentBuildMatcher.isDistinctiveTitle(first.title)
            && GameMatcher.normalized(first.title) == GameMatcher.normalized(second.title)
    }

    private static func baseName(_ filename: String) -> String {
        ((filename.removingPercentEncoding ?? filename) as NSString).deletingPathExtension.lowercased()
    }
}
