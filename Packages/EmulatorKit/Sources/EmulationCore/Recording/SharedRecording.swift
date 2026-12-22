import EmulatorDomain
import Foundation

/// What a shared recording says about the game it was made in, so the person who opens it can find
/// their own copy of that game.
public struct SharedRecordingDetails: Codable, Equatable, Sendable {
    /// The Game's title in the sender's library.
    public let title: String
    public let system: GameSystem
    /// The hash of the ROM that was running, patches included.
    public let imageSHA256: String
    /// The core the game's Build is set to, whose states the recording holds. Nil when the Build
    /// follows the newest core.
    public let core: CoreDescriptor?
    public let recordedAt: Date

    public init(title: String, system: GameSystem, imageSHA256: String, core: CoreDescriptor?, recordedAt: Date) {
        self.title = title
        self.system = system
        self.imageSHA256 = imageSHA256
        self.core = core
        self.recordedAt = recordedAt
    }
}

/// A recording in one file for someone else to watch, or to play on from. The recording already
/// holds the frames and sound to watch and the states to play from, and each state holds the
/// cartridge's save, the clock and the hardware the game ran on, so all it lacks is which game it
/// was. The ROM is never in the file. See docs/screen-recording.md for the layout.
public struct SharedRecording: Sendable {
    public static let fileExtension = "parec"
    static let fileMagic = Data("PASR".utf8)
    static let version: UInt16 = 1
    /// Far more than the details take, so a damaged length isn't read as a huge header.
    static let maximumDetailsBytes = 64 << 10

    public let details: SharedRecordingDetails
    /// The recording itself, as `GameplayRecordingReader` reads it.
    public let recording: Data

    public init(data: Data) throws {
        var reader = RecordingByteReader(data)
        let version: UInt16
        let length: Int
        do {
            guard try reader.bytes(4) == Self.fileMagic else { throw GameplayRecordingError.notARecording }
            version = try reader.read(UInt16.self)
            length = Int(try reader.read(UInt32.self))
        } catch {
            throw GameplayRecordingError.notARecording
        }
        guard version == Self.version else { throw GameplayRecordingError.unsupportedVersion(Int(version)) }
        guard length <= Self.maximumDetailsBytes, let json = try? reader.bytes(length),
              let details = try? JSONDecoder().decode(SharedRecordingDetails.self, from: json) else {
            throw GameplayRecordingError.notARecording
        }
        self.details = details
        // A slice, so a mapped file stays mapped.
        recording = data[reader.offset...]
        guard try GameplayRecordingReader(data: recording).frameCount > 0 else { throw GameplayRecordingError.notARecording }
    }

    /// The bytes that go before the recording in the file.
    static func header(_ details: SharedRecordingDetails) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let json = try encoder.encode(details)
        var data = fileMagic
        data.appendLittleEndian(version)
        data.appendLittleEndian(UInt32(json.count))
        data.append(json)
        return data
    }

    /// Writes the recording at `source` with `details` to a new file at `destination`, a piece at a
    /// time so a long recording is never all in memory.
    public static func write(_ details: SharedRecordingDetails, recordingAt source: URL, to destination: URL) throws {
        let input = try FileHandle(forReadingFrom: source)
        defer { try? input.close() }
        try header(details).write(to: destination)
        let output = try FileHandle(forWritingTo: destination)
        defer { try? output.close() }
        try output.seekToEnd()
        while let piece = try input.read(upToCount: 1 << 20), !piece.isEmpty {
            try output.write(contentsOf: piece)
        }
    }
}

/// A place in a recording the game can be played on from.
public struct RecordingResumePoint: Equatable, Sendable {
    /// Emulated time from the recording's start.
    public let nanoseconds: UInt64
    /// The first frame the game runs from here.
    public let video: EmulatorVideoFrame
    /// The core's state before that frame.
    public let state: Data
}

extension GameplayRecordingReader {
    /// The last place at or before `nanoseconds` that the game can be played on from, which is where
    /// a state was kept: about every two seconds. Before the first one, it's the first. Nil when the
    /// recording has no state that can be read.
    public func resumePoint(at nanoseconds: UInt64) -> RecordingResumePoint? {
        var starts: [(chunk: Chunk, start: UInt64)] = []
        var elapsed: UInt64 = 0
        for chunk in chunks {
            starts.append((chunk, elapsed))
            elapsed &+= chunk.durationNanoseconds
        }
        let later = starts.firstIndex { $0.start > nanoseconds } ?? starts.count
        // Not every chunk starts with a state, and a damaged one gives none.
        for (chunk, start) in starts[..<later].reversed() + starts[later...] {
            guard let first = try? firstFrame(of: chunk), let state = first.state else { continue }
            return RecordingResumePoint(nanoseconds: start, video: first.video, state: state)
        }
        return nil
    }
}
