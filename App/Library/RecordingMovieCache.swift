import Foundation

/// Keeps the movie made for the most recently played or exported recording, so opening that
/// recording again plays and shares it at once. A movie is many times the size of its recording,
/// so only one is kept, in Caches, where the system can also reclaim it.
struct RecordingMovieCache: Sendable {
    static let standard = RecordingMovieCache(
        root: FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("RecordingMovies", isDirectory: true)
    )

    let root: URL
    static let filename = "Recording.mp4"

    /// The finished movie for `captureID`, or nil when it hasn't been made or was reclaimed.
    func movie(for captureID: UUID) -> URL? {
        let url = folder(for: captureID).appendingPathComponent(Self.filename)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    /// Makes the movie for `captureID` with `write` and keeps it in place of any other. The movie is
    /// written beside the kept ones and moved in only once `write` returns, so one cut short by an
    /// error, Cancel or the app leaving the screen is never taken as finished.
    func make(for captureID: UUID, write: (URL) throws -> Void) throws -> URL {
        let finished = folder(for: captureID)
        let partial = root.appendingPathComponent(finished.lastPathComponent + ".partial", isDirectory: true)
        let files = FileManager.default
        try? files.removeItem(at: partial)
        try files.createDirectory(at: partial, withIntermediateDirectories: true)
        do {
            try write(partial.appendingPathComponent(Self.filename))
        } catch {
            try? files.removeItem(at: partial)
            throw error
        }
        for other in (try? files.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? [] where other != partial {
            try? files.removeItem(at: other)
        }
        try files.moveItem(at: partial, to: finished)
        return finished.appendingPathComponent(Self.filename)
    }

    func remove(for captureID: UUID) {
        try? FileManager.default.removeItem(at: folder(for: captureID))
    }

    /// The format version in the name makes a movie from an older export unused once the export
    /// changes what it writes.
    private func folder(for captureID: UUID) -> URL {
        root.appendingPathComponent("\(captureID.uuidString)-v\(RecordingVideoExport.formatVersion)", isDirectory: true)
    }
}
