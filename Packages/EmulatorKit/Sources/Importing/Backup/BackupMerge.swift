import EmulatorApplication
import EmulatorDomain
import Foundation

struct BackupMerge {
    let archive: LibraryBackupSnapshot
    let library: LibraryBackupSnapshot
    var added = 0
    var skipped = 0
    var conflicts: [LibraryRestoreConflict] = []

    mutating func records<T: Equatable>(
        _ incoming: [T], _ existing: [T], kind: String,
        key: (T) -> String, name: (T) -> String, date: (T) -> Date,
        equivalent: (T, T) -> Bool = { $0 == $1 },
        keepBoth: Bool = false, explicit: Bool = false,
        choices: [String: RestoreChoice]? = nil
    ) throws -> [T] {
        var result = existing
        var indices = Dictionary(existing.enumerated().map { (key($0.element), $0.offset) },
                                 uniquingKeysWith: { first, _ in first })
        for value in incoming {
            let recordKey = key(value)
            let identity = "\(kind)/\(recordKey)"
            guard let index = indices[recordKey] else {
                indices[recordKey] = result.count
                result.append(value)
                added += 1
                continue
            }
            let previous = result[index]
            if equivalent(value, previous) { skipped += 1; continue }
            conflicts.append(LibraryRestoreConflict(id: identity, kind: kind, name: name(value),
                suggestedChoice: date(value) > date(previous) ? .archive : .library,
                allowsKeepBoth: keepBoth, requiresExplicitChoice: explicit))
            guard let choices else { continue }
            guard let choice = choices[identity] else { throw LibraryBackupError.unresolvedConflict(name(value)) }
            switch choice {
            case .library, .keepBoth:
                if choice == .keepBoth && !keepBoth { throw LibraryBackupError.unsafeChoice(name(value)) }
            case .archive: result[index] = value
            }
        }
        return result
    }

