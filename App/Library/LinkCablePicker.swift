import EmulationSession
import EmulatorApplication
import EmulatorDomain
import Foundation
import SwiftUI

/// The games and saves the open game can link to, and why one of them can't be used.
@MainActor
final class LinkCablePickerModel: ObservableObject {
    /// The name of a Save Profile made here, for a second copy of a game to play on.
    static let newProfileName = "Player 2"

    let games: [Game]
    let playing: LaunchContext
    @Published var errorMessage: String?
    private let container: AppContainer
    private let onLink: GameplayLinkCable.Link

    init(container: AppContainer, playing: LaunchContext, onLink: @escaping GameplayLinkCable.Link) {
        self.container = container
        self.playing = playing
        self.onLink = onLink
        let all = (try? container.repositories.games.fetchGames()) ?? []
        let open = all.first { $0.id == playing.gameID }
        // A Game Boy or Game Boy Color game links to either; a Game Boy Advance game only to its own kind.
        games = all.filter { game in open.map(game.isOfSameFamily) ?? false }
            .sorted { $0.primaryTitle.localizedCaseInsensitiveCompare($1.primaryTitle) == .orderedAscending }
    }

    /// The Game's Builds, the one Play starts first.
    func builds(of game: Game) -> [Build] {
        let builds = container.builds(in: game.id)
        return builds.filter { $0.id == game.preferredBuildID } + builds.filter { $0.id != game.preferredBuildID }
    }

    /// The Game's own saves, without the safety copies kept of them, most recently played first.
    func profiles(of game: Game) -> [SaveProfile] {
        ((try? container.repositories.saveProfiles.fetchSaveProfiles(gameID: game.id)) ?? [])
            .filter { $0.safetyCopyKind == nil }
            .sorted { ($0.lastPlayedAt ?? $0.createdAt) > ($1.lastPlayedAt ?? $1.createdAt) }
    }

    func isInUse(_ profile: SaveProfile) -> Bool { profile.id == playing.saveProfileID }

    /// Why this save has to be opened on its own first. A launch asks about these, and there is no
    /// good way back from that question with another game open.
    func refusal(for context: LaunchContext) -> String? {
        let profile = try? container.repositories.saveProfiles.fetchSaveProfile(id: context.saveProfileID)
        if profile?.pendingMigrationFromProfileID != nil {
            return "This save is waiting for progress to carry over. Play it on its own first."
        }
        if RootView.launchAssessment(for: context, container: container)?.isRisky == true {
            return "This save was last written by another Build and may not work with this one. Play it on its own first to choose what to do."
        }
        return nil
    }

    /// Whether the game was left somewhere Resume Games asks about.
    func asksToResume(_ context: LaunchContext) -> Bool {
        container.linkedAutoState(for: context)?.policy == .ask
    }

    func link(_ context: LaunchContext, resume: Bool = true) {
        if let refusal = refusal(for: context) {
            errorMessage = refusal
            return
        }
        do {
            try onLink(context, resume)
        } catch PersistentSaveServiceError.hashMismatch {
            errorMessage = "This save may be damaged. Play it on its own first to choose what to do."
        } catch {
            errorMessage = "Couldn’t link the games: \(error.localizedDescription)"
        }
    }

    /// Links to a second save of the Game, made now, so a game with one save can link to itself.
    func linkWithNewProfile(gameID: UUID, buildID: UUID) {
        do {
            let profile = try container.createBlankSaveProfile.execute(gameID: gameID, name: Self.newProfileName)
            NotificationCenter.default.post(name: .libraryDidChange, object: nil)
            link(LaunchContext(gameID: gameID, buildID: buildID, saveProfileID: profile.id))
        } catch {
            errorMessage = "Could not make the save: \(error.localizedDescription)"
        }
    }
}

/// Picks the game and Save Profile at the other end of the link cable, over the paused game.
struct LinkCablePicker: View {
    @StateObject private var model: LinkCablePickerModel
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""

    init(model: @autoclosure @escaping () -> LinkCablePickerModel) {
        _model = StateObject(wrappedValue: model())
    }

    private var shownGames: [Game] {
        search.isEmpty ? model.games : model.games.filter { $0.primaryTitle.localizedCaseInsensitiveContains(search) }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(shownGames) { game in
                        NavigationLink(game.primaryTitle) { LinkCableSavePicker(model: model, game: game) }
                            .accessibilityIdentifier("linkCable.game.\(game.id.uuidString)")
                    }
                } footer: {
                    Text("Both games run at once, each on its own save. Switch changes which one you play. While they’re linked, states, recording and the printer are off. Game Boy Color games can also trade by infrared, as Mystery Gift does.")
                }
            }
            .searchable(text: $search, prompt: "Search games")
            .navigationTitle("Link Cable")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
        .alert("Link Cable", isPresented: Binding(
            get: { model.errorMessage != nil },
            set: { if !$0 { model.errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.errorMessage ?? "")
        }
        .errorHaptic(isShowing: model.errorMessage != nil)
    }
}

private struct LinkCableSavePicker: View {
    @ObservedObject var model: LinkCablePickerModel
    let game: Game
    private let builds: [Build]
    private let profiles: [SaveProfile]
    @State private var buildID: UUID?
    @State private var asking: LaunchContext?

    init(model: LinkCablePickerModel, game: Game) {
        self.model = model
        self.game = game
        builds = model.builds(of: game)
        profiles = model.profiles(of: game)
        _buildID = State(initialValue: builds.first?.id)
    }

    var body: some View {
        List {
            if builds.count > 1 {
                Picker("Build", selection: $buildID) {
                    ForEach(builds) { build in Text(build.displayName).tag(Optional(build.id)) }
                }
            }
            Section {
                ForEach(profiles) { profile in
                    Button { choose(profile) } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(profile.title)
                            if model.isInUse(profile) {
                                Text("The open game is using it").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .disabled(model.isInUse(profile))
                    .accessibilityIdentifier("linkCable.profile.\(profile.id.uuidString)")
                }
                Button("New Save Profile", systemImage: "plus") {
                    if let buildID { model.linkWithNewProfile(gameID: game.id, buildID: buildID) }
                }
                .accessibilityIdentifier("linkCable.newProfile")
            } header: {
                Text("Save Profile")
            } footer: {
                Text("A new one starts with no save, and is named “\(LinkCablePickerModel.newProfileName)”.")
            }
            .disabled(buildID == nil)
        }
        .navigationTitle(game.primaryTitle)
        .navigationBarTitleDisplayMode(.inline)
        .alert("Resume where you left off?", isPresented: Binding(
            get: { asking != nil },
            set: { if !$0 { asking = nil } }
        ), presenting: asking) { context in
            Button("Resume") { model.link(context) }
            Button("Start Over") { model.link(context, resume: false) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Start Over boots the game from its battery save. The resume point is kept.")
        }
    }

    private func choose(_ profile: SaveProfile) {
        guard let buildID else { return }
        let context = LaunchContext(gameID: game.id, buildID: buildID, saveProfileID: profile.id)
        if model.refusal(for: context) == nil, model.asksToResume(context) {
            asking = context
        } else {
            model.link(context)
        }
    }
}
