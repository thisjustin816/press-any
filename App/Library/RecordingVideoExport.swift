import AVFoundation
import CoreMedia
import CoreVideo
import EmulationCore
import Foundation

/// Turns a recording into an H.264 and AAC movie that plays at the game's own speed, each game
/// pixel drawn as a square block with no smoothing.
struct RecordingVideoExport {
    enum ExportError: Error {
        case noFrames
        case writer(Error?)
        /// The writer stopped taking frames and never failed. Carries what was waiting and which
        /// tracks the writer would take, which is all that tells one stall from another.
        case stalled(String)
    }

    /// Raise this when a change alters the movie this writes, so movies kept from the earlier
    /// export are made again.
    static let formatVersion = 2

    /// Whether `error` came from the device running out of storage, the one failure that freeing
    /// space can fix.
    static func isOutOfSpace(_ error: Error?) -> Bool {
        guard let error else { return false }
        if case ExportError.writer(let underlying) = error { return isOutOfSpace(underlying) }
        let failure = error as NSError
        switch (failure.domain, failure.code) {
        case (NSCocoaErrorDomain, NSFileWriteOutOfSpaceError), (NSPOSIXErrorDomain, Int(ENOSPC)),
             (AVFoundationErrorDomain, AVError.Code.diskFull.rawValue):
            return true
        default:
            return isOutOfSpace(failure.userInfo[NSUnderlyingErrorKey] as? Error)
        }
    }

    /// Each game pixel becomes this many pixels a side: 640×576 for a Game Boy screen and
    /// 960×640 for a Game Boy Advance's.
    var scale = 4

    /// How many frames, and how many frames' sound, may wait before reading stops for the writer
    /// to catch up: about two seconds of play, four times the writer's interleaving.
    var queueDepth = 120

