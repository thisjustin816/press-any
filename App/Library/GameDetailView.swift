import EmulationSession
import EmulatorApplication
import EmulatorDomain
import Importing
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

struct GameDetailView: View {
    private enum FileRequest {
        case patch(Build)
        case variableMap(Build)
        case batterySave
        case replacementSave(SaveProfile)
        case anotherVersion
        case artwork

        var contentTypes: [UTType] {
            switch self {
            case .patch: UTType.patchFileTypes
            // `.i`, `.sym` and `.noi` files have no system type; the import checks the contents.
            case .variableMap: [.data]
            case .batterySave, .replacementSave: UTType.saveFileTypes
            case .anotherVersion: UTType.quickPlayFileTypes
            case .artwork: [.image]
            }
        }
    }

    /// The pages a Game with one Build and one save keeps its actions on, in place of the lists.
    private enum Page: Hashable {
        case save, versions
    }

    private struct ReviewedVersion: Identifiable {
        let id = UUID()
        let review: ImportReviewViewModel
    }

    @StateObject private var model: GameDetailViewModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var capturesPreview = CapturesSection.Preview()
    @State private var showAllCaptures = false
    @State private var newProfileName = "Main"
    @State private var showNewProfile = false
    @State private var showNewProfileOnSavePage = false
    @State private var fileRequest: FileRequest?
    @State private var showFileImporter = false
    @State private var promotion: Build?
    @State private var showMerge = false
    @State private var settingsTarget: SettingsTarget?
    @State private var showPhotoPicker = false
    @State private var showArtworkLookup = false
    @State private var photoItem: PhotosPickerItem?
    @State private var buildDetails: Build?
    @State private var cheatsBuild: Build?
    @State private var pendingReplacement: PendingReplacement?
    /// A picked save waiting in the import form, which names it and asks whether Play uses it.
    @State private var importingSave: SharedFile?
    @State private var badgeTarget: SaveProfile?
    /// Counts badge choices, since the picker has closed by the time the choice is saved.
    @State private var badgesChosen = 0
    @State private var statesProfile: SaveProfile?
    /// Chosen in Save States, and played once that has closed.
    @State private var stateToPlay: ChosenState?
    @State private var renamingProfile: SaveProfile?
    @State private var profileName = ""
    @State private var renamingBuild: Build?
    @State private var buildName = ""
    @State private var showRenameGame = false
    @State private var showGameExport = false
    @State private var gameTitle = ""
    @State private var showCollections = false
    @State private var showTags = false
    @State private var page: Page?
    /// Whether the title over the list is on screen, so the bar repeats it only once it isn't.
    @State private var showsHeader = true
    @State private var saveStateCount = 0
    /// Another version of the Game, picked on its page and waiting in Import Review.
    @State private var reviewedVersion: ReviewedVersion?

    private struct SettingsTarget: Identifiable {
        let id = UUID()
        let title: String
        let scope: SettingsScope
        let system: GameSystem
        let buildID: UUID?
    }

    let container: AppContainer
    let onPlay: (LaunchContext, LaunchStart) -> Void

    /// A profile whose save the player is moving into another Build, and the Builds that can take it.
    @State private var migratingProfile: SaveProfile?
    @State private var migrationTargets: [Build] = []
    @State private var showMigrationTargets = false
    @State private var showNoMigrationTarget = false
    @State private var migrationSummary: GBStudioMigrationSummary?
    /// A migration chosen without Plus, waiting on the Plus screen.
    @State private var pendingPlus: PendingPlusAction?
    /// Read so the Plus mark on Migrate to Build… goes once Plus is bought anywhere.
    @ObservedObject private var plus: PlusStore

    init(container: AppContainer, gameID: UUID, onPlay: @escaping (LaunchContext, LaunchStart) -> Void) {
        self.container = container
        self.onPlay = onPlay
        _plus = ObservedObject(wrappedValue: container.plus)
        _model = StateObject(wrappedValue: GameDetailViewModel(
            gameID: gameID,
            games: container.repositories.games,
            builds: container.repositories.builds,
            profiles: container.repositories.saveProfiles,
            buildOperations: container.buildOperations,
            createBlank: container.createBlankSaveProfile,
            duplicateProfile: container.duplicateSaveProfile,
            badges: container.setSaveProfileBadge,
            renames: container.renameSaveProfile,
            deletion: container.libraryDeletion,
            importSave: container.importBatterySave,
            patchCreator: container.patchCreator,
            evictImage: container.evictGeneratedImage,
            artwork: container.gameArtwork,
            variableMaps: container.attachVariableMap,
            replaceSave: container.replaceBatterySave,
            putBack: container.putBackSafetyCopy,
            exporter: container.exportFiles,
            collections: container.collections,
            tags: container.tags
        ))
    }

