import EmulatorDomain
import SwiftUI

/// Chooses the tags whose Games the library shows, and renames or deletes a tag everywhere.
struct TagFilterSheet: View {
    let tags: [GameTag]
    @Binding var chosen: Set<GameTag.ID>
    let rename: (GameTag, String) throws -> Void
    let delete: (GameTag) throws -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var tagToRename: GameTag?
    @State private var tagToDelete: GameTag?
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            GameGroupList(
                groups: tags,
                footer: "The library shows the Games that have every tag you choose. Touch and hold a tag to rename or delete it."
            ) {
                EmptyView()
            } row: { tag in
                row(tag)
            }
            .navigationTitle("Filter by Tag")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Clear") { chosen = [] }
                        .disabled(chosen.isEmpty)
                        .accessibilityIdentifier("tagFilter.clear")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.accessibilityIdentifier("tagFilter.done")
                }
            }
            .navigationDestination(isPresented: Binding(
                get: { tagToRename != nil }, set: { if !$0 { tagToRename = nil } }
            )) {
                if let tag = tagToRename {
                    GameGroupNameForm(
                        noun: GameTag.noun, purpose: .rename(tag.name),
                        save: { try rename(tag, $0) }, onSaved: { tagToRename = nil }
                    )
                }
            }
            .alert("Delete \(tagToDelete?.name ?? "Tag")?", isPresented: Binding(
                get: { tagToDelete != nil }, set: { if !$0 { tagToDelete = nil } }
            ), presenting: tagToDelete) { tag in
                Button("Delete Tag", role: .destructive) {
                    do { try delete(tag) } catch { errorMessage = error.localizedDescription }
                }
                Button("Cancel", role: .cancel) {}
            } message: { _ in
                Text("Its Games stay in the library.")
            }
            .errorAlert("Tag Error", message: $errorMessage)
        }
        .gameGroupSheetSize()
        .uiHaptic(.selection, trigger: chosen)
        // The last tag can be deleted here, which leaves nothing to choose.
        .onChange(of: tags.isEmpty) { _, isEmpty in if isEmpty { dismiss() } }
    }

    private func row(_ tag: GameTag) -> some View {
        Button {
            chosen.formSymmetricDifference([tag.id])
        } label: {
            ChoiceRow(isSelected: chosen.contains(tag.id)) {
                GameGroupLabel(name: tag.name, gameCount: tag.gameIDs.count)
            }
        }
        .contextMenu {
            Button("Rename Tag…", systemImage: "pencil") { tagToRename = tag }
            Button("Delete Tag…", systemImage: "trash", role: .destructive) { tagToDelete = tag }
        }
        .accessibilityIdentifier("tagChoice")
    }
}
