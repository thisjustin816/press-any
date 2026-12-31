import EmulationCore
import EmulationSession
import EmulatorApplication
import EmulatorDomain
import Foundation
import Importing
import SwiftUI
import UIKit
import XCTest
@testable import PressAny

@MainActor
final class SessionRestorationTests: XCTestCase {
    func testCrashOffersRecoveryWithoutStartingACoreAndStartNormallyKeepsCheckpoint() throws {
        let fixture = try makeLibrary()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let checkpoint = try insertState(.crashRecovery, in: fixture.container, context: fixture.context)
        try fixture.container.launchHistory.started(fixture.context)

        let reopened = try AppContainer(rootURL: fixture.root)
        XCTAssertEqual(try reopened.launchRestoration(), .recover(fixture.context, checkpoint))
        XCTAssertNil(reopened.activeSession)
        let recovery = reopened.prepareRecovery(context: fixture.context, checkpoint: checkpoint)
        XCTAssertEqual(recovery.autoState, checkpoint)
        XCTAssertEqual(recovery.session.state, .idle)
        try reopened.startNormallyAfterCrash()
        XCTAssertEqual(try reopened.launchRestoration(), .library)
        XCTAssertNotNil(try reopened.repositories.saveStates.fetchSaveState(id: checkpoint.id))
        XCTAssertEqual(try AppContainer(rootURL: fixture.root).launchRestoration(), .library)
    }

    func testSavedBackgroundSessionReopensThroughResumeGamesPolicy() throws {
        let fixture = try makeLibrary()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let state = try insertState(.auto, in: fixture.container, context: fixture.context)
        for policy in [AutoResumePolicy.always, .ask, .never] {
            try fixture.container.repositories.settings.set(policy, key: SettingKey.autoResumePolicy.rawValue, scope: .app)
            try fixture.container.launchHistory.backgroundSaved(fixture.context)
            let reopened = try AppContainer(rootURL: fixture.root)
            XCTAssertEqual(try reopened.launchRestoration(), .reopen(fixture.context))
            let launch = reopened.prepareLaunch(context: fixture.context)
            XCTAssertEqual(launch.policy, policy)
            XCTAssertEqual(launch.autoState, policy == .never ? nil : state)
            XCTAssertEqual(try AppContainer(rootURL: fixture.root).launchRestoration(), .library)
        }
        try fixture.container.launchHistory.closed()
        XCTAssertEqual(try AppContainer(rootURL: fixture.root).launchRestoration(), .library)
    }

    func testNeverKeepsOnlyASafeUndoPointForAnExplicitState() throws {
        let fixture = try makeLibrary()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let container = fixture.container
        let context = fixture.context
        try container.repositories.settings.set(AutoResumePolicy.never, key: SettingKey.autoResumePolicy.rawValue, scope: .app)
        let auto = try insertState(.auto, in: container, context: context)
        let start = LaunchStart.state(ChosenState(state: try insertState(.manual, in: container, context: context)))
        XCTAssertNil(container.prepareLaunch(context: context).autoState)
        let launch = container.prepareLaunch(context: context, start: start)
        XCTAssertEqual(launch.policy, .never)
        XCTAssertEqual(launch.autoState, auto)
        var profile = try XCTUnwrap(container.repositories.saveProfiles.fetchSaveProfile(id: context.saveProfileID))
        profile.modifiedAt = auto.createdAt.addingTimeInterval(1)
        try container.repositories.saveProfiles.updateSaveProfile(profile)
        XCTAssertNil(container.prepareLaunch(context: context, start: start).autoState)
    }

