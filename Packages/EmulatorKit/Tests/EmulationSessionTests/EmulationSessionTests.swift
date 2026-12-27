import AssetStorage
import EmulationCore
import EmulatorKitTestSupport
import EmulatorApplication
import EmulatorDomain
import Foundation
import XCTest
import Testing
@testable import EmulationSession

final class EmulationSessionTests: XCTestCase {
    func testPrinterOutputIsOwnedByTheActiveLibrarySession() throws {
        let harness = try SessionHarness.make()
        defer { try? FileManager.default.removeItem(at: harness.store.rootURL) }
        let session = harness.makeSession()
        XCTAssertFalse(session.supportsPrinter)
        try session.start(context: harness.contextA)
        let core = try XCTUnwrap(harness.factory.cores.last)
        XCTAssertTrue(session.supportsPrinter)
        try session.setPrinterConnected(true)
        XCTAssertTrue(core.printerConnected)
        let print = try PrinterOutput(height: 1, luminance: Data(count: 160), topMargin: 1, bottomMargin: 3, exposure: 64)
        core.printerOutput = [print]
        core.printerActivity = .printing
        XCTAssertEqual(try session.printerActivity(), .printing)
        try session.pause()
        XCTAssertEqual(try session.drainPrinterOutput(), [print])
        XCTAssertEqual(try session.drainPrinterOutput(), [])
        try session.setPrinterConnected(false)
        XCTAssertFalse(core.printerConnected)
        try session.stop()
        XCTAssertFalse(session.supportsPrinter)
    }

    func testCameraFramesReachTheActiveCoreWhileRunningOrPaused() throws {
        let harness = try SessionHarness.make()
        defer { try? FileManager.default.removeItem(at: harness.store.rootURL) }
        let session = harness.makeSession()
        XCTAssertFalse(session.hasCamera)
        try session.start(context: harness.contextA)
        let core = try XCTUnwrap(harness.factory.cores.last)
        XCTAssertFalse(session.hasCamera)
        core.hasCamera = true
        XCTAssertTrue(session.hasCamera)
        let frame = try CameraFrame(luminance: Data(repeating: 99, count: 128 * 112))
        try session.setCameraFrame(frame)
        XCTAssertEqual(core.cameraFrame, frame)
        try session.pause()
        try session.setCameraFrame(nil)
        XCTAssertNil(core.cameraFrame)
        try session.stop(createAutoState: false)
        XCTAssertFalse(session.hasCamera)
        XCTAssertThrowsError(try session.setCameraFrame(frame))
    }

    func testTimedStatesHandleClockChangesWithoutCatchUpWrites() throws {
        let h = try SessionHarness.make()
        defer { try? FileManager.default.removeItem(at: h.store.rootURL) }
        let clock = TimedStateClock()
        let settings = InMemorySettingsStore()
        try settings.set(TimedStates.oneMinute, key: SettingKey.timedStates.rawValue, scope: .app)
        let session = h.makeSession(settings: SettingsResolver(store: settings), writesTimedStates: { true }, clock: { clock.now })
        try session.start(context: h.contextA)
        clock.advance(600)
        XCTAssertTrue(try session.saveTimedStateIfDue())
        XCTAssertEqual(try session.saveStates().count, 1, "late polls write once")
        XCTAssertFalse(try session.saveTimedStateIfDue())
        clock.advance(-3_600)
        XCTAssertFalse(try session.saveTimedStateIfDue())
        clock.advance(59)
        XCTAssertFalse(try session.saveTimedStateIfDue())
        clock.advance(1)
        XCTAssertTrue(try session.saveTimedStateIfDue(), "a backward clock starts a new interval")
    }

    func testTimedStatesResolveEveryScopeAndResetAfterAFrameHold() throws {
        let h = try SessionHarness.make()
        defer { try? FileManager.default.removeItem(at: h.store.rootURL) }
        let clock = TimedStateClock()
        let settings = InMemorySettingsStore()
        let resolver = SettingsResolver(store: settings)
        let scopes: [SettingsScope] = [.app, .system(.gameBoyColor), .game(h.game.id), .build(h.buildA.id)]
        let choices: [TimedStates] = [.tenMinutes, .fiveMinutes, .twoMinutes, .oneMinute]
        let session = h.makeSession(settings: resolver, writesTimedStates: { true }, clock: { clock.now })
        try session.start(context: h.contextA)
        for (scope, choice) in zip(scopes, choices) {
            try settings.set(choice, key: SettingKey.timedStates.rawValue, scope: scope)
            XCTAssertEqual(try resolver.decode(TimedStates.self, key: SettingKey.timedStates.rawValue,
                system: .gameBoyColor, gameID: h.game.id, buildID: h.buildA.id), choice)
        }
        clock.advance(50)
        session.resetTimedStateInterval()
        clock.advance(59)
        XCTAssertFalse(try session.saveTimedStateIfDue())
        clock.advance(1)
        XCTAssertTrue(try session.saveTimedStateIfDue())
        try settings.removeValue(key: SettingKey.timedStates.rawValue, scope: .build(h.buildA.id))
        session.resetTimedStateInterval()
        clock.advance(60)
        XCTAssertFalse(try session.saveTimedStateIfDue(), "Game overrides System and App")
        clock.advance(60)
        XCTAssertTrue(try session.saveTimedStateIfDue())
    }

    func testTimedStateFailureRetriesAndBatteryFailureStillKeepsProgress() throws {
        let h = try SessionHarness.make(seedBattery: Data([1]))
        defer { try? FileManager.default.removeItem(at: h.store.rootURL) }
        let clock = TimedStateClock()
        let settings = InMemorySettingsStore()
        try settings.set(TimedStates.oneMinute, key: SettingKey.timedStates.rawValue, scope: .app)
        let session = h.makeSession(settings: SettingsResolver(store: settings), writesTimedStates: { true }, clock: { clock.now })
        try session.start(context: h.contextA)
        try XCTUnwrap(h.factory.cores.last).writeBattery(Data([9]))
        try h.breakSaveDirectory()
        clock.advance(60)
        XCTAssertTrue(try session.saveTimedStateIfDue())
        let state = try XCTUnwrap(session.saveStates().first)
        XCTAssertTrue(state.isTimed)
        XCTAssertEqual(try session.resumableAutoState(for: h.contextA), state)
        try h.repairSaveDirectory()
        let stateDirectory = h.store.stateURL(stateID: UUID()).deletingLastPathComponent()
        try FileManager.default.removeItem(at: stateDirectory)
        try Data().write(to: stateDirectory)
        clock.advance(60)
        XCTAssertThrowsError(try session.saveTimedStateIfDue())
        try FileManager.default.removeItem(at: stateDirectory)
        XCTAssertTrue(try session.saveTimedStateIfDue(), "the failed write did not consume the interval")
    }

    func testTimedStatesUseRunningWallTimeAndRestartAfterResume() throws {
        let h = try SessionHarness.make(seedBattery: Data([1]))
        defer { try? FileManager.default.removeItem(at: h.store.rootURL) }
        let clock = TimedStateClock()
        let settings = InMemorySettingsStore()
        try settings.set(TimedStates.oneMinute, key: SettingKey.timedStates.rawValue, scope: .app)
        let session = h.makeSession(settings: SettingsResolver(store: settings), writesTimedStates: { true }, clock: { clock.now })
        try session.start(context: h.contextA)
        clock.advance(59)
        XCTAssertFalse(try session.saveTimedStateIfDue())
        try XCTUnwrap(h.factory.cores.last).writeBattery(Data([9]))
        clock.advance(1)
        XCTAssertTrue(try session.saveTimedStateIfDue())
        let first = try XCTUnwrap(session.saveStates().first)
        XCTAssertEqual(first.kind, .auto)
        XCTAssertTrue(first.isTimed)
        XCTAssertEqual(try h.batteryData(of: h.profile), Data([9]))
        XCTAssertEqual(try session.resumableAutoState(for: h.contextA), first)
        XCTAssertFalse(try session.saveTimedStateIfDue())
        clock.advance(50)
        try session.pause()
        clock.advance(600)
        XCTAssertFalse(try session.saveTimedStateIfDue())
        try session.resume()
        clock.advance(59)
        XCTAssertFalse(try session.saveTimedStateIfDue())
        clock.advance(1)
        XCTAssertTrue(try session.saveTimedStateIfDue())
        try session.background()
        let before = try session.saveStates()
        clock.advance(600)
        XCTAssertFalse(try session.saveTimedStateIfDue())
        XCTAssertEqual(try session.saveStates(), before)
        XCTAssertTrue(try session.foreground(policy: .always))
        clock.advance(59)
        XCTAssertFalse(try session.saveTimedStateIfDue())
        clock.advance(1)
        XCTAssertTrue(try session.saveTimedStateIfDue())
    }

    func testTimedStatesOffAndPlusRevocationKeepExistingStates() throws {
        let h = try SessionHarness.make()
        defer { try? FileManager.default.removeItem(at: h.store.rootURL) }
        let clock = TimedStateClock()
        let settings = InMemorySettingsStore()
        let session = h.makeSession(settings: SettingsResolver(store: settings), writesTimedStates: { clock.owned }, clock: { clock.now })
        try session.start(context: h.contextA)
        clock.advance(600)
        XCTAssertFalse(try session.saveTimedStateIfDue(), "unset is Off")
        try settings.set(TimedStates.off, key: SettingKey.timedStates.rawValue, scope: .app)
        XCTAssertFalse(try session.saveTimedStateIfDue())
        try settings.set(TimedStates.oneMinute, key: SettingKey.timedStates.rawValue, scope: .app)
        clock.setOwned(false)
        clock.advance(600)
        XCTAssertFalse(try session.saveTimedStateIfDue())
        XCTAssertTrue(try session.saveStates().isEmpty)
        clock.setOwned(true)
        try session.resume()
        clock.advance(60)
        XCTAssertTrue(try session.saveTimedStateIfDue())
        let before = try session.saveStates()
        clock.setOwned(false)
        clock.advance(600)
        XCTAssertFalse(try session.saveTimedStateIfDue())
        XCTAssertEqual(try session.saveStates(), before)
        XCTAssertEqual(try SettingsResolver(store: settings).appValue(TimedStates.self, key: .timedStates), .oneMinute)
    }

    func testTimedStatesFastForwardAndAllIntervals() throws {
        for interval in TimedStates.allCases where interval != .off {
            let h = try SessionHarness.make()
            defer { try? FileManager.default.removeItem(at: h.store.rootURL) }
            let clock = TimedStateClock()
            let settings = InMemorySettingsStore()
            try settings.set(interval, key: SettingKey.timedStates.rawValue, scope: .app)
            let session = h.makeSession(settings: SettingsResolver(store: settings), writesTimedStates: { true }, clock: { clock.now })
            try session.start(context: h.contextA)
            try session.setSpeed(.multiplier(8))
            for _ in 0..<4_000 { _ = try session.stepFrame() }
            XCTAssertFalse(try session.saveTimedStateIfDue(), "emulated time cannot make a timed state due")
            clock.advance(Double(interval.rawValue * 60) - 1)
            XCTAssertFalse(try session.saveTimedStateIfDue())
            try session.setSpeed(.unlimited)
            clock.advance(1)
            XCTAssertTrue(try session.saveTimedStateIfDue())
            clock.advance(Double(interval.rawValue * 60))
            XCTAssertTrue(try session.saveTimedStateIfDue())
        }
    }

    func testTimedStatesShareAutoRetentionAndKeepPins() throws {
        for keep in KeepAutoStates.allCases {
            let h = try SessionHarness.make()
            defer { try? FileManager.default.removeItem(at: h.store.rootURL) }
            let clock = TimedStateClock()
            let settings = InMemorySettingsStore()
            try settings.set(TimedStates.oneMinute, key: SettingKey.timedStates.rawValue, scope: .app)
            try settings.set(keep, key: SettingKey.keepAutoStates.rawValue, scope: .app)
            let session = h.makeSession(settings: SettingsResolver(store: settings), writesTimedStates: { true }, clock: { clock.now })
            try session.start(context: h.contextA)
            clock.advance(60)
            XCTAssertTrue(try session.saveTimedStateIfDue())
            var pinned = try XCTUnwrap(session.saveStates().first)
            pinned.isPinned = true
            try h.states.updateSaveState(pinned)
            _ = try session.saveAutoState()
            for _ in 0..<(keep.rawValue + 1) {
                clock.advance(60)
                XCTAssertTrue(try session.saveTimedStateIfDue())
            }
            XCTAssertEqual(try session.saveStates().filter { !$0.isPinned }.count, keep.rawValue)
            XCTAssertEqual(try h.states.fetchSaveState(id: pinned.id), pinned)
        }
    }

    func testQuickSaveFlushesTheBatteryAndQuickLoadKeepsANewerSave() throws {
        let harness = try SessionHarness.make(seedBattery: Data([1]))
        let session = harness.makeSession(thumbnails: FrameSizeEncoder())
        try session.start(context: harness.contextA)
        let core = try XCTUnwrap(harness.factory.cores.last)
        core.writeBattery(Data([2]))
        let frame = try session.stepFrame()
        let quick = try session.saveQuickState()
        XCTAssertEqual(quick.displayName, "Quick Save")
        XCTAssertEqual(session.thumbnailData(for: quick), FrameSizeEncoder.bytes(of: frame))
        XCTAssertEqual(try harness.batteryData(of: harness.profile), Data([2]))
        XCTAssertFalse(try session.loadingWouldRollBackSave(quick))
        core.writeBattery(Data([3]))
        XCTAssertTrue(try session.loadingWouldRollBackSave(quick))

        let copy = try XCTUnwrap(session.loadStateKeepingCopy(quick))

        XCTAssertEqual(try harness.batteryData(of: copy), Data([3]))
        XCTAssertEqual(try core.persistentSaveData(), Data([2]))
        try session.loadState(quick)
        XCTAssertEqual(try core.persistentSaveData(), Data([2]))
    }

    func testAutoResumeAndCrashRecoveryIgnoreQuickAndSlotStates() throws {
        let harness = try SessionHarness.make()
        let history = SessionLaunchHistory(store: InMemorySettingsStore())
        let session = harness.makeSession(history: history)
        try session.start(context: harness.contextA)
        let quick = try session.saveQuickState()
        XCTAssertNil(try session.resumableAutoState(for: harness.contextA))
        XCTAssertEqual(try history.launchAction(checkpoint: quick), .library)
        let slot = try session.saveSlotState(slot: 2)
        XCTAssertNil(try session.resumableAutoState(for: harness.contextA))
        XCTAssertEqual(try history.launchAction(checkpoint: slot), .library)

        let auto = try session.saveAutoState()
        for _ in 0..<3584 { _ = try session.stepFrame() }
        XCTAssertTrue(try session.saveCrashRecoveryIfDue())
        let checkpoint = try XCTUnwrap(harness.states.fetchSaveStates(buildID: harness.buildA.id, saveProfileID: harness.profile.id)
            .first { $0.kind == .crashRecovery })
        let newerQuick = try session.saveQuickState()
        XCTAssertEqual(try session.resumableAutoState(for: harness.contextA), auto)
        let newerSlot = try session.saveSlotState(slot: 2)
        XCTAssertEqual(try history.launchAction(checkpoint: newerSlot), .library)
        XCTAssertEqual(try session.resumableAutoState(for: harness.contextA), auto)
        XCTAssertEqual(try history.launchAction(checkpoint: newerQuick), .library)
        XCTAssertEqual(try history.launchAction(checkpoint: checkpoint), .recover(harness.contextA, checkpoint))
        XCTAssertEqual(try session.saveStates().filter { $0.kind == .quick }, [newerQuick])
        XCTAssertFalse(try session.saveStates().contains { $0.kind == .crashRecovery })
        for _ in 0..<7 { _ = try session.saveAutoState() }
        XCTAssertEqual(try session.saveStates().filter { $0.kind == .quick }, [newerQuick])
        XCTAssertEqual(try session.saveStates().filter { $0.kind == .auto }.count, 5)
    }

    func testIntactPersistentSaveLoadsWithItsRecordedHash() throws {
        let harness = try SessionHarness.make(seedBattery: Data([1, 2, 3]))
        let service = PersistentSaveService(profiles: harness.profiles, assets: harness.assets, assetStore: harness.store)

        XCTAssertEqual(try service.loadPersistentSave(for: harness.profile), Data([1, 2, 3]))
        let asset = try XCTUnwrap(harness.assets.fetchAsset(id: try XCTUnwrap(harness.profile.persistentSaveAssetID)))
        XCTAssertEqual(asset.integrityStatus, .verified)
    }

    func testDamagedPersistentSaveIsRejectedMarkedAndKept() throws {
        try assertDamagedPersistentSaveIsRejected(markingFails: false)
    }

    func testDamagedPersistentSaveIsRejectedEvenWhenMarkingFails() throws {
        try assertDamagedPersistentSaveIsRejected(markingFails: true)
    }

    private func assertDamagedPersistentSaveIsRejected(markingFails: Bool) throws {
        let harness = try SessionHarness.make(seedBattery: Data([1, 2, 3]))
        let asset = try XCTUnwrap(harness.assets.fetchAsset(id: try XCTUnwrap(harness.profile.persistentSaveAssetID)))
        let url = try harness.store.managedURL(relativePath: asset.relativePath)
        let damaged = Data([9, 8, 7])
        try harness.store.writeDataAtomically(damaged, to: url)
        let assets: any ManagedAssetRepository = markingFails
            ? RefusingAssetUpdateRepository(inner: harness.assets) : harness.assets
        let service = PersistentSaveService(profiles: harness.profiles, assets: assets, assetStore: harness.store)
        var loaded: Data?

        XCTAssertThrowsError(loaded = try service.loadPersistentSave(for: harness.profile)) { error in
            XCTAssertEqual(error as? PersistentSaveServiceError, .hashMismatch(
                assetID: asset.id, expected: asset.contentSHA256, actual: harness.store.hashData(damaged)
            ))
            XCTAssertEqual(error.localizedDescription, "This Save Profile's save file is damaged, so the game didn't start. The file was kept.")
        }

        XCTAssertNil(loaded)
        XCTAssertEqual(try harness.store.readData(at: url), damaged)
        var expectedAsset = asset
        if !markingFails { expectedAsset.integrityStatus = .corrupt }
        XCTAssertEqual(try harness.assets.fetchAsset(id: asset.id), expectedAsset)
        XCTAssertEqual(try harness.profiles.fetchSaveProfile(id: harness.profile.id), harness.profile)
    }

