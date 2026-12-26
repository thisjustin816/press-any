import EmulatorApplication
import EmulatorDomain
import Importing
import QuickPlay
import SwiftUI
import UniformTypeIdentifiers

struct LibraryView: View {
    enum DisplayMode: String, CaseIterable {
        case grid
        case list
    }

    private enum FileAction {
        case importFiles
        /// Carries the library save the session gets a copy of, if any, and the files that can use it.
        case quickPlay(copiedSaveProfileID: UUID?, fileTypes: [UTType])

        var isImport: Bool {
            if case .importFiles = self { true } else { false }
        }

        var contentTypes: [UTType] {
            switch self {
            case .importFiles: UTType.importFileTypes
            case .quickPlay(_, let fileTypes): fileTypes
            }
        }
    }

    /// The collection and tag screens, one at a time.
    private enum CollectionSheet: Identifiable {
        case switcher
        case new
        case rename(GameCollection)
        case addGames(GameCollection)
        case membership(subject: String, gameIDs: Set<UUID>)
        case tags(subject: String, gameIDs: Set<UUID>)
        case tagFilter

        var id: String {
            switch self {
            case .switcher: "switcher"
            case .new: "new"
            case .rename: "rename"
            case .addGames: "addGames"
            case .membership: "membership"
            case .tags: "tags"
            case .tagFilter: "tagFilter"
            }
        }
    }

    @StateObject private var model: LibraryViewModel
    @State private var displayMode: DisplayMode = .grid
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var showROMImporter = false
    @State private var pendingFileAction: FileAction = .importFiles
    @State private var importReview: ImportReviewPresentation?
    @State private var showSettings = false
    @State private var settingsGame: Game?
    @State private var showSaveChooser = false
    @State private var chosenQuickPlaySave: UUID?
    @State private var showQuickPlaySessions = false
    @State private var quickPlayToResume: QuickPlaySession?
    @State private var screenshotGameID: UUID?
    @State private var screenshotBuildInfo: Build?
    @State private var screenshotPrint: CapturedPrint?
    @State private var screenshotSheetShown = false
    @State private var gameToRename: Game?
    @State private var renameTitle = ""
    @State private var collectionSheet: CollectionSheet?
    /// Whether the open sheet changed the chosen Games' collections or tags, which ends selecting.
    @State private var sheetChangedSelection = false
    @State private var collectionToDelete: GameCollection?
    /// Drag handles in the list, for the Manual sort.
    @State private var isReordering = false
    @State private var isSearching = false
    /// Off hides the titles under grid tiles, for libraries whose box art carries the name.
    @AppStorage("library.showsGridTitles") private var showsGridTitles = true
    @AppStorage("library.sort") private var sort: LibrarySort = .title
    /// The ID of the collection to open at, or empty for All Games.
    @AppStorage("library.collection") private var savedCollection = ""

    let container: AppContainer
    let onPlay: (LaunchContext, LaunchStart) -> Void
    let onQuickPlay: (QuickPlayRequest) -> Void
    let onResumeQuickPlay: (QuickPlaySession) -> Void
    /// Files chosen with Import Files, handled as if shared to the app.
    let onImportFiles: ([URL]) -> Void

    private let importCoordinator: ImportCoordinator

    init(
        container: AppContainer,
        onPlay: @escaping (LaunchContext, LaunchStart) -> Void,
        onQuickPlay: @escaping (QuickPlayRequest) -> Void,
        onResumeQuickPlay: @escaping (QuickPlaySession) -> Void,
        onImportFiles: @escaping ([URL]) -> Void
    ) {
        self.container = container
        self.onPlay = onPlay
        self.onQuickPlay = onQuickPlay
        self.onResumeQuickPlay = onResumeQuickPlay
        self.onImportFiles = onImportFiles
        let coordinator = ImportCoordinator(
            analyzer: container.importAnalyzer,
            committer: container.importCommitter,
            assetStore: container.fileStore
        )
        importCoordinator = coordinator
        _model = StateObject(wrappedValue: LibraryViewModel(
            gameRepository: container.repositories.games,
            buildRepository: container.repositories.builds,
            profiles: container.repositories.saveProfiles,
            launchResolver: container.preferredLaunchResolver,
            buildOperations: container.buildOperations,
            deletion: container.libraryDeletion,
            collections: container.collections,
            tags: container.tags
        ))
    }

