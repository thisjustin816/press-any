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
    /// The collection the library shows, or nil for All Games.
    @Published var collectionID: UUID? {
        didSet {
            if collectionID != nil { addingToID = nil }
            selection.reconcile(with: selectableIDs)
        }
    }
    /// The collection whose Add Games is choosing from All Games.
    @Published private var addingToID: UUID?
    @Published var sort: LibrarySort = .title
    @Published var selection = ItemSelection<UUID>() {
        didSet {
            // Add Games goes back to its collection however selecting ends.
            guard !selection.isSelecting, let addingToID else { return }
            collectionID = addingToID
            searchText = ""
        }
    }
    @Published var pendingBatchDeletion: BatchDeletionPlan?
    @Published var searchText = "" {
        didSet { selection.reconcile(with: selectableIDs) }
    }
    @Published var favoritesOnly = false {
        didSet { selection.reconcile(with: selectableIDs) }
    }
    @Published private(set) var errorMessage: String?
    @Published var notice: LibraryNotice?
    private var hasLoaded = false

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
        pendingBatchDeletion = deletion.planDeletion(of: [LibraryDeletionTarget(kind: .game, id: game.id)])
    }

    func requestSelectedDeletion() {
        pendingBatchDeletion = deletion.planDeletion(of: visibleGames.filter { selection.ids.contains($0.id) }.map {
            LibraryDeletionTarget(kind: .game, id: $0.id)
        })
    }

    func confirm(_ batch: BatchDeletionPlan) {
        let result = deletion.delete(batch)
        reload()
        selection.ids = Set(result.skipped.map { $0.target.id }).intersection(Set(visibleGames.map(\.id)))
        NotificationCenter.default.post(name: .libraryDidChange, object: nil)
        if let message = result.failureMessage(after: batch) { report(message) }
    }

    func system(of game: Game) -> GameSystem {
        systems[game.id] ?? .gameBoy
    }

    var currentCollection: GameCollection? {
        collections.first { $0.id == collectionID }
    }

    /// The collection Add Games is filling, or nil when it isn't choosing Games.
    var addingTo: GameCollection? {
        collections.first { $0.id == addingToID }
    }

    /// Selecting covers the Games on screen. Add Games covers every Game the collection doesn't
    /// have, and keeps those chosen while a search hides them, since a player searches for one Game
    /// after another.
    var selectableIDs: Set<UUID> {
        guard let collection = addingTo else { return Set(visibleGames.map(\.id)) }
        return Set(games.map(\.id)).subtracting(collection.gameIDs)
    }

    /// The selection as a list edits it. A list knows only its own rows, so chosen Games a search
    /// hides are kept.
    var listSelection: Set<UUID> {
        get { selection.ids }
        set { selection.ids = newValue.union(selection.ids.subtracting(visibleGames.map(\.id))) }
    }

    /// Whether Add Games is filling a collection that already has this Game.
    func isAlreadyAdded(_ game: Game) -> Bool {
        addingTo?.gameIDs.contains(game.id) == true
    }

    var visibleGames: [Game] {
        let members = currentCollection.map { Set($0.gameIDs) }
        let sorted = ordered(by: sort).filter {
            (!favoritesOnly || $0.isFavorite) && members?.contains($0.id) != false
        }
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return sorted }
        return sorted.filter { $0.matchesSearch(query) }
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
            if let addingToID, !collections.contains(where: { $0.id == addingToID }) { self.addingToID = nil }
            // A Game that just joined the library outside the collection on screen would be hidden,
            // so an import would look as if it had failed.
            if collectionID != nil, currentCollection.map({ added.isSubset(of: $0.gameIDs) }) != true { collectionID = nil }
            self.systems = preferredBuilds.mapValues(\.system)
            self.statistics = statistics
            self.preferredBuilds = preferredBuilds
            self.manualPositions = manualPositions
            selection.reconcile(with: selectableIDs)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Creates a collection holding these Games. One made with none, from the library's own menus,
    /// is shown at once.
    func createCollection(named name: String, gameIDs: Set<UUID> = []) {
        changeCollections {
            let collection = try collectionOperations.create(name: name, gameIDs: gameIDs)
            if gameIDs.isEmpty {
                collections = try collectionOperations.fetchAll()
                collectionID = collection.id
            } else {
                endSelecting()
                notice = .added(gameIDs.count, to: collection.name)
            }
        }
    }

    func renameCollection(_ collection: GameCollection, to name: String) {
        changeCollections { try collectionOperations.rename(collectionID: collection.id, to: name) }
    }

    func deleteCollection(_ collection: GameCollection) {
        changeCollections { try collectionOperations.delete(collectionID: collection.id) }
    }

    func setMembership(of gameID: UUID, in collection: GameCollection, _ isMember: Bool) {
        changeCollections {
            try collectionOperations.setMembership(of: gameID, in: collection.id, isMember)
            notice = isMember ? .added(1, to: collection.name) : .removed(1, from: collection.name)
        }
    }

    /// Opens All Games with selecting on, to choose Games for this collection. Adding them or
    /// canceling returns to it.
    func chooseGames(for collection: GameCollection) {
        guard !Set(games.map(\.id)).isSubset(of: collection.gameIDs) else {
            notice = .holdsEveryGame(collection.name)
            return
        }
        searchText = ""
        favoritesOnly = false
        collectionID = nil
        addingToID = collection.id
        if !selection.isSelecting { selection.toggleMode() }
    }

    /// Adds every selected Game and ends selecting.
    func addSelection(to collection: GameCollection) {
        changeCollections {
            let ids = selection.ids
            try collectionOperations.add(ids, to: collection.id)
            endSelecting()
            notice = .added(ids.subtracting(collection.gameIDs).count, to: collection.name)
        }
    }

    /// Takes every selected Game out of the collection and ends selecting. They stay in the library.
    func removeSelection(from collection: GameCollection) {
        changeCollections {
            let ids = selection.ids
            try collectionOperations.remove(ids, from: collection.id)
            endSelecting()
            notice = .removed(ids.count, from: collection.name)
        }
    }

    private func endSelecting() {
        if selection.isSelecting { selection.toggleMode() }
    }

    private func changeCollections(_ change: () throws -> Void) {
        do {
            try change()
            reload()
            NotificationCenter.default.post(name: .libraryDidChange, object: nil)
        } catch {
            report(error.localizedDescription)
        }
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