    func testDamagedPersistentSaveStopsLaunchBeforeCreatingACore() throws {
        let harness = try SessionHarness.make(seedBattery: Data([1, 2, 3]))
        let asset = try XCTUnwrap(harness.assets.fetchAsset(id: try XCTUnwrap(harness.profile.persistentSaveAssetID)))
        let url = try harness.store.managedURL(relativePath: asset.relativePath)
        let damaged = Data([9, 8, 7])
        try harness.store.writeDataAtomically(damaged, to: url)
        let session = harness.makeSession()

        XCTAssertThrowsError(try session.start(context: harness.contextA)) { error in
            XCTAssertEqual(error as? PersistentSaveServiceError, .hashMismatch(
                assetID: asset.id, expected: asset.contentSHA256, actual: harness.store.hashData(damaged)
            ))
        }
        XCTAssertEqual(session.state, .idle)
        XCTAssertTrue(harness.factory.cores.isEmpty)
        try session.stop()
        XCTAssertEqual(try harness.store.readData(at: url), damaged)
        XCTAssertEqual(try harness.assets.fetchAsset(id: asset.id)?.integrityStatus, .corrupt)
    }

    func testAcceptingADamagedSaveKeepsACopyAndLetsTheGameStart() throws {
        let harness = try SessionHarness.make(seedBattery: Data([1, 2, 3]))
        let asset = try XCTUnwrap(harness.assets.fetchAsset(id: try XCTUnwrap(harness.profile.persistentSaveAssetID)))
        let url = try harness.store.managedURL(relativePath: asset.relativePath)
        let found = Data([9, 8, 7])
        try harness.store.writeDataAtomically(found, to: url)
        XCTAssertThrowsError(try harness.makeSession().start(context: harness.contextA))

        let copy = try XCTUnwrap(AcceptDamagedSave(profiles: harness.profiles, assets: harness.assets, assetStore: harness.store)
            .execute(profileID: harness.profile.id))
        XCTAssertEqual(copy.safetyCopyKind, .beforePlaying)

        XCTAssertEqual(copy.displayName, "\(harness.profile.displayName) before playing")
        let copyAsset = try XCTUnwrap(harness.assets.fetchAsset(id: try XCTUnwrap(copy.persistentSaveAssetID)))
        XCTAssertEqual(try harness.store.readData(at: harness.store.managedURL(relativePath: copyAsset.relativePath)), found)
        let accepted = try XCTUnwrap(harness.assets.fetchAsset(id: asset.id))
        XCTAssertEqual(accepted.contentSHA256, harness.store.hashData(found))
        XCTAssertEqual(accepted.byteLength, Int64(found.count))
        XCTAssertEqual(accepted.integrityStatus, .verified)
        XCTAssertEqual(try harness.store.readData(at: url), found, "accepting changes the record, not the file")

        let session = harness.makeSession()
        try session.start(context: harness.contextA)
        XCTAssertEqual(session.state, .running(harness.contextA))
        try session.stop()
    }

    func testAFailedAcceptLeavesNoCopyBehind() throws {
        let harness = try SessionHarness.make(seedBattery: Data([1, 2, 3]))
        let asset = try XCTUnwrap(harness.assets.fetchAsset(id: try XCTUnwrap(harness.profile.persistentSaveAssetID)))
        try harness.store.writeDataAtomically(Data([9, 8, 7]), to: harness.store.managedURL(relativePath: asset.relativePath))
        let profilesBefore = try harness.profiles.fetchSaveProfiles(gameID: harness.profile.gameID)

        XCTAssertThrowsError(try AcceptDamagedSave(
            profiles: harness.profiles,
            assets: RefusingAssetUpdateRepository(inner: harness.assets),
            assetStore: harness.store
        ).execute(profileID: harness.profile.id))

        XCTAssertEqual(try harness.profiles.fetchSaveProfiles(gameID: harness.profile.gameID), profilesBefore)
        XCTAssertEqual(try harness.assets.fetchAsset(id: asset.id), asset)
    }

    func testIntactStateLoadsWithItsRecordedHash() throws {
        let harness = try SessionHarness.make()
        let service = SaveStateService(states: harness.states, assets: harness.assets, assetStore: harness.store)
        let worker = SessionWorker(core: FakeEmulatorCore())
        try worker.perform { try $0.loadPersistentSave(Data([1, 2, 3])) }
        let state = try service.save(worker: worker, context: harness.contextA, kind: .manual, playtimeSeconds: 0)
        try worker.perform { try $0.loadPersistentSave(Data([9])) }

        try service.load(state, worker: worker, context: harness.contextA)

        XCTAssertEqual(try worker.perform { try $0.persistentSaveData() }, Data([1, 2, 3]))
        XCTAssertEqual(try harness.assets.fetchAsset(id: state.stateAssetID)?.integrityStatus, .verified)
    }

    func testAStateFromAReplacedCoreVersionLoadsAndAnotherCoresDoesNot() throws {
        let harness = try SessionHarness.make()
        let service = SaveStateService(states: harness.states, assets: harness.assets, assetStore: harness.store)
        let old = CoreDescriptor(identifier: "sameboy", version: "1.0.3")
        let oldWorker = SessionWorker(core: FakeEmulatorCore(descriptor: old))
        try oldWorker.perform { try $0.loadPersistentSave(Data([1, 2, 3])) }
        let state = try service.save(worker: oldWorker, context: harness.contextA, kind: .manual, playtimeSeconds: 0)

        let replacement = SessionWorker(core: FakeEmulatorCore(
            descriptor: CoreDescriptor(identifier: "sameboy", version: "1.0.4"), replacedDescriptors: [old]
        ))
        try service.load(state, worker: replacement, context: harness.contextA)
        XCTAssertEqual(try replacement.perform { try $0.persistentSaveData() }, Data([1, 2, 3]))

        let unrelated = SessionWorker(core: FakeEmulatorCore(descriptor: CoreDescriptor(identifier: "sameboy", version: "1.0.4")))
        XCTAssertThrowsError(try service.load(state, worker: unrelated, context: harness.contextA)) {
            XCTAssertEqual($0 as? SaveStateServiceError, .coreMismatch(expected: old, actual: CoreDescriptor(identifier: "sameboy", version: "1.0.4")))
        }
    }

    func testDamagedStateIsRejectedBeforeDeserializationMarkedAndKept() throws {
        try assertDamagedStateIsRejected(markingFails: false)
    }

    func testDamagedStateIsRejectedBeforeDeserializationEvenWhenMarkingFails() throws {
        try assertDamagedStateIsRejected(markingFails: true)
    }

    private func assertDamagedStateIsRejected(markingFails: Bool) throws {
        let harness = try SessionHarness.make()
        let writer = SaveStateService(states: harness.states, assets: harness.assets, assetStore: harness.store)
        let worker = SessionWorker(core: FakeEmulatorCore())
        try worker.perform { try $0.loadPersistentSave(Data([1, 2, 3])) }
        let state = try writer.save(worker: worker, context: harness.contextA, kind: .manual, playtimeSeconds: 0)
        let asset = try XCTUnwrap(harness.assets.fetchAsset(id: state.stateAssetID))
        let url = try harness.store.managedURL(relativePath: asset.relativePath)
        let damaged = try worker.perform { core in
            try core.loadPersistentSave(Data([9]))
            return try core.serializeState()
        }
        try harness.store.writeDataAtomically(damaged, to: url)
        try worker.perform { core in
            try core.loadPersistentSave(Data([2]))
            (core as! FakeEmulatorCore).failsNextStateLoadPartway = true
        }
        let assets: any ManagedAssetRepository = markingFails
            ? RefusingAssetUpdateRepository(inner: harness.assets) : harness.assets
        let service = SaveStateService(states: harness.states, assets: assets, assetStore: harness.store)

        XCTAssertThrowsError(try service.load(state, worker: worker, context: harness.contextA)) { error in
            XCTAssertEqual(error as? SaveStateServiceError, .hashMismatch(
                assetID: asset.id, expected: asset.contentSHA256, actual: harness.store.hashData(damaged)
            ))
            XCTAssertEqual(error.localizedDescription, "This save state is damaged, so it wasn't loaded. The file was kept.")
        }

        XCTAssertTrue(try worker.perform { ($0 as! FakeEmulatorCore).failsNextStateLoadPartway }, "deserializeState was never called")
        XCTAssertEqual(try worker.perform { try $0.persistentSaveData() }, Data([2]))
        XCTAssertEqual(try harness.store.readData(at: url), damaged)
        var expectedAsset = asset
        if !markingFails { expectedAsset.integrityStatus = .corrupt }
        XCTAssertEqual(try harness.assets.fetchAsset(id: asset.id), expectedAsset)
        XCTAssertEqual(try harness.states.fetchSaveStates(buildID: state.buildID, saveProfileID: state.saveProfileID), [state])
    }

    func testBackgroundFlushesBatteryAndWritesAutoState() throws {
        let harness = try SessionHarness.make(seedBattery: Data([1, 2, 3, 4]))
        let session = harness.makeSession()

        try session.start(context: harness.contextA)
        _ = try session.stepFrame(input: .init(a: true))
        try session.background()

        XCTAssertEqual(session.state, .paused(harness.contextA))
        let profile = try XCTUnwrap(harness.profiles.fetchSaveProfile(id: harness.profile.id))
        XCTAssertNotNil(profile.persistentSaveAssetID)
        let battery = try harness.loadPersistentSave(profile: profile)
        XCTAssertEqual(battery, Data([1, 2, 3, 4]))

        let autos = try harness.states.fetchSaveStates(
            buildID: harness.buildA.id,
            saveProfileID: harness.profile.id
        ).filter { $0.kind == .auto }
        XCTAssertEqual(autos.count, 1)
        XCTAssertEqual(autos.first?.buildID, harness.buildA.id)
        XCTAssertEqual(autos.first?.saveProfileID, harness.profile.id)
    }

    func testRestartBootsAgainAndKeepsTheMomentLeftAsAnAutoState() throws {
        let harness = try SessionHarness.make(seedBattery: Data([1, 2, 3, 4]))
        let session = harness.makeSession()
        try session.start(context: harness.contextA)
        for _ in 0..<3 { _ = try session.stepFrame(input: .init()) }

        try session.restart()

        XCTAssertEqual(try session.stepFrame(input: .init()).bgra8888[0], 1, "the game booted again")
        let autos = try harness.states.fetchSaveStates(
            buildID: harness.buildA.id,
            saveProfileID: harness.profile.id
        ).filter { $0.kind == .auto }
        XCTAssertEqual(autos.count, 1)
        try session.loadState(try XCTUnwrap(autos.first))
        XCTAssertEqual(try session.stepFrame(input: .init()).bgra8888[0], 4, "the Auto State goes back to before the restart")
        let profile = try XCTUnwrap(harness.profiles.fetchSaveProfile(id: harness.profile.id))
        XCTAssertEqual(try harness.loadPersistentSave(profile: profile), Data([1, 2, 3, 4]))
    }

    func testAutoStateRetentionKeepsFiveNewest() throws {
        let harness = try SessionHarness.make()
        let session = harness.makeSession()
        try session.start(context: harness.contextA)

        for _ in 0..<7 {
            _ = try session.stepFrame()
            try session.background()
            try session.resume()
        }

        let autos = try harness.states.fetchSaveStates(
            buildID: harness.buildA.id,
            saveProfileID: harness.profile.id
        ).filter { $0.kind == .auto }
        XCTAssertEqual(autos.count, 5)
        XCTAssertEqual(Set(autos.compactMap(\.autoSequence)), Set([3, 4, 5, 6, 7]))
    }

    func testAStateKeepsAThumbnailOfTheFrameItWasSavedOn() throws {
        let harness = try SessionHarness.make()
        let session = harness.makeSession(thumbnails: FrameSizeEncoder())
        try session.start(context: harness.contextA)
        let frame = try session.stepFrame()

        let state = try session.saveManualState()

        XCTAssertEqual(session.thumbnailData(for: state), FrameSizeEncoder.bytes(of: frame))
        let asset = try XCTUnwrap(harness.assets.fetchAsset(id: try XCTUnwrap(state.screenshotAssetID)))
        XCTAssertEqual(asset.kind, .stateThumbnail)
    }

    func testAStateSavedBeforeAnyFrameOrWithoutAnEncoderHasNoThumbnail() throws {
        let harness = try SessionHarness.make()
        let withEncoder = harness.makeSession(thumbnails: FrameSizeEncoder())
        try withEncoder.start(context: harness.contextA)
        XCTAssertNil(try withEncoder.saveManualState().screenshotAssetID)
        try withEncoder.stop()

        let without = harness.makeSession()
        try without.start(context: harness.contextA)
        _ = try without.stepFrame()
        XCTAssertNil(try without.saveManualState().screenshotAssetID)
    }

    func testPruningAutoStatesRemovesTheirThumbnails() throws {
        let harness = try SessionHarness.make()
        let session = harness.makeSession(thumbnails: FrameSizeEncoder())
        try session.start(context: harness.contextA)
        for _ in 0..<7 {
            _ = try session.stepFrame()
            try session.background()
            try session.resume()
        }

        let kept = try harness.states.fetchSaveStates(buildID: harness.buildA.id, saveProfileID: harness.profile.id)
        let thumbnails = try harness.assets.fetchAssets().filter { $0.kind == .stateThumbnail }
        XCTAssertEqual(Set(thumbnails.map(\.id)), Set(kept.compactMap(\.screenshotAssetID)))
        XCTAssertEqual(thumbnails.count, 5)
    }

    func testSaveStateCannotLoadIntoDifferentBuildContext() throws {
        let harness = try SessionHarness.make()
        let sessionA = harness.makeSession()
        try sessionA.start(context: harness.contextA)
        let state = try sessionA.saveManualState(label: "A")
        try sessionA.stop()

        let sessionB = harness.makeSession()
        try sessionB.start(context: harness.contextB)

        XCTAssertThrowsError(try sessionB.loadState(state)) { error in
            XCTAssertEqual(error as? SaveStateServiceError, .contextMismatch)
        }
    }

    func testPlaytimeAccumulatesFrameDurationsNotCumulativeTimestamps() throws {
        let harness = try SessionHarness.make()
        let session = harness.makeSession()
        try session.start(context: harness.contextA)

        _ = try session.stepFrame()
        _ = try session.stepFrame()

        XCTAssertEqual(session.playtimeSeconds, 0.033485412, accuracy: 0.000000001)
    }

    func testFastForwardRecordsTheRealTimePlayed() throws {
        let harness = try SessionHarness.make()
        let uptime = FakeUptime()
        let session = harness.makeSession(playtime: PlaytimeClock(uptime: uptime.read))
        try session.start(context: harness.contextA)
        _ = try session.stepFrame()
        try session.setSpeed(.multiplier(4))
        for _ in 0..<4 {
            uptime.advance(by: 4_185_676)
            _ = try session.stepFrame()
        }
        try session.stop()

        let frame = 0.016742706
        XCTAssertEqual(session.playtimeSeconds, 2 * frame, accuracy: 1e-6, "four frames at 4× take one frame's time")
        XCTAssertEqual(try XCTUnwrap(harness.profiles.fetchSaveProfile(id: harness.profile.id)).totalPlaytimeSeconds,
                       2 * frame, accuracy: 1e-6)
        XCTAssertEqual(try XCTUnwrap(harness.builds.fetchBuild(id: harness.buildA.id)).totalPlaytimeSeconds,
                       2 * frame, accuracy: 1e-6)
    }

    func testSaveStatesAreSeparatedByBuildEvenWhenBatteryProfileIsShared() throws {
        let harness = try SessionHarness.make()
        let session = harness.makeSession()
        try session.start(context: harness.contextA)
        _ = try session.saveManualState(label: "Build A")

        let statesForOtherBuild = try harness.states.fetchSaveStates(
            buildID: harness.buildB.id,
            saveProfileID: harness.profile.id
        )
        XCTAssertTrue(statesForOtherBuild.isEmpty)
    }

    func testFirstLaunchPinsCoreAndSubsequentLaunchUsesPin() throws {
        let harness = try SessionHarness.make()
        let session = harness.makeSession()
        try session.start(context: harness.contextA)
        try session.stop()

        let pinned = try XCTUnwrap(harness.builds.fetchBuild(id: harness.buildA.id)?.corePin)
        XCTAssertEqual(pinned.descriptor, CoreDescriptor(identifier: "sameboy", version: "1.0.3"))
    }

    func testForegroundAlwaysResumesButAskStaysPaused() throws {
        let harness = try SessionHarness.make()
        let session = harness.makeSession()
        try session.start(context: harness.contextA)
        try session.pause()

        XCTAssertFalse(try session.foreground(policy: .ask))
        XCTAssertEqual(session.state, .paused(harness.contextA))
        XCTAssertTrue(try session.foreground(policy: .always))
        XCTAssertEqual(session.state, .running(harness.contextA))
    }
}

extension EmulationSessionTests {
    func testBootLogoShowsUnlessTheResolvedSettingSkipsIt() throws {
        let harness = try SessionHarness.make()
        let settings = InMemorySettingsStore()
        let key = SettingKey.skipBootAnimation.rawValue

        func skipsOnStart(_ context: LaunchContext) throws -> Int {
            let session = harness.makeSession(settings: SettingsResolver(store: settings))
            try session.start(context: context)
            try session.stop(createAutoState: false)
            return try XCTUnwrap(harness.factory.cores.last).bootAnimationSkips
        }

        XCTAssertEqual(try skipsOnStart(harness.contextA), 0, "unset shows the logo")

        try settings.set(true, key: key, scope: .app)
        XCTAssertEqual(try skipsOnStart(harness.contextA), 1, "the app-wide setting skips it")

        try settings.set(false, key: key, scope: .build(harness.buildB.id))
        XCTAssertEqual(try skipsOnStart(harness.contextB), 0, "a Build override wins")

        try settings.setValueJSON("not json", key: key, scope: .app)
        XCTAssertEqual(try skipsOnStart(harness.contextA), 0, "an unreadable value shows the logo")
    }

    func testButtonBounceChangesOnThePausedCoreWithoutRestarting() throws {
        let harness = try SessionHarness.make()
        let session = harness.makeSession()
        try session.start(context: harness.contextA)
        try session.pause()
        let core = try XCTUnwrap(harness.factory.cores.last)
        try session.setButtonBounce(true)
        XCTAssertTrue(core.buttonBounce)
        try session.setButtonBounce(false)
        XCTAssertFalse(core.buttonBounce)
        XCTAssertEqual(harness.factory.cores.count, 1)
        try session.stop(createAutoState: false)
    }

