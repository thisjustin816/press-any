import AssetStorage
import EmulationCore
import EmulatorApplication
import Foundation
import Importing

struct SharedFile: Identifiable {
    enum Kind {
        case rom
        case patch
        case save
        case backup
        case recording
        /// Several ROMs picked together, which `members` holds with the saves named after them.
        case list
    }

    let id: UUID
    /// The first member's file, for a list.
    let url: URL
    let originalFilename: String
    let kind: Kind
    var variableMapURL: URL? = nil
    /// The save that sat beside this ROM in a zip, offered when the ROM is Quick Played.
    var companionSaveURL: URL? = nil
    /// The queued save file that is `companionSaveURL`, so using it for this ROM can drop it from
    /// the queue instead of offering to import it afterwards.
    var companionSaveFileID: UUID? = nil
    /// Chosen with Import Files, so a ROM goes straight to Import Review instead of offering Quick
    /// Play first.
    var opensImportReview = false
    var members: [SharedFile] = []
    /// Files picked with the members that couldn't be read, which the list names.
    var refused: [RefusedFile] = []
    /// How many files picked with the members open after the list, one at a time.
    var followingCount = 0
}

struct RefusedFile: Identifiable {
    let id = UUID()
    let filename: String
    let message: String
}

enum SharedArrival {
    case file(SharedFile)
    case failure(String)
}

enum SharedFileError: LocalizedError {
    case unsupportedFile
    case notAFile
    case emptyArchive

    var errorDescription: String? {
        switch self {
        case .unsupportedFile: "Choose a Game Boy ROM (.gb, .gbc or .gba), a patch (.ips, .bps or .ups), a save (.sav or .srm), a shared recording (.parec), a library backup, or a zip holding game files."
        case .notAFile: "Only regular files can be opened. Folders and links aren’t supported."
        case .emptyArchive: "This zip has no Game Boy ROM, patch or save in it."
        }
    }
}

/// Keeps incoming files available after the sending app releases its URL.
@MainActor
final class SharedFileInbox {
    private let store: ManagedFileStore
    private var ownedDirectories: [UUID: URL] = [:]

    init(store: ManagedFileStore) {
        self.store = store
    }

    func receive(_ url: URL) throws -> SharedFile {
        guard url.isFileURL else { throw SharedFileError.notAFile }
        // A file from Files opens in place and is never touched here. Other apps hand over a copy in
        // Documents/Inbox; the receipt keeps its own copy, so that one goes whether or not the file
        // is accepted.
        defer { Self.removeIfInInbox(url) }
        guard let accepted = Self.kind(forExtension: url.pathExtension) else { throw SharedFileError.unsupportedFile }
        let filename = url.lastPathComponent.removingPercentEncoding ?? url.lastPathComponent
        guard !filename.contains("/"), !filename.contains("\\") else { throw SharedFileError.notAFile }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        return try stage(url, filename: filename, kind: accepted.kind, limit: accepted.limit)
    }

