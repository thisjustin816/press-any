@testable import EmulationCore
import Foundation
import XCTest

final class GameplayRecordingTests: XCTestCase {
    private let header = GameplayRecordingHeader(sampleRate: 48_000)
    private let frameNanoseconds: UInt64 = 16_742_706

    /// A frame of four shades with a moving bar, so consecutive frames differ in a few columns.
    private func frame(_ n: Int, width: Int = 160, height: Int = 144, state: Data? = nil, unique: Bool = false) -> RecordedFrame {
        var bgra = Data(count: width * height * 4)
        bgra.withUnsafeMutableBytes { out in
            for pixel in 0..<(width * height) {
                let color: UInt32
                if unique {
                    color = UInt32(n * width * height + pixel) | 0xFF00_0000
                } else {
                    let shade = UInt32(((pixel % width) + n) / 8 % 4) * 0x55
                    color = 0xFF00_0000 | shade << 16 | shade << 8 | shade
                }
                out.storeBytes(of: color, toByteOffset: pixel * 4, as: UInt32.self)
            }
        }
        let samples = (0..<(800 + n % 3)).map { StereoSample(left: Int16(truncatingIfNeeded: n * 7 + $0), right: Int16(truncatingIfNeeded: -$0)) }
        return RecordedFrame(
            video: EmulatorVideoFrame(width: width, height: height, bgra8888: bgra, emulatedNanoseconds: frameNanoseconds),
            input: EmulatorInputState(up: n % 2 == 0, a: n % 3 == 0, select: n % 5 == 0),
            samples: samples, state: state
        )
    }

    private func record(_ frames: [RecordedFrame], recent: UInt64 = 0) throws -> Data {
        let recorder = GameplayRecorder(header: header, recentNanoseconds: recent)
        var file = try recorder.start(includingRecent: false)
        for frame in frames { file.append(try recorder.append(frame)) }
        file.append(try recorder.stop())
        return file
    }

    private func readAll(_ data: Data) throws -> [RecordedFrame] {
        var frames: [RecordedFrame] = []
        try GameplayRecordingReader(data: data).forEachFrame { frames.append($0) }
        return frames
    }

    /// Compares frames without printing their pixels and audio when they differ.
    private func assertFrames(_ actual: [RecordedFrame], _ expected: [RecordedFrame], _ message: String = "", line: UInt = #line) {
        XCTAssertEqual(actual.count, expected.count, "frame count. \(message)", line: line)
        if let first = zip(actual, expected).enumerated().first(where: { $0.element.0 != $0.element.1 })?.offset {
            XCTFail("frame \(first) differs. \(message)", line: line)
        }
    }

    func testEveryFrameComesBackExactlyWithItsInputAudioAndState() throws {
        let state = Data("state".utf8)
        let frames = (0..<90).map { frame($0, state: $0 == 0 || $0 == 60 ? state : nil) }
        let file = try record(frames)

        let reader = try GameplayRecordingReader(data: file)
        XCTAssertEqual(reader.header, header)
        XCTAssertEqual(reader.chunks.map(\.frameCount), [60, 30], "a frame with a state starts a chunk")
        XCTAssertEqual(reader.durationNanoseconds, frameNanoseconds * 90)
        assertFrames(try readAll(file), frames)
    }

    func testAGameBoyAdvanceRecordingKeepsLAndR() throws {
        let inputs: [EmulatorInputState] = [.init(l: true), .init(r: true), .init(right: true, select: true, l: true, r: true), .init()]
        let frames = inputs.enumerated().map { n, input in
            let picture = frame(n, width: 240, height: 160, state: n == 0 ? Data([1]) : nil)
            return RecordedFrame(video: picture.video, input: input, samples: picture.samples, state: picture.state)
        }
        let recorder = GameplayRecorder(header: header, buttons: .gameBoyAdvance, recentNanoseconds: 0)
        var file = try recorder.start(includingRecent: false)
        for frame in frames { file.append(try recorder.append(frame)) }
        file.append(try recorder.stop())

        XCTAssertEqual(file[4], 2, "a version older apps refuse instead of misreading")
        XCTAssertEqual(try GameplayRecordingReader(data: file).buttons, .gameBoyAdvance)
        let read = try readAll(file)
        XCTAssertEqual(read.map(\.input), inputs)
        assertFrames(read, frames)
    }

