import CoreMedia
import EmulationCore
import EmulatorApplication
import EmulatorDomain
import SwiftUI
import UIKit

/// A print's paper as a small grayscale picture, margins included, for lists and grids.
enum PrintThumbnail {
    static func image(for slip: PrinterSlip) -> UIImage? {
        let width = PrinterOutput.width
        var pixels = Data()
        for section in slip.sections {
            pixels.append(Data(repeating: 0xFF, count: width * section.topMargin * 8))
            pixels.append(section.luminance)
            pixels.append(Data(repeating: 0xFF, count: width * section.bottomMargin * 8))
        }
        let height = pixels.count / width
        guard height > 0, let provider = CGDataProvider(data: pixels as CFData),
              let image = CGImage(
                width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: width,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
                provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent
              ) else { return nil }
        return UIImage(cgImage: image)
    }
}

/// A print with its paper and thumbnail, read off the main thread. The thumbnail never changes
/// after.
struct CapturedPrint: Identifiable, @unchecked Sendable {
    let capture: Capture
    let slip: PrinterSlip
    let thumbnail: UIImage?
    var id: UUID { capture.id }

    /// Nil when the print's file can't be read, which leaves it out rather than failing the rest.
    static func read(_ capture: Capture, from prints: PrintCaptures) -> CapturedPrint? {
        guard let slip = try? prints.slip(for: capture) else { return nil }
        return CapturedPrint(capture: capture, slip: slip, thumbnail: PrintThumbnail.image(for: slip))
    }
}

/// A recording with its first frame and length, read off the main thread.
struct CapturedRecording: Identifiable, @unchecked Sendable {
    let capture: Capture
    let url: URL
    let thumbnail: UIImage?
    let durationNanoseconds: UInt64
    var id: UUID { capture.id }
    var source: RecordingExportModel.Source { .init(id: capture.id, url: url) }

    var durationText: String { Self.text(forNanoseconds: durationNanoseconds) }

    /// Minutes and seconds, as the game menu counts them.
    static func text(forNanoseconds nanoseconds: UInt64) -> String {
        let seconds = Int(nanoseconds / 1_000_000_000)
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    /// Nil when the recording's file can't be read, which leaves it out rather than failing the rest.
    static func read(_ capture: Capture, from recordings: RecordingCaptures) -> CapturedRecording? {
        guard let url = try? recordings.recordingURL(for: capture),
              let reader = try? GameplayRecordingReader(data: Data(contentsOf: url, options: .mappedIfSafe)),
              reader.frameCount > 0 else { return nil }
        let first = try? reader.firstFrame()
        let thumbnail = first.flatMap { try? PNGFrameEncoder().encode($0.video) }.flatMap { UIImage(data: $0) }
        return CapturedRecording(capture: capture, url: url, thumbnail: thumbnail, durationNanoseconds: reader.durationNanoseconds)
    }
}

/// A screenshot with its picture, read off the main thread.
struct CapturedScreenshot: Identifiable, @unchecked Sendable {
    let capture: Capture
    let url: URL
    let image: UIImage?
    var id: UUID { capture.id }

    /// Nil when the screenshot's file can't be read, which leaves it out rather than failing the rest.
    static func read(_ capture: Capture, from screenshots: ScreenshotCaptures) -> CapturedScreenshot? {
        guard let url = try? screenshots.imageURL(for: capture), let data = try? Data(contentsOf: url) else { return nil }
        return CapturedScreenshot(capture: capture, url: url, image: UIImage(data: data))
    }
}

/// A print, recording or screenshot in a Game's Captures.
enum CapturedItem: Identifiable, @unchecked Sendable {
    case print(CapturedPrint)
    case recording(CapturedRecording)
    case screenshot(CapturedScreenshot)

    var capture: Capture {
        switch self {
        case .print(let print): print.capture
        case .recording(let recording): recording.capture
        case .screenshot(let screenshot): screenshot.capture
        }
    }

    var id: UUID { capture.id }