    /// Backups keep their archive intact for restore review. Other zips yield their game files.
    func receiveAll(_ url: URL) throws -> [SharedFile] {
        guard url.pathExtension.lowercased() == "zip" else { return [try receive(url)] }
        guard url.isFileURL else { throw SharedFileError.notAFile }
        defer { Self.removeIfInInbox(url) }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        guard attributes[.type] as? FileAttributeType == .typeRegular else { throw SharedFileError.notAFile }
        // Only backups may use the larger staging allowance. Probe large picks by reading the
        // directory headers so a regular game ZIP is refused before it takes disk space.
        let size = try store.fileByteLength(at: url)
        let limit: ImportSizeLimit
        if size > ImportSizeLimit.archive.bytes {
            guard try ZipArchiveReader.hasBackupManifest(at: url) else {
                throw ImportSizeError.fileTooLarge(limit: ImportSizeLimit.archive.bytes)
            }
            limit = .backupArchive
        } else {
            limit = .archive
        }
        let staged = try store.stageCopy(from: url, transactionID: UUID(), limit: limit)
        let directory = staged.deletingLastPathComponent()
        defer { try? store.removeIfExists(directory) }
        if try ZipArchiveReader.isLibraryBackup(Data(contentsOf: staged, options: .alwaysMapped)) {
            let filename = url.lastPathComponent.removingPercentEncoding ?? url.lastPathComponent
            guard !filename.contains("/"), !filename.contains("\\") else { throw SharedFileError.notAFile }
            return [try stage(staged, filename: filename, kind: .backup, limit: .backupArchive)]
        }
        try ImportSizeLimit.archive.check(fileAt: staged)
        let data = try Data(contentsOf: staged)
        let entries = try ZipArchiveReader.entries(
            in: data,
            // A recording is shared on its own, and is far larger than a zip of game files may hold.
            extensions: Set(Self.acceptedExtensions.filter { $0.value.kind != .recording }.keys),
            filenames: Self.variableMapFilenames
        ) { $0 == "i" ? ImportSizeLimit.variableMap.bytes : Self.kind(forExtension: $0)?.limit.bytes ?? 0 }
        let roms = Dictionary(grouping: entries.filter {
            Self.kind(forExtension: ($0.filename as NSString).pathExtension)?.kind == .rom
        }, by: Self.archiveFolder)
        let maps = Dictionary(grouping: entries.filter {
            Self.variableMapFilenames.contains($0.filename.lowercased())
        }, by: Self.archiveFolder)
        let saves = Dictionary(grouping: entries.filter {
            Self.kind(forExtension: ($0.filename as NSString).pathExtension)?.kind == .save
        }, by: Self.archiveFolder)
        var files: [SharedFile] = []
        var saveFileIDs: [String: UUID] = [:]
        var companionPaths: [UUID: String] = [:]
        do {
            for entry in entries {
                guard let accepted = Self.kind(forExtension: (entry.filename as NSString).pathExtension) else { continue }
                let extracted = directory.appendingPathComponent(UUID().uuidString)
                try entry.data.write(to: extracted)
                let file = try stage(extracted, filename: entry.filename, kind: accepted.kind, limit: accepted.limit)
                files.append(file)
                if accepted.kind == .save { saveFileIDs[entry.relativePath] = file.id }
                let folder = Self.archiveFolder(entry)
                if accepted.kind == .rom, roms[folder]?.count == 1,
                   let companions = maps[folder], companions.count == 1, let companion = companions.first {
                    let destination = file.url.deletingLastPathComponent().appendingPathComponent(companion.filename)
                    try companion.data.write(to: destination)
                    files[files.count - 1].variableMapURL = destination
                }
                if accepted.kind == .rom, roms[folder]?.count == 1, let companions = saves[folder], companions.count == 1,
                   let companion = companions.first {
                    let destination = file.url.deletingLastPathComponent().appendingPathComponent(companion.filename)
                    try companion.data.write(to: destination)
                    files[files.count - 1].companionSaveURL = destination
                    companionPaths[file.id] = companion.relativePath
                }
            }
            for index in files.indices {
                if let path = companionPaths[files[index].id] { files[index].companionSaveFileID = saveFileIDs[path] }
            }
        } catch {
            files.forEach(discard)
            throw error
        }
        guard !files.isEmpty else { throw SharedFileError.emptyArchive }
        return files
    }

    /// What Import Files picked. Two or more ROMs open as one list, with the saves named after them,
    /// and everything else follows by itself.
    func receiveImports(_ urls: [URL]) -> [SharedArrival] {
        var files: [SharedFile] = []
        var refused: [RefusedFile] = []
        for url in urls {
            do {
                files += try receiveAll(url).map { file in
                    var file = file
                    file.opensImportReview = true
                    return file
                }
            } catch {
                refused.append(RefusedFile(filename: url.lastPathComponent, message: error.localizedDescription))
            }
        }
        let roms = files.filter { $0.kind == .rom }
        guard roms.count > 1 else {
            return files.map(SharedArrival.file) + refused.map { .failure($0.message) }
        }
        let owners = Self.saveOwners(among: files)
        let members = roms + files.filter { owners[$0.id] != nil }
        let memberIDs = Set(members.map(\.id))
        let following = files.filter { !memberIDs.contains($0.id) }
        var list = SharedFile(id: UUID(), url: roms[0].url, originalFilename: "", kind: .list)
        list.members = members
        list.refused = refused
        list.followingCount = following.count
        return [.file(list)] + following.map(SharedArrival.file)
    }

