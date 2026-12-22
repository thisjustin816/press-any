import Combine
import EmulatorApplication
import EmulatorDomain
import Foundation

/// One Build's cheats, from the game menu or the Build's menu. Each change is saved at once and
/// then handed to `onChange`, which applies it to a running game.
@MainActor
final class CheatListViewModel: ObservableObject {
    @Published private(set) var cheats: [BuildCheat] = []
    @Published private(set) var cheatsEnabled = true
    @Published private(set) var isGameBoyAdvance = false
    /// The add or edit sheet is open. `editingCheatID` is nil while adding.
    @Published var isEditing = false
    @Published private(set) var editingCheatID: UUID?
    @Published var nameDraft = ""
    @Published var codesDraft = ""
    /// Why the draft wasn't saved, such as the line that isn't a code.
    @Published private(set) var draftError: String?
    @Published var pendingDeletion: BuildCheat?
    @Published var errorMessage: String?

    let buildID: UUID
    private let builds: any BuildRepository
    private let operations: BuildCheatOperations
    private let firstUnreadable: ([String]) -> Int?
    private let onChange: () throws -> Void

    /// `firstUnreadable` is the core's check for one cheat's codes.
    init(buildID: UUID, builds: any BuildRepository, operations: BuildCheatOperations,
         firstUnreadable: @escaping ([String]) -> Int?, onChange: @escaping () throws -> Void = {}) {
        self.buildID = buildID
        self.builds = builds
        self.operations = operations
        self.firstUnreadable = firstUnreadable
        self.onChange = onChange
    }

    func reload() {
        do {
            guard let build = try builds.fetchBuild(id: buildID) else { throw BuildOperationError.buildNotFound(buildID) }
            cheatsEnabled = build.cheatsEnabled
            isGameBoyAdvance = build.system == .gameBoyAdvance
            cheats = try operations.cheats(buildID: buildID)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    var codesFooter: String {
        isGameBoyAdvance
            ? "One code per line: GameShark or Action Replay (XXXXXXXX YYYYYYYY) or CodeBreaker (XXXXXXXX YYYY). They apply together. If the cheat needs a master code, put its lines first."
            : "One code per line: Game Genie (ABC-DEF or ABC-DEF-GHI) or GameShark (01VVAAAA). They apply together."
    }

    func startAdding() {
        editingCheatID = nil
        nameDraft = ""
        codesDraft = ""
        draftError = nil
        isEditing = true
    }

    func startEditing(_ cheat: BuildCheat) {
        editingCheatID = cheat.id
        nameDraft = cheat.name
        codesDraft = CheatCodeText.text(of: cheat.codes)
        draftError = nil
        isEditing = true
    }

    /// Saves nothing unless the name is there and every line reads; the sheet stays open with the
    /// reason otherwise.
    func saveDraft() {
        do {
            if let editingCheatID {
                try operations.edit(cheatID: editingCheatID, name: nameDraft, codes: codesDraft, firstUnreadable: firstUnreadable)
            } else {
                try operations.add(buildID: buildID, name: nameDraft, codes: codesDraft, firstUnreadable: firstUnreadable)
            }
        } catch BuildCheatError.unreadableLine(let line) where isGameBoyAdvance {
            draftError = "Line \(line) isn’t a complete GameShark, Action Replay or CodeBreaker code."
            return
        } catch {
            draftError = error.localizedDescription
            return
        }
        draftError = nil
        isEditing = false
        changed()
    }

    func setEnabled(_ cheat: BuildCheat, _ isEnabled: Bool) {
        perform { try operations.setEnabled(cheatID: cheat.id, isEnabled) }
    }

    func setCheatsEnabled(_ enabled: Bool) {
        perform { try operations.setCheatsEnabled(buildID: buildID, enabled: enabled) }
    }

    /// Puts the cheats in this order, as a drag leaves them.
    func reorder(_ ids: [UUID]) {
        perform { try operations.reorder(buildID: buildID, orderedIDs: ids) }
    }

    func requestDeletion(of cheat: BuildCheat) {
        pendingDeletion = cheat
    }

    func confirmDeletion(of cheat: BuildCheat) {
        pendingDeletion = nil
        perform { try operations.delete(cheatID: cheat.id) }
    }

    private func perform(_ change: () throws -> Void) {
        do {
            try change()
        } catch {
            errorMessage = error.localizedDescription
            reload()
            return
        }
        changed()
    }

    private func changed() {
        reload()
        do {
            try onChange()
        } catch {
            errorMessage = "The change was saved, but the game couldn’t apply it: \(error.localizedDescription)"
        }
    }
}