    func testAGameBoyRecordingStaysInTheFirstVersion() throws {
        let file = try record([frame(0)])
        XCTAssertEqual(file[4], 1)
        XCTAssertEqual(try GameplayRecordingReader(data: file).buttons, .gameBoy)
    }

    func testTheFirstFrameReadsAloneAndACallersErrorComesBackUnchanged() throws {
        let frames = (0..<30).map { frame($0, state: $0 == 0 ? Data("state".utf8) : nil) }
        let reader = try GameplayRecordingReader(data: record(frames))
        XCTAssertEqual(try reader.firstFrame(), frames[0])
        XCTAssertNil(try GameplayRecordingReader(data: record([])).firstFrame())

        struct Stop: Error, Equatable {}
        var seen = 0
        XCTAssertThrowsError(try reader.forEachFrame { _ in
            seen += 1
            if seen == 3 { throw Stop() }
        }) { XCTAssertEqual($0 as? Stop, Stop(), "not reported as a damaged chunk") }
        XCTAssertEqual(seen, 3)
    }

    func testStillAndScrollingFramesCompressFarBelowTheirRawSize() throws {
        let file = try record((0..<60).map { frame($0) })
        let raw = 60 * 160 * 144 * 4
        XCTAssertLessThan(file.count, raw / 20, "video and audio for a second of play")
    }

    func testAChunkClosesWhenTheFrameSizeChangesOrItsColorsRunOut() throws {
        let sized = [frame(0), frame(1, width: 256, height: 224), frame(2, width: 256, height: 224)]
        XCTAssertEqual(try GameplayRecordingReader(data: record(sized)).chunks.map(\.frameCount), [1, 2])

        // Each frame brings 23,040 new colors, so the third would pass 65,536.
        let colorful = (0..<3).map { frame($0, unique: true) }
        let file = try record(colorful)
        XCTAssertEqual(try GameplayRecordingReader(data: file).chunks.map(\.frameCount), [2, 1])
        assertFrames(try readAll(file), colorful)
    }

    func testAChunkClosesAtItsFrameLimitWithoutAState() throws {
        let file = try record((0..<(GameplayRecorder.maximumChunkFrames + 5)).map { frame($0) })
        XCTAssertEqual(try GameplayRecordingReader(data: file).chunks.map(\.frameCount), [GameplayRecorder.maximumChunkFrames, 5])
    }

    func testARecordingCutShortKeepsEveryFinishedChunk() throws {
        let frames = (0..<30).map { frame($0, state: $0 % 10 == 0 ? Data([1]) : nil) }
        let file = try record(frames)
        let cut = file.prefix(file.count - 10)
        let reader = try GameplayRecordingReader(data: cut)
        XCTAssertEqual(reader.chunks.map(\.frameCount), [10, 10])
        assertFrames(try readAll(Data(cut)), Array(frames.prefix(20)))
    }

    func testFinishingTheOpenChunkPutsEveryFrameSoFarInTheFile() throws {
        let frames = (0..<25).map { frame($0, state: $0 == 0 ? Data([1]) : nil) }
        let recorder = GameplayRecorder(header: header, recentNanoseconds: 0)
        var file = try recorder.start(includingRecent: false)
        for frame in frames.prefix(15) { file.append(try recorder.append(frame)) }

        file.append(try recorder.finishChunk())
        assertFrames(try readAll(file), Array(frames.prefix(15)), "a recording ended here keeps every frame")
        XCTAssertEqual(try recorder.finishChunk(), Data(), "an empty chunk adds nothing")

        for frame in frames.dropFirst(15) { file.append(try recorder.append(frame)) }
        file.append(try recorder.stop())
        assertFrames(try readAll(file), frames)
        XCTAssertEqual(recorder.recordedNanoseconds, 0)
    }

