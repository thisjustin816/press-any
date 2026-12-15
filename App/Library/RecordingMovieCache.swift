import Foundation

/// Keeps the movies made for played or exported recordings, so opening one again plays and shares
/// it at once. Movies are many times the size of their recordings, so together they stay within
/// `limit`, the ones used longest ago going first, and they live in Caches, where the system can
/// also reclaim them.
struct RecordingMovieCache: Sendable {
    static let standard = RecordingMovieCache(
        root: FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("RecordingMovies", isDirectory: true)
    )

    let root: URL
    var limit: Int64 = 1_000_000_000
    static let filename = "Recording.mp4"

    /// The finished movie for `captureID`, or nil when it hasn't been made or was reclaimed. Finding
    /// it counts as using it, which keeps it longer.
    func movie(for captureID: UUID) -> URL? {
        let folder = folder(for: captureID)
        let url = folder.appendingPathComponent(Self.filename)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: folder.path)
        return url
    }

    /// Makes the movie for `captureID` with `write` and keeps it, removing the movies used longest
    /// ago until the rest fit within `limit` beside it. The movie is written beside the kept ones
    /// and moved in only once `write` returns, so one cut short by an error, Cancel or the app
    /// leaving the screen is never taken as finished.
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
        try? files.removeItem(at: finished)
        try files.moveItem(at: partial, to: finished)
        try? files.setAttributes([.modificationDate: Date()], ofItemAtPath: finished.path)
        trim(keeping: finished)
        return finished.appendingPathComponent(Self.filename)
    }

    func remove(for captureID: UUID) {
        try? FileManager.default.removeItem(at: folder(for: captureID))
    }

    /// Removes movies from other exports, any left partly written, and then the movies used longest
    /// ago while the kept ones together pass `limit`. `newest` stays even when it alone passes it.
    private func trim(keeping newest: URL) {
        let files = FileManager.default
        let keys: Set<URLResourceKey> = [.contentModificationDateKey]
        let suffix = "-v\(RecordingVideoExport.formatVersion)"
        var kept: [(folder: URL, used: Date, size: Int64)] = []
        for folder in (try? files.contentsOfDirectory(at: root, includingPropertiesForKeys: Array(keys))) ?? [] {
            guard folder.lastPathComponent.hasSuffix(suffix) else {
                try? files.removeItem(at: folder)
                continue
            }
            let movie = folder.appendingPathComponent(Self.filename)
            let size = (try? files.attributesOfItem(atPath: movie.path)[.size] as? Int64) ?? 0
            let used = (try? folder.resourceValues(forKeys: keys).contentModificationDate) ?? .distantPast
            kept.append((folder, used, size))
        }
        var total = kept.reduce(0) { $0 + $1.size }
        for old in kept.sorted(by: { $0.used < $1.used }) where total > limit && old.folder.standardizedFileURL != newest.standardizedFileURL {
            try? files.removeItem(at: old.folder)
            total -= old.size
        }
    }

    /// The format version in the name makes a movie from an older export unused once the export
    /// changes what it writes.
    private func folder(for captureID: UUID) -> URL {
        root.appendingPathComponent("\(captureID.uuidString)-v\(RecordingVideoExport.formatVersion)", isDirectory: true)
    }
}
