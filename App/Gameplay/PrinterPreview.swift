import EmulationCore
import EmulatorDomain
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers
import UIKit

typealias PrinterPreviewController = PrinterSheetController<PrinterPreview>
typealias PrinterLogController = PrinterSheetController<PrinterLogView>

/// A sheet over the paused game, such as a print or the Game's Captures, which tells the game
/// when it has gone.
@MainActor
final class PrinterSheetController<Content: View>: UIHostingController<Content>, UIAdaptivePresentationControllerDelegate {
    var onClose: (() -> Void)?
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { .portrait }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        presentationController?.delegate = self
    }

    func presentationControllerDidDismiss(_ presentationController: UIPresentationController) { finish() }

    private func finish() {
        let close = onClose
        onClose = nil
        close?()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        // A share sheet can cover this view without dismissing the print preview.
        if isBeingDismissed || presentingViewController == nil { finish() }
    }
}

enum PrinterPreviewBackground: String, CaseIterable, Sendable {
    case transparent, light, dark, wood, printer, gameArtwork, custom
    /// Where the last background chosen is kept.
    static let storageKey = "printer.background"
    var title: String {
        switch self {
        case .transparent: "Transparent"
        case .light: "Light"
        case .dark: "Dark"
        case .wood: "Wood"
        case .printer: "Printer"
        case .gameArtwork: "Artwork"
        case .custom: "Custom"
        }
    }
    var flat: PrinterBackground {
        switch self {
        case .dark: .dark
        case .transparent: .transparent
        default: .light
        }
    }
    /// Transparent, Light and Dark stay free.
    var needsPlus: Bool {
        switch self {
        case .transparent, .light, .dark: false
        case .wood, .printer, .gameArtwork, .custom: true
        }
    }

    /// The background a print shows and exports: the remembered choice, or Transparent where it
    /// isn't offered, as for Game Artwork in Quick Play, or needs Plus. The remembered choice
    /// itself is kept for when it's offered again.
    static func shown(_ chosen: Self, available: [Self], gate: PlusGate) -> Self {
        available.contains(chosen) && !gate.isLocked(chosen.needsPlus) ? chosen : .transparent
    }

    /// Every background, less Game Artwork without the Game's artwork and Custom without a saved image.
    static func available(hasArtwork: Bool, hasCustom: Bool) -> [Self] {
        allCases.filter {
            switch $0 {
            case .gameArtwork: hasArtwork
            case .custom: hasCustom
            default: true
            }
        }
    }

    /// The print on this background as the PNG Save or Share writes. It decodes and draws, so call
    /// it off the main thread.
    func png(_ slip: PrinterSlip, custom: PrinterBackgroundImage?, artworkURL: URL?) throws -> Data {
        if self == .printer {
            guard let data = PrinterScene.render(slip)?.pngData() else { throw PrinterBackgroundStore.ImageError.invalidImage }
            return data
        }
        let image: PrinterSlipRenderer.Image
        switch self {
        case .wood: image = PrinterSlipRenderer.render(slip, image: try PrinterBackgroundStore.wood())
        case .custom:
            guard let custom else { throw PrinterBackgroundStore.ImageError.invalidImage }
            image = PrinterSlipRenderer.render(slip, image: custom)
        case .gameArtwork:
            guard let artworkURL else { throw PrinterBackgroundStore.ImageError.invalidImage }
            image = PrinterSlipRenderer.render(slip, image: try PrinterBackgroundStore.decode(PrinterBackgroundStore.readFile(artworkURL)))
        default: image = PrinterSlipRenderer.render(slip, background: flat)
        }
        return try PNGFrameEncoder(preservesAlpha: true).encode(EmulatorVideoFrame(
            width: image.width, height: image.height,
            bgra8888: image.bgra8888, emulatedNanoseconds: 0
        ))
    }
}

