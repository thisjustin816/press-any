import AVKit
import EmulationCore
import EmulatorApplication
import EmulatorDomain
import SwiftUI
import UIKit

/// Makes a recording's movie off the main thread, or finds the one kept from before, then plays it
/// and keeps speed-adjusted exports separate from the native movie.
@MainActor
final class RecordingExportModel: ObservableObject {
    struct SharedVideo: Identifiable {
        let id = UUID()
        let file: ExportedFile
    }

    /// A recording's file, and the ID its movie is kept under.
    struct Source: Sendable {
        let id: UUID
        let url: URL
    }

    enum Purpose { case play, share }

    enum Speed: Float, CaseIterable, Sendable {
        case quarter = 0.25, half = 0.5, normal = 1, oneAndHalf = 1.5, double = 2, quadruple = 4

        var label: String { rawValue.formatted() + "×" }
    }

    @Published var speed = Speed.normal {
        didSet {
            guard let player else { return }
            let playing = player.timeControlStatus != .paused
            player.defaultRate = speed.rawValue
            if playing { player.rate = speed.rawValue }
        }
    }

    private var exportSpeed = Speed.normal

    /// The share of frames written while the movie is made, and what it is being made for.
    @Published private(set) var progress: Double?
    @Published private(set) var purpose = Purpose.play
    @Published private(set) var player: AVPlayer?
    @Published var shared: SharedVideo?
    @Published var errorMessage: String?
    private let cache: RecordingMovieCache
    private var movie: ExportedFile?
    /// The name the movie is shared under.
    private var shareName: String?
    private var task: Task<Void, Never>?
    /// The movie being made, so it can be started again after the app returns from the background.
    private var making: (recording: Source, purpose: Purpose)?
    /// Set while the app is in the background, which stops video encoding.
    private var isSuspended = false

    init(cache: RecordingMovieCache = .standard) {
        self.cache = cache
    }

    func play(_ recording: CapturedRecording) { play(recording.source) }
    func play(_ recording: Source) { prepare(recording, for: .play) }
    func share(_ recording: CapturedRecording, gameName: String?, at speed: Speed = .normal) {
        exportSpeed = speed
        player?.pause()
        shareName = CaptureFilename.name(game: gameName, kind: .recording, takenAt: recording.capture.createdAt, fileExtension: "mp4")
        prepare(recording.source, for: .share)
    }

    private func prepare(_ recording: Source, for purpose: Purpose) {
        if movie == nil, let kept = cache.movie(for: recording.id) { movie = ExportedFile(keeping: kept) }
        guard task == nil else { return }
        let rate: Speed = purpose == .share ? exportSpeed : .normal
        if let movie, rate == .normal { return use(movie, for: purpose) }
        let filename = shareName ?? "Recording.mp4"
        self.purpose = purpose
        making = (recording, purpose)
        progress = 0
        guard !isSuspended else { return }
        let url = recording.url
        let cache = cache
        task = Task.detached(priority: .userInitiated) { [self] in
            var reported = 0.0
            do {
                let native = try cache.movie(for: recording.id, recordingAt: url) { fraction in
                    guard fraction - reported >= 0.01 || fraction >= 1 else { return }
                    reported = fraction
                    let value = rate == .normal ? fraction : fraction * 0.5
                    Task { @MainActor in
                        if self.task != nil { self.progress = value }
                    }
                }
                try Task.checkCancellation()
                let file: ExportedFile
                if rate == .normal {
                    file = ExportedFile(keeping: native)
                } else {
                    file = try await RecordingSpeedExport.make(from: native, filename: filename, speed: rate) { value in
                        await MainActor.run { self.progress = 0.5 + value * 0.5 }
                    }
                }
                try Task.checkCancellation()
                await finish(.success(file), for: purpose)
            } catch {
                await finish(.failure(error), for: purpose)
            }
        }
    }

    func cancel() {
        making = nil
        task?.cancel()
        player?.pause()
    }

    /// Stops a movie being made when the app goes to the background, where it would fail, and
    /// keeps the progress bar so it carries on when the app returns.
    func suspend() {
        isSuspended = true
        task?.cancel()
    }

    /// Starts the interrupted movie again from its first frame.
    func resume() {
        isSuspended = false
        guard let making, task == nil else { return }
        prepare(making.recording, for: making.purpose)
    }

