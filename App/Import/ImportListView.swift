import EmulatorDomain
import Importing
import SwiftUI

/// Every ROM picked in one go, with what each becomes. Import takes the ticked ones, and tapping a
/// row opens its Import Review.
struct ImportListView: View {
    @StateObject private var model: ImportListModel
    let onFinished: () -> Void

    @State private var reviewing: ReviewedRow?
    /// A ROM the list joined to another, whose tap asks whether it should be a Game of its own.
    @State private var choosingGame: ImportListModel.Row?

    private struct ReviewedRow: Identifiable {
        let id: UUID
        let review: ImportReviewViewModel
    }

    init(list: SharedFile, container: AppContainer, onFinished: @escaping () -> Void) {
        _model = StateObject(wrappedValue: ImportListModel(list: list, container: container))
        self.onFinished = onFinished
    }

    var body: some View {
        NavigationStack {
            List {
                if model.phase == .finished {
                    results
                } else {
                    choices
                }
                if !model.refused.isEmpty { refusedSection }
            }
            .scrollOverflowCue()
            .overlay(alignment: .bottom) { progress }
            .navigationTitle("Import")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar }
        }
        .interactiveDismissDisabled()
        .task { await model.read() }
        .sheet(item: $reviewing, onDismiss: nil) { row in
            ImportReviewView(model: row.review, onImported: { _ in }, onCancel: {}, onDone: {
                model.reviewClosed(row.id)
                reviewing = nil
            })
        }
        .confirmationDialog(
            choosingGame.flatMap { $0.review?.gameTitle } ?? "",
            isPresented: Binding(get: { choosingGame != nil }, set: { if !$0 { choosingGame = nil } }),
            titleVisibility: .visible, presenting: choosingGame
        ) { row in
            if case .build(let first) = row.role {
                Button("Another Build of \(model.title(of: first))") {}
                Button("A Game of Its Own") { model.setSeparate(true, row.id) }
            }
        } message: { row in
            Text(row.file.originalFilename)
        }
    }

    // MARK: Sections

    @ViewBuilder
    private var choices: some View {
        Section {
            ForEach(model.rows) { row in
                ImportListRow(
                    row: row, detail: detail(of: row), hasSave: model.hasSave(row), isLocked: model.isImporting,
                    onToggle: { model.setIncluded(!row.isIncluded, row.id) },
                    onOpen: { open(row) }
                )
            }
        } header: {
            if model.uncertainCount > 0 {
                Text(model.uncertainCount == 1
                    ? "1 may belong to a Game you have. Tap it to choose."
                    : "\(model.uncertainCount) may belong to Games you have. Tap one to choose.")
                    .textCase(nil)
            }
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                Text("Tap a ROM to change its title or where it goes.")
                if model.followingCount > 0 {
                    Text(model.followingCount == 1
                        ? "The other file you chose opens next."
                        : "The other \(model.followingCount) files you chose open next, one at a time.")
                }
            }
        }
    }

    @ViewBuilder
    private var results: some View {
        let problems = model.rows.filter { $0.failure != nil || $0.warning != nil }
        if model.importedCount > 0 {
            Section {
                Label(
                    model.importedCount == 1 ? "1 ROM is in your library." : "\(model.importedCount) ROMs are in your library.",
                    systemImage: "checkmark.circle"
                )
            }
        }
        if !problems.isEmpty {
            Section("Needs Attention") {
                ForEach(problems) { row in
                    FileProblem(filename: row.file.originalFilename, message: row.failure ?? row.warning ?? "")
                }
            }
        }
    }

    private var refusedSection: some View {
        Section("Couldn’t Be Opened") {
            ForEach(model.refused) { FileProblem(filename: $0.filename, message: $0.message) }
        }
    }

    @ViewBuilder
    private var progress: some View {
        if case .importing(let done, let total) = model.phase {
            ProgressView("Importing \(done + 1) of \(total)…", value: Double(done), total: Double(total))
                .padding()
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                .padding()
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        if model.phase == .finished {
            ToolbarItem(placement: .confirmationAction) { Button("Done", action: onFinished) }
        } else {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") {
                    model.cancel()
                    onFinished()
                }
                .disabled(model.isImporting)
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(importTitle) {
                    Task { if await model.importChosen() { onFinished() } }
                }
                .disabled(model.phase != .choosing || !model.rows.contains { $0.isIncluded && $0.review != nil })
                .accessibilityIdentifier("importList.import")
            }
        }
    }

    private var importTitle: String {
        if model.phase == .choosing, model.importCount == 0 { return "Done" }
        return model.leavesSomethingOut ? "Import \(model.importCount)" : "Import All"
    }

    // MARK: Rows

    private func open(_ row: ImportListModel.Row) {
        if case .build = row.role {
            choosingGame = row
        } else if let review = row.review {
            model.reviewOpened(row.id)
            reviewing = ReviewedRow(id: row.id, review: review)
        }
    }

    /// The version read from the filename first, as two versions of a game share a title.
    private func detail(of row: ImportListModel.Row) -> String {
        guard let review = row.review else { return row.file.originalFilename }
        let version = review.version.first?.isNumber == true ? "v\(review.version)" : review.version
        return [version, destination(of: row, review: review)].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private func destination(of row: ImportListModel.Row, review: ImportReviewViewModel) -> String {
        switch row.role {
        case .sameFile(let first): return "Same file as \(model.title(of: first))"
        case .build(let first): return "Another Build of \(model.title(of: first))"
        case .onItsOwn: break
        }
        if review.isExactDuplicate { return "Already in your library" }
        if let game = review.destinationGame { return "Another Build of \(game.primaryTitle)" }
        if row.isUncertain, let likely = review.likelyGames.first {
            return review.likelyGames.count == 1 ? "New Game, or a Build of \(likely.primaryTitle)" : "New Game, or a Build of one you have"
        }
        return "New Game"
    }
}

