import EmulatorDomain
import SwiftUI

/// Chooses Games from the whole library to add to a collection, in the library's order. A search
/// finds one Game after another without losing those already chosen.
struct AddGamesSheet: View {
    let collection: GameCollection
    let games: [Game]
    let system: (Game) -> GameSystem
    let artworkURL: (Game) -> URL?
    let add: (Set<UUID>) throws -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var chosen = Set<UUID>()
    @State private var errorMessage: String?

    var body: some View {
        let members = Set(collection.gameIDs)
        let matches = games.matching(query)
        NavigationStack {
            List {
                ForEach(matches.filter { !members.contains($0.id) }) { choice($0) }
                let added = matches.filter { members.contains($0.id) }
                if !added.isEmpty {
                    Section("Already in \(collection.name)") {
                        ForEach(added) { game in
                            row(game).opacity(0.5).accessibilityElement(children: .combine)
                        }
                    }
                }
            }
            .listStyle(.plain)
            .buttonStyle(.plain)
            .overlay {
                if matches.isEmpty { ContentUnavailableView.search(text: query) }
            }
            .scrollOverflowCue()
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search games")
            // Cancel, Add and the collection's name stay on screen during a search.
            .searchPresentationToolbarBehavior(.avoidHidingContent)
            .navigationTitle("Add to \(collection.name)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .principal) {
                    // On two lines, a long name has more room between the buttons.
                    VStack(spacing: 0) {
                        Text("Add to").font(.caption).foregroundStyle(.secondary)
                        Text(collection.name).font(.headline).lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isHeader)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(chosen.isEmpty ? "Add" : "Add (\(chosen.count))", action: addChosen)
                        .disabled(chosen.isEmpty)
                        .accessibilityIdentifier("addGames.add")
                }
            }
            .errorAlert("Collection Error", message: $errorMessage)
        }
        // A swipe down would drop the choices. Cancel still leaves.
        .interactiveDismissDisabled(!chosen.isEmpty)
        .uiHaptic(.selection, trigger: chosen)
    }

    private func choice(_ game: Game) -> some View {
        let isChosen = chosen.contains(game.id)
        return Button {
            if !chosen.insert(game.id).inserted { chosen.remove(game.id) }
        } label: {
            HStack {
                row(game)
                Spacer(minLength: 8)
                Image(systemName: isChosen ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(isChosen ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.secondary))
                    .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(isChosen ? .isSelected : [])
        }
        .accessibilityIdentifier("addGames.game")
    }

    private func row(_ game: Game) -> some View {
        let system = system(game)
        return GameListRow(game: game, system: system, artworkURL: artworkURL(game), subtitle: system.displayName)
    }

    private func addChosen() {
        do {
            try add(chosen)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