    /// The ROM each save goes with: the one it sat beside in a zip, or the one it's named after.
    static func saveOwners(among files: [SharedFile]) -> [UUID: UUID] {
        let roms = files.filter { $0.kind == .rom }
        var owners = ImportBatch.ownerIDs(
            ofSaves: files.filter { $0.kind == .save }.map { ($0.id, $0.originalFilename) },
            among: roms.map { ($0.id, $0.originalFilename) }
        )
        for rom in roms {
            if let save = rom.companionSaveFileID { owners[save] = rom.id }
        }
        return owners
    }

    private static let variableMapFilenames: Set<String> = ["globals.i", "game_globals.i"]

    private static func archiveFolder(_ entry: ZipArchiveEntry) -> String {
        entry.relativePath.replacingOccurrences(of: "\\", with: "/")
            .split(separator: "/").dropLast().joined(separator: "/")
    }

    private static let extensions: [String: (kind: SharedFile.Kind, limit: ImportSizeLimit)] = [
        "gb": (.rom, .rom), "gbc": (.rom, .rom),
        "ips": (.patch, .patch), "bps": (.patch, .patch), "ups": (.patch, .patch),
        "sav": (.save, .batterySave), "srm": (.save, .batterySave),
        SharedRecording.fileExtension: (.recording, .sharedRecording),
    ]

    private static var acceptedExtensions: [String: (kind: SharedFile.Kind, limit: ImportSizeLimit)] {
        guard GameBoyAdvancePlay.isOn else { return extensions }
        return extensions.merging([GBAROMHeader.fileExtension: (.rom, .gameBoyAdvanceROM)]) { $1 }
    }

    private static func kind(forExtension fileExtension: String) -> (kind: SharedFile.Kind, limit: ImportSizeLimit)? {
        acceptedExtensions[fileExtension.lowercased()]
    }

    /// Copies a regular file into its own receipt folder under `filename`.
    private func stage(_ url: URL, filename: String, kind: SharedFile.Kind, limit: ImportSizeLimit) throws -> SharedFile {
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        guard attributes[.type] as? FileAttributeType == .typeRegular else { throw SharedFileError.notAFile }
        let id = UUID()
        // stageCopy independently refuses links and gives each receipt an isolated directory.
        let staged = try store.stageCopy(from: url, transactionID: id, limit: limit)
        let directory = staged.deletingLastPathComponent()
        do {
            // A separate folder avoids a collision with "staged.gb" on case-insensitive storage.
            let receiptDirectory = directory.appendingPathComponent("Receipt", isDirectory: true)
            try FileManager.default.createDirectory(at: receiptDirectory, withIntermediateDirectories: true)
            let destination = receiptDirectory.appendingPathComponent(filename)
            try FileManager.default.moveItem(at: staged, to: destination)
            ownedDirectories[id] = directory
            return SharedFile(id: id, url: destination, originalFilename: filename, kind: kind)
        } catch {
            try? store.removeIfExists(directory)
            throw error
        }
    }

    private static func removeIfInInbox(_ url: URL) {
        guard let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
        let inbox = documents.appendingPathComponent("Inbox", isDirectory: true).resolvingSymlinksInPath().path + "/"
        guard url.resolvingSymlinksInPath().path.hasPrefix(inbox) else { return }
        try? FileManager.default.removeItem(at: url)
    }

    func discard(_ file: SharedFile) {
        file.members.forEach(discard)
        guard let directory = ownedDirectories.removeValue(forKey: file.id) else { return }
        try? store.removeIfExists(directory)
    }
}