/// One ROM: a checkmark that leaves it out, and the rest of the row, which opens its review.
private struct ImportListRow: View {
    let row: ImportListModel.Row
    let detail: String
    let hasSave: Bool
    let isLocked: Bool
    let onToggle: () -> Void
    let onOpen: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize

    private var title: String { row.review?.gameTitle ?? row.file.originalFilename }
    private var canOpen: Bool {
        if case .sameFile = row.role { return false }
        return row.review != nil && row.review?.isExactDuplicate == false
    }

    var body: some View {
        HStack(spacing: 12) {
            leading.frame(width: typeSize.isAccessibilitySize ? 44 : 28)
            Button(action: onOpen) {
                HStack {
                    text
                    Spacer(minLength: 8)
                    if canOpen {
                        Image(systemName: "chevron.forward")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.tertiary)
                            .accessibilityHidden(true)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!canOpen || isLocked)
            .accessibilityIdentifier("importList.row")
        }
    }

    @ViewBuilder
    private var leading: some View {
        if row.failure != nil {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red).accessibilityHidden(true)
        } else if row.review == nil {
            ProgressView()
        } else {
            Button(action: onToggle) {
                Image(systemName: row.isIncluded ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(row.isIncluded ? Color.accentColor : .secondary)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(isLocked)
            .accessibilityLabel("Import \(title)")
            .accessibilityAddTraits(row.isIncluded ? .isSelected : [])
        }
    }

    private var text: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .foregroundStyle(row.isIncluded ? .primary : .secondary)
            if let failure = row.failure {
                Text(failure).font(.footnote).foregroundStyle(.red)
            } else if row.review == nil {
                Text("Reading…").font(.footnote).foregroundStyle(.secondary)
            } else {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    if row.isUncertain {
                        Image(systemName: "questionmark.circle.fill").foregroundStyle(.orange).accessibilityHidden(true)
                    }
                    Text(hasSave ? "\(detail) · with its save" : detail)
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
            }
        }
    }
}

private struct FileProblem: View {
    let filename: String
    let message: String

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(filename)
            Text(message).font(.footnote).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}
