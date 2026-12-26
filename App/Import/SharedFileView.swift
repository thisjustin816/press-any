import EmulatorApplication
import EmulationSession
import EmulatorDomain
import SwiftUI

struct SharedFileView: View {
    let file: SharedFile
    let container: AppContainer
    /// A game is running, which Quick Play closes first.
    var quickPlayClosesGame = false
    let onFinished: () -> Void
    let onQuickPlay: (QuickPlayRequest) -> Void
    /// Called with a queued save file this one has used, so it isn't offered for import afterwards.
    var onCompanionSaveUsed: (UUID) -> Void = { _ in }

    @State private var review: ImportReviewViewModel?
    @State private var errorMessage: String?
    /// Set while the imported Build is checked for a save it could carry over, and after it is.
    @State private var checkingForMigration = false
    @State private var migrationOffer: GBStudioMigrationOffer?
    @State private var migrationSummary: GBStudioMigrationSummary?
    /// A migration chosen without Plus, waiting on the Plus screen.
    @State private var pendingPlus: PendingPlusAction?

    var body: some View {
        Group {
            if file.kind == .backup {
                LibraryRestoreView(container: container, url: file.url,
                    gameIsRunning: quickPlayClosesGame, onFinished: onFinished)
            } else if file.kind == .patch {
                SharedPatchView(file: file, container: container, onFinished: onFinished)
            } else if file.kind == .save {
                SharedSaveView(file: file, container: container, onFinished: onFinished)
            } else if file.kind == .recording {
                SharedRecordingView(
                    file: file, container: container, closesGame: quickPlayClosesGame,
                    onFinished: onFinished, onPlay: onQuickPlay
                )
            } else if let review {
                ImportReviewView(model: review, onImported: { result in
                    NotificationCenter.default.post(name: .libraryDidChange, object: nil)
                    offerMigration(forImportedBuild: result.build.id)
                }, onCancel: onFinished, dismissesAfterImport: false)
                .overlay { if checkingForMigration { migrationCheckOverlay } }
                .alert("Carry Your Progress Over?", isPresented: Binding(
                    get: { migrationOffer != nil }, set: { if !$0 { dismissOffer() } }
                )) {
                    Button(container.plus.gate.label("Migrate a Copy", needsPlus: true)) { chooseMigrate() }
                    Button("Not Now", role: .cancel) { dismissOffer() }
                } message: {
                    if let offer = migrationOffer {
                        Text("“\(offer.buildName)” starts its own save, so “\(offer.saveName)” can’t load in it. Migrate a Copy moves that save’s variables over by name and leaves the original save alone.")
                    }
                }
                .alert(migrationSummary?.title ?? "", isPresented: Binding(
                    get: { migrationSummary != nil }, set: { if !$0 { finishAfterSummary() } }
                )) {
                    Button("OK") { finishAfterSummary() }
                } message: {
                    Text(migrationSummary?.message ?? "")
                }
            } else if file.opensImportReview && errorMessage == nil {
                ProgressView().task { prepareReview() }
            } else {
                NavigationStack {
                    Form {
                        Section {
                            Text(file.originalFilename)
                            Button(quickPlayClosesGame ? "Close Game and Quick Play" : "Quick Play", systemImage: "play.circle") {
                                onQuickPlay(QuickPlayRequest(
                                    url: file.url,
                                    copiedSaveProfileID: nil
                                ))
                            }
                            if let save = file.companionSaveURL {
                                Button("Quick Play with Included Save", systemImage: "externaldrive") {
                                    quickPlayWithIncludedSave(save)
                                }
                                if file.variableMapURL != nil {
                                    Button(container.plus.gate.label("Quick Play with My Progress", needsPlus: true),
                                           systemImage: "arrow.triangle.merge") {
                                        pendingPlus = container.plus.gated(.saveMigration) { quickPlayCarryingProgress(donor: save) }
                                    }
                                }
                            }
                            Button("Import to Library", systemImage: "square.and.arrow.down") {
                                prepareReview()
                            }
                        } footer: {
                            Text("Quick Play keeps a temporary session. Import to Library lets you review the Game and Build first.")
                        }
                        if let errorMessage {
                            Section { Text(errorMessage).foregroundStyle(.red) }
                        }
                    }
                    .scrollOverflowCue()
                    .navigationTitle("Open ROM")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Cancel", action: onFinished)
                        }
                    }
                }
            }
        }
        .plusSheet(for: $pendingPlus)
        .interactiveDismissDisabled()
    }

    private func quickPlayWithIncludedSave(_ save: URL) {
        do {
            let battery = try Data(contentsOf: save)
            onQuickPlay(QuickPlayRequest(url: file.url, copiedSaveProfileID: nil, initialBattery: battery))
            if let saveID = file.companionSaveFileID { onCompanionSaveUsed(saveID) }
        } catch {
            errorMessage = "Couldn’t read the included save: \(error.localizedDescription)"
        }
    }

    /// Takes the progress of the newest save of the matching Game in the library into this ROM, using
    /// the zip's save as the new Build's first-boot save and its variable file to match variables.
    private func quickPlayCarryingProgress(donor save: URL) {
        guard let map = file.variableMapURL else { return }
        let coordinator = ImportCoordinator(
            analyzer: container.importAnalyzer, committer: container.importCommitter, assetStore: container.fileStore
        )
        do {
            let analysis = try coordinator.analyzeROM(at: file.url)
            defer { coordinator.discard(analysis) }
            guard let gameID = analysis.suggestedGameID else {
                errorMessage = "No Game in your library matches this ROM, so there is no progress to carry over."
                return
            }
            let carry = try container.migrateGBStudioSave.carryIntoQuickPlay(
                gameID: gameID, romImage: Data(contentsOf: file.url),
                globals: Data(contentsOf: map), donor: Data(contentsOf: save)
            )
            guard let carry else {
                errorMessage = "None of your saved progress for this Game can be carried into this ROM. Its included save is still available."
                return
            }
            onQuickPlay(QuickPlayRequest(url: file.url, copiedSaveProfileID: nil, initialBattery: carry.battery))
            if let saveID = file.companionSaveFileID { onCompanionSaveUsed(saveID) }
        } catch {
            errorMessage = "Couldn’t carry your progress over: \(error.localizedDescription)"
        }
    }

    private var migrationCheckOverlay: some View {
        ZStack {
            Color.black.opacity(0.3).ignoresSafeArea()
            ProgressView("Checking for a save to carry over…")
                .padding()
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
        }
    }

    /// Looks for a save another Build wrote that this one could take over, by running the new Build
    /// once in the background to see whether it saves at boot. Closes Import Review when there's none.
    private func offerMigration(forImportedBuild buildID: UUID) {
        checkingForMigration = true
        let migration = container.migrateGBStudioSave
        Task {
            let offer = await Task.detached { (try? migration.offerOnImport(buildID: buildID)) ?? nil }.value
            checkingForMigration = false
            if let offer { migrationOffer = offer } else { onFinished() }
        }
    }

    private func dismissOffer() {
        guard migrationOffer != nil else { return }
        migrationOffer = nil
        onFinished()
    }

    /// Migrating is Plus. Without it the Plus screen opens, and closing it without buying brings the
    /// offer back, where Not Now finishes the import as usual.
    private func chooseMigrate() {
        guard let offer = migrationOffer else { return }
        migrationOffer = nil
        pendingPlus = container.plus.gated(.saveMigration, { migrate(offer) }, otherwise: { migrationOffer = offer })
    }

    private func migrate(_ offer: GBStudioMigrationOffer) {
        do {
            let start = try container.migrateGBStudioSave.begin(offer)
            if let saveID = file.companionSaveFileID { onCompanionSaveUsed(saveID) }
            migrationSummary = (start.outcome ?? .waitingForFirstSave).summary
            NotificationCenter.default.post(name: .libraryDidChange, object: nil)
        } catch {
            // Shown in the same alert as a result, because closing Import Review would hide it.
            migrationSummary = GBStudioMigrationSummary(
                title: "Couldn’t Start the Migration",
                message: "\(error.localizedDescription)\nYour original save is unchanged."
            )
        }
    }

    private func finishAfterSummary() {
        guard migrationSummary != nil else { return }
        migrationSummary = nil
        onFinished()
    }

    private func prepareReview() {
        let coordinator = ImportCoordinator(
            analyzer: container.importAnalyzer,
            committer: container.importCommitter,
            assetStore: container.fileStore
        )
        do {
            let games = try container.repositories.games.fetchGames()
            let analysis = try coordinator.analyzeROM(at: file.url)
            review = ImportReviewViewModel(
                analysis: analysis,
                games: games,
                coordinator: coordinator,
                existingBuilds: { container.builds(in: $0) },
                artworkURL: { container.artworkURL(for: $0) },
                setArtwork: { _ = try container.gameArtwork.set(gameID: $0, imageData: $1, fileExtension: $2) },
                fetchArtwork: container.fetchArtworkAfterImport,
                proposeArtwork: container.proposeImportArtwork,
                applyArtworkProposal: container.applyImportArtworkProposal,
                variableMapURL: file.variableMapURL,
                attachVariableMap: { _ = try container.attachVariableMap.execute(buildID: $0, sourceURL: $1) },
                knownDumps: container.knownDumps,
                releasePreference: (try? ReleasePreferenceStore(store: container.repositories.settings).load()) ?? ReleasePreference()
            )
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