    /// Nil when the capture's file can't be read.
    static func read(_ capture: Capture, from container: CaptureReaders) -> CapturedItem? {
        switch capture.kind {
        case .print: CapturedPrint.read(capture, from: container.prints).map(CapturedItem.print)
        case .recording: CapturedRecording.read(capture, from: container.recordings).map(CapturedItem.recording)
        case .screenshot: CapturedScreenshot.read(capture, from: container.screenshots).map(CapturedItem.screenshot)
        }
    }
}

/// The use cases that read each kind of capture, to take off the main thread together.
struct CaptureReaders: Sendable {
    let prints: PrintCaptures
    let recordings: RecordingCaptures
    let screenshots: ScreenshotCaptures

    @MainActor init(_ container: AppContainer) {
        prints = container.printCaptures
        recordings = container.recordingCaptures
        screenshots = container.screenshotCaptures
    }
}

/// A Game's captures, read once and shown newest first.
@MainActor
final class CapturesModel: ObservableObject {
    typealias Item = CapturedItem

    @Published private(set) var items: [Item] = []
    @Published private(set) var builds: [Build] = []
    /// Unpinned prints and screenshots the Game keeps, or nil when the setting can't be read and
    /// all are kept.
    @Published private(set) var keptPrints: Int?
    /// Names shared captures.
    @Published private(set) var gameName: String?
    @Published var errorMessage: String?
    @Published var selection = ItemSelection<UUID>()
    @Published var pendingBatchDeletion: BatchDeletionPlan?
    let gameID: UUID
    private let container: AppContainer

    init(container: AppContainer, gameID: UUID) {
        self.container = container
        self.gameID = gameID
    }

