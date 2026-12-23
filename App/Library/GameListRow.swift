import EmulatorDomain
import SwiftUI

/// A Game in a list: its artwork, title, favorite star and one line about it.
struct GameListRow: View {
    let game: Game
    let system: GameSystem
    let artworkURL: URL?
    let subtitle: String

    var body: some View {
        HStack(spacing: 12) {
            GameArtworkView(url: artworkURL, system: system, title: game.primaryTitle)
                .frame(width: 56, height: 56)
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(game.primaryTitle).font(.headline)
                    if game.isFavorite {
                        Image(systemName: "star.fill")
                            .font(.caption)
                            .foregroundStyle(.yellow)
                            .accessibilityLabel("Favorite")
                    }
                }
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}
