import Foundation

/// A recording read back. Opening one reads only the header and each chunk's own header, so its
/// length is known without decoding a frame. A chunk cut short ends the recording there: a crash
/// while recording keeps every chunk that was finished.
public struct GameplayRecordingReader: Sendable {
    public struct Chunk: Equatable, Sendable {
        public let index: Int
        public let frameCount: Int
        public let durationNanoseconds: UInt64
        public let width: Int
        public let height: Int
        let payloadRange: Range<Int>
        let rawLength: Int
    }

    public let header: GameplayRecordingHeader
    /// The buttons its frames hold.
    public let buttons: GameplayRecordingButtons
    public let chunks: [Chunk]
    /// Bytes the header and the whole chunks take. Anything after them is a chunk cut short.
    public let readableLength: Int
    private let data: Data

    public init(data: Data) throws {
        var reader = RecordingByteReader(data)
        guard (try? reader.bytes(4)) == GameplayRecordingFormat.fileMagic else { throw GameplayRecordingError.notARecording }
        let version: UInt16
        let headerJSON: Data
        do {
            version = try reader.read(UInt16.self)
            headerJSON = try reader.bytes(Int(try reader.read(UInt32.self)))
        } catch {
            throw GameplayRecordingError.notARecording
        }
        guard let buttons = GameplayRecordingFormat.buttons(forVersion: version) else {
            throw GameplayRecordingError.unsupportedVersion(Int(version))
        }
        self.buttons = buttons
        do {
            header = try JSONDecoder().decode(GameplayRecordingHeader.self, from: headerJSON)
        } catch {
            throw GameplayRecordingError.notARecording
        }

        var chunks: [Chunk] = []
        var readableEnd = reader.offset
        while reader.remaining >= GameplayRecordingFormat.chunkHeaderLength {
            guard let chunk = Self.chunk(&reader, index: chunks.count) else { break }
            chunks.append(chunk)
            readableEnd = reader.offset
        }
        self.chunks = chunks
        readableLength = readableEnd - data.startIndex
        self.data = data
    }

    public var frameCount: Int { chunks.reduce(0) { $0 + $1.frameCount } }
    public var durationNanoseconds: UInt64 { chunks.reduce(0) { $0 &+ $1.durationNanoseconds } }

    /// Every frame of one chunk, in order. The first carries the chunk's state when it has one.
    public func frames(in chunk: Chunk) throws -> [RecordedFrame] {
        var frames: [RecordedFrame] = []
        frames.reserveCapacity(chunk.frameCount)
        try decode(chunk) { frames.append($0); return true }
        return frames
    }

    /// Calls `body` with each frame in order, decoding as it goes so a long recording is never all
    /// in memory.
    public func forEachFrame(_ body: (RecordedFrame) throws -> Void) throws {
        for chunk in chunks {
            try decode(chunk) { try body($0); return true }
        }
    }

    /// The recording's first frame, for a thumbnail. Nil when it has none.
    public func firstFrame() throws -> RecordedFrame? {
        try chunks.first.flatMap { try firstFrame(of: $0) }
    }

    func firstFrame(of chunk: Chunk) throws -> RecordedFrame? {
        var first: RecordedFrame?
        try decode(chunk) { first = $0; return false }
        return first
    }

    private func decode(_ chunk: Chunk, _ body: (RecordedFrame) throws -> Bool) throws {
        try RecordingChunkDecoder.forEachFrame(
            payload: data.subdata(in: chunk.payloadRange), rawLength: chunk.rawLength,
            frameCount: chunk.frameCount, width: chunk.width, height: chunk.height,
            buttons: buttons, chunkIndex: chunk.index, body
        )
    }

    /// The next chunk's header, or nil when what follows isn't a whole chunk.
    private static func chunk(_ reader: inout RecordingByteReader, index: Int) -> Chunk? {
        let start = reader
        do {
            guard try reader.bytes(4) == GameplayRecordingFormat.chunkMagic else { return nil }
            let payloadLength = Int(try reader.read(UInt32.self))
            let rawLength = Int(try reader.read(UInt32.self))
            let frameCount = Int(try reader.read(UInt32.self))
            let duration = try reader.read(UInt64.self)
            let width = Int(try reader.read(UInt32.self))
            let height = Int(try reader.read(UInt32.self))
            let limit = GameplayRecordingFormat.maximumDimension
            guard (1...GameplayRecorder.maximumChunkFrames).contains(frameCount),
                  (1...limit).contains(width), (1...limit).contains(height),
                  reader.remaining >= payloadLength,
                  rawLength <= GameplayRecordingFormat.maximumRawLength(
                      payloadLength: payloadLength, frameCount: frameCount, pixels: width * height
                  )
            else { return nil }
            let payloadStart = reader.offset
            _ = try reader.bytes(payloadLength)
            return Chunk(
                index: index, frameCount: frameCount, durationNanoseconds: duration, width: width, height: height,
                payloadRange: payloadStart..<(payloadStart + payloadLength), rawLength: rawLength
            )
        } catch {
            reader = start
            return nil
        }
    }
}
