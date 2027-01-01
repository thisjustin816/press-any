import EmulationCore
import EmulationSession
import EmulatorApplication
import EmulatorDomain
import GameplayInput
import Foundation
import Patching
import QuickPlay
import SwiftUI
import UIKit

@MainActor
final class AppBootstrap: ObservableObject {
    let container: AppContainer?
    let errorDescription: String?

    init(container: AppContainer) {
        self.container = container
        errorDescription = nil
    }

    init() {
        do {
            let live = try AppContainer.live()
            ScreenshotSeeder.seedIfRequested(live)
            container = live
            errorDescription = nil
        } catch {
            container = nil
            errorDescription = String(describing: error)
        }
    }
}

@MainActor
struct RootView: View {
    @ObservedObject var bootstrap: AppBootstrap
    @StateObject private var controllerMonitor = PhysicalControllerMonitor()
    @State private var gameplay: GameplayPresentation?
    @State private var errorMessage: String?
    @State private var pendingResume: PreparedLaunch?
    @State private var pendingRecovery: PreparedLaunch?
    @State private var restoredLaunch = false
    @State private var riskyLaunch: RiskyLaunch?
    /// Migrate a Copy chosen without Plus, waiting on the Plus screen.
    @State private var pendingPlus: PendingPlusAction?
    @State private var migrationNotice: GBStudioMigrationSummary?
    /// A migration result to tell the player once the game is on screen, and one to tell them once it
    /// has closed. An alert raised in the same update that presents or dismisses the gameplay cover
    /// can be dropped, so each waits for the cover to settle.
    @State private var notice: GBStudioMigrationSummary?
    @State private var noticeAfterGameplay: GBStudioMigrationSummary?
    @State private var damagedSave: DamagedSaveLaunch?
    /// The Quick Play session whose gameplay screen is closing, shown once the cover is gone.
    @State private var closingQuickPlayID: UUID?
    /// Set when the game menu's Add to Library closed the session, so its sheet opens on that step.
    @State private var closingQuickPlayAddsToLibrary = false
    @State private var endedQuickPlayAddsToLibrary = false
    @State private var endedQuickPlay: QuickPlaySession?
    @State private var quickPlayToResume: QuickPlaySession?
    /// Shared files in arrival order, with any that couldn't be received, each shown in turn.
    @State private var queuedSharedFiles: [SharedArrival] = []
    @State private var sharedFile: SharedFile?
    /// Retained until dismissal, so Quick Play can copy the ROM before receipt cleanup.
    @State private var closingSharedFile: SharedFile?
    @State private var sharedQuickPlay: QuickPlayRequest?
    /// Quick Play was chosen for a file shared mid-game, so that game closes first.
    @State private var closesGameForSharedQuickPlay = false
    /// A shared file that couldn't be received, reported over the library or over gameplay.
    @State private var sharedFileError: String?
    /// Set while a queued shared file waits for another sheet to close.
    @State private var sharedFileRetryScheduled = false
    /// The open game's settings, from its menu.
    @State private var showsGameplaySettings = false
    /// Edit Layout was chosen in the open game's settings, so the editor opens once they have closed.
    @State private var editsLayoutAfterSettings = false
    @State private var layoutEditRequests = 0
    /// The open game's cheats, from its menu.
    @State private var showsGameplayCheats = false
    @StateObject private var linkInvitations = LinkInvitations()
    @State private var showsWelcome = false