    func load() async {
        let readers = CaptureReaders(container)
        let gameID = gameID
        do {
            let loaded = try await Task.detached(priority: .userInitiated) {
                try readers.prints.captures(gameID: gameID).compactMap { CapturedItem.read($0, from: readers) }
            }.value
            items = loaded
            builds = (try? container.repositories.builds.fetchBuilds(gameID: gameID)) ?? []
            gameName = (try? container.repositories.games.fetchGame(id: gameID))?.primaryTitle
            keptPrints = readers.prints.keptPrints()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func setPinned(_ pinned: Bool, _ item: Item) async {
        do {
            try container.printCaptures.setPinned(pinned, captureID: item.id)
            NotificationCenter.default.post(name: .libraryDidChange, object: nil)
        } catch {
            errorMessage = error.localizedDescription
        }
        await load()
    }

    func delete(_ item: Item) async {
        do {
            let deletion = container.libraryDeletion
            try deletion.delete(deletion.planCaptureDeletion(captureIDs: [item.id]))
            RecordingMovieCache.standard.remove(for: item.id)
            NotificationCenter.default.post(name: .libraryDidChange, object: nil)
        } catch {
            errorMessage = container.libraryDeletion.failureMessage(for: error, title: item.capture.kind.displayName)
        }
        await load()
    }

    func requestDeletion(of ids: Set<UUID>) {
        pendingBatchDeletion = container.libraryDeletion.planDeletion(of: items.filter { ids.contains($0.id) }.map {
            LibraryDeletionTarget(kind: .capture, id: $0.id)
        })
    }

    func confirm(_ batch: BatchDeletionPlan) async {
        let result = container.libraryDeletion.delete(batch)
        let kept = Set(result.skipped.map(\.target.id))
        for item in batch.items where !kept.contains(item.target.id) {
            RecordingMovieCache.standard.remove(for: item.target.id)
        }
        NotificationCenter.default.post(name: .libraryDidChange, object: nil)
        if let message = result.failureMessage(after: batch) { errorMessage = message }
        await load()
        selection.ids = kept.intersection(Set(items.map(\.id)))
    }

    /// "Recordings", "Prints" or "Screenshots" when the pending batch holds only one kind,
    /// otherwise "Captures".
    var pendingBatchNoun: String {
        let ids = Set(pendingBatchDeletion.map { ($0.items.map(\.target) + $0.skipped.map(\.target)).map(\.id) } ?? [])
        let kinds = Set(items.filter { ids.contains($0.id) }.map(\.capture.kind))
        guard kinds.count == 1, let kind = kinds.first else { return "Captures" }
        return kind.pluralDisplayName
    }

    var plus: PlusStore { container.plus }
    var shareRecording: ShareRecording { container.shareRecording }

    func saveScreenshot(from recording: CapturedRecording, at position: CMTime) async throws {
        let screenshots = container.screenshotCaptures
        let source = recording.capture
        let url = recording.url
        try await Task.detached(priority: .userInitiated) {
            let png = try RecordingScreenshot.png(from: url, at: position)
            guard try screenshots.save(
                png: png, id: UUID(), gameID: source.gameID,
                buildID: source.buildID, saveProfileID: source.saveProfileID
            ) != nil else { throw CocoaError(.fileWriteUnknown) }
        }.value
        NotificationCenter.default.post(name: .libraryDidChange, object: nil)
        await load()
    }

    func artworkURL() -> URL? {
        guard let game = try? container.repositories.games.fetchGame(id: gameID) else { return nil }
        return container.artworkURL(for: game)
    }
}

/// Makes the files to share several captures: each print as Save or Share writes it, on the
/// remembered background, each screenshot's PNG, and each recording's movie. Movies are kept once made, so starting
/// again after the app returns from the background, which stops video encoding, redoes little.
@MainActor
final class CapturesShareModel: ObservableObject {
    struct Shared: Identifiable {
        let id = UUID()
        let files: [ExportedFile]
    }

    private struct Job: Sendable {
        let items: [CapturedItem]
        let chosen: PrinterPreviewBackground
        let gate: PlusGate
        let artworkURL: URL?
        let gameName: String?
    }

    /// The share of the captures prepared so far, nil when none are being prepared.
    @Published private(set) var progress: Double?
    @Published private(set) var count = 0
    @Published var shared: Shared?
    @Published var errorMessage: String?
    private let cache: RecordingMovieCache
    private var job: Job?
    private var task: Task<Void, Never>?
    private var isSuspended = false

    init(cache: RecordingMovieCache = .standard) {
        self.cache = cache
    }

    func share(_ items: [CapturedItem], chosen: PrinterPreviewBackground, gate: PlusGate, artworkURL: URL?, gameName: String?) {
        guard task == nil, job == nil, !items.isEmpty else { return }
        job = Job(items: items, chosen: chosen, gate: gate, artworkURL: artworkURL, gameName: gameName)
        count = items.count
        progress = 0
        if !isSuspended { start() }
    }

    func cancel() {
        job = nil
        task?.cancel()
        if task == nil { progress = nil }
    }

    func suspend() {
        isSuspended = true
        task?.cancel()
    }

    func resume() {
        isSuspended = false
        guard job != nil, task == nil else { return }
        start()
    }

    private func start() {
        guard let job else { return }
        let cache = cache
        task = Task.detached(priority: .userInitiated) { [self] in
            let result = Result { () throws -> [ExportedFile] in
                let custom = try? PrinterBackgroundStore().load()
                let background = PrinterPreviewBackground.shown(
                    job.chosen,
                    available: PrinterPreviewBackground.available(hasArtwork: job.artworkURL != nil, hasCustom: custom != nil),
                    gate: job.gate
                )
                let count = Double(job.items.count)
                let names = CaptureFilename.unique(job.items.map { item in
                    CaptureFilename.name(
                        game: job.gameName, kind: item.capture.kind, takenAt: item.capture.createdAt,
                        fileExtension: item.capture.kind == .recording ? "mp4" : "png"
                    )
                })
                var files: [ExportedFile] = []
                for (index, item) in job.items.enumerated() {
                    try Task.checkCancellation()
                    switch item {
                    case .print(let print):
                        let png = try background.png(print.slip, custom: custom, artworkURL: job.artworkURL)
                        files.append(try ExportedFile(png: png, filename: names[index]))
                    case .recording(let recording):
                        var reported = 0.0
                        let movie = try cache.movie(for: recording.id, recordingAt: recording.url) { fraction in
                            guard fraction - reported >= 0.01 || fraction >= 1 else { return }
                            reported = fraction
                            Task { @MainActor in self.progress = (Double(index) + fraction) / count }
                        }
                        files.append(try ExportedFile(sharing: movie, as: names[index]))
                    case .screenshot(let screenshot):
                        files.append(try ExportedFile(
                            png: SharedScreenshot.enlarge(Data(contentsOf: screenshot.url)), filename: names[index]
                        ))
                    }
                    let done = Double(index + 1) / count
                    Task { @MainActor in self.progress = done }
                }
                return files
            }
            await finish(result)
        }
    }

    private func finish(_ result: Result<[ExportedFile], Error>) {
        task = nil
        // The encoder can fail before the background notice arrives, so a failure while the app
        // isn't active counts as an interruption too.
        if isSuspended || UIApplication.shared.applicationState == .background, job != nil,
           case .failure = result {
            isSuspended = true
            return
        }
        progress = nil
        job = nil
        switch result {
        case .success(let files):
            shared = Shared(files: files)
        case .failure(let error) where error is CancellationError:
            break
        case .failure(let error):
            errorMessage = RecordingVideoExport.isOutOfSpace(error)
                ? "Couldn’t make the videos. Free up space on your iPhone, then try again."
                : "Couldn’t prepare them to share. Try again."
        }
    }
}

/// The Game's Captures: its prints, recordings and screenshots in a grid, filterable by the Build
/// they came from and by kind.
struct CapturesView: View {
    @StateObject private var model: CapturesModel
    @Environment(\.dismiss) private var dismiss
    /// Nil shows every Build.
    @State private var buildFilter: UUID?
    /// Nil shows every kind.
    @State private var kindFilter: CaptureKind?
    @State private var opened: CapturedItem?
    @StateObject private var sharing = CapturesShareModel()
    /// The background prints are shared on, as the print preview last chose.
    @AppStorage(PrinterPreviewBackground.storageKey) private var printBackground = PrinterPreviewBackground.transparent

    init(container: AppContainer, gameID: UUID) {
        _model = StateObject(wrappedValue: CapturesModel(container: container, gameID: gameID))
    }

    private var shown: [CapturedItem] {
        model.items.filter {
            (buildFilter == nil || $0.capture.buildID == buildFilter) && (kindFilter == nil || $0.capture.kind == kindFilter)
        }
    }

    /// The kinds the Game has, in the order the filter lists them.
    private var capturedKinds: [CaptureKind] {
        let kinds = Set(model.items.map(\.capture.kind))
        return CaptureKind.allCases.filter { kinds.contains($0) }
    }

    /// Builds that made at least one capture, in the Game's order.
    private var capturingBuilds: [Build] {
        let used = Set(model.items.compactMap(\.capture.buildID))
        return model.builds.filter { used.contains($0.id) }
    }

    var body: some View {
        NavigationStack {
            Group {
                if model.items.isEmpty {
                    ContentUnavailableView(
                        "No Captures", systemImage: "camera",
                        description: Text("Prints, recordings and screenshots from this Game appear here.")
                    )
                } else {
                    ScrollView {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 12)], spacing: 12) {
                            ForEach(shown) { item in cell(item) }
                        }
                        .padding()
                        if let kept = model.keptPrints, model.items.contains(where: { $0.capture.kind.countsTowardKeptCaptures }) {
                            Text("The newest \(kept) prints and screenshots are kept, together. Older ones go to Recently Deleted at the next print or screenshot; pinned ones stay.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .padding(.horizontal)
                        }
                    }
                }
            }
            .disabled(sharing.progress != nil)
            .overlay {
                if let progress = sharing.progress {
                    VStack(spacing: 12) {
                        ProgressView(value: progress) {
                            Text(sharing.count == 1 ? "Preparing to Share…" : "Preparing \(sharing.count) to Share…")
                        }
                        Button("Cancel", role: .cancel) { sharing.cancel() }
                    }
                    .padding()
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                    .padding()
                }
            }
            .navigationTitle("Captures")
            .navigationBarTitleDisplayMode(.inline)
            .selectionControls(
                selection: $model.selection, available: Set(shown.map(\.id)), selectAll: true,
                share: {
                    sharing.share(
                        model.items.filter { model.selection.ids.contains($0.id) }, chosen: printBackground,
                        gate: model.plus.gate, artworkURL: model.artworkURL(), gameName: model.gameName
                    )
                }
            ) {
                model.requestDeletion(of: model.selection.ids)
            }
            .batchDeletionAlert(plan: $model.pendingBatchDeletion, noun: model.pendingBatchNoun) { batch in
                Task { await model.confirm(batch) }
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    if !model.selection.isSelecting { Button("Done") { dismiss() } }
                }
                if capturingBuilds.count > 1 || (capturingBuilds.count == 1 && model.items.contains { $0.capture.buildID == nil }) {
                    ToolbarItem(placement: .topBarLeading) {
                        Picker("Build", selection: $buildFilter) {
                            Text("All Builds").tag(UUID?.none)
                            ForEach(capturingBuilds) { build in Text(build.displayName).tag(Optional(build.id)) }
                        }
                        .pickerStyle(.menu)
                    }
                }
                if capturedKinds.count > 1 {
                    ToolbarItem(placement: .topBarLeading) {
                        Picker("Kind", selection: $kindFilter) {
                            Text("All Captures").tag(CaptureKind?.none)
                            ForEach(capturedKinds, id: \.self) { kind in Text(kind.pluralDisplayName).tag(Optional(kind)) }
                        }
                        .pickerStyle(.menu)
                    }
                }
            }
            .task { await model.load() }
            .onReceive(NotificationCenter.default.publisher(for: .libraryDidChange)) { _ in
                Task { await model.load() }
            }
            .sheet(item: $opened) { item in
                switch item {
                case .print(let print):
                    PrinterPreview(
                        slips: [print.slip], plus: model.plus, gameArtworkURL: model.artworkURL(),
                        gameName: model.gameName, printedAt: print.capture.createdAt, keeping: .captured,
                        onDiscard: { _ in Task { await model.delete(item) } }
                    )
                case .recording(let recording):
                    RecordingCaptureView(
                        recording: recording, gameName: model.gameName, share: model.shareRecording,
                        saveScreenshot: { try await model.saveScreenshot(from: recording, at: $0) }
                    ) { Task { await model.delete(item) } }
                case .screenshot(let screenshot):
                    ScreenshotCaptureView(screenshot: screenshot, gameName: model.gameName) { Task { await model.delete(item) } }
                }
            }
            .sheet(item: $sharing.shared) { shared in ExportedFileSheet(files: shared.files) }
            .alert("Couldn’t Share", isPresented: Binding(
                get: { sharing.errorMessage != nil }, set: { if !$0 { sharing.errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(sharing.errorMessage ?? "")
            }
            .onDisappear { sharing.cancel() }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)) { _ in
                sharing.suspend()
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in
                sharing.resume()
            }
            .alert("Couldn’t Update Captures", isPresented: Binding(
                get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(model.errorMessage ?? "")
            }
            .errorHaptic(isShowing: model.errorMessage != nil)
        }
    }

    private func cell(_ item: CapturedItem) -> some View {
        let selecting = model.selection.isSelecting
        let selected = model.selection.ids.contains(item.id)
        return Button {
            if selecting { model.selection.toggle(item.id) } else { opened = item }
        } label: {
            ZStack(alignment: .topTrailing) {
                CaptureThumbnailView(item: item)
                    .opacity(selecting && !selected ? 0.6 : 1)
                if item.capture.isPinned {
                    Image(systemName: "pin.fill")
                        .font(.caption)
                        .padding(4)
                        .background(.thinMaterial, in: Circle())
                        .padding(4)
                        .accessibilityLabel("Pinned")
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if selecting {
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, selected ? Color.accentColor : Color.black.opacity(0.35))
                        // Keeps the empty ring visible on a print's white paper.
                        .shadow(color: .black.opacity(0.5), radius: 1)
                        .padding(6)
                        .accessibilityHidden(true)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(Self.accessibilityLabel(item)))
        .accessibilityAddTraits(selecting && selected ? .isSelected : [])
        .contextMenu {
            if !selecting {
                // Pinning keeps a print or screenshot past the kept limit, which recordings don't have.
                if item.capture.kind.countsTowardKeptCaptures {
                    Button(item.capture.isPinned ? "Unpin" : "Pin", systemImage: item.capture.isPinned ? "pin.slash" : "pin") {
                        Task { await model.setPinned(!item.capture.isPinned, item) }
                    }
                }
                Button("Delete", systemImage: "trash", role: .destructive) {
                    Task { await model.delete(item) }
                }
            }
        }
    }

    private static func accessibilityLabel(_ item: CapturedItem) -> String {
        let date = item.capture.createdAt.formatted(date: .abbreviated, time: .shortened)
        switch item {
        case .print: return "Print, \(date)"
        case .recording(let recording): return "Recording, \(recording.durationText), \(date)"
        case .screenshot: return "Screenshot, \(date)"
        }
    }
}

/// A capture's thumbnail: a print on its paper, a recording's first frame with its length, or a
/// screenshot.
struct CaptureThumbnailView: View {
    let item: CapturedItem

    var body: some View {
        switch item {
        case .print(let print): PrintThumbnailView(image: print.thumbnail)
        case .recording(let recording): RecordingThumbnailView(recording: recording)
        case .screenshot(let screenshot): ScreenshotThumbnailView(image: screenshot.image)
        }
    }
}

/// A screenshot on black, keeping its pixel grid.
struct ScreenshotThumbnailView: View {
    let image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .interpolation(.none)
                    .resizable()
                    .scaledToFit()
            } else {
                Image(systemName: "photo").foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 96, maxHeight: 160)
        .padding(6)
        .background(Color.black, in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.quaternary))
    }
}

/// A recording's first frame on black, keeping its pixel grid, with its length in the corner.
struct RecordingThumbnailView: View {
    let recording: CapturedRecording

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            Group {
                if let image = recording.thumbnail {
                    Image(uiImage: image)
                        .interpolation(.none)
                        .resizable()
                        .scaledToFit()
                } else {
                    Image(systemName: "video").foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 96, maxHeight: 160)
            Label(recording.durationText, systemImage: "video.fill")
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.white)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(.black.opacity(0.6), in: Capsule())
                .padding(4)
        }
        .padding(6)
        .background(Color.black, in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.quaternary))
    }
}