    private func use(_ movie: ExportedFile, for purpose: Purpose) {
        switch purpose {
        case .play:
            if player == nil {
                let item = AVPlayerItem(url: movie.url)
                item.audioTimePitchAlgorithm = .spectral
                let playback = AVPlayer(playerItem: item)
                playback.defaultRate = speed.rawValue
                player = playback
            }
            player?.play()
        case .share:
            player?.pause()
            // The kept movie's own name is the same for every recording, so a copy under the
            // recording's name is shared when one can be made.
            shared = SharedVideo(file: shareName.flatMap { try? ExportedFile(sharing: movie.url, as: $0) } ?? movie)
        }
    }

    private func finish(_ result: Result<ExportedFile, Error>, for purpose: Purpose) {
        task = nil
        // The encoder can fail before the background notice arrives, so a failure while the app
        // isn't active counts as an interruption too.
        if isSuspended || UIApplication.shared.applicationState == .background, making != nil,
           case .failure = result {
            isSuspended = true
            return
        }
        progress = nil
        making = nil
        switch result {
        case .success(let file):
            guard !Task.isCancelled else { return }
            if purpose == .share && exportSpeed != .normal {
                shared = SharedVideo(file: file)
            } else {
                movie = file
                use(file, for: purpose)
            }
        case .failure(let error) where error is CancellationError:
            break
        case .failure(let error):
            errorMessage = RecordingVideoExport.isOutOfSpace(error)
                ? "Couldn’t make the video. Free up space on your iPhone, then try again."
                : "Couldn’t make the video. Try again."
        }
    }
}

