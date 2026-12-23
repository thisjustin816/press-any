import EmulatorApplication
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

    var renamedID: UUID? {
        if case .rename(let collection) = self { collection.id } else { nil }
    }
}

extension View {
    /// Asks for a collection's name. `name` holds the text, which the caller sets before `naming`.
    /// A blank name turns the button off. A name another collection has asks again and says so,
    /// with the text kept, so the player can correct it.
    func collectionNameAlert(
        naming: Binding<CollectionNaming?>,
        name: Binding<String>,
        collections: [GameCollection],
        save: @escaping (CollectionNaming, String) -> Void
    ) -> some View {
        modifier(CollectionNameAlert(naming: naming, name: name, collections: collections, save: save))
    }
}

/// An alert keeps the message it opened with, so asking again needs a new alert, and SwiftUI only
/// opens one from another modifier while the first closes. Two take turns.
private struct CollectionNameAlert: ViewModifier {
    @Binding var naming: CollectionNaming?
    @Binding var name: String
    let collections: [GameCollection]
    let save: (CollectionNaming, String) -> Void

    @State private var usesSecond = false
    @State private var problem: String?

    func body(content: Content) -> some View {
        alert(on: alert(on: content, second: false), second: true)
    }

    private func alert(on content: some View, second: Bool) -> some View {
        let isRename = naming?.renamedID != nil
        return content.alert(isRename ? "Rename Collection" : "New Collection", isPresented: Binding(
            get: { naming != nil && usesSecond == second },
            set: { isPresented in
                guard !isPresented, usesSecond == second else { return }
                naming = nil
                problem = nil
            }
        ), presenting: naming) { purpose in
            TextField("Collection Name", text: $name)
            Button(isRename ? "Rename" : "Create") { submit(purpose) }
                .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            if let problem { Text(problem) }
        }
    }

    private func submit(_ purpose: CollectionNaming) {
        let error = GameCollectionOperations.nameError(name, for: purpose.renamedID, among: collections)
        guard case .nameTaken? = error else { return save(purpose, name) }
        problem = error?.localizedDescription
        usesSecond.toggle()
        naming = purpose
    }
}