/// A print's thumbnail on paper-white, keeping its pixel grid.
struct PrintThumbnailView: View {
    let image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image)
                    .interpolation(.none)
                    .resizable()
                    .scaledToFit()
            } else {
                Image(systemName: "printer").foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 96, maxHeight: 160)
        .padding(6)
        .background(Color(white: 0.97), in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.quaternary))
    }
}

/// The Captures row in Game Details: the newest captures and a way into all of them. Game Details
/// loads them, since an empty section has no view to load from, and presents all of them: a
/// List applies a Section's modifiers to each of its rows, so a sheet here would be presented
/// from both rows at once and close as it opened.
struct CapturesSection: View {
    struct Preview: Sendable {
        var recent: [CapturedItem] = []
        var count = 0
        /// The kind of every capture, or nil when there are several.
        var onlyKind: CaptureKind?
    }

    let preview: Preview
    let showAll: () -> Void

    var body: some View {
        if preview.count > 0 {
            Section {
                HStack(spacing: 8) {
                    // Three to a row, so one or two keep the same size.
                    ForEach(0..<3, id: \.self) { index in
                        Group {
                            if preview.recent.indices.contains(index) {
                                CaptureThumbnailView(item: preview.recent[index])
                            } else {
                                Color.clear
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture { showAll() }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(preview.count) \(countName.lowercased())")
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { showAll() }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            } header: {
                HStack {
                    Text("Captures")
                    Spacer()
                    Button("Show All", action: showAll)
                        .font(.subheadline)
                        .textCase(nil)
                        .accessibilityLabel(preview.count == 1 ? "Show \(countName)" : "Show All \(preview.count) \(countName)")
                }
            }
        }
    }

    /// "Print", "Recordings", or "Captures" when there are several kinds.
    private var countName: String {
        guard let kind = preview.onlyKind else { return preview.count == 1 ? "Capture" : "Captures" }
        return preview.count == 1 ? kind.displayName : kind.pluralDisplayName
    }

    /// The Game's newest captures for the row, read off the main thread.
    static func load(container: AppContainer, gameID: UUID) async -> Preview {
        let readers = CaptureReaders(container)
        return await Task.detached(priority: .utility) { () -> Preview in
            guard let captures = try? readers.prints.captures(gameID: gameID) else { return Preview() }
            let items = captures.prefix(3).compactMap { CapturedItem.read($0, from: readers) }
            let kinds = Set(captures.map(\.kind))
            return Preview(recent: items, count: captures.count, onlyKind: kinds.count == 1 ? kinds.first : nil)
        }.value
    }
}
