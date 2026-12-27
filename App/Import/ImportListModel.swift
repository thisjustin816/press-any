import EmulatorApplication
import EmulatorDomain
import Foundation
import Importing

/// Several ROMs picked together: what each becomes, and importing them in one go. Every row is
/// an ordinary Import Review the player can open, so a list never decides more than reviews would.
@MainActor
final class ImportListModel: ObservableObject {
    enum Phase: Equatable {
        case reading
        case choosing
        case importing(done: Int, total: Int)
        /// Imported, with something to tell: a file that failed, or a part of one that did.
        case finished
    }

    struct Row: Identifiable {
        let file: SharedFile
        var review: ImportReviewViewModel?
        var isIncluded = true
        /// The player asked for a Game of its own instead of another Build of an earlier row's.
        var staysSeparate = false
        /// The player changed something in Import Review, so importing leaves that review as it is.
        var isEdited = false
        var isReviewed = false
        var role = ImportBatch.Role.onItsOwn
        var failure: String?
        /// Set when the ROM is in the library but part of the import didn't work.
        var warning: String?

        var id: UUID { file.id }
        /// Importing adds no Build. A ROM the library has is still imported, as that repairs a damaged
        /// file and attaches a variable map.
        @MainActor var addsNothing: Bool {
            if case .sameFile = role { return true }
            return review?.isExactDuplicate ?? true
        }
        /// Import Review would leave the choice of Game to the player.
        @MainActor var isUncertain: Bool {
            guard let review, role == .onItsOwn, !isReviewed, !review.isExactDuplicate else { return false }
            return review.destination == .newGame && !review.likelyGames.isEmpty
        }
    }

    @Published private(set) var phase = Phase.reading
    @Published private(set) var rows: [Row]
    private(set) var importedCount = 0
    let refused: [RefusedFile]
    let followingCount: Int

    private let container: AppContainer
    private let saves: [SharedFile]
    /// The ROM each save goes with.
    private let saveOwners: [UUID: UUID]
    private var editedFrom: [UUID: ROMImportPlan] = [:]
    private var cancelled = false

    init(list: SharedFile, container: AppContainer) {
        self.container = container
        rows = list.members.filter { $0.kind == .rom }.map { Row(file: $0) }
        saves = list.members.filter { $0.kind == .save }
        saveOwners = SharedFileInbox.saveOwners(among: list.members)
        refused = list.refused
        followingCount = list.followingCount
    }

    // MARK: Reading

    /// Reads each ROM away from the main thread, so the list can be scrolled or canceled meanwhile.
    func read() async {
        guard phase == .reading else { return }
        for index in rows.indices {
            let file = rows[index].file
            do {
                let analysis = try await analyze(file, targetGameID: nil)
                guard !cancelled else { return discard(analysis) }
                rows[index].review = try container.importReview(of: analysis, variableMapURL: file.variableMapURL)
            } catch {
                rows[index].failure = error.localizedDescription
            }
            arrange()
        }
        phase = .choosing
    }

    private func analyze(_ file: SharedFile, targetGameID: UUID?) async throws -> ROMImportAnalysis {
        let analyzer = container.importAnalyzer, url = file.url
        return try await Task.detached { try analyzer.analyzeROM(at: url, targetGameID: targetGameID) }.value
    }

    private func arrange() {
        let roles = ImportBatch.roles(of: rows.compactMap { row in
            guard let review = row.review, row.isIncluded else { return nil }
            return ImportBatchROM(
                id: row.id, analysis: review.analysis, title: review.gameTitle,
                startsNewGame: review.destination == .newGame && !review.isExactDuplicate,
                staysSeparate: row.staysSeparate || row.isEdited
            )
        })
        for index in rows.indices { rows[index].role = roles[rows[index].id] ?? .onItsOwn }
    }

    // MARK: Choosing

    /// How many Builds importing adds.
    var importCount: Int { rows.filter { $0.isIncluded && !$0.addsNothing }.count }
    var leavesSomethingOut: Bool { rows.contains { !$0.isIncluded && $0.review != nil } }
    var uncertainCount: Int { rows.filter { $0.isIncluded && $0.isUncertain }.count }
    var isImporting: Bool { if case .importing = phase { true } else { false } }
    func hasSave(_ row: Row) -> Bool { saveOwners.values.contains(row.id) }