struct PrinterPreview: View {
    /// Where the prints shown are kept, which the note under them says.
    enum Keeping {
        /// Only until the game closes.
        case session
        /// In the Game's Captures.
        case captures
        /// With the Quick Play session, until it is added to the library.
        case quickPlay
        /// Opened from Captures, which needs no note.
        case captured
    }

    let backgrounds = PrinterBackgroundStore()
    let slips: [PrinterSlip]
    /// Wood, Printer, Game Artwork and Custom need Plus.
    @ObservedObject var plus: PlusStore
    /// The Game's library artwork file, when it has one.
    var gameArtworkURL: URL?
    /// Names the shared image. Nil leaves the game's name out of it.
    var gameName: String?
    /// When the print came out, for its shared name. Nil names it for when it's shared, which for
    /// a print just out of the printer is close enough.
    var printedAt: Date?
    var keeping = Keeping.session
    /// The Game's Captures, offered as All Prints.
    var makeCapturesView: (() -> AnyView)?
    /// Removes a print wherever it is kept. Nil offers no Discard.
    var onDiscard: ((PrinterSlip) -> Void)?
    /// Discarded here, and left out until the sheet closes.
    @State private var discarded: Set<UUID> = []
    @State private var confirmsDiscard = false
    @State private var showsCaptures = false
    @State private var lockedFeature: PlusRoadmap.Item?
    @Environment(\.dismiss) private var dismiss
    @State private var selected = 0
    /// The last background chosen, kept between previews and games.
    @AppStorage(PrinterPreviewBackground.storageKey) private var chosen = PrinterPreviewBackground.transparent
    @State private var thumbnails: [PrinterPreviewBackground: UIImage] = [:]
    @State private var customVersion = 0
    @State private var png: Data?
    @State private var error: String?
    @State private var shareFailed = false
    @State private var retry = 0
    @State private var photo: PhotosPickerItem?
    @State private var showImageImporter = false
    @State private var showPhotoPicker = false
    @State private var importing = false
    @State private var loadedCustom = false
    @State private var customImage: PrinterBackgroundImage?
    @State private var importError: String?
    @State private var shared: PrinterSharedImage?

