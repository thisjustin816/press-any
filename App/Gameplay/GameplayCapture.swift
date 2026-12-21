import EmulatorApplication
import EmulatorDomain
import Foundation
import SwiftUI
import UIKit

struct GameplayArtworkTarget {
    let gameID: UUID
    let games: any GameRepository
    let artwork: GameArtwork
    var fileURL: @MainActor (Game) -> URL? = { _ in nil }

    func hasArtwork() throws -> Bool {
        guard let game = try games.fetchGame(id: gameID) else {
            throw GameArtworkError.gameNotFound(gameID)
        }
        return game.artworkAssetID != nil
    }

    /// The Game's artwork file, or nil when it has none.
    @MainActor
    func currentFileURL() -> URL? {
        guard let game = try? games.fetchGame(id: gameID) else { return nil }
        return fileURL(game)
    }

    func set(_ png: Data) throws {
        _ = try artwork.set(gameID: gameID, imageData: png, fileExtension: "png")
        NotificationCenter.default.post(name: .libraryDidChange, object: nil)
    }
}

/// Keeps a file to share, such as a screenshot or an exported video, until the share sheet
/// finishes, including when it is canceled.
final class ExportedFile: Sendable {
    let url: URL
    /// Nil for a file something else keeps, which is never removed here.
    private let directory: URL?

    /// Shares a file that something else keeps and removes.
    init(keeping url: URL) {
        self.url = url
        directory = nil
    }

    convenience init(png: Data, filename: String, temporaryDirectory: URL = FileManager.default.temporaryDirectory) throws {
        try self.init(filename: filename, temporaryDirectory: temporaryDirectory) { try png.write(to: $0, options: .atomic) }
    }

    /// Shares a file that something else keeps under `filename`, linking to it where it can and
    /// copying it where it can't.
    convenience init(sharing source: URL, as filename: String, temporaryDirectory: URL = FileManager.default.temporaryDirectory) throws {
        try self.init(filename: filename, temporaryDirectory: temporaryDirectory) { url in
            do {
                try FileManager.default.linkItem(at: source, to: url)
            } catch {
                try FileManager.default.copyItem(at: source, to: url)
            }
        }
    }

    /// Makes the file with `write`, given the URL to write it to.
    convenience init(filename: String, temporaryDirectory: URL = FileManager.default.temporaryDirectory, write: (URL) throws -> Void) throws {
        try self.init(temporaryDirectory: temporaryDirectory) { directory in
            let url = directory.appendingPathComponent(filename)
            try write(url)
            return url
        }
    }

    /// Makes the file with `export`, which names it: given a new folder to write in, it returns the
    /// file's URL.
    init(temporaryDirectory: URL = FileManager.default.temporaryDirectory, export: (URL) throws -> URL) throws {
        let directory = temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        do {
            url = try export(directory)
            self.directory = directory
        } catch {
            try? FileManager.default.removeItem(at: directory)
            throw error
        }
    }

    deinit { discard() }

    func discard() {
        guard let directory else { return }
        try? FileManager.default.removeItem(at: directory)
    }
}

/// The system share sheet for shared files, which removes them once the sheet finishes unless
/// something else still uses them.
struct ExportedFileSheet: UIViewControllerRepresentable {
    let files: [ExportedFile]
    var discardsWhenFinished = true

    init(file: ExportedFile, discardsWhenFinished: Bool = true) {
        self.init(files: [file], discardsWhenFinished: discardsWhenFinished)
    }

    init(files: [ExportedFile], discardsWhenFinished: Bool = true) {
        self.files = files
        self.discardsWhenFinished = discardsWhenFinished
    }

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: files.map(\.url), applicationActivities: nil)
        let discards = discardsWhenFinished
        let files = files
        controller.completionWithItemsHandler = { _, _, _, _ in if discards { files.forEach { $0.discard() } } }
        return controller
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
