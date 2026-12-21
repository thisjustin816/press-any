import EmulatorDomain
import Importing
import SwiftUI

/// A battery save opened from Files, shared by another app or imported from a Game's page. It
/// becomes a new Save Profile in the chosen Game, so no existing save changes.
struct SharedSaveView: View {
    let file: SharedFile
    let container: AppContainer
    /// The Game a Game's page imports into, which isn't offered as a choice.
    var fixedGameID: UUID? = nil
    let onFinished: () -> Void

    @State private var games: [Game] = []
    @State private var gameID: UUID?
    @State private var profileName = ""
    @State private var usesAsPreferred = true
    @State private var errorMessage: String?
    @State private var importedProfile: SaveProfile?
    /// A save in the chosen Game that already holds this file's save.
    @State private var alreadyImported: SaveProfile?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("File", value: file.originalFilename)
                    if let fixedGameID {
                        LabeledContent("Game", value: games.first { $0.id == fixedGameID }?.primaryTitle ?? "")
                    } else {
                        Picker("Game", selection: $gameID) {
                            Text("Choose a Game").tag(nil as UUID?)
                            ForEach(games) { game in
                                Text(game.primaryTitle).tag(Optional(game.id))
                            }
                        }
                        .accessibilityIdentifier("sharedSave.gamePicker")
                    }
                    LabeledContent("Save Profile") {
                        TextField("New profile name", text: $profileName)
                            .accessibilityLabel("New profile name")
                            .multilineTextAlignment(.trailing)
                    }
                    Toggle("Use as preferred save", isOn: $usesAsPreferred)
                        .accessibilityIdentifier("sharedSave.preferredToggle")
                } footer: {
                    Text(footerText)
                }
                if let alreadyImported {
                    Section {
                        Text("This save is already in “\(alreadyImported.title)”.")
                    }
                }
                if let errorMessage {
                    Section { Text(errorMessage).foregroundStyle(.red) }
                }
                Section {
                    Button(alreadyImported == nil ? "Import Save" : "Import Anyway") { importSave() }
                        .disabled(gameID == nil || profileName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .scrollOverflowCue()
            .navigationTitle("Open Save")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", action: onFinished)
                }
            }
            .task { load() }
            .onChange(of: gameID) { checkAlreadyImported() }
            .alert("Save Imported", isPresented: Binding(
                get: { importedProfile != nil },
                set: { if !$0 { importedProfile = nil } }
            ), presenting: importedProfile) { _ in
                Button("Done", action: onFinished)
            } message: { profile in
                Text("“\(profile.displayName)” is ready in \(games.first { $0.id == profile.gameID }?.primaryTitle ?? "your library").")
            }
        }
        .interactiveDismissDisabled()
    }

    private var footerText: String {
        if games.isEmpty { return "Import the game's ROM into your library first, then open this save again." }
        let base = "The save becomes a new Save Profile in this Game. Existing saves aren't changed."
        return usesAsPreferred ? base + " Play uses it." : base + " Play keeps using the preferred save."
    }

    private func load() {
        profileName = (file.originalFilename as NSString).deletingPathExtension
        do {
            games = try container.repositories.games.fetchGames().sorted {
                $0.primaryTitle.localizedCaseInsensitiveCompare($1.primaryTitle) == .orderedAscending
            }
            var romFilenames: [(gameID: UUID, filename: String)] = []
            for game in games {
                for build in container.builds(in: game.id) {
                    if let filename = try container.repositories.assets.fetchAsset(id: build.imageAssetID)?.originalFilename {
                        romFilenames.append((game.id, filename))
                    }
                }
            }
            gameID = fixedGameID ?? SaveFileMatcher.matchingGameID(
                forSaveNamed: file.originalFilename,
                games: games,
                romFilenames: romFilenames
            )
            checkAlreadyImported()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// A failed check only withholds the notice; the import itself still says what went wrong.
    private func checkAlreadyImported() {
        alreadyImported = gameID.flatMap {
            try? container.importBatterySave.profileHoldingSave(fileAt: file.url, gameID: $0)
        }
    }

    private func importSave() {
        guard let gameID else { return }
        do {
            importedProfile = try container.importBatterySave.execute(
                gameID: gameID,
                sourceURL: file.url,
                name: profileName.trimmingCharacters(in: .whitespacesAndNewlines),
                makePreferred: usesAsPreferred
            )
            errorMessage = nil
            NotificationCenter.default.post(name: .libraryDidChange, object: nil)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
