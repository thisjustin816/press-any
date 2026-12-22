import CZlib
import Foundation

/// Builds one chunk a frame at a time. Each frame's pixels become 16-bit indices into the colors
/// the chunk has seen, XORed with the frame before, so a still picture costs almost nothing once
/// deflated. The deflate stream is fed as frames arrive, so a chunk never holds its raw frames.
/// Use one encoder from one thread at a time.
final class RecordingChunkEncoder {
    let width: Int
    let height: Int
    private let buttons: GameplayRecordingButtons
    private(set) var frameCount = 0
    private(set) var durationNanoseconds: UInt64 = 0
    private var stream: Deflater
    private var rawLength = 0
    private var indexByColor: [UInt32: UInt16] = [:]
    private var previousIndices: [UInt16]

    init(width: Int, height: Int, buttons: GameplayRecordingButtons, state: Data?) throws {
        guard (1...GameplayRecordingFormat.maximumDimension).contains(width),
              (1...GameplayRecordingFormat.maximumDimension).contains(height),
              (state?.count ?? 0) <= GameplayRecordingFormat.maximumStateBytes
        else { throw GameplayRecordingError.invalidFrame }
        self.width = width
        self.height = height
        self.buttons = buttons
        previousIndices = Array(repeating: 0, count: width * height)
        stream = try Deflater()
        var section = Data()
        section.appendLittleEndian(UInt32(state?.count ?? 0))
        if let state { section.append(state) }
        try feed(section)
    }

    /// Adds the frame, or returns false and changes nothing when it belongs in a new chunk: it
    /// carries a state, its size differs, or its new colors would overflow the chunk's indices.
    func append(_ frame: RecordedFrame) throws -> Bool {
        let video = frame.video
        guard video.width == width, video.height == height, video.bgra8888.count == width * height * 4,
              frame.state == nil || frameCount == 0,
              frame.samples.count <= GameplayRecordingFormat.maximumSamplesPerFrame
        else { return false }

        var newColors: [UInt32] = []
        var indices = [UInt16](repeating: 0, count: width * height)
        var additions: [UInt32: UInt16] = [:]
        let available = GameplayRecordingFormat.maximumColors - indexByColor.count
        var overflowed = false
        video.bgra8888.withUnsafeBytes { raw in
            var lastColor: UInt32?
            var lastIndex: UInt16 = 0
            for pixel in 0..<(width * height) {
                let color = raw.loadUnaligned(fromByteOffset: pixel * 4, as: UInt32.self)
                if color != lastColor {
                    if let known = indexByColor[color] ?? additions[color] {
                        lastIndex = known
                    } else {
                        guard newColors.count < available else { overflowed = true; return }
                        lastIndex = UInt16(indexByColor.count + newColors.count)
                        additions[color] = lastIndex
                        newColors.append(color)
                    }
                    lastColor = color
                }
                indices[pixel] = lastIndex
            }
        }
        guard !overflowed else { return false }
        indexByColor.merge(additions) { current, _ in current }

        var record = Data(capacity: 32 + frame.samples.count * 4 + newColors.count * 4 + indices.count * 2)
        record.appendLittleEndian(video.emulatedNanoseconds)
        let bits = GameplayRecordingFormat.inputBits(frame.input)
        switch buttons {
        case .gameBoy: record.append(UInt8(truncatingIfNeeded: bits))
        case .gameBoyAdvance: record.appendLittleEndian(bits)
        }
        record.appendLittleEndian(UInt32(frame.samples.count))
        for sample in frame.samples {
            record.appendLittleEndian(sample.left)
            record.appendLittleEndian(sample.right)
        }
        record.appendLittleEndian(UInt32(newColors.count))
        for color in newColors { record.appendLittleEndian(color) }
        for pixel in 0..<indices.count {
            record.appendLittleEndian(indices[pixel] ^ previousIndices[pixel])
        }
        try feed(record)
        previousIndices = indices
        frameCount += 1
        durationNanoseconds &+= video.emulatedNanoseconds
        return true
    }

