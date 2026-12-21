import EmulatorDomain
import Foundation
import Importing
import SwiftUI

/// A file on its way to the share sheet.
struct SharedExport: Identifiable {
    let id = UUID()
    let file: ExportedFile
}

/// What Export ROM can bundle with a Build's ROM: one of the Game's saves, the Build's GB Studio
/// globals file, or both. The ROM goes out alone unless the player adds one.
@MainActor
final class ROMExportViewModel: ObservableObject, Identifiable {
    @Published var includesSave = false
    @Published var includesVariableMap = false
    @Published var profileID: UUID? {
        didSet { loadSizes() }
    }
    /// The title of the chosen entry in `sizes`.
    @Published var sizeTitle = ""
    @Published var shared: SharedExport?
    @Published private(set) var sizes: [SaveExportChoice.Entry] = []
    @Published private(set) var errorMessage: String?

    let build: Build
    /// The saves to choose from, each with something saved in it.
    let saves: [SaveProfile]
    let hasVariableMap: Bool
    private let exporter: ExportLibraryFiles

    init(build: Build, saves: [SaveProfile], preferredSaveID: UUID?, exporter: ExportLibraryFiles) throws {
        self.build = build
        self.saves = saves
        self.exporter = exporter
        hasVariableMap = try exporter.hasVariableMap(buildID: build.id)
        profileID = saves.first { $0.id == preferredSaveID }?.id ?? saves.first?.id
        loadSizes()
    }

    var hasChoices: Bool { !saves.isEmpty || hasVariableMap }

    func share() {
        do {
            let save = includesSave ? profileID.map {
                ExportLibraryFiles.PackagedSave(
                    profileID: $0, size: sizes.first { $0.title == sizeTitle }?.size ?? .original
                )
            } : nil
            let file = try ExportedFile { directory in
                if save == nil, !includesVariableMap {
                    try exporter.exportROM(buildID: build.id, to: directory)
                } else {
                    try exporter.exportPackage(
                        buildID: build.id, save: save, includesVariableMap: includesVariableMap, to: directory
                    )
                }
            }
            errorMessage = nil
            shared = SharedExport(file: file)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Starts each save at its original size. One that can't change size has no sizes to pick.
    private func loadSizes() {
        sizes = []
        sizeTitle = ""
        guard let profile = saves.first(where: { $0.id == profileID }),
              let options = try? exporter.saveExportOptions(profileID: profile.id), options.hasChoices else { return }
        sizes = SaveExportChoice(profile: profile, options: options).entries
        sizeTitle = sizes.first { $0.size == .original }?.title ?? ""
    }
}

struct ROMExportView: View {
    @ObservedObject var model: ROMExportViewModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if !model.saves.isEmpty {
                        Toggle("Include Save", isOn: $model.includesSave)
                        if model.includesSave {
                            if model.saves.count > 1 {
                                Picker("Save Profile", selection: $model.profileID) {
                                    ForEach(model.saves) { Text($0.title).tag(Optional($0.id)) }
                                }
                            }
                            if !model.sizes.isEmpty {
                                Picker("Save Size", selection: $model.sizeTitle) {
                                    ForEach(model.sizes) { Text($0.title).tag($0.title) }
                                }
                            }
                        }
                    }
                    if model.hasVariableMap {
                        Toggle("Include Variable Map", isOn: $model.includesVariableMap)
                    }
                } footer: {
                    Text(footer)
                }
                if let message = model.errorMessage {
                    Section { Label(message, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red) }
                }
            }
            .navigationTitle("Export ROM")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Share", systemImage: "square.and.arrow.up") { model.share() }
                }
            }
            .sheet(item: $model.shared) { ExportedFileSheet(file: $0.file) }
            .errorHaptic(isShowing: model.errorMessage != nil)
        }
        .presentationDetents([.medium, .large])
    }

    private var footer: String {
        let zip = "The ROM is shared on its own, or in a ZIP with anything included here."
        guard model.hasVariableMap else { return zip }
        return zip + " The variable map is this Build’s GB Studio globals file, which moving a save to another build of the game needs."
    }
}
