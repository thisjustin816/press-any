import EmulatorDomain
import SwiftUI
import UIKit

/// A screenshot kept in Captures, shown as large as it fits with its pixel grid kept, with Share,
/// which offers Save Image to Photos and Save to Files, the same at the game's own size, and Delete.
struct ScreenshotCaptureView: View {
    private struct Shared: Identifiable {
        let id = UUID()
        let file: ExportedFile
    }

    let screenshot: CapturedScreenshot
    /// Names the shared image.
    let gameName: String?
    let onDelete: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var confirmsDelete = false
    @State private var shared: Shared?
    @State private var failedToShare = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                Spacer(minLength: 0)
                Group {
                    if let image = screenshot.image {
                        Image(uiImage: image)
                            .interpolation(.none)
                            .resizable()
                            .scaledToFit()
                    } else {
                        Image(systemName: "photo").font(.largeTitle).foregroundStyle(.secondary)
                    }
                }
                .accessibilityLabel("Screenshot")
                Button("Share", systemImage: "square.and.arrow.up") { share(originalSize: false) }
                    .buttonStyle(.borderedProminent)
                Button("Share at Original Size") { share(originalSize: true) }
                Spacer(minLength: 0)
            }
            .padding()
            .navigationTitle("Screenshot")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
                ToolbarItem(placement: .topBarLeading) {
                    Button("Delete", systemImage: "trash", role: .destructive) { confirmsDelete = true }
                }
            }
            .confirmationDialog("Delete Screenshot?", isPresented: $confirmsDelete, titleVisibility: .visible) {
                Button("Delete Screenshot", role: .destructive) {
                    onDelete()
                    dismiss()
                }
            } message: {
                Text("It moves to Recently Deleted.")
            }
            .sheet(item: $shared) { shared in ExportedFileSheet(file: shared.file) }
            .alert("Couldn’t Share", isPresented: $failedToShare) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("The screenshot couldn’t be read. Try again.")
            }
        }
    }

    private func share(originalSize: Bool) {
        do {
            let png = try Data(contentsOf: screenshot.url)
            let filename = CaptureFilename.name(
                game: gameName, kind: .screenshot, takenAt: screenshot.capture.createdAt, fileExtension: "png"
            )
            shared = Shared(file: try ExportedFile(
                png: originalSize ? png : SharedScreenshot.enlarge(png), filename: filename
            ))
        } catch {
            failedToShare = true
        }
    }
}