    /// Writes the recording at `recordingURL` as a movie at `movieURL`, reporting the share of
    /// frames written. Stops with `CancellationError` when the task running it is cancelled.
    func write(recordingAt recordingURL: URL, to movieURL: URL, progress: (Double) -> Void) throws {
        let reader = try GameplayRecordingReader(data: Data(contentsOf: recordingURL, options: .mappedIfSafe))
        guard let first = reader.chunks.first, reader.frameCount > 0 else { throw ExportError.noFrames }
        let width = first.width * scale
        let height = first.height * scale
        let sampleRate = reader.header.sampleRate

        let writer = try AVAssetWriter(outputURL: movieURL, fileType: .mp4)
        let video = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 8_000_000],
            AVVideoColorPropertiesKey: [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
            ],
        ])
        video.expectsMediaDataInRealTime = false
        let pixels = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: video, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height,
        ])
        let audio = AVAssetWriterInput(mediaType: .audio, outputSettings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: sampleRate,
            AVNumberOfChannelsKey: 2,
            AVEncoderBitRateKey: 192_000,
        ])
        audio.expectsMediaDataInRealTime = false
        guard writer.canAdd(video), writer.canAdd(audio) else { throw ExportError.writer(nil) }
        writer.add(video)
        writer.add(audio)
        let audioFormat = try Self.audioFormat(sampleRate: sampleRate)
        guard writer.startWriting() else { throw ExportError.writer(writer.error) }
        writer.startSession(atSourceTime: .zero)

        var videoNanoseconds: UInt64 = 0
        var audioFrames: Int64 = 0
        var written = 0
        var queue = Queue(video: video, pixels: pixels, audio: audio, writer: writer, width: width, height: height)
        do {
            try reader.forEachFrame { frame in
                try Task.checkCancellation()
                queue.frames.append((frame.video, CMTime(value: Int64(videoNanoseconds), timescale: 1_000_000_000)))
                videoNanoseconds &+= frame.video.emulatedNanoseconds
                var samples = frame.samples
                // The writer keeps its tracks level, so a frame without sound gets silence for its
                // length: otherwise the writer waits for sound that isn't coming, and the sound
                // after it would play early. Sound that runs short of its frames for more than a
                // tenth of a second gets the same; a smaller shortfall evens out over the next
                // frames, where padding every frame would put clicks between them.
                let end = Int64(videoNanoseconds * UInt64(sampleRate) / 1_000_000_000)
                let behind = end - audioFrames - Int64(samples.count)
                if samples.isEmpty || behind > Int64(sampleRate / 10) {
                    samples += Array(repeating: StereoSample(left: 0, right: 0), count: Int(max(0, behind)))
                }
                if !samples.isEmpty {
                    queue.sounds.append(try Self.audioBuffer(
                        samples, startingAt: audioFrames, sampleRate: sampleRate, format: audioFormat
                    ))
                    audioFrames += Int64(samples.count)
                }
                try queue.drain(keeping: queueDepth)
                written += 1
                progress(Double(written) / Double(reader.frameCount))
            }
            try queue.drain(keeping: 0)
        } catch {
            writer.cancelWriting()
            try? FileManager.default.removeItem(at: movieURL)
            throw error
        }
        // The last frame lasts its own length rather than stopping as it appears.
        writer.endSession(atSourceTime: CMTime(value: Int64(videoNanoseconds), timescale: 1_000_000_000))
        let finished = DispatchSemaphore(value: 0)
        writer.finishWriting { finished.signal() }
        // Finishing a long movie takes a while, and Cancel still stops it then.
        while finished.wait(timeout: .now() + 0.1) == .timedOut {
            guard Task.isCancelled else { continue }
            // Cancelling blocks until the writer has stopped and removed its file, so a retry
            // writing to the same place can't be disturbed by this one.
            if writer.status == .writing { writer.cancelWriting() }
            try? FileManager.default.removeItem(at: movieURL)
            throw CancellationError()
        }
        guard writer.status == .completed else {
            try? FileManager.default.removeItem(at: movieURL)
            throw ExportError.writer(writer.error)
        }
    }

    private static func pixelBuffer(from pool: CVPixelBufferPool?, width: Int, height: Int) throws -> CVPixelBuffer {
        var buffer: CVPixelBuffer?
        if let pool {
            CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &buffer)
        } else {
            CVPixelBufferCreate(kCFAllocatorDefault, width, height, kCVPixelFormatType_32BGRA, nil, &buffer)
        }
        guard let buffer else { throw ExportError.writer(nil) }
        return buffer
    }

    /// Nearest-neighbor scaling, so a game pixel stays one solid block.
    private static func draw(_ frame: EmulatorVideoFrame, into buffer: CVPixelBuffer) {
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let base = CVPixelBufferGetBaseAddress(buffer) else { return }
        let width = CVPixelBufferGetWidth(buffer)
        let height = CVPixelBufferGetHeight(buffer)
        let rowBytes = CVPixelBufferGetBytesPerRow(buffer)
        frame.bgra8888.withUnsafeBytes { bytes in
            let source = bytes.bindMemory(to: UInt32.self)
            guard source.count >= frame.width * frame.height else { return }
            var previousSourceRow = -1
            for y in 0..<height {
                let row = base.advanced(by: y * rowBytes)
                let sourceRow = y * frame.height / height
                if sourceRow == previousSourceRow {
                    row.copyMemory(from: base.advanced(by: (y - 1) * rowBytes), byteCount: width * 4)
                    continue
                }
                previousSourceRow = sourceRow
                let pixels = row.assumingMemoryBound(to: UInt32.self)
                let sourceStart = sourceRow * frame.width
                for x in 0..<width { pixels[x] = source[sourceStart + x * frame.width / width] }
            }
        }
    }

    /// Frames and sound waiting for the writer. The writer interleaves its inputs in chunks of
    /// about half a second, so it can hold one back until the other has run that far ahead; each
    /// is appended as soon as it is ready, and frames wait at the game's size, so the one held
    /// back can fall well behind without stopping the reading that feeds the other.
    private struct Queue {
        /// The most of either that may wait while the writer asks for the other: ten seconds of
        /// play, about 55 MB of Game Boy frames or 92 MB of Game Boy Advance ones. Past it the
        /// writer is holding a track for a reason reading can't fix.
        static let ceiling = 600
        /// How long the writer may take nothing before export gives up. Once it has everything it
        /// is waiting for, only the encoder holds it, and a busy device or simulator can keep the
        /// encoder from taking a frame for well over ten seconds without anything being wrong.
        static let patience: TimeInterval = 30

        let video: AVAssetWriterInput
        let pixels: AVAssetWriterInputPixelBufferAdaptor
        let audio: AVAssetWriterInput
        let writer: AVAssetWriter
        let width: Int
        let height: Int
        var frames: [(EmulatorVideoFrame, CMTime)] = []
        var sounds: [CMSampleBuffer] = []

        /// Appends until no more than `limit` of each wait, or until the writer wants a track
        /// that has nothing waiting. With a limit of zero, each input is marked finished once it
        /// has nothing left, which frees the writer to take the other's.
        mutating func drain(keeping limit: Int) throws {
            var deadline = Date().addingTimeInterval(Queue.patience)
            var videoFinished = false, audioFinished = false
            while frames.count > limit || sounds.count > limit {
                var progressed = false
                if let frame = frames.first, video.isReadyForMoreMediaData {
                    let buffer = try RecordingVideoExport.pixelBuffer(from: pixels.pixelBufferPool, width: width, height: height)
                    RecordingVideoExport.draw(frame.0, into: buffer)
                    guard pixels.append(buffer, withPresentationTime: frame.1) else { throw ExportError.writer(writer.error) }
                    frames.removeFirst()
                    progressed = true
                }
                if let sound = sounds.first, audio.isReadyForMoreMediaData {
                    guard audio.append(sound) else { throw ExportError.writer(writer.error) }
                    sounds.removeFirst()
                    progressed = true
                }
                if limit == 0 {
                    if frames.isEmpty, !videoFinished { video.markAsFinished(); videoFinished = true }
                    if sounds.isEmpty, !audioFinished { audio.markAsFinished(); audioFinished = true }
                }
                if progressed {
                    deadline = Date().addingTimeInterval(Queue.patience)
                    continue
                }
                if writer.status == .failed { throw ExportError.writer(writer.error) }
                try Task.checkCancellation()
                let wantsFrames = video.isReadyForMoreMediaData, wantsSound = audio.isReadyForMoreMediaData
                // A track the writer would take, with nothing waiting for it, is the one the
                // writer may be holding the other back for. Only reading brings more of it, so
                // waiting here for the held track to drain would leave each waiting on the other.
                if limit > 0, max(frames.count, sounds.count) < Queue.ceiling,
                   (frames.isEmpty && wantsFrames) || (sounds.isEmpty && wantsSound) {
                    return
                }
                guard Date() < deadline else {
                    throw ExportError.stalled(
                        "\(frames.count) frames waiting, writer \(wantsFrames ? "taking" : "holding") them; "
                            + "\(sounds.count) sounds waiting, writer \(wantsSound ? "taking" : "holding") them; "
                            + (limit == 0 ? "finishing" : "reading")
                    )
                }
                Thread.sleep(forTimeInterval: 0.002)
            }
            if limit == 0 {
                if !videoFinished { video.markAsFinished() }
                if !audioFinished { audio.markAsFinished() }
            }
        }
    }

    /// 16-bit stereo, left then right, as the recording keeps it.
    private static func audioFormat(sampleRate: Int) throws -> CMAudioFormatDescription {
        var description = AudioStreamBasicDescription(
            mSampleRate: Double(sampleRate), mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kLinearPCMFormatFlagIsSignedInteger | kLinearPCMFormatFlagIsPacked,
            mBytesPerPacket: 4, mFramesPerPacket: 1, mBytesPerFrame: 4, mChannelsPerFrame: 2, mBitsPerChannel: 16, mReserved: 0
        )
        var format: CMAudioFormatDescription?
        let status = CMAudioFormatDescriptionCreate(
            allocator: kCFAllocatorDefault, asbd: &description, layoutSize: 0, layout: nil,
            magicCookieSize: 0, magicCookie: nil, extensions: nil, formatDescriptionOut: &format
        )
        guard status == noErr, let format else { throw ExportError.writer(nil) }
        return format
    }

    private static func audioBuffer(
        _ samples: [StereoSample], startingAt frame: Int64, sampleRate: Int, format: CMAudioFormatDescription
    ) throws -> CMSampleBuffer {
        var interleaved: [Int16] = []
        interleaved.reserveCapacity(samples.count * 2)
        for sample in samples {
            interleaved.append(sample.left)
            interleaved.append(sample.right)
        }
        let byteCount = interleaved.count * MemoryLayout<Int16>.size
        var block: CMBlockBuffer?
        var status = CMBlockBufferCreateWithMemoryBlock(
            allocator: kCFAllocatorDefault, memoryBlock: nil, blockLength: byteCount, blockAllocator: kCFAllocatorDefault,
            customBlockSource: nil, offsetToData: 0, dataLength: byteCount, flags: kCMBlockBufferAssureMemoryNowFlag,
            blockBufferOut: &block
        )
        guard status == kCMBlockBufferNoErr, let block else { throw ExportError.writer(nil) }
        status = interleaved.withUnsafeBytes { bytes in
            CMBlockBufferReplaceDataBytes(with: bytes.baseAddress!, blockBuffer: block, offsetIntoDestination: 0, dataLength: byteCount)
        }
        guard status == kCMBlockBufferNoErr else { throw ExportError.writer(nil) }
        var buffer: CMSampleBuffer?
        status = CMAudioSampleBufferCreateReadyWithPacketDescriptions(
            allocator: kCFAllocatorDefault, dataBuffer: block, formatDescription: format, sampleCount: samples.count,
            presentationTimeStamp: CMTime(value: frame, timescale: CMTimeScale(sampleRate)), packetDescriptions: nil,
            sampleBufferOut: &buffer
        )
        guard status == noErr, let buffer else { throw ExportError.writer(nil) }
        return buffer
    }
}
