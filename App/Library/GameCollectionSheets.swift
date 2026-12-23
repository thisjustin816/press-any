import EmulatorDomain
import SwiftUI

/// Shows All Games or one collection in the library. A sheet has room for long names, many
/// collections and the largest text, where a menu cuts names and hides rows below the screen.
struct CollectionSwitcherSheet: View {
    let collections: [GameCollection]
    let currentID: UUID?
    let gameCount: Int
    let onChoose: (UUID?) -> Void
    let create: (String) throws -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            CollectionList(collections: collections, create: create, onCreated: { dismiss() }) {
                row("All Games", count: gameCount, id: nil)
            } row: { collection in
                row(collection.name, count: collection.gameIDs.count, id: collection.id)
            }
            .navigationTitle("Collections")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
        .collectionSheetSize()
    }

    private func row(_ name: String, count: Int, id: UUID?) -> some View {
        Button {
            onChoose(id)
            dismiss()
        } label: {
            ChoiceRow(isSelected: id == currentID) {
                CollectionLabel(name: name, detail: count == 1 ? "1 Game" : "\(count) Games")
            }
        }
        .accessibilityIdentifier("collectionChoice")
    }
}

/// What choosing a collection changes for the chosen Games. One that holds only some of them goes
/// from all to none and back to those it started with.
struct CollectionMembershipChange: Equatable {
    let gameIDs: Set<UUID>
    let isMember: Bool

    static func next(for gameIDs: Set<UUID>, held: Set<UUID>, original: Set<UUID>?) -> CollectionMembershipChange {
        if held == gameIDs { return CollectionMembershipChange(gameIDs: gameIDs, isMember: false) }
        if held.isEmpty, let original { return CollectionMembershipChange(gameIDs: original, isMember: true) }
        return CollectionMembershipChange(gameIDs: gameIDs, isMember: true)
    }
}

/// Checks the collections that hold these Games. Choosing one adds the Games or takes them out, and
/// the sheet stays open, so a Game can join several.
struct GameCollectionsSheet: View {
    /// The Game's title, or how many Games.
    let subject: String
    let gameIDs: Set<UUID>
    let collections: [GameCollection]
    let setMembership: (GameCollection, CollectionMembershipChange) throws -> Void
    let create: (String) throws -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var errorMessage: String?
    /// The chosen Games each partly checked collection held before it was first changed here.
    @State private var originals: [UUID: Set<UUID>] = [:]

    var body: some View {
        NavigationStack {
            CollectionList(collections: collections, create: create) {
                EmptyView()
            } row: { collection in
                row(collection)
            }
            .navigationTitle("Collections for \(subject)")
            .toolbar {
                ToolbarItem(placement: .principal) { SheetTitle(caption: "Collections for", name: subject) }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.accessibilityIdentifier("collections.done")
                }
            }
            .errorAlert("Collection Error", message: $errorMessage)
        }
        .collectionSheetSize()
        .uiHaptic(.selection, trigger: collections)
    }

    private func row(_ collection: GameCollection) -> some View {
        let held = gameIDs.intersection(collection.gameIDs)
        let holdsAll = held == gameIDs
        let partial = held.isEmpty || holdsAll ? nil : "\(held.count) of \(gameIDs.count) Games"
        return Button {
            if partial != nil, originals[collection.id] == nil { originals[collection.id] = held }
            do {
                try setMembership(
                    collection, .next(for: gameIDs, held: held, original: originals[collection.id])
                )
            } catch {
                errorMessage = error.localizedDescription
            }
        } label: {
            HStack {
                CollectionLabel(name: collection.name, detail: partial)
                Spacer(minLength: 8)
                Image(systemName: holdsAll ? "checkmark.circle.fill" : partial == nil ? "circle" : "minus.circle.fill")
                    .font(.title2)
                    .foregroundStyle(held.isEmpty ? AnyShapeStyle(.secondary) : AnyShapeStyle(Color.accentColor))
                    .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(holdsAll ? .isSelected : [])
        }
        .accessibilityIdentifier("collectionMembership")
    }
}

/// Asks for a collection's name in a sheet of its own.
struct CollectionNameSheet: View {
    let purpose: CollectionNameForm.Purpose
    let save: (String) throws -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            CollectionNameForm(purpose: purpose, save: save, onSaved: { dismiss() })
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                }
        }
        .collectionSheetSize()
    }
}

/// The name of a new or renamed collection. The button is off while the name is blank. A name that
/// can't be saved, such as one another collection has, stays with the reason below it.
struct CollectionNameForm: View {
    enum Purpose: Equatable {
        case new
        case rename(String)
    }

    let purpose: Purpose
    let save: (String) throws -> Void
    let onSaved: () -> Void

