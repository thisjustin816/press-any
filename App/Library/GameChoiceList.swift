import EmulatorDomain
import SwiftUI

extension [Game] {
    /// The Games whose title or alias holds the query, in the same order.
    func matching(_ query: String) -> [Game] {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return query.isEmpty ? self : filter { $0.matchesSearch(query) }
    }
}

/// A searchable list to choose one Game from: likely matches first, then the rest of the library.
/// `leading` holds any choice above them that isn't a Game, which a search hides. Choosing a Game
/// goes back to the screen that opened the list.
struct GameChoiceList<Leading: View>: View {
    let title: String
    let likelyGames: [Game]
    let otherGames: [Game]
    let selectedID: UUID?
    let builds: (UUID) -> [Build]
    let artworkURL: (Game) -> URL?
    let onChoose: (Game) -> Void
    @ViewBuilder let leading: Leading

    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    private var isSearching: Bool { !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        let matches = (likelyGames + otherGames).matching(query)
        List {
            if isSearching {
                ForEach(matches) { row($0) }
            } else {
                leading
                section("Likely Matches", likelyGames)
                section("Library", otherGames)
            }
        }
        .buttonStyle(.plain)
        .overlay {
            if isSearching && matches.isEmpty { ContentUnavailableView.search(text: query) }
        }
        .scrollOverflowCue()
        .searchable(text: $query, prompt: "Search games")
        .navigationTitle(title)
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
        let gameBuilds = builds(game.id)
        // The system the library shows: the Preferred Build's.
        let system = gameBuilds.first { $0.id == game.preferredBuildID }?.system ?? .gameBoy
        let count = gameBuilds.count == 1 ? "1 Build" : "\(gameBuilds.count) Builds"
        return Button {
            onChoose(game)
            dismiss()
        } label: {
            ChoiceRow(isSelected: game.id == selectedID) {
                GameListRow(
                    game: game, system: system, artworkURL: artworkURL(game),
                    subtitle: "\(system.displayName) · \(count)"
                )
            }
        }
        .accessibilityIdentifier("gameChoice")
    }
}

/// A row that can be chosen, with a checkmark when it is the current choice.
struct ChoiceRow<Content: View>: View {
    let isSelected: Bool
    @ViewBuilder let content: Content

    var body: some View {
        HStack {
            content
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
}

/// A form row that names the Game a shared file goes to and opens the list to choose it from.
struct GameChoiceLink: View {
    let games: [Game]
    /// The Game the file's contents or name picked, listed first.
    let suggestedID: UUID?
    @Binding var selection: UUID?
    let container: AppContainer

    var body: some View {
        NavigationLink {
            GameChoiceList(
                title: "Choose a Game",
                likelyGames: games.filter { $0.id == suggestedID },
                otherGames: games.filter { $0.id != suggestedID },
                selectedID: selection,
                builds: { container.builds(in: $0) },
                artworkURL: { container.artworkURL(for: $0) },
                onChoose: { selection = $0.id },
                leading: { EmptyView() }
            )
        } label: {
            LabeledContent("Game", value: games.first { $0.id == selection }?.primaryTitle ?? "Choose a Game")
        }
        .disabled(games.isEmpty)
    }
}
