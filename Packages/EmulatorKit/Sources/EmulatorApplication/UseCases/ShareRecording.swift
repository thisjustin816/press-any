import EmulationCore
import EmulatorDomain
import Foundation

public enum ShareRecordingError: Error, Equatable, LocalizedError {
    /// The Build the recording was made with is gone, so nothing says which ROM plays on from it.
    case buildNotFound

    public var errorDescription: String? {
        switch self {
        case .buildNotFound:
            "The Build this was recorded with is no longer in your library, so the file couldn’t say which game it needs. Export Video still works."
        }
    }
}

/// Writes a recording in a Game's Captures to one file that another library can watch or play on
/// from. The file names the game and holds the recording, and never the ROM.
public struct ShareRecording: Sendable {
    private let recordings: RecordingCaptures
    private let builds: any BuildRepository
    private let games: any GameRepository

    public init(recordings: RecordingCaptures, builds: any BuildRepository, games: any GameRepository) {
        self.recordings = recordings
        self.builds = builds
        self.games = games
    }

    public func write(_ capture: Capture, to destination: URL) throws {
        guard let build = try capture.buildID.flatMap({ try builds.fetchBuild(id: $0) }) else {
            throw ShareRecordingError.buildNotFound
        }
        let details = SharedRecordingDetails(
            title: try games.fetchGame(id: capture.gameID)?.primaryTitle ?? build.displayName,
            system: build.system, imageSHA256: build.imageSHA256, core: build.corePin?.descriptor,
            recordedAt: capture.createdAt
        )
        try SharedRecording.write(details, recordingAt: recordings.recordingURL(for: capture), to: destination)
    }

    /// The Build in this library that plays on from a shared recording: the one whose ROM is
    /// exactly the one that was running.
    public func build(for details: SharedRecordingDetails) throws -> Build? {
        try builds.fetchBuild(imageSHA256: details.imageSHA256)
    }
}