    var body: some View {
        withHaptics(withProfileAlerts(withAlerts(withPresentations(list))))
            .navigationTitle(model.game?.primaryTitle ?? "Game")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbarContent }
            .navigationDestination(item: $page) { page in
                // The visible destination owns the transition when another Build or save restores the lists.
                pageContent(page)
                    .onChange(of: model.showsLists) { _, showsLists in
                        if showsLists { self.page = nil }
                    }
            }
            .selectionControls(
                selection: $model.selection, available: model.selectableItems, isOffered: model.showsLists
            ) {
                model.requestSelectedDeletion()
            }
            .batchDeletionAlert(plan: $model.pendingBatchDeletion, noun: "Items", confirm: model.confirm)
            .sheet(isPresented: $showCollections) {
                GameGroupsSheet(
                    subject: model.game?.primaryTitle ?? "Game", gameIDs: [model.gameID], groups: model.collections,
                    setMembership: { try model.setMembership(in: $0, $1.isMember) },
                    create: { try model.createCollection(named: $0) }
                )
            }
            .sheet(isPresented: $showTags) {
                GameTagsSheet(subject: model.game?.primaryTitle ?? "Game", gameIDs: [model.gameID], tags: model.tags) {
                    try model.setTag($0, $2)
                }
            }
            .task { model.reload() }
            .onReceive(NotificationCenter.default.publisher(for: .libraryDidChange)) { _ in model.reload() }
    }

    // The screen is split into pieces the compiler type-checks one at a time; as one expression
    // it does not type-check in reasonable time.
    private var list: some View {
        List(selection: model.selection.isSelecting ? $model.selection.ids : nil) {
            if model.selection.isSelecting {
                buildsSection
                profilesSection
            } else {
                headerSection
                if model.showsLists {
                    buildsSection
                    profilesSection
                }
                CapturesSection(preview: capturesPreview) { showAllCaptures = true }
                if !model.showsLists { pagesSection }
                detailsSection
            }
        }
        .scrollOverflowCue()
        .task(id: model.gameID) { capturesPreview = await CapturesSection.load(container: container, gameID: model.gameID) }
        .onReceive(NotificationCenter.default.publisher(for: .libraryDidChange)) { _ in
            Task { capturesPreview = await CapturesSection.load(container: container, gameID: model.gameID) }
        }
    }

    private var headerSection: some View {
        Section {
            header
                .onAppear { showsHeader = true }
                .onDisappear { showsHeader = false }
            playButton
        }
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 16, trailing: 0))
    }

    private var header: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
            : AnyLayout(HStackLayout(spacing: 16))
        return layout {
            GameArtworkView(url: model.game.flatMap { container.artworkURL(for: $0) }, system: system, title: model.game?.primaryTitle ?? "")
                .frame(width: 112, height: 112)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(model.game?.primaryTitle ?? "")
                    .font(.title2.bold())
                Text(system.displayName)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Text(playedSummary)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("game.header")
        }
    }

    private var system: GameSystem { model.preferredBuild?.system ?? .gameBoy }

    private var playedSummary: String {
        guard let statistics = model.statistics, statistics.hasBeenPlayed else { return PlayStatisticsDisplay.played(nil) }
        return "\(PlayStatisticsDisplay.played(statistics.lastPlayedAt, hasBeenPlayed: true)) · "
            + BuildPlaytime.formatted(statistics.totalPlaytimeSeconds, style: .short)
    }

    private var playButton: some View {
        Button {
            launch(build: model.preferredBuild)
        } label: {
            VStack(spacing: 2) {
                Label("Play", systemImage: "play.fill")
                    .labelStyle(.titleAndIcon)
                // With one Build and one save there's nothing to tell apart.
                if model.showsLists, let summary = model.playSummary {
                    Text(summary)
                        .font(.caption)
                        .opacity(0.85)
                }
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .tint(Color(uiColor: AppBrand.Colors.button))
        .accessibilityIdentifier("game.play")
        .disabled(model.preferredBuild == nil)
        .contextMenu {
            Button("Start Over", systemImage: "arrow.counterclockwise") {
                launch(build: model.preferredBuild, start: .startOver)
            }
        }
    }

    /// The two rows of a Game with one Build and one save.
    private var pagesSection: some View {
        Section {
            pageRow("Save", systemImage: "square.and.arrow.down", value: model.playedSave?.lastPlayedAt.map(Self.savedAt)) {
                page = .save
            }
            .accessibilityIdentifier("game.save")
            pageRow("Versions and Patches", systemImage: "square.stack.3d.up") { page = .versions }
                .accessibilityIdentifier("game.versions")
        }
    }

    /// What a Game has beyond its Builds and saves, only when it has some.
    @ViewBuilder
    private var detailsSection: some View {
        let tags = model.game?.tags ?? []
        let baseGames = Array(Set(model.builds.compactMap { $0.baseGameReference?.title })).sorted()
        if !tags.isEmpty || !baseGames.isEmpty || model.game?.lineage != nil {
            Section {
                if !tags.isEmpty {
                    Button { showTags = true } label: {
                        LabeledContent("Tags", value: tags.formatted(.list(type: .and, width: .narrow)))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Changes the Game’s tags")
                    .accessibilityIdentifier("game.tagList")
                }
                if !baseGames.isEmpty {
                    LabeledContent("Base Game", value: baseGames.formatted(.list(type: .and, width: .narrow)))
                }
                if let lineage = model.game?.lineage {
                    LabeledContent("Split From", value: lineage.sourceTitle)
                }
            }
        }
    }

    /// "Yesterday at 9:14 PM", or a date once it isn't recent.
    private static func savedAt(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        formatter.doesRelativeDateFormatting = true
        return formatter.string(from: date)
    }

    /// A row that opens a page or a sheet.
    private func pageRow(
        _ title: String, systemImage: String, value: String? = nil, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                SettingRowLayout {
                    Label { Text(title).foregroundStyle(Color.primary) } icon: { Image(systemName: systemImage) }
                } value: {
                    if let value { Text(value).foregroundStyle(Color.secondary) }
                }
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
        }
    }

    // MARK: - Pages

    @ViewBuilder
    private func pageContent(_ page: Page) -> some View {
        switch page {
        case .save: savePage
        case .versions: versionsPage
        }
    }

    private var savePage: some View {
        let profile = model.playedSave
        return List {
            if let profile {
                Section {
                    pageRow("Save States", systemImage: "square.stack", value: saveStateCount.formatted()) {
                        statesProfile = profile
                    }
                    if profile.persistentSaveAssetID != nil {
                        Button { model.exportSave(of: profile) } label: { actionLabel("Export Save", systemImage: "square.and.arrow.up") }
                    }
                    Button { request(.replacementSave(profile)) } label: { actionLabel("Replace from File…", systemImage: "doc") }
                }
                let copies = model.keptCopies(of: profile)
                if !copies.isEmpty {
                    Section("Kept Copies") { ForEach(copies) { profileRow($0) } }
                }
            }
            Section {
                Button("New Save…") { askForNewSave() }
                Button("Import Save File…") { request(.batterySave) }
            } header: {
                Text(profile == nil ? "Add a Save" : "Another Save")
            } footer: {
                Text(profile == nil
                     ? "Play makes a save by itself."
                     : "A second save starts the game fresh and leaves this one alone.")
            }
        }
        .scrollOverflowCue()
        .navigationTitle("Save")
        .alert("New Save Profile", isPresented: $showNewProfileOnSavePage) { newProfileActions }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let profile {
                Menu {
                    Button("Rename…", systemImage: "pencil") { rename(profile) }
                    Button("Badge…", systemImage: "face.smiling") { badgeTarget = profile }
                    Button("Duplicate", systemImage: "plus.square.on.square") { model.duplicate(profile) }
                    Divider()
                    Button("Delete Save Profile", systemImage: "trash", role: .destructive) { model.requestDeletion(of: profile) }
                } label: {
                    Label("More", systemImage: "ellipsis")
                }
                .accessibilityIdentifier("save.moreMenu")
            }
        }
        .onAppear(perform: countSaveStates)
        // Again after the states' sheet, which can delete some.
        .onChange(of: statesProfile?.id) { countSaveStates() }
    }

    @ViewBuilder
    private var versionsPage: some View {
        if let build = model.preferredBuild {
            List {
                Section {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(build.displayName)
                            Text(versionDetail(build))
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        .accessibilityElement(children: .combine)
                        Spacer()
                        moreMenu(for: build)
                    }
                }
                Section {
                    Button("Apply Patch…", systemImage: "plus") { request(.patch(build)) }
                    Button("Import Another Version…", systemImage: "doc") { request(.anotherVersion) }
                } footer: {
                    Text("A patch makes a new version and keeps the original.")
                }
                Section {
                    pageRow("ROM Details", systemImage: "info.circle") { buildDetails = build }
                    Button { model.exportROM(of: build) } label: { actionLabel("Export ROM…", systemImage: "square.and.arrow.up") }
                }
            }
            .scrollOverflowCue()
            .navigationTitle("Versions and Patches")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private func actionLabel(_ title: String, systemImage: String) -> some View {
        Label { Text(title).foregroundStyle(Color.primary) } icon: { Image(systemName: systemImage) }
    }

    private func versionDetail(_ build: Build) -> String {
        let size = (try? container.repositories.assets.fetchAsset(id: build.imageAssetID))
            .map { GBROMHeader.sizeDescription(Int($0.byteLength)) }
        let version = build.versionString.map { $0.first?.isNumber == true ? "v\($0)" : $0 }
        return [version == build.displayName ? nil : version, size].compactMap(\.self).joined(separator: " · ")
    }

    private func countSaveStates() {
        saveStateCount = model.playedSave.flatMap {
            try? container.repositories.saveStates.fetchSaveStates(saveProfileID: $0.id).count
        } ?? 0
    }

    private func askForNewSave() {
        newProfileName = "New Save"
        // The pushed Save page must present its own alert while the Game page is hidden.
        if page == .save {
            showNewProfileOnSavePage = true
        } else {
            showNewProfile = true
        }
    }

    @ViewBuilder
    private var newProfileActions: some View {
        TextField("Name", text: $newProfileName)
        Button("Create") { model.createBlankProfile(name: newProfileName) }
        Button("Cancel", role: .cancel) {}
    }

    private func rename(_ profile: SaveProfile) {
        profileName = profile.displayName
        renamingProfile = profile
    }

    // MARK: - Lists

    private var buildsSection: some View {
        Section("Builds") {
            ForEach(model.listedBuilds) { build in
                buildRow(build).tag(LibraryDeletionTarget(kind: .build, id: build.id))
            }
        }
    }

    private var profilesSection: some View {
        Section {
            ForEach(model.savesWithPlayedFirst) { profile in
                profileRow(profile).tag(LibraryDeletionTarget(kind: .saveProfile, id: profile.id))
                // A save's safety copies sit under it, folded away, so they don't crowd the list.
                let copies = model.keptCopies(of: profile)
                if !copies.isEmpty {
                    DisclosureGroup {
                        ForEach(copies) { copy in
                            profileRow(copy).tag(LibraryDeletionTarget(kind: .saveProfile, id: copy.id))
                        }
                    } label: {
                        Text(copies.count == 1 ? "1 Kept Copy" : "\(copies.count) Kept Copies")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            if !model.selection.isSelecting {
                Menu {
                    Button("New Save…", systemImage: "plus") { askForNewSave() }
                    Button("Import Save File…", systemImage: "square.and.arrow.down") { request(.batterySave) }
                } label: {
                    Label("Add a Save…", systemImage: "plus.circle")
                }
                .accessibilityIdentifier("game.addSave")
            }
        } header: {
            Text("Save Profiles")
        } footer: {
            Text("Play starts the Build and save marked Plays.")
        }
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        // The title is over the list, so the bar shows it only once that has scrolled away.
        ToolbarItem(placement: .principal) {
            let isShown = !showsHeader || model.selection.isSelecting
            Text(model.game?.primaryTitle ?? "")
                .font(.headline)
                .lineLimit(1)
                .opacity(isShown ? 1 : 0)
                .accessibilityHidden(!isShown)
        }
        ToolbarItem(placement: .topBarTrailing) {
            if !model.selection.isSelecting {
                let isFavorite = model.game?.isFavorite ?? false
                Button {
                    model.setFavorite(!isFavorite)
                } label: {
                    Label(isFavorite ? "Remove from Favorites" : "Add to Favorites", systemImage: isFavorite ? "star.fill" : "star")
                }
                .accessibilityIdentifier("game.favorite")
            }
        }
        ToolbarItem(placement: .topBarTrailing) {
            if !model.selection.isSelecting {
                Menu {
                    Button {
                        settingsTarget = SettingsTarget(
                            title: "Game Settings",
                            scope: .game(model.gameID),
                            system: model.preferredBuild?.system ?? .gameBoy,
                            buildID: nil
                        )
                    } label: {
                        Label("Game Settings", systemImage: "gearshape")
                    }
                    Button("Rename Game…", systemImage: "pencil") {
                        gameTitle = model.game?.primaryTitle ?? ""
                        showRenameGame = true
                    }
                    Button("Collections…", systemImage: "folder") { showCollections = true }
                        .accessibilityIdentifier("game.collections")
                    Button("Tags…", systemImage: "tag") { showTags = true }
                        .accessibilityIdentifier("game.tags")
                    artworkMenu
                    Button("Export Game…", systemImage: "square.and.arrow.up") {
                        showGameExport = true
                    }
                    Button {
                        showMerge = true
                    } label: {
                        Label("Merge Into Another Game…", systemImage: "arrow.triangle.merge")
                    }
                    .disabled(model.otherGames.isEmpty)
                    Divider()
                    Button(role: .destructive) {
                        model.requestGameDeletion()
                    } label: {
                        Label("Delete Game", systemImage: "trash")
                    }
                } label: {
                    Label("More", systemImage: "ellipsis")
                }
                .accessibilityIdentifier("game.moreMenu")
            }
        }
    }

    private var artworkMenu: some View {
        Menu {
            Button {
                showArtworkLookup = true
            } label: {
                Label("Check for New Artwork", systemImage: "arrow.clockwise")
            }
            Button {
                showPhotoPicker = true
            } label: {
                Label("From Photos…", systemImage: "photo")
            }
            Button {
                request(.artwork)
            } label: {
                Label("From Files…", systemImage: "folder")
            }
            if model.game?.artworkAssetID != nil {
                Button(role: .destructive) {
                    model.removeArtwork()
                } label: {
                    Label("Remove Artwork", systemImage: "trash")
                }
            }
        } label: {
            Label("Artwork", systemImage: "photo.on.rectangle")
        }
    }

    private func withPresentations(_ content: some View) -> some View {
        content
            .sheet(isPresented: $showArtworkLookup) {
                ArtworkReviewView(gameID: model.gameID, container: container)
            }
            .sheet(isPresented: $showGameExport) {
                LibraryBackupView(container: container, gameID: model.gameID)
            }
            .plusSheet(for: $pendingPlus)
            .sheet(isPresented: $showAllCaptures) {
                CapturesView(container: container, gameID: model.gameID)
            }
            .photosPicker(isPresented: $showPhotoPicker, selection: $photoItem, matching: .images)
            .onChange(of: photoItem) { _, item in
                guard let item else { return }
                photoItem = nil
                Task { await loadArtwork(item) }
            }
            .onChange(of: model.gameRemoved) { _, removed in
                if removed { dismiss() }
            }
            .fileImporter(
                isPresented: $showFileImporter,
                allowedContentTypes: fileRequest?.contentTypes ?? [],
                allowsMultipleSelection: { if case .patch = fileRequest { true } else { false } }()
            ) { result in
                handleFiles(result)
            }
            .sheet(item: $settingsTarget) { target in
                ScopedSettingsView(
                    title: target.title,
                    scope: target.scope,
                    system: target.system,
                    gameID: model.gameID,
                    buildID: target.buildID,
                    store: container.repositories.settings,
                    plus: container.plus,
                    marksGameBoyColorOnly: container.marksGameBoyColorOnly(gameID: model.gameID, buildID: target.buildID),
                    hasCamera: container.hasCameraCartridge(gameID: model.gameID, buildID: target.buildID),
                    gameplayHardware: container.hardware
                )
            }
            .sheet(item: $importingSave) { file in
                SharedSaveView(file: file, container: container, fixedGameID: model.gameID) {
                    importingSave = nil
                    model.discardStagedSave(file)
                }
            }
            .sheet(item: $reviewedVersion) { version in
                ImportReviewView(model: version.review, onImported: { _ in
                    NotificationCenter.default.post(name: .libraryDidChange, object: nil)
                }, onCancel: {})
            }
            .sheet(item: $buildDetails) { build in
                BuildDetailView(build: build, container: container)
            }
            .sheet(item: $cheatsBuild) { build in
                CheatListView(buildID: build.id, container: container)
            }
            .sheet(item: $statesProfile, onDismiss: playChosenState) { profile in
                SaveStatesView(profile: profile, container: container) { chosen in
                    stateToPlay = chosen
                    statesProfile = nil
                }
            }
            .sheet(isPresented: $showMerge) {
                MergeGameSheet(
                    source: model.game,
                    profiles: model.saveProfiles,
                    targets: model.otherGames,
                    suggest: { model.suggestedCarryOver(mergingInto: $0) }
                ) { target, mode, carryOver in
                    model.merge(into: target, mode: mode, carryOver: carryOver)
                }
            }
            .sheet(item: $promotion) { build in
                PromoteBuildSheet(
                    build: build,
                    sourceHasArtwork: model.game?.artworkAssetID != nil,
                    profiles: model.saveProfiles,
                    suggested: model.suggestedCarryOver(promoting: build)
                ) { title, mode, carryOver in
                    model.promote(build, title: title, mode: mode, carryOver: carryOver)
                }
            }
    }

    private func withHaptics(_ content: some View) -> some View {
        content
            .uiHaptic(.selection, trigger: model.selection.ids)
            // A favorite toggling, not the first value arriving when the Game loads.
            .uiHaptic(.selection, trigger: model.game?.isFavorite) { old, _ in old != nil }
            .uiHaptic(.selection, trigger: badgesChosen)
            .errorHaptic(isShowing: model.errorMessage != nil)
    }

    private func withProfileAlerts(_ content: some View) -> some View {
        content
            .confirmationDialog(
                "Export Save",
                isPresented: Binding(
                    get: { model.saveExportChoice != nil },
                    set: { if !$0 { model.saveExportChoice = nil } }
                ),
                titleVisibility: .visible,
                presenting: model.saveExportChoice
            ) { choice in
                ForEach(choice.entries) { entry in
                    Button(entry.title) { model.exportSave(of: choice.profile, size: entry.size) }
                }
            } message: { _ in
                Text("The original keeps the plain name. Another size has its size in its name: a smaller file keeps all of the save, and a larger one is padded with empty space. Pick the size your cartridge or tool expects.")
            }
            .sheet(item: $model.romExport) { ROMExportView(model: $0) }
            .sheet(item: $model.sharedExport) { ExportedFileSheet(file: $0.file) }
            .sheet(item: $badgeTarget) { profile in
                BadgePickerSheet(profile: profile) {
                    model.setBadge($0 ?? "", of: profile)
                    badgesChosen += 1
                }
            }
            .alert(deletionTitle, isPresented: Binding(
                get: { model.pendingDeletion != nil },
                set: { if !$0 { model.pendingDeletion = nil } }
            ), presenting: model.pendingDeletion) { plan in
                Button("Delete", role: .destructive) { model.confirm(plan) }
                Button("Cancel", role: .cancel) {}
            } message: { plan in
                Text(model.deletionMessage(for: plan))
            }
            .alert("Replace This Save?", isPresented: Binding(
                get: { pendingReplacement != nil },
                set: { if !$0 { pendingReplacement = nil } }
            ), presenting: pendingReplacement) { pending in
                Button("Replace", role: .destructive) { model.replaceSave(of: pending.profile, from: pending.url) }
                Button("Cancel", role: .cancel) {}
            } message: { pending in
                Text("\(pending.url.lastPathComponent) replaces the save in \(pending.profile.displayName). Its current save is copied to “\(pending.profile.displayName) before import” first.")
            }
    }

    private func withAlerts(_ content: some View) -> some View {
        content
            .alert("Rename Game", isPresented: $showRenameGame) {
                TextField("Game Title", text: $gameTitle)
                Button("Rename") { model.renameGame(to: gameTitle) }
                Button("Cancel", role: .cancel) {}
            }
            .alert("Rename Build", isPresented: Binding(
                get: { renamingBuild != nil },
                set: { if !$0 { renamingBuild = nil } }
            ), presenting: renamingBuild) { build in
                TextField("Build Name", text: $buildName)
                Button("Rename") { model.rename(build, to: buildName) }
                Button("Cancel", role: .cancel) {}
            }
            .alert("Rename Save", isPresented: Binding(
                get: { renamingProfile != nil },
                set: { if !$0 { renamingProfile = nil } }
            ), presenting: renamingProfile) { profile in
                TextField("Save Name", text: $profileName)
                Button("Rename") { model.renameProfile(profile, to: profileName) }
                Button("Cancel", role: .cancel) {}
            }
            .alert("New Save Profile", isPresented: $showNewProfile) { newProfileActions }
            .alert("Different Base ROM", isPresented: Binding(
                get: { model.baseMismatch != nil },
                set: { if !$0 { model.baseMismatch = nil } }
            ), presenting: model.baseMismatch) { pending in
                Button("Apply Anyway") {
                    model.baseMismatch = nil
                    model.applyPatches(pending.urls, to: pending.build, ignoringBaseMismatch: true)
                }
                Button("Cancel", role: .cancel) { model.baseMismatch = nil }
            } message: { pending in
                Text("This patch was made for a different ROM than \(pending.build.displayName).\n\n\(pending.details)\n\nApplying it anyway may produce a Build that doesn’t work. The original ROM and patch are kept either way.")
            }
            .confirmationDialog("Migrate to which Build?", isPresented: $showMigrationTargets, titleVisibility: .visible) {
                ForEach(migrationTargets) { build in
                    Button(build.displayName) {
                        if let profile = migratingProfile { migrate(profile, into: build) }
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Your saved variables move into a new Save Profile for that Build, matched by name. This save isn’t changed.")
            }
            .alert("No Build Can Take This Save", isPresented: $showNoMigrationTarget) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("None of this Game’s other Builds can take this save right now. Migrating needs a variables file (game_globals.i) on the Build that saved it and on the receiving Build. A Build that can already read the save, or that already has a migrated copy of it, isn’t offered. Attach a variables file from a Build’s menu under ROM and Patches.")
            }
            .alert(migrationSummary?.title ?? "", isPresented: Binding(
                get: { migrationSummary != nil }, set: { if !$0 { migrationSummary = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(migrationSummary?.message ?? "")
            }
            .alert(model.errorMessage == nil ? "Done" : "Game Error", isPresented: Binding(
                get: { model.errorMessage != nil || model.infoMessage != nil },
                set: { if !$0 { model.clearMessages() } }
            )) {
                Button("OK", role: .cancel) { model.clearMessages() }
            } message: {
                Text(model.errorMessage ?? model.infoMessage ?? "")
            }
    }

    private var deletionTitle: String {
        switch model.pendingDeletion?.kind {
        case .game: "Delete This Game?"
        case .build: "Delete This Build?"
        case .saveProfile, nil: "Delete This Save Profile?"
        case .saveState: "Delete This Save State?"
        case .capture: "Delete This Print?"
        }
    }

    @ViewBuilder
    private func buildRow(_ build: Build) -> some View {
        if model.selection.isSelecting {
            buildLabel(build)
        } else {
            HStack {
                Button { launch(build: build) } label: { buildLabel(build).contentShape(Rectangle()) }
                    .buttonStyle(.plain)
                    .accessibilityHint("Plays this Build")
                moreMenu(for: build)
            }
            .swipeActions(edge: .trailing) { SwipeDeleteButton { model.requestDeletion(of: build) } }
            .contextMenu { buildMenu(build) }
        }
    }

    private func moreMenu(for build: Build) -> some View {
        Menu {
            buildMenu(build)
        } label: {
            moreIcon
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityLabel("More for \(build.displayName)")
        .accessibilityIdentifier("build.moreMenu")
    }

    private var moreIcon: some View {
        Image(systemName: "ellipsis").foregroundStyle(Color.accentColor)
    }

    /// A name with a Plays mark on what Play starts, the mark under it at the accessibility sizes.
    private func markedName(_ name: String, isPlayed: Bool) -> some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 3))
            : AnyLayout(HStackLayout(spacing: 8))
        return layout {
            Text(name)
            if isPlayed {
                Text("Plays")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Color.accentColor)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(.quaternary, in: Capsule())
                    .accessibilityLabel("Play starts this")
            }
        }
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
    }

    private func buildLabel(_ build: Build) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            markedName(build.displayName, isPlayed: model.preferredBuild?.id == build.id)
            if build.sourceKind == .patchRecipe, let parent = model.buildName(id: build.parentBuildID) {
                note("Patched from \(parent)")
            }
            if build.isBase { note("Clean ROM for patches") }
            // Names alone can't tell these Builds apart.
            if model.builds.contains(where: {
                $0.id != build.id && $0.displayName.caseInsensitiveCompare(build.displayName) == .orderedSame
            }) {
                note("Added \(build.createdAt.formatted(date: .abbreviated, time: .shortened))")
            }
            if let save = model.profileName(id: build.preferredSaveProfileID) { note("With its own save, \(save)") }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func buildMenu(_ build: Build) -> some View {
        Section {
            Button("Play", systemImage: "play.fill") { launch(build: build) }
            Menu {
                Button("Start Over", systemImage: "arrow.counterclockwise") { launch(build: build, start: .startOver) }
                if !model.saveProfiles.isEmpty {
                    Menu {
                        ForEach(model.listedSaveProfiles) { profile in
                            Button(profile.title) { launch(build: build, profile: profile) }
                        }
                    } label: {
                        Label("Play with Save", systemImage: "play.circle")
                    }
                }
            } label: {
                Label("Play Options", systemImage: "play.circle")
            }
        }
        Section {
            Button("Build Info", systemImage: "info.circle") { buildDetails = build }
            Button("Cheats", systemImage: "wand.and.stars") { cheatsBuild = build }
            Menu {
                Button("Set as Preferred Build", systemImage: "star") { model.setPreferredBuild(build) }
                    .disabled(model.preferredBuild?.id == build.id)
                preferredSaveMenu(build)
                if build.sourceKind != .patchRecipe {
                    Button(build.isBase ? "Unmark as Base Build" : "Mark as Base Build", systemImage: "square.stack.3d.down.right") {
                        model.setBase(build, isBase: !build.isBase)
                    }
                }
                Button("Build Settings", systemImage: "gearshape") {
                    settingsTarget = SettingsTarget(
                        title: "\(build.displayName) Settings",
                        scope: .build(build.id),
                        system: build.system,
                        buildID: build.id
                    )
                }
            } label: {
                Label("Build Preferences", systemImage: "slider.horizontal.3")
            }
            Menu {
                Button("Apply Patch…", systemImage: "bandage") { request(.patch(build)) }
                Button("Attach Variable Map…", systemImage: "list.bullet.rectangle") { request(.variableMap(build)) }
                Button("Export ROM", systemImage: "square.and.arrow.up") { model.exportROM(of: build) }
                if build.sourceKind == .patchRecipe {
                    Button("Remove Generated Image", systemImage: "xmark.bin") { model.removeGeneratedImage(of: build) }
                }
            } label: {
                Label("ROM and Patches", systemImage: "doc.badge.gearshape")
            }
            Menu {
                Button("Rename Build…", systemImage: "pencil") {
                    buildName = build.displayName
                    renamingBuild = build
                }
                Button("Make Separate Game…", systemImage: "rectangle.portrait.and.arrow.right") { promotion = build }
            } label: {
                Label("Organize", systemImage: "folder")
            }
        }
        Section {
            Button(role: .destructive) { model.requestDeletion(of: build) } label: { Label("Delete Build", systemImage: "trash") }
        }
    }

    /// Which save this Build plays: the Game's preferred save, or one of its own.
    private func preferredSaveMenu(_ build: Build) -> some View {
        Menu {
            Button {
                model.setDefaultProfile(nil, for: build)
            } label: {
                let title = "Game's Preferred Save" + (model.defaultSaveProfile.map { " (\($0.title))" } ?? "")
                if build.preferredSaveProfileID == nil {
                    Label(title, systemImage: "checkmark")
                } else {
                    Text(title)
                }
            }
            ForEach(model.listedSaveProfiles) { profile in
                Button {
                    model.setDefaultProfile(profile, for: build)
                } label: {
                    if build.preferredSaveProfileID == profile.id {
                        Label(profile.title, systemImage: "checkmark")
                    } else {
                        Text(profile.title)
                    }
                }
            }
        } label: {
            Label("Preferred Save", systemImage: "externaldrive")
        }
    }

    private func profileRow(_ profile: SaveProfile) -> some View {
        profileContent(profile)
            .swipeActions(edge: .trailing) { SwipeDeleteButton { model.requestDeletion(of: profile) } }
    }

    @ViewBuilder
    private func profileContent(_ profile: SaveProfile) -> some View {
        if model.selection.isSelecting {
            profileLabel(profile)
        } else {
            // A save has no single obvious action, so a tap opens the menu a touch and hold would.
            Menu {
                profileMenu(profile)
            } label: {
                profileLabel(profile)
                    .contentShape(Rectangle())
            }
            .tint(.primary)
        }
    }

    /// The Build that saved it and when it was played, or that it has no save yet, and the date it was
    /// made when nothing else tells it apart.
    private func profileDetail(_ profile: SaveProfile) -> String {
        var parts: [String] = []
        if profile.persistentSaveAssetID != nil {
            if model.builds.count > 1, let name = model.buildName(id: profile.saveWrittenByBuildID) { parts.append(name) }
        } else {
            parts.append(profile.pendingMigrationFromProfileID == nil ? "No save yet" : "Waiting for its first save")
        }
        let sharesItsName = model.saveProfiles.contains {
            $0.id != profile.id && $0.displayName.caseInsensitiveCompare(profile.displayName) == .orderedSame
        }
        if let played = profile.lastPlayedAt { parts.append(PlayStatisticsDisplay.lastPlayed(played)) }
        if sharesItsName {
            parts.append("Created \(profile.createdAt.formatted(date: .abbreviated, time: .shortened))")
        } else if profile.lastPlayedAt == nil {
            parts.append("Created \(profile.createdAt.formatted(date: .abbreviated, time: .omitted))")
        }
        return parts.joined(separator: " · ")
    }

    private func profileLabel(_ profile: SaveProfile) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                markedName(profile.title, isPlayed: model.playedSave?.id == profile.id)
                note(profileDetail(profile))
                if let builds = model.otherBuilds(playing: profile) { note("Plays with \(builds)") }
                // A copy brought from another Game by a promote or merge has its original there.
                if let parent = model.profileName(id: profile.migratedFromProfileID) {
                    note("Migrated from \(parent)")
                } else if let parent = model.profileName(id: profile.pendingMigrationFromProfileID) {
                    note("Will carry over progress from \(parent)")
                } else if let parent = model.profileName(id: profile.copiedFromProfileID) {
                    note("Copied from \(parent)")
                }
            }
            .multilineTextAlignment(.leading)
            Spacer()
            if !model.selection.isSelecting {
                moreIcon.accessibilityHidden(true)
            }
        }
    }

    @ViewBuilder
    private func profileMenu(_ profile: SaveProfile) -> some View {
        Button("Play with This Save", systemImage: "play.fill") { launch(build: model.preferredBuild, profile: profile) }
        if profile.safetyCopyKind != nil, profile.persistentSaveAssetID != nil,
           let source = model.profileName(id: profile.copiedFromProfileID) {
            Button("Put Back into \(source)", systemImage: "arrow.uturn.backward") { model.putBack(profile) }
        }
        Section {
            Button("Save States", systemImage: "square.stack") { statesProfile = profile }
            Button("Set as Preferred Save", systemImage: "star") { model.setPreferredSave(profile) }
                .disabled(model.defaultSaveProfile?.id == profile.id)
            Button("Rename…", systemImage: "pencil") { rename(profile) }
            Button("Badge…", systemImage: "face.smiling") { badgeTarget = profile }
            if profile.persistentSaveAssetID != nil, model.builds.count > 1 {
                if (try? container.migrateGBStudioSave.isMigrationCandidate(profile)) == true {
                    Button(plus.gate.label("Migrate to Build…", needsPlus: true), systemImage: "arrow.triangle.merge") {
                        chooseMigrationTarget(for: profile)
                    }
                }
            }
            Button("Duplicate", systemImage: "plus.square.on.square") {
                model.duplicate(profile)
            }
        }
        Section {
            Button("Replace from File…", systemImage: "square.and.arrow.down") { request(.replacementSave(profile)) }
            if profile.persistentSaveAssetID != nil {
                Button("Export Save", systemImage: "square.and.arrow.up") { model.exportSave(of: profile) }
            }
        }
        Button(role: .destructive) { model.requestDeletion(of: profile) } label: { Label("Delete Save Profile", systemImage: "trash") }
    }

    /// Lists the Builds that can take this profile's GB Studio save, or says why none can. Migrating
    /// is Plus, so the list waits for it; why no Build can take the save is said either way.
    private func chooseMigrationTarget(for profile: SaveProfile) {
        let targets = (try? container.migrateGBStudioSave.targets(for: profile)) ?? []
        guard !targets.isEmpty else {
            showNoMigrationTarget = true
            return
        }
        pendingPlus = plus.gated(.saveMigration) {
            migratingProfile = profile
            migrationTargets = targets
            showMigrationTargets = true
        }
    }

    private func migrate(_ profile: SaveProfile, into build: Build) {
        do {
            let context = LaunchContext(gameID: build.gameID, buildID: build.id, saveProfileID: profile.id)
            let start = try container.migrateGBStudioSave.begin(context)
            migrationSummary = (start.outcome ?? .waitingForFirstSave).summary
            model.reload()
        } catch {
            migrationSummary = GBStudioMigrationSummary(title: "Couldn’t Migrate", message: error.localizedDescription)
        }
    }

    private func request(_ request: FileRequest) {
        fileRequest = request
        showFileImporter = true
    }

    private func handleFiles(_ result: Result<[URL], Error>) {
        defer { fileRequest = nil }
        guard case .success(let urls) = result, !urls.isEmpty else { return }
        switch fileRequest {
        case .patch(let build):
            model.applyPatches(urls, to: build)
        case .variableMap(let build):
            if let url = urls.first { model.attachVariableMap(from: url, to: build) }
        case .batterySave:
            if let url = urls.first { importingSave = model.stageSave(from: url) }
        case .replacementSave(let profile):
            guard let url = urls.first else { break }
            // Replacing a blank profile loses nothing, so only a profile with a save asks first.
            if profile.persistentSaveAssetID == nil {
                model.replaceSave(of: profile, from: url)
            } else {
                pendingReplacement = PendingReplacement(profile: profile, url: url)
            }
        case .anotherVersion:
            if let url = urls.first { reviewVersion(at: url) }
        case .artwork:
            if let url = urls.first { model.setArtwork(from: url) }
        case nil:
            break
        }
    }

    /// Import Review for another version, with this Game already chosen.
    private func reviewVersion(at url: URL) {
        do {
            let coordinator = ImportCoordinator(
                analyzer: container.importAnalyzer, committer: container.importCommitter, assetStore: container.fileStore
            )
            let analysis = try coordinator.analyzeROM(at: url, targetGameID: model.gameID)
            reviewedVersion = ReviewedVersion(review: try container.importReview(of: analysis))
        } catch {
            model.report(error)
        }
    }

    private func loadArtwork(_ item: PhotosPickerItem) async {
        guard let data = try? await item.loadTransferable(type: Data.self) else { return }
        let fileExtension = item.supportedContentTypes.first?.preferredFilenameExtension ?? "jpg"
        model.setArtwork(data, fileExtension: fileExtension)
    }

    /// With the Build and Save Profile the state was made with.
    private func playChosenState() {
        guard let chosen = stateToPlay else { return }
        stateToPlay = nil
        let context = LaunchContext(
            gameID: model.gameID, buildID: chosen.state.buildID, saveProfileID: chosen.state.saveProfileID
        )
        onPlay(context, .state(chosen))
    }

    private func launch(build: Build?, profile: SaveProfile? = nil, start: LaunchStart = .resumeGames) {
        guard !model.selection.isSelecting else { return }
        do {
            onPlay(try model.launchContext(build: build, saveProfile: profile), start)
        } catch {
            model.report(error)
        }
    }
}

/// Promotes a Build to its own Game, with a review of what the new Game brings along.
private struct PromoteBuildSheet: View {
    let build: Build
    let sourceHasArtwork: Bool
    let profiles: [SaveProfile]
    let onPromote: (String, ReorganizationMode, GameCarryOver) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var mode: ReorganizationMode = .move
    @State private var carryOver: GameCarryOver

    init(
        build: Build,
        sourceHasArtwork: Bool,
        profiles: [SaveProfile],
        suggested: GameCarryOver,
        onPromote: @escaping (String, ReorganizationMode, GameCarryOver) -> Void
    ) {
        self.build = build
        self.sourceHasArtwork = sourceHasArtwork
        self.profiles = profiles
        self.onPromote = onPromote
        // A hack's own title names a Game better than its Build name, "v1.3".
        _title = State(initialValue: build.hackTitle.flatMap { $0.isEmpty ? nil : $0 } ?? build.displayName)
        _carryOver = State(initialValue: suggested)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Game Title", text: $title)
                }
                Section {
                    Picker("Build", selection: $mode) {
                        Text("Move").tag(ReorganizationMode.move)
                        Text("Copy").tag(ReorganizationMode.copy)
                    }
                    .pickerStyle(.segmented)
                } footer: {
                    Text(mode == .move
                         ? "\(build.displayName) leaves this Game, with its save states and settings."
                         : "\(build.displayName) stays here, and a copy starts the new Game.")
                }
                CarryOverSection(
                    carryOver: $carryOver,
                    artworkLabel: sourceHasArtwork ? "Copy the Artwork" : nil,
                    profiles: profiles,
                    footer: "Chosen Save Profiles are copied; the originals stay here."
                )
            }
            .scrollOverflowCue()
            .navigationTitle("Make Separate Game")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Make Game") {
                        onPromote(title, mode, carryOver)
                        dismiss()
                    }
                    .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
    }
}