    func testAudioFilterChangesOnThePausedCoreWithoutRestarting() throws {
        let harness = try SessionHarness.make()
        let session = harness.makeSession()
        try session.start(context: harness.contextA)
        try session.pause()
        let core = try XCTUnwrap(harness.factory.cores.last)
        try session.setAudioFilter(.off)
        XCTAssertEqual(core.audioFilter, .off)
        try session.setAudioFilter(.accurate)
        XCTAssertEqual(core.audioFilter, .accurate)
        XCTAssertEqual(harness.factory.cores.count, 1)
        try session.stop(createAutoState: false)
    }

    func testAudioFilterFollowsThePresetsOnStartAndRestart() throws {
        let harness = try SessionHarness.make()
        let settings = InMemorySettingsStore()
        let presets = GameplayPresetSettings(store: settings)

        func filterOnStart(_ context: LaunchContext) throws -> AudioFilter {
            let session = harness.makeSession(settings: SettingsResolver(store: settings))
            try session.start(context: context)
            try session.stop(createAutoState: false)
            return try XCTUnwrap(harness.factory.cores.last).audioFilter
        }

        XCTAssertEqual(try filterOnStart(harness.contextA), .accurate, "unset takes the standard preset's filter")
        try presets.apply(.clean, at: .app, hardware: .gameBoy, system: .gameBoy)
        XCTAssertEqual(try filterOnStart(harness.contextA), .off, "Clean turns it off")
        try settings.set(AudioFilter.accurate, key: SettingKey.audioFilter.rawValue, scope: .build(harness.buildB.id))
        XCTAssertEqual(try filterOnStart(harness.contextB), .accurate, "a Build override wins")

        let session = harness.makeSession(settings: SettingsResolver(store: settings))
        try session.start(context: harness.contextA)
        XCTAssertEqual(try XCTUnwrap(harness.factory.cores.last).audioFilter, .off)
        try presets.apply(.accurate, at: .app, hardware: .gameBoy, system: .gameBoy)
        try session.restart()
        XCTAssertEqual(try XCTUnwrap(harness.factory.cores.last).audioFilter, .accurate, "a restart reads the changed preset")
        try session.stop(createAutoState: false)
    }

    func testButtonBounceFollowsTheStandardPresetUnlessASettingChoosesIt() throws {
        let harness = try SessionHarness.make()
        let settings = InMemorySettingsStore()
        let key = SettingKey.buttonBounce.rawValue

        func bounceOnStart(_ context: LaunchContext) throws -> Bool {
            let session = harness.makeSession(settings: SettingsResolver(store: settings))
            try session.start(context: context)
            try session.stop(createAutoState: false)
            return try XCTUnwrap(harness.factory.cores.last).buttonBounce
        }

        XCTAssertEqual(
            try bounceOnStart(harness.contextA), GameplayPresetValues.standard(for: .gameBoy).buttonBounce,
            "unset takes the standard preset's value"
        )

        try settings.set(false, key: key, scope: .app)
        XCTAssertFalse(try bounceOnStart(harness.contextA), "the app-wide setting turns it off")

        try settings.set(true, key: key, scope: .build(harness.buildB.id))
        XCTAssertTrue(try bounceOnStart(harness.contextB), "a Build override wins")

        try settings.setValueJSON("not json", key: key, scope: .app)
        XCTAssertEqual(
            try bounceOnStart(harness.contextA), GameplayPresetValues.standard(for: .gameBoy).buttonBounce,
            "an unreadable value reads as unset"
        )

        try settings.set(true, key: key, scope: .app)
        let session = harness.makeSession(settings: SettingsResolver(store: settings))
        try session.start(context: harness.contextA)
        try settings.set(false, key: key, scope: .app)
        try session.restart()
        XCTAssertFalse(try XCTUnwrap(harness.factory.cores.last).buttonBounce, "a restart reads the changed setting")
        try session.stop(createAutoState: false)
    }

    func testChangingButtonBounceWithNoGameOpenDoesNothing() throws {
        let harness = try SessionHarness.make()
        let session = harness.makeSession()
        XCTAssertNoThrow(try session.setButtonBounce(false))
        XCTAssertTrue(harness.factory.cores.isEmpty)
    }

    func testTheResolvedModelIsSetBeforeTheImageLoads() throws {
        let harness = try SessionHarness.make()
        let settings = InMemorySettingsStore()
        let key = SettingKey.hardwareModel.rawValue

        func modelOnStart(_ context: LaunchContext, allowed: Bool = true) throws -> HardwareModel {
            let session = harness.makeSession(settings: SettingsResolver(store: settings), choosesHardwareModel: { allowed })
            try session.start(context: context)
            try session.stop(createAutoState: false)
            return try XCTUnwrap(harness.factory.cores.last).hardwareModel
        }

        XCTAssertEqual(try modelOnStart(harness.contextA), .gameBoyColor, "unset is Automatic, which picks for the game")
        XCTAssertEqual(
            try settings.valueJSON(key: SettingKey.automaticHardware.rawValue, scope: .build(harness.buildA.id)), "\"automatic\"",
            "the first start records that it follows the header"
        )

        try settings.set(HardwareModel.gameBoyPocket, key: key, scope: .app)
        XCTAssertEqual(try modelOnStart(harness.contextA), .gameBoyPocket, "the app-wide setting applies")

        try settings.set(HardwareModel.superGameBoy, key: key, scope: .build(harness.buildB.id))
        XCTAssertEqual(try modelOnStart(harness.contextB), .superGameBoy, "a Build override wins")
        XCTAssertEqual(try modelOnStart(harness.contextB, allowed: false), .gameBoyColor, "without Plus the game plays on Automatic")
        XCTAssertEqual(try settings.valueJSON(key: key, scope: .build(harness.buildB.id)), "\"sgb\"", "and the choice is kept")

        try settings.setValueJSON("not json", key: key, scope: .app)
        XCTAssertEqual(try modelOnStart(harness.contextA), .gameBoyColor, "an unreadable value is Automatic")
    }

    func testRestartRunsTheGameOnAChangedModel() throws {
        let harness = try SessionHarness.make()
        let settings = InMemorySettingsStore()
        let session = harness.makeSession(settings: SettingsResolver(store: settings))
        try session.start(context: harness.contextA)
        let core = try XCTUnwrap(harness.factory.cores.last)
        XCTAssertEqual(core.hardwareModel, .gameBoyColor)

        try settings.set(HardwareModel.gameBoyAdvance, key: SettingKey.hardwareModel.rawValue, scope: .game(harness.contextA.gameID))
        _ = try session.stepFrame()
        XCTAssertEqual(core.hardwareModel, .gameBoyColor, "a running game keeps its hardware")

        try session.restart()
        XCTAssertEqual(core.hardwareModel, .gameBoyAdvance, "Restart switches it")
        XCTAssertEqual(harness.factory.cores.count, 1, "on the same core")
        try session.stop(createAutoState: false)
    }

    func testAChangedModelIsReportedUntilRestartSwitchesToIt() throws {
        let harness = try SessionHarness.make()
        let settings = InMemorySettingsStore()
        let key = SettingKey.hardwareModel.rawValue
        let plus = PlusSwitch()
        let session = harness.makeSession(settings: SettingsResolver(store: settings), choosesHardwareModel: { plus.owned })
        XCTAssertNil(session.changedHardwareModel(), "no game is open")
        try session.start(context: harness.contextA)
        XCTAssertEqual(session.runningHardwareModel, .gameBoyColor, "Automatic runs a Game Boy Color game on one")
        XCTAssertNil(session.changedHardwareModel())

        try settings.set(HardwareModel.gameBoyColor, key: key, scope: .game(harness.contextA.gameID))
        XCTAssertNil(session.changedHardwareModel(), "the same hardware needs no restart")

        try settings.set(HardwareModel.gameBoyAdvance, key: key, scope: .build(harness.buildA.id))
        XCTAssertEqual(session.changedHardwareModel(), .gameBoyAdvance)
        plus.owned = false
        XCTAssertNil(session.changedHardwareModel(), "without Plus the game stays on Automatic")
        plus.owned = true

        try session.restart()
        XCTAssertEqual(session.runningHardwareModel, .gameBoyAdvance)
        XCTAssertNil(session.changedHardwareModel(), "Restart switched to it")
        try session.stop(createAutoState: false)
        XCTAssertNil(session.runningHardwareModel)
    }

    func testAnOpenGameChecksStatesAgainstTheHardwareItRunsOn() throws {
        let harness = try SessionHarness.make()
        let settings = InMemorySettingsStore()
        let session = harness.makeSession(settings: SettingsResolver(store: settings))
        try session.start(context: harness.contextA)
        let madeOnColor = try session.saveQuickState()

        try settings.set(HardwareModel.gameBoy, key: SettingKey.hardwareModel.rawValue, scope: .build(harness.buildA.id))
        XCTAssertNil(session.hardwareFamilyNeeded(for: madeOnColor), "the game still runs on a Game Boy Color, so it loads")
        try session.restart()
        XCTAssertEqual(session.hardwareFamilyNeeded(for: madeOnColor), .gameBoyColor, "now it runs on a Game Boy")
        XCTAssertThrowsError(try session.loadState(madeOnColor)) { error in
            XCTAssertEqual(error as? StateNeedsOtherHardware, StateNeedsOtherHardware(family: .gameBoyColor))
        }
        try session.stop(createAutoState: false)
    }

    func testAutomaticPlaysEachGameOnTheHardwareItsHeaderSuits() throws {
        let superGameBoy = TestROM.make(title: "SGB", sgbFlag: 0x03, oldLicensee: 0x33)
        let nintendo = TestROM.make(title: "NINTENDO", oldLicensee: 0x01)
        let harness = try SessionHarness.make(imageA: superGameBoy, imageB: nintendo)
        let settings = InMemorySettingsStore()
        for allowed in [true, false] {
            let session = harness.makeSession(settings: SettingsResolver(store: settings), choosesHardwareModel: { allowed })
            try session.start(context: harness.contextA)
            XCTAssertEqual(session.runningHardwareModel, .superGameBoy2, "with Plus \(allowed)")
            try session.stop(createAutoState: false)
            try session.start(context: harness.contextB)
            XCTAssertEqual(session.runningHardwareModel, .gameBoyColor, "with Plus \(allowed)")
            try session.stop(createAutoState: false)
        }

        let other = try SessionHarness.make(imageA: TestROM.make(title: "OTHER", oldLicensee: 0x33, newLicensee: "8B"))
        let session = other.makeSession(settings: SettingsResolver(store: settings))
        try session.start(context: other.contextA)
        XCTAssertEqual(session.runningHardwareModel, .gameBoyPocket)
        XCTAssertEqual(other.factory.cores.last?.hardwareModel, .gameBoyPocket, "the core is told the model it picked")
        try session.stop(createAutoState: false)
    }

    /// A Build with save states from before Automatic read the header has no recorded choice;
    /// its first start keeps the hardware its newest state was made on, so the states still load.
    func testABuildWithSaveStatesKeepsTheHardwareItsNewestStateWasMadeOn() throws {
        let superGameBoy = TestROM.make(title: "SGB", sgbFlag: 0x03, oldLicensee: 0x33)
        let nintendo = TestROM.make(title: "NINTENDO", oldLicensee: 0x01)
        let harness = try SessionHarness.make(imageA: superGameBoy, imageB: nintendo)
        let settings = InMemorySettingsStore()
        let modelKey = SettingKey.hardwareModel.rawValue
        let recordKey = SettingKey.automaticHardware.rawValue

        // Earlier versions ran Game Boy games on a Game Boy under Automatic.
        try settings.set(HardwareModel.gameBoy, key: modelKey, scope: .app)
        let earlier = harness.makeSession(settings: SettingsResolver(store: settings))
        try earlier.start(context: harness.contextA)
        _ = try earlier.stepFrame()
        _ = try earlier.saveQuickState()
        try earlier.stop(createAutoState: true)
        try settings.removeValue(key: modelKey, scope: .app)
        try settings.removeValue(key: recordKey, scope: .build(harness.buildA.id))
        try settings.removeValue(key: recordKey, scope: .build(harness.buildB.id))

        let hardware = harness.gameplayHardware(settings: settings)
        let buildA = try XCTUnwrap(harness.builds.fetchBuild(id: harness.buildA.id))
        let buildB = try XCTUnwrap(harness.builds.fetchBuild(id: harness.buildB.id))
        XCTAssertEqual(hardware.hardware(for: buildA), .gameBoy, "settings show it before it starts")
        XCTAssertEqual(hardware.hardware(for: buildB), .gameBoyColor, "a Build with no states moves to the header's choice")

        let session = harness.makeSession(settings: SettingsResolver(store: settings))
        let autoState = try XCTUnwrap(session.resumableAutoState(for: harness.contextA))
        XCTAssertNil(session.hardwareFamilyNeeded(for: autoState))
        XCTAssertEqual(try session.start(context: harness.contextA, resumeFrom: autoState), .restored(autoState))
        XCTAssertEqual(session.runningHardwareModel, .gameBoy)
        XCTAssertEqual(try settings.valueJSON(key: recordKey, scope: .build(harness.buildA.id)), "\"dmg\"")
        for state in try session.saveStates() {
            XCTAssertNoThrow(try session.loadState(state), "\(state.kind)")
        }
        try session.stop(createAutoState: true)

        // Later states don't change it, and neither does the header.
        try session.start(context: harness.contextA)
        XCTAssertEqual(session.runningHardwareModel, .gameBoy)
        XCTAssertNil(session.changedHardwareModel())
        try session.stop(createAutoState: false)

        try session.start(context: harness.contextB)
        XCTAssertEqual(session.runningHardwareModel, .gameBoyColor)
        XCTAssertEqual(try settings.valueJSON(key: recordKey, scope: .build(harness.buildB.id)), "\"automatic\"")
        try session.stop(createAutoState: false)
    }

    func testTheNewestStateDecidesAndAStateThatCantBeReadGivesWay() throws {
        let harness = try SessionHarness.make(imageA: TestROM.make(title: "GAME"))
        let settings = InMemorySettingsStore()
        let modelKey = SettingKey.hardwareModel.rawValue
        var clock = Date(timeIntervalSince1970: 1_700_000_000)
        for model in [HardwareModel.gameBoyColor, .superGameBoy] {
            try settings.set(model, key: modelKey, scope: .build(harness.buildA.id))
            clock += 60
            let session = harness.makeSession(settings: SettingsResolver(store: settings), now: clock)
            try session.start(context: harness.contextA)
            try session.stop(createAutoState: true)
        }
        try settings.removeValue(key: modelKey, scope: .build(harness.buildA.id))
        try settings.removeValue(key: SettingKey.automaticHardware.rawValue, scope: .build(harness.buildA.id))
        let hardware = harness.gameplayHardware(settings: settings)
        let build = try XCTUnwrap(harness.builds.fetchBuild(id: harness.buildA.id))
        XCTAssertEqual(
            hardware.hardware(for: build), .gameBoyPocket,
            "a newest state made on a model only Plus chooses leaves the Build on the rule"
        )

        let newest = try XCTUnwrap(harness.states.fetchSaveStates(buildID: build.id, saveProfileID: harness.profile.id)
            .max { $0.createdAt < $1.createdAt })
        let asset = try XCTUnwrap(harness.assets.fetchAsset(id: newest.stateAssetID))
        try harness.store.writeDataAtomically(Data("not a state".utf8), to: harness.store.managedURL(relativePath: asset.relativePath))
        XCTAssertEqual(hardware.hardware(for: build), .gameBoyColor, "an unreadable state gives way to the next")
    }

    func testABuildWhoseModelIsSetByHandIsNotCarriedOver() throws {
        let harness = try SessionHarness.make(imageA: TestROM.make(title: "GAME"))
        let settings = InMemorySettingsStore()
        let modelKey = SettingKey.hardwareModel.rawValue
        try settings.set(HardwareModel.gameBoyColor, key: modelKey, scope: .build(harness.buildA.id))
        let session = harness.makeSession(settings: SettingsResolver(store: settings))
        try session.start(context: harness.contextA)
        XCTAssertEqual(session.runningHardwareModel, .gameBoyColor)
        let madeOnColor = try session.saveQuickState()
        try session.stop(createAutoState: false)
        XCTAssertEqual(
            try settings.valueJSON(key: SettingKey.automaticHardware.rawValue, scope: .build(harness.buildA.id)), "\"automatic\"",
            "the header's choice is recorded for when Model goes back to Automatic"
        )

        try settings.removeValue(key: modelKey, scope: .build(harness.buildA.id))
        try session.start(context: harness.contextA)
        XCTAssertEqual(session.runningHardwareModel, .gameBoyPocket)
        XCTAssertEqual(session.hardwareFamilyNeeded(for: madeOnColor), .gameBoyColor)
        try session.stop(createAutoState: false)
    }

    func testEachSettingsScopeShowsTheHardwareItsGamesPlayOn() throws {
        let harness = try SessionHarness.make(
            imageA: TestROM.make(title: "SGB", sgbFlag: 0x03, oldLicensee: 0x33),
            imageB: TestROM.make(title: "GAME")
        )
        let settings = InMemorySettingsStore()
        let plus = PlusSwitch()
        let hardware = harness.gameplayHardware(settings: settings, choosesModel: { plus.owned })
        let gameID = harness.game.id

        XCTAssertEqual(hardware.hardware(system: .gameBoy, gameID: gameID, buildID: harness.buildA.id), [.superGameBoy2])
        XCTAssertEqual(hardware.hardware(system: .gameBoy, gameID: gameID), [.superGameBoy2, .gameBoyPocket], "each Build's")
        XCTAssertEqual(hardware.hardware(system: .gameBoy), [.gameBoyPocket, .superGameBoy2, .gameBoyColor], "every choice Automatic has")
        XCTAssertEqual(hardware.hardware(system: .gameBoyColor), [.gameBoyColor, .gameBoyAdvance])
        XCTAssertEqual(hardware.hardware(system: .gameBoy, gameID: UUID()), HardwareModel.automaticChoices(for: .gameBoy), "a Game with no Builds")

        try settings.set(HardwareModel.gameBoyPlayer, key: SettingKey.hardwareModel.rawValue, scope: .system(.gameBoy))
        XCTAssertEqual(hardware.hardware(system: .gameBoy), [.gameBoyPlayer])
        XCTAssertEqual(hardware.hardware(system: .gameBoy, gameID: gameID), [.gameBoyPlayer])
        plus.owned = false
        XCTAssertEqual(hardware.hardware(system: .gameBoy), HardwareModel.automaticChoices(for: .gameBoy), "without Plus, Automatic")
        XCTAssertEqual(hardware.hardware(system: .gameBoy, gameID: gameID), [.superGameBoy2, .gameBoyPocket])
        XCTAssertEqual(hardware.model(system: .gameBoy), .automatic)
    }