    private var ordered: [PrinterSlip] { slips.reversed().filter { !discarded.contains($0.id) } }
    private var note: String? {
        switch keeping {
        case .session: "The last 10 prints stay here until the game closes. Save a copy to keep them."
        case .captures: "Prints are kept in the Game’s Captures. The last 10 from this session are here."
        case .quickPlay: "Prints stay with this Quick Play session and move to the Game’s Captures when you add it to the library."
        case .captured: nil
        }
    }
    private var discardMessage: String {
        switch keeping {
        case .captures, .captured: "The print moves to Recently Deleted."
        case .session, .quickPlay: "The print is removed and can’t be brought back."
        }
    }
    private var renderKey: String { "\(selected)-\(background.rawValue)-\(retry)-\(loadedCustom)-\(discarded.count)" }
    private var available: [PrinterPreviewBackground] {
        PrinterPreviewBackground.available(hasArtwork: gameArtworkURL != nil, hasCustom: customImage != nil)
    }
    private var background: PrinterPreviewBackground {
        PrinterPreviewBackground.shown(chosen, available: available, gate: plus.gate)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                if ordered.count > 1 {
                    Picker("Print", selection: $selected) {
                        ForEach(ordered.indices, id: \.self) { index in
                            Text("Print \(ordered.count - index)").tag(index)
                        }
                    }
                    .pickerStyle(.menu)
                    .disabled(png == nil && error == nil)
                }
                if importing { ProgressView("Loading background") }
                ScrollView {
                    if let png, let image = UIImage(data: png) {
                        Image(uiImage: image)
                            .interpolation(.none)
                            .resizable()
                            .scaledToFit()
                            .accessibilityLabel("Printed slip")
                    } else if let error {
                        VStack(spacing: 12) {
                            Text(error).foregroundStyle(.secondary)
                            Button("Try Again") { retry += 1 }
                        }
                    } else {
                        ProgressView("Preparing print")
                    }
                }
                backgroundSwatches
                if let note {
                    Text(note)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                HStack {
                    if onDiscard != nil {
                        Button("Discard", systemImage: "trash", role: .destructive) { confirmsDiscard = true }
                            .buttonStyle(.bordered)
                            .disabled(!ordered.indices.contains(selected))
                    }
                    Button("Save or Share", systemImage: "square.and.arrow.up") {
                        guard let png else { return }
                        do {
                            shared = try PrinterSharedImage(
                                png: png,
                                filename: CaptureFilename.name(game: gameName, kind: .print, takenAt: printedAt ?? Date(), fileExtension: "png")
                            )
                        }
                        catch { shareFailed = true }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(png == nil)
                }
            }
            .padding()
            .navigationTitle("Prints")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
                if makeCapturesView != nil {
                    ToolbarItem(placement: .topBarLeading) { Button("All Prints") { showsCaptures = true } }
                }
            }
            .sheet(isPresented: $showsCaptures) { makeCapturesView?() }
            .confirmationDialog("Discard This Print?", isPresented: $confirmsDiscard, titleVisibility: .visible) {
                Button("Discard Print", role: .destructive) { discardSelected() }
            } message: {
                Text(discardMessage)
            }
            .task(id: renderKey) { await render() }
            .task(id: "\(loadedCustom)-\(customVersion)") { await loadThumbnails() }
            .task {
                let store = backgrounds
                defer { loadedCustom = true }
                do { customImage = try await Task.detached { try store.load() }.value }
                catch { importError = "The saved background could not be opened. Choose another image." }
            }
            .task(id: photo) {
                guard let photo else { return }
                importing = true
                defer { importing = false; self.photo = nil }
                do {
                    guard let data = try await photo.loadTransferable(type: Data.self) else { throw PrinterBackgroundStore.ImageError.invalidImage }
                    try await useCustom(data)
                } catch { importError = "Could not use this image. Choose a photo or image file under 25 MB." }
            }
            .alert("Background Unavailable", isPresented: Binding(get: { importError != nil }, set: { if !$0 { importError = nil } })) {
                Button("OK", role: .cancel) { importError = nil }
            } message: { Text(importError ?? "") }
            .alert("Could Not Share Print", isPresented: $shareFailed) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("The image could not be saved for sharing. Check available storage and try again.")
            }
            .sheet(item: $shared) { image in ExportedFileSheet(file: image.file) }
            .plusSheet(feature: $lockedFeature, store: plus)
        }
    }

    /// Backgrounds as small previews, like a wallpaper picker. The last tile is the one custom slot:
    /// empty, it asks for an image; filled, it selects like the others, and touching and holding it
    /// replaces or removes the image.
    private var backgroundSwatches: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Background").font(.subheadline.weight(.semibold))
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(available.filter { $0 != .custom }, id: \.self) { swatchButton($0) }
                    if customImage != nil {
                        swatchButton(.custom).contextMenu {
                            if !plus.gate.isLocked(PrinterPreviewBackground.custom.needsPlus) {
                                sourceButtons(photos: "Replace from Photos…", files: "Replace from Files…")
                            }
                            Button(role: .destructive) { removeCustom() } label: {
                                Label("Remove Background", systemImage: "trash")
                            }
                        }
                    } else if plus.gate.isLocked(PrinterPreviewBackground.custom.needsPlus) {
                        Button { lockedFeature = .printBackgrounds } label: { emptyCustomTile(locked: true) }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Custom background, Plus feature")
                    } else {
                        Menu {
                            sourceButtons(photos: "From Photos…", files: "From Files…")
                        } label: {
                            emptyCustomTile(locked: false)
                        }
                        .accessibilityLabel("Custom background")
                        .accessibilityHint("Choose an image from Photos or Files")
                    }
                }
                .padding(2)
            }
            .disabled(importing || !loadedCustom)
            // Each picker hangs off its own view and opens once the menu has closed, since a menu
            // took the pickers down with it before.
            .photosPicker(isPresented: $showPhotoPicker, selection: $photo, matching: .images)
            .background(Color.clear.fileImporter(isPresented: $showImageImporter, allowedContentTypes: [.image], onCompletion: importFile))
        }
    }

    /// Without Plus, a Plus background stays listed with the Plus badge, and choosing it opens the
    /// Plus screen and saves nothing.
    private func swatchButton(_ option: PrinterPreviewBackground) -> some View {
        let isSelected = option == background
        let locked = plus.gate.isLocked(option.needsPlus)
        return Button {
            if locked {
                lockedFeature = .printBackgrounds
            } else {
                chosen = option
            }
        } label: {
            swatchLabel(option.title, isSelected: isSelected, locked: locked) {
                swatchFill(option)
                    .overlay {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(isSelected ? Color.accentColor : Color.secondary.opacity(0.3), lineWidth: isSelected ? 3 : 1)
                    }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(locked ? "\(option.title) background, Plus feature" : "\(option.title) background")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    /// The Custom slot before an image is chosen.
    private func emptyCustomTile(locked: Bool) -> some View {
        swatchLabel(PrinterPreviewBackground.custom.title, locked: locked) {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.secondary.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [4]))
                .overlay { Image(systemName: "plus").font(.title3).foregroundStyle(.tint) }
        }
    }

    private func swatchLabel(
        _ title: String, isSelected: Bool = false, locked: Bool = false, @ViewBuilder tile: () -> some View
    ) -> some View {
        VStack(spacing: 4) {
            tile()
                .frame(width: 56, height: 56)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(alignment: .bottom) {
                    if locked { PlusBadge().padding(.bottom, 4) }
                }
            Text(title)
                .font(.caption)
                .foregroundStyle(isSelected ? .primary : .secondary)
        }
    }

    @ViewBuilder
    private func swatchFill(_ option: PrinterPreviewBackground) -> some View {
        switch option {
        case .transparent: Checkerboard()
        case .light: Color(white: 0.96)
        case .dark: Color(white: 0.16)
        case .printer: PrinterSwatch()
        case .wood, .gameArtwork, .custom:
            if let image = thumbnails[option] {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Color.secondary.opacity(0.2)
            }
        }
    }

    @ViewBuilder
    private func sourceButtons(photos: String, files: String) -> some View {
        Button { present { showPhotoPicker = true } } label: { Label(photos, systemImage: "photo") }
        Button { present { showImageImporter = true } } label: { Label(files, systemImage: "folder") }
    }

    private func loadThumbnails() async {
        let sources: [(PrinterPreviewBackground, URL?)] = [
            (.wood, Bundle.main.url(forResource: "PrinterWood", withExtension: "jpg")),
            (.gameArtwork, gameArtworkURL),
            (.custom, customImage == nil ? nil : backgrounds.customURL),
        ]
        thumbnails = await Task.detached(priority: .utility) {
            var images: [PrinterPreviewBackground: UIImage] = [:]
            for case let (option, url?) in sources {
                guard let image = UIImage(contentsOfFile: url.path), image.size.width > 0, image.size.height > 0 else { continue }
                let scale = 168 / min(image.size.width, image.size.height)
                images[option] = image.preparingThumbnail(of: CGSize(width: image.size.width * scale, height: image.size.height * scale))
            }
            return images
        }.value
    }

    /// Lets the menu finish closing before a system picker takes its place.
    private func present(_ show: @escaping @MainActor () -> Void) {
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(350))
            show()
        }
    }

    private func importFile(_ result: Result<URL, Error>) {
        guard case .success(let url) = result else {
            if case .failure(let error) = result, (error as NSError).code != NSUserCancelledError {
                importError = "The image could not be opened. Try another file."
            }
            return
        }
        importing = true
        Task {
            defer { importing = false }
            do {
                let data = try await Task.detached { try PrinterBackgroundStore.readFile(url) }.value
                try await useCustom(data)
            } catch { importError = "Could not use this image. Choose a photo or image file under 25 MB." }
        }
    }

    @MainActor
    private func useCustom(_ data: Data) async throws {
        let store = backgrounds
        let image = try await Task.detached { try store.save(data) }.value
        customImage = image
        customVersion += 1
        chosen = .custom
        retry += 1
    }

    private func removeCustom() {
        do {
            try backgrounds.remove()
            customImage = nil
            customVersion += 1
            if chosen == .custom { chosen = .transparent }
        } catch { importError = "Could not remove the saved background. Try again." }
    }

    /// Removes the print shown and moves to the next one, or closes the sheet after the last.
    private func discardSelected() {
        guard ordered.indices.contains(selected) else { return }
        let slip = ordered[selected]
        onDiscard?(slip)
        discarded.insert(slip.id)
        png = nil
        if ordered.isEmpty { dismiss() } else { selected = min(selected, ordered.count - 1) }
    }

    @MainActor
    private func render() async {
        png = nil
        error = nil
        // A remembered Custom background can't be drawn until the saved image has loaded.
        guard loadedCustom, ordered.indices.contains(selected) else { return }
        let slip = ordered[selected]
        let background = background
        let custom = customImage
        let artworkURL = gameArtworkURL
        do {
            let data = try await Task.detached(priority: .userInitiated) {
                try background.png(slip, custom: custom, artworkURL: artworkURL)
            }.value
            try Task.checkCancellation()
            png = data
        } catch is CancellationError {
        } catch {
            self.error = "Could not prepare the image. Try again."
        }
    }
}