/// Merges this Game into another, with a review of the Game-level things that come along.
private struct MergeGameSheet: View {
    let source: Game?
    let profiles: [SaveProfile]
    let targets: [Game]
    let suggest: (Game) -> GameCarryOver
    let onMerge: (Game, ReorganizationMode, GameCarryOver) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var mode: ReorganizationMode = .move
    @State private var target: Game?
    @State private var carryOver = GameCarryOver.nothing

    private var sourceTitle: String { source?.primaryTitle ?? "" }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Builds", selection: $mode) {
                        Text("Move").tag(ReorganizationMode.move)
                        Text("Copy").tag(ReorganizationMode.copy)
                    }
                    .pickerStyle(.segmented)
                } footer: {
                    Text(mode == .move
                         ? "\(sourceTitle)’s Builds and Save Profiles move into the Game you pick, and \(sourceTitle) is removed."
                         : "Copies of \(sourceTitle)’s Builds are added to the Game you pick. \(sourceTitle) stays as it is.")
                }

                Section("Merge Into") {
                    ForEach(targets) { game in
                        Button {
                            target = game
                            carryOver = suggest(game)
                        } label: {
                            HStack {
                                Text(game.primaryTitle)
                                    .foregroundStyle(.primary)
                                Spacer()
                                if target?.id == game.id {
                                    Image(systemName: "checkmark")
                                }
                            }
                        }
                    }
                }

                if let target {
                    if mode == .move {
                        // A move takes every profile, so only the artwork is a choice, and only
                        // when both Games have some.
                        if source?.artworkAssetID != nil, target.artworkAssetID != nil {
                            Section {
                                Toggle("Use \(sourceTitle)’s Artwork", isOn: $carryOver.artwork)
                            } header: {
                                Text("Bring Along")
                            } footer: {
                                Text("Otherwise \(target.primaryTitle) keeps its own.")
                            }
                        }
                    } else {
                        CarryOverSection(
                            carryOver: $carryOver,
                            artworkLabel: source?.artworkAssetID == nil ? nil
                                : target.artworkAssetID == nil ? "Copy the Artwork" : "Replace \(target.primaryTitle)’s Artwork",
                            profiles: profiles,
                            footer: "Chosen Save Profiles are copied; the originals stay in \(sourceTitle)."
                        )
                    }
                }
            }
            .scrollOverflowCue()
            .navigationTitle("Merge \(sourceTitle)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Merge") {
                        if let target { onMerge(target, mode, carryOver) }
                        dismiss()
                    }
                    .disabled(target == nil)
                }
            }
        }
    }
}

/// The review step's choices: the artwork, and each Save Profile.
private struct CarryOverSection: View {
    @Binding var carryOver: GameCarryOver
    /// Nil when there's no artwork to bring.
    let artworkLabel: String?
    let profiles: [SaveProfile]
    let footer: String

    var body: some View {
        if artworkLabel != nil || !profiles.isEmpty {
            Section {
                if let artworkLabel {
                    Toggle(artworkLabel, isOn: $carryOver.artwork)
                }
                ForEach(profiles) { profile in
                    Toggle(profile.title, isOn: Binding(
                        get: { carryOver.saveProfileIDs.contains(profile.id) },
                        set: { isOn in
                            if isOn {
                                carryOver.saveProfileIDs.insert(profile.id)
                            } else {
                                carryOver.saveProfileIDs.remove(profile.id)
                            }
                        }
                    ))
                }
            } header: {
                Text("Bring Along")
            } footer: {
                Text(footer)
            }
        }
    }
}

private struct PendingReplacement {
    let profile: SaveProfile
    let url: URL
}