    /// A listed game with Game Boy Advance features plays on a Game Boy Advance under Automatic,
    /// with borders on and without Plus too. A Build with the same header and title that ties to no
    /// listed release stays on a Game Boy Color, and a Model set by hand wins.
    func testAutomaticPlaysAGameWithGameBoyAdvanceFeaturesOnAGameBoyAdvance() throws {
        let harness = try SessionHarness.make(
            imageA: TestROM.make(title: "SHANTAE", cgb: true, oldLicensee: 0x33, newLicensee: "8B"),
            imageB: TestROM.make(title: "SHANTAE", cgb: true, payloadByte: 1, oldLicensee: 0x33, newLicensee: "8B")
        )
        let settings = InMemorySettingsStore()
        let plus = PlusSwitch()
        let hardware = harness.gameplayHardware(settings: settings, choosesModel: { plus.owned })
        let listed = try XCTUnwrap(GameBoyAdvanceFeatures.releases.first { $0.name == "Shantae (USA)" })
        // Build B is listed; Build A, the Base, has the same header but another image.
        try harness.builds.setImageSHA1(buildID: harness.buildB.id, sha1: listed.sha1)
        try harness.builds.setImageSHA1(buildID: harness.buildA.id, sha1: String(repeating: "0", count: 40))
        let buildA = try XCTUnwrap(harness.builds.fetchBuild(id: harness.buildA.id))
        let buildB = try XCTUnwrap(harness.builds.fetchBuild(id: harness.buildB.id))
        XCTAssertEqual(hardware.hardware(for: buildA), .gameBoyColor, "the same title isn't the same game")
        XCTAssertEqual(hardware.hardware(for: buildB), .gameBoyAdvance)
        XCTAssertEqual(hardware.presetHardware(for: buildB), PresetHardware(automatic: .gameBoyAdvance))
        XCTAssertTrue(hardware.presetHardware(for: buildB).forGameBoyAdvanceFeatures)
        XCTAssertEqual(
            hardware.presetHardware(system: .gameBoyColor, gameID: harness.game.id),
            [PresetHardware(.gameBoyColor), PresetHardware(automatic: .gameBoyAdvance)]
        )
        XCTAssertEqual(
            hardware.presetHardware(system: .gameBoyColor),
            [PresetHardware(.gameBoyColor), PresetHardware(automatic: .gameBoyAdvance)], "every choice Automatic has"
        )

        let session = harness.makeSession(settings: SettingsResolver(store: settings), choosesHardwareModel: { plus.owned })
        try session.start(context: harness.contextB)
        XCTAssertEqual(session.runningHardwareModel, .gameBoyAdvance)
        XCTAssertEqual(harness.factory.cores.last?.hardwareModel, .gameBoyAdvance, "the core is told the model it picked")
        XCTAssertEqual(try settings.valueJSON(key: SettingKey.automaticHardware.rawValue, scope: .build(buildB.id)), "\"automatic\"")
        try session.stop(createAutoState: true)

        try settings.set(true, key: SettingKey.superGameBoyBorders.rawValue, scope: .app)
        XCTAssertEqual(hardware.hardware(for: buildB), .gameBoyAdvance, "borders don't move it to the Game Boy Player")
        plus.owned = false
        XCTAssertEqual(hardware.hardware(for: buildB), .gameBoyAdvance, "Automatic is free")

        // A Model set by hand wins. Set to the Game Boy Advance, the game still brightens its
        // colors there, so the presets darken it as they do when Automatic picks it.
        plus.owned = true
        try settings.set(HardwareModel.gameBoyColor, key: SettingKey.hardwareModel.rawValue, scope: .build(buildB.id))
        XCTAssertEqual(hardware.hardware(for: buildB), .gameBoyColor)
        try session.start(context: harness.contextB)
        XCTAssertEqual(session.runningHardwareModel, .gameBoyColor)
        try session.stop(createAutoState: false)
        try settings.set(HardwareModel.gameBoyAdvance, key: SettingKey.hardwareModel.rawValue, scope: .build(buildB.id))
        XCTAssertEqual(hardware.presetHardware(for: buildB), PresetHardware(chosenForGameWithGameBoyAdvanceFeatures: .gameBoyAdvance))
        XCTAssertTrue(hardware.presetHardware(for: buildB).forGameBoyAdvanceFeatures)
        try settings.set(HardwareModel.gameBoyAdvance, key: SettingKey.hardwareModel.rawValue, scope: .build(buildA.id))
        XCTAssertFalse(hardware.presetHardware(for: buildA).forGameBoyAdvanceFeatures, "a game without the features keeps the usual look")
        try settings.set(HardwareModel.gameBoyPlayer, key: SettingKey.hardwareModel.rawValue, scope: .build(buildB.id))
        XCTAssertFalse(hardware.presetHardware(for: buildB).forGameBoyAdvanceFeatures, "only the Game Boy Advance")
    }

    /// Patched Builds, Builds in a Game whose Base is listed and imported hacks identified as
    /// patched from a listed release all count; Automatic needs no image to tell.
    func testBuildsMadeFromAListedReleasePlayOnAGameBoyAdvance() throws {
        let harness = try SessionHarness.make(
            imageA: TestROM.make(title: "ZELDA DIN", cgb: true), imageB: TestROM.make(title: "OTHER", cgb: true)
        )
        let hardware = harness.gameplayHardware(settings: InMemorySettingsStore())
        let seasons = try XCTUnwrap(GameBoyAdvanceFeatures.releases.first { $0.name.contains("Oracle of Seasons (USA") })
        XCTAssertEqual(hardware.hardware(for: harness.buildB), .gameBoyColor)
        try harness.builds.setImageSHA1(buildID: harness.buildA.id, sha1: seasons.sha1)
        XCTAssertEqual(hardware.hardware(for: harness.buildB), .gameBoyAdvance, "the Game's Base is listed")

        func record(parent: UUID? = nil, source: BuildSourceKind, reference: BaseGameReference? = nil) throws -> Build {
            // A Game of its own, so its Base doesn't decide, and an image that isn't on disk.
            let build = Build(
                id: UUID(), gameID: UUID(), system: .gameBoyColor, displayName: "Hack", imageAssetID: UUID(),
                imageSHA256: UUID().uuidString, sourceKind: source, parentBuildID: parent,
                baseGameReference: reference, createdAt: .distantPast, modifiedAt: .distantPast
            )
            try harness.builds.insertBuild(build)
            return build
        }
        let patched = try record(parent: harness.buildA.id, source: .patchRecipe)
        XCTAssertEqual(hardware.hardware(for: try record(parent: patched.id, source: .patchRecipe)), .gameBoyAdvance)
        XCTAssertEqual(hardware.hardware(for: try record(parent: harness.buildB.id, source: .patchRecipe)), .gameBoyAdvance,
                       "patched from a Build in a Game whose Base is listed")
        let unlisted = try record(source: .importedImage)
        XCTAssertEqual(hardware.hardware(for: try record(parent: unlisted.id, source: .patchRecipe)), .gameBoyColor,
                       "nothing listed: the header decides, and with the image missing, the system")
        let identified = BaseGameReference(
            title: "Legend of Zelda, The - Oracle of Seasons", system: .gameBoyColor,
            familyName: seasons.name, releaseName: seasons.name
        )
        XCTAssertEqual(hardware.hardware(for: try record(source: .importedImage, reference: identified)), .gameBoyAdvance)
        XCTAssertEqual(hardware.hardware(for: try record(source: .importedImage)), .gameBoyColor)
    }

    /// A listed Build with save states from before Automatic read the header keeps the Game Boy
    /// Color they were made on, so they keep loading.
    func testSaveStatesKeepAListedBuildOnTheGameBoyColorTheyWereMadeOn() throws {
        let harness = try SessionHarness.make(imageA: TestROM.make(title: "ZELDA NAYRU", cgb: true))
        let settings = InMemorySettingsStore()
        let earlier = harness.makeSession(settings: SettingsResolver(store: settings))
        try earlier.start(context: harness.contextA)
        XCTAssertEqual(earlier.runningHardwareModel, .gameBoyColor)
        try earlier.stop(createAutoState: true)
        try settings.removeValue(key: SettingKey.automaticHardware.rawValue, scope: .build(harness.buildA.id))

        let ages = try XCTUnwrap(GameBoyAdvanceFeatures.releases.first { $0.name.contains("Oracle of Ages (USA") })
        try harness.builds.setImageSHA1(buildID: harness.buildA.id, sha1: ages.sha1)
        let build = try XCTUnwrap(harness.builds.fetchBuild(id: harness.buildA.id))
        let hardware = harness.gameplayHardware(settings: settings)
        XCTAssertEqual(hardware.hardware(for: build), .gameBoyColor)
        XCTAssertFalse(hardware.presetHardware(for: build).forGameBoyAdvanceFeatures)
        let session = harness.makeSession(settings: SettingsResolver(store: settings))
        try session.start(context: harness.contextA)
        XCTAssertEqual(session.runningHardwareModel, .gameBoyColor)
        XCTAssertEqual(try settings.valueJSON(key: SettingKey.automaticHardware.rawValue, scope: .build(build.id)), "\"cgb\"")
        try session.stop(createAutoState: false)
    }

    func testWithoutASettingsStoreNothingIsRecorded() throws {
        let harness = try SessionHarness.make(imageA: TestROM.make(title: "SGB", sgbFlag: 0x03, oldLicensee: 0x33))
        let session = harness.makeSession()
        try session.start(context: harness.contextA)
        XCTAssertEqual(session.runningHardwareModel, .superGameBoy2)
        try session.stop(createAutoState: false)
    }

    func testAPatchedBuildWhoseImageIsMissingFallsBackOnItsSystem() throws {
        let harness = try SessionHarness.make(imageA: TestROM.make(title: "SGB", sgbFlag: 0x03, oldLicensee: 0x33))
        let build = try XCTUnwrap(harness.builds.fetchBuild(id: harness.buildA.id))
        let asset = try XCTUnwrap(harness.assets.fetchAsset(id: build.imageAssetID))
        try FileManager.default.removeItem(at: harness.store.managedURL(relativePath: asset.relativePath))
        XCTAssertEqual(harness.gameplayHardware(settings: InMemorySettingsStore()).hardware(for: build), .gameBoyPocket)
    }

    /// The Super Game Boy borders setting is off until a player turns it on; with it on, Automatic plays a Game Boy
    /// Color game that supports the Super Game Boy on a Game Boy Player. A Build that keeps its
    /// states' hardware stays where it is either way.
    func testSuperGameBoyBordersMoveColorGamesThatSupportTheSuperGameBoyToTheGameBoyPlayer() throws {
        let colorAndSuperGameBoy = TestROM.make(title: "BOTH", cgb: true, sgbFlag: 0x03, oldLicensee: 0x33)
        let harness = try SessionHarness.make(imageA: colorAndSuperGameBoy, imageB: TestROM.make(title: "COLOR", cgb: true))
        let settings = InMemorySettingsStore()
        let bordersKey = SettingKey.superGameBoyBorders.rawValue
        let session = harness.makeSession(settings: SettingsResolver(store: settings))
        let hardware = harness.gameplayHardware(settings: settings)

        try session.start(context: harness.contextA)
        XCTAssertEqual(session.runningHardwareModel, .gameBoyColor, "borders are off by default")
        XCTAssertEqual(harness.factory.cores.last?.superGameBoyBorder, false)
        try session.stop(createAutoState: false)
        XCTAssertEqual(hardware.hardware(system: .gameBoyColor), [.gameBoyColor, .gameBoyAdvance])

        try settings.set(true, key: bordersKey, scope: .app)
        let buildA = try XCTUnwrap(harness.builds.fetchBuild(id: harness.buildA.id))
        XCTAssertEqual(hardware.hardware(for: buildA), .gameBoyPlayer, "a Build that follows the header moves")
        try session.start(context: harness.contextA)
        XCTAssertEqual(session.runningHardwareModel, .gameBoyPlayer)
        XCTAssertEqual(harness.factory.cores.last?.superGameBoyBorder, true)
        try session.setSuperGameBoyBorder(false)
        XCTAssertEqual(harness.factory.cores.last?.superGameBoyBorder, false, "the open game changes in place")
        try session.stop(createAutoState: false)

        let withoutPlus = harness.makeSession(
            settings: SettingsResolver(store: settings), drawsSuperGameBoyBorders: { false }
        )
        try withoutPlus.start(context: harness.contextA)
        XCTAssertEqual(withoutPlus.runningHardwareModel, .gameBoyColor, "a stored setting waits for Plus")
        XCTAssertEqual(harness.factory.cores.last?.superGameBoyBorder, false)
        try withoutPlus.stop(createAutoState: false)

        try session.start(context: harness.contextB)
        XCTAssertEqual(session.runningHardwareModel, .gameBoyColor, "a color game without Super Game Boy support stays")
        try session.stop(createAutoState: false)
        XCTAssertEqual(hardware.hardware(system: .gameBoyColor), [.gameBoyColor, .gameBoyPlayer, .gameBoyAdvance])
        XCTAssertEqual(hardware.hardware(system: .gameBoy), HardwareModel.automaticChoices(for: .gameBoy))

        try settings.set(false, key: bordersKey, scope: .build(harness.buildA.id))
        XCTAssertEqual(hardware.hardware(for: buildA), .gameBoyColor, "the setting inherits like the others")

        // A state made on a Game Boy Color before the record keeps the Build there with borders on.
        let pinned = try SessionHarness.make(imageA: colorAndSuperGameBoy)
        let pinnedSettings = InMemorySettingsStore()
        let earlier = pinned.makeSession(settings: SettingsResolver(store: pinnedSettings))
        try earlier.start(context: pinned.contextA)
        try earlier.stop(createAutoState: true)
        try pinnedSettings.removeValue(key: SettingKey.automaticHardware.rawValue, scope: .build(pinned.buildA.id))
        try pinnedSettings.set(true, key: bordersKey, scope: .app)
        let later = pinned.makeSession(settings: SettingsResolver(store: pinnedSettings))
        try later.start(context: pinned.contextA)
        XCTAssertEqual(later.runningHardwareModel, .gameBoyColor, "save-state pinning wins")
        try later.stop(createAutoState: false)
    }

    func testAnAutoStateFromOtherHardwareStartsTheGameFromItsSaveAndIsKept() throws {
        let harness = try SessionHarness.make()
        let settings = InMemorySettingsStore()
        let key = SettingKey.hardwareModel.rawValue
        let first = harness.makeSession(settings: SettingsResolver(store: settings))
        try first.start(context: harness.contextA)
        for _ in 0..<3 { _ = try first.stepFrame() }
        try first.stop(createAutoState: true)

        try settings.set(HardwareModel.gameBoy, key: key, scope: .build(harness.buildA.id))
        let second = harness.makeSession(settings: SettingsResolver(store: settings))
        let autoState = try XCTUnwrap(second.resumableAutoState(for: harness.contextA))
        let pinned = try XCTUnwrap(harness.builds.fetchBuild(id: harness.buildA.id))
        XCTAssertEqual(second.hardwareFamilyNeeded(for: autoState), .gameBoyColor, "made on a Game Boy Color, opening on a Game Boy")
        XCTAssertEqual(try harness.builds.fetchBuild(id: harness.buildA.id), pinned, "checking writes nothing")
        let cores = harness.factory.cores.count
        XCTAssertEqual(try second.start(context: harness.contextA, resumeFrom: autoState),
                       .needsOtherHardware(autoState, .gameBoyColor))
        XCTAssertEqual(harness.factory.cores.count, cores + 1, "the refused state left its core clean to play")
        XCTAssertEqual(second.runningHardwareModel, .gameBoy)
        try second.stop(createAutoState: false)
        XCTAssertTrue(try harness.states.fetchSaveStates(buildID: harness.buildA.id, saveProfileID: harness.profile.id)
            .contains { $0.id == autoState.id }, "the state is kept")

        try settings.set(HardwareModel.gameBoyPlayer, key: key, scope: .build(harness.buildA.id))
        let third = harness.makeSession(settings: SettingsResolver(store: settings))
        XCTAssertNil(third.hardwareFamilyNeeded(for: autoState), "a Game Boy Player loads Game Boy Color states")
        XCTAssertEqual(try third.start(context: harness.contextA, resumeFrom: autoState), .restored(autoState))
        try third.stop(createAutoState: false)
    }
}

extension EmulationSessionTests {
    func testLaunchRestoresTheNewestAutoState() throws {
        let harness = try SessionHarness.make(seedBattery: Data([7]))
        let first = harness.makeSession()
        try first.start(context: harness.contextA)
        for _ in 0..<3 { _ = try first.stepFrame() }
        try first.stop(createAutoState: true)

        let second = harness.makeSession()
        let autoState = try XCTUnwrap(second.resumableAutoState(for: harness.contextA))
        XCTAssertEqual(try second.start(context: harness.contextA, resumeFrom: autoState), .restored(autoState))

        let frame = try second.stepFrame()
        XCTAssertEqual(frame.bgra8888[0], 4, "emulation continues from the restored frame")
        XCTAssertEqual(try XCTUnwrap(harness.factory.cores.last).bootAnimationSkips, 0)
    }

    func testFailedRestoreBootsNormallyAndKeepsTheState() throws {
        let harness = try SessionHarness.make()
        let first = harness.makeSession()
        try first.start(context: harness.contextA)
        _ = try first.stepFrame()
        let autoState = try first.saveAutoState()
        try first.stop()

        let asset = try XCTUnwrap(harness.assets.fetchAsset(id: autoState.stateAssetID))
        try harness.store.writeDataAtomically(
            Data("corrupt".utf8),
            to: harness.store.managedURL(relativePath: asset.relativePath)
        )

        let second = harness.makeSession()
        XCTAssertEqual(try second.start(context: harness.contextA, resumeFrom: autoState), .failed(autoState))
        XCTAssertEqual(second.state, .running(harness.contextA))
        XCTAssertEqual(try second.stepFrame().bgra8888[0], 1, "the game booted from the start")
        XCTAssertEqual(try second.saveStates().map(\.id), [autoState.id], "the rejected state is kept")
        XCTAssertEqual(try harness.assets.fetchAsset(id: asset.id)?.integrityStatus, .corrupt)
        XCTAssertEqual(try harness.store.readData(at: harness.store.managedURL(relativePath: asset.relativePath)), Data("corrupt".utf8))
    }