    var body: some View {
        withLaunchAlerts(content)
            .alert(AppBrand.displayName, isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) {
                    errorMessage = nil
                    presentNextSharedFile()
                }
            } message: {
                Text(errorMessage ?? "Unknown error")
            }
            .errorHaptic(isShowing: errorMessage != nil)
            .task { await linkInvitations.listen() }
            .onChange(of: linkInvitations.pending) { _, invitation in
                guard invitation != nil, gameplay == nil else { return }
                errorMessage = "Open the game you want to link. It connects to the other iPhone once it’s open."
            }
            // Last, so every screen and sheet below reads it.
            .environment(\.uiHaptics, UIHaptics(container: bootstrap.container))
    }

    // Split from the body so the compiler can type-check each part in reasonable time.
    private var content: some View {
        Group {
            if let container = bootstrap.container {
                LibraryView(
                    container: container,
                    onPlay: { context, start in launch(context, container: container, start: start) },
                    onQuickPlay: { request in quickPlay(request, container: container) },
                    onResumeQuickPlay: { session in resumeQuickPlay(session, container: container) },
                    onImportFiles: receiveImports
                )
                .environment(\.libraryStorageContext, LibraryStorageContext(container: container) { session in
                    Task { @MainActor in
                        // Settings must finish dismissing before gameplay can present its cover.
                        while hasOtherPresentation {
                            try await Task.sleep(for: .milliseconds(100))
                        }
                        resumeQuickPlay(session, container: container)
                    }
                })
            } else {
                ContentUnavailableView {
                    Label("\(AppBrand.displayName) Couldn’t Start", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(bootstrap.errorDescription ?? "The library could not be opened.")
                }
            }
        }
        .task {
            openScreenshotScene()
            restoreLastSession()
            showWelcomeIfNeeded()
        }
        .onOpenURL { receiveSharedFile($0) }
        .onChange(of: gameplayOrientations, initial: true) { _, mask in
            GameplayOrientation.update(mask)
        }
        .onChange(of: pendingRecovery != nil || pendingResume != nil || riskyLaunch != nil || damagedSave != nil) { _, hasPendingLaunch in
            if !hasPendingLaunch { presentNextSharedFile() }
        }
        .sheet(item: sharedFileBinding(overGameplay: false), onDismiss: finishSharedFile) { file in
            sharedFileView(file)
        }
        .sheet(isPresented: $showsWelcome, onDismiss: {
            WelcomeScreen.markShown()
            presentNextSharedFile()
        }) {
            WelcomeView { showsWelcome = false }
        }
        .alert("Couldn’t Open the File", isPresented: sharedFileErrorBinding(overGameplay: false)) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(sharedFileError ?? "")
        }
        .fullScreenCover(item: $gameplay, onDismiss: {
            showClosingQuickPlay()
            if let result = noticeAfterGameplay {
                noticeAfterGameplay = nil
                migrationNotice = result
            }
        }) { presentation in
            GameplayViewControllerRepresentable(
                runtime: presentation.runtime,
                autoResumePolicy: presentation.autoResumePolicy,
                saveStateSlots: bootstrap.container?.saveStateSlots() ?? .off,
                nameNewStates: bootstrap.container?.nameNewStates() ?? false,
                launchMessage: presentation.launchMessage,
                firstFrameClock: presentation.firstFrameClock,
                display: presentation.display,
                controllerTheme: bootstrap.container?.controllerTheme() ?? .matchSystem,
                tapGameForMenu: bootstrap.container?.tapGameForMenu() ?? false,
                holdGameToRewind: bootstrap.container?.holdGameToRewind() ?? false,
                soundMode: bootstrap.container?.soundMode() ?? .followSilentSwitch,
                hidesTouchControlsWithController: bootstrap.container?.hidesTouchControlsWithController() ?? true,
                touchHaptics: bootstrap.container?.touchHaptics() ?? .light,
                controllerShortcuts: bootstrap.container?.controllerShortcuts() ?? .init(),
                controllerMonitor: controllerMonitor,
                isCoveredBySheet: sharedFile != nil || showsGameplaySettings || showsGameplayCheats,
                closeRequested: closesGameForSharedQuickPlay,
                layoutEditRequests: layoutEditRequests,
                onClose: { endGameplay(presentation) },
                onAddToLibrary: presentation.isQuickPlay
                    ? {
                        closingQuickPlayAddsToLibrary = true
                        endGameplay(presentation)
                    }
                    : nil,
                onOpenSettings: presentation.settings == nil ? nil : { showsGameplaySettings = true },
                onOpenCheats: presentation.cheatsBuildID == nil ? nil : { showsGameplayCheats = true },
                customLayouts: bootstrap.container?.customLayouts() ?? .init(),
                onCustomLayoutsChange: { try bootstrap.container?.setCustomLayouts($0) },
                artworkTarget: gameplayArtworkTarget(presentation),
                prints: presentation.prints,
                recordings: presentation.recordings,
                screenshots: presentation.screenshots,
                gameName: presentation.gameName,
                makeCapturesView: capturesView(presentation),
                linkCable: linkCable(for: presentation),
                linkInvitations: linkInvitations,
                startsInFastForward: presentation.startsInFastForward,
                launchState: presentation.launchState,
                rememberedColors: presentation.imageSHA256.map { RememberedControllerColors(imageSHA256: $0) },
                plus: bootstrap.container?.plus
            )
            // Linking, Switch and Unplug each bring a new runtime and a screen of its own.
            .id(ObjectIdentifier(presentation.runtime))
            .ignoresSafeArea()
            // The status bar sits on the controller's body: dark text on Classic, light on Dark.
            .preferredColorScheme(bootstrap.container?.controllerTheme().colorScheme)
            .sheet(isPresented: $showsGameplaySettings, onDismiss: gameplaySettingsClosed) {
                gameplaySettingsView(presentation)
            }
            .sheet(isPresented: $showsGameplayCheats, onDismiss: presentNextSharedFile) {
                gameplayCheatsView(presentation)
            }
            // The library's sheet can't show over this cover, so a file shared mid-game opens here.
            .sheet(item: sharedFileBinding(overGameplay: true), onDismiss: finishSharedFile) { file in
                sharedFileView(file)
            }
            .alert("Couldn’t Open the File", isPresented: sharedFileErrorBinding(overGameplay: true)) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(sharedFileError ?? "")
            }
        }
        .sheet(item: $endedQuickPlay, onDismiss: resumeChosenQuickPlay) { session in
            if let container = bootstrap.container {
                NavigationStack {
                    QuickPlaySessionView(
                        session: session,
                        container: container,
                        addsToLibrary: endedQuickPlayAddsToLibrary,
                        onResume: { resumed in
                            quickPlayToResume = resumed
                            endedQuickPlay = nil
                        },
                        onFinished: { endedQuickPlay = nil }
                    )
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Keep for Later") { endedQuickPlay = nil }
                        }
                    }
                }
                .interactiveDismissDisabled()
            }
        }
    }

    /// The Game's Captures, which the Prints sheet offers as All Prints in library play.
    private func capturesView(_ presentation: GameplayPresentation) -> (() -> AnyView)? {
        guard let gameID = presentation.prints?.gameID, let container = bootstrap.container else { return nil }
        return { AnyView(CapturesView(container: container, gameID: gameID)) }
    }

    private func gameplayArtworkTarget(_ presentation: GameplayPresentation) -> GameplayArtworkTarget? {
        guard !presentation.isQuickPlay, let gameID = presentation.settings?.gameID,
              let container = bootstrap.container else { return nil }
        return GameplayArtworkTarget(gameID: gameID, games: container.repositories.games, artwork: container.gameArtwork,
                                     fileURL: { [weak container] in container?.artworkURL(for: $0) })
    }

    /// The choices a library launch can stop for: recovery, resume, a risky or a damaged save.
    private func withLaunchAlerts(_ view: some View) -> some View {
        view
            .alert("Recover Session?", isPresented: Binding(
                get: { pendingRecovery != nil },
                set: { if !$0 { pendingRecovery = nil } }
            ), presenting: pendingRecovery) { launch in
                Button("Recover Session") {
                    pendingRecovery = nil
                    start(launch, resume: true)
                }
                Button("Start Normally", role: .cancel) {
                    pendingRecovery = nil
                    do { try bootstrap.container?.startNormallyAfterCrash() }
                    catch { errorMessage = "Could not clear the session: \(error.localizedDescription)" }
                    presentNextSharedFile()
                }
            } message: { _ in
                Text("The app ended while a game was open. Recover Session opens its latest checkpoint. Start Normally opens the library and keeps the checkpoint until that Build starts again.")
            }
            .alert("Resume where you left off?", isPresented: Binding(
                get: { pendingResume != nil },
                set: { if !$0 { pendingResume = nil } }
            ), presenting: pendingResume) { launch in
                Button("Resume") { start(launch, resume: true) }
                Button("Start Over") { start(launch, resume: false) }
            } message: { _ in
                Text("Start Over boots the game from its battery save. The resume point is kept.")
            }
            .alert("This save may not work with this Build", isPresented: Binding(
                get: { riskyLaunch != nil },
                set: { if !$0 { riskyLaunch = nil } }
            ), presenting: riskyLaunch) { risky in
                if risky.start.chosenState != nil {
                    // A state is tied to its profile. Copying or migrating would change that profile.
                    Button("Open State Anyway", role: .destructive) { useSaveAnyway(risky) }
                } else if risky.canMigrate {
                    Button(bootstrap.container?.plus.gate.label("Migrate a Copy", needsPlus: true) ?? "Migrate a Copy") {
                        chooseMigrateCopy(for: risky)
                    }
                    .accessibilityIdentifier("launch.migrateCopy")
                    Button("Start a New Save") { chooseSave(for: risky, newSave: true) }
                } else {
                    Button("Play with a Copy") { chooseSave(for: risky, newSave: false) }
                    Button("Start a New Save") { chooseSave(for: risky, newSave: true) }
                    if risky.canDeclareCompatibility {
                        Button("Always Use Saves Between These Builds") { alwaysUseSaves(for: risky) }
                            .accessibilityIdentifier("launch.alwaysUseSaves")
                    }
                    Button("Use This Save Anyway", role: .destructive) { useSaveAnyway(risky) }
                }
                Button("Cancel", role: .cancel) { riskyLaunch = nil }
            } message: { risky in
                Text(risky.message)
            }
            .plusSheet(for: $pendingPlus)
            .alert(migrationNotice?.title ?? "", isPresented: Binding(
                get: { migrationNotice != nil },
                set: { if !$0 { migrationNotice = nil } }
            ), presenting: migrationNotice) { _ in
                Button("OK", role: .cancel) { migrationNotice = nil }
            } message: { notice in
                Text(notice.message)
            }
            .alert("“\(damagedSave?.profileName ?? "")” May Be Damaged", isPresented: Binding(
                get: { damagedSave != nil },
                set: { if !$0 { damagedSave = nil } }
            ), presenting: damagedSave) { damaged in
                Button("Use It Anyway", role: .destructive) { acceptDamagedSave(damaged) }
                Button("Start a New Save") { startNewSave(for: damaged) }
                Button("Cancel", role: .cancel) { damagedSave = nil }
            } message: { _ in
                Text("Its save file changed after \(AppBrand.displayName) last wrote it. It may be damaged, or the app may have closed while saving. Use It Anyway keeps a copy of the file as it is first. To bring in another, tap the save on the game’s page and choose Replace from File.")
            }
    }

    /// A launch that opened a shared file or a game goes straight to it, and the welcome waits for
    /// the next launch.
    private func showWelcomeIfNeeded() {
        guard bootstrap.container != nil, WelcomeScreen.showsAtLaunch(),
              gameplay == nil, pendingRecovery == nil, pendingResume == nil, riskyLaunch == nil, damagedSave == nil,
              sharedFile == nil, queuedSharedFiles.isEmpty else { return }
        showsWelcome = true
    }

    private func receiveImports(_ urls: [URL]) {
        guard let container = bootstrap.container else { return }
        queuedSharedFiles += container.sharedFileInbox.receiveImports(urls)
        presentNextSharedFile()
    }

    private func receiveSharedFile(_ url: URL) {
        guard let container = bootstrap.container else { return }
        do {
            queuedSharedFiles += try container.sharedFileInbox.receiveAll(url).map(SharedArrival.file)
        } catch {
            // Reported when nothing else is on screen, as a file would be shown.
            queuedSharedFiles.append(.failure(error.localizedDescription))
        }
        presentNextSharedFile()
    }

    private func sharedFileErrorBinding(overGameplay: Bool) -> Binding<Bool> {
        Binding(
            get: { sharedFileError != nil && (gameplay != nil) == overGameplay },
            set: { shown in
                guard !shown else { return }
                sharedFileError = nil
                presentNextSharedFile()
            }
        )
    }

    private var gameplayOrientations: UIInterfaceOrientationMask {
        GameplayOrientation.mask(
            style: gameplay?.display.controlStyle,
            orientation: gameplay?.display.orientation ?? .automatic,
            controllerConnected: controllerMonitor.isConnected,
            coveredBySheet: showsGameplaySettings || showsGameplayCheats || sharedFile != nil || sharedFileError != nil
        )
    }

    /// One shared file shows at a time: over the library, or over gameplay, which it pauses.
    private func sharedFileBinding(overGameplay: Bool) -> Binding<SharedFile?> {
        Binding(
            get: { (gameplay != nil) == overGameplay ? sharedFile : nil },
            set: { sharedFile = $0 }
        )
    }

    private func gameplaySettingsClosed() {
        presentNextSharedFile()
        guard editsLayoutAfterSettings else { return }
        editsLayoutAfterSettings = false
        // A file shared meanwhile covers the game.
        if sharedFile == nil { layoutEditRequests += 1 }
    }

    /// The open game's settings, at half height so the paused game shows each change above it.
    @ViewBuilder
    private func gameplaySettingsView(_ presentation: GameplayPresentation) -> some View {
        if let container = bootstrap.container, let target = presentation.settings {
            ScopedSettingsView(
                title: target.title,
                scope: target.scope,
                system: target.system,
                gameID: target.gameID,
                buildID: target.buildID,
                store: container.repositories.settings,
                plus: container.plus,
                onChange: {
                    // The cover's item keeps its identity, so the game updates in place.
                    gameplay?.display = container.gameplayDisplay(for: target)
                },
                marksGameBoyColorOnly: container.marksGameBoyColorOnly(gameID: target.gameID, buildID: target.buildID),
                hasCamera: presentation.runtime.hasCamera,
                gameplayHardware: container.hardware,
                openGame: OpenGameSettings(
                    soundMode: container.soundMode(),
                    saveSoundMode: { try container.setSoundMode($0) },
                    canEditLayout: presentation.display.controlStyle
                        .forGameplay(controllerConnected: controllerMonitor.isConnected) != .playtiles,
                    editLayout: {
                        editsLayoutAfterSettings = true
                        showsGameplaySettings = false
                    }
                )
            )
            .presentationDetents([.medium, .large])
        }
    }

    /// The open game's cheats, at half height over the paused game. Each change reaches the game
    /// before it resumes.
    @ViewBuilder
    private func gameplayCheatsView(_ presentation: GameplayPresentation) -> some View {
        if let container = bootstrap.container, let buildID = presentation.cheatsBuildID {
            CheatListView(buildID: buildID, container: container) {
                try presentation.session?.reloadCheats()
            }
            .presentationDetents([.medium, .large])
        }
    }

    @ViewBuilder
    private func sharedFileView(_ file: SharedFile) -> some View {
        if let container = bootstrap.container {
            SharedFileView(
                file: file,
                container: container,
                quickPlayClosesGame: gameplay != nil,
                onFinished: { sharedFile = nil },
                onQuickPlay: { request in
                    sharedQuickPlay = request
                    sharedFile = nil
                },
                onCompanionSaveUsed: dropQueuedSharedFile
            )
        }
    }

    /// A save in a zip that a migration or Quick Play already used isn't offered for import.
    private func dropQueuedSharedFile(_ id: UUID) {
        guard let container = bootstrap.container else { return }
        queuedSharedFiles.removeAll { queued in
            guard case .file(let file) = queued, file.id == id else { return false }
            container.sharedFileInbox.discard(file)
            return true
        }
    }

    private func presentNextSharedFile() {
        guard endedQuickPlay == nil, closingQuickPlayID == nil,
              pendingRecovery == nil, pendingResume == nil, riskyLaunch == nil, damagedSave == nil, errorMessage == nil, sharedFileError == nil,
              closingSharedFile == nil, sharedFile == nil, !queuedSharedFiles.isEmpty else { return }
        // A sheet the library or Game Details opened, such as Import Review, may hold work in
        // progress, so the file waits for it to close.
        guard !hasOtherPresentation else {
            guard !sharedFileRetryScheduled else { return }
            sharedFileRetryScheduled = true
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(500))
                sharedFileRetryScheduled = false
                presentNextSharedFile()
            }
            return
        }
        switch queuedSharedFiles.removeFirst() {
        case .file(let next):
            closingSharedFile = next
            sharedFile = next
        case .failure(let message):
            sharedFileError = message
        }
    }

    /// Whether something other than RootView's own presentations is on screen: anything above the
    /// library, or above the game while one is running. Those sheets aren't RootView state, so UIKit
    /// is the one place that knows about them.
    private var hasOtherPresentation: Bool {
        let root = UIApplication.shared.connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.keyWindow?.rootViewController }
            .first
        let library = root?.presentedViewController
        return gameplay == nil ? library != nil : library?.presentedViewController != nil
    }

    private func finishSharedFile() {
        if sharedQuickPlay != nil, gameplay != nil {
            closesGameForSharedQuickPlay = true
            return
        }
        startSharedQuickPlay()
        presentNextSharedFile()
    }

    /// Starts Quick Play chosen for a shared file, then lets the file's receipt go. Quick Play
    /// copies the ROM first, so the receipt has to outlive it.
    private func startSharedQuickPlay() {
        guard let container = bootstrap.container else { return }
        if let request = sharedQuickPlay {
            sharedQuickPlay = nil
            quickPlay(request, container: container)
        }
        if let file = closingSharedFile {
            container.sharedFileInbox.discard(file)
            closingSharedFile = nil
        }
    }

    private func launch(
        _ context: LaunchContext,
        container: AppContainer,
        checkSave: Bool = true,
        start launchStart: LaunchStart = .resumeGames
    ) {
        // A migration whose first save was made before an unclean exit finishes here.
        if let finished = container.finishPendingMigration(profileID: context.saveProfileID, includeWaiting: false) {
            notice = finished
        }
        if checkSave, let warning = Self.saveWarning(for: context, start: launchStart, container: container) {
            riskyLaunch = warning
            return
        }
        // A GB Studio Build keeps its own save from its first launch on; a failure only skips the pin.
        _ = try? container.pinGBStudioBuildToSave.execute(context)
        let prepared = container.prepareLaunch(context: context, start: launchStart)
        if launchStart == .startOver {
            start(prepared, resume: false)
        } else if let chosenState = launchStart.chosenState {
            // Resumes under the state, so undoing the load goes back to where the player left off.
            start(prepared, resume: true, from: chosenState)
        } else if prepared.autoState != nil, prepared.policy == .ask, !prepared.autoStateNeedsOtherHardware {
            pendingResume = prepared
        } else {
            start(prepared, resume: true)
        }
    }

    private func useSaveAnyway(_ risky: RiskyLaunch) {
        riskyLaunch = nil
        if let container = bootstrap.container {
            launch(risky.context, container: container, checkSave: false, start: risky.start)
        }
    }

    /// A chosen state can fail to load, or Undo can return to the underlying save.
    static func saveWarning(for context: LaunchContext, start: LaunchStart, container: AppContainer) -> RiskyLaunch? {
        guard let assessment = launchAssessment(for: context, container: container), assessment.isRisky,
              let profile = try? container.repositories.saveProfiles.fetchSaveProfile(id: context.saveProfileID)
        else { return nil }
        var warning = RiskyLaunch(
            context: context, assessment: assessment, profileName: profile.displayName,
            profileIsBuildSwitchCopy: profile.safetyCopyKind == .beforeSwitchingBuilds, start: start
        )
        if start.chosenState == nil {
            warning.canMigrate = offersMigration(for: context, container: container)
            warning.buildsMissingMaps = namesOfBuildsMissingMaps(for: context, container: container)
        }
        return warning
    }

    /// The usual check, or for a save that records no writer, such as one imported as a file, the
    /// Build whose ROM holds the save's signature stands in as the writer.
    static func launchAssessment(for context: LaunchContext, container: AppContainer) -> SaveCompatibilityAssessment? {
        let usual = try? container.saveCompatibility.execute(context: context)
        if usual?.isRisky == true { return usual }
        return ((try? container.migrateGBStudioSave.assessmentForUnrecordedSave(context)) ?? nil) ?? usual
    }

    private func restoreLastSession() {
        guard !restoredLaunch, let container = bootstrap.container else { return }
        restoredLaunch = true
        guard ScreenshotScene.current == nil else { return }
        do {
            switch try container.launchRestoration() {
            case .library:
                break
            case .recover(let context, let checkpoint):
                pendingRecovery = container.prepareRecovery(context: context, checkpoint: checkpoint)
            case .reopen(let context):
                launch(context, container: container)
            }
        } catch {
            errorMessage = "Could not reopen the session: \(error.localizedDescription)"
        }
    }

    /// The gameplay and Quick Play scenes; `LibraryView` opens the rest.
    private func openScreenshotScene() {
        guard let container = bootstrap.container else { return }
        switch ScreenshotScene.current {
        case .play(let file):
            do {
                guard let context = try ScreenshotScene.launchContext(romFile: file, in: container) else {
                    errorMessage = "\(file) wasn’t seeded."
                    return
                }
                if ScreenshotScene.input != nil {
                    // A button script is written for the game as a new player finds it, and a save
                    // an earlier scene wrote can change what the game does.
                    let fresh = try container.chooseSaveForBuild.playWithNewSave(context)
                    launch(fresh, container: container, checkSave: false, start: .startOver)
                } else {
                    launch(context, container: container)
                }
            } catch {
                errorMessage = "Could not start \(file): \(error)"
            }
        case .importList(let files):
            receiveImports(files.map(ScreenshotScene.romURL))
        case .quickPlayInfo(let file):
            do {
                endedQuickPlay = try container.quickPlayWorkspace.start(romURL: ScreenshotScene.romURL(file))
            } catch {
                errorMessage = "Couldn’t start Quick Play: \(error.localizedDescription)"
            }
        case .sharedRecording(let file):
            do {
                guard let build = ScreenshotScene.build(romFile: file, in: container),
                      let capture = try container.printCaptures.captures(gameID: build.gameID)
                          .first(where: { $0.kind == .recording }) else {
                    errorMessage = "\(file) has no recording."
                    return
                }
                let url = FileManager.default.temporaryDirectory
                    .appendingPathComponent("Recording.\(SharedRecording.fileExtension)")
                try? FileManager.default.removeItem(at: url)
                try container.shareRecording.write(capture, to: url)
                receiveSharedFile(url)
            } catch {
                errorMessage = "Couldn’t share the recording: \(error.localizedDescription)"
            }
        case .quickPlay(let file):
            quickPlay(
                QuickPlayRequest(
                    url: ScreenshotScene.romURL(file),
                    copiedSaveProfileID: nil
                ),
                container: container
            )
        default:
            break
        }
    }

    private func chooseSave(for risky: RiskyLaunch, newSave: Bool) {
        riskyLaunch = nil
        guard let container = bootstrap.container else { return }
        do {
            let context = newSave
                ? try container.chooseSaveForBuild.playWithNewSave(risky.context)
                : try container.chooseSaveForBuild.playWithCopy(risky.context)
            launch(context, container: container, checkSave: false, start: risky.start)
        } catch {
            errorMessage = "Could not make the save: \(error.localizedDescription)"
        }
    }

    /// Migration is the way forward when both Builds have a globals map and the save isn't one this
    /// Build can read. When a check can't be made, the usual choices stay.
    private static func offersMigration(for context: LaunchContext, container: AppContainer) -> Bool {
        guard (try? container.migrateGBStudioSave.isAvailable(for: context)) == true else { return false }
        return (try? container.migrateGBStudioSave.newBuildReadsSaveAsIs(context)) == false
    }

    /// The names of Builds that need a globals map before this save can migrate.
    private static func namesOfBuildsMissingMaps(for context: LaunchContext, container: AppContainer) -> [String] {
        let ids = (try? container.migrateGBStudioSave.buildsMissingMaps(context)) ?? []
        return ids.compactMap { try? container.repositories.builds.fetchBuild(id: $0)?.displayName }
    }

    /// Migrating is Plus. Without it the Plus screen opens, and closing it without buying brings
    /// this prompt back so the player can still start a new save.
    private func chooseMigrateCopy(for risky: RiskyLaunch) {
        riskyLaunch = nil
        guard let container = bootstrap.container else { return }
        pendingPlus = container.plus.gated(.saveMigration, { migrateCopy(for: risky) }, otherwise: { riskyLaunch = risky })
    }

    private func migrateCopy(for risky: RiskyLaunch) {
        riskyLaunch = nil
        guard let container = bootstrap.container else { return }
        do {
            let started = try container.migrateGBStudioSave.begin(risky.context)
            if let outcome = started.outcome { notice = outcome.summary }
            launch(started.context, container: container, checkSave: false, start: risky.start)
        } catch {
            errorMessage = "Could not make the save: \(error.localizedDescription)"
        }
    }

    private func alwaysUseSaves(for risky: RiskyLaunch) {
        riskyLaunch = nil
        guard let container = bootstrap.container, let writer = risky.assessment.writtenBy else { return }
        do {
            let context = try container.chooseSaveForBuild.playSharingSaves(risky.context, writtenByBuildID: writer.id)
            launch(context, container: container, checkSave: false, start: risky.start)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Records the save file as it is, after keeping a copy of it, and starts the game with it.
    private func acceptDamagedSave(_ damaged: DamagedSaveLaunch) {
        damagedSave = nil
        guard let container = bootstrap.container else { return }
        do {
            try container.acceptDamagedSave.execute(profileID: damaged.context.saveProfileID)
            NotificationCenter.default.post(name: .libraryDidChange, object: nil)
            launch(damaged.context, container: container, checkSave: false, start: damaged.start)
        } catch {
            errorMessage = "Couldn’t use the save: \(error.localizedDescription)"
        }
    }

    private func startNewSave(for damaged: DamagedSaveLaunch) {
        damagedSave = nil
        guard let container = bootstrap.container else { return }
        do {
            let context = try container.chooseSaveForBuild.playWithNewSave(damaged.context)
            NotificationCenter.default.post(name: .libraryDidChange, object: nil)
            launch(context, container: container, checkSave: false)
        } catch {
            errorMessage = "Could not make the save: \(error.localizedDescription)"
        }
    }

    /// Where the player left off can't resume on the hardware the game now runs on.
    static func otherHardwareResumeMessage(family: HardwareFamily, running: HardwareModel?) -> String {
        let started = running.map { "on a \($0.displayName) " } ?? ""
        return "Where you left off was on a \(family.modelList), so the game started \(started)from its battery save. That point is kept in States, and loads once Model is set to one of those."
    }

    private func start(_ launch: PreparedLaunch, resume: Bool, from chosenState: ChosenState? = nil) {
        pendingResume = nil
        guard let container = bootstrap.container else { return }
        do {
            let started = try container.start(launch, resume: resume)
            var message: String?
            switch started.restore {
            // A chosen state takes the resume point's place.
            case _ where chosenState != nil:
                break
            case .failed:
                message = "Couldn’t restore where you left off, so the game started from its battery save. The resume point was kept."
            case .needsOtherHardware(_, let family):
                message = Self.otherHardwareResumeMessage(family: family, running: launch.session.runningHardwareModel)
            case .notRequested, .restored:
                break
            }
            if let result = notice {
                notice = nil
                message = [message, "\(result.title): \(result.message)"].compactMap { $0 }.joined(separator: " ")
            }
            gameplay = libraryPresentation(
                for: launch.context, container: container, runtime: launch.session, policy: launch.policy,
                message: message,
                recordings: recordings(for: launch.context, container: container, continuing: started.continuedRecording),
                launchState: chosenState
            )
        } catch PersistentSaveServiceError.hashMismatch {
            let profile = try? container.repositories.saveProfiles.fetchSaveProfile(id: launch.context.saveProfileID)
            damagedSave = DamagedSaveLaunch(
                context: launch.context,
                profileName: profile?.displayName ?? "This Save Profile",
                start: chosenState.map(LaunchStart.state) ?? (resume ? .resumeGames : .startOver)
            )
        } catch {
            let detail = (error as? ResolveImageForLaunchError)?.errorDescription ?? String(describing: error)
            errorMessage = "Could not start the game: \(detail)"
        }
    }

    private func libraryPresentation(
        for context: LaunchContext, container: AppContainer, runtime: any GameplayRuntime,
        policy: AutoResumePolicy, message: String?, recordings: GameplayRecordings?, launchState: ChosenState? = nil
    ) -> GameplayPresentation {
        let values = container.gameplayValues(for: context)
        return GameplayPresentation(
            kind: .library,
            runtime: runtime,
            autoResumePolicy: policy,
            launchMessage: message,
            firstFrameClock: nil,
            settings: container.gameplaySettingsTarget(for: context),
            cheatsBuildID: context.buildID,
            prints: GameplayPrints(
                gameID: context.gameID,
                storageRoot: container.fileStore.rootURL,
                save: { [captures = container.printCaptures] slip in
                    _ = try captures.save(slip, gameID: context.gameID, buildID: context.buildID, saveProfileID: context.saveProfileID)
                },
                discard: { [captures = container.printCaptures] id in try captures.delete(captureID: id) }
            ),
            recordings: recordings,
            screenshots: .library(captures: container.screenshotCaptures, context: context),
            gameName: (try? container.repositories.games.fetchGame(id: context.gameID))?.primaryTitle,
            context: context,
            imageSHA256: (try? container.repositories.builds.fetchBuild(id: context.buildID))?.imageSHA256,
            launchState: launchState,
            display: GameplayDisplaySettings(
                controlStyle: container.controllerStyle(for: context),
                console: container.console(for: context),
                orientation: container.orientation(for: context),
                screenScaling: container.screenScaling(for: context),
                lcdFilter: values.displayFilter,
                colorCorrection: values.colorCorrection,
                dmgPalette: container.dmgPalette(for: context),
                hardware: container.gameplayHardware(for: context),
                advanceColors: values.advanceColors,
                frameBlending: values.frameBlending,
                buttonBounce: values.buttonBounce,
                audioFilter: values.audioFilter,
                superGameBoyBorders: container.superGameBoyBorders(for: context),
                fastForwardSpeed: container.fastForwardSpeed(for: context),
                fastForwardAudio: container.fastForwardAudio(for: context),
                slowMotionAudio: container.slowMotionAudio(for: context),
                rewindLength: container.rewindLength(for: context),
                camera: container.gameBoyCamera(for: context)
            )
        )
    }

    private func recordings(
        for context: LaunchContext, container: AppContainer, continuing leftOpen: RecordingLeftOpen? = nil
    ) -> GameplayRecordings {
        .library(
            captures: container.recordingCaptures, context: context,
            buttons: container.console(for: context) == .gameBoyAdvance ? .gameBoyAdvance : .gameBoy,
            continuing: leftOpen
        )
    }

    // MARK: Link cable

    private func linkCable(for presentation: GameplayPresentation) -> GameplayLinkCable? {
        guard let container = bootstrap.container, let context = presentation.context else { return nil }
        guard let link = presentation.link else {
            return .unplugged(.init(
                makePicker: { link in
                    AnyView(LinkCablePicker(model: LinkCablePickerModel(container: container, playing: context, onLink: link)))
                },
                link: { second, resume in
                    let games = try container.linkGame(second, resume: resume)
                    let link = GameplayLink(games: games, first: context, second: second, side: .first)
                    return { showLinked(link, fastForward: $0) }
                }
            ))
        }
        var other = link
        other.side = link.side.other
        return .linked(.init(
            showsFirst: link.side == .first,
            shownName: name(of: link.side, in: link),
            otherName: name(of: other.side, in: link),
            secondName: name(of: .second, in: link),
            showOther: { showLinked(other, fastForward: $0) },
            unplug: { try link.games.unplug() },
            showFirst: { showUnplugged(link, fastForward: $0) }
        ))
    }

    /// The game's title, with its Save Profile when both sides play the same Game.
    private func name(of side: LinkedGames.Side, in link: GameplayLink) -> String {
        let context = link.context(side)
        let repositories = bootstrap.container?.repositories
        let title = (try? repositories?.games.fetchGame(id: context.gameID))?.primaryTitle ?? "the other game"
        guard link.first.gameID == link.second.gameID,
              let profile = try? repositories?.saveProfiles.fetchSaveProfile(id: context.saveProfileID) else { return title }
        return "\(title) (\(profile.title))"
    }

    /// Shows one of the linked games and lets both run.
    private func showLinked(_ link: GameplayLink, fastForward: Bool) {
        let shown = link.side == .first ? "Game 1" : "Game 2"
        show(
            LinkedGameplayRuntime(games: link.games, side: link.side), for: link.context(link.side), link: link,
            message: "\(shown): \(name(of: link.side, in: link))", fastForward: fastForward
        )
    }

    /// Shows the first game on its own again.
    private func showUnplugged(_ link: GameplayLink, fastForward: Bool) {
        show(
            link.games.first, for: link.first, link: nil,
            message: "Unplugged. \(name(of: .second, in: link)) was saved and closed.", fastForward: fastForward
        )
        NotificationCenter.default.post(name: .libraryDidChange, object: nil)
    }

    /// Replaces the game on screen without closing the gameplay cover.
    private func show(
        _ runtime: any GameplayRuntime, for context: LaunchContext, link: GameplayLink?, message: String, fastForward: Bool
    ) {
        guard let container = bootstrap.container, let current = gameplay else { return }
        // The menu or the picker paused the games. One that can't resume says so on its first frame.
        try? runtime.resume()
        var next = libraryPresentation(
            for: context, container: container, runtime: runtime, policy: current.autoResumePolicy, message: message,
            // A recording replays from states, which linked games don't have.
            recordings: link == nil ? recordings(for: context, container: container) : nil
        )
        next.id = current.id
        next.link = link
        next.startsInFastForward = fastForward
        gameplay = next
    }

    private func quickPlay(_ request: QuickPlayRequest, container: AppContainer) {
        let startedAt = DispatchTime.now().uptimeNanoseconds
        let url = request.url
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }

        do {
            let temporary = try container.quickPlayWorkspace.start(
                romURL: url,
                copiedSaveProfileID: request.copiedSaveProfileID,
                initialBattery: request.initialBattery,
                initialState: request.initialState
            )
            do {
                try present(
                    temporary, container: container, firstFrameClock: startedAt, needsState: request.initialState != nil
                )
            } catch let error as RecordingStateError {
                // Nothing was played, so there is no session worth keeping.
                try? container.quickPlayWorkspace.discard(sessionID: temporary.id)
                throw error
            }
        } catch {
            errorMessage = "Couldn’t start Quick Play: \(error.localizedDescription)"
        }
    }

    /// A kept session picks up from its autosave, so there is no first-frame time to report.
    private func resumeQuickPlay(_ session: QuickPlaySession, container: AppContainer) {
        do {
            try present(session, container: container, firstFrameClock: nil)
        } catch {
            errorMessage = "Could not resume Quick Play: \(error)"
        }
    }

    /// `needsState` refuses to start the game over when the state it was to start from can't load.
    private func present(
        _ session: QuickPlaySession, container: AppContainer, firstFrameClock: UInt64?, needsState: Bool = false
    ) throws {
        let runtime = QuickPlayRuntimeSession(
            session: session,
            coreRegistry: container.coreRegistry,
            assetStore: container.fileStore,
            buttonBounce: container.quickPlayButtonBounce(system: session.system),
            audioFilter: container.quickPlayAudioFilter(system: session.system),
            superGameBoyBorders: container.hardware.superGameBoyBorders(system: session.system)
        )
        try runtime.start()
        if needsState, runtime.autoStateRejected {
            try runtime.stop(createAutoState: false, discardUnsaved: true)
            throw RecordingStateError()
        }
        let target = container.gameplaySettingsTarget(system: session.system, hardware: runtime.runningHardwareModel)
        let display = container.gameplayDisplay(for: target)
        // The bounce and filter passed in were for the hardware most games of the system play on.
        try? runtime.setButtonBounce(display.buttonBounce)
        try? runtime.setAudioFilter(display.audioFilter)
        gameplay = GameplayPresentation(
            kind: .quickPlay(session.id),
            runtime: runtime,
            autoResumePolicy: container.quickPlayAutoResumePolicy(system: session.system),
            launchMessage: runtime.autoStateRejected
                ? "Couldn’t resume where you left off, so the game started over from its save."
                : nil,
            firstFrameClock: firstFrameClock,
            settings: target,
            cheatsBuildID: nil,
            prints: GameplayPrints(
                gameID: nil,
                storageRoot: container.fileStore.rootURL,
                save: { [prints = QuickPlayPrints(session: session, files: container.fileStore)] slip in try prints.save(slip) },
                discard: { [prints = QuickPlayPrints(session: session, files: container.fileStore)] id in try prints.discard(id: id) }
            ),
            recordings: .quickPlay(session: session, files: container.fileStore),
            screenshots: .quickPlay(session: session, files: container.fileStore),
            gameName: (session.originalFilename as NSString).deletingPathExtension,
            imageSHA256: session.imageSHA256,
            display: display
        )
    }

    private func showClosingQuickPlay() {
        guard let id = closingQuickPlayID else {
            startSharedQuickPlay()
            presentNextSharedFile()
            return
        }
        closingQuickPlayID = nil
        let addsToLibrary = closingQuickPlayAddsToLibrary
        closingQuickPlayAddsToLibrary = false
        guard let container = bootstrap.container else { return }
        do {
            endedQuickPlayAddsToLibrary = addsToLibrary
            endedQuickPlay = try container.quickPlayWorkspace.load(sessionID: id)
        } catch {
            endedQuickPlayAddsToLibrary = false
            // Its sheet won't show, so a shared ROM waiting on it is dropped and its receipt let go.
            sharedQuickPlay = nil
            startSharedQuickPlay()
            errorMessage = "Couldn’t reopen the Quick Play session: \(error.localizedDescription)"
        }
    }

    /// After a Quick Play session's sheet. Resuming that session drops a shared file's pending
    /// Quick Play, since the player chose the earlier game instead.
    private func resumeChosenQuickPlay() {
        guard let session = quickPlayToResume, let container = bootstrap.container else {
            startSharedQuickPlay()
            presentNextSharedFile()
            return
        }
        quickPlayToResume = nil
        sharedQuickPlay = nil
        startSharedQuickPlay()
        resumeQuickPlay(session, container: container)
    }

    private func endGameplay(_ presentation: GameplayPresentation) {
        closesGameForSharedQuickPlay = false
        showsGameplaySettings = false
        showsGameplayCheats = false
        switch presentation.kind {
        case .library:
            if let summary = bootstrap.container?.stopActiveSession(createAutoState: false) {
                noticeAfterGameplay = summary
            }
            NotificationCenter.default.post(name: .libraryDidChange, object: nil)
        case .quickPlay(let id):
            closingQuickPlayID = id
        }
        gameplay = nil
    }
}

