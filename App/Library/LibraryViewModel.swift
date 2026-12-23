import Combine
import EmulatorApplication
import EmulatorDomain
import Foundation

@MainActor
final class LibraryViewModel: ObservableObject {
    @Published private(set) var games: [Game] = []
    /// Each Game's system, from the Build it plays.
    @Published private(set) var systems: [UUID: GameSystem] = [:]
    @Published private(set) var statistics: [UUID: GameStatistics] = [:]
    /// The Build each Game plays, which Hack Author and Version sort by.
    @Published private(set) var preferredBuilds: [UUID: Build] = [:]
    @Published private(set) var manualPositions: [UUID: Int] = [:]
    /// In name order.
    @Published private(set) var collections: [GameCollection] = []
    /// The collection the library shows, or nil for All Games. One set before the first load is kept
    /// if it still exists.
    @Published var collectionID: UUID?
    @Published var sort: LibrarySort = .title
    /// Kept while a search, Favorites Only or another collection hides some of the chosen Games.
    @Published var selection = ItemSelection<UUID>()
    @Published var pendingBatchDeletion: BatchDeletionPlan?
    /// Names the chosen Games a deletion covers that aren't on screen.
    @Published private(set) var deletionNote: String?
    @Published var searchText = ""
    @Published var favoritesOnly = false
    @Published private(set) var errorMessage: String?
    @Published var notice: LibraryNotice?
    private(set) var hasLoaded = false

    private let gameRepository: any GameRepository
    private let buildRepository: any BuildRepository
    private let fetchStatistics: FetchGameStatistics
    private let launchResolver: ResolvePreferredLaunchContext
    private let buildOperations: BuildOperations
    private let deletion: LibraryDeletionOperations
    private let collectionOperations: GameCollectionOperations

    init(
        gameRepository: any GameRepository,
        buildRepository: any BuildRepository,
        profiles: any SaveProfileRepository,
        launchResolver: ResolvePreferredLaunchContext,
        buildOperations: BuildOperations,
        deletion: LibraryDeletionOperations,
        collections: GameCollectionOperations
    ) {
        self.gameRepository = gameRepository
        self.buildRepository = buildRepository
        self.fetchStatistics = FetchGameStatistics(games: gameRepository, builds: buildRepository, profiles: profiles)
        self.launchResolver = launchResolver
        self.buildOperations = buildOperations
        self.deletion = deletion
        self.collectionOperations = collections
    }

    /// One Game from its long-press menu or swipe, confirmed the way a selection is.
    func requestDeletion(of game: Game) {
        deletionNote = nil
        pendingBatchDeletion = deletion.planDeletion(of: [LibraryDeletionTarget(kind: .game, id: game.id)])
    }

    func requestSelectedDeletion() {
        let chosen = sortedGames.filter { selection.ids.contains($0.id) }
        let visible = Set(visibleGames.map(\.id))
        let hidden = chosen.filter { !visible.contains($0.id) }.map(\.primaryTitle)
        deletionNote = switch hidden.count {
        case 0: nil
        case 1...3: "Includes \(hidden.formatted(.list(type: .and))), not on screen."
        default: "Includes \(hidden.count) Games not on screen."
        }
        pendingBatchDeletion = deletion.planDeletion(of: chosen.map { LibraryDeletionTarget(kind: .game, id: $0.id) })
    }

    func confirm(_ batch: BatchDeletionPlan) {
        let result = deletion.delete(batch)
        reload()
        selection.ids = Set(result.skipped.map { $0.target.id }).intersection(games.map(\.id))
        NotificationCenter.default.post(name: .libraryDidChange, object: nil)
        if let message = result.failureMessage(after: batch) { report(message) }
    }

    func system(of game: Game) -> GameSystem {
        systems[game.id] ?? .gameBoy
    }

    var currentCollection: GameCollection? {
        collections.first { $0.id == collectionID }
    }

    /// Every Game, in the order the library shows them.
    var sortedGames: [Game] { ordered(by: sort) }

    /// The selection as a list edits it. A list knows only its own rows, so chosen Games that aren't
    /// among them are kept.
    var listSelection: Set<UUID> {
        get { selection.ids }
        set { selection.ids = newValue.union(selection.ids.subtracting(visibleGames.map(\.id))) }
    }

    var visibleGames: [Game] {
        let members = currentCollection.map { Set($0.gameIDs) }
        return sortedGames.filter {
            (!favoritesOnly || $0.isFavorite) && members?.contains($0.id) != false
        }.matching(searchText)
    }