    func testTheProfileRemembersWhichBuildLastWroteItsSave() throws {
        let harness = try SessionHarness.make(seedBattery: Data([1, 2]))

        let sessionA = harness.makeSession()
        try sessionA.start(context: harness.contextA)
        try sessionA.stop()
        XCTAssertEqual(try harness.profiles.fetchSaveProfile(id: harness.profile.id)?.saveWrittenByBuildID, harness.buildA.id)

        let sessionB = harness.makeSession()
        try sessionB.start(context: harness.contextB)
        try sessionB.stop()
        XCTAssertEqual(try harness.profiles.fetchSaveProfile(id: harness.profile.id)?.saveWrittenByBuildID, harness.buildB.id)
    }

    func testAPendingMigrationIsAnnouncedOnceWhenItsFirstSaveIsWritten() throws {
        let harness = try SessionHarness.make()
        defer { try? FileManager.default.removeItem(at: harness.store.rootURL) }
        var profile = try XCTUnwrap(harness.profiles.fetchSaveProfile(id: harness.profile.id))
        profile.pendingMigrationFromProfileID = UUID()
        try harness.profiles.updateSaveProfile(profile)

        let session = harness.makeSession()
        try session.start(context: harness.contextA)
        XCTAssertFalse(session.migrationNoticeDue(), "nothing has been saved yet")
        let core = try XCTUnwrap(harness.factory.cores.last)
        core.writeBattery(Data([1, 2, 3]))
        try session.flushBattery()
        XCTAssertTrue(session.migrationNoticeDue())
        XCTAssertFalse(session.migrationNoticeDue(), "the player is told once per game")
        try session.stop(createAutoState: false)

        let plain = try SessionHarness.make()
        defer { try? FileManager.default.removeItem(at: plain.store.rootURL) }
        let other = plain.makeSession()
        try other.start(context: plain.contextA)
        try XCTUnwrap(plain.factory.cores.last).writeBattery(Data([1]))
        try other.flushBattery()
        XCTAssertFalse(other.migrationNoticeDue(), "a profile that isn't pending has nothing to announce")
        try other.stop(createAutoState: false)
    }

    func testSwitchingBuildsKeepsOneCopyForEachBuildThatWroteTheSave() throws {
        let harness = try SessionHarness.make(seedBattery: Data([1, 2]))
        var profile = try XCTUnwrap(harness.profiles.fetchSaveProfile(id: harness.profile.id))
        profile.saveWrittenByBuildID = harness.buildA.id
        try harness.profiles.updateSaveProfile(profile)
        let saves = PersistentSaveService(profiles: harness.profiles, assets: harness.assets, assetStore: harness.store)
        func copies() throws -> [SaveProfile] {
            try harness.profiles.fetchSaveProfiles(gameID: harness.game.id).filter { $0.id != profile.id }
        }
        func play(_ context: LaunchContext) throws {
            let session = harness.makeSession()
            try session.start(context: context)
            try session.stop()
        }

        try play(harness.contextB)
        let fromA = try XCTUnwrap(copies().first)
        XCTAssertEqual(try copies().map(\.displayName), ["Main before switching Builds"])
        XCTAssertEqual(fromA.copiedFromProfileID, profile.id)
        XCTAssertEqual(fromA.safetyCopyKind, .beforeSwitchingBuilds)
        XCTAssertEqual(fromA.saveWrittenByBuildID, harness.buildA.id)
        XCTAssertEqual(try harness.batteryData(of: fromA), Data([1, 2]))

        _ = try saves.replacePersistentSaveData(Data([3, 4]), profileID: profile.id, writtenByBuildID: harness.buildB.id)
        try play(harness.contextA)
        XCTAssertEqual(try copies().count, 2, "going back to A keeps B's save beside A's")
        XCTAssertEqual(try harness.batteryData(of: fromA), Data([1, 2]), "A's save isn't written over")
        let fromB = try XCTUnwrap(copies().first { $0.id != fromA.id })
        XCTAssertEqual(fromB.saveWrittenByBuildID, harness.buildB.id)
        XCTAssertEqual(try harness.batteryData(of: fromB), Data([3, 4]))

        _ = try saves.replacePersistentSaveData(Data([5, 6]), profileID: profile.id, writtenByBuildID: harness.buildA.id)
        try play(harness.contextB)
        XCTAssertEqual(try copies().map(\.id).sorted { $0.uuidString < $1.uuidString },
                       [fromA.id, fromB.id].sorted { $0.uuidString < $1.uuidString },
                       "the same switch again refreshes that Build's copy")
        XCTAssertEqual(try harness.batteryData(of: fromA), Data([5, 6]))

        try play(LaunchContext(gameID: harness.game.id, buildID: harness.buildB.id, saveProfileID: fromA.id))
        XCTAssertEqual(try copies().count, 2, "playing a copy elsewhere makes no copy of it")
    }

    func testNoCopyForTheSameBuildAnUnknownWriterOrAFreshCopy() throws {
        let harness = try SessionHarness.make(seedBattery: Data([1, 2]))
        func profileCount() throws -> Int { try harness.profiles.fetchSaveProfiles(gameID: harness.game.id).count }

        let unknownWriter = harness.makeSession()
        try unknownWriter.start(context: harness.contextB)
        try unknownWriter.stop()
        XCTAssertEqual(try profileCount(), 1, "a save with no recorded writer isn't copied")

        let sameBuild = harness.makeSession()
        try sameBuild.start(context: harness.contextB)
        try sameBuild.stop()
        XCTAssertEqual(try profileCount(), 1)

        var profile = try XCTUnwrap(harness.profiles.fetchSaveProfile(id: harness.profile.id))
        profile.saveWrittenByBuildID = harness.buildB.id
        try harness.profiles.updateSaveProfile(profile)
        let fresh = try DuplicateSaveProfile(profiles: harness.profiles, assets: harness.assets, assetStore: harness.store)
            .execute(sourceProfileID: harness.profile.id, name: "Main for A")
        let freshSession = harness.makeSession()
        try freshSession.start(context: LaunchContext(gameID: harness.game.id, buildID: harness.buildA.id, saveProfileID: fresh.id))
        try freshSession.stop()
        XCTAssertEqual(try profileCount(), 2, "the source still holds the copied save")
    }

    func testASaveWithNoRecordedWriterIsKeptWhenTheInferredWriterIsAnotherBuild() throws {
        let harness = try SessionHarness.make(seedBattery: Data([1, 2]))
        let profile = try XCTUnwrap(harness.profiles.fetchSaveProfile(id: harness.profile.id))
        let backup = BackUpSaveBeforeBuildSwitch(profiles: harness.profiles, assets: harness.assets, assetStore: harness.store)

        let none = try backup.execute(profile: profile, battery: Data([1, 2]), playingBuildID: harness.buildB.id)
        XCTAssertNil(none, "with no writer known there is nothing to compare")
        let same = try backup.execute(
            profile: profile, battery: Data([1, 2]), playingBuildID: harness.buildA.id, inferredWriterID: harness.buildA.id
        )
        XCTAssertNil(same, "the inferred writer is the Build about to play")
        let copy = try XCTUnwrap(backup.execute(
            profile: profile, battery: Data([1, 2]), playingBuildID: harness.buildB.id, inferredWriterID: harness.buildA.id
        ))
        XCTAssertEqual(copy.displayName, "Main before switching Builds")
        XCTAssertEqual(try harness.batteryData(of: copy), Data([1, 2]))
        XCTAssertEqual(copy.saveWrittenByBuildID, harness.buildA.id)
    }

    func testImportingASaveIntoAProfileKeepsItsOldSaveAsACopy() throws {
        let harness = try SessionHarness.make(seedBattery: Data([1, 2, 3]))
        var profile = try XCTUnwrap(harness.profiles.fetchSaveProfile(id: harness.profile.id))
        profile.saveWrittenByBuildID = harness.buildA.id
        try harness.profiles.updateSaveProfile(profile)
        let file = try harness.writeExternalFile(Data([9, 9]))

        let result = try harness.replaceSave().execute(profileID: profile.id, sourceURL: file)

        XCTAssertEqual(try harness.batteryData(of: result.profile), Data([9, 9]))
        XCTAssertNil(result.profile.saveWrittenByBuildID, "an imported file's writer isn't known")
        let copy = try XCTUnwrap(result.safetyCopy)
        XCTAssertEqual(copy.displayName, "Main before import")
        XCTAssertEqual(try harness.batteryData(of: copy), Data([1, 2, 3]))
    }

    func testImportingASaveIntoABlankProfileMakesNoCopy() throws {
        let harness = try SessionHarness.make()
        let result = try harness.replaceSave().execute(
            profileID: harness.profile.id,
            sourceURL: try harness.writeExternalFile(Data([7]))
        )
        XCTAssertNil(result.safetyCopy)
        XCTAssertEqual(try harness.batteryData(of: result.profile), Data([7]))
        XCTAssertEqual(try harness.profiles.fetchSaveProfiles(gameID: harness.game.id).count, 1)
    }

    func testImportingTwiceKeepsOneCopyHoldingTheSaveTheLastImportReplaced() throws {
        let harness = try SessionHarness.make(seedBattery: Data([1, 2, 3]))
        let first = try harness.replaceSave().execute(profileID: harness.profile.id, sourceURL: harness.writeExternalFile(Data([4])))
        let second = try harness.replaceSave().execute(profileID: harness.profile.id, sourceURL: harness.writeExternalFile(Data([5])))

        let copy = try XCTUnwrap(second.safetyCopy)
        XCTAssertEqual(copy.id, try XCTUnwrap(first.safetyCopy).id)
        XCTAssertEqual(copy.safetyCopyKind, .beforeImport)
        XCTAssertEqual(try harness.batteryData(of: copy), Data([4]))
        XCTAssertEqual(try harness.profiles.fetchSaveProfiles(gameID: harness.game.id).count, 2)
    }

    func testACopyFollowsItsSourcesNameWhenRefreshed() throws {
        let harness = try SessionHarness.make(seedBattery: Data([1]))
        _ = try harness.replaceSave().execute(profileID: harness.profile.id, sourceURL: harness.writeExternalFile(Data([2])))
        _ = try RenameSaveProfile(profiles: harness.profiles).execute(profileID: harness.profile.id, name: "Nuzlocke")
        let result = try harness.replaceSave().execute(profileID: harness.profile.id, sourceURL: harness.writeExternalFile(Data([3])))
        XCTAssertEqual(try XCTUnwrap(result.safetyCopy).displayName, "Nuzlocke before import")
    }

    func testACopyThePlayerRenamesIsLeftAlone() throws {
        let harness = try SessionHarness.make(seedBattery: Data([1]))
        let copy = try XCTUnwrap(harness.replaceSave()
            .execute(profileID: harness.profile.id, sourceURL: harness.writeExternalFile(Data([2]))).safetyCopy)
        let renames = RenameSaveProfile(profiles: harness.profiles)
        _ = try renames.execute(profileID: copy.id, name: copy.displayName)
        XCTAssertEqual(try harness.profiles.fetchSaveProfile(id: copy.id)?.safetyCopyKind, .beforeImport, "the same name is no rename")
        _ = try renames.execute(profileID: copy.id, name: "Before the boss")
        XCTAssertNil(try harness.profiles.fetchSaveProfile(id: copy.id)?.safetyCopyKind)

        let next = try harness.replaceSave().execute(profileID: harness.profile.id, sourceURL: harness.writeExternalFile(Data([3])))
        XCTAssertNotEqual(try XCTUnwrap(next.safetyCopy).id, copy.id)
        XCTAssertEqual(try harness.batteryData(of: copy), Data([1]))
    }

    func testACopyTheGameSavesIntoBecomesAPlaythroughOfItsOwn() throws {
        let harness = try SessionHarness.make(seedBattery: Data([1]))
        let copy = try XCTUnwrap(harness.replaceSave()
            .execute(profileID: harness.profile.id, sourceURL: harness.writeExternalFile(Data([2]))).safetyCopy)
        let context = LaunchContext(gameID: harness.game.id, buildID: harness.buildA.id, saveProfileID: copy.id)

        let unchanged = harness.makeSession()
        try unchanged.start(context: context)
        try unchanged.stop()
        XCTAssertEqual(try harness.profiles.fetchSaveProfile(id: copy.id)?.safetyCopyKind, .beforeImport,
                       "playing without saving leaves it a copy")

        let played = harness.makeSession()
        try played.start(context: context)
        try XCTUnwrap(harness.factory.cores.last).writeBattery(Data([7]))
        try played.stop()
        XCTAssertNil(try harness.profiles.fetchSaveProfile(id: copy.id)?.safetyCopyKind)

        let next = try harness.replaceSave().execute(profileID: harness.profile.id, sourceURL: harness.writeExternalFile(Data([3])))
        XCTAssertNotEqual(try XCTUnwrap(next.safetyCopy).id, copy.id, "the next import doesn't write over it")
        XCTAssertEqual(try harness.batteryData(of: copy), Data([7]))
    }

    func testPuttingBackACopyRestoresItsSaveAndKeepsTheReplacedOne() throws {
        let harness = try SessionHarness.make(seedBattery: Data([1]))
        var profile = try XCTUnwrap(harness.profiles.fetchSaveProfile(id: harness.profile.id))
        profile.saveWrittenByBuildID = harness.buildA.id
        try harness.profiles.updateSaveProfile(profile)
        let copy = try XCTUnwrap(harness.replaceSave()
            .execute(profileID: harness.profile.id, sourceURL: harness.writeExternalFile(Data([2]))).safetyCopy)
        let putBack = PutBackSafetyCopy(profiles: harness.profiles, assets: harness.assets, assetStore: harness.store)

        let result = try putBack.execute(copyID: copy.id)
        XCTAssertEqual(result.profile.id, harness.profile.id)
        XCTAssertEqual(try harness.batteryData(of: harness.profile), Data([1]))
        XCTAssertEqual(result.profile.saveWrittenByBuildID, harness.buildA.id, "the copy's writer comes back with it")
        XCTAssertEqual(try harness.batteryData(of: copy), Data([1]), "the copy put back is left as it was")
        let replaced = try XCTUnwrap(result.replacedSaveCopy)
        XCTAssertEqual(replaced.displayName, "Main before putting back")
        XCTAssertEqual(replaced.safetyCopyKind, .beforePuttingBack)
        XCTAssertEqual(try harness.batteryData(of: replaced), Data([2]))

        let undone = try putBack.execute(copyID: replaced.id)
        XCTAssertEqual(try harness.batteryData(of: harness.profile), Data([2]), "putting that copy back undoes it")
        XCTAssertEqual(try XCTUnwrap(undone.replacedSaveCopy).id, replaced.id)
        XCTAssertEqual(try harness.batteryData(of: replaced), Data([1]))
        XCTAssertEqual(try harness.profiles.fetchSaveProfiles(gameID: harness.game.id).count, 3)
    }

    func testOnlyASafetyCopyWithItsSourceCanBePutBack() throws {
        let harness = try SessionHarness.make(seedBattery: Data([1]))
        let putBack = PutBackSafetyCopy(profiles: harness.profiles, assets: harness.assets, assetStore: harness.store)
        let duplicate = try DuplicateSaveProfile(profiles: harness.profiles, assets: harness.assets, assetStore: harness.store)
            .execute(sourceProfileID: harness.profile.id, name: "Main Copy")
        XCTAssertThrowsError(try putBack.execute(copyID: duplicate.id)) {
            XCTAssertEqual($0 as? PutBackSafetyCopyError, .notASafetyCopy(duplicate.id))
        }

        let copy = try XCTUnwrap(harness.replaceSave()
            .execute(profileID: harness.profile.id, sourceURL: harness.writeExternalFile(Data([2]))).safetyCopy)
        try harness.profiles.deleteSaveProfile(id: harness.profile.id)
        XCTAssertThrowsError(try putBack.execute(copyID: copy.id)) {
            XCTAssertEqual($0 as? PutBackSafetyCopyError, .sourceNotFound(harness.profile.id))
        }
    }

    func testAnEmptyFileReplacesNothing() throws {
        let harness = try SessionHarness.make(seedBattery: Data([1, 2, 3]))
        XCTAssertThrowsError(try harness.replaceSave().execute(
            profileID: harness.profile.id,
            sourceURL: try harness.writeExternalFile(Data())
        )) { XCTAssertEqual($0 as? ReplaceBatterySaveError, .emptyFile) }
        XCTAssertEqual(try harness.profiles.fetchSaveProfiles(gameID: harness.game.id).count, 1)
        XCTAssertEqual(try harness.batteryData(of: harness.profile), Data([1, 2, 3]))
    }

    func testAnOversizedFileReplacesNothing() throws {
        let harness = try SessionHarness.make(seedBattery: Data([1, 2, 3]))
        let huge = try ImportTestFiles.sparse(
            at: FileManager.default.temporaryDirectory.appendingPathComponent("import-\(UUID().uuidString).sav"),
            byteCount: 5 * 1_048_576
        )
        XCTAssertThrowsError(try harness.replaceSave().execute(profileID: harness.profile.id, sourceURL: huge)) {
            XCTAssertEqual($0 as? ImportSizeError, .fileTooLarge(limit: ImportSizeLimit.batterySave.bytes))
        }
        XCTAssertEqual(try harness.profiles.fetchSaveProfiles(gameID: harness.game.id).count, 1)
        XCTAssertEqual(try harness.batteryData(of: harness.profile), Data([1, 2, 3]))
    }

    func testAutoStateIsNotOfferedOnceASharedProfileSaveIsNewer() throws {
        let harness = try SessionHarness.make(seedBattery: Data([1, 2]))
        let early = Date(timeIntervalSince1970: 1_700_000_000)
        let later = early.addingTimeInterval(60)

        let sessionA = harness.makeSession(now: early)
        try sessionA.start(context: harness.contextA)
        try sessionA.stop(createAutoState: true)
        XCTAssertNotNil(try sessionA.resumableAutoState(for: harness.contextA))

        let unchanged = harness.makeSession(now: later)
        try unchanged.start(context: harness.contextB)
        try unchanged.stop()
        XCTAssertNotNil(
            try sessionA.resumableAutoState(for: harness.contextA),
            "Build B played without changing the save, so there is nothing to roll back"
        )

        let sessionB = harness.makeSession(now: later)
        try sessionB.start(context: harness.contextB)
        try XCTUnwrap(harness.factory.cores.last).writeBattery(Data([3, 4]))
        try sessionB.stop()

        XCTAssertNil(
            try sessionA.resumableAutoState(for: harness.contextA),
            "restoring Build A's state would roll back the save Build B wrote"
        )
    }

