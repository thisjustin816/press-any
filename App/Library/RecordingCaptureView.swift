import AVKit
import EmulationCore
import EmulatorApplication
import EmulatorDomain
import SwiftUI
import UIKit

/// Makes a recording's movie off the main thread, or finds the one kept from before, then plays it
/// or offers it to share, so what plays is exactly what is shared.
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
    func share(_ recording: CapturedRecording, gameName: String?) {
        shareName = CaptureFilename.name(game: gameName, kind: .recording, takenAt: recording.capture.createdAt, fileExtension: "mp4")
        prepare(recording.source, for: .share)
    }

    private func prepare(_ recording: Source, for purpose: Purpose) {
        if movie == nil, let kept = cache.movie(for: recording.id) { movie = ExportedFile(keeping: kept) }
        if let movie { return use(movie, for: purpose) }
        guard task == nil else { return }
        self.purpose = purpose
        making = (recording, purpose)
        progress = 0
        guard !isSuspended else { return }
        let url = recording.url
        let cache = cache
        task = Task.detached(priority: .userInitiated) { [self] in
            var reported = 0.0
            let result = Result {
                try ExportedFile(keeping: cache.movie(for: recording.id, recordingAt: url) { fraction in
                    guard fraction - reported >= 0.01 || fraction >= 1 else { return }
                    reported = fraction
                    Task { @MainActor in self.progress = fraction }
                })
            }
            await finish(result, for: purpose)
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
            if player == nil { player = AVPlayer(url: movie.url) }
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
            movie = file
            use(file, for: purpose)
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
/// Play, Export Video and Delete. Playing makes the same movie Export Video shares.
struct RecordingCaptureView: View {
    let recording: CapturedRecording
    /// Names the shared files.
    let gameName: String?
    let share: ShareRecording
    let onDelete: () -> Void
    @Environment(\.dismiss) private var dismiss
    @StateObject private var export = RecordingExportModel()
    @State private var confirmsDelete = false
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
                    if let progress = export.progress {
                        ProgressView(value: progress) {
                            Text(export.purpose == .play ? "Preparing Video…" : "Exporting Video…")
                        }
                        Button("Cancel", role: .cancel) { export.cancel() }
                    } else {
                        Button { export.share(recording, gameName: gameName) } label: {
                            Label("Export Video", systemImage: "square.and.arrow.up")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        Button { shareRecording() } label: {
                            Label("Share for \(AppBrand.displayName)", systemImage: "gamecontroller")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                        .disabled(preparesRecording)
                        note("Includes this game’s save and any name you entered. Doesn’t include the game.")
                    }
                    note("Export Video makes an MP4 at four times the game’s size, the one Play shows. Save Video adds it to Photos.\n\nAnyone can watch a file from Share for \(AppBrand.displayName) in \(AppBrand.displayName), and play on from it if they have the same game.")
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
