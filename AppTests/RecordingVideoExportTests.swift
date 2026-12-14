import AVFoundation
import EmulationCore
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
        try RecordingVideoExport().write(recordingAt: recordingURL, to: movieURL) { progress.append($0) }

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

    /// A bar moving across a 160×144 screen, with a tone of 800 samples a frame.
    private func recording(frames count: Int) throws -> Data {
        let recorder = GameplayRecorder(header: GameplayRecordingHeader(sampleRate: 48_000), recentNanoseconds: 0)
        var file = try recorder.start(includingRecent: false)
        for n in 0..<count {
            var bgra = Data(count: 160 * 144 * 4)
            bgra.withUnsafeMutableBytes { out in
                for pixel in 0..<(160 * 144) {
                    let lit = (pixel % 160) / 8 == n % 20
                    out.storeBytes(of: lit ? UInt32(0xFF00_0000) : 0xFFFF_FFFF, toByteOffset: pixel * 4, as: UInt32.self)
                }
            }
            let samples = (0..<800).map { StereoSample(left: $0 % 100 < 50 ? 4_000 : -4_000, right: 0) }
            file.append(try recorder.append(RecordedFrame(
                video: EmulatorVideoFrame(width: 160, height: 144, bgra8888: bgra, emulatedNanoseconds: frameNanoseconds),
                input: EmulatorInputState(), samples: samples
            )))
        }
        file.append(try recorder.stop())
        return file
    }
}