    func testAReopenedSessionCarriesOnTheRecordingItWasMakingOnlyWhenItResumesFromItsAutoState() async throws {
        for resume in [true, false] {
            let fixture = try makeLibrary()
            defer { try? FileManager.default.removeItem(at: fixture.root) }
            let id = UUID()
            let url = try fixture.container.recordingCaptures.beginRecording(
                id: id, gameID: fixture.context.gameID, buildID: fixture.context.buildID,
                saveProfileID: fixture.context.saveProfileID, startedAt: Date()
            )
            try Self.recording().write(to: url)
            let playing = fixture.container.prepareLaunch(context: fixture.context)
            _ = try fixture.container.start(playing, resume: false)
            // The Auto State the reopen restores, written as the app goes to the background.
            try playing.session.background()

            let reopened = try AppContainer(rootURL: fixture.root)
            _ = await reopened.backgroundMaintenance?.result
            XCTAssertNil(try reopened.repositories.captures.fetchCapture(id: id), "launch recovery leaves it for the reopened game")
            XCTAssertEqual(try reopened.launchRestoration(), .reopen(fixture.context))
            let started = try reopened.start(reopened.prepareLaunch(context: fixture.context), resume: resume)
            defer { reopened.stopActiveSession(createAutoState: false) }

            if resume {
                guard case .restored = started.restore else { return XCTFail("the Auto State wasn't restored") }
                XCTAssertEqual(started.continuedRecording?.id, id)
                XCTAssertEqual(started.continuedRecording?.fileURL, url)
                XCTAssertNil(try reopened.repositories.captures.fetchCapture(id: id))
            } else {
                XCTAssertNil(started.continuedRecording, "Start Over keeps it closed in Captures")
                let deadline = Date().addingTimeInterval(5)
                while try reopened.repositories.captures.fetchCapture(id: id) == nil, Date() < deadline {
                    try await Task.sleep(nanoseconds: 20_000_000)
                }
                XCTAssertNotNil(try reopened.repositories.captures.fetchCapture(id: id))
            }
        }
    }

    /// A short recording, as one left open has once its chunk is written.
    private static func recording() throws -> Data {
        let recorder = GameplayRecorder(header: GameplayRecordingHeader(sampleRate: 48_000), recentNanoseconds: 0)
        var file = try recorder.start(includingRecent: false)
        for n in 0..<3 {
            file.append(try recorder.append(RecordedFrame(
                video: EmulatorVideoFrame(width: 1, height: 1, bgra8888: Data([UInt8(n), 0, 0, 255]), emulatedNanoseconds: 16_742_706),
                input: EmulatorInputState(), samples: [], state: n == 0 ? Data([1]) : nil
            )))
        }
        return file + (try recorder.finishChunk())
    }

    func testRootShowsRecoveryChoicesWithoutOpeningTheGame() throws {
        let fixture = try makeLibrary()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        _ = try insertState(.crashRecovery, in: fixture.container, context: fixture.context)
        try fixture.container.launchHistory.started(fixture.context)
        let (window, host) = try showRoot(fixture.container)
        defer { window.isHidden = true }
        let alert = try waitForAlert(on: host)
        XCTAssertEqual(alert.title, "Recover Session?")
        XCTAssertEqual(alert.actions.compactMap(\.title), ["Recover Session", "Start Normally"])
        XCTAssertNil(fixture.container.activeSession)
    }

    func testRootReopensSavedBackgroundSessionWithResumeGamesAsk() throws {
        let fixture = try makeLibrary()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        _ = try insertState(.auto, in: fixture.container, context: fixture.context)
        try fixture.container.repositories.settings.set(AutoResumePolicy.ask, key: SettingKey.autoResumePolicy.rawValue, scope: .app)
        try fixture.container.launchHistory.backgroundSaved(fixture.context)
        let (window, host) = try showRoot(fixture.container)
        defer { window.isHidden = true }
        let alert = try waitForAlert(on: host)
        XCTAssertEqual(alert.title, "Resume where you left off?")
        XCTAssertEqual(alert.actions.compactMap(\.title), ["Resume", "Start Over"])
        XCTAssertNil(fixture.container.activeSession)
        XCTAssertNil(try fixture.container.launchHistory.context())
    }