private final class PrinterSharedImage: Identifiable, Sendable {
    let id = UUID()
    let file: ExportedFile
    init(png: Data, filename: String) throws { file = try ExportedFile(png: png, filename: filename) }
}

/// The Printer background's tile: a gray printer with its smoked lid, the paper rising from the
/// slot in its black panel, and the red light.
private struct PrinterSwatch: View {
    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            ZStack(alignment: .top) {
                Color(white: 0.1)
                RoundedRectangle(cornerRadius: size.width * 0.08)
                    .fill(Color(red: 0.82, green: 0.81, blue: 0.78))
                    .frame(width: size.width * 0.9, height: size.height * 0.78)
                    .offset(y: size.height * 0.2)
                Rectangle()
                    .fill(Color(red: 0.36, green: 0.38, blue: 0.40))
                    .frame(width: size.width * 0.74, height: size.height * 0.24)
                    .offset(y: size.height * 0.24)
                Rectangle()
                    .fill(Color(white: 0.97))
                    .frame(width: size.width * 0.5, height: size.height * 0.44)
                    .offset(y: size.height * 0.06)
                Rectangle()
                    .fill(Color(white: 0.03))
                    .frame(width: size.width * 0.78, height: size.height * 0.28)
                    .offset(y: size.height * 0.5)
                Circle()
                    .fill(Color.red)
                    .frame(width: size.width * 0.09)
                    .offset(x: size.width * 0.26, y: size.height * 0.64)
                Circle()
                    .fill(Color(red: 0.69, green: 0.13, blue: 0.40))
                    .frame(width: size.width * 0.16)
                    .offset(x: -size.width * 0.24, y: size.height * 0.8)
            }
        }
    }
}

/// The usual sign for transparency: a light gray checkerboard.
private struct Checkerboard: View {
    var body: some View {
        Canvas { context, size in
            let cell: CGFloat = 8
            for row in 0..<Int((size.height / cell).rounded(.up)) {
                for column in 0..<Int((size.width / cell).rounded(.up)) where (row + column).isMultiple(of: 2) {
                    let square = CGRect(x: CGFloat(column) * cell, y: CGFloat(row) * cell, width: cell, height: cell)
                    context.fill(Path(square), with: .color(Color(white: 0.8)))
                }
            }
        }
        .background(Color.white)
    }
}