    func testAutoResumePolicyDefaultsToAlwaysAndInherits() throws {
        let harness = try SessionHarness.make()
        let settings = InMemorySettingsStore()
        let session = harness.makeSession(settings: SettingsResolver(store: settings))
        let key = SettingKey.autoResumePolicy.rawValue

        XCTAssertEqual(session.autoResumePolicy(for: harness.contextA), .always)

        try settings.set(AutoResumePolicy.ask, key: key, scope: .app)
        XCTAssertEqual(session.autoResumePolicy(for: harness.contextA), .ask)

        try settings.set(AutoResumePolicy.never, key: key, scope: .build(harness.buildB.id))
        XCTAssertEqual(session.autoResumePolicy(for: harness.contextB), .never)
        XCTAssertEqual(session.autoResumePolicy(for: harness.contextA), .ask)

        try settings.setValueJSON("not json", key: key, scope: .app)
        XCTAssertEqual(session.autoResumePolicy(for: harness.contextA), .always)
    }
}

extension EmulationSessionTests {
    func testAFailedPruneKeepsTheAutoStateJustSaved() throws {
        let store = try ManagedFileStore(rootURL: FileManager.default.temporaryDirectory
            .appendingPathComponent("emulatorkit-prune-tests-\(UUID().uuidString)", isDirectory: true))
        let assets = InMemoryAssetRepository()
        let states = UndeletableSaveStateRepository()
        let service = SaveStateService(states: states, assets: assets, assetStore: store, retention: .init(keepCount: 1))
        let core = FakeEmulatorCore()
        try core.loadImage(Data(count: 0x8000), system: .gameBoy)
        let worker = SessionWorker(core: core)
        let context = LaunchContext(gameID: UUID(), buildID: UUID(), saveProfileID: UUID())

        _ = try service.save(worker: worker, context: context, kind: .auto, playtimeSeconds: 0)
        let second = try service.save(worker: worker, context: context, kind: .auto, playtimeSeconds: 1)

        let asset = try XCTUnwrap(assets.fetchAsset(id: second.stateAssetID))
        XCTAssertTrue(store.fileExists(at: try store.managedURL(relativePath: asset.relativePath)))
        XCTAssertTrue(try states.fetchSaveStates(buildID: context.buildID, saveProfileID: context.saveProfileID)
            .contains { $0.id == second.id })
    }
}

extension EmulationSessionTests {
    func testPlaytimeAndSessionCountAreRecordedWithoutTouchingModifiedAt() throws {
        let harness = try SessionHarness.make()
        let frame = 0.016742706
        let session = harness.makeSession(now: Date(timeIntervalSince1970: 1_700_000_500))
        try session.start(context: harness.contextA)
        _ = try session.stepFrame()
        _ = try session.stepFrame()
        try session.background()
        try session.background()

        var profile = try XCTUnwrap(harness.profiles.fetchSaveProfile(id: harness.profile.id))
        XCTAssertEqual(profile.totalPlaytimeSeconds, 2 * frame, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(harness.builds.fetchBuild(id: harness.buildA.id)).totalPlaytimeSeconds, 2 * frame, accuracy: 1e-9)
        XCTAssertEqual(profile.sessionCount, 1)
        XCTAssertEqual(profile.lastPlayedAt, Date(timeIntervalSince1970: 1_700_000_500))
        XCTAssertEqual(profile.modifiedAt, harness.profile.modifiedAt)

        try session.resume()
        _ = try session.stepFrame()
        try session.stop()
        profile = try XCTUnwrap(harness.profiles.fetchSaveProfile(id: harness.profile.id))
        XCTAssertEqual(profile.totalPlaytimeSeconds, 3 * frame, accuracy: 1e-9, "time isn't counted twice")
        XCTAssertEqual(try XCTUnwrap(harness.builds.fetchBuild(id: harness.buildA.id)).totalPlaytimeSeconds, 3 * frame, accuracy: 1e-9)
        XCTAssertEqual(try harness.builds.fetchBuild(id: harness.buildB.id)?.totalPlaytimeSeconds, 0)
        XCTAssertEqual(profile.sessionCount, 1, "one session, however many times it backgrounds")

        let next = harness.makeSession()
        try next.start(context: harness.contextB)
        _ = try next.stepFrame()
        XCTAssertEqual(next.playtimeSeconds, 4 * frame, accuracy: 1e-9)
        try next.stop()
        XCTAssertEqual(try XCTUnwrap(harness.builds.fetchBuild(id: harness.buildA.id)).totalPlaytimeSeconds, 3 * frame, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(harness.builds.fetchBuild(id: harness.buildB.id)).totalPlaytimeSeconds, frame, accuracy: 1e-9)
        XCTAssertEqual(try XCTUnwrap(harness.profiles.fetchSaveProfile(id: harness.profile.id)).totalPlaytimeSeconds, 4 * frame, accuracy: 1e-9)
    }
}

extension EmulationSessionTests {
    func testCheckpointReplacesItsPredecessorAndNeverAppearsInSaveStates() throws {
        let harness = try SessionHarness.make()
        let session = harness.makeSession()
        try session.start(context: harness.contextA)
        for _ in 0..<3583 { _ = try session.stepFrame() }
        XCTAssertFalse(try session.saveCrashRecoveryIfDue())
        _ = try session.stepFrame()
        XCTAssertTrue(try session.saveCrashRecoveryIfDue())
        let first = try XCTUnwrap(harness.states.fetchSaveStates(buildID: harness.buildA.id, saveProfileID: harness.profile.id).first)
        let firstAsset = try XCTUnwrap(harness.assets.fetchAsset(id: first.stateAssetID))
        XCTAssertEqual(first.kind, .crashRecovery)
        XCTAssertTrue(try session.saveStates().isEmpty)
        for _ in 0..<3584 { _ = try session.stepFrame() }
        XCTAssertTrue(try session.saveCrashRecoveryIfDue())
        let states = try harness.states.fetchSaveStates(buildID: harness.buildA.id, saveProfileID: harness.profile.id)
        XCTAssertEqual(states.count, 1)
        XCTAssertGreaterThan(try XCTUnwrap(states.first).playtimeSeconds, first.playtimeSeconds)
        XCTAssertNil(try harness.assets.fetchAsset(id: first.stateAssetID))
        XCTAssertFalse(harness.store.fileExists(at: try harness.store.managedURL(relativePath: firstAsset.relativePath)))
        try session.stop(createAutoState: false, discardUnsaved: true)
        XCTAssertTrue(try harness.states.fetchSaveStates(buildID: harness.buildA.id, saveProfileID: harness.profile.id).isEmpty)
    }

    func testAutoStateRemovesCheckpointAndBackgroundClearsOpenMarker() throws {
        let harness = try SessionHarness.make()
        let history = SessionLaunchHistory(store: InMemorySettingsStore())
        let session = harness.makeSession(history: history)
        try session.start(context: harness.contextA)
        for _ in 0..<3584 { _ = try session.stepFrame() }
        XCTAssertTrue(try session.saveCrashRecoveryIfDue())
        let checkpoint = try XCTUnwrap(harness.states.fetchSaveStates(buildID: harness.buildA.id, saveProfileID: harness.profile.id).first)
        XCTAssertEqual(try history.launchAction(checkpoint: checkpoint), .recover(harness.contextA, checkpoint))
        try session.background()
        XCTAssertEqual(try harness.states.fetchSaveStates(buildID: harness.buildA.id, saveProfileID: harness.profile.id).map(\.kind), [.auto])
        XCTAssertEqual(try history.launchAction(checkpoint: nil), .reopen(harness.contextA))
        try session.resume()
        XCTAssertEqual(try history.context(), harness.contextA)
        try session.stop()
        XCTAssertEqual(try history.launchAction(checkpoint: checkpoint), .library)
    }

    func testFailedBackgroundAutoStateKeepsTheSessionOpenForRecovery() throws {
        let harness = try SessionHarness.make()
        let history = SessionLaunchHistory(store: InMemorySettingsStore())
        let session = harness.makeSession(history: history)
        try session.start(context: harness.contextA)
        for _ in 0..<3584 { _ = try session.stepFrame() }
        XCTAssertTrue(try session.saveCrashRecoveryIfDue())
        let checkpoint = try XCTUnwrap(harness.states.fetchSaveStates(buildID: harness.buildA.id, saveProfileID: harness.profile.id).first)
        let directory = harness.store.stateURL(stateID: UUID()).deletingLastPathComponent()
        let moved = directory.appendingPathExtension("kept")
        try FileManager.default.moveItem(at: directory, to: moved)
        try Data().write(to: directory)
        defer {
            try? FileManager.default.removeItem(at: directory)
            try? FileManager.default.moveItem(at: moved, to: directory)
        }
        XCTAssertThrowsError(try session.background())
        XCTAssertEqual(try history.launchAction(checkpoint: checkpoint), .recover(harness.contextA, checkpoint))
    }

    func testNextLaunchOfBuildRemovesItsCheckpointAcrossProfilesButKeepsOtherBuilds() throws {
        let harness = try SessionHarness.make()
        let service = SaveStateService(states: harness.states, assets: harness.assets, assetStore: harness.store)
        let worker = SessionWorker(core: FakeEmulatorCore())
        let old = try service.save(worker: worker, context: harness.contextA, kind: .crashRecovery, playtimeSeconds: 60)
        let otherBuild = try service.save(worker: worker, context: harness.contextB, kind: .crashRecovery, playtimeSeconds: 60)
        let profile = SaveProfile(id: UUID(), gameID: harness.game.id, displayName: "Other", createdAt: Date(), modifiedAt: Date())
        try harness.profiles.insertSaveProfile(profile)
        let context = LaunchContext(gameID: harness.game.id, buildID: harness.buildA.id, saveProfileID: profile.id)
        try harness.makeSession().start(context: context)
        XCTAssertNil(try harness.states.fetchSaveState(id: old.id))
        XCTAssertEqual(try harness.states.fetchSaveState(id: otherBuild.id), otherBuild)
    }

    func testRecoveryStartsOnlyWhenChosenAndKeepsCheckpointIfRecoveryCrashes() throws {
        let harness = try SessionHarness.make()
        let history = SessionLaunchHistory(store: InMemorySettingsStore())
        let first = harness.makeSession(history: history)
        try first.start(context: harness.contextA)
        for _ in 0..<3584 { _ = try first.stepFrame() }
        XCTAssertTrue(try first.saveCrashRecoveryIfDue())
        let checkpoint = try XCTUnwrap(harness.states.fetchSaveStates(buildID: harness.buildA.id, saveProfileID: harness.profile.id).first)
        let before = harness.factory.cores.count
        XCTAssertEqual(try history.launchAction(checkpoint: checkpoint), .recover(harness.contextA, checkpoint))
        XCTAssertEqual(harness.factory.cores.count, before)
        let recovery = harness.makeSession(history: history)
        XCTAssertEqual(try recovery.start(context: harness.contextA, resumeFrom: checkpoint), .restored(checkpoint))
        XCTAssertEqual(try history.launchAction(checkpoint: checkpoint), .recover(harness.contextA, checkpoint))
    }

    func testTheGameSaveIsWrittenDuringPlayAtMostEveryFiveSeconds() throws {
        let harness = try SessionHarness.make(seedBattery: Data([1, 2]))
        let session = harness.makeSession()
        try session.start(context: harness.contextA)
        try XCTUnwrap(harness.factory.cores.last).writeBattery(Data([3, 4]))

        for _ in 0..<298 {
            _ = try session.stepFrame()
            XCTAssertFalse(try session.flushBatteryIfChanged())
        }
        XCTAssertEqual(try harness.batteryData(of: harness.profile), Data([1, 2]), "under five seconds played")

        _ = try session.stepFrame()
        XCTAssertTrue(try session.flushBatteryIfChanged())
        XCTAssertEqual(try harness.batteryData(of: harness.profile), Data([3, 4]))

        for _ in 0..<300 { _ = try session.stepFrame() }
        XCTAssertFalse(try session.flushBatteryIfChanged(), "an unchanged save isn't written again")
    }

    func testASaveWhoseClockOnlyKeptTimeIsNotWrittenOrNewerThanAState() throws {
        // The first byte stands for the cartridge RAM and the second for a clock that moves on
        // every read, as an MBC3 cartridge's does.
        let harness = try SessionHarness.make(seedBattery: Data([1, 0]))
        let session = harness.makeSession()
        try session.start(context: harness.contextA)
        let core = try XCTUnwrap(harness.factory.cores.last)
        core.saveChanged = { old, new in old.first != new.first }

        core.writeBattery(Data([1, 5]))
        for _ in 0..<300 { _ = try session.stepFrame() }
        XCTAssertFalse(try session.flushBatteryIfChanged(), "a clock that kept time isn't written")
        let state = try session.saveManualState(label: "before")
        core.writeBattery(Data([1, 9]))
        XCTAssertFalse(try session.loadingWouldRollBackSave(state), "loading asks nothing when the game hasn't saved")

        core.writeBattery(Data([2, 10]))
        XCTAssertTrue(try session.loadingWouldRollBackSave(state), "a save the game made is newer than the state")
        for _ in 0..<300 { _ = try session.stepFrame() }
        XCTAssertTrue(try session.flushBatteryIfChanged())
        XCTAssertEqual(try harness.batteryData(of: harness.profile), Data([2, 10]))
    }

    func testAFailedBatteryWriteStillSavesTheAutoState() throws {
        let harness = try SessionHarness.make(seedBattery: Data([1, 2]))
        let session = harness.makeSession()
        try session.start(context: harness.contextA)
        _ = try session.stepFrame()
        try harness.breakSaveDirectory()

        XCTAssertThrowsError(try session.background()) { error in
            XCTAssertEqual((error as? SessionSaveError)?.failures.count, 1, "only the battery write failed")
        }
        let autos = try harness.states.fetchSaveStates(buildID: harness.buildA.id, saveProfileID: harness.profile.id)
        XCTAssertEqual(autos.map(\.kind), [.auto])
        XCTAssertNotNil(try session.resumableAutoState(for: harness.contextA), "the state is the way back to the unsaved game")
        XCTAssertEqual(try XCTUnwrap(harness.builds.fetchBuild(id: harness.buildA.id)).totalPlaytimeSeconds, 0.016742706, accuracy: 1e-9)
        XCTAssertEqual(try harness.builds.fetchBuild(id: harness.buildA.id)?.totalPlaytimeSeconds,
                       try harness.profiles.fetchSaveProfile(id: harness.profile.id)?.totalPlaytimeSeconds)
    }

    func testAFailedStopStaysOpenToRetryOrToCloseWithoutSaving() throws {
        let harness = try SessionHarness.make(seedBattery: Data([1, 2]))
        let session = harness.makeSession()
        try session.start(context: harness.contextA)
        try XCTUnwrap(harness.factory.cores.last).writeBattery(Data([5]))
        try harness.breakSaveDirectory()

        XCTAssertThrowsError(try session.stop(createAutoState: true))
        XCTAssertEqual(session.state, .paused(harness.contextA))
        try harness.repairSaveDirectory()
        try session.stop(createAutoState: true)
        XCTAssertEqual(session.state, .stopped)
        XCTAssertEqual(try harness.batteryData(of: harness.profile), Data([5]))

        let second = harness.makeSession()
        try second.start(context: harness.contextA)
        try XCTUnwrap(harness.factory.cores.last).writeBattery(Data([6]))
        try harness.breakSaveDirectory()
        XCTAssertThrowsError(try second.stop(createAutoState: true))
        let statesBefore = try harness.states.fetchSaveStates(buildID: harness.buildA.id, saveProfileID: harness.profile.id)

        try second.stop(createAutoState: true, discardUnsaved: true)
        XCTAssertEqual(second.state, .stopped)
        XCTAssertEqual(
            try harness.states.fetchSaveStates(buildID: harness.buildA.id, saveProfileID: harness.profile.id),
            statesBefore,
            "closing without saving writes nothing"
        )
    }

    func testLoadingAnOlderStateWarnsAndKeepsTheNewerSaveAsACopy() throws {
        let harness = try SessionHarness.make(seedBattery: Data([1]))
        let first = harness.makeSession(now: Date(timeIntervalSince1970: 1_700_000_000))
        try first.start(context: harness.contextA)
        let old = try first.saveManualState(label: "old")
        try first.stop()
        _ = try ReplaceBatterySave(
            profiles: harness.profiles,
            assets: harness.assets,
            assetStore: harness.store,
            now: { Date(timeIntervalSince1970: 1_700_000_100) }
        ).execute(profileID: harness.profile.id, sourceURL: harness.writeExternalFile(Data([9])))

        let second = harness.makeSession(now: Date(timeIntervalSince1970: 1_700_000_200))
        try second.start(context: harness.contextA)
        XCTAssertTrue(try second.loadingWouldRollBackSave(old))
        XCTAssertFalse(try second.loadingWouldRollBackSave(second.saveManualState(label: "new")))

        let copy = try XCTUnwrap(second.loadStateKeepingCopy(old))
        try second.stop()

        XCTAssertEqual(copy.displayName, "Main before loading state")
        XCTAssertEqual(copy.safetyCopyKind, .beforeLoadingState)
        XCTAssertEqual(try harness.batteryData(of: copy), Data([9]))
        XCTAssertEqual(try harness.batteryData(of: harness.profile), Data([1]), "the state's save, as chosen")
    }

    func testUndoGoesBackToWhereTheGameWasBeforeAStateWasLoaded() throws {
        let harness = try SessionHarness.make(seedBattery: Data([1]))
        let session = harness.makeSession()
        try session.start(context: harness.contextA)
        let core = try XCTUnwrap(harness.factory.cores.last)
        let state = try session.saveManualState()
        XCTAssertFalse(session.canUndoLoadingState)

        core.writeBattery(Data([2]))
        XCTAssertNotNil(try session.loadStateKeepingCopy(state))
        XCTAssertEqual(try core.persistentSaveData(), Data([1]))
        XCTAssertTrue(session.canUndoLoadingState)
        try session.undoLoadingState()
        XCTAssertFalse(session.canUndoLoadingState)
        XCTAssertEqual(try core.persistentSaveData(), Data([2]))
        XCTAssertEqual(try session.saveStates().map(\.id), [state.id], "the moment is not a state in the list")
        try session.stop()
        XCTAssertEqual(try harness.batteryData(of: harness.profile), Data([2]))
    }

