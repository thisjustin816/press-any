import Foundation

/// Turns frames into chunks. While nothing is recording it keeps the most recent chunks, so a
/// recording can start a little before it was asked for; while recording it hands back each
/// chunk's bytes as soon as the chunk is final, for the caller to append to the file. Use one
/// recorder from one thread at a time.
public final class GameplayRecorder {
    /// A chunk closes after this many frames even when no frame brings a state, so the recent
    /// buffer can always drop its oldest chunk.
    public static let maximumChunkFrames = 600

    public let header: GameplayRecordingHeader
    public let buttons: GameplayRecordingButtons
    /// How much gameplay the recent buffer keeps while nothing is recording. Zero keeps none.
    public let recentNanoseconds: UInt64
    public private(set) var isRecording = false
    /// The most emulated time a recording holds, counted from its first frame, buffered ones
    /// included. Frames that arrive once it's reached are left out. Nil records without end.
    public var limitNanoseconds: UInt64?
    private var encoder: RecordingChunkEncoder?
    private var recent: [RecordingChunk] = []
    private var writtenNanoseconds: UInt64 = 0

    public init(header: GameplayRecordingHeader, buttons: GameplayRecordingButtons = .gameBoy, recentNanoseconds: UInt64) {
        self.header = header
        self.buttons = buttons
        self.recentNanoseconds = recentNanoseconds
    }

    /// Emulated time the recording holds so far, including the frames not yet in a finished chunk.
    public var recordedNanoseconds: UInt64 {
        guard isRecording else { return 0 }
        return writtenNanoseconds &+ (encoder?.durationNanoseconds ?? 0)
    }

    /// The recording holds as much as `limitNanoseconds` allows, and takes no more frames.
    public var reachedLimit: Bool {
        guard isRecording, let limitNanoseconds else { return false }
        return recordedNanoseconds >= limitNanoseconds
    }

    /// Emulated time the recent buffer could add to a recording started now.
    public var recentAvailableNanoseconds: UInt64 {
        recent.reduce(encoder?.durationNanoseconds ?? 0) { $0 &+ $1.durationNanoseconds }
    }

    /// Adds a frame. Returns the bytes to append to the recording: empty unless a chunk finished
    /// while recording.
    public func append(_ frame: RecordedFrame) throws -> Data {
        guard !reachedLimit else { return Data() }
        if let encoder, encoder.frameCount < Self.maximumChunkFrames, try encoder.append(frame) {
            return Data()
        }
        let finished = try encoder.map { try take($0.finish()) } ?? Data()
        encoder = nil
        let next = try RecordingChunkEncoder(
            width: frame.video.width, height: frame.video.height, buttons: buttons, state: frame.state
        )
        guard try next.append(frame) else { throw GameplayRecordingError.invalidFrame }
        encoder = next
        return finished
    }

    /// Starts recording and returns the file's first bytes: its header and, when `includingRecent`,
    /// the buffered chunks. The chunk still being filled carries on into the recording; without
    /// the recent buffer it's dropped, and the recording starts with the next frame.
    public func start(includingRecent: Bool) throws -> Data {
        var data = try GameplayRecordingFormat.header(header, buttons: buttons)
        writtenNanoseconds = 0
        if includingRecent {
            for chunk in recent {
                data.append(chunk.data)
                writtenNanoseconds &+= chunk.durationNanoseconds
            }
        } else {
            encoder = nil
        }
        recent = []
        isRecording = true
        return data
    }

    /// Carries on the recording in the file at `url`, which a recorder with this header and buttons started and
    /// never stopped, as when iOS ended the app. Anything after the file's last whole chunk is cut
    /// off, the header isn't written again, and the time recorded counts on from what the file
    /// holds. Returns the file, positioned to append what `append` hands back; the next frame starts
    /// a new chunk.
    public func resume(fileAt url: URL) throws -> FileHandle {
        let (length, duration) = try { () throws -> (Int, UInt64) in
            // Read in its own scope, so the mapped file is let go before it is cut.
            let reader = try GameplayRecordingReader(data: Data(contentsOf: url, options: .mappedIfSafe))
            guard reader.header == header, reader.buttons == buttons else { throw GameplayRecordingError.differentHeader }
            return (reader.readableLength, reader.durationNanoseconds)
        }()
        let file = try FileHandle(forWritingTo: url)
        do {
            try file.truncate(atOffset: UInt64(length))
            try file.seekToEnd()
        } catch {
            try? file.close()
            throw error
        }
        encoder = nil
        recent = []
        writtenNanoseconds = duration
        isRecording = true
        return file
    }

    /// Closes the chunk being filled and returns its bytes, so a recording that ends without
    /// `stop`, because iOS ended the app, still holds every frame so far. The next frame starts a
    /// new chunk. Empty when nothing is recording or the chunk holds no frames.
    public func finishChunk() throws -> Data {
        guard isRecording, let open = encoder else { return Data() }
        encoder = nil
        return take(try open.finish())
    }

    /// Ends the recording and returns its last bytes. The recent buffer starts again from the
    /// next frame.
    public func stop() throws -> Data {
        guard isRecording else { return Data() }
        let last = try encoder?.finish().data ?? Data()
        encoder = nil
        isRecording = false
        writtenNanoseconds = 0
        return last
    }

    /// Forgets the recent buffer and any recording in progress, keeping nothing.
    public func reset() {
        encoder = nil
        recent = []
        isRecording = false
        writtenNanoseconds = 0
    }

    private func take(_ chunk: RecordingChunk) -> Data {
        if isRecording {
            writtenNanoseconds &+= chunk.durationNanoseconds
            return chunk.data
        }
        recent.append(chunk)
        // Keep the fewest newest chunks that still cover the buffer's length.
        while let oldest = recent.first,
              recent.reduce(0, { $0 &+ $1.durationNanoseconds }) &- oldest.durationNanoseconds >= recentNanoseconds {
            recent.removeFirst()
        }
        return Data()
    }
}
