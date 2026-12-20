import EmulatorApplication
import Foundation

/// A Quick Play session's screenshots, kept in its folder as PNGs. They go with the session when
/// it expires, and move to the Game's Captures when it is added to the library.
public struct QuickPlayScreenshots: Sendable {
    private let session: QuickPlaySession
    private let files: any AssetStore

    public init(session: QuickPlaySession, files: any AssetStore) {
        self.session = session
        self.files = files
    }

    /// Keeps `png` in the session as `id`, returning where it was written.
    @discardableResult
    public func save(png: Data, id: UUID) throws -> URL {
        let url = url(for: id)
        try files.writeDataAtomically(png, to: url)
        return url
    }

    /// Removes the screenshot from the session.
    public func discard(id: UUID) throws {
        try files.removeIfExists(url(for: id))
    }

    /// Oldest first, each with the time its file was first written.
    public func screenshots() throws -> [(id: UUID, url: URL, takenAt: Date)] {
        let folder = session.screenshotsURL
        guard files.fileExists(at: folder) else { return [] }
        let keys: [URLResourceKey] = [.creationDateKey, .contentModificationDateKey]
        return try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys)
            .filter { $0.pathExtension == "png" }
            .compactMap { url -> (id: UUID, url: URL, takenAt: Date)? in
                guard let id = UUID(uuidString: url.deletingPathExtension().lastPathComponent) else { return nil }
                let values = try? url.resourceValues(forKeys: Set(keys))
                return (id, url, values?.creationDate ?? values?.contentModificationDate ?? .distantPast)
            }
            .sorted { $0.takenAt != $1.takenAt ? $0.takenAt < $1.takenAt : $0.id.uuidString < $1.id.uuidString }
    }

    private func url(for id: UUID) -> URL {
        session.screenshotsURL.appendingPathComponent("\(id.uuidString.lowercased()).png")
    }
}
