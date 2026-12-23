import EmulatorDomain
import SwiftUI

/// Chooses where a ROM goes: a new Game, or an existing one that gets it as another Build.
struct ImportDestinationPicker: View {
    @ObservedObject var model: ImportReviewViewModel

    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    private var isSearching: Bool { !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        let matches = model.games(matching: query)
        List {
            if isSearching {
                ForEach(matches) { row($0) }
            } else {
                Section {
                    Button { choose(.newGame) } label: {
                        choice(isSelected: model.destination == .newGame) {
                            Label("New Game", systemImage: "plus")
                        }
                    }
                    .accessibilityIdentifier("importDestination.newGame")
                } footer: {
                    if !model.games.isEmpty {
                        Text("Or choose the Game this ROM is another Build of.")
                    }
                }
                section("Likely Matches", model.likelyGames)
                section("Library", model.otherGames)
            }
        }
        .buttonStyle(.plain)
        .overlay {
            if isSearching && matches.isEmpty { ContentUnavailableView.search(text: query) }
        }
        .scrollOverflowCue()
        .searchable(text: $query, prompt: "Search games")
        .navigationTitle("Import As")
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private func section(_ title: String, _ games: [Game]) -> some View {
        if !games.isEmpty {
            Section(title) {
                ForEach(games) { row($0) }
            }
        }
    }

    private func row(_ game: Game) -> some View {
        let listing = model.listing(of: game)
        let builds = listing.buildCount == 1 ? "1 Build" : "\(listing.buildCount) Builds"
        return Button { choose(.existing(game.id)) } label: {
            choice(isSelected: model.destination == .existing(game.id)) {
                GameListRow(
                    game: game, system: listing.system, artworkURL: model.artworkURL(game),
                    subtitle: "\(listing.system.displayName) · \(builds)"
                )
            }
        }
    }

    private func choice(isSelected: Bool, @ViewBuilder content: () -> some View) -> some View {
        HStack {
            content()
            Spacer(minLength: 8)
            if isSelected {
                Image(systemName: "checkmark")
                    .fontWeight(.semibold)
                    .foregroundStyle(Color.accentColor)
                    .accessibilityHidden(true)
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func choose(_ destination: ImportReviewViewModel.Destination) {
        model.choose(destination)
        dismiss()
    }
}