    /// The chunk's bytes: its uncompressed header, then the deflated frames.
    func finish() throws -> RecordingChunk {
        let payload = try stream.finish()
        var data = GameplayRecordingFormat.chunkMagic
        data.appendLittleEndian(UInt32(payload.count))
        data.appendLittleEndian(UInt32(rawLength))
        data.appendLittleEndian(UInt32(frameCount))
        data.appendLittleEndian(durationNanoseconds)
        data.appendLittleEndian(UInt32(width))
        data.appendLittleEndian(UInt32(height))
        data.append(payload)
        return RecordingChunk(data: data, frameCount: frameCount, durationNanoseconds: durationNanoseconds)
    }

    private func feed(_ bytes: Data) throws {
        rawLength += bytes.count
        try stream.write(bytes)
    }
}

/// A finished chunk, ready to be written after a recording's header or another chunk.
public struct RecordingChunk: Equatable, Sendable {
    public let data: Data
    public let frameCount: Int
    public let durationNanoseconds: UInt64
}

/// Reads one chunk's frames back, in order.
enum RecordingChunkDecoder {
    /// Hands each frame to `body` until it returns false. An error `body` throws comes out as it
    /// is; anything wrong with the chunk comes out as `damagedChunk`.
    static func forEachFrame(
        payload: Data, rawLength: Int, frameCount: Int, width: Int, height: Int,
        buttons: GameplayRecordingButtons, chunkIndex: Int,
        _ body: (RecordedFrame) throws -> Bool
    ) throws {
        let raw: Data
        do { raw = try inflate(payload, rawLength: rawLength) } catch {
            throw GameplayRecordingError.damagedChunk(index: chunkIndex)
        }
        do {
            var reader = RecordingByteReader(raw)
            let stateLength = Int(try reader.read(UInt32.self))
            guard stateLength <= GameplayRecordingFormat.maximumStateBytes else { throw GameplayRecordingError.invalidFrame }
            var state: Data? = stateLength > 0 ? try reader.bytes(stateLength) : nil
            var palette: [UInt32] = []
            let pixels = width * height
            var indices = [UInt16](repeating: 0, count: pixels)
            for _ in 0..<frameCount {
                let duration = try reader.read(UInt64.self)
                let bits = switch buttons {
                case .gameBoy: UInt16(try reader.read(UInt8.self))
                case .gameBoyAdvance: try reader.read(UInt16.self)
                }
                let sampleCount = Int(try reader.read(UInt32.self))
                guard sampleCount <= GameplayRecordingFormat.maximumSamplesPerFrame else {
                    throw GameplayRecordingError.invalidFrame
                }
                var samples: [StereoSample] = []
                samples.reserveCapacity(sampleCount)
                for _ in 0..<sampleCount {
                    samples.append(StereoSample(left: try reader.read(Int16.self), right: try reader.read(Int16.self)))
                }
                let colorCount = Int(try reader.read(UInt32.self))
                guard palette.count + colorCount <= GameplayRecordingFormat.maximumColors else {
                    throw GameplayRecordingError.invalidFrame
                }
                for _ in 0..<colorCount { palette.append(try reader.read(UInt32.self)) }
                var bgra = Data(count: pixels * 4)
                try bgra.withUnsafeMutableBytes { out in
                    for pixel in 0..<pixels {
                        let index = indices[pixel] ^ (try reader.read(UInt16.self))
                        guard Int(index) < palette.count else { throw GameplayRecordingError.invalidFrame }
                        indices[pixel] = index
                        out.storeBytes(of: palette[Int(index)], toByteOffset: pixel * 4, as: UInt32.self)
                    }
                }
                let frame = RecordedFrame(
                    video: EmulatorVideoFrame(width: width, height: height, bgra8888: bgra, emulatedNanoseconds: duration),
                    input: GameplayRecordingFormat.input(bits), samples: samples, state: state
                )
                state = nil
                let more: Bool
                do { more = try body(frame) } catch { throw CallerError(error: error) }
                guard more else { return }
            }
        } catch let error as CallerError {
            throw error.error
        } catch {
            throw GameplayRecordingError.damagedChunk(index: chunkIndex)
        }
    }