    var body: some View {
        NavigationStack {
            withCollections(games)
            .navigationTitle(AppBrand.displayName)
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $model.searchText, isPresented: $isSearching, prompt: "Search games")
            // Done stays on screen while a search helps choose Games. Outside Select too, because a change
            // during a search leaves the collection bar under the toolbar.
            .searchPresentationToolbarBehavior(.avoidHidingContent)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    // The bar keeps a title at the size it last shrank to, so a new one is made
                    // when Done comes or goes.
                    WordmarkView(size: 26)
                        .id(model.selection.isSelecting || isReordering)
                }
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        showSettings = true
                    } label: {
                        Label("Settings", systemImage: "gearshape")
                    }
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    if model.selection.isSelecting {
                        Button("Done") { model.selection.toggleMode() }
                    } else if isReordering {
                        Button("Done") { isReordering = false }
                    }
                    // Select and the view options live in this menu, as in Photos and Files: more
                    // toolbar buttons left the wordmark no room at larger text sizes.
                    Menu {
                        if !model.selection.isSelecting && !isReordering {
                            Section {
                                Button("Select", systemImage: "checkmark.circle") { model.selection.toggleMode() }
                                    .disabled(model.visibleGames.isEmpty)
                                // Dragging works in the list; the grid shows the same order.
                                if sort == .manual && displayMode == .list {
                                    Button("Reorder", systemImage: "line.3.horizontal") { isReordering = true }
                                        .disabled(model.visibleGames.count < 2)
                                        .accessibilityIdentifier("library.reorder")
                                }
                            }
                        }
                        // Grid and List as one row of icons, as Files shows its view styles.
                        Picker("Library View", selection: $displayMode) {
                            Label("Grid", systemImage: "square.grid.2x2").tag(DisplayMode.grid)
                            Label("List", systemImage: "list.bullet").tag(DisplayMode.list)
                        }
                        .pickerStyle(.palette)
                        Picker(selection: $sort) {
                            ForEach(LibrarySort.allCases, id: \.self) { order in
                                Text(order.displayName).tag(order)
                            }
                        } label: {
                            Label("Sort By", systemImage: "arrow.up.arrow.down")
                            Text(sort.displayName)
                        }
                        .pickerStyle(.menu)
                        .accessibilityIdentifier("library.sortMenu")
                        if displayMode == .grid {
                            Toggle("Show Titles", isOn: $showsGridTitles)
                        }
                        Toggle("Favorites Only", isOn: $model.favoritesOnly)
                            .accessibilityIdentifier("library.favoritesOnly")
                        tagFilterButton
                    } label: {
                        Label("More", systemImage: "ellipsis")
                    }
                    .accessibilityIdentifier("library.viewMenu")

                    // Done takes its place, which leaves the wordmark its room.
                    if !model.selection.isSelecting && !isReordering { addMenu }
                }
            }
            .uiHaptic(.selection, trigger: model.selection.ids)
            .batchDeletionAlert(
                plan: $model.pendingBatchDeletion, noun: "Games", note: model.deletionNote, confirm: model.confirm
            )
            .onAppear {
                model.sort = sort
                if !model.hasLoaded { model.collectionID = UUID(uuidString: savedCollection) }
                model.reload()
            }
            .onChange(of: model.collectionID) { _, id in savedCollection = id?.uuidString ?? "" }
            .onChange(of: sort) { _, value in
                model.sort = value
                if value != .manual { isReordering = false }
            }
            .onChange(of: displayMode) { _, mode in
                if mode != .list { isReordering = false }
            }
            .task { await openScreenshotScene() }
            .navigationDestination(item: $screenshotGameID) { gameID in
                GameDetailView(container: container, gameID: gameID, onPlay: onPlay)
            }
            .sheet(item: $screenshotBuildInfo) { build in
                BuildTechnicalInfoView(build: build, container: container)
                    .onAppear(perform: screenshotSheetAppeared)
            }
            .sheet(item: $screenshotPrint) { item in
                screenshotPrintPreview(item).onAppear(perform: screenshotSheetAppeared)
            }
            // Quick Play promotion adds Games from sheets this screen doesn't own.
            .onReceive(NotificationCenter.default.publisher(for: .libraryDidChange)) { _ in model.reload() }
            .refreshable { model.reload() }
            .fileImporter(
                isPresented: $showROMImporter,
                allowedContentTypes: pendingFileAction.contentTypes,
                allowsMultipleSelection: pendingFileAction.isImport
            ) { result in
                handleImportSelection(result)
            }
            .sheet(isPresented: $showSaveChooser, onDismiss: {
                guard let profileID = chosenQuickPlaySave else { return }
                chosenQuickPlaySave = nil
                pendingFileAction = .quickPlay(copiedSaveProfileID: profileID, fileTypes: romFileTypes(forSave: profileID))
                showROMImporter = true
            }) {
                QuickPlaySaveChooser(container: container) { profile in
                    chosenQuickPlaySave = profile.id
                }
            }
            .sheet(isPresented: $showQuickPlaySessions, onDismiss: {
                guard let session = quickPlayToResume else { return }
                quickPlayToResume = nil
                onResumeQuickPlay(session)
            }) {
                QuickPlaySessionsView(container: container) { session in
                    quickPlayToResume = session
                }
            }
            .sheet(item: $importReview) { presentation in
                ImportReviewView(
                    model: presentation.model,
                    onImported: { _ in model.reload() },
                    onCancel: {}
                )
            }
            .sheet(item: $settingsGame) { game in
                ScopedSettingsView(
                    title: "Game Settings",
                    scope: .game(game.id),
                    system: model.system(of: game),
                    gameID: game.id,
                    buildID: nil,
                    store: container.repositories.settings,
                    plus: container.plus,
                    marksGameBoyColorOnly: container.marksGameBoyColorOnly(gameID: game.id, buildID: nil),
                    hasCamera: container.hasCameraCartridge(gameID: game.id, buildID: nil),
                    gameplayHardware: container.hardware
                )
            }
            .sheet(isPresented: $showSettings) {
                AppSettingsView(
                    store: container.repositories.settings,
                    plus: container.plus,
                    integrityChecker: container.integrityChecker,
                    libraryDeletion: container.libraryDeletion,
                    games: container.repositories.games,
                    gameplayHardware: container.hardware
                )
            }
            .alert("Rename Game", isPresented: Binding(
                get: { gameToRename != nil },
                set: { if !$0 { gameToRename = nil } }
            ), presenting: gameToRename) { game in
                TextField("Game Title", text: $renameTitle)
                Button("Rename") { model.renameGame(game, to: renameTitle) }
                Button("Cancel", role: .cancel) {}
            }
            .alert("Library Error", isPresented: Binding(
                get: { model.errorMessage != nil },
                set: { if !$0 { model.clearError() } }
            )) {
                Button("OK", role: .cancel) { model.clearError() }
            } message: {
                Text(model.errorMessage ?? "Unknown error")
            }
            .errorHaptic(isShowing: model.errorMessage != nil)
        }
    }

    private var addMenu: some View {
        Menu {
            Button {
                pendingFileAction = .importFiles
                showROMImporter = true
            } label: {
                Label("Import Files…", systemImage: "square.and.arrow.down")
            }
            Button("New Collection…", systemImage: "folder.badge.plus") { collectionSheet = .new }
                .accessibilityIdentifier("library.newCollection")
            Section("Quick Play") {
                Button {
                    pendingFileAction = .quickPlay(copiedSaveProfileID: nil, fileTypes: UTType.quickPlayFileTypes)
                    showROMImporter = true
                } label: {
                    Label("Quick Play ROM…", systemImage: "play.circle")
                }
                Button {
                    showSaveChooser = true
                } label: {
                    Label("Quick Play with a Save…", systemImage: "play.circle.fill")
                }
                Button {
                    showQuickPlaySessions = true
                } label: {
                    Label("Quick Play Sessions", systemImage: "clock.arrow.circlepath")
                }
            }
        } label: {
            Label("Add", systemImage: "plus")
        }
        .accessibilityIdentifier("library.addMenu")
    }

    @ViewBuilder
    private var games: some View {
        if model.visibleGames.isEmpty {
            // At the largest text the icon gives way to the buttons, which can still need to scroll.
            ViewThatFits(in: .vertical) {
                emptyLibrary(showsIcon: true)
                emptyLibrary(showsIcon: false)
                ScrollView { emptyLibrary(showsIcon: false) }.scrollOverflowCue()
            }
        } else if displayMode == .grid {
            gameGrid
        } else {
            gameList
        }
    }

    private func emptyLibrary(showsIcon: Bool) -> some View {
        ContentUnavailableView {
            if showsIcon {
                Label("No Games", systemImage: "gamecontroller")
            } else {
                Text("No Games")
            }
        } description: {
            Text(emptyMessage)
        } actions: {
            if let collection = emptyCollection {
                Button("Add Games…") { chooseGames(for: collection) }
                    .buttonStyle(.borderedProminent)
                    .tint(Color(uiColor: AppBrand.Colors.button))
                    .accessibilityIdentifier("library.addGames")
            } else if model.favoritesOnly || !model.filterTags.isEmpty || (!model.searchText.isEmpty && model.currentCollection != nil) {
                if model.favoritesOnly {
                    Button("Turn Off Favorites Only") { model.favoritesOnly = false }
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier("library.showAllFavorites")
                }
                if !model.filterTags.isEmpty {
                    Button("Clear Tags") { model.tagFilter = [] }
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier("library.showAllTags")
                }
                if !model.searchText.isEmpty && model.currentCollection != nil {
                    Button("Search All Games") { model.collectionID = nil }
                        .buttonStyle(.bordered)
                }
            } else if model.games.isEmpty && model.searchText.isEmpty {
                Button("Import Files…") {
                    pendingFileAction = .importFiles
                    showROMImporter = true
                }
                    .buttonStyle(.borderedProminent)
                    .tint(Color(uiColor: AppBrand.Colors.button))
                VStack(spacing: 8) {
                    Text("Need something to play?")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Link("Free Games on Homebrew Hub", destination: HomebrewSources.homebrewHub)
                        .accessibilityHint("Opens in your browser")
                    Link("Game Boy Games on itch.io", destination: HomebrewSources.itch)
                        .accessibilityHint("Opens in your browser")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .padding(.top, 12)
            }
        }
    }

    /// The collection on screen when it holds no Games, so there are some to add.
    private var emptyCollection: GameCollection? {
        guard !model.games.isEmpty, let collection = model.currentCollection, collection.gameIDs.isEmpty else { return nil }
        return collection
    }

    /// The first reason that applies, so an empty collection isn't blamed on a filter.
    private var emptyMessage: String {
        if let collection = emptyCollection { return "\(collection.name) is empty." }
        let place = model.currentCollection.map { " in \($0.name)" } ?? ""
        let tags = switch model.filterTags.count {
        case 0: ""
        case 1: " with the tag \(filterTagNames)"
        default: " with all the chosen tags"
        }
        if model.favoritesOnly || !tags.isEmpty || !model.searchText.isEmpty {
            let games = model.favoritesOnly ? "favorite games" : "games"
            return "No \(games)\(place)\(tags)\(model.searchText.isEmpty ? "" : " match your search")."
        }
        return "\(AppBrand.displayName) comes with no games. Import a Game Boy, Game Boy Color or Game Boy Advance ROM to get started."
    }

    /// The collection bar, the bar for Select, and what they open.
    private func withCollections(_ content: some View) -> some View {
        content
            .safeAreaInset(edge: .top, spacing: 0) { collectionBar }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if model.selection.isSelecting { selectionBar }
            }
            .libraryNotice($model.notice, undo: model.undo)
            .sheet(item: $collectionSheet, onDismiss: {
                guard sheetChangedSelection else { return }
                sheetChangedSelection = false
                model.endSelecting()
            }, content: collectionScreen)
            .alert("Delete \(collectionToDelete?.name ?? "Collection")?", isPresented: Binding(
                get: { collectionToDelete != nil },
                set: { if !$0 { collectionToDelete = nil } }
            ), presenting: collectionToDelete) { collection in
                Button("Delete Collection", role: .destructive) { model.deleteCollection(collection) }
                Button("Cancel", role: .cancel) {}
            } message: { _ in
                Text("Its Games stay in the library.")
            }
    }

    @ViewBuilder
    private func collectionScreen(_ sheet: CollectionSheet) -> some View {
        switch sheet {
        case .switcher:
            CollectionSwitcherSheet(
                collections: model.collections, currentID: model.collectionID, gameCount: model.games.count,
                onChoose: { model.collectionID = $0 },
                create: { try model.createCollection(named: $0) }
            )
        case .new:
            CollectionNameSheet(purpose: .new) { try model.createCollection(named: $0) }
        case .rename(let collection):
            CollectionNameSheet(purpose: .rename(collection.name)) { try model.renameCollection(collection, to: $0) }
        case .addGames(let collection):
            AddGamesSheet(
                collection: collection, games: model.sortedGames, system: model.system(of:),
                artworkURL: { container.artworkURL(for: $0) },
                add: { try model.addGames($0, to: collection) }
            )
        case .membership(let subject, let gameIDs):
            GameGroupsSheet(
                subject: subject, gameIDs: gameIDs, groups: model.collections,
                setMembership: {
                    try model.setMembership(of: $1.gameIDs, in: $0, $1.isMember)
                    sheetChangedSelection = model.selection.isSelecting
                },
                create: {
                    try model.createCollection(named: $0, gameIDs: gameIDs)
                    sheetChangedSelection = model.selection.isSelecting
                }
            )
        case .tags(let subject, let gameIDs):
            GameTagsSheet(subject: subject, gameIDs: gameIDs, tags: model.tags) {
                try model.setTag($0, on: $1, $2)
                sheetChangedSelection = model.selection.isSelecting
            }
        case .tagFilter:
            TagFilterSheet(
                tags: model.tags, chosen: $model.tagFilter,
                rename: { try model.renameTag($0, to: $1) }, delete: { try model.deleteTag($0) }
            )
        }
    }

    /// The collection and the tags on screen. Hidden while Select and a search leave the largest text
    /// no room for them.
    @ViewBuilder
    private var collectionBar: some View {
        if !(typeSize.isAccessibilitySize && model.selection.isSelecting && isSearching) {
            VStack(spacing: 0) {
                collectionSwitcher
                tagFilterRow
            }
            .background(.bar)
        }
    }

    @ViewBuilder
    private var tagFilterButton: some View {
        if !model.tags.isEmpty {
            Button { collectionSheet = .tagFilter } label: {
                Text("Filter by Tag…")
                if !model.filterTags.isEmpty { Text(filterTagNames) }
            }
            .accessibilityIdentifier("library.tagFilter")
        }
    }

    private var filterTagNames: String {
        model.filterTags.map(\.name).formatted(.list(type: .and, width: .narrow))
    }

    /// Names the tags that hide other Games, opens them to change, and clears them.
    @ViewBuilder
    private var tagFilterRow: some View {
        if !model.filterTags.isEmpty {
            HStack(spacing: 0) {
                Button { collectionSheet = .tagFilter } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "tag.fill").font(.caption).foregroundStyle(.secondary)
                            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                        Text(filterTagNames).font(.subheadline).lineLimit(2).multilineTextAlignment(.leading)
                    }
                    .padding(.horizontal)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .accessibilityLabel("Tags")
                .accessibilityValue(filterTagNames)
                .accessibilityIdentifier("library.tags")
                Button { model.tagFilter = [] } label: {
                    Label("Clear Tags", systemImage: "xmark.circle.fill")
                        .labelStyle(.iconOnly)
                        .foregroundStyle(.secondary)
                        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .padding(.trailing, 8)
                .accessibilityIdentifier("library.clearTags")
            }
        }
    }

    /// Names the collection on screen and switches between them, with a menu to change that
    /// collection. Hidden until there is a collection.
    @ViewBuilder
    private var collectionSwitcher: some View {
        if !model.collections.isEmpty {
            let name = model.currentCollection?.name ?? "All Games"
            HStack(spacing: 0) {
                Button { collectionSheet = .switcher } label: {
                    HStack(spacing: 6) {
                        Text(name).font(.headline).lineLimit(typeSize.isAccessibilitySize ? 3 : 2)
                            .multilineTextAlignment(.leading)
                        // A star beside the name, because a word after a long name would be cut.
                        // Both stop growing before they crowd the name.
                        Group {
                            if model.favoritesOnly { Image(systemName: "star.fill") }
                            Image(systemName: "chevron.up.chevron.down")
                        }
                        .font(.caption)
                        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                    }
                    .padding(.horizontal)
                    .padding(.vertical, 10)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .accessibilityLabel("Collection")
                .accessibilityValue(model.favoritesOnly ? "\(name), Favorites Only" : name)
                .accessibilityIdentifier("library.collection")
                if let collection = model.currentCollection { actionsMenu(for: collection) }
            }
        }
    }

    private func actionsMenu(for collection: GameCollection) -> some View {
        Menu {
            Button("Add Games…", systemImage: "plus.square.on.square") { chooseGames(for: collection) }
                .disabled(model.games.isEmpty)
            Button("Rename Collection…", systemImage: "pencil") { collectionSheet = .rename(collection) }
            Button("Delete Collection…", systemImage: "trash", role: .destructive) { collectionToDelete = collection }
        } label: {
            Label("Collection Options", systemImage: "ellipsis.circle")
                .labelStyle(.iconOnly)
                .font(.title3)
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .padding(.trailing, 8)
        .accessibilityIdentifier("library.collectionOptions")
    }

    private var selectionBar: some View {
        LibrarySelectionBar(
            selection: $model.selection, visible: Set(model.visibleGames.map(\.id)), collection: model.currentCollection,
            onCollections: { collectionSheet = .membership(subject: selectedCount, gameIDs: model.selection.ids) },
            onTags: { collectionSheet = .tags(subject: selectedCount, gameIDs: model.selection.ids) },
            onRemove: { model.remove(model.selection.ids, from: $0) },
            onDelete: model.requestSelectedDeletion
        )
    }

    private var selectedCount: String {
        let count = model.selection.ids.count
        return count == 1 ? "1 Game" : "\(count) Games"
    }

    private func chooseGames(for collection: GameCollection) {
        guard model.canAddGames(to: collection) else { return }
        collectionSheet = .addGames(collection)
    }

    private var gameGrid: some View {
        ScrollView {
            // At accessibility text sizes two columns leave titles room for a word or two.
            let columns = typeSize.isAccessibilitySize
                ? [GridItem(.flexible(), alignment: .top)]
                : [GridItem(.adaptive(minimum: 145), spacing: 16, alignment: .top)]
            LazyVGrid(columns: columns, spacing: 20) {
                ForEach(model.visibleGames) { game in
                    if model.selection.isSelecting {
                        Button { model.selection.toggle(game.id) } label: {
                            gameTile(game, isChosen: model.selection.ids.contains(game.id))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(game.primaryTitle)
                        .accessibilityValue(model.selection.ids.contains(game.id) ? "Selected" : "Not selected")
                        .accessibilityAddTraits(model.selection.ids.contains(game.id) ? .isSelected : [])
                    } else {
                        NavigationLink {
                            GameDetailView(container: container, gameID: game.id, onPlay: onPlay)
                        } label: { gameTile(game) }
                        .buttonStyle(.plain)
                        .contextMenu { gameActions(game) }
                    }
                }
            }
            .padding()
        }
        .scrollOverflowCue(showsArrow: showsScrollArrow)
    }

    /// The arrow would cover the titles that Select leaves little room for at the largest text.
    private var showsScrollArrow: Bool { !(typeSize.isAccessibilitySize && model.selection.isSelecting) }

    private func gameTile(_ game: Game, isChosen: Bool? = nil) -> some View {
        GameLibraryTile(
            game: game, system: model.system(of: game), artworkURL: container.artworkURL(for: game),
            showsTitle: showsGridTitles, isChosen: isChosen
        )
    }

    private var gameList: some View {
        List(selection: model.selection.isSelecting ? $model.listSelection : nil) {
            ForEach(model.visibleGames) { game in
                Group {
                    if model.selection.isSelecting || isReordering {
                        gameListLabel(game)
                    } else {
                        NavigationLink {
                            GameDetailView(container: container, gameID: game.id, onPlay: onPlay)
                        } label: { gameListLabel(game) }
                        .swipeActions(edge: .leading, allowsFullSwipe: true) {
                            Button("Play") { launch(game) }.tint(.accentColor)
                        }
                        .swipeActions(edge: .trailing) {
                            if let collection = model.currentCollection {
                                Button("Remove", systemImage: "folder.badge.minus") { model.remove([game.id], from: collection) }
                                    .tint(.indigo)
                                    .accessibilityLabel("Remove from \(collection.name)")
                            } else {
                                SwipeDeleteButton { model.requestDeletion(of: game) }
                            }
                        }
                        .contextMenu { gameActions(game) }
                    }
                }
                .tag(game.id)
            }
            .onMove(perform: moveAction)
        }
        .scrollOverflowCue(showsArrow: showsScrollArrow)
        .listStyle(.plain)
        // Drag handles show only in edit mode, which Select also turns on for its checkboxes.
        .environment(\.editMode, .constant(model.selection.isSelecting || isReordering ? .active : .inactive))
    }

    /// Nil outside Reorder, so Select's edit mode shows checkboxes without drag handles.
    private var moveAction: ((IndexSet, Int) -> Void)? {
        guard isReordering else { return nil }
        return { source, destination in
            var ids = model.visibleGames.map(\.id)
            ids.move(fromOffsets: source, toOffset: destination)
            model.reorder(visible: ids)
        }
    }

    private func gameListLabel(_ game: Game) -> some View {
        GameListRow(
            game: game, system: model.system(of: game), artworkURL: container.artworkURL(for: game),
            subtitle: listSubtitle(for: game)
        )
    }

    private func listSubtitle(for game: Game) -> String {
        switch sort {
        case .title, .system, .manual:
            model.system(of: game).displayName
        case .recentlyPlayed:
            PlayStatisticsDisplay.played(
                model.statistics[game.id]?.lastPlayedAt,
                hasBeenPlayed: model.statistics[game.id]?.hasBeenPlayed ?? false
            )
        case .recentlyAdded:
            "Added \(game.createdAt.formatted(date: .abbreviated, time: .omitted))"
        case .recentlyChanged:
            model.statistics[game.id]?.lastBuildChangeAt.map { "Changed \(PlayStatisticsDisplay.lastPlayed($0))" } ?? "No Builds"
        case .playtime:
            BuildPlaytime.formatted(model.statistics[game.id]?.totalPlaytimeSeconds ?? 0)
        case .hackAuthor:
            LibrarySort.hackAuthor(of: model.preferredBuilds[game.id]) ?? "No Author"
        case .version:
            model.preferredBuilds[game.id]?.versionString.map { "Version \($0)" } ?? "No Version"
        }
    }

    @ViewBuilder
    private func gameActions(_ game: Game) -> some View {
        Section {
            Button("Play", systemImage: "play.fill") { launch(game) }
            Button("Start Over", systemImage: "arrow.counterclockwise") { launch(game, start: .startOver) }
        }
        Section {
            Button(game.isFavorite ? "Remove from Favorites" : "Add to Favorites",
                   systemImage: game.isFavorite ? "star.slash" : "star") {
                model.toggleFavorite(game)
            }
            .accessibilityIdentifier("library.toggleFavorite")
            Button("Collections…", systemImage: "folder") {
                collectionSheet = .membership(subject: game.primaryTitle, gameIDs: [game.id])
            }
            .accessibilityIdentifier("game.collections")
            Button("Tags…", systemImage: "tag") {
                collectionSheet = .tags(subject: game.primaryTitle, gameIDs: [game.id])
            }
            .accessibilityIdentifier("game.tags")
            if let collection = model.currentCollection {
                Button("Remove from \(collection.name)", systemImage: "folder.badge.minus") {
                    model.remove([game.id], from: collection)
                }
                .accessibilityIdentifier("library.removeFromCollection")
            }
            Button("Rename…", systemImage: "pencil") {
                renameTitle = game.primaryTitle
                gameToRename = game
            }
            Button("Game Settings", systemImage: "gearshape") { settingsGame = game }
        }
        Button(role: .destructive) { model.requestDeletion(of: game) } label: { Label("Delete Game", systemImage: "trash") }
    }

    private func launch(_ game: Game, start: LaunchStart = .resumeGames) {
        guard !model.selection.isSelecting else { return }
        do {
            onPlay(try model.launchContext(for: game), start)
        } catch {
            model.report("Couldn’t start \(game.primaryTitle): \(error.localizedDescription)")
        }
    }

    /// The library scenes; `RootView` opens the gameplay ones.
    private func openScreenshotScene() async {
        switch ScreenshotScene.current {
        case .settings:
            showSettings = true
        case .game(let file):
            screenshotGameID = ScreenshotScene.build(romFile: file, in: container)?.gameID
        case .buildInfo(let file):
            guard let build = ScreenshotScene.build(romFile: file, in: container) else { return }
            await showScreenshotSheet { screenshotBuildInfo = $0 ? build : nil }
        case .printPreview(let file):
            guard let seeded = ScreenshotSeeder.seedPrint(romFile: file, in: container) else { return }
            await showScreenshotSheet { screenshotPrint = $0 ? seeded : nil }
        case .importReview(let file):
            openImportReview(at: ScreenshotScene.romURL(file))
        default:
            break
        }
    }

    /// A sheet asked for while the library is still appearing can be dropped, leaving the library
    /// on screen, so a scene's sheet is asked for again until it shows. `present` asks for the
    /// sheet when passed true and withdraws it when passed false.
    private func showScreenshotSheet(_ present: (Bool) -> Void) async {
        for _ in 0..<5 {
            present(true)
            try? await Task.sleep(for: .seconds(2))
            guard !screenshotSheetShown, !Task.isCancelled else { return }
            ScreenshotScene.log("The scene's sheet didn't show; asking again.")
            present(false)
            try? await Task.sleep(for: .milliseconds(500))
        }
    }

    /// The print preview as a Game's Captures opens it.
    private func screenshotPrintPreview(_ item: CapturedPrint) -> PrinterPreview {
        let game = try? container.repositories.games.fetchGame(id: item.capture.gameID)
        return PrinterPreview(
            slips: [item.slip], plus: container.plus, gameArtworkURL: game.flatMap { container.artworkURL(for: $0) },
            gameName: game?.primaryTitle, printedAt: item.capture.createdAt, keeping: .captured, onDiscard: { _ in try? container.printCaptures.delete(captureID: item.id) }
        )
    }

    /// Reports the scene ready the first time its sheet shows.
    private func screenshotSheetAppeared() {
        guard !screenshotSheetShown else { return }
        screenshotSheetShown = true
        ScreenshotScene.log(ScreenshotScene.readyMessage)
    }

    private func handleImportSelection(_ result: Result<[URL], Error>) {
        guard case .success(let urls) = result, let url = urls.first else { return }
        switch pendingFileAction {
        case .quickPlay(let copiedSaveProfileID, _):
            onQuickPlay(QuickPlayRequest(url: url, copiedSaveProfileID: copiedSaveProfileID))
        case .importFiles:
            onImportFiles(urls)
        }
    }

    /// The ROMs that can read a library save: Game Boy Advance games for a Game Boy Advance save.
    private func romFileTypes(forSave profileID: UUID) -> [UTType] {
        let repositories = container.repositories
        let game = (try? repositories.saveProfiles.fetchSaveProfile(id: profileID))
            .flatMap { try? repositories.games.fetchGame(id: $0.gameID) }
        return game?.holds(.gameBoyAdvance) == true ? UTType.gameBoyAdvanceFileTypes : UTType.romFileTypes
    }

    /// Opens Import Review for a ROM directly, as the screenshot scenes do.
    private func openImportReview(at url: URL) {
        do {
            let analysis = try importCoordinator.analyzeROM(at: url)
            let reviewModel = ImportReviewViewModel(
                analysis: analysis,
                games: model.games,
                coordinator: importCoordinator,
                existingBuilds: { container.builds(in: $0) },
                artworkURL: { container.artworkURL(for: $0) },
                setArtwork: { _ = try container.gameArtwork.set(gameID: $0, imageData: $1, fileExtension: $2) },
                fetchArtwork: container.fetchArtworkAfterImport,
                proposeArtwork: container.proposeImportArtwork,
                applyArtworkProposal: container.applyImportArtworkProposal,
                knownDumps: container.knownDumps,
                releasePreference: (try? ReleasePreferenceStore(store: container.repositories.settings).load()) ?? ReleasePreference()
            )
            importReview = ImportReviewPresentation(model: reviewModel)
        } catch {
            model.report("Couldn’t read \(url.lastPathComponent): \(error.localizedDescription)")
        }
    }
}

private extension LibrarySort {
    var displayName: String {
        switch self {
        case .title: "Title"
        case .recentlyPlayed: "Recently Played"
        case .recentlyAdded: "Recently Added"
        case .recentlyChanged: "Recently Changed"
        case .playtime: "Playtime"
        case .system: "System"
        case .hackAuthor: "Hack Author"
        case .version: "Version"
        case .manual: "Manual"
        }
    }
}

private struct ImportReviewPresentation: Identifiable {
    let id = UUID()
    let model: ImportReviewViewModel
}

private struct GameLibraryTile: View {
    let game: Game
    let system: GameSystem
    let artworkURL: URL?
    let showsTitle: Bool
    /// Whether Select has chosen it, or nil outside Select.
    let isChosen: Bool?

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            GameArtworkView(url: artworkURL, system: system, title: game.primaryTitle)
                .aspectRatio(1, contentMode: .fit)
                .overlay(alignment: .topTrailing) {
                    if game.isFavorite {
                        Image(systemName: "star.fill")
                            .font(.caption)
                            .foregroundStyle(.yellow)
                            .padding(6)
                            .background(.regularMaterial, in: Circle())
                            .padding(6)
                    }
                }
                // On the artwork, where it can't cover the title.
                .overlay(alignment: .bottomTrailing) {
                    if let isChosen {
                        Image(systemName: isChosen ? "checkmark.circle.fill" : "circle")
                            .font(.title2)
                            .foregroundStyle(Color.accentColor)
                            .padding(6)
                            .background(.regularMaterial, in: Circle())
                            .padding(6)
                    }
                }
            if showsTitle {
                Text(game.primaryTitle)
                    .font(.headline)
                    .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        // The title stays readable to VoiceOver when it isn't shown.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(game.isFavorite ? "\(game.primaryTitle), Favorite" : game.primaryTitle)
    }
}

/// The Game's assigned artwork, or a cartridge for its system with its title on the label.
struct GameArtworkView: View {
    let url: URL?
    let system: GameSystem
    let title: String

    var body: some View {
        if let url {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(.quaternary)
                .overlay {
                    AsyncImage(url: url) { image in
                        image.resizable().interpolation(.none).scaledToFit()
                    } placeholder: {
                        ProgressView()
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        } else {
            placeholder
        }
    }

    private var placeholder: some View {
        RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(.quaternary)
            .overlay {
                GeometryReader { proxy in
                    Group {
                        if system == .gameBoyAdvance {
                            AdvanceCartridgeIcon(title: title)
                        } else {
                            CartridgeIcon(system: system, title: title)
                        }
                    }
                    .frame(width: min(proxy.size.width, proxy.size.height) * (system == .gameBoyAdvance ? 0.76 : 0.64))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .clipped()
    }
}

/// A DMG Game Pak from the front, 57 by 65.5 mm, after a photograph of one: the app's name in
/// capitals pressed into the raised plaque, as GAME BOY is on the cartridge, short grip ridges
/// beside it, the lock notch at the top right, the framed label recess, and the arrow pointing
/// into the slot. Drawn in millimeters.
private struct CartridgeIcon: View {
    let system: GameSystem
    let title: String

    /// Game Boy Color cartridges take the brand's magenta, so the two systems tell apart at a glance.
    private var bodyStyle: AnyShapeStyle {
        system == .gameBoyColor
            ? AnyShapeStyle(Color(uiColor: AppBrand.Wordmark.accent).opacity(0.55))
            : AnyShapeStyle(.tertiary)
    }

    var body: some View {
        GeometryReader { proxy in
            let mm = proxy.size.width / 57
            let rect = { (x: Double, y: Double, width: Double, height: Double) -> CGRect in
                CGRect(x: x * mm, y: y * mm, width: width * mm, height: height * mm)
            }
            ZStack {
                CartridgeShape()
                    .fill(bodyStyle)
                Capsule()
                    .path(in: rect(9, 2, 40, 8.5))
                    .stroke(.background.opacity(0.3), lineWidth: max(0.5 * mm, 0.5))
                PlaqueLettering(mm: mm)
                    .position(x: 29 * mm, y: 6.25 * mm)
                Path { path in
                    let ridges = [(1.8, 2.6), (1.8, 4.6), (1.8, 6.6), (1.8, 8.6), (50.8, 4.6), (50.8, 6.6), (50.8, 8.6)]
                    for (x, y) in ridges {
                        path.addRoundedRect(in: rect(x, y, x < 10 ? 5.4 : 4.4, 0.9), cornerSize: CGSize(width: 0.45 * mm, height: 0.45 * mm))
                    }
                }
                .fill(.background.opacity(0.3))
                RoundedRectangle(cornerRadius: 1.5 * mm, style: .continuous)
                    .path(in: rect(4, 13, 49, 42.5))
                    .fill(.background.opacity(0.3))
                RoundedRectangle(cornerRadius: 1 * mm, style: .continuous)
                    .path(in: rect(5.4, 14.4, 46.2, 39.7))
                    .fill(.background.opacity(0.6))
                // Too small to read in the list's thumbnails, where the title sits beside it anyway.
                if proxy.size.width >= 50 {
                    Text(title)
                        .font(.system(size: 6 * mm, weight: .bold))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .lineLimit(3)
                        .minimumScaleFactor(0.6)
                        .frame(width: 40 * mm, height: 34 * mm)
                        .position(x: 28.5 * mm, y: 34.25 * mm)
                }
                Path { path in
                    path.move(to: CGPoint(x: 25.5 * mm, y: 57.2 * mm))
                    path.addLine(to: CGPoint(x: 31.5 * mm, y: 57.2 * mm))
                    path.addLine(to: CGPoint(x: 28.5 * mm, y: 60.7 * mm))
                    path.closeSubpath()
                }
                .fill(.background.opacity(0.3))
            }
        }
        .aspectRatio(57 / 65.5, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

/// A Game Boy Advance Game Pak from the front, 57 by 34 mm, after photographs of one: ears wider than
/// the body along the top, the arched finger grip, the app's name pressed in where GAME BOY ADVANCE
/// is on the cartridge, the wide framed label, the arrow pointing into the slot, and the recessed lip
/// at the foot. Drawn in millimeters.
private struct AdvanceCartridgeIcon: View {
    let title: String

    /// The charcoal of a standard Game Pak, dark enough to tell from an original Game Boy one.
    private static let shell = dynamic(light: 0x5A5A60, dark: 0x6E6E76)
    private static let label = dynamic(light: 0xECECEE, dark: 0x33333A)

    private static func dynamic(light: UInt32, dark: UInt32) -> Color {
        Color(uiColor: UIColor { UIColor(rgb888: $0.userInterfaceStyle == .dark ? dark : light) })
    }

    var body: some View {
        GeometryReader { proxy in
            let mm = proxy.size.width / 57
            let point = { (x: Double, y: Double) in CGPoint(x: x * mm, y: y * mm) }
            let rect = { (x: Double, y: Double, width: Double, height: Double) -> CGRect in
                CGRect(x: x * mm, y: y * mm, width: width * mm, height: height * mm)
            }
            ZStack {
                UnevenRoundedRectangle(bottomLeadingRadius: 0.6 * mm, bottomTrailingRadius: 0.6 * mm)
                    .path(in: rect(2.4, 32, 52.2, 2))
                    .fill(Self.shell.opacity(0.7))
                AdvanceCartridgeShape()
                    .fill(Self.shell)
                Path { path in
                    path.move(to: point(8.5, 4.4))
                    path.addQuadCurve(to: point(48.5, 4.4), control: point(28.5, -2.6))
                    path.addQuadCurve(to: point(8.5, 4.4), control: point(28.5, -0.4))
                }
                .fill(.black.opacity(0.38))
                PlaqueLettering(mm: mm * 0.75)
                    .position(point(28.5, 4.4))
                RoundedRectangle(cornerRadius: 1.4 * mm, style: .continuous)
                    .path(in: rect(6.7, 6.6, 43.6, 22))
                    .fill(.background.opacity(0.35))
                RoundedRectangle(cornerRadius: 0.9 * mm, style: .continuous)
                    .path(in: rect(7.5, 7.4, 42, 20.4))
                    .fill(Self.label)
                // Too small to read in the list's thumbnails, where the title sits beside it anyway.
                if proxy.size.width >= 50 {
                    Text(title)
                        .font(.system(size: 6 * mm, weight: .bold))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .minimumScaleFactor(0.6)
                        .frame(width: 38 * mm, height: 18 * mm)
                        .position(point(28.5, 17.6))
                }
                Path { path in
                    path.move(to: point(23.5, 29.4))
                    path.addLine(to: point(33.5, 29.4))
                    path.addLine(to: point(28.5, 31.4))
                    path.closeSubpath()
                }
                .fill(.background.opacity(0.35))
            }
        }
        .aspectRatio(57 / 34, contentMode: .fit)
        .accessibilityHidden(true)
    }
}

/// The Game Pak's outline above its lip: the top rises a little over the grip, and the ears end in a
/// step where the body narrows.
private struct AdvanceCartridgeShape: Shape {
    func path(in rect: CGRect) -> Path {
        let mm = rect.width / 57
        let point = { (x: Double, y: Double) in CGPoint(x: rect.minX + x * mm, y: rect.minY + y * mm) }
        var path = Path()
        path.move(to: point(2, 0.9))
        path.addLine(to: point(17, 0.9))
        path.addQuadCurve(to: point(40, 0.9), control: point(28.5, -0.9))
        path.addLine(to: point(55, 0.9))
        path.addQuadCurve(to: point(57, 2.9), control: point(57, 0.9))
        path.addLine(to: point(57, 6.2))
        path.addQuadCurve(to: point(56.2, 7), control: point(57, 7))
        path.addLine(to: point(55.8, 7))
        path.addLine(to: point(55.8, 31.2))
        path.addQuadCurve(to: point(55, 32), control: point(55.8, 32))
        path.addLine(to: point(2, 32))
        path.addQuadCurve(to: point(1.2, 31.2), control: point(1.2, 32))
        path.addLine(to: point(1.2, 7))
        path.addLine(to: point(0.8, 7))
        path.addQuadCurve(to: point(0, 6.2), control: point(0, 7))
        path.addLine(to: point(0, 2.9))
        path.addQuadCurve(to: point(2, 0.9), control: point(0, 0.9))
        path.closeSubpath()
        return path
    }
}

/// The app's name in capitals, pressed into the cartridge's plaque the way the wordmark is pressed
/// into the controller's menu button. Lit from above, each letter's top edge shades a band of the
/// recess floor, and its bottom edge catches the light in a line below.
private struct PlaqueLettering: View {
    let mm: CGFloat

    var body: some View {
        let depth = 0.25 * mm
        ZStack {
            letters
                .foregroundStyle(.background.opacity(0.3))
            letters
                .foregroundStyle(.black.opacity(0.3))
                .mask { cutout(letters, removing: letters.offset(y: depth)) }
            letters
                .offset(y: depth)
                .foregroundStyle(.white.opacity(0.2))
                .mask { cutout(letters.offset(y: depth), removing: letters) }
        }
    }

    private var letters: some View {
        Image("WordmarkPlaque")
            .renderingMode(.template)
            .resizable()
            .scaledToFit()
            .frame(width: 34 * mm, height: 5 * mm)
    }

    /// `shape` minus `removed`, as a mask.
    private func cutout(_ shape: some View, removing removed: some View) -> some View {
        ZStack {
            shape
            removed.blendMode(.destinationOut)
        }
        .compositingGroup()
    }
}

private struct CartridgeShape: Shape {
    func path(in rect: CGRect) -> Path {
        let mm = rect.width / 57
        let radius = 1.5 * mm
        let notchX = rect.minX + 51 * mm
        let notchBottom = rect.minY + 2.5 * mm
        var path = Path()
        path.move(to: CGPoint(x: rect.minX + radius, y: rect.minY))
        path.addLine(to: CGPoint(x: notchX, y: rect.minY))
        path.addLine(to: CGPoint(x: notchX, y: notchBottom))
        path.addLine(to: CGPoint(x: rect.maxX, y: notchBottom))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - radius))
        path.addQuadCurve(to: CGPoint(x: rect.maxX - radius, y: rect.maxY), control: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX + radius, y: rect.maxY))
        path.addQuadCurve(to: CGPoint(x: rect.minX, y: rect.maxY - radius), control: CGPoint(x: rect.minX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + radius))
        path.addQuadCurve(to: CGPoint(x: rect.minX + radius, y: rect.minY), control: CGPoint(x: rect.minX, y: rect.minY))
        path.closeSubpath()
        return path
    }
}
