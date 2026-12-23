import SwiftUI

/// Chooses where a ROM goes: a new Game, or an existing one that gets it as another Build.
struct ImportDestinationPicker: View {
    @ObservedObject var model: ImportReviewViewModel

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        GameChoiceList(
            title: "Import As",
            likelyGames: model.likelyGames,
            otherGames: model.otherGames,
            selectedID: model.destinationGame?.id,
            builds: model.existingBuilds,
            artworkURL: model.artworkURL,
            onChoose: { model.choose(.existing($0.id)) }
        ) {
            Section {
                Button {
                    model.choose(.newGame)
                    dismiss()
                } label: {
                    ChoiceRow(isSelected: model.destination == .newGame) {
                        Label("New Game", systemImage: "plus")
                    }
                }
                .accessibilityIdentifier("importDestination.newGame")
            } footer: {
                if !model.games.isEmpty {
                    Text("Or choose the Game this ROM is another Build of.")
                }
            }
        }
    }
}