    func testUndoKeepsASaveMadeSinceTheStateWasLoaded() throws {
        let harness = try SessionHarness.make(seedBattery: Data([1]))
        let session = harness.makeSession()
        try session.start(context: harness.contextA)
        let core = try XCTUnwrap(harness.factory.cores.last)
        let state = try session.saveManualState()
        try session.loadState(state)
        core.writeBattery(Data([7]))
        try session.undoLoadingState()
        XCTAssertEqual(try core.persistentSaveData(), Data([1]))
        let copy = try XCTUnwrap(harness.profiles.fetchSaveProfiles(gameID: harness.profile.gameID)
            .first { $0.safetyCopyKind == .beforeLoadingState })
        XCTAssertEqual(try harness.batteryData(of: copy), Data([7]))
    }

    func testRestartingTheGameEndsUndo() throws {
        let harness = try SessionHarness.make(seedBattery: Data([1]))
        let session = harness.makeSession()
        try session.start(context: harness.contextA)
        try session.loadState(session.saveManualState())
        XCTAssertTrue(session.canUndoLoadingState)
        try session.restart()
        XCTAssertFalse(session.canUndoLoadingState)
    }

    func testASaveTheGameDidNotChangeKeepsItsModifiedTimeWhenBackgroundedOrClosed() throws {
        let harness = try SessionHarness.make(seedBattery: Data([1]))
        let clock = TimedStateClock()
        let session = harness.makeSession(clock: { clock.now })
        try session.start(context: harness.contextA)
        let before = try XCTUnwrap(harness.profiles.fetchSaveProfile(id: harness.profile.id)).modifiedAt

        clock.advance(60)
        try session.background()
        XCTAssertEqual(try XCTUnwrap(harness.profiles.fetchSaveProfile(id: harness.profile.id)).modifiedAt, before)
        clock.advance(60)
        try session.stop()
        XCTAssertEqual(try XCTUnwrap(harness.profiles.fetchSaveProfile(id: harness.profile.id)).modifiedAt, before)

        let second = harness.makeSession(clock: { clock.now })
        try second.start(context: harness.contextA)
        try XCTUnwrap(harness.factory.cores.last).writeBattery(Data([2]))
        clock.advance(60)
        try second.background()
        let saved = try XCTUnwrap(harness.profiles.fetchSaveProfile(id: harness.profile.id)).modifiedAt
        XCTAssertEqual(saved, clock.now, "a save the game made is when the save changed")
        XCTAssertGreaterThan(saved, before)
    }

    func testLoadingAnEarlierStateAfterBackgroundingWithoutSavingNeedsNoCopy() throws {
        let harness = try SessionHarness.make(seedBattery: Data([1]))
        let clock = TimedStateClock()
        let session = harness.makeSession(clock: { clock.now })
        try session.start(context: harness.contextA)
        clock.advance(10)
        let state = try session.saveManualState(label: "earlier")
        clock.advance(60)
        try session.background()
        try session.resume()

        XCTAssertFalse(try session.loadingWouldRollBackSave(state), "the game saved nothing since the state")
    }

    func testLoadingStatesRepeatedlyKeepsOneCopyRefreshedWithTheLatestSave() throws {
        let harness = try SessionHarness.make(seedBattery: Data([1]))
        let session = harness.makeSession()
        try session.start(context: harness.contextA)
        let state = try session.saveManualState(label: "earlier")

        let first = try XCTUnwrap(session.loadStateKeepingCopy(state))
        let second = try XCTUnwrap(session.loadStateKeepingCopy(state))
        let third = try XCTUnwrap(session.loadStateKeepingCopy(state))
        XCTAssertEqual(second.id, first.id)
        XCTAssertEqual(third.id, first.id)
        XCTAssertEqual(first.displayName, "Main before loading state")
        XCTAssertEqual(try harness.batteryData(of: first), Data([1]))
        XCTAssertEqual(try harness.profiles.fetchSaveProfiles(gameID: harness.game.id).count, 2, "the save and one copy")

        // A save the game made since replaces what the copy holds, so copies never pile up.
        try XCTUnwrap(harness.factory.cores.last).writeBattery(Data([9]))
        let changed = try XCTUnwrap(session.loadStateKeepingCopy(state))
        XCTAssertEqual(changed.id, first.id)
        XCTAssertEqual(try harness.batteryData(of: changed), Data([9]))
        XCTAssertEqual(try harness.profiles.fetchSaveProfiles(gameID: harness.game.id).count, 2)
    }

    func testAFailedLoadKeepsACopyAnEarlierLoadMade() throws {
        let harness = try SessionHarness.make(seedBattery: Data([1]))
        let session = harness.makeSession()
        try session.start(context: harness.contextA)
        let state = try session.saveManualState(label: "earlier")
        let kept = try XCTUnwrap(session.loadStateKeepingCopy(state))

        let core = try XCTUnwrap(harness.factory.cores.last)
        core.failsNextStateLoadPartway = true
        XCTAssertThrowsError(try session.loadStateKeepingCopy(state))

        let profiles = try harness.profiles.fetchSaveProfiles(gameID: harness.game.id)
        XCTAssertEqual(profiles.count, 2, "the copy the first load made is still there")
        XCTAssertTrue(profiles.contains { $0.id == kept.id })
        XCTAssertEqual(try harness.batteryData(of: kept), Data([1]))
    }

    func testAnInGameSaveNotYetWrittenIsKeptInTheCopy() throws {
        let harness = try SessionHarness.make(seedBattery: Data([1]))
        let session = harness.makeSession()
        try session.start(context: harness.contextA)
        let state = try session.saveManualState(label: "before")
        let core = try XCTUnwrap(harness.factory.cores.last)
        core.writeBattery(Data([9]))

        XCTAssertTrue(try session.loadingWouldRollBackSave(state))
        let copy = try XCTUnwrap(session.loadStateKeepingCopy(state))
        XCTAssertEqual(try harness.batteryData(of: copy), Data([9]), "the unwritten save is in the copy")
        XCTAssertEqual(try core.persistentSaveData(), Data([1]), "the state is loaded")
        try session.stop()
        XCTAssertEqual(try harness.batteryData(of: harness.profile), Data([1]))
        XCTAssertEqual(try harness.profiles.fetchSaveProfiles(gameID: harness.game.id).count, 2)
    }

    func testTakingAStateWritesTheGameSaveFirst() throws {
        let harness = try SessionHarness.make(seedBattery: Data([1]))
        let session = harness.makeSession()
        try session.start(context: harness.contextA)
        try XCTUnwrap(harness.factory.cores.last).writeBattery(Data([9]))

        let state = try session.saveManualState(label: "after saving")
        XCTAssertEqual(try harness.batteryData(of: harness.profile), Data([9]))
        XCTAssertFalse(try session.loadingWouldRollBackSave(state), "the state holds every save made so far")
    }

    func testLoadingWithNothingSavedSinceTheStateDoesNotWarn() throws {
        let harness = try SessionHarness.make(seedBattery: Data([1]))
        let session = harness.makeSession()
        try session.start(context: harness.contextA)
        let state = try session.saveManualState(label: "now")
        _ = try session.stepFrame()
        XCTAssertFalse(try session.loadingWouldRollBackSave(state))

        let noBattery = try SessionHarness.make()
        let other = noBattery.makeSession()
        try other.start(context: noBattery.contextA)
        let otherState = try other.saveManualState(label: "now")
        XCTAssertFalse(try other.loadingWouldRollBackSave(otherState), "a game without a save has nothing to lose")
    }

    func testLoadingAStateFromBackupProtectsTheCurrentBatterySave() throws {
        let harness = try SessionHarness.make(seedBattery: Data([1]))
        let session = harness.makeSession()
        try session.start(context: harness.contextA)
        var state = try session.saveManualState(label: "Restored")
        state.restoredFromBackup = true
        XCTAssertTrue(try session.loadingWouldRollBackSave(state))
    }

    func testASaveThatCantBeWrittenStopsTheLoad() throws {
        let harness = try SessionHarness.make(seedBattery: Data([1]))
        let session = harness.makeSession()
        try session.start(context: harness.contextA)
        let state = try session.saveManualState(label: "before")
        let core = try XCTUnwrap(harness.factory.cores.last)
        core.writeBattery(Data([9]))
        try harness.breakSaveDirectory()

        XCTAssertThrowsError(try session.loadStateKeepingCopy(state))
        XCTAssertEqual(try core.persistentSaveData(), Data([9]), "nothing was loaded")
        XCTAssertEqual(try harness.profiles.fetchSaveProfiles(gameID: harness.game.id).count, 1)
        try harness.repairSaveDirectory()
        let copy = try XCTUnwrap(session.loadStateKeepingCopy(state))
        XCTAssertEqual(try harness.batteryData(of: copy), Data([9]), "trying again works once the save can be written")
    }

    func testAStateThatFailsPartwayPutsTheLatestSaveBack() throws {
        let harness = try SessionHarness.make(seedBattery: Data([1]))
        let session = harness.makeSession()
        try session.start(context: harness.contextA)
        let state = try session.saveManualState(label: "before")
        let core = try XCTUnwrap(harness.factory.cores.last)
        core.writeBattery(Data([9]))
        core.failsNextStateLoadPartway = true

        XCTAssertThrowsError(try session.loadStateKeepingCopy(state))
        XCTAssertEqual(try core.persistentSaveData(), Data([9]), "the game has its latest save again")
        XCTAssertEqual(
            try harness.profiles.fetchSaveProfiles(gameID: harness.game.id).count, 1,
            "with the save back in the game, the copy isn't needed"
        )
        try session.stop()
        XCTAssertEqual(try harness.batteryData(of: harness.profile), Data([9]))

        // The plain load, used when nothing is at risk, puts the written save back the same way.
        let second = harness.makeSession()
        try second.start(context: harness.contextA)
        let fresh = try second.saveManualState(label: "fresh")
        let secondCore = try XCTUnwrap(harness.factory.cores.last)
        secondCore.failsNextStateLoadPartway = true
        XCTAssertThrowsError(try second.loadState(fresh)) { error in
            guard case .stateLoadFailedPartway? = error as? FakeEmulatorCoreError else {
                return XCTFail("expected the core's own error, got \(error)")
            }
        }
        XCTAssertEqual(try secondCore.persistentSaveData(), Data([9]))
    }
}

private final class PlusSwitch: @unchecked Sendable {
    private let lock = NSLock()
    private var _owned = true
    var owned: Bool {
        get { lock.withLock { _owned } }
        set { lock.withLock { _owned = newValue } }
    }
}

private final class TimedStateClock: @unchecked Sendable {
    private let lock = NSLock()
    private var date = Date(timeIntervalSince1970: 1_700_000_000)
    private var ownership = true
    var now: Date { lock.withLock { date } }
    var owned: Bool { lock.withLock { ownership } }
    func advance(_ seconds: TimeInterval) { lock.withLock { date.addTimeInterval(seconds) } }
    func setOwned(_ owned: Bool) { lock.withLock { ownership = owned } }
}

/// Fails every delete, so pruning old Auto States fails.
private final class UndeletableSaveStateRepository: SaveStateRepository, @unchecked Sendable {
    private let inner = InMemorySaveStateRepository()
    struct Refused: Error {}

    func insertSaveState(_ state: SaveState) throws { try inner.insertSaveState(state) }
    func updateSaveState(_ state: SaveState) throws { try inner.updateSaveState(state) }
    func fetchSaveStates(buildID: UUID, saveProfileID: UUID) throws -> [SaveState] {
        try inner.fetchSaveStates(buildID: buildID, saveProfileID: saveProfileID)
    }
    func fetchSaveStates(saveProfileID: UUID) throws -> [SaveState] {
        try inner.fetchSaveStates(saveProfileID: saveProfileID)
    }
    func fetchSaveState(id: UUID) throws -> SaveState? { try inner.fetchSaveState(id: id) }
    func renameSaveState(id: UUID, label: String?) throws { try inner.renameSaveState(id: id, label: label) }
    func reassignSaveStates(buildID: UUID, fromSaveProfileID: UUID, toSaveProfileID: UUID) throws {
        try inner.reassignSaveStates(buildID: buildID, fromSaveProfileID: fromSaveProfileID, toSaveProfileID: toSaveProfileID)
    }
    func deleteSaveState(id: UUID) throws { throw Refused() }
}

private struct RefusingAssetUpdateRepository: ManagedAssetRepository {
    let inner: InMemoryAssetRepository
    struct Refused: Error {}

    func fetchAsset(id: UUID) throws -> ManagedAsset? { try inner.fetchAsset(id: id) }
    func fetchSourceAsset(kind: ManagedAssetKind, sha256: String) throws -> ManagedAsset? {
        try inner.fetchSourceAsset(kind: kind, sha256: sha256)
    }
    func fetchAsset(relativePath: String) throws -> ManagedAsset? { try inner.fetchAsset(relativePath: relativePath) }
    func insertAsset(_ asset: ManagedAsset) throws { try inner.insertAsset(asset) }
    func updateMutableAsset(_ asset: ManagedAsset) throws { throw Refused() }
    func deleteAsset(id: UUID) throws { try inner.deleteAsset(id: id) }
}

struct SessionHarness {
    let game: Game
    let buildA: Build
    let buildB: Build
    let profile: SaveProfile
    let contextA: LaunchContext
    let contextB: LaunchContext
    let builds: InMemoryBuildRepository
    let profiles: InMemorySaveProfileRepository
    let states: InMemorySaveStateRepository
    let assets: InMemoryAssetRepository
    let store: ManagedFileStore
    let factory: CapturingCoreFactory

    /// Without images, both Builds are Game Boy Color games filled with 0s and 1s.
    static func make(seedBattery: Data? = nil, imageA: Data? = nil, imageB: Data? = nil) throws -> SessionHarness {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let game = Game(
            id: UUID(),
            primaryTitle: "Test",
            systemFamily: "gameboy",
            createdAt: now,
            modifiedAt: now
        )
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("emulatorkit-session-tests-\(UUID().uuidString)", isDirectory: true)
        let store = try ManagedFileStore(rootURL: root)
        let assets = InMemoryAssetRepository()

        func makeROMAsset(_ image: Data?, bytes: UInt8) throws -> ManagedAsset {
            let source = root.appendingPathComponent("source-\(UUID().uuidString).gb")
            var filled = Data(repeating: bytes, count: 0x8000)
            filled[0x143] = 0x80
            try (image ?? filled).write(to: source)
            let staged = try store.stageCopy(from: source, transactionID: UUID())
            let hash = try store.hashFile(at: staged)
            let destination = try store.commitSourceROM(stagedURL: staged, sha256: hash)
            let asset = ManagedAsset(
                id: UUID(),
                kind: .sourceImage,
                storageClass: .source,
                contentSHA256: hash,
                byteLength: Int64((image ?? filled).count),
                relativePath: try store.managedRelativePath(for: destination),
                originalFilename: source.lastPathComponent,
                integrityStatus: .verified,
                createdAt: now
            )
            try assets.insertAsset(asset)
            return asset
        }

        func system(_ image: Data?) -> GameSystem {
            guard let image else { return .gameBoyColor }
            return image[0x143] == 0x80 || image[0x143] == 0xC0 ? .gameBoyColor : .gameBoy
        }
        let romA = try makeROMAsset(imageA, bytes: 0)
        let romB = try makeROMAsset(imageB, bytes: 1)
        let buildA = Build(
            id: UUID(),
            gameID: game.id,
            system: system(imageA),
            displayName: "A",
            imageAssetID: romA.id,
            imageSHA256: romA.contentSHA256,
            sourceKind: .importedImage,
            isBase: true,
            createdAt: now,
            modifiedAt: now
        )
        let buildB = Build(
            id: UUID(),
            gameID: game.id,
            system: system(imageB),
            displayName: "B",
            imageAssetID: romB.id,
            imageSHA256: romB.contentSHA256,
            sourceKind: .importedImage,
            isBase: false,
            createdAt: now,
            modifiedAt: now
        )
        var profile = SaveProfile(
            id: UUID(),
            gameID: game.id,
            displayName: "Main",
            createdAt: now,
            modifiedAt: now
        )

        if let seedBattery {
            let destination = store.persistentSaveURL(profileID: profile.id)
            try store.writeDataAtomically(seedBattery, to: destination)
            let asset = ManagedAsset(
                id: UUID(),
                kind: .persistentSave,
                storageClass: .userData,
                contentSHA256: try store.hashFile(at: destination),
                byteLength: Int64(seedBattery.count),
                relativePath: try store.managedRelativePath(for: destination),
                integrityStatus: .verified,
                createdAt: now
            )
            try assets.insertAsset(asset)
            profile.persistentSaveAssetID = asset.id
        }

        let builds = InMemoryBuildRepository([buildA, buildB])
        let profiles = InMemorySaveProfileRepository([profile])
        let states = InMemorySaveStateRepository()
        let factory = CapturingCoreFactory()

        return SessionHarness(
            game: game,
            buildA: buildA,
            buildB: buildB,
            profile: profile,
            contextA: LaunchContext(gameID: game.id, buildID: buildA.id, saveProfileID: profile.id),
            contextB: LaunchContext(gameID: game.id, buildID: buildB.id, saveProfileID: profile.id),
            builds: builds,
            profiles: profiles,
            states: states,
            assets: assets,
            store: store,
            factory: factory
        )
    }

    /// Puts a file where the profile's save directory goes, so writing the battery save fails.
    func breakSaveDirectory() throws {
        let directory = store.persistentSaveURL(profileID: profile.id).deletingLastPathComponent()
        try? FileManager.default.removeItem(at: directory)
        try Data().write(to: directory)
    }

    func repairSaveDirectory() throws {
        try FileManager.default.removeItem(at: store.persistentSaveURL(profileID: profile.id).deletingLastPathComponent())
    }

    func replaceSave() -> ReplaceBatterySave {
        ReplaceBatterySave(profiles: profiles, assets: assets, assetStore: store)
    }

