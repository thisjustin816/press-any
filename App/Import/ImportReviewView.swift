import CoreTransferable
import EmulatorApplication
import Importing
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct ImportReviewView: View {
    @ObservedObject var model: ImportReviewViewModel
    let onImported: (ROMImportResult) -> Void
    let onCancel: () -> Void
    /// Whether this view closes its sheet once the ROM is imported. A host that has more to show
    /// afterward, such as an offer to migrate a save, turns it off and closes the sheet itself.
    var dismissesAfterImport = true
    /// Set in the import list, where Done keeps the changes and the list imports them later.
    var onDone: (() -> Void)?

    @Environment(\.dismiss) private var dismiss
    /// Holds a successful ROM import until any attachment failure has been read.
    @State private var importedWithWarning: ROMImportResult?

    var body: some View {
        NavigationStack {
            Form {
                ImportDestinationSection(model: model)

                if model.isExactDuplicate {
                    if model.variableMapURL != nil { ImportVariableMapSection(model: model) }
                } else {
                    ImportBuildNameSection(model: model)
                    if model.canChooseArtwork { ImportArtworkLink(model: model) }
                    Section {
                        NavigationLink("Details") { ImportDetailsView(model: model) }
                            .accessibilityIdentifier("importReview.details")
                    } footer: {
                        Text("Base and Preferred Build settings, version, region, and ROM header.")
                    }
                }

                if let message = model.errorMessage {
                    Section {
                        Text(message)
                            .foregroundStyle(.red)
                    }
                }
            }
            .scrollOverflowCue()
            .navigationTitle("Import Review")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar }
        }
        .interactiveDismissDisabled()
        .alert(
            "ROM Imported",
            isPresented: Binding(get: { importedWithWarning != nil }, set: { if !$0 { finishWithWarning() } })
        ) {
            Button("OK") { finishWithWarning() }
        } message: {
            Text(model.importWarning ?? "")
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        if let onDone {
            ToolbarItem(placement: .confirmationAction) {
                Button("Done", action: onDone).disabled(!model.canCommit)
            }
        } else {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") {
                    model.cancel()
                    onCancel()
                    dismiss()
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Import", action: importROM).disabled(!model.canCommit)
            }
        }
    }

    private func importROM() {
        // A failure shows in the form, from the model.
        guard let result = try? model.commit() else { return }
        guard model.importWarning == nil else {
            importedWithWarning = result
            return
        }
        onImported(result)
        if dismissesAfterImport { dismiss() }
    }

    private func finishWithWarning() {
        guard let result = importedWithWarning else { return }
        importedWithWarning = nil
        onImported(result)
        if dismissesAfterImport { dismiss() }
    }
}

/// Everything about the ROM and its Build that import fills in by itself.
private struct ImportDetailsView: View {
    @ObservedObject var model: ImportReviewViewModel

    var body: some View {
        Form {
            ImportBuildSection(model: model)
            ImportBuildDetailsSections(model: model)
            if model.variableMapURL != nil { ImportVariableMapSection(model: model) }

            Section {
                LabeledContent("File", value: model.analysis.originalFilename)
                LabeledContent("Suggested Filename", value: model.normalizedFilename)
                LabeledContent("Header title", value: model.analysis.header.title.isEmpty ? "Unknown" : model.analysis.header.title)
                LabeledContent("System", value: model.analysis.header.system.displayName)
                LabeledContent("SHA-256", value: model.shortHash + "…")
                if !model.analysis.header.headerChecksumValid {
                    Label("Header checksum is not valid", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.orange)
                }
            } header: {
                Text("ROM")
            } footer: {
                if !model.analysis.header.headerChecksumValid {
                    Text("The checksum covers the title and cartridge details at the start of the ROM. Homebrew and patched ROMs sometimes leave it wrong, and an original \(model.analysis.header.system == .gameBoyAdvance ? "Game Boy Advance" : "Game Boy") won’t start them.")
                }
            }

            ToolchainSection(reports: model.analysis.toolchainReports)
        }
        .scrollOverflowCue()
        .navigationTitle("Details")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Offered for a GB Studio variable map that sat beside the ROM in its ZIP.
private struct ImportVariableMapSection: View {
    @ObservedObject var model: ImportReviewViewModel

    var body: some View {
        Section {
            Toggle("Attach Variable Map", isOn: $model.includeVariableMap)
            Text(model.variableMapURL?.lastPathComponent ?? "").foregroundStyle(.secondary)
        } footer: {
            Text("Found beside this ROM in the ZIP. Kept on this exact Build, including when the ROM is already in your library.")
        }
    }
}

/// The artwork the Game will have, which opens the choices for changing it.
private struct ImportArtworkLink: View {
    @ObservedObject var model: ImportReviewViewModel

    var body: some View {
        Section {
            NavigationLink {
                Form { ImportArtworkSection(model: model) }
                    .scrollOverflowCue()
                    .navigationTitle("Artwork")
                    .navigationBarTitleDisplayMode(.inline)
            } label: {
                HStack(spacing: 12) {
                    if let data = model.artworkPreview, let image = UIImage(data: data) {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 56, height: 56)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                            .accessibilityHidden(true)
                    }
                    LabeledContent("Artwork", value: status)
                }
            }
            .accessibilityIdentifier("importReview.artwork")
        }
        .task(id: model.artworkRequest) { await model.loadAutomaticArtwork() }
    }

    private var status: String {
        if model.artwork != nil { return "Chosen" }
        if model.proposedAutomaticArtwork != nil { return "Found" }
        if model.findingArtwork { return "Looking…" }
        return model.replacesArtwork ? "Kept" : "None"
    }
}

/// Artwork is previewed before import and assigned only after the ROM is committed.
struct ImportArtworkSection: View {
    @ObservedObject var model: ImportReviewViewModel