    @State private var name: String
    @State private var problem: String?
    @FocusState private var isEditing: Bool

    init(purpose: Purpose, save: @escaping (String) throws -> Void, onSaved: @escaping () -> Void) {
        self.purpose = purpose
        self.save = save
        self.onSaved = onSaved
        let current = if case .rename(let current) = purpose { current } else { "" }
        _name = State(initialValue: current)
    }

    private var isBlank: Bool { name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        Form {
            Section {
                TextField("Collection Name", text: $name)
                    .focused($isEditing)
                    .submitLabel(.done)
                    .onSubmit(submit)
                    .accessibilityIdentifier("collection.name")
            } footer: {
                if let problem {
                    Label(problem, systemImage: "exclamationmark.circle").foregroundStyle(.red)
                }
            }
        }
        .navigationTitle(purpose == .new ? "New Collection" : "Rename")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(purpose == .new ? "Create" : "Save", action: submit)
                    .disabled(isBlank)
                    .accessibilityIdentifier("collection.saveName")
            }
        }
        .onAppear { isEditing = true }
        .onChange(of: name) { problem = nil }
        .errorHaptic(isShowing: problem != nil)
    }

    private func submit() {
        guard !isBlank else { return }
        do {
            try save(name)
            onSaved()
        } catch {
            problem = error.localizedDescription
            isEditing = true
            AccessibilityNotification.Announcement(error.localizedDescription).post()
        }
    }
}

/// New Collection, then the collections in name order, with a search once there are too many to
/// see at once. `leading` holds any choice before them, which a search hides.
private struct CollectionList<Leading: View, Row: View>: View {
    let collections: [GameCollection]
    let create: (String) throws -> Void
    /// Nil goes back to the list once a collection is made.
    var onCreated: (() -> Void)?
    @ViewBuilder let leading: Leading
    @ViewBuilder let row: (GameCollection) -> Row

    @State private var query = ""
    @State private var isNaming = false

    private var trimmedQuery: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        let isSearching = !trimmedQuery.isEmpty
        let matches = isSearching ? collections.filter { $0.name.localizedStandardContains(trimmedQuery) } : collections
        List {
            if !isSearching {
                Section {
                    Button { isNaming = true } label: {
                        // A label would wrap its text under the icon at the largest sizes.
                        HStack(spacing: 12) {
                            Image(systemName: "plus").accessibilityHidden(true)
                            Text("New Collection…")
                            Spacer(minLength: 0)
                        }
                        .contentShape(Rectangle())
                    }
                    .foregroundStyle(Color.accentColor)
                    .accessibilityIdentifier("collections.new")
                }
            }
            Section {
                if !isSearching { leading }
                ForEach(matches) { row($0) }
            }
        }
        .buttonStyle(.plain)
        .overlay {
            if isSearching && matches.isEmpty { ContentUnavailableView.search(text: query) }
        }
        .scrollOverflowCue()
        .modifier(CollectionSearch(query: $query, isOffered: collections.count > 8))
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(isPresented: $isNaming) {
            CollectionNameForm(purpose: .new, save: create, onSaved: onCreated ?? { isNaming = false })
        }
    }
}

private struct CollectionSearch: ViewModifier {
    @Binding var query: String
    let isOffered: Bool

    func body(content: Content) -> some View {
        if isOffered {
            content.searchable(
                text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search collections"
            )
            .searchPresentationToolbarBehavior(.avoidHidingContent)
        } else {
            content
        }
    }
}

/// A sheet's title on two lines, which leaves a long name more room between the buttons.
struct SheetTitle: View {
    let caption: String
    let name: String

    var body: some View {
        VStack(spacing: 0) {
            Text(caption).font(.caption).foregroundStyle(.secondary)
            Text(name).font(.headline).lineLimit(1).minimumScaleFactor(0.7)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

private struct CollectionLabel: View {
    let name: String
    let detail: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(name)
            if let detail {
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

private struct CollectionSheetSize: ViewModifier {
    @Environment(\.dynamicTypeSize) private var typeSize

    func body(content: Content) -> some View {
        content.presentationDetents(typeSize.isAccessibilitySize ? [.large] : [.medium, .large])
    }
}

extension View {
    /// Half the screen, or all of it at the text sizes that need it.
    fileprivate func collectionSheetSize() -> some View {
        modifier(CollectionSheetSize())
    }

    /// A failure inside a sheet, which covers the library's own alert.
    func errorAlert(_ title: String, message: Binding<String?>) -> some View {
        alert(title, isPresented: Binding(
            get: { message.wrappedValue != nil },
            set: { if !$0 { message.wrappedValue = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(message.wrappedValue ?? "")
        }
        .errorHaptic(isShowing: message.wrappedValue != nil)
    }
}
