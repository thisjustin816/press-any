import EmulatorDomain
import SwiftUI

/// The collections one Game is in, as a submenu that checks each. The library's long-press menu
/// and Game Details both show it.
struct GameCollectionsMenu: View {
    let gameID: UUID
    let collections: [GameCollection]
    let setMembership: (GameCollection, Bool) -> Void
    let createCollection: () -> Void

    var body: some View {
        Menu {
            ForEach(collections) { collection in
                Toggle(collection.name, isOn: Binding(
                    get: { collection.gameIDs.contains(gameID) },
                    set: { setMembership(collection, $0) }
                ))
            }
            Section {
                Button("New Collection…", systemImage: "plus", action: createCollection)
            }
        } label: {
            Label("Collections", systemImage: "folder")
        }
        .accessibilityIdentifier("game.collections")
    }
}

/// What the name the player is typing is for.
enum CollectionNaming: Equatable {
    /// A new collection, holding these Games.
    case new(gameIDs: Set<UUID>)
    case rename(GameCollection)
}

extension View {
    /// Asks for a collection's name. `name` holds the text, which the caller sets before `naming`.
    func collectionNameAlert(
        naming: Binding<CollectionNaming?>,
        name: Binding<String>,
        save: @escaping (CollectionNaming, String) -> Void
    ) -> some View {
        let isRename = if case .rename = naming.wrappedValue { true } else { false }
        return alert(isRename ? "Rename Collection" : "New Collection", isPresented: Binding(
            get: { naming.wrappedValue != nil },
            set: { if !$0 { naming.wrappedValue = nil } }
        ), presenting: naming.wrappedValue) { purpose in
            TextField("Collection Name", text: name)
            Button(isRename ? "Rename" : "Create") { save(purpose, name.wrappedValue) }
            Button("Cancel", role: .cancel) {}
        }
    }
}