    @State private var photoItem: PhotosPickerItem?
    @State private var showsFileImporter = false

    var body: some View {
        Section {
            if let data = model.artworkPreview, let image = UIImage(data: data) {
                HStack {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 72, height: 72)
                        .clipShape(RoundedRectangle(cornerRadius: 8))
                        .accessibilityLabel(model.artwork != nil ? "Chosen artwork" : "Proposed automatic artwork")
                    Spacer()
                    Button("Remove", role: .destructive) { model.removeArtwork() }
                }
            }
            if model.canPreviewAutomaticArtwork, model.artwork == nil {
                Toggle("Find Artwork Automatically", isOn: $model.useAutomaticArtwork)
                if model.findingArtwork {
                    ProgressView("Finding Artwork…")
                } else if let proposal = model.proposedAutomaticArtwork {
                    if let base = proposal.provenance.inheritedFrom {
                        Text("Artwork from the base game: \(base)")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    Link("View Source", destination: proposal.provenance.sourceURL)
                    Text(proposal.provenance.rights).font(.footnote).foregroundStyle(.secondary)
                } else if model.useAutomaticArtwork, let error = model.automaticArtworkError {
                    Text(error).foregroundStyle(.secondary)
                } else if model.useAutomaticArtwork {
                    Text(model.replacesArtwork ? "This Game's current artwork will be kept." : "No automatic artwork proposed. You can choose an image.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            PhotosPicker(selection: $photoItem, matching: .images) {
                Label(model.artworkPreview == nil ? "Choose from Photos" : "Replace from Photos", systemImage: "photo")
            }
            Button {
                showsFileImporter = true
            } label: {
                Label(model.artworkPreview == nil ? "Choose from Files" : "Replace from Files", systemImage: "folder")
            }
        } header: {
            Text("Artwork")
        } footer: {
            if model.replacesArtwork, model.artwork != nil {
                Text("Replaces this Game’s current artwork.")
            } else {
                Text("Shown on the library tile and the Game. Automatic proposals follow Find Artwork on Import in Settings. Import saves the displayed proposal when automatic artwork is on; Photos or Files takes priority.")
            }
        }
        .task(id: model.artworkRequest) { await model.loadAutomaticArtwork() }
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            photoItem = nil
            Task {
                do {
                    guard let artwork = try await item.loadTransferable(type: ImportedArtworkPhoto.self) else { return }
                    model.chooseArtwork(artwork.data, fileExtension: artwork.fileExtension)
                } catch {
                    model.report(error)
                }
            }
        }
        .fileImporter(isPresented: $showsFileImporter, allowedContentTypes: [.image]) { result in
            if case .success(let url) = result { model.chooseArtwork(fileAt: url) }
        }
    }
}

private struct ImportedArtworkPhoto: Transferable {
    let data: Data
    let fileExtension: String

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .image) { incoming in
            let limit = ImportSizeLimit.artwork
            try limit.check(fileAt: incoming.file)
            let handle = try FileHandle(forReadingFrom: incoming.file)
            defer { try? handle.close() }
            var data = Data()
            while let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty {
                try limit.check(byteCount: Int64(data.count) + Int64(chunk.count))
                data.append(chunk)
            }
            return Self(data: data, fileExtension: incoming.file.pathExtension)
        }
    }
}

