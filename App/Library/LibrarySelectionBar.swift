import EmulatorDomain
import SwiftUI

/// What Select does with the chosen Games. The library shows this above the search field, which a
/// toolbar at the bottom would replace.
struct LibrarySelectionBar: View {
    @Binding var selection: ItemSelection<UUID>
    /// The Games on screen, which Select All covers.
    let visible: Set<UUID>
    /// The collection on screen, which chosen Games can be taken out of.
    let collection: GameCollection?
    let onCollections: () -> Void
    let onTags: () -> Void
    let onRemove: (GameCollection) -> Void
    let onDelete: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(spacing: 6) {
            // Two lines would cover the one title that fits above them at the largest sizes.
            Text(typeSize.isAccessibilitySize ? shortStatus : status)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .dynamicTypeSize(...DynamicTypeSize.accessibility2)
                .accessibilityLabel(status)
                .accessibilityIdentifier("library.selectionStatus")
            HStack(alignment: .top, spacing: 0) {
                Button { selection.toggleAll(visible) } label: {
                    let hasAll = selection.holdsAll(visible)
                    label(hasAll ? "Deselect All" : "Select All", systemImage: hasAll ? "circle.dashed" : "checkmark.circle")
                }
                .disabled(visible.isEmpty)
                .accessibilityIdentifier("library.selectAll")
                Button(action: onCollections) { label("Collections", systemImage: "folder.badge.plus") }
                    .disabled(selection.ids.isEmpty)
                    .accessibilityIdentifier("library.selectionCollections")
                Button(action: onTags) { label("Tags", systemImage: "tag") }
                    .disabled(selection.ids.isEmpty)
                    .accessibilityIdentifier("library.selectionTags")
                removal
                    .disabled(selection.ids.isEmpty)
                    .accessibilityIdentifier("library.removeSelection")
            }
        }
        .padding(.horizontal)
        .padding(.top, 8)
        // The search field grows toward the labels at the largest sizes.
        .padding(.bottom, typeSize.isAccessibilitySize ? 16 : 8)
        .frame(maxWidth: .infinity)
        .background(.bar)
    }

    private var hidden: Int { selection.ids.subtracting(visible).count }

    private var shortStatus: String {
        hidden == 0 ? status : "\(selection.ids.count) chosen, \(hidden) hidden"
    }

    private var status: String {
        let count = selection.ids.count
        guard count > 0 else { return "Choose Games" }
        return "\(count == 1 ? "1 Game" : "\(count) Games") chosen" + (hidden == 0 ? "" : ", \(hidden) not on screen")
    }

    @ViewBuilder
    private var removal: some View {
        let members = collection.map { selection.ids.intersection($0.gameIDs).count } ?? 0
        if let collection, members > 0 {
            // Games chosen elsewhere can't be taken out of this collection, so the counts can differ.
            let differs = members != selection.ids.count
            Menu {
                Button(
                    differs ? "Remove \(members) from \(collection.name)" : "Remove from \(collection.name)",
                    systemImage: "folder.badge.minus"
                ) { onRemove(collection) }
                Button(
                    differs ? "Delete \(selection.ids.count) from Library…" : "Delete from Library…",
                    systemImage: "trash", role: .destructive, action: onDelete
                )
            } label: {
                label("Remove", systemImage: "minus.circle")
            }
            .menuOrder(.fixed)
        } else {
            Button(role: .destructive, action: onDelete) { label("Delete", systemImage: "trash") }
        }
    }

    /// An icon over its name, held to the sizes four fit across. Touching and holding enlarges it,
    /// as in the system's bars.
    private func label(_ title: String, systemImage: String) -> some View {
        VStack(spacing: 4) {
            Image(systemName: systemImage).font(.title3).frame(minHeight: 24)
            Text(title).font(.caption).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, minHeight: 44)
        .contentShape(Rectangle())
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .accessibilityShowsLargeContentViewer { Label(title, systemImage: systemImage) }
    }
}
