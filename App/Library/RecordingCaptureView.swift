import SwiftUI
import UIKit

/// Exports a recording as a movie off the main thread, then offers it to share.
@MainActor
final class RecordingExportModel: ObservableObject {
    struct SharedVideo: Identifiable {
        let id = UUID()
        let file: ExportedFile
    }

    /// The share of frames written while an export runs.
    @Published private(set) var progress: Double?
    @Published var shared: SharedVideo?
    @Published var errorMessage: String?
    private var task: Task<Void, Never>?

    func export(_ recording: CapturedRecording) {
        guard task == nil else { return }
        progress = 0
        let url = recording.url
        task = Task.detached(priority: .userInitiated) { [self] in
            var reported = 0.0
            let result = Result {
                try ExportedFile(filename: "Recording.mp4") { movie in
                    try RecordingVideoExport().write(recordingAt: url, to: movie) { fraction in
                        guard fraction - reported >= 0.01 || fraction >= 1 else { return }
                        reported = fraction
                        Task { @MainActor in self.progress = fraction }
                    }
                }
            }
            await finish(result)
        }
    }

    func cancel() {
        task?.cancel()
    }

    private func finish(_ result: Result<ExportedFile, Error>) {
        task = nil
        progress = nil
        switch result {
        case .success(let file):
            shared = SharedVideo(file: file)
        case .failure(let error) where error is CancellationError:
            break
        case .failure:
            errorMessage = "Couldn’t export the video. Free up space on your iPhone, then try again."
        }
    }
}

/// A recording in a Game's Captures: its first frame, length and date, with Export Video and
/// Delete.
struct RecordingCaptureView: View {
    let recording: CapturedRecording
    let onDelete: () -> Void
    @Environment(\.dismiss) private var dismiss
    @StateObject private var export = RecordingExportModel()
    @State private var confirmsDelete = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                Group {
                    if let image = recording.thumbnail {
                        Image(uiImage: image)
                            .interpolation(.none)
                            .resizable()
                            .scaledToFit()
                    } else {
                        Image(systemName: "video").font(.largeTitle).foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: 360)
                .background(Color.black)
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .accessibilityHidden(true)
                VStack(spacing: 4) {
                    Text(recording.durationText).font(.title2.monospacedDigit().weight(.semibold))
                    Text(recording.capture.createdAt.formatted(date: .abbreviated, time: .shortened))
                        .foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
                if let progress = export.progress {
                    ProgressView(value: progress) { Text("Exporting Video…") }
                    Button("Cancel", role: .cancel) { export.cancel() }
                } else {
                    Button { export.export(recording) } label: {
                        Label("Export Video", systemImage: "square.and.arrow.up")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                }
                Text("An MP4 at four times the game’s size that plays at the game’s own speed. Save Video adds it to Photos.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Spacer(minLength: 0)
            }
            .padding()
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
            .sheet(item: $export.shared) { video in ExportedFileSheet(file: video.file) }
            .alert("Couldn’t Export Video", isPresented: Binding(
                get: { export.errorMessage != nil }, set: { if !$0 { export.errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(export.errorMessage ?? "")
            }
            .onDisappear { export.cancel() }
        }
    }
}
