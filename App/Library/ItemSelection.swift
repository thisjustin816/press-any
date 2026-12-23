import Foundation

struct ItemSelection<ID: Hashable> {
    var isSelecting = false
    var ids = Set<ID>()

    mutating func toggleMode() {
        isSelecting.toggle()
        ids.removeAll()
    }

    mutating func toggle(_ id: ID) {
        guard isSelecting else { return }
        if !ids.insert(id).inserted { ids.remove(id) }
    }

    mutating func reconcile(with available: Set<ID>) {
        ids.formIntersection(available)
        if available.isEmpty {
            isSelecting = false
            ids.removeAll()
        }
    }

    func holdsAll(_ available: Set<ID>) -> Bool {
        !available.isEmpty && ids.isSuperset(of: available)
    }

    /// Chooses all of these items or, once they are all chosen, none of them. Others stay as they are.
    mutating func toggleAll(_ available: Set<ID>) {
        guard isSelecting else { return }
        if holdsAll(available) { ids.subtract(available) } else { ids.formUnion(available) }
    }
}