    func testAResumedRecordingCarriesOnAfterItsLastWholeChunkWithItsTimeSoFar() throws {
        let frames = (0..<25).map { frame($0, state: $0 == 0 || $0 == 15 ? Data([UInt8($0)]) : nil) }
        let first = GameplayRecorder(header: header, recentNanoseconds: 0)
        var written = try first.start(includingRecent: false)
        for frame in frames.prefix(15) { written.append(try first.append(frame)) }
        written.append(try first.finishChunk())
        // The start of a chunk the app was writing when it ended.
        _ = try first.append(frame(99, state: Data([9])))
        written.append(try first.finishChunk().prefix(40))
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).recording")
        defer { try? FileManager.default.removeItem(at: url) }
        try written.write(to: url)

        let reopened = GameplayRecorder(header: header, recentNanoseconds: 0)
        let file = try reopened.resume(fileAt: url)
        XCTAssertTrue(reopened.isRecording)
        XCTAssertEqual(reopened.recordedNanoseconds, frameNanoseconds * 15, "the time counts on from the file's")
        for frame in frames.dropFirst(15) { try file.write(contentsOf: reopened.append(frame)) }
        try file.write(contentsOf: reopened.stop())
        try file.close()

        let data = try Data(contentsOf: url)
        XCTAssertEqual(try GameplayRecordingReader(data: data).chunks.map(\.frameCount), [15, 10], "one header, and the cut chunk is gone")
        assertFrames(try readAll(data), frames)
    }

    func testAFileWithAnotherHeaderIsNotResumed() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).recording")
        defer { try? FileManager.default.removeItem(at: url) }
        let original = try record((0..<3).map { frame($0, state: $0 == 0 ? Data([1]) : nil) })
        try original.write(to: url)
        let other = GameplayRecorder(header: GameplayRecordingHeader(sampleRate: 32_768), recentNanoseconds: 0)
        XCTAssertThrowsError(try other.resume(fileAt: url)) { XCTAssertEqual($0 as? GameplayRecordingError, .differentHeader) }
        XCTAssertFalse(other.isRecording)
        let advance = GameplayRecorder(header: header, buttons: .gameBoyAdvance, recentNanoseconds: 0)
        XCTAssertThrowsError(try advance.resume(fileAt: url), "its chunks would hold other buttons") {
            XCTAssertEqual($0 as? GameplayRecordingError, .differentHeader)
        }
        XCTAssertEqual(try Data(contentsOf: url), original, "the file is left as it was")
    }

    func testFinishingTheOpenChunkWhileNothingRecordsKeepsTheRecentBuffer() throws {
        let recorder = GameplayRecorder(header: header, recentNanoseconds: 10 * frameNanoseconds)
        for n in 0..<5 { _ = try recorder.append(frame(n)) }
        XCTAssertEqual(try recorder.finishChunk(), Data())
        XCTAssertEqual(recorder.recentAvailableNanoseconds, 5 * frameNanoseconds)
    }

    func testAChunkHeaderClaimingMoreThanItsPayloadCanHoldIsRefusedBeforeAnyAllocation() throws {
        let file = try record((0..<20).map { frame($0, state: $0 % 10 == 0 ? Data([1]) : nil) })
        let second = try GameplayRecordingReader(data: file).chunks[1]
        // The header's raw length sits 8 bytes in, its frame count 12 bytes in.
        let header = second.payloadRange.lowerBound - GameplayRecordingFormat.chunkHeaderLength
        for (offset, value) in [(8, UInt32.max), (12, UInt32(GameplayRecorder.maximumChunkFrames + 1))] {
            var forged = file
            withUnsafeBytes(of: value.littleEndian) { forged.replaceSubrange((header + offset)..<(header + offset + 4), with: $0) }
            XCTAssertEqual(try GameplayRecordingReader(data: forged).chunks.map(\.frameCount), [10], "offset \(offset)")
        }
    }

    func testAChunkWhosePayloadInflatesToOtherThanItsHeaderSaysIsDamaged() throws {
        let file = try record((0..<20).map { frame($0, state: $0 % 10 == 0 ? Data([1]) : nil) })
        let second = try GameplayRecordingReader(data: file).chunks[1]
        let header = second.payloadRange.lowerBound - GameplayRecordingFormat.chunkHeaderLength
        for delta in [-1, 1] {
            var forged = file
            let value = UInt32(second.rawLength + delta).littleEndian
            withUnsafeBytes(of: value) { forged.replaceSubrange((header + 8)..<(header + 12), with: $0) }
            let reader = try GameplayRecordingReader(data: forged)
            XCTAssertNoThrow(try reader.frames(in: reader.chunks[0]))
            XCTAssertThrowsError(try reader.frames(in: reader.chunks[1]), "delta \(delta)") {
                XCTAssertEqual($0 as? GameplayRecordingError, .damagedChunk(index: 1))
            }
        }
    }

    func testAChunkWithBytesAfterItsCompressedStreamIsDamaged() throws {
        let file = try record((0..<20).map { frame($0, state: $0 % 10 == 0 ? Data([1]) : nil) })
        let second = try GameplayRecordingReader(data: file).chunks[1]
        let header = second.payloadRange.lowerBound - GameplayRecordingFormat.chunkHeaderLength
        var forged = file
        forged.insert(0, at: second.payloadRange.upperBound)
        let length = UInt32(second.payloadRange.count + 1).littleEndian
        withUnsafeBytes(of: length) { forged.replaceSubrange((header + 4)..<(header + 8), with: $0) }
        let reader = try GameplayRecordingReader(data: forged)
        XCTAssertThrowsError(try reader.frames(in: reader.chunks[1])) {
            XCTAssertEqual($0 as? GameplayRecordingError, .damagedChunk(index: 1))
        }
    }

    func testAChunkThatInflatesToExactlyAFullBufferReadsBack() throws {
        // One 16×16 frame of two colors and 800 samples adds 3,737 bytes to the 4-byte state length.
        for target in [1 << 16, 1 << 17] {
            let state = Data(repeating: 0x5A, count: target - 4 - 3_737)
            let file = try record([frame(0, width: 16, height: 16, state: state)])
            let reader = try GameplayRecordingReader(data: file)
            XCTAssertEqual(reader.chunks.map(\.rawLength), [target])
            XCTAssertEqual(try reader.frames(in: reader.chunks[0]).first?.state, state, "\(target)")
        }
    }

    func testADamagedChunkIsReportedByIndex() throws {
        var file = try record((0..<20).map { frame($0, state: $0 % 10 == 0 ? Data([1]) : nil) })
        let reader = try GameplayRecordingReader(data: file)
        let payload = reader.chunks[1].payloadRange
        file[payload.lowerBound + payload.count / 2] ^= 0xFF
        let damaged = try GameplayRecordingReader(data: file)
        XCTAssertNoThrow(try damaged.frames(in: damaged.chunks[0]))
        XCTAssertThrowsError(try damaged.frames(in: damaged.chunks[1])) {
            XCTAssertEqual($0 as? GameplayRecordingError, .damagedChunk(index: 1))
        }
    }

    func testOtherFilesAndLaterVersionsAreRefused() throws {
        XCTAssertThrowsError(try GameplayRecordingReader(data: Data("not a recording".utf8))) {
            XCTAssertEqual($0 as? GameplayRecordingError, .notARecording)
        }
        var file = try record([frame(0)])
        file[4] = 9
        XCTAssertThrowsError(try GameplayRecordingReader(data: file)) {
            XCTAssertEqual($0 as? GameplayRecordingError, .unsupportedVersion(9))
        }
    }

    func testTheRecentBufferStartsARecordingBeforeItWasAskedFor() throws {
        let second = frameNanoseconds * 60
        let recorder = GameplayRecorder(header: header, recentNanoseconds: 2 * second)
        let frames = (0..<400).map { frame($0, state: $0 % 60 == 0 ? Data([UInt8($0 / 60)]) : nil) }
        // Nothing comes back while only the buffer is filling.
        for frame in frames.prefix(330) { XCTAssertEqual(try recorder.append(frame), Data()) }
        XCTAssertEqual(recorder.recentAvailableNanoseconds, frameNanoseconds * (120 + 30), "two whole chunks and the open one")

        var file = try recorder.start(includingRecent: true)
        for frame in frames.suffix(70) { file.append(try recorder.append(frame)) }
        XCTAssertEqual(recorder.recordedNanoseconds, frameNanoseconds * 220)
        file.append(try recorder.stop())

        let read = try readAll(file)
        assertFrames(read, Array(frames[180..<400]), "from the oldest kept chunk's state, with no gap or repeat")
        XCTAssertEqual(read.first?.state, Data([3]))
    }

    func testWithoutTheRecentBufferARecordingStartsAtTheNextFrame() throws {
        let recorder = GameplayRecorder(header: header, recentNanoseconds: 0)
        for n in 0..<50 { _ = try recorder.append(frame(n)) }
        XCTAssertEqual(recorder.recentAvailableNanoseconds, frameNanoseconds * 50, "only the open chunk")
        var file = try recorder.start(includingRecent: false)
        let later = (50..<60).map { frame($0, state: $0 == 50 ? Data([7]) : nil) }
        for frame in later { file.append(try recorder.append(frame)) }
        file.append(try recorder.stop())
        assertFrames(try readAll(file), later)
        XCTAssertFalse(recorder.isRecording)
        XCTAssertEqual(recorder.recordedNanoseconds, 0)
    }

    func testARecordingStopsTakingFramesAtItsLimit() throws {
        let recorder = GameplayRecorder(header: header, recentNanoseconds: 0)
        recorder.limitNanoseconds = frameNanoseconds * 50
        let frames = (0..<80).map { frame($0, state: $0 % 30 == 0 ? Data([UInt8($0)]) : nil) }
        var file = try recorder.start(includingRecent: false)
        for frame in frames.prefix(49) { file.append(try recorder.append(frame)) }
        XCTAssertFalse(recorder.reachedLimit)
        for frame in frames.dropFirst(49) { file.append(try recorder.append(frame)) }
        XCTAssertTrue(recorder.reachedLimit)
        XCTAssertEqual(recorder.recordedNanoseconds, frameNanoseconds * 50)
        file.append(try recorder.stop())
        XCTAssertFalse(recorder.reachedLimit, "a stopped recorder has no recording to fill")
        assertFrames(try readAll(file), Array(frames.prefix(50)))
    }

    func testTheRecentBufferCountsTowardTheLimit() throws {
        let recorder = GameplayRecorder(header: header, recentNanoseconds: frameNanoseconds * 60)
        recorder.limitNanoseconds = frameNanoseconds * 50
        let frames = (0..<100).map { frame($0, state: $0 == 0 ? Data([1]) : nil) }
        for frame in frames.prefix(20) { _ = try recorder.append(frame) }
        var file = try recorder.start(includingRecent: true)
        for frame in frames.dropFirst(20) { file.append(try recorder.append(frame)) }
        file.append(try recorder.stop())
        assertFrames(try readAll(file), Array(frames.prefix(50)), "20 from before it started and 30 after")
    }

    func testAResumedRecordingCountsItsTimeSoFarTowardTheLimit() throws {
        let frames = (0..<40).map { frame($0, state: $0 == 0 || $0 == 20 ? Data([UInt8($0)]) : nil) }
        let first = GameplayRecorder(header: header, recentNanoseconds: 0)
        var written = try first.start(includingRecent: false)
        for frame in frames.prefix(20) { written.append(try first.append(frame)) }
        written.append(try first.finishChunk())
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).recording")
        defer { try? FileManager.default.removeItem(at: url) }
        try written.write(to: url)

        let reopened = GameplayRecorder(header: header, recentNanoseconds: 0)
        reopened.limitNanoseconds = frameNanoseconds * 30
        let file = try reopened.resume(fileAt: url)
        for frame in frames.dropFirst(20) { try file.write(contentsOf: reopened.append(frame)) }
        XCTAssertTrue(reopened.reachedLimit)
        try file.write(contentsOf: reopened.stop())
        try file.close()
        assertFrames(try readAll(Data(contentsOf: url)), Array(frames.prefix(30)))
    }

    // MARK: Sharing

    private let details = SharedRecordingDetails(
        title: "Jack’s Game", system: .gameBoyColor, imageSHA256: String(repeating: "a", count: 64),
        core: nil, recordedAt: Date(timeIntervalSince1970: 1_700_000_000)
    )

    func testASharedRecordingHoldsTheWholeRecordingAndWhichGameItWas() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let recording = try record((0..<130).map { frame($0, state: $0 == 0 ? Data("state".utf8) : nil) })
        let source = folder.appendingPathComponent("a.recording")
        let shared = folder.appendingPathComponent("a.parec")
        try recording.write(to: source)
        try SharedRecording.write(details, recordingAt: source, to: shared)

        let opened = try SharedRecording(data: Data(contentsOf: shared, options: .mappedIfSafe))
        XCTAssertEqual(opened.details, details)
        XCTAssertEqual(Data(opened.recording), recording)
        // The recording is a slice of the file, and reads the same as the file it came from.
        assertFrames(try readAll(opened.recording), try readAll(recording))
    }

    func testAFileThatIsNoSharedRecordingIsRefused() throws {
        let recording = try record([frame(0, state: Data("state".utf8))])
        let whole = try SharedRecording.header(details) + recording
        XCTAssertNoThrow(try SharedRecording(data: whole))
        var newer = whole
        newer[4] = 9
        XCTAssertThrowsError(try SharedRecording(data: newer)) {
            XCTAssertEqual($0 as? GameplayRecordingError, .unsupportedVersion(9))
        }
        var hugeDetails = whole
        hugeDetails.replaceSubrange(6..<10, with: [0xFF, 0xFF, 0xFF, 0x7F])
        let header = try SharedRecording.header(details)
        let noFrames = try header + record([])
        for refused in [Data(), Data("PASR".utf8), recording, header, noFrames, hugeDetails, whole.prefix(40)] {
            XCTAssertThrowsError(try SharedRecording(data: Data(refused))) {
                XCTAssertEqual($0 as? GameplayRecordingError, .notARecording)
            }
        }
    }

    func testPlayingOnStartsAtTheLastStateBeforeTheTime() throws {
        // A frame of another size starts a chunk without a state.
        let frames = [
            frame(0, state: Data("first".utf8)), frame(1),
            frame(2, state: Data("second".utf8)), frame(3),
            frame(4, width: 256, height: 224), frame(5, width: 256, height: 224),
        ]
        let reader = try GameplayRecordingReader(data: record(frames))
        XCTAssertEqual(reader.chunks.count, 3)
        for (time, start, state) in [(0, 0, "first"), (1, 0, "first"), (2, 2, "second"), (5, 2, "second"), (99, 2, "second")] {
            let point = try XCTUnwrap(reader.resumePoint(at: UInt64(time) * frameNanoseconds), "\(time)")
            XCTAssertEqual(point.nanoseconds, UInt64(start) * frameNanoseconds, "\(time)")
            XCTAssertEqual(point.state, Data(state.utf8), "\(time)")
            XCTAssertEqual(point.video, frames[start].video, "\(time)")
        }
        // Before the first state, the first one is the closest there is.
        let late = try GameplayRecordingReader(data: record([
            frame(0, width: 256, height: 224), frame(1, state: Data("only".utf8)),
        ]))
        XCTAssertEqual(late.resumePoint(at: 0)?.nanoseconds, frameNanoseconds)
        XCTAssertNil(try GameplayRecordingReader(data: record([frame(0)])).resumePoint(at: 0))
    }
}