/// Where an analyzed image goes: a new Game, a Build of an existing one, or nowhere for an exact
/// duplicate. Shared by import and Quick Play promotion.
struct ImportDestinationSection: View {
    @ObservedObject var model: ImportReviewViewModel
    var body: some View {
        if model.isExactDuplicate {
            Section {
                Label("This exact ROM is already in your library.", systemImage: "checkmark.circle")
            }
        } else {
            Section {
                NavigationLink {
                    ImportDestinationPicker(model: model)
                } label: {
                    if let game = model.destinationGame {
                        LabeledContent("Add Build to", value: game.primaryTitle)
                    } else {
                        LabeledContent("Import as", value: "New Game")
                    }
                }
                .accessibilityIdentifier("importReview.destination")

                if let evidence = model.developmentEvidence {
                    Text(evidence).font(.footnote).foregroundStyle(.secondary)
                }

                if model.destination == .newGame {
                    LabeledContent("Game Title") {
                        TextField("Game Title", text: $model.gameTitle)
                            .multilineTextAlignment(.trailing)
                    }
                }
                if let title = model.offeredGameTitle {
                    Toggle("Use Game Title: \(title)", isOn: $model.acceptProposedTitle)
                }
            }
        }
    }
}

struct ImportBuildNameSection: View {
    @ObservedObject var model: ImportReviewViewModel

    var body: some View {
        Section {
            TextField("Build Name", text: $model.buildDisplayName)
                .accessibilityLabel("Build Name")
                .accessibilityIdentifier("importReview.buildName")
        } header: {
            Text("Build Name")
        } footer: {
            if model.analysis.knownDump == nil && model.analysis.filenameMetadata.confidence == .low {
                VStack(alignment: .leading, spacing: 4) {
                    Text(model.namingEvidence)
                    Text("File: \(model.analysis.originalFilename)")
                    if model.normalizedFilename != model.analysis.originalFilename {
                        Text("Suggested filename: \(model.normalizedFilename)")
                    }
                }
            }
        }
    }
}

struct ImportBuildSection: View {
    @ObservedObject var model: ImportReviewViewModel

    var body: some View {
        if !model.isExactDuplicate {
            Section {
                if model.offersBaseLink {
                    Text("This release matches the recorded base game. Mark it as Base to link it.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Toggle("Base Build", isOn: $model.markAsBase)
                if model.destination == .newGame {
                    LabeledContent("Preferred Build", value: "Yes, the first Build")
                } else {
                    Toggle("Preferred Build", isOn: $model.markAsPreferred)
                }
            } header: {
                Text("Build")
            } footer: {
                Text("A Base Build is the clean, unmodified ROM that patches are applied to. Choosing it replaces this Game’s previous Base Build.")
            }
        }
    }
}

struct ImportBuildDetailsSections: View {
    @ObservedObject var model: ImportReviewViewModel
    @State private var showMatchGame = false

    var body: some View {
        if !model.isExactDuplicate {
            if model.analysis.knownDump == nil {
                Section("Match Game") {
                    // On this row alone: a List applies a Section's modifiers to every row, and a
                    // sheet presented from several rows at once closes as it opens.
                    Button("Match Game…") { showMatchGame = true }
                        .sheet(isPresented: $showMatchGame) { MatchGameView(model: model) }
                    if let base = model.baseGameReference {
                        LabeledContent("Base Game", value: base.title)
                        Toggle("ROM Hack", isOn: $model.matchedAsHack)
                        Text("The base game is recorded even if its ROM is absent. This ROM is not verified by No-Intro.")
                            .font(.footnote).foregroundStyle(.secondary)
                        Button("Clear Match", role: .destructive) { model.clearMatch() }
                    }
                }
            }
            Section {
                metadataField("Region", text: $model.region)
                metadataField("Language", text: $model.language)
                metadataField("Revision", text: $model.revision)
                metadataField("Version", text: $model.version)
                metadataField("Base Title", text: $model.baseTitle)
                metadataField("Hack Title", text: $model.hackTitle)
                metadataField("Author", text: $model.author)
                metadataField("Translation", text: $model.translation)
                metadataField("Status", text: $model.status)
            } header: {
                Text("Build Details")
            } footer: {
                Text("\(model.namingEvidence). Correct or clear any detail before importing.")
            }
            .onChange(of: model.region) { _, _ in model.metadataRankingChanged() }
            .onChange(of: model.language) { _, _ in model.metadataRankingChanged() }
        }
    }

    private func metadataField(_ label: String, text: Binding<String>) -> some View {
        LabeledContent(label) {
            TextField("Optional", text: text)
                .accessibilityLabel(label)
                .multilineTextAlignment(.trailing)
        }
    }
}
