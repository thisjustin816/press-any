import EmulationCore
import EmulatorApplication
import EmulatorDomain
import SwiftUI
import UIKit

/// A recording someone shared, read off the main thread. Its recording is copied out of the file so
/// a movie can be made from it, and lives beside the file until the screen closes.
struct OpenedRecording: @unchecked Sendable {
    let details: SharedRecordingDetails
    let reader: GameplayRecordingReader
    let source: RecordingExportModel.Source
    let thumbnail: UIImage?

    static func open(_ file: SharedFile) throws -> OpenedRecording {
        let shared = try SharedRecording(data: Data(contentsOf: file.url, options: .mappedIfSafe))
        let url = file.url.deletingLastPathComponent().appendingPathComponent("\(file.id.uuidString).\(CaptureKind.recording.fileExtension)")
        try shared.recording.write(to: url)
        let reader = try GameplayRecordingReader(data: Data(contentsOf: url, options: .mappedIfSafe))
        return OpenedRecording(
            details: shared.details, reader: reader,
            source: .init(id: file.id, url: url),
            thumbnail: (try? reader.firstFrame()).flatMap { $0 }.flatMap { image(of: $0.video) }
        )
    }

    static func image(of video: EmulatorVideoFrame) -> UIImage? {
        (try? PNGFrameEncoder().encode(video)).flatMap { UIImage(data: $0) }
    }
}

/// Opens a recording someone shared: watches it with no ROM, or plays on from a chosen point with
/// the player's own copy of the same game. Playing on is a Quick Play session, so the player's saves
/// aren't touched.
struct SharedRecordingView: View {
    let file: SharedFile
    let container: AppContainer
    /// A game is running, which playing on closes first.
    let closesGame: Bool
    let onFinished: () -> Void
    let onPlay: (QuickPlayRequest) -> Void

    /// Where the slider points: the frame shown there and the state to play on from.
    private struct Point: @unchecked Sendable {
        let resume: RecordingResumePoint
        let image: UIImage?
    }

    /// Looks for a point again when the recording opens and each time the slider moves.
    private struct PointRequest: Equatable {
        let isOpen: Bool
        let seconds: Double
    }

    @StateObject private var export = RecordingExportModel()
    @State private var recording: OpenedRecording?
    /// The player's own Build of the same ROM.
    @State private var build: Build?
    @State private var seconds = 0.0
    @State private var point: Point?
    @State private var searchedForPoint = false
    @State private var openingError: String?
    @State private var playingError: String?

    var body: some View {
        NavigationStack {
            Form {
                if let recording {
                    watchSection(recording)
                    playSection(recording)
                } else if let openingError {
                    Section { Text(openingError).foregroundStyle(.red) }
                } else {
                    Section { ProgressView("Opening…").frame(maxWidth: .infinity) }
                }
            }
            .scrollOverflowCue()
            .navigationTitle("Shared Recording")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close", action: onFinished) }
            }
            .makesRecordingMovies(export)
        }
        .task { await open() }
        .task(id: PointRequest(isOpen: recording != nil, seconds: seconds)) { await findPoint() }
        // The recording isn't kept, so neither is its movie.
        .onDisappear { RecordingMovieCache.standard.remove(for: file.id) }
    }

    private func watchSection(_ recording: OpenedRecording) -> some View {
        Section {
            RecordingPicture(export: export, thumbnail: recording.thumbnail) { export.play(recording.source) }
                .frame(maxWidth: .infinity, maxHeight: 300)
                .background(Color.black)
                .listRowInsets(EdgeInsets())
            if let progress = export.progress {
                ProgressView(value: progress) { Text("Preparing Video…") }
                Button("Cancel", role: .cancel) { export.cancel() }
            }
            LabeledContent("Game", value: recording.details.title)
            LabeledContent("Length", value: CapturedRecording.text(forNanoseconds: recording.reader.durationNanoseconds))
            LabeledContent("Recorded", value: recording.details.recordedAt.formatted(date: .abbreviated, time: .shortened))
        }
    }

    @ViewBuilder
    private func playSection(_ recording: OpenedRecording) -> some View {
        Section {
            if build == nil {
                Text("Playing on needs the same ROM in your library. Import “\(recording.details.title)”, then open this file again.")
                    .foregroundStyle(.secondary)
            } else if searchedForPoint, point == nil {
                Text("This recording can only be watched. It holds nowhere to play on from.")
                    .foregroundStyle(.secondary)
            } else {
                HStack(spacing: 12) {
                    if let image = point?.image {
                        Image(uiImage: image)
                            .interpolation(.none)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 96, height: 86)
                            .accessibilityHidden(true)
                    }
                    Slider(value: $seconds, in: 0...max(Double(recording.reader.durationNanoseconds) / 1_000_000_000, 0.1)) {
                        Text("Start From")
                    }
                    .accessibilityValue(startText)
                }
                Button(closesGame ? "Close Game and Play from \(startText)" : "Play from \(startText)", systemImage: "play.circle") {
                    play()
                }
                .disabled(point == nil)
            }
            if let playingError { Text(playingError).foregroundStyle(.red) }
        } header: {
            Text("Play On")
        } footer: {
            if build != nil {
                Text("Starts a Quick Play session with the save the recording was made with. Your own saves stay as they are. Starting points are about two seconds apart.")
            }
        }
    }

    private var startText: String { CapturedRecording.text(forNanoseconds: point?.resume.nanoseconds ?? 0) }

    private func open() async {
        guard recording == nil else { return }
        let file = file
        let result = await Task.detached(priority: .userInitiated) { Result { try OpenedRecording.open(file) } }.value
        switch result {
        case .success(let opened):
            build = try? container.shareRecording.build(for: opened.details)
            recording = opened
        case .failure(GameplayRecordingError.unsupportedVersion):
            openingError = "This recording was made with a newer version of \(AppBrand.displayName). Update the app, then open it again."
        case .failure(GameplayRecordingError.notARecording):
            openingError = "This file isn’t a \(AppBrand.displayName) recording, or it’s damaged."
        case .failure(let error):
            openingError = error.localizedDescription
        }
    }

    /// Reads the frame and state where the slider points, once it has rested there a moment.
    private func findPoint() async {
        if searchedForPoint { try? await Task.sleep(for: .milliseconds(80)) }
        guard !Task.isCancelled, let reader = recording?.reader else { return }
        let nanoseconds = UInt64(max(seconds, 0) * 1_000_000_000)
        let found = await Task.detached(priority: .userInitiated) {
            reader.resumePoint(at: nanoseconds).map { Point(resume: $0, image: OpenedRecording.image(of: $0.video)) }
        }.value
        guard !Task.isCancelled else { return }
        point = found
        searchedForPoint = true
    }

    /// Quick Play copies the ROM as it starts, so the one written beside the file goes with it.
    private func play() {
        guard let build, let point else { return }
        do {
            let rom = try container.exportFiles.exportROM(buildID: build.id, to: file.url.deletingLastPathComponent())
            onPlay(QuickPlayRequest(url: rom, copiedSaveProfileID: nil, initialState: point.resume.state))
        } catch {
            playingError = "Couldn’t read the game: \(error.localizedDescription)"
        }
    }
}
