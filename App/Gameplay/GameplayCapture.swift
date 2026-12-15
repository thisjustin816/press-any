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

    convenience init(png: Data, filename: String = "Screenshot.png", temporaryDirectory: URL = FileManager.default.temporaryDirectory) throws {
        try self.init(filename: filename, temporaryDirectory: temporaryDirectory) { try png.write(to: $0, options: .atomic) }
    }

    /// Makes the file with `write`, given the URL to write it to.
    init(filename: String, temporaryDirectory: URL = FileManager.default.temporaryDirectory, write: (URL) throws -> Void) throws {
        let directory = temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        self.directory = directory
        url = directory.appendingPathComponent(filename)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        do {
            try write(url)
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

/// The system share sheet for a shared file, which removes the file once the sheet finishes unless
/// something else still uses it.
struct ExportedFileSheet: UIViewControllerRepresentable {
    let file: ExportedFile
    var discardsWhenFinished = true
    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: [file.url], applicationActivities: nil)
        let discards = discardsWhenFinished
        controller.completionWithItemsHandler = { _, _, _, _ in if discards { file.discard() } }
        return controller
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