/// A recording in a Game's Captures: its first frame until it plays, its length and date, with
/// Play, Export Video and Delete.
struct RecordingCaptureView: View {
    let recording: CapturedRecording
    /// Names the shared files.
    let gameName: String?
    let share: ShareRecording
    let saveScreenshot: (CMTime) async throws -> Void
    let onDelete: () -> Void
    @Environment(\.dismiss) private var dismiss
    @StateObject private var export = RecordingExportModel()
    @State private var confirmsDelete = false
    @State private var choosesExportSpeed = false
    @State private var savingFrame = false
    @State private var screenshotFeedback: String?
    @State private var sharedRecording: RecordingExportModel.SharedVideo?
    @State private var preparesRecording = false
    @State private var sharingError: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    RecordingPicture(export: export, thumbnail: recording.thumbnail) { export.play(recording) }
                        .frame(maxWidth: 400)
                        .frame(maxWidth: .infinity)
                        .background(Color.black)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                    VStack(spacing: 4) {
                        Text(recording.durationText).font(.title2.monospacedDigit().weight(.semibold))
                        Text(recording.capture.createdAt.formatted(date: .abbreviated, time: .shortened))
                            .foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                    LabeledContent("Playback Speed") {
                        Picker("Playback Speed", selection: $export.speed) {
                            ForEach(RecordingExportModel.Speed.allCases, id: \.self) { speed in
                                Text(speed.label).tag(speed)
                            }
                        }
                        .pickerStyle(.menu)
                        .labelsHidden()
                        .accessibilityLabel("Playback Speed")
                        .accessibilityIdentifier("recording.playbackSpeed")
                    }
                    if let player = export.player {
                        Button {
                            let position = player.currentTime()
                            savingFrame = true
                            screenshotFeedback = nil
                            Task {
                                defer { savingFrame = false }
                                do {
                                    try await saveScreenshot(position)
                                    screenshotFeedback = "Screenshot saved to Captures"
                                } catch {
                                    screenshotFeedback = "Couldn’t save screenshot. Try again."
                                }
                                UIAccessibility.post(notification: .announcement, argument: screenshotFeedback)
                            }
                        } label: {
                            Label("Save Screenshot", systemImage: "camera")
                        }
                        .disabled(savingFrame)
                        if let screenshotFeedback {
                            Text(screenshotFeedback).font(.footnote)
                        }
                    }
                    if let progress = export.progress {
                        ProgressView(value: progress) {
                            Text(export.purpose == .play ? "Preparing Video…" : "Exporting Video…")
                        }
                        Button("Cancel", role: .cancel) { export.cancel() }
                    } else {
                        Button {
                            if export.speed == .normal {
                                export.share(recording, gameName: gameName)
                            } else {
                                choosesExportSpeed = true
                            }
                        } label: {
                            Label("Export Video", systemImage: "square.and.arrow.up")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .confirmationDialog("Export Video", isPresented: $choosesExportSpeed, titleVisibility: .visible) {
                            Button("Original Speed (1×)") { export.share(recording, gameName: gameName) }
                            Button("Playback Speed (\(export.speed.label))") {
                                export.share(recording, gameName: gameName, at: export.speed)
                            }
                            Button("Cancel", role: .cancel) {}
                        }
                        Button { shareRecording() } label: {
                            Label("Share for \(AppBrand.displayName)", systemImage: "gamecontroller")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                        .disabled(preparesRecording)
                        note("Includes this game’s save and any name you entered. Doesn’t include the game.")
                    }
                    note("Export Video makes an MP4 at four times the game’s size. Changing playback speed leaves the recording untouched. Save Video adds it to Photos.\n\nAnyone can watch a file from Share for \(AppBrand.displayName) in \(AppBrand.displayName), and play on from it if they have the same game.")
                }
                .padding()
            }
            .scrollOverflowCue()
            .navigationTitle("Recording")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
                ToolbarItem(placement: .topBarLeading) {
                    Button("Delete", systemImage: "trash", role: .destructive) { confirmsDelete = true }
                        .disabled(export.progress != nil)
                }
            }
            .confirmationDialog("Delete Recording?", isPresented: $confirmsDelete, titleVisibility: .visible) {
                Button("Delete Recording", role: .destructive) {
                    onDelete()
                    dismiss()
                }
            } message: {
                Text("It moves to Recently Deleted.")
            }
            .sheet(item: $export.shared) { video in ExportedFileSheet(file: video.file, discardsWhenFinished: false) }
            .sheet(item: $sharedRecording) { shared in ExportedFileSheet(file: shared.file) }
            .alert("Couldn’t Share Recording", isPresented: Binding(
                get: { sharingError != nil }, set: { if !$0 { sharingError = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(sharingError ?? "")
            }
            .makesRecordingMovies(export)
        }
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// Copying the recording takes a moment for a long one, so it's done off the main thread.
    private func shareRecording() {
        preparesRecording = true
        let capture = recording.capture
        let share = share
        let filename = CaptureFilename.name(
            game: gameName, kind: .recording, takenAt: capture.createdAt, fileExtension: SharedRecording.fileExtension
        )
        Task {
            let result = await Task.detached(priority: .userInitiated) {
                Result { try ExportedFile(filename: filename) { try share.write(capture, to: $0) } }
            }.value
            preparesRecording = false
            switch result {
            case .success(let file): sharedRecording = .init(file: file)
            case .failure(let error): sharingError = error.localizedDescription
            }
        }
    }
}

extension View {
    /// Reports a movie that can't be made, and stops making one when the screen closes or the app
    /// leaves it, carrying on when the app returns.
    func makesRecordingMovies(_ export: RecordingExportModel) -> some View {
        modifier(MakesRecordingMovies(export: export))
    }
}

private struct MakesRecordingMovies: ViewModifier {
    @ObservedObject var export: RecordingExportModel

    func body(content: Content) -> some View {
        content
            .alert("Couldn’t Export Video", isPresented: Binding(
                get: { export.errorMessage != nil }, set: { if !$0 { export.errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(export.errorMessage ?? "")
            }
            .onDisappear { export.cancel() }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)) { _ in
                export.suspend()
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in
                export.resume()
            }
    }
}

/// A recording's movie once it has been made, and until then its first frame with a Play button.
struct RecordingPicture: View {
    @ObservedObject var export: RecordingExportModel
    let thumbnail: UIImage?
    let onPlay: () -> Void

    var body: some View {
        if let player = export.player {
            VideoPlayer(player: player)
                .aspectRatio(thumbnail.map { $0.size.width / $0.size.height } ?? CGFloat(10) / 9, contentMode: .fit)
        } else {
            ZStack {
                if let image = thumbnail {
                    Image(uiImage: image)
                        .interpolation(.none)
                        .resizable()
                        .scaledToFit()
                        .accessibilityHidden(true)
                } else {
                    Image(systemName: "video").font(.largeTitle).foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
                if export.progress == nil {
                    Button(action: onPlay) {
                        Image(systemName: "play.circle.fill")
                            .font(.system(size: 56))
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(.white, .black.opacity(0.5))
                    }
                    .accessibilityLabel("Play Recording")
                }
            }
        }
    }
}

/// Player time is already on the original timeline, even at a different playback rate.
enum RecordingScreenshot {
    static func png(from url: URL, at position: CMTime) throws -> Data {
        guard position.isNumeric else { throw PNGFrameEncoder.EncodingError.unreadableFrame }
        let reader = try GameplayRecordingReader(data: Data(contentsOf: url, options: .mappedIfSafe))
        guard reader.durationNanoseconds > 0 else { throw PNGFrameEncoder.EncodingError.unreadableFrame }
        let time = CMTimeConvertScale(position, timescale: 1_000_000_000, method: .roundTowardZero)
        var offset = min(UInt64(max(0, time.value)), reader.durationNanoseconds - 1)
        for chunk in reader.chunks {
            if offset >= chunk.durationNanoseconds {
                offset -= chunk.durationNanoseconds
                continue
            }
            for frame in try reader.frames(in: chunk) {
                if offset < frame.video.emulatedNanoseconds {
                    return try PNGFrameEncoder().encode(frame.video)
                }
                offset -= frame.video.emulatedNanoseconds
            }
            break
        }
        throw PNGFrameEncoder.EncodingError.unreadableFrame
    }
}

/// Scale both tracks on one timeline. Only the share sheet owns the resulting movie.
enum RecordingSpeedExport {
    static func make(
        from url: URL, filename: String, speed: RecordingExportModel.Speed,
        progress: @Sendable (Double) async -> Void
    ) async throws -> ExportedFile {
        let asset = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        return try await make(from: asset, filename: filename, speed: speed, progress: progress)
    }

    static func make(
        from asset: AVAsset, filename: String, speed: RecordingExportModel.Speed,
        progress: @Sendable (Double) async -> Void
    ) async throws -> ExportedFile {
        let videoTracks = try await asset.loadTracks(withMediaType: .video)
        guard let video = videoTracks.first else { throw RecordingVideoExport.ExportError.noFrames }
        let picture = try await video.load(.timeRange)
        guard picture.isValid, picture.duration.isNumeric, picture.duration > .zero
        else { throw RecordingVideoExport.ExportError.noFrames }

        // A recording is timed by its frames. An audio tail must not extend playback-speed exports.
        let composition = AVMutableComposition()
        try await composition.insertTimeRange(picture, of: asset, at: .zero)
        let sourceRange = CMTimeRange(start: .zero, duration: picture.duration)
        let scaledDuration = CMTimeMultiplyByFloat64(picture.duration, multiplier: 1 / Double(speed.rawValue))
        composition.scaleTimeRange(sourceRange, toDuration: scaledDuration)
        guard let session = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetHighestQuality)
        else { throw CocoaError(.fileWriteUnknown) }
        let file = try ExportedFile(export: { $0.appendingPathComponent(filename) })
        session.outputURL = file.url
        session.outputFileType = .mp4
        session.timeRange = CMTimeRange(start: .zero, duration: scaledDuration)
        session.audioTimePitchAlgorithm = .spectral
        try Task.checkCancellation()
        session.exportAsynchronously {}
        while session.status == .waiting || session.status == .exporting || session.status == .unknown {
            await progress(Double(session.progress))
            do {
                try await Task.sleep(for: .milliseconds(100))
            } catch {
                session.cancelExport()
                throw error
            }
        }
        try Task.checkCancellation()
        guard session.status == .completed else { throw session.error ?? CocoaError(.fileWriteUnknown) }
        return file
    }
}

extension RecordingMovieCache {
    /// The recording's movie: the one kept from before, or one made now, telling `progress` the
    /// share of frames written. Making it takes a while, so call it off the main thread.
    func movie(for captureID: UUID, recordingAt url: URL, progress: (Double) -> Void) throws -> URL {
        if let kept = movie(for: captureID) { return kept }
        return try make(for: captureID) { movie in
            try RecordingVideoExport().write(recordingAt: url, to: movie, progress: progress)
        }
    }
}