    private func showRoot(_ container: AppContainer) throws -> (UIWindow, UIViewController) {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        let host = UIHostingController(rootView: RootView(bootstrap: AppBootstrap(container: container)))
        window.rootViewController = host
        window.makeKeyAndVisible()
        return (window, host)
    }

    private func waitForAlert(on host: UIViewController) throws -> UIAlertController {
        let deadline = Date().addingTimeInterval(3)
        while host.presentedViewController == nil, Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
        return try XCTUnwrap(host.presentedViewController as? UIAlertController)
    }

    func testDeletedBuildDoesNotReopen() throws {
        let fixture = try makeLibrary()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        try fixture.container.launchHistory.backgroundSaved(fixture.context)
        try fixture.container.libraryDeletion.delete(fixture.container.libraryDeletion.planBuildDeletion(buildID: fixture.context.buildID))
        XCTAssertEqual(try AppContainer(rootURL: fixture.root).launchRestoration(), .library)
    }

    func testProfileStateListHidesCheckpoint() throws {
        let fixture = try makeLibrary()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        _ = try insertState(.crashRecovery, in: fixture.container, context: fixture.context)
        let manual = try insertState(.manual, in: fixture.container, context: fixture.context)
        let container = fixture.container
        let model = SaveStatesViewModel(
            profile: try XCTUnwrap(container.repositories.saveProfiles.fetchSaveProfile(id: fixture.context.saveProfileID)),
            repository: container.repositories.saveStates, builds: container.repositories.builds,
            assets: container.repositories.assets, fileStore: container.fileStore, deletion: container.libraryDeletion
        )
        XCTAssertEqual(model.states, [manual])
    }

    func testTappingAStatePlaysItAndAsksFirstWhenItIsOlderThanTheSave() throws {
        let fixture = try makeLibrary()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let container = fixture.container
        var profile = try XCTUnwrap(container.repositories.saveProfiles.fetchSaveProfile(id: fixture.context.saveProfileID))
        let state = try insertState(.manual, in: container, context: fixture.context)
        var played: [ChosenState] = []
        var needed: HardwareFamily?
        func model() -> SaveStatesViewModel {
            SaveStatesViewModel(
                profile: profile, repository: container.repositories.saveStates, builds: container.repositories.builds,
                assets: container.repositories.assets, fileStore: container.fileStore, deletion: container.libraryDeletion,
                hardwareFamilyNeeded: { _ in needed }, onPlay: { played.append($0) }
            )
        }
        profile.modifiedAt = state.createdAt
        let current = model()
        current.play(state)
        XCTAssertEqual(played, [ChosenState(state: state)])
        XCTAssertNil(current.olderState)

        profile.modifiedAt = state.createdAt.addingTimeInterval(1)
        let older = model()
        older.play(state)
        XCTAssertEqual(older.olderState, state)
        XCTAssertEqual(played.count, 1, "nothing plays until the player answers")
        older.playOlderState(state)
        XCTAssertEqual(played.last, ChosenState(state: state, replacesNewerSave: true))

        needed = .gameBoyColor
        let other = model()
        other.play(state)
        XCTAssertEqual(played.count, 2)
        XCTAssertNil(other.olderState)
        XCTAssertTrue(try XCTUnwrap(other.errorMessage).hasPrefix("Couldn’t load that state."))
    }