    func title(of id: UUID) -> String {
        guard let review = rows.first(where: { $0.id == id })?.review else { return "" }
        return review.destinationGame?.primaryTitle ?? review.gameTitle
    }

    func setIncluded(_ isIncluded: Bool, _ id: UUID) {
        update(id) { $0.isIncluded = isIncluded }
    }

    func setSeparate(_ isSeparate: Bool, _ id: UUID) {
        update(id) { $0.staysSeparate = isSeparate }
    }

    func reviewOpened(_ id: UUID) {
        editedFrom[id] = rows.first { $0.id == id }?.review?.plan
    }

    func reviewClosed(_ id: UUID) {
        let before = editedFrom.removeValue(forKey: id)
        update(id) { row in
            row.isReviewed = true
            if row.review?.plan != before || row.review?.artwork != nil { row.isEdited = true }
        }
    }

    private func update(_ id: UUID, _ change: (inout Row) -> Void) {
        guard let index = rows.firstIndex(where: { $0.id == id }) else { return }
        change(&rows[index])
        arrange()
    }

    // MARK: Importing

    /// Imports the chosen rows in order. A row that fails stays in the list with its reason, and the
    /// rest go on. Returns whether everything went in, so the list can close by itself.
    func importChosen() async -> Bool {
        guard phase == .choosing else { return false }
        let chosen = rows.filter { $0.isIncluded && $0.review != nil && $0.failure == nil }
        var gameIDs: [UUID: UUID] = [:]
        for (done, row) in chosen.enumerated() {
            phase = .importing(done: done, total: chosen.count)
            await Task.yield()
            do {
                gameIDs[row.id] = try await importRow(row, gameIDs: gameIDs)
            } catch {
                update(row.id) { $0.failure = error.localizedDescription }
            }
        }
        for row in rows where !row.isIncluded { row.review?.cancel() }
        importedCount = chosen.filter { gameIDs[$0.id] != nil && !$0.addsNothing }.count
        phase = .finished
        NotificationCenter.default.post(name: .libraryDidChange, object: nil)
        return refused.isEmpty && !rows.contains { $0.failure != nil || $0.warning != nil }
    }

    /// The Game the row's ROM is in once it's imported.
    private func importRow(_ row: Row, gameIDs: [UUID: UUID]) async throws -> UUID? {
        guard var review = row.review else { return nil }
        var gameID: UUID?
        if case .sameFile(let first) = row.role {
            review.cancel()
            gameID = gameIDs[first]
        } else {
            // A Game an earlier row made or added to has changed since this row was read, and so have
            // the name and roles that suit another Build of it.
            var target: UUID?
            if case .build(let first) = row.role {
                target = gameIDs[first]
            } else if !row.isEdited, let existing = review.destinationGame?.id, gameIDs.values.contains(existing) {
                target = existing
            }
            if let target {
                let analysis = try await analyze(row.file, targetGameID: target)
                review.cancel()
                review = try container.importReview(of: analysis, variableMapURL: row.file.variableMapURL)
            }
            gameID = try review.commit().build.gameID
        }
        var warnings = [review.importWarning].compactMap { $0 }
        if let gameID {
            for save in saves where saveOwners[save.id] == row.id {
                do { try importSave(save, into: gameID) }
                catch { warnings.append("\(save.originalFilename) couldn’t be imported: \(error.localizedDescription)") }
            }
        }
        if !warnings.isEmpty { update(row.id) { $0.warning = warnings.joined(separator: "\n\n") } }
        return gameID
    }

    /// Becomes the preferred save only in a Game without one, so progress already in the library
    /// stays what Play uses.
    private func importSave(_ save: SharedFile, into gameID: UUID) throws {
        guard try container.importBatterySave.profileHoldingSave(fileAt: save.url, gameID: gameID) == nil else { return }
        _ = try container.importBatterySave.execute(
            gameID: gameID, sourceURL: save.url, name: (save.originalFilename as NSString).deletingPathExtension
        )
    }

    /// Lets go of what was read. Nothing has been imported yet.
    func cancel() {
        cancelled = true
        for row in rows { row.review?.cancel() }
    }

    private func discard(_ analysis: ROMImportAnalysis) {
        try? container.fileStore.removeIfExists(analysis.stagedURL.deletingLastPathComponent())
    }
}