    mutating func merged(choices: [String: RestoreChoice]? = nil) throws -> LibraryBackupSnapshot {
        var result = library
        let archive = archive, library = library
        let names = RecordNames(archive: archive, library: library)
        let archiveHashes = indexed(archive.assets, by: \.id).mapValues(\.contentSHA256)
        let libraryHashes = indexed(library.assets, by: \.id).mapValues(\.contentSHA256)
        func sameBytes(_ archiveID: UUID?, _ libraryID: UUID?) -> Bool {
            archiveID.flatMap { archiveHashes[$0] } == libraryID.flatMap { libraryHashes[$0] }
        }
        let archiveGameProvenance = indexed(archive.gameProvenance, by: \.ownerID)
        let libraryGameProvenance = indexed(library.gameProvenance, by: \.ownerID)
        let archiveBuildProvenance = indexed(archive.buildProvenance, by: \.ownerID)
        let libraryBuildProvenance = indexed(library.buildProvenance, by: \.ownerID)
        let archivePositions = indexed(archive.manualPositions, by: \.gameID)
        let libraryPositions = indexed(library.manualPositions, by: \.gameID)
        // A backup cannot carry pointers into Recently Deleted, so the library side is compared
        // the way it would be exported. The library keeps its pointers when nothing changes.
        let exported = library.backupOmittingExternalLineage()
        let exportedGames = Dictionary(exported.games.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let exportedBuilds = Dictionary(exported.builds.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let exportedProfiles = Dictionary(exported.profiles.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        result.games = try records(archive.games, library.games, kind: "Game", key: { $0.id.uuidString },
            name: { $0.primaryTitle }, date: { $0.modifiedAt }, equivalent: { a, b in
                a == (exportedGames[b.id] ?? b) && sameBytes(a.artworkAssetID, b.artworkAssetID)
                    && archiveGameProvenance[a.id] == libraryGameProvenance[b.id]
                    && archivePositions[a.id] == libraryPositions[b.id]
            }, choices: choices)
        result.manualPositions = selectedOwnerRecords(archive.manualPositions, library.manualPositions,
            by: \.gameID, kind: "Game", choices: choices)
        result.collections = try mergedCollections(choices: choices)
        result.builds = try records(archive.builds, library.builds, kind: "Build", key: { $0.id.uuidString },
            name: { $0.displayName }, date: { $0.modifiedAt }, equivalent: { a, b in
                // A backup without ROM bytes cannot supply the derived checksum. It is not a
                // separate Build edit when the image's SHA-256 and other fields match.
                var incoming = a
                incoming.imageSHA1 = b.imageSHA1
                return incoming == (exportedBuilds[b.id] ?? b) && archiveBuildProvenance[a.id] == libraryBuildProvenance[b.id]
            }, choices: choices)
        let verifiedBuilds = indexed(archive.builds, by: \.id)
        for index in result.builds.indices {
            let build = result.builds[index]
            if let verified = verifiedBuilds[build.id], verified.imageSHA256 == build.imageSHA256,
               let sha1 = verified.imageSHA1 {
                result.builds[index].imageSHA1 = sha1
            }
        }
        result.profiles = try records(archive.profiles, library.profiles, kind: "Save Profile", key: { $0.id.uuidString },
            name: { $0.displayName }, date: { $0.modifiedAt }, equivalent: { a, b in
                a == (exportedProfiles[b.id] ?? b)
                    && sameBytes(a.persistentSaveAssetID, b.persistentSaveAssetID)
            }, keepBoth: true, explicit: true, choices: choices)
        result.states = try records(archive.states, library.states, kind: "Save State", key: { $0.id.uuidString },
            name: { $0.displayName }, date: { $0.createdAt }, equivalent: { a, b in
                var incoming = a
                incoming.restoredFromBackup = b.restoredFromBackup
                return incoming == b && sameBytes(a.stateAssetID, b.stateAssetID)
                    && sameBytes(a.screenshotAssetID, b.screenshotAssetID)
            }, keepBoth: true, explicit: true, choices: choices)
        result.recipes = try records(archive.recipes, library.recipes, kind: "Patch Recipe", key: { $0.id.uuidString },
            name: { "Recipe for \(names.build($0.resultBuildID))" }, date: { $0.createdAt }, choices: choices)
        result.variableMaps = try records(archive.variableMaps, library.variableMaps, kind: "Variable Map", key: { $0.id.uuidString },
            name: { $0.originalFilename }, date: { $0.attachedAt }, choices: choices)
        result.cheats = try records(archive.cheats, library.cheats, kind: "Cheat", key: { $0.id.uuidString },
            name: { "\($0.name) for \(names.build($0.buildID))" }, date: { $0.modifiedAt }, choices: choices)
        result.captures = try records(archive.captures, library.captures, kind: "Capture", key: { $0.id.uuidString },
            name: { "\($0.kind.displayName) in \(names.game($0.gameID))" }, date: { $0.modifiedAt }, equivalent: { a, b in
                a == b && sameBytes(a.assetID, b.assetID)
            }, choices: choices)
        result.reports = try records(archive.reports, library.reports, kind: "Toolchain Report", key: { $0.identity },
            name: { "\($0.report.detector) for \(names.build($0.buildID))" }, date: { $0.detectedAt }, choices: choices)
        result.declarations = try records(archive.declarations, library.declarations, kind: "Save Declaration",
            key: BackupSnapshotCodec.declarationID, name: { [names.build($0.firstBuildID), names.build($0.secondBuildID)].sorted().joined(separator: " and ") },
            date: { _ in .distantPast }, choices: choices)
        let (archiveSettings, librarySettings) = combiningCustomPalettes(archive.settings, library.settings)
        result.settings = try records(archiveSettings, librarySettings, kind: "Setting", key: { $0.identity },
            name: names.setting, date: { _ in .distantPast }, choices: choices)
        // Evidence comes from the ROM and never differs for one image, so the library's own is kept
        // and the archive adds what the library lacks, with no conflict to ask about.
        let knownImages = Set(library.fingerprints.map(\.identity))
        result.fingerprints = library.fingerprints + archive.fingerprints.filter { !knownImages.contains($0.identity) }
        result.gameProvenance = selectedOwnerRecords(archive.gameProvenance, library.gameProvenance, by: \.ownerID, kind: "Game", choices: choices)
        result.buildProvenance = selectedOwnerRecords(archive.buildProvenance, library.buildProvenance, by: \.ownerID, kind: "Build", choices: choices)
        return result
    }

    /// Merging keeps every custom palette, and the library's version of one both have, so there is
    /// nothing to ask about.
    private func combiningCustomPalettes(
        _ incoming: [BackupSetting], _ existing: [BackupSetting]
    ) -> (incoming: [BackupSetting], existing: [BackupSetting]) {
        func index(in settings: [BackupSetting]) -> Int? {
            settings.firstIndex { $0.key == SettingKey.customPalettes.rawValue && $0.scopeType == "app" }
        }
        guard let incomingIndex = index(in: incoming), let existingIndex = index(in: existing),
              let combined = CustomPalettes.combined(
                  incoming[incomingIndex].valueJSON, into: existing[existingIndex].valueJSON
              ) else { return (incoming, existing) }
        var incoming = incoming, existing = existing
        incoming[incomingIndex].valueJSON = combined
        existing[existingIndex].valueJSON = combined
        return (incoming, existing)
    }

    /// Merging only ever adds Games to a collection, since a backup or Game package without a Game
    /// in one can't say the player took it out. Only a different name asks for a choice. A collection
    /// the library has under the same name but another ID, such as one made on another device,
    /// joins the library's.
    private mutating func mergedCollections(choices: [String: RestoreChoice]?) throws -> [GameCollection] {
        let libraryByID = indexed(library.collections, by: \.id)
        var result = try records(archive.collections.filter { libraryByID[$0.id] != nil }, library.collections,
            kind: "Collection", key: { $0.id.uuidString }, name: { $0.name }, date: { $0.modifiedAt },
            equivalent: { $0.name == $1.name }, choices: choices)
        for incoming in archive.collections {
            guard let index = result.firstIndex(where: { $0.id == incoming.id })
                    ?? result.firstIndex(where: { $0.isNamed(incoming.name) }) else {
                result.append(incoming)
                added += 1
                continue
            }
            if libraryByID[incoming.id] == nil { skipped += 1 }
            let current = libraryByID[result[index].id]?.gameIDs ?? []
            result[index].setGames(result[index].gameIDs + current + incoming.gameIDs)
        }
        return result
    }

    private func selectedOwnerRecords<T>(_ incoming: [T], _ existing: [T], by owner: KeyPath<T, UUID>,
                                         kind: String, choices: [String: RestoreChoice]?) -> [T] {
        let ownerIDs = kind == "Game" ? archive.games.map(\.id) : archive.builds.map(\.id)
        let existingIDs = Set(kind == "Game" ? library.games.map(\.id) : library.builds.map(\.id))
        let selected = ownerIDs.filter { !existingIDs.contains($0) || choices?["\(kind)/\($0.uuidString)"] == .archive }
        let replacingOwners = Set(selected)
        let incomingByOwner = Dictionary(grouping: incoming, by: { $0[keyPath: owner] })
        return existing.filter { !replacingOwners.contains($0[keyPath: owner]) }
            + selected.flatMap { incomingByOwner[$0, default: []] }
    }
}

private func indexed<T, Key: Hashable>(_ records: [T], by key: KeyPath<T, Key>) -> [Key: T] {
    Dictionary(records.map { ($0[keyPath: key], $0) }, uniquingKeysWith: { first, _ in first })
}

/// Player-facing names for conflicts, looked up in both snapshots.
private struct RecordNames {
    let builds: [UUID: String]
    let games: [UUID: String]

    init(archive: LibraryBackupSnapshot, library: LibraryBackupSnapshot) {
        builds = indexed(archive.builds + library.builds, by: \.id).mapValues(\.displayName)
        games = indexed(archive.games + library.games, by: \.id).mapValues(\.primaryTitle)
    }

    func build(_ id: UUID) -> String {
        builds[id] ?? "a Build"
    }

    func game(_ id: UUID) -> String {
        games[id] ?? "a Game"
    }

    /// "Skip boot animation (Moon Garden)" for a stored key such as `skipBootAnimation`.
    func setting(_ setting: BackupSetting) -> String {
        var words = ""
        for character in setting.key {
            if character == "." || character == "_" {
                words.append(" ")
            } else if character.isUppercase, !words.isEmpty, words.last != " " {
                words.append(" ")
                words.append(contentsOf: character.lowercased())
            } else {
                words.append(character)
            }
        }
        let label = words.prefix(1).uppercased() + words.dropFirst()
        let scope: String
        switch setting.scopeType {
        case "app": scope = "App"
        case "system":
            scope = switch GameSystem(rawValue: setting.scopeID) {
            case .gameBoyAdvance: "Game Boy Advance"
            case .gameBoyColor: "Game Boy Color"
            case .gameBoy, nil: "Game Boy"
            }
        case "game":
            let id = UUID(uuidString: setting.scopeID)
            scope = id.map(game) ?? "a Game"
        case "build": scope = UUID(uuidString: setting.scopeID).map(build) ?? "a Build"
        default: scope = setting.scopeType
        }
        return "\(label) (\(scope))"
    }
}
