import EmulatorDomain
import SwiftUI

/// Games the player grouped under a name: a collection or a tag. Both use the same sheets.
protocol GameGroup: Identifiable, Equatable {
    /// What the player calls one, such as "Collection".
    static var noun: String { get }
    var name: String { get }
    var gameIDs: [UUID] { get }
}

extension GameCollection: GameGroup {
    static let noun = "Collection"
}

extension GameTag: GameGroup {
    static let noun = "Tag"
}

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
            GameGroupList(groups: collections, create: create, onCreated: { dismiss() }) {
                row("All Games", count: gameCount, id: nil)
            } row: { collection in
                row(collection.name, count: collection.gameIDs.count, id: collection.id)
            }
            .navigationTitle("Collections")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
        .gameGroupSheetSize()
    }

    private func row(_ name: String, count: Int, id: UUID?) -> some View {
        Button {
            onChoose(id)
            dismiss()
        } label: {
            ChoiceRow(isSelected: id == currentID) {
                GameGroupLabel(name: name, gameCount: count)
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

/// Checks the collections or tags that hold these Games. Choosing one adds the Games or takes them
/// out, and the sheet stays open, so a Game can join several.
struct GameGroupsSheet<Grouping: GameGroup>: View {
    /// The Game's title, or how many Games.
    let subject: String
    let gameIDs: Set<UUID>
    let groups: [Grouping]
    let setMembership: (Grouping, CollectionMembershipChange) throws -> Void
    let create: (String) throws -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var errorMessage: String?
    /// The chosen Games each partly checked one held before it was first changed here.
    @State private var originals: [Grouping.ID: Set<UUID>] = [:]

    var body: some View {
        NavigationStack {
            GameGroupList(groups: groups, create: create) {
                EmptyView()
            } row: { group in
                row(group)
            }
            .navigationTitle("\(Grouping.noun)s for \(subject)")
            .toolbar {
                ToolbarItem(placement: .principal) { SheetTitle(caption: "\(Grouping.noun)s for", name: subject) }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.accessibilityIdentifier("\(Grouping.noun.lowercased())s.done")
                }
            }
            .errorAlert("\(Grouping.noun) Error", message: $errorMessage)
        }
        .gameGroupSheetSize()
        .uiHaptic(.selection, trigger: groups)
    }

    private func row(_ group: Grouping) -> some View {
        let held = gameIDs.intersection(group.gameIDs)
        let holdsAll = held == gameIDs
        let partial = held.isEmpty || holdsAll ? nil : "\(held.count) of \(gameIDs.count) Games"
        return Button {
            if partial != nil, originals[group.id] == nil { originals[group.id] = held }
            do {
                try setMembership(
                    group, .next(for: gameIDs, held: held, original: originals[group.id])
                )
            } catch {
                errorMessage = error.localizedDescription
            }
        } label: {
            HStack {
                GameGroupLabel(name: group.name, detail: partial)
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
        .accessibilityIdentifier("\(Grouping.noun.lowercased())Membership")
    }
}

/// The tags these Games have. One taken off its last Game stays listed until the sheet closes, so it
/// can be put back.
struct GameTagsSheet: View {
    let subject: String
    let gameIDs: Set<UUID>
    let tags: [GameTag]
    let setTag: (String, Set<UUID>, Bool) throws -> Void

    @State private var offered: [GameTag] = []

    var body: some View {
        let gone = offered.filter { old in !tags.contains { $0.id == old.id } }.map { GameTag(name: $0.name, gameIDs: []) }
        GameGroupsSheet(
            subject: subject, gameIDs: gameIDs, groups: (tags + gone).sorted(by: GameTag.nameOrder),
            setMembership: { try setTag($0.name, $1.gameIDs, $1.isMember) },
            create: { try setTag($0, gameIDs, true) }
        )
        .onChange(of: tags, initial: true) { _, tags in
            offered += tags.filter { new in !offered.contains { $0.id == new.id } }
        }
    }
}

/// Asks for a collection's name in a sheet of its own.
struct CollectionNameSheet: View {
    let purpose: GameGroupNameForm.Purpose
    let save: (String) throws -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            GameGroupNameForm(noun: GameCollection.noun, purpose: purpose, save: save, onSaved: { dismiss() })
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                }
        }
        .gameGroupSheetSize()
    }
}

/// The name of a new or renamed collection or tag. The button is off while the name is blank. A name
/// that can't be saved, such as one another collection has, stays with the reason below it.
struct GameGroupNameForm: View {
    enum Purpose: Equatable {
        case new
        case rename(String)
    }

    let noun: String
    let purpose: Purpose
    let save: (String) throws -> Void
    let onSaved: () -> Void

    @State private var name: String
    @State private var problem: String?
    @FocusState private var isEditing: Bool

    init(noun: String, purpose: Purpose, save: @escaping (String) throws -> Void, onSaved: @escaping () -> Void) {
        self.noun = noun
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
                TextField("\(noun) Name", text: $name)
                    .focused($isEditing)
                    .submitLabel(.done)
                    .onSubmit(submit)
                    .accessibilityIdentifier("\(noun.lowercased()).name")
            } footer: {
                if let problem {
                    Label(problem, systemImage: "exclamationmark.circle").foregroundStyle(.red)
                }
            }
        }
        .navigationTitle(purpose == .new ? "New \(noun)" : "Rename")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(purpose == .new ? "Create" : "Save", action: submit)
                    .disabled(isBlank)
                    .accessibilityIdentifier("\(noun.lowercased()).saveName")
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

/// New Collection or New Tag, then the ones there are in name order, with a search once there are too
/// many to see at once. `leading` holds any choice before them, which a search hides.
struct GameGroupList<Grouping: GameGroup, Leading: View, Row: View>: View {
    let groups: [Grouping]
    /// Nil leaves out the row that makes one.
    var create: ((String) throws -> Void)?
    /// Nil goes back to the list once one is made.
    var onCreated: (() -> Void)?
    var footer: String?
    @ViewBuilder let leading: Leading
    @ViewBuilder let row: (Grouping) -> Row

    @State private var query = ""
    @State private var isNaming = false

    private var trimmedQuery: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        let isSearching = !trimmedQuery.isEmpty
        let matches = isSearching ? groups.filter { $0.name.localizedStandardContains(trimmedQuery) } : groups
        List {
            if !isSearching && create != nil {
                Section {
                    Button { isNaming = true } label: {
                        // A label would wrap its text under the icon at the largest sizes.
                        HStack(spacing: 12) {
                            Image(systemName: "plus").accessibilityHidden(true)
                            Text("New \(Grouping.noun)…")
                            Spacer(minLength: 0)
                        }
                        .contentShape(Rectangle())
                    }
                    .foregroundStyle(Color.accentColor)
                    .accessibilityIdentifier("\(Grouping.noun.lowercased())s.new")
                }
            }
            Section {
                if !isSearching { leading }
                ForEach(matches) { row($0) }
            } footer: {
                if let footer, !isSearching { Text(footer) }
            }
        }
        .buttonStyle(.plain)
        .overlay {
            if isSearching && matches.isEmpty { ContentUnavailableView.search(text: query) }
        }
        .scrollOverflowCue()
        .modifier(GameGroupSearch(
            query: $query, isOffered: groups.count > 8, prompt: "Search \(Grouping.noun.lowercased())s"
        ))
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(isPresented: $isNaming) {
            if let create {
                GameGroupNameForm(noun: Grouping.noun, purpose: .new, save: create, onSaved: onCreated ?? { isNaming = false })
            }
        }
    }
}

private struct GameGroupSearch: ViewModifier {
    @Binding var query: String
    let isOffered: Bool
    let prompt: String

    func body(content: Content) -> some View {
        if isOffered {
            content.searchable(
                text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: Text(prompt)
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

struct GameGroupLabel: View {
    let name: String
    let detail: String?

    init(name: String, detail: String?) {
        self.name = name
        self.detail = detail
    }

    init(name: String, gameCount: Int) {
        self.init(name: name, detail: gameCount == 1 ? "1 Game" : "\(gameCount) Games")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(name)
            if let detail {
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

private struct GameGroupSheetSize: ViewModifier {
    @Environment(\.dynamicTypeSize) private var typeSize

    func body(content: Content) -> some View {
        content.presentationDetents(typeSize.isAccessibilitySize ? [.large] : [.medium, .large])
    }
}

extension View {
    /// Half the screen, or all of it at the text sizes that need it.
    func gameGroupSheetSize() -> some View {
        modifier(GameGroupSheetSize())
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
