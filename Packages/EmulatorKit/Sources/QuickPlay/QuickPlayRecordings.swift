import EmulatorApplication
import Foundation

/// A Quick Play session's recordings, kept in its folder. They go with the session when it
/// expires, and move to the Game's Captures when it is added to the library.
public struct QuickPlayRecordings: Sendable {
    private let session: QuickPlaySession
    private let files: any AssetStore

    public init(session: QuickPlaySession, files: any AssetStore) {
        self.session = session
        self.files = files
    }

    /// Where the recording with this ID is kept, so it can be written there as it runs.
    public func url(for id: UUID) -> URL {
        session.recordingsURL.appendingPathComponent("\(id.uuidString.lowercased()).recording")
    }

    /// Removes the recording from the session.
    public func discard(id: UUID) throws {
        try files.removeIfExists(url(for: id))
    }

    /// Oldest first, each with the time its file was first written.
    public func recordings() throws -> [(id: UUID, url: URL, recordedAt: Date)] {
        let folder = session.recordingsURL
        guard files.fileExists(at: folder) else { return [] }
        let keys: [URLResourceKey] = [.creationDateKey, .contentModificationDateKey]
        return try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys)
            .filter { $0.pathExtension == "recording" }
            .compactMap { url -> (id: UUID, url: URL, recordedAt: Date)? in
                guard let id = UUID(uuidString: url.deletingPathExtension().lastPathComponent) else { return nil }
                let values = try? url.resourceValues(forKeys: Set(keys))
                return (id, url, values?.creationDate ?? values?.contentModificationDate ?? .distantPast)
            }
            .sorted { $0.recordedAt != $1.recordedAt ? $0.recordedAt < $1.recordedAt : $0.id.uuidString < $1.id.uuidString }
    }
}