    func testSaveStateSelectionPlansOnlySelectedVisibleStatesAndExitsWhenEmpty() throws {
        let fixture = try makeLibrary()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let container = fixture.container
        let checkpoint = try insertState(.crashRecovery, in: container, context: fixture.context)
        let first = try insertState(.manual, in: container, context: fixture.context)
        let second = try insertState(.manual, in: container, context: fixture.context)
        let model = SaveStatesViewModel(
            profile: try XCTUnwrap(container.repositories.saveProfiles.fetchSaveProfile(id: fixture.context.saveProfileID)),
            repository: container.repositories.saveStates, builds: container.repositories.builds,
            assets: container.repositories.assets, fileStore: container.fileStore, deletion: container.libraryDeletion
        )
        model.selection.toggleMode()
        model.selection.toggle(first.id)
        model.requestSelectedDeletion()
        XCTAssertEqual(try XCTUnwrap(model.pendingBatchDeletion).items.map { $0.target.id }, [first.id])
        XCTAssertEqual(model.states.count, 2)
        model.selection.toggleMode()
        XCTAssertTrue(model.selection.ids.isEmpty)
        model.selection.toggleMode()
        model.selection.toggle(first.id)
        model.selection.toggle(second.id)
        model.requestSelectedDeletion()
        model.confirm(try XCTUnwrap(model.pendingBatchDeletion))
        XCTAssertTrue(model.states.isEmpty)
        XCTAssertFalse(model.selection.isSelecting)
        XCTAssertTrue(model.selection.ids.isEmpty)
        XCTAssertNotNil(try container.repositories.saveStates.fetchSaveState(id: checkpoint.id))
        XCTAssertEqual(try container.libraryDeletion.recentlyDeleted().count, 2)
    }

    func testSaveStateSelectionDropsAnExternallyDeletedStateOnReload() throws {
        let fixture = try makeLibrary()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let container = fixture.container
        let state = try insertState(.manual, in: container, context: fixture.context)
        let model = SaveStatesViewModel(
            profile: try XCTUnwrap(container.repositories.saveProfiles.fetchSaveProfile(id: fixture.context.saveProfileID)),
            repository: container.repositories.saveStates, builds: container.repositories.builds,
            assets: container.repositories.assets, fileStore: container.fileStore, deletion: container.libraryDeletion
        )
        model.selection.toggleMode()
        model.selection.toggle(state.id)
        try container.libraryDeletion.delete(container.libraryDeletion.planStateDeletion(stateID: state.id))
        model.reload()
        XCTAssertFalse(model.selection.isSelecting)
        XCTAssertTrue(model.selection.ids.isEmpty)
    }

    private func makeLibrary() throws -> (root: URL, container: AppContainer, context: LaunchContext) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let container = try AppContainer(rootURL: root)
        let file = root.appendingPathComponent("Example.gb")
        try Data(repeating: 0, count: 0x8000).write(to: file)
        let coordinator = ImportCoordinator(analyzer: container.importAnalyzer, committer: container.importCommitter, assetStore: container.fileStore)
        let review = ImportReviewViewModel(analysis: try coordinator.analyzeROM(at: file), games: [], coordinator: coordinator)
        let build = try review.commit().build
        let profile = try container.createBlankSaveProfile.execute(gameID: build.gameID, name: "Main")
        return (root, container, LaunchContext(gameID: build.gameID, buildID: build.id, saveProfileID: profile.id))
    }

    private func insertState(_ kind: SaveStateKind, in container: AppContainer, context: LaunchContext) throws -> SaveState {
        let id = UUID()
        let payload = Data([1, 2, 3])
        let url = container.fileStore.stateURL(stateID: id)
        try container.fileStore.writeDataAtomically(payload, to: url)
        let asset = ManagedAsset(
            id: UUID(), kind: .saveState, storageClass: .userData,
            contentSHA256: container.fileStore.hashData(payload), byteLength: Int64(payload.count),
            relativePath: try container.fileStore.managedRelativePath(for: url), integrityStatus: .verified, createdAt: Date()
        )
        try container.repositories.assets.insertAsset(asset)
        let state = SaveState(
            id: id, buildID: context.buildID, saveProfileID: context.saveProfileID,
            core: .init(identifier: "sameboy", version: "1.0.3"), stateSerializationVersion: "test",
            stateAssetID: asset.id, kind: kind, autoSequence: kind == .auto ? 1 : nil,
            playtimeSeconds: 60, createdAt: Date(timeIntervalSince1970: ceil(Date().timeIntervalSince1970) + 1)
        )
        try container.repositories.saveStates.insertSaveState(state)
        return state
    }
}