/// Two linked games, and which one is on screen.
private struct GameplayLink {
    let games: LinkedGames
    let first: LaunchContext
    let second: LaunchContext
    var side: LinkedGames.Side

    func context(_ side: LinkedGames.Side) -> LaunchContext { side == .first ? first : second }
}

private struct GameplayPresentation: Identifiable {
    enum Kind {
        case library
        case quickPlay(UUID)
    }

    /// Kept when a linked game takes another's place, so the gameplay cover stays up.
    var id = UUID()
    let kind: Kind
    let runtime: any GameplayRuntime
    let autoResumePolicy: AutoResumePolicy
    let launchMessage: String?
    /// `DispatchTime` uptime when the Quick Play launch began.
    let firstFrameClock: UInt64?
    /// Where the game menu's Settings saves, or nil when the game's Build couldn't be read.
    let settings: GameplaySettingsTarget?
    /// The Build whose cheats the game menu's Cheats lists. Nil for Quick Play, which has none.
    let cheatsBuildID: UUID?
    /// Where prints are kept as they come out.
    let prints: GameplayPrints?
    /// Where recordings are kept when they stop.
    let recordings: GameplayRecordings?
    /// Where screenshots are kept when they're taken.
    let screenshots: GameplayScreenshots?
    /// The Game's title, or the Quick Play file's name, for naming shared captures.
    let gameName: String?
    /// The library game on screen. Nil for Quick Play.
    var context: LaunchContext?
    /// The ROM on screen.
    let imageSHA256: String?
    var launchState: ChosenState?
    var link: GameplayLink?
    var startsInFastForward = false
    /// Updated as the settings sheet changes them.
    var display: GameplayDisplaySettings

    var isQuickPlay: Bool {
        if case .quickPlay = kind { return true }
        return false
    }

    /// The library session of the game on screen.
    var session: EmulationSession? {
        link?.games.session(link?.side ?? .first) ?? runtime as? EmulationSession
    }
}

struct QuickPlayRequest {
    let url: URL
    let copiedSaveProfileID: UUID?
    var initialBattery: Data? = nil
    /// Where a shared recording is played on from.
    var initialState: Data? = nil
}

/// A state taken from a shared recording that the core in this version can't load.
struct RecordingStateError: LocalizedError {
    var errorDescription: String? {
        "This recording was made with a version of \(AppBrand.displayName) whose states this one can’t load. It can still be watched."
    }
}

private extension ControllerTheme {
    /// Nil follows the system.
    var colorScheme: ColorScheme? {
        switch self {
        case .matchSystem: nil
        case .classic: .light
        case .dark: .dark
        }
    }
}

/// A launch held back because its save was last written by another Build that may lay it out
/// differently.
/// A launch stopped because its Save Profile's save file doesn't match the hash recorded when it
/// was written.
private struct DamagedSaveLaunch {
    let context: LaunchContext
    let profileName: String
    let start: LaunchStart
}
