import Foundation

/// One emulated frame as a recording keeps it: the picture the core produced, how long the frame
/// lasted in emulated time, the buttons it ran with, the audio it produced, and, on the frame a
/// chunk starts with, the core's state before the frame ran.
public struct RecordedFrame: Equatable, Sendable {
    public let video: EmulatorVideoFrame
    public let input: EmulatorInputState
    public let samples: [StereoSample]
    /// The core's state before this frame ran. A frame that carries one starts a new chunk.
    public let state: Data?

    public init(video: EmulatorVideoFrame, input: EmulatorInputState, samples: [StereoSample], state: Data? = nil) {
        self.video = video.withoutBorder
        self.input = input
        self.samples = samples
        self.state = state
    }
}

/// What a recording says about itself before its first chunk. Everything about the game it came
/// from lives with the Capture, so the file holds only what reading it back needs.
public struct GameplayRecordingHeader: Codable, Equatable, Sendable {
    /// Audio samples per second, per channel.
    public let sampleRate: Int

    public init(sampleRate: Int) {
        self.sampleRate = sampleRate
    }
}

/// The buttons a recording keeps with each frame. A Game Boy's eight fill one byte; the Game Boy
/// Advance adds L and R, which take a second.
public enum GameplayRecordingButtons: Sendable {
    case gameBoy
    case gameBoyAdvance
}

public enum GameplayRecordingError: Error, Equatable {
    case notARecording
    case unsupportedVersion(Int)
    case damagedChunk(index: Int)
    case invalidFrame
    /// The file's header or buttons aren't the recorder's, so its chunks can't carry on with this
    /// recorder's.
    case differentHeader
}

/// The byte layout every recording shares. A recording is its header followed by chunks, and each
/// chunk can be read without the ones before it, so a recording cut short by a crash keeps every
/// chunk it finished. See docs/screen-recording.md for the full layout.
enum GameplayRecordingFormat {
    static let fileMagic = Data("PARC".utf8)
    static let chunkMagic = Data("RCHK".utf8)
    /// magic, compressed length, raw length, frame count, duration, width, height.
    static let chunkHeaderLength = 4 + 4 + 4 + 4 + 8 + 4 + 4
    /// Frames larger than a Super Game Boy's bordered screen, the largest picture a system here
    /// has, are treated as damage.
    static let maximumDimension = 256
    /// A frame's indices are 16-bit, so a chunk holds at most this many colors.
    static let maximumColors = 1 << 16
    /// Far more audio than one frame produces at any supported rate: about a third of a second
    /// at 48 kHz, where a frame makes about 800.
    static let maximumSamplesPerFrame = 1 << 14
    /// The longest state a chunk may carry, far above any core's.
    static let maximumStateBytes = 16 << 20
    /// zlib inflates at most about 1032 bytes from each compressed byte.
    static let maximumInflateRatio = 1032

    /// The most a chunk's payload can inflate to: no more than its frames, colors and state could
    /// fill, and no more than zlib could make of its compressed bytes. A header claiming more is
    /// refused.
    static func maximumRawLength(payloadLength: Int, frameCount: Int, pixels: Int) -> Int {
        let perFrame = 8 + 2 + 4 + maximumSamplesPerFrame * 4 + 4 + pixels * 2
        let shape = 4 + maximumStateBytes + maximumColors * 4 + frameCount * perFrame
        return min(shape, payloadLength * maximumInflateRatio + 64)
    }

    /// The version that says which buttons a file's frames hold. They're the only difference
    /// between versions.
    static func version(for buttons: GameplayRecordingButtons) -> UInt16 {
        switch buttons {
        case .gameBoy: 1
        case .gameBoyAdvance: 2
        }
    }

    static func buttons(forVersion version: UInt16) -> GameplayRecordingButtons? {
        switch version {
        case 1: .gameBoy
        case 2: .gameBoyAdvance
        default: nil
        }
    }

    static func inputBits(_ input: EmulatorInputState) -> UInt16 {
        var bits: UInt16 = 0
        if input.up { bits |= 1 << 0 }
        if input.down { bits |= 1 << 1 }
        if input.left { bits |= 1 << 2 }
        if input.right { bits |= 1 << 3 }
        if input.a { bits |= 1 << 4 }
        if input.b { bits |= 1 << 5 }
        if input.start { bits |= 1 << 6 }
        if input.select { bits |= 1 << 7 }
        if input.l { bits |= 1 << 8 }
        if input.r { bits |= 1 << 9 }
        return bits
    }

    static func input(_ bits: UInt16) -> EmulatorInputState {
        EmulatorInputState(
            up: bits & (1 << 0) != 0, down: bits & (1 << 1) != 0,
            left: bits & (1 << 2) != 0, right: bits & (1 << 3) != 0,
            a: bits & (1 << 4) != 0, b: bits & (1 << 5) != 0,
            start: bits & (1 << 6) != 0, select: bits & (1 << 7) != 0,
            l: bits & (1 << 8) != 0, r: bits & (1 << 9) != 0
        )
    }

    static func header(_ header: GameplayRecordingHeader, buttons: GameplayRecordingButtons) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let json = try encoder.encode(header)
        var data = fileMagic
        data.appendLittleEndian(version(for: buttons))
        data.appendLittleEndian(UInt32(json.count))
        data.append(json)
        return data
    }
}

extension Data {
    mutating func appendLittleEndian<T: FixedWidthInteger>(_ value: T) {
        Swift.withUnsafeBytes(of: value.littleEndian) { append(contentsOf: $0) }
    }
}

/// Reads little-endian values from a byte buffer, failing instead of reading past its end.
struct RecordingByteReader {
    private let data: Data
    private(set) var offset: Int

    init(_ data: Data, offset: Int = 0) {
        self.data = data
        self.offset = data.startIndex + offset
    }

    var remaining: Int { data.endIndex - offset }

    mutating func read<T: FixedWidthInteger>(_: T.Type) throws -> T {
        let size = MemoryLayout<T>.size
        guard remaining >= size else { throw GameplayRecordingError.invalidFrame }
        var value: T = 0
        for index in 0..<size {
            value |= T(data[offset + index]) << (8 * index)
        }
        offset += size
        return value
    }

    mutating func bytes(_ count: Int) throws -> Data {
        guard count >= 0, remaining >= count else { throw GameplayRecordingError.invalidFrame }
        defer { offset += count }
        return data.subdata(in: offset..<(offset + count))
    }
}