    func reload() {
        do {
            let games = try gameRepository.fetchGames()
            let builds = try buildRepository.fetchAllBuilds()
            let statistics = try fetchStatistics.execute(games: games, builds: builds)
            let preferredBuilds = LibrarySort.preferredBuilds(games: games, builds: builds)
            let manualPositions = try gameRepository.fetchManualPositions()
            let collections = try collectionOperations.fetchAll()
            let added = hasLoaded ? Set(games.map(\.id)).subtracting(self.games.map(\.id)) : []
            hasLoaded = true
            self.games = games
            self.collections = collections
            if currentCollection == nil { collectionID = nil }
            self.systems = preferredBuilds.mapValues(\.system)
            self.statistics = statistics
            self.preferredBuilds = preferredBuilds
            self.manualPositions = manualPositions
            show(added)
            selection.reconcile(with: Set(games.map(\.id)))
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Clears whatever would hide Games that just joined the library, since an import would look as
    /// if it had failed.
    private func show(_ added: Set<UUID>) {
        guard !added.isSubset(of: visibleGames.map(\.id)) else { return }
        searchText = ""
        favoritesOnly = false
        if let collection = currentCollection, !added.isSubset(of: collection.gameIDs) { collectionID = nil }
    }

    /// Creates a collection holding these Games. One made with none, from the library's own menus,
    /// is shown at once.
    func createCollection(named name: String, gameIDs: Set<UUID> = []) throws {
        let collection = try collectionOperations.create(name: name, gameIDs: gameIDs)
        collectionsChanged()
        if gameIDs.isEmpty { collectionID = collection.id }
    }

    func renameCollection(_ collection: GameCollection, to name: String) throws {
        try collectionOperations.rename(collectionID: collection.id, to: name)
        collectionsChanged()
    }

    func deleteCollection(_ collection: GameCollection) {
        do {
            try collectionOperations.delete(collectionID: collection.id)
            // Undo would have nowhere to put the Games back.
            if notice?.removal?.collectionID == collection.id { notice = nil }
            collectionsChanged()
        } catch {
            report(error.localizedDescription)
        }
    }

    func setMembership(of gameIDs: Set<UUID>, in collection: GameCollection, _ isMember: Bool) throws {
        if isMember {
            try collectionOperations.add(gameIDs, to: collection.id)
        } else {
            try collectionOperations.remove(gameIDs, from: collection.id)
        }
        collectionsChanged()
    }

    /// Whether Add Games has any to offer. When the collection holds them all, a message says so.
    func canAddGames(to collection: GameCollection) -> Bool {
        guard Set(games.map(\.id)).isSubset(of: collection.gameIDs) else { return true }
        notice = .holdsEveryGame(collection.name)
        return false
    }

    func addGames(_ gameIDs: Set<UUID>, to collection: GameCollection) throws {
        try setMembership(of: gameIDs, in: collection, true)
        // A search from before would hide the Games that the message says were added.
        if !gameIDs.isSubset(of: games.matching(searchText).map(\.id)) { searchText = "" }
        notice = .added(gameIDs.count, to: collection.name)
    }

    /// Takes Games out of the collection, with a message that offers Undo, and ends selecting. They
    /// stay in the library.
    func remove(_ gameIDs: Set<UUID>, from collection: GameCollection) {
        let members = gameIDs.intersection(collection.gameIDs)
        do {
            try setMembership(of: members, in: collection, false)
            endSelecting()
            notice = .removed(members, from: collection)
        } catch {
            report(error.localizedDescription)
        }
    }

    /// Puts removed Games back, apart from any deleted since.
    func undo(_ removal: LibraryNotice.Removal) {
        do {
            try collectionOperations.add(removal.gameIDs.intersection(games.map(\.id)), to: removal.collectionID)
            collectionsChanged()
        } catch {
            report(error.localizedDescription)
        }
    }

    func endSelecting() {
        if selection.isSelecting { selection.toggleMode() }
    }

    private func collectionsChanged() {
        reload()
        NotificationCenter.default.post(name: .libraryDidChange, object: nil)
    }

    /// Saves the order the player dragged the visible Games into. Games that a collection, search or
    /// Favorites Only hide keep their places among them.
    func reorder(visible: [UUID]) {
        let current = ordered(by: .manual).map(\.id)
        do {
            try gameRepository.setManualOrder(LibrarySort.manualOrder(current: current, rearrangedVisible: visible))
            reload()
        } catch {
            report(error.localizedDescription)
        }
    }

    private func ordered(by sort: LibrarySort) -> [Game] {
        sort.sorted(games: games, systems: systems, statistics: statistics, preferredBuilds: preferredBuilds,
                    manualPositions: manualPositions)
    }

    /// Renames from the library's long-press menu, the same way Rename Game in Game Details does.
    func renameGame(_ game: Game, to title: String) {
        do {
            try buildOperations.renameGame(gameID: game.id, title: title)
            reload()
            NotificationCenter.default.post(name: .libraryDidChange, object: nil)
        } catch BuildOperationError.invalidGameTitle {
            report("A Game title can't be blank.")
        } catch {
            report(error.localizedDescription)
        }
    }

    func toggleFavorite(_ game: Game) {
        do {
            let current = try gameRepository.fetchGame(id: game.id)
            try buildOperations.setFavorite(gameID: game.id, isFavorite: !(current?.isFavorite ?? game.isFavorite))
            reload()
            NotificationCenter.default.post(name: .libraryDidChange, object: nil)
        } catch {
            report(error.localizedDescription)
        }
    }

    func launchContext(for game: Game) throws -> LaunchContext {
        try launchResolver.execute(gameID: game.id)
    }

    /// Shown in the library's alert. A reload clears it, so report after reloading, never before.
    func report(_ message: String) {
        errorMessage = message
    }

    func clearError() {
        errorMessage = nil
    }
}