    func writeExternalFile(_ data: Data) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("import-\(UUID().uuidString).sav")
        try data.write(to: url)
        return url
    }

    func batteryData(of profile: SaveProfile) throws -> Data? {
        let current = try XCTUnwrap(profiles.fetchSaveProfile(id: profile.id))
        guard let assetID = current.persistentSaveAssetID, let asset = try assets.fetchAsset(id: assetID) else { return nil }
        return try store.readData(at: store.managedURL(relativePath: asset.relativePath))
    }

    func makeSession(
        settings: SettingsResolver? = nil,
        history: SessionLaunchHistory? = nil,
        thumbnails: (any FrameImageEncoding)? = nil,
        cheats: (any BuildCheatRepository)? = nil,
        writesTimedStates: @escaping @Sendable () -> Bool = { false },
        choosesHardwareModel: @escaping @Sendable () -> Bool = { true },
        drawsSuperGameBoyBorders: @escaping @Sendable () -> Bool = { true },
        clock: (@Sendable () -> Date)? = nil,
        now: Date = Date(timeIntervalSince1970: 1_700_000_000),
        playtime: PlaytimeClock = PlaytimeClock()
    ) -> EmulationSession {
        EmulationSession(
            builds: builds,
            profiles: profiles,
            states: states,
            assets: assets,
            assetStore: store,
            imageResolver: TestBuildROMResolver(builds: builds, assets: assets, store: store),
            coreRegistry: CoreRegistry(factories: [factory]),
            settings: settings,
            launchHistory: history,
            thumbnails: thumbnails,
            cheats: cheats,
            writesTimedStates: writesTimedStates,
            choosesHardwareModel: choosesHardwareModel,
            drawsSuperGameBoyBorders: drawsSuperGameBoyBorders,
            now: clock ?? { now },
            playtime: playtime
        )
    }

    func gameplayHardware(
        settings: InMemorySettingsStore, choosesModel: @escaping @Sendable () -> Bool = { true }
    ) -> GameplayHardware {
        GameplayHardware(
            builds: builds,
            settings: SettingsResolver(store: settings),
            automatic: AutomaticHardware(
                builds: builds, profiles: profiles, states: states, assets: assets, assetStore: store,
                coreRegistry: CoreRegistry(factories: [factory]), settings: settings
            ),
            choosesModel: choosesModel
        )
    }

    func loadPersistentSave(profile: SaveProfile) throws -> Data? {
        guard let assetID = profile.persistentSaveAssetID,
              let asset = try assets.fetchAsset(id: assetID) else { return nil }
        return try store.readData(at: store.managedURL(relativePath: asset.relativePath))
    }
}

final class CapturingCoreFactory: EmulatorCoreFactory, @unchecked Sendable {
    let descriptor = CoreDescriptor(identifier: "sameboy", version: "1.0.3")
    let supportedSystems: Set<GameSystem> = [.gameBoy, .gameBoyColor]
    private(set) var cores: [FakeEmulatorCore] = []

    func makeCore() throws -> any EmulatorCore {
        let core = FakeEmulatorCore(descriptor: descriptor)
        cores.append(core)
        return core
    }
}

struct TestBuildROMResolver: BuildImageResolving {
    let builds: InMemoryBuildRepository
    let assets: InMemoryAssetRepository
    let store: ManagedFileStore

    func resolveImageURL(buildID: UUID) throws -> URL {
        guard let build = try builds.fetchBuild(id: buildID) else {
            throw EmulationSessionError.buildNotFound(buildID)
        }
        guard let asset = try assets.fetchAsset(id: build.imageAssetID) else {
            throw EmulationSessionError.romAssetNotFound(build.imageAssetID)
        }
        return try store.managedURL(relativePath: asset.relativePath)
    }
}

/// Encodes a frame as its width and height, so a test can tell which frame it got.
private struct FrameSizeEncoder: FrameImageEncoding {
    let fileExtension = "png"

    static func bytes(of frame: EmulatorVideoFrame) -> Data {
        Data([UInt8(frame.width), UInt8(frame.height)])
    }

    func encode(_ frame: EmulatorVideoFrame) throws -> Data {
        Self.bytes(of: frame)
    }
}


// An in-game save made since the last write is newer than the state, so loading it warns.
extension EmulationSessionTests {
    func testReviewUnflushedBatteryChangeTriggersStateRollbackWarning() throws {
        let h = try SessionHarness.make(seedBattery: Data([1]))
        let session = h.makeSession(now: Date(timeIntervalSince1970: 1_700_000_001))
        try session.start(context: h.contextA)
        let state = try session.saveManualState(label: "Before new in-game save")
        let core = try XCTUnwrap(h.factory.cores.last)
        core.writeBattery(Data([9])) // An in-game save before the next periodic flush.
        XCTAssertEqual(try h.batteryData(of: h.profile), Data([1]))
        XCTAssertEqual(try core.persistentSaveData(), Data([9]))
        let warns = try session.loadingWouldRollBackSave(state)
        XCTAssertTrue(warns, "Newer live cartridge RAM needs protection, not just newer disk metadata")
        if !warns {
            // This is the exact unguarded path used by the gameplay view controller.
            try session.loadState(state)
            try session.flushBattery()
            XCTAssertEqual(try h.batteryData(of: h.profile), Data([1]),
                           "Demonstrates the newer [9] save has been overwritten")
            XCTAssertEqual(try h.profiles.fetchSaveProfiles(gameID: h.game.id).count, 1,
                           "No safety profile was created")
        }
    }
}


@Suite("Slot resume exclusion")
struct SlotResumeTests {
    @Test("launch, Resume Games and crash recovery ignore slots", arguments: AutoResumePolicy.allCasesForTesting)
    func ignoreSlots(policy: AutoResumePolicy) throws {
        let harness = try SessionHarness.make()
        let store = InMemorySettingsStore()
        try store.set(policy, key: SettingKey.autoResumePolicy.rawValue, scope: .app)
        let history = SessionLaunchHistory(store: store)
        let session = harness.makeSession(settings: SettingsResolver(store: store), history: history)
        try session.start(context: harness.contextA)
        let slot = try session.saveSlotState(slot: 2)
        #expect(try session.resumableAutoState(for: harness.contextA) == nil)
        #expect(try history.launchAction(checkpoint: slot) == .library)
        #expect(session.autoResumePolicy(for: harness.contextA) == policy)
        #expect(try session.foreground(policy: policy) == (policy == .always))
        #expect(try harness.states.fetchSaveState(id: slot.id) == slot)
    }
}

private extension AutoResumePolicy {
    static let allCasesForTesting: [Self] = [.always, .ask, .never]
}

// The Build's cheats reach the core once the image loads, before any frame, and again after each
// change, on the session's emulation queue.
extension EmulationSessionTests {
    func testCheatsApplyBeforeTheFirstFrameAndFollowEveryChange() throws {
        let harness = try SessionHarness.make()
        let repository = InMemoryBuildCheatRepository(builds: harness.builds)
        let cheats = BuildCheatOperations(builds: harness.builds, cheats: repository)
        let accept: ([String]) -> Int? = { _ in nil }
        try cheats.add(buildID: harness.buildA.id, name: "Lives", codes: "010900C0", firstUnreadable: accept)
        let jump = try cheats.add(buildID: harness.buildA.id, name: "Moon Jump", codes: "010100C1\n010200C2", firstUnreadable: accept)
        try cheats.setEnabled(cheatID: jump.id, false)
        try cheats.add(buildID: harness.buildB.id, name: "Other Build", codes: "010300C3", firstUnreadable: accept)
        try cheats.add(buildID: harness.buildA.id, name: "Unreadable", codes: "010400C4\nNOT A CODE", firstUnreadable: accept)
        let session = harness.makeSession(cheats: repository)

        try session.start(context: harness.contextA)
        let core = try XCTUnwrap(harness.factory.cores.last)
        XCTAssertEqual(core.cheatCodes, ["010900C0"], "only this Build's cheats that are on and read")
        XCTAssertTrue(core.cheatsEnabled)
        XCTAssertEqual(core.framesRunAtCheatChanges, [0, 0], "applied before the first frame")

        _ = try session.stepFrame()
        try cheats.setEnabled(cheatID: jump.id, true)
        try session.reloadCheats()
        XCTAssertEqual(core.cheatCodes, ["010900C0", "010100C1", "010200C2"])
        XCTAssertEqual(core.framesRunAtCheatChanges.last, 1, "applied mid-game without a restart")

        try cheats.reorder(buildID: harness.buildA.id, orderedIDs: [jump.id])
        try session.reloadCheats()
        XCTAssertEqual(core.cheatCodes, ["010100C1", "010200C2", "010900C0"])

        try cheats.setCheatsEnabled(buildID: harness.buildA.id, enabled: false)
        try session.reloadCheats()
        XCTAssertEqual(core.cheatCodes, [], "Cheats On off clears them from the core")
        XCTAssertFalse(core.cheatsEnabled)

        try cheats.setCheatsEnabled(buildID: harness.buildA.id, enabled: true)
        try cheats.delete(cheatID: jump.id)
        try session.reloadCheats()
        XCTAssertEqual(core.cheatCodes, ["010900C0"])
        XCTAssertTrue(core.cheatsEnabled)
        XCTAssertEqual(harness.factory.cores.count, 1, "no restart")
    }

    func testCheatsApplyWhenResumingAnAutoStateAndAfterRestart() throws {
        let harness = try SessionHarness.make()
        let repository = InMemoryBuildCheatRepository(builds: harness.builds)
        try BuildCheatOperations(builds: harness.builds, cheats: repository)
            .add(buildID: harness.buildA.id, name: "Lives", codes: "010900C0", firstUnreadable: { _ in nil })
        let first = harness.makeSession(cheats: repository)
        try first.start(context: harness.contextA)
        let auto = try first.saveAutoState()
        try first.stop()

        let resumed = harness.makeSession(cheats: repository)
        XCTAssertEqual(try resumed.start(context: harness.contextA, resumeFrom: auto), .restored(auto))
        let core = try XCTUnwrap(harness.factory.cores.last)
        XCTAssertEqual(core.cheatCodes, ["010900C0"])
        try resumed.restart()
        XCTAssertEqual(core.cheatCodes, ["010900C0"], "a restart keeps the core's cheats")
    }
}

// A battery save is written to its file before the database records its hash. These cover the
// app stopping between the two, which a test can't do mid-call, so each sets up the files that
// stop would leave.
extension EmulationSessionTests {
    func testASaveWrittenButNotRecordedLoadsAndIsRecorded() throws {
        let harness = try SessionHarness.make(seedBattery: Data([1, 2, 3]))
        let asset = try XCTUnwrap(harness.assets.fetchAsset(id: try XCTUnwrap(harness.profile.persistentSaveAssetID)))
        let url = try harness.store.managedURL(relativePath: asset.relativePath)
        let newer = Data([4, 5, 6, 7])
        try harness.store.beginPendingSaveWrite(
            PendingSaveWrite(sha256: harness.store.hashData(newer), writtenByBuildID: harness.contextA.buildID),
            for: url
        )
        try harness.store.writeDataAtomically(newer, to: url)
        let service = PersistentSaveService(profiles: harness.profiles, assets: harness.assets, assetStore: harness.store)

        XCTAssertEqual(try service.loadPersistentSave(for: harness.profile), newer, "not reported as damaged")
        let recorded = try XCTUnwrap(harness.assets.fetchAsset(id: asset.id))
        XCTAssertEqual(recorded.contentSHA256, harness.store.hashData(newer))
        XCTAssertEqual(recorded.byteLength, 4)
        XCTAssertEqual(recorded.integrityStatus, .verified)
        XCTAssertEqual(try harness.profiles.fetchSaveProfile(id: harness.profile.id)?.saveWrittenByBuildID, harness.contextA.buildID)
        XCTAssertFalse(harness.store.fileExists(at: harness.store.pendingSaveWriteURL(for: url)))
        XCTAssertEqual(try service.loadPersistentSave(for: harness.profile), newer, "and it loads normally after")
    }

    func testADamagedSaveIsNotTakenForAnInterruptedWrite() throws {
        let harness = try SessionHarness.make(seedBattery: Data([1, 2, 3]))
        let asset = try XCTUnwrap(harness.assets.fetchAsset(id: try XCTUnwrap(harness.profile.persistentSaveAssetID)))
        let url = try harness.store.managedURL(relativePath: asset.relativePath)
        try harness.store.beginPendingSaveWrite(
            PendingSaveWrite(sha256: harness.store.hashData(Data([4, 5, 6])), writtenByBuildID: nil), for: url
        )
        let damaged = Data([9, 8, 7])
        try harness.store.writeDataAtomically(damaged, to: url)
        let service = PersistentSaveService(profiles: harness.profiles, assets: harness.assets, assetStore: harness.store)

        XCTAssertThrowsError(try service.loadPersistentSave(for: harness.profile)) { error in
            XCTAssertEqual(error as? PersistentSaveServiceError, .hashMismatch(
                assetID: asset.id, expected: asset.contentSHA256, actual: harness.store.hashData(damaged)
            ))
        }
        XCTAssertEqual(try harness.store.readData(at: url), damaged, "the file was kept")
    }

    func testAWriteStoppedBeforeTheFileChangedKeepsTheOldSave() throws {
        let harness = try SessionHarness.make(seedBattery: Data([1, 2, 3]))
        let asset = try XCTUnwrap(harness.assets.fetchAsset(id: try XCTUnwrap(harness.profile.persistentSaveAssetID)))
        let url = try harness.store.managedURL(relativePath: asset.relativePath)
        try harness.store.beginPendingSaveWrite(
            PendingSaveWrite(sha256: harness.store.hashData(Data([4, 5, 6])), writtenByBuildID: nil), for: url
        )
        let service = PersistentSaveService(profiles: harness.profiles, assets: harness.assets, assetStore: harness.store)

        XCTAssertEqual(try service.loadPersistentSave(for: harness.profile), Data([1, 2, 3]))
        XCTAssertEqual(try harness.assets.fetchAsset(id: asset.id), asset)
    }

    func testAFirstSaveWrittenButNotRecordedIsAdopted() throws {
        let harness = try SessionHarness.make()
        XCTAssertNil(harness.profile.persistentSaveAssetID)
        let url = harness.store.persistentSaveURL(profileID: harness.profile.id)
        let first = Data([7, 7])
        try harness.store.beginPendingSaveWrite(
            PendingSaveWrite(sha256: harness.store.hashData(first), writtenByBuildID: harness.contextA.buildID),
            for: url
        )
        try harness.store.writeDataAtomically(first, to: url)
        let service = PersistentSaveService(profiles: harness.profiles, assets: harness.assets, assetStore: harness.store)

        XCTAssertEqual(try service.loadPersistentSave(for: harness.profile), first)
        let profile = try XCTUnwrap(harness.profiles.fetchSaveProfile(id: harness.profile.id))
        let asset = try XCTUnwrap(harness.assets.fetchAsset(id: try XCTUnwrap(profile.persistentSaveAssetID)))
        XCTAssertEqual(asset.kind, .persistentSave)
        XCTAssertEqual(asset.contentSHA256, harness.store.hashData(first))
        XCTAssertEqual(try harness.store.managedURL(relativePath: asset.relativePath), url)
        XCTAssertEqual(profile.saveWrittenByBuildID, harness.contextA.buildID)
        XCTAssertFalse(harness.store.fileExists(at: harness.store.pendingSaveWriteURL(for: url)))
        XCTAssertEqual(try service.loadPersistentSave(for: profile), first)
    }

    func testAFirstSaveRecordedButNotGivenToItsProfileIsAdoptedOnce() throws {
        let harness = try SessionHarness.make()
        let url = harness.store.persistentSaveURL(profileID: harness.profile.id)
        let first = Data([7, 7])
        try harness.store.beginPendingSaveWrite(
            PendingSaveWrite(sha256: harness.store.hashData(first), writtenByBuildID: nil), for: url
        )
        try harness.store.writeDataAtomically(first, to: url)
        // Stopped after the asset was recorded and before the profile pointed at it.
        let recorded = ManagedAsset(
            id: UUID(), kind: .persistentSave, storageClass: .userData,
            contentSHA256: harness.store.hashData(first), byteLength: 2,
            relativePath: try harness.store.managedRelativePath(for: url),
            integrityStatus: .verified, createdAt: Date(timeIntervalSince1970: 1)
        )
        try harness.assets.insertAsset(recorded)
        let service = PersistentSaveService(profiles: harness.profiles, assets: harness.assets, assetStore: harness.store)

        XCTAssertEqual(try service.loadPersistentSave(for: harness.profile), first)
        XCTAssertEqual(try harness.profiles.fetchSaveProfile(id: harness.profile.id)?.persistentSaveAssetID, recorded.id)
        XCTAssertEqual(try harness.assets.fetchAsset(relativePath: recorded.relativePath)?.id, recorded.id)
    }

    func testAFirstSaveFileNoWriteAccountsForIsLeftAlone() throws {
        let harness = try SessionHarness.make()
        let url = harness.store.persistentSaveURL(profileID: harness.profile.id)
        try harness.store.writeDataAtomically(Data([7, 7]), to: url)
        let service = PersistentSaveService(profiles: harness.profiles, assets: harness.assets, assetStore: harness.store)

        XCTAssertNil(try service.loadPersistentSave(for: harness.profile))
        XCTAssertNil(try harness.profiles.fetchSaveProfile(id: harness.profile.id)?.persistentSaveAssetID)
    }

    func testFinishedAndFailedWritesLeaveNoPendingRecord() throws {
        let harness = try SessionHarness.make(seedBattery: Data([1, 2, 3]))
        let asset = try XCTUnwrap(harness.assets.fetchAsset(id: try XCTUnwrap(harness.profile.persistentSaveAssetID)))
        let url = try harness.store.managedURL(relativePath: asset.relativePath)
        let pending = harness.store.pendingSaveWriteURL(for: url)
        let service = PersistentSaveService(profiles: harness.profiles, assets: harness.assets, assetStore: harness.store)

        try service.replacePersistentSaveData(Data([4, 5, 6]), profileID: harness.profile.id, writtenByBuildID: nil)
        XCTAssertFalse(harness.store.fileExists(at: pending))
        XCTAssertEqual(try service.loadPersistentSave(for: try XCTUnwrap(harness.profiles.fetchSaveProfile(id: harness.profile.id))), Data([4, 5, 6]))

        let refusing = PersistentSaveService(
            profiles: harness.profiles, assets: RefusingAssetUpdateRepository(inner: harness.assets), assetStore: harness.store
        )
        XCTAssertThrowsError(try refusing.replacePersistentSaveData(Data([8]), profileID: harness.profile.id, writtenByBuildID: nil))
        XCTAssertFalse(harness.store.fileExists(at: pending))
        XCTAssertEqual(try harness.store.readData(at: url), Data([4, 5, 6]), "the earlier save was put back")
    }
}