    private struct CallerError: Error {
        let error: Error
    }

    /// Inflates exactly `rawLength` bytes. The output grows only as zlib fills it, so a header
    /// claiming more than its payload holds costs no more memory than the payload produces.
    private static func inflate(_ input: Data, rawLength: Int) throws -> Data {
        var stream = z_stream()
        guard inflateInit_(&stream, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK else {
            throw GameplayRecordingError.invalidFrame
        }
        defer { inflateEnd(&stream) }
        var output = Data(count: min(max(rawLength, 1), 1 << 16))
        var status: Int32 = Z_OK
        try input.withUnsafeBytes { source in
            stream.next_in = UnsafeMutablePointer(mutating: source.bindMemory(to: Bytef.self).baseAddress)
            stream.avail_in = uInt(input.count)
            while status != Z_STREAM_END {
                let produced = Int(stream.total_out)
                if produced == output.count {
                    // zlib may stop at a buffer of exactly rawLength before reading its trailer, so
                    // it gets one spare byte; filling that means the header lied.
                    guard output.count <= rawLength else { throw GameplayRecordingError.invalidFrame }
                    output.count = output.count < rawLength ? min(output.count * 2, rawLength) : rawLength + 1
                }
                status = output.withUnsafeMutableBytes { destination in
                    stream.next_out = destination.bindMemory(to: Bytef.self).baseAddress! + produced
                    stream.avail_out = uInt(destination.count - produced)
                    return CZlib.inflate(&stream, Z_NO_FLUSH)
                }
                guard status == Z_OK || status == Z_STREAM_END else { throw GameplayRecordingError.invalidFrame }
                if status == Z_OK, stream.avail_in == 0, Int(stream.total_out) < output.count {
                    throw GameplayRecordingError.invalidFrame
                }
            }
        }
        guard Int(stream.total_out) == rawLength, stream.avail_in == 0 else { throw GameplayRecordingError.invalidFrame }
        output.count = rawLength
        return output
    }
}

/// A zlib deflate stream that grows its output as input arrives.
private final class Deflater {
    private var stream = z_stream()
    private var output = Data()
    private var finished = false

    init() throws {
        // Level 6, zlib's default, compresses a Game Boy frame's indices nearly as well as 9 at a
        // fraction of the time.
        guard deflateInit_(&stream, 6, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK else {
            throw GameplayRecordingError.invalidFrame
        }
    }

    deinit { if !finished { deflateEnd(&stream) } }

    func write(_ bytes: Data) throws {
        try run(bytes, flush: Z_NO_FLUSH)
    }

    func finish() throws -> Data {
        try run(Data(), flush: Z_FINISH)
        deflateEnd(&stream)
        finished = true
        return output
    }

    private func run(_ bytes: Data, flush: Int32) throws {
        var buffer = [Bytef](repeating: 0, count: 64 * 1024)
        try bytes.withUnsafeBytes { source in
            stream.next_in = UnsafeMutablePointer(mutating: source.bindMemory(to: Bytef.self).baseAddress)
            stream.avail_in = uInt(bytes.count)
            while true {
                let status: Int32 = buffer.withUnsafeMutableBufferPointer { out in
                    stream.next_out = out.baseAddress
                    stream.avail_out = uInt(out.count)
                    return deflate(&stream, flush)
                }
                let produced = buffer.count - Int(stream.avail_out)
                if produced > 0 { output.append(contentsOf: buffer[0..<produced]) }
                if flush == Z_FINISH {
                    if status == Z_STREAM_END { break }
                    guard status == Z_OK || status == Z_BUF_ERROR else { throw GameplayRecordingError.invalidFrame }
                } else {
                    guard status == Z_OK || status == Z_BUF_ERROR else { throw GameplayRecordingError.invalidFrame }
                    if stream.avail_in == 0, stream.avail_out != 0 { break }
                }
            }
            stream.next_in = nil
        }
    }
}
