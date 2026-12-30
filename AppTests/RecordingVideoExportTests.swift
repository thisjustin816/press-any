import AVFoundation
import EmulationCore
import EmulatorDomain
import Foundation
import XCTest
@testable import PressAny

final class RecordingVideoExportTests: XCTestCase {
    private let frameNanoseconds: UInt64 = 16_742_706

    func testAMovieHasEveryFrameAtFourTimesTheSizeWithSound() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let recordingURL = folder.appendingPathComponent("game.recording")
        try recording(frames: 300).write(to: recordingURL)
        let movieURL = folder.appendingPathComponent("game.mp4")

        var progress: [Double] = []
        try write(RecordingVideoExport(), recordingAt: recordingURL, to: movieURL) { progress.append($0) }

        XCTAssertEqual(progress.last, 1)
        let asset = AVURLAsset(url: movieURL)
        let videoTracks = try await asset.loadTracks(withMediaType: .video)
        let video = try XCTUnwrap(videoTracks.first)
        let size = try await video.load(.naturalSize)
        XCTAssertEqual(size, CGSize(width: 640, height: 576))
        let audioTracks = try await asset.loadTracks(withMediaType: .audio)
        XCTAssertFalse(audioTracks.isEmpty)
        let seconds = try await asset.load(.duration).seconds
        XCTAssertEqual(seconds, Double(frameNanoseconds) * 300 / 1_000_000_000, accuracy: 0.05, "the game's own speed")
    }

    func testScreenshotSelectsNativeFrameAtBoundariesAndMovieEnd() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = folder.appendingPathComponent("source.recording")
        let data = try recording(frames: 5)
        try data.write(to: source)
        let reader = try GameplayRecordingReader(data: data)
        var expected: [Data] = []
        try reader.forEachFrame { expected.append(try PNGFrameEncoder().encode($0.video)) }
        let step = Int64(frameNanoseconds)
        for (offset, index) in [(0, 0), (2 * step - 1, 1), (2 * step, 2), (5 * step, 4)] {
            let time = CMTime(value: offset, timescale: 1_000_000_000)
            XCTAssertEqual(try RecordingScreenshot.png(from: source, at: time), expected[index])
        }
        XCTAssertEqual(try Data(contentsOf: source), data)
    }

    @MainActor
    func testChangingPlaybackSpeedKeepsPausedPositionAndNativeShare() async throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let recorded = try capturedRecording(in: folder)
        let model = RecordingExportModel(cache: RecordingMovieCache(root: folder.appendingPathComponent("Movies")))
        XCTAssertEqual(model.speed, .normal)
        model.speed = .half
        model.play(recorded)
        let native = try await playedMovie(of: model)
        let player = try XCTUnwrap(model.player)
        XCTAssertEqual(player.defaultRate, 0.5)
        player.pause()
        let position = CMTime(seconds: 0.2, preferredTimescale: 600)
        let sought = await player.seek(to: position, toleranceBefore: .zero, toleranceAfter: .zero)
        XCTAssertTrue(sought)
        let paused = try RecordingScreenshot.png(from: recorded.url, at: player.currentTime())
        model.speed = .double
        XCTAssertEqual(try RecordingScreenshot.png(from: recorded.url, at: player.currentTime()), paused)
        XCTAssertEqual(player.rate, 0)
        XCTAssertEqual(player.currentTime().seconds, 0.2, accuracy: 0.04)
        player.play()
        XCTAssertEqual(player.rate, 2)
        model.speed = .oneAndHalf
        XCTAssertEqual(player.rate, 1.5)
        model.share(recorded, gameName: "Test")
        let shared = try XCTUnwrap(model.shared?.file.url)
        XCTAssertEqual(try Data(contentsOf: shared), try Data(contentsOf: native))
    }

    func testSpeedExportsScalePictureAndSoundTogetherWithoutChangingNativeMovie() async throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = folder.appendingPathComponent("source.recording")
        try recording(frames: 120).write(to: source)
        let native = folder.appendingPathComponent("native.mp4")
        try write(RecordingVideoExport(), recordingAt: source, to: native)
        let original = try Data(contentsOf: native)
        for speed in [RecordingExportModel.Speed.half, .double] {
            let file = try await RecordingSpeedExport.make(from: native, filename: "test.mp4", speed: speed) { _ in }
            defer { file.discard() }
            let asset = AVURLAsset(url: file.url)
            let expected = Double(frameNanoseconds) * 120 / 1_000_000_000 / Double(speed.rawValue)
            let seconds = try await asset.load(.duration).seconds
            let video = try await asset.loadTracks(withMediaType: .video)
            let audio = try await asset.loadTracks(withMediaType: .audio)
            let picture = try await XCTUnwrap(video.first).load(.timeRange)
            let sound = try await XCTUnwrap(audio.first).load(.timeRange)
            let timing = "\(speed.rawValue)×, picture \(picture.end.seconds), sound \(sound.end.seconds)"
            XCTAssertEqual(seconds, expected, accuracy: 0.1, timing)
            XCTAssertEqual(picture.duration.seconds, expected, accuracy: 0.05, timing)
            XCTAssertEqual(sound.start.seconds, picture.start.seconds, accuracy: 0.05, timing)
            XCTAssertEqual(sound.end.seconds, picture.end.seconds, accuracy: 0.1, timing)
            XCTAssertEqual(try Data(contentsOf: native), original)
        }
    }

    func testPlaybackSpeedExportEndsAtThePictureWhenInputAudioHasATail() async throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = folder.appendingPathComponent("source.recording")
        let native = folder.appendingPathComponent("native.mp4")
        try recording(frames: 120).write(to: source)
        try write(RecordingVideoExport(), recordingAt: source, to: native)

        let asset = AVURLAsset(url: native, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        let videoTracks = try await asset.loadTracks(withMediaType: .video)
        let video = try XCTUnwrap(videoTracks.first)
        let pictureRange = try await video.load(.timeRange)
        let audioTracks = try await asset.loadTracks(withMediaType: .audio)
        let audio = try XCTUnwrap(audioTracks.first)
        let audioRange = try await audio.load(.timeRange)

        let withTail = AVMutableComposition()
        let picture = try XCTUnwrap(withTail.addMutableTrack(
            withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid))
        let sound = try XCTUnwrap(withTail.addMutableTrack(
            withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid))
        try picture.insertTimeRange(pictureRange, of: video, at: .zero)
        // Keep the original sound and add a deliberate half-second beyond the last frame.
        try sound.insertTimeRange(audioRange, of: audio, at: .zero)
        let halfSecond = CMTime(value: 1, timescale: 2)
        try sound.insertTimeRange(CMTimeRange(start: audioRange.start, duration: halfSecond), of: audio,
                                  at: pictureRange.duration)

        let inputDuration = try await withTail.load(.duration)
        XCTAssertEqual(inputDuration.seconds - pictureRange.duration.seconds, 0.5, accuracy: 0.01)
        let file = try await RecordingSpeedExport.make(from: withTail, filename: "double.mp4", speed: .double) { _ in }
        defer { file.discard() }
        let result = AVURLAsset(url: file.url)
        let resultDuration = try await result.load(.duration)
        let resultAudio = try await result.loadTracks(withMediaType: .audio)
        let resultSound = try await XCTUnwrap(resultAudio.first).load(.timeRange)
        let expected = pictureRange.duration.seconds / 2
        XCTAssertEqual(resultDuration.seconds, expected, accuracy: 0.1)
        XCTAssertEqual(resultSound.end.seconds, expected, accuracy: 0.1)
    }

    func testAGameBoyAdvanceMovieKeepsItsWiderPicture() async throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let recordingURL = folder.appendingPathComponent("game.recording")
        try recording(frames: 60, width: 240, height: 160, buttons: .gameBoyAdvance).write(to: recordingURL)
        let movieURL = folder.appendingPathComponent("game.mp4")

        try write(RecordingVideoExport(), recordingAt: recordingURL, to: movieURL)

        let asset = AVURLAsset(url: movieURL)
        let videoTracks = try await asset.loadTracks(withMediaType: .video)
        let size = try await XCTUnwrap(videoTracks.first).load(.naturalSize)
        XCTAssertEqual(size, CGSize(width: 960, height: 640))
        let seconds = try await asset.load(.duration).seconds
        XCTAssertEqual(seconds, Double(frameNanoseconds) * 60 / 1_000_000_000, accuracy: 0.05)
    }

    func testSilentStretchesKeepTheSoundTrackAsLongAsThePicture() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let recordingURL = folder.appendingPathComponent("quiet.recording")
        // Longer than the export's queue, so a writer waiting on sound would stall.
        try recording(frames: 300, silent: 30..<270).write(to: recordingURL)
        let movieURL = folder.appendingPathComponent("quiet.mp4")

        try write(RecordingVideoExport(), recordingAt: recordingURL, to: movieURL)

        let asset = AVURLAsset(url: movieURL)
        let audioTracks = try await asset.loadTracks(withMediaType: .audio)
        let videoTracks = try await asset.loadTracks(withMediaType: .video)
        let audio = try XCTUnwrap(audioTracks.first)
        let video = try XCTUnwrap(videoTracks.first)
        let audioSeconds = try await audio.load(.timeRange).duration.seconds
        let videoSeconds = try await video.load(.timeRange).duration.seconds
        XCTAssertEqual(audioSeconds, videoSeconds, accuracy: 0.1, "sound after a silent stretch stays with its picture")
    }

    func testSoundThatRunsShortOfItsFramesIsFilledSoItEndsWithThePicture() async throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let recordingURL = folder.appendingPathComponent("short.recording")
        // About 100 samples short a frame: well over half a second behind by the end.
        try recording(frames: 300, samplesPerFrame: 700).write(to: recordingURL)
        let movieURL = folder.appendingPathComponent("short.mp4")

        try write(RecordingVideoExport(), recordingAt: recordingURL, to: movieURL)

        let asset = AVURLAsset(url: movieURL)
        let audioTracks = try await asset.loadTracks(withMediaType: .audio)
        let videoTracks = try await asset.loadTracks(withMediaType: .video)
        let audio = try XCTUnwrap(audioTracks.first)
        let video = try XCTUnwrap(videoTracks.first)
        let audioSeconds = try await audio.load(.timeRange).duration.seconds
        let videoSeconds = try await video.load(.timeRange).duration.seconds
        XCTAssertEqual(audioSeconds, videoSeconds, accuracy: 0.15, "never more than a tenth of a second behind, plus encoder rounding")
    }

    func testAQueueShorterThanTheWritersInterleavingStillWritesTheWholeMovie() async throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let recordingURL = folder.appendingPathComponent("game.recording")
        try recording(frames: 300).write(to: recordingURL)
        let movieURL = folder.appendingPathComponent("game.mp4")

        // The writer holds one track until the other has run about half a second ahead, far more
        // than eight frames, so an export that waited for the held track to drain before reading
        // on would never give the writer what it is waiting for.
        var export = RecordingVideoExport()
        export.queueDepth = 8
        try write(export, recordingAt: recordingURL, to: movieURL)

        let seconds = try await AVURLAsset(url: movieURL).load(.duration).seconds
        XCTAssertEqual(seconds, Double(frameNanoseconds) * 300 / 1_000_000_000, accuracy: 0.05)
    }

    @MainActor
    func testPlayingThenExportingSharesTheMovieThatPlayedWithoutMakingItAgain() async throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let recorded = try capturedRecording(in: folder)
        let model = RecordingExportModel(cache: RecordingMovieCache(root: folder.appendingPathComponent("Movies")))

        model.play(recorded)
        XCTAssertNotNil(model.progress)
        let played = try await playedMovie(of: model)
        model.cancel()

        model.share(recorded, gameName: "Tetris")
        XCTAssertNil(model.progress, "the movie already made is shared as it is")
        let shared = try XCTUnwrap(model.shared?.file.url)
        XCTAssertEqual(shared.lastPathComponent, sharedName(of: recorded))
        XCTAssertEqual(try Data(contentsOf: shared), try Data(contentsOf: played))
        XCTAssertTrue(FileManager.default.fileExists(atPath: played.path))
    }

    @MainActor
    func testOpeningARecordingAgainSharesTheMovieKeptFromBefore() async throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let recorded = try capturedRecording(in: folder)
        let cache = RecordingMovieCache(root: folder.appendingPathComponent("Movies"))
        let first = RecordingExportModel(cache: cache)
        first.play(recorded)
        let played = try await playedMovie(of: first)
        first.cancel()

        let reopened = RecordingExportModel(cache: cache)
        reopened.share(recorded, gameName: "Tetris")

        XCTAssertNil(reopened.progress, "the kept movie is shared without making it again")
        let shared = try XCTUnwrap(reopened.shared?.file.url)
        XCTAssertEqual(shared.lastPathComponent, sharedName(of: recorded))
        XCTAssertEqual(try Data(contentsOf: shared), try Data(contentsOf: played))
        reopened.shared = nil
        XCTAssertTrue(FileManager.default.fileExists(atPath: played.path), "closing the share sheet keeps the movie")
    }

    @MainActor
    func testSharingSeveralCapturesGivesEachPrintAsItsImageAndEachRecordingAsItsMovie() async throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let recorded = try capturedRecording(in: folder)
        let slip = PrinterSlip(output: try PrinterOutput(height: 8, luminance: Data(count: 1280), topMargin: 1, bottomMargin: 3, exposure: 64))
        let printCapture = Capture(
            id: UUID(), gameID: recorded.capture.gameID, buildID: nil, saveProfileID: nil, kind: .print, assetID: UUID(),
            createdAt: .now, modifiedAt: .now
        )
        let cache = RecordingMovieCache(root: folder.appendingPathComponent("Movies"))
        let model = CapturesShareModel(cache: cache)

        model.share(
            [.print(CapturedPrint(capture: printCapture, slip: slip, thumbnail: nil)), .recording(recorded)],
            chosen: .wood, gate: PlusGate(isUnlocked: false), artworkURL: nil, gameName: "Tetris"
        )
        XCTAssertEqual(model.count, 2)
        XCTAssertNotNil(model.progress)
        let deadline = Date().addingTimeInterval(60)
        while model.shared == nil, model.errorMessage == nil, Date() < deadline { try await Task.sleep(for: .milliseconds(50)) }

        XCTAssertNil(model.errorMessage)
        XCTAssertNil(model.progress)
        let files = try XCTUnwrap(model.shared?.files)
        XCTAssertEqual(files.count, 2)
        XCTAssertEqual(try Data(contentsOf: files[0].url), try PrinterPreviewBackground.transparent.png(slip, custom: nil, artworkURL: nil),
            "the print is the image Save or Share writes, on Transparent since Wood needs Plus")
        XCTAssertEqual(files[0].url.lastPathComponent, CaptureFilename.name(
            game: "Tetris", kind: .print, takenAt: printCapture.createdAt, fileExtension: "png"
        ))
        XCTAssertEqual(files[1].url.lastPathComponent, sharedName(of: recorded))
        let kept = try XCTUnwrap(cache.movie(for: recorded.id))
        XCTAssertEqual(try Data(contentsOf: files[1].url), try Data(contentsOf: kept), "the recording is its kept movie")
    }

    func testPastTheLimitTheMovieUsedLongestAgoGoesFirst() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        var cache = RecordingMovieCache(root: folder)
        cache.limit = 2
        let watchedAgain = UUID(), untouched = UUID(), newest = UUID()

        _ = try cache.make(for: watchedAgain) { try Data([1]).write(to: $0) }
        Thread.sleep(forTimeInterval: 0.05)
        _ = try cache.make(for: untouched) { try Data([2]).write(to: $0) }
        Thread.sleep(forTimeInterval: 0.05)
        XCTAssertNotNil(cache.movie(for: watchedAgain), "two movies fit within the limit")
        Thread.sleep(forTimeInterval: 0.05)
        _ = try cache.make(for: newest) { try Data([3]).write(to: $0) }

        XCTAssertNil(cache.movie(for: untouched))
        XCTAssertNotNil(cache.movie(for: watchedAgain))
        XCTAssertNotNil(cache.movie(for: newest))
        cache.remove(for: newest)
        XCTAssertNil(cache.movie(for: newest))
    }

    func testAMovieLargerThanTheLimitIsStillKept() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        var cache = RecordingMovieCache(root: folder)
        cache.limit = 2
        let earlier = UUID(), large = UUID()
        _ = try cache.make(for: earlier) { try Data([1]).write(to: $0) }
        Thread.sleep(forTimeInterval: 0.05)

        let kept = try cache.make(for: large) { try Data([1, 2, 3]).write(to: $0) }

        XCTAssertEqual(cache.movie(for: large), kept)
        XCTAssertNil(cache.movie(for: earlier))
    }

    func testAMovieCutShortIsNotKeptAndLeavesTheOneBeforeIt() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let cache = RecordingMovieCache(root: folder)
        let earlier = UUID(), interrupted = UUID()
        let kept = try cache.make(for: earlier) { try Data([1]).write(to: $0) }

        XCTAssertThrowsError(try cache.make(for: interrupted) { movie in
            try Data([2]).write(to: movie)
            throw CancellationError()
        })

        XCTAssertNil(cache.movie(for: interrupted))
        XCTAssertEqual(cache.movie(for: earlier), kept)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path).count, 1)
    }

    @MainActor
    func testGoingToTheBackgroundPausesTheMovieAndReturningFinishesIt() async throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let recorded = try capturedRecording(in: folder)
        let model = RecordingExportModel(cache: RecordingMovieCache(root: folder.appendingPathComponent("Movies")))

        model.share(recorded, gameName: "Tetris")
        model.suspend()
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertNil(model.errorMessage, "an export stopped by the background isn't reported as failing")
        XCTAssertNil(model.shared)
        XCTAssertNotNil(model.progress, "the progress bar stays while the app is away")

        model.resume()
        let deadline = Date().addingTimeInterval(60)
        while model.shared == nil, model.errorMessage == nil, Date() < deadline { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertNil(model.errorMessage)
        XCTAssertNotNil(model.shared)
    }

    func testOnlyRunningOutOfStorageAsksToFreeSpace() {
        let full = NSError(domain: NSCocoaErrorDomain, code: NSFileWriteOutOfSpaceError)
        let wrapped = NSError(domain: AVFoundationErrorDomain, code: AVError.Code.unknown.rawValue,
                              userInfo: [NSUnderlyingErrorKey: NSError(domain: NSPOSIXErrorDomain, code: Int(ENOSPC))])
        XCTAssertTrue(RecordingVideoExport.isOutOfSpace(RecordingVideoExport.ExportError.writer(full)))
        XCTAssertTrue(RecordingVideoExport.isOutOfSpace(RecordingVideoExport.ExportError.writer(wrapped)))
        XCTAssertTrue(RecordingVideoExport.isOutOfSpace(NSError(domain: AVFoundationErrorDomain, code: AVError.Code.diskFull.rawValue)))

        let encoderStopped = NSError(domain: AVFoundationErrorDomain, code: AVError.Code.operationInterrupted.rawValue)
        XCTAssertFalse(RecordingVideoExport.isOutOfSpace(RecordingVideoExport.ExportError.writer(encoderStopped)))
        XCTAssertFalse(RecordingVideoExport.isOutOfSpace(RecordingVideoExport.ExportError.writer(nil)))
        XCTAssertFalse(RecordingVideoExport.isOutOfSpace(RecordingVideoExport.ExportError.stalled("")))
    }

    func testARecordingWithoutFramesIsRefusedAndLeavesNoMovie() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let recordingURL = folder.appendingPathComponent("empty.recording")
        try recording(frames: 0).write(to: recordingURL)
        let movieURL = folder.appendingPathComponent("empty.mp4")

        XCTAssertThrowsError(try RecordingVideoExport().write(recordingAt: recordingURL, to: movieURL) { _ in })
        XCTAssertFalse(FileManager.default.fileExists(atPath: movieURL.path))
    }

    /// Writes the movie, starting again when the simulator's encoder freezes. A hosted simulator's
    /// H.264 encoder sometimes takes no frame for longer than the export waits, and a writer made
    /// afterwards encodes at its usual speed. Only a stall where the writer would take neither
    /// track is tried again: one where it would take a track that had nothing waiting means the
    /// export left the writer without what it asked for, and that fails at once.
    private func write(
        _ export: RecordingVideoExport, recordingAt recordingURL: URL, to movieURL: URL, progress: (Double) -> Void = { _ in }
    ) throws {
        for attempt in 1...2 {
            do {
                return try export.write(recordingAt: recordingURL, to: movieURL, progress: progress)
            } catch RecordingVideoExport.ExportError.stalled(let waiting)
                where waiting.components(separatedBy: "writer holding them").count == 3 {
                print("The encoder took nothing on attempt \(attempt) of 3: \(waiting)")
            }
        }
        try export.write(recordingAt: recordingURL, to: movieURL, progress: progress)
    }

    private func makeFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    private func capturedRecording(in folder: URL) throws -> CapturedRecording {
        let recordingURL = folder.appendingPathComponent("game.recording")
        try recording(frames: 30).write(to: recordingURL)
        let capture = Capture(
            id: UUID(), gameID: UUID(), buildID: nil, saveProfileID: nil, kind: .recording, assetID: UUID(),
            createdAt: .now, modifiedAt: .now
        )
        return CapturedRecording(capture: capture, url: recordingURL, thumbnail: nil, durationNanoseconds: frameNanoseconds * 30)
    }

    private func sharedName(of recorded: CapturedRecording) -> String {
        CaptureFilename.name(game: "Tetris", kind: .recording, takenAt: recorded.capture.createdAt, fileExtension: "mp4")
    }

    /// The movie `model` plays once it has been told to play a recording.
    @MainActor
    private func playedMovie(of model: RecordingExportModel) async throws -> URL {
        let deadline = Date().addingTimeInterval(60)
        while model.player == nil, model.errorMessage == nil, Date() < deadline { try await Task.sleep(for: .milliseconds(50)) }
        let player = try XCTUnwrap(model.player)
        return try XCTUnwrap((player.currentItem?.asset as? AVURLAsset)?.url)
    }

    /// A bar moving across a screen, a Game Boy's unless told otherwise, with a tone of 800 samples a frame except on the
    /// `silent` frames, which carry no samples.
    private func recording(
        frames count: Int, silent: Range<Int> = 0..<0, samplesPerFrame: Int = 800,
        width: Int = 160, height: Int = 144, buttons: GameplayRecordingButtons = .gameBoy
    ) throws -> Data {
        let recorder = GameplayRecorder(header: GameplayRecordingHeader(sampleRate: 48_000), buttons: buttons, recentNanoseconds: 0)
        var file = try recorder.start(includingRecent: false)
        for n in 0..<count {
            var bgra = Data(count: width * height * 4)
            bgra.withUnsafeMutableBytes { out in
                for pixel in 0..<(width * height) {
                    let lit = (pixel % width) / 8 == n % 20
                    out.storeBytes(of: lit ? UInt32(0xFF00_0000) : 0xFFFF_FFFF, toByteOffset: pixel * 4, as: UInt32.self)
                }
            }
            let samples: [StereoSample] = silent.contains(n) ? [] : (0..<samplesPerFrame).map { StereoSample(left: $0 % 100 < 50 ? 4_000 : -4_000, right: 0) }
            file.append(try recorder.append(RecordedFrame(
                video: EmulatorVideoFrame(width: width, height: height, bgra8888: bgra, emulatedNanoseconds: frameNanoseconds),
                input: EmulatorInputState(), samples: samples
            )))
        }
        file.append(try recorder.stop())
        return file
    }
}
