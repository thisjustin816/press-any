import AssetStorage
import EmulationCore
import EmulationSession
import EmulatorApplication
import EmulatorDomain
import EmulatorKitTestSupport
import Foundation
import GameIdentity
import Importing
import MGBAAdapter
import Patching
import PersistenceGRDB
import QuickPlay
import SameBoyAdapter
import XCTest

/// `gba-buttons.gba` in a real library database, played on mGBA with SameBoy registered beside it as
/// in the app.
final class GameBoyAdvanceLibraryTests: XCTestCase {
    /// Enough for the game to draw its screen and count its boot.
    private static let bootFrames = 30
    private var root: URL!
    private var store: ManagedFileStore!
    private var repositories: GRDBRepositorySet!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("EmulatorKit-GBALibrary-\(UUID().uuidString)", isDirectory: true)
        store = try ManagedFileStore(rootURL: root.appendingPathComponent("Managed", isDirectory: true))
        let database = try AppDatabase.inMemory()
        try database.migrate()
        repositories = database.makeRepositories()
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: root)
    }

    func testAnImportedGameKeepsItsSystemAndHeader() throws {
        let analysis = try analyzer.analyzeROM(at: write(rom(), named: "Buttons (v1.2).GBA"), targetGameID: nil)
        guard case .gameBoyAdvance(let header) = analysis.header else { return XCTFail("\(analysis.header)") }
        XCTAssertEqual(header, try GBAROMHeader(rom()))
        XCTAssertEqual(analysis.toolchainReports.map(\.detector), ["gba-tools", "gba-sound-drivers"])
        XCTAssertEqual(analysis.toolchainReports.flatMap(\.components), [])

        let result = try committer.commit(plan(analysis))
        XCTAssertEqual(result.build.system, .gameBoyAdvance)
        XCTAssertEqual(result.build.versionString, "1.2")
        XCTAssertTrue(result.game.holds(.gameBoyAdvance))
        XCTAssertFalse(result.game.holds(.gameBoyColor))
        XCTAssertEqual(try analyzer.analyzeROM(at: write(rom(), named: "Again.gba"), targetGameID: nil).exactExistingBuildID,
                       result.build.id)
    }

    func testAKnownReleaseIsNamedByNoIntroAndVerified() throws {
        let image = try rom()
        let dump = KnownDump(
            name: "Buttons (Japan) (Ja) (Rev 2)", system: .gameBoyAdvance, title: "Buttons", region: "Japan", languages: "Ja",
            version: "Rev 2", files: [KnownDumpFile(sha1: SHA1Digest.data(image), size: Int64(image.count))]
        )
        let index = try KnownDumpIndex(catalog: KnownDumpCatalog(
            source: "test", generated: "2026-10-06",
            systems: [.init(system: .gameBoyAdvance, dat: "Nintendo - Game Boy Advance", version: "1", games: 1, files: 1)],
            games: [dump]
        ))
        let analysis = try makeAnalyzer(knownDumps: index).analyzeROM(at: write(image, named: "unnamed.gba"), targetGameID: nil)
        XCTAssertEqual(analysis.knownDump, dump)
        XCTAssertEqual(analysis.filenameMetadata.suggestedTitle, "Buttons")
        let build = try committer.commit(plan(analysis)).build
        XCTAssertEqual([build.region, build.language, build.revision], ["Japan", "Ja", "2"])
        XCTAssertEqual(index.verification(of: build, sha1: \.imageSHA1, lookup: { _ in nil }), .verified(dump))
    }

    func testTheHeaderReadsItsFields() throws {
        var image = try rom()
        image.replaceSubrange(0xA0..<0xB2, with: Data("TESTGAME\0\0\0\0ATSE01".utf8))
        image[0xBC] = 3
        image[0xBD] = 0
        let wrong = try GBAROMHeader(image)
        XCTAssertEqual([wrong.title, wrong.gameCode, wrong.makerCode], ["TESTGAME", "ATSE", "01"])
        XCTAssertEqual(wrong.revisionNumber, 3)
        XCTAssertFalse(wrong.headerChecksumValid)
        // As the console's BIOS computes it: the negated sum of 0xA0 to 0xBC, less 0x19.
        let sum = image[0xA0...0xBC].reduce(0) { $0 + Int($1) }
        image[0xBD] = UInt8(truncatingIfNeeded: -(sum + 0x19))
        XCTAssertTrue(try GBAROMHeader(image).headerChecksumValid)
        XCTAssertEqual(try GBAROMHeader((Data([1, 2]) + image)[2...]), try GBAROMHeader(image), "a slice reads the same")
    }

    func testAROMLargerThanACartridgeIsRefused() throws {
        let image = Data(count: Int(ImportSizeLimit.gameBoyAdvanceROM.bytes) + 1)
        XCTAssertThrowsError(try analyzer.analyzeROM(at: write(image, named: "Huge.gba"), targetGameID: nil)) {
            XCTAssertEqual($0 as? ImportSizeError, .fileTooLarge(limit: ImportSizeLimit.gameBoyAdvanceROM.bytes))
        }
    }

    func testAMissingFingerprintIsRebuiltFromTheStoredROM() throws {
        let sha256 = try importGame().build.imageSHA256
        let imported = try XCTUnwrap(repositories.fingerprints.fetchFingerprints(imageSHA256s: [sha256])[sha256])
        try repositories.fingerprints.deleteFingerprint(imageSHA256: sha256)
        let fill = FillImageFingerprints(
            assets: repositories.assets, fingerprints: repositories.fingerprints, assetStore: store
        )
        XCTAssertEqual(try fill.execute(), 1)
        XCTAssertEqual(try repositories.fingerprints.fetchFingerprints(imageSHA256s: [sha256])[sha256], imported)
    }

    func testAGamePlaysSavesLoadsStatesAndRestarts() throws {
        let launch = try context(of: importGame())
        let session = makeSession()
        try session.start(context: launch)
        XCTAssertEqual(try repositories.builds.fetchBuild(id: launch.buildID)?.corePin?.descriptor, MGBACoreFactory().descriptor)
        try step(session, Self.bootFrames)
        try session.flushBattery()
        XCTAssertEqual(try counter(launch.saveProfileID), 1, "one boot")

        let state = try session.saveManualState(label: "Before pressing A")
        let next = try session.stepFrame()
        _ = try session.stepFrame(input: .init(a: true))
        try step(session, 1)
        try session.flushBattery()
        XCTAssertEqual(try counter(launch.saveProfileID), 2)

        try session.loadState(state)
        XCTAssertEqual(try session.stepFrame().bgra8888, next.bgra8888)
        try session.flushBattery()
        XCTAssertEqual(try counter(launch.saveProfileID), 1, "the state's save")

        try session.restart()
        try step(session, Self.bootFrames)
        try session.stop(createAutoState: true)
        let saved = try counter(launch.saveProfileID)

        let resumed = makeSession()
        let autoState = try XCTUnwrap(resumed.resumableAutoState(for: launch))
        guard case .restored = try resumed.start(context: launch, resumeFrom: autoState) else { return XCTFail("not resumed") }
        try step(resumed, Self.bootFrames)
        try resumed.stop()
        XCTAssertEqual(try counter(launch.saveProfileID), saved, "a resumed game doesn't boot again")
    }

    func testCheatsRunWithTheGame() throws {
        let launch = try context(of: importGame())
        let core = try MGBACoreFactory().makeCore()
        let checker = try XCTUnwrap(core as? any CheatCapability)
        let cheats = BuildCheatOperations(builds: repositories.builds, cheats: repositories.cheats)
        // CodeBreaker's fill, which takes two lines: 160 pixels of the screen's first row turn red.
        let cheat = try cheats.add(buildID: launch.buildID, name: "Red line", codes: "46000000 001F\n000000A0 0002",
                                   firstUnreadable: checker.firstUnreadableCode)
        XCTAssertThrowsError(try cheats.add(buildID: launch.buildID, name: "Half", codes: "\n46000000 001F",
                                            firstUnreadable: checker.firstUnreadableCode)) {
            XCTAssertEqual($0 as? BuildCheatError, .unreadableLine(2))
        }
        let session = makeSession()
        try session.start(context: launch)
        try step(session, Self.bootFrames)
        let red = Array(try session.stepFrame().bgra8888.prefix(160 * 4))
        XCTAssertTrue(stride(from: 0, to: red.count, by: 4).allSatisfy { red[$0] == 0 && red[$0 + 2] == 0xFF })
        try cheats.setEnabled(cheatID: cheat.id, false)
        try session.reloadCheats()
        try session.restart()
        try step(session, Self.bootFrames)
        XCTAssertEqual(try session.stepFrame().bgra8888.prefix(3), Data([0x63, 0x18, 0x18]))
        try session.stop()
    }

    func testAModelChosenForGameBoyGamesDoesNotApply() throws {
        try repositories.settings.set(HardwareModel.superGameBoy, key: SettingKey.hardwareModel.rawValue, scope: .app)
        let launch = try context(of: importGame())
        let build = try XCTUnwrap(repositories.builds.fetchBuild(id: launch.buildID))
        let settings = SettingsResolver(store: repositories.settings)
        let hardware = GameplayHardware(
            builds: repositories.builds, settings: settings,
            automatic: AutomaticHardware(
                builds: repositories.builds, profiles: repositories.saveProfiles, states: repositories.saveStates,
                assets: repositories.assets, assetStore: store, coreRegistry: cores, settings: repositories.settings
            ),
            choosesModel: { true }
        )
        XCTAssertEqual(hardware.hardware(for: build), .gameBoyAdvance)
        XCTAssertEqual(hardware.hardware(system: .gameBoyAdvance), [.gameBoyAdvance])
        XCTAssertEqual(hardware.hardware(system: .gameBoyColor), [.superGameBoy])

        let session = makeSession(settings: settings)
        try session.start(context: launch)
        XCTAssertEqual(try session.stepFrame().width, 240)
        try session.stop()
    }

    func testAPatchedGameStaysAGameBoyAdvanceGameAndRebuilds() throws {
        let base = try importGame()
        // Names the game "PATCHED" and grows it past what a Game Boy cartridge holds.
        var patch = Data("PATCH".utf8) + [0, 0, 0xA0, 0, 12] + Data("PATCHED\0\0\0\0\0".utf8)
        patch += [0x90, 0, 0, 0, 1, 0xFF] + Data("EOF".utf8)
        let url = try write(patch, named: "Patched.ips")
        let build = try CreatePatchedBuild(
            games: repositories.games, builds: repositories.builds, recipes: repositories.patchRecipes,
            assets: repositories.assets, toolchainReports: repositories.toolchainReports, assetStore: store
        ).execute(.init(gameID: base.game.id, baseBuildID: base.build.id, patches: [.init(url: url)], displayName: "Patched"))
        XCTAssertEqual(build.system, .gameBoyAdvance)

        let generated = store.generatedImageURL(sha256: build.imageSHA256)
        try store.removeIfExists(generated)
        let image = try resolver.readImage(buildID: build.id)
        XCTAssertEqual(try GBAROMHeader(image).title, "PATCHED")
        XCTAssertEqual(image.count, 0x90_0001)

        let session = makeSession()
        try session.start(context: context(of: base, build: build))
        XCTAssertEqual(try session.stepFrame().width, 240)
        try session.stop()
    }

    func testGameBoyAndGameBoyAdvanceROMsStayInSeparateGames() throws {
        let advance = try importGame()
        let color = try committer.commit(plan(analyzer.analyzeROM(
            at: write(TestROM.make(title: "BUTTONS", cgb: true), named: "Buttons.gbc"), targetGameID: nil
        )))
        for (name, image, game) in [
            ("Other.gb", TestROM.make(title: "OTHER"), advance.game),
            ("Other.gba", try rom() + [1], color.game),
        ] {
            let analysis = try analyzer.analyzeROM(at: write(image, named: name), targetGameID: game.id)
            XCTAssertThrowsError(try committer.commit(ROMImportPlan(
                analysis: analysis, disposition: .addBuild(gameID: game.id), buildDisplayName: "Other", markAsBase: false
            ))) { XCTAssertEqual($0 as? ImportCommitterError, .gameHoldsOtherSystem(gameID: game.id)) }
            XCTAssertFalse(store.fileExists(at: analysis.stagedURL))
            XCTAssertFalse(analysis.developmentCandidates.contains { $0.gameID == game.id })
        }

        let operations = BuildOperations(
            games: repositories.games, builds: repositories.builds, profiles: repositories.saveProfiles,
            states: repositories.saveStates, recipes: repositories.patchRecipes, cheats: repositories.cheats,
            collections: repositories.collections, assets: repositories.assets, assetStore: store,
            transactions: repositories.transactions
        )
        XCTAssertThrowsError(try operations.mergeGame(sourceGameID: advance.game.id, into: color.game.id, mode: .move)) {
            XCTAssertEqual($0 as? BuildOperationError, .gamesHoldDifferentSystems)
        }
        let separate = try operations.promoteBuild(buildID: advance.build.id, title: "Alone", mode: .copy)
        XCTAssertTrue(separate.holds(.gameBoyAdvance))
    }

    func testAQuickPlaySessionJoinsTheLibraryWithItsSaveAndWhereItLeftOff() throws {
        let workspace = QuickPlayWorkspace(profiles: repositories.saveProfiles, assets: repositories.assets, assetStore: store)
        let session = try workspace.start(romURL: write(rom(), named: "Buttons.gba"))
        let runtime = QuickPlayRuntimeSession(session: session, coreRegistry: cores, assetStore: store)
        try runtime.start()
        for _ in 0..<Self.bootFrames { _ = try runtime.stepFrame() }
        try runtime.stop(createAutoState: true)

        let promoter = PromoteQuickPlay(
            analyzer: analyzer, committer: committer, workspace: workspace, builds: repositories.builds,
            profiles: repositories.saveProfiles, states: repositories.saveStates, assets: repositories.assets, assetStore: store
        )
        let result = try promoter.promote(
            session: session, plan: plan(promoter.analyze(session, targetGameID: nil)),
            saveDisposition: .createProfile(name: "Main")
        )
        XCTAssertEqual(result.shortfalls, [])
        XCTAssertEqual(result.build.system, .gameBoyAdvance)
        let profile = try XCTUnwrap(result.saveProfile)
        XCTAssertEqual(try counter(profile.id), 1)
        let launch = LaunchContext(gameID: result.importResult.game.id, buildID: result.build.id, saveProfileID: profile.id)
        XCTAssertNotNil(try makeSession().resumableAutoState(for: launch))
    }

    func testAGameLargerThanAGameBoyOnePlaysExportsAndRestores() throws {
        var image = try rom()
        image.append(Data(repeating: 1, count: Int(ImportSizeLimit.rom.bytes)))
        let result = try importGame(image)
        let launch = try context(of: result)
        let session = makeSession()
        try session.start(context: launch)
        try step(session, Self.bootFrames)
        try session.stop()

        let exports = root.appendingPathComponent("Exports", isDirectory: true)
        try FileManager.default.createDirectory(at: exports, withIntermediateDirectories: true)
        let exporter = ExportLibraryFiles(
            games: repositories.games, builds: repositories.builds, profiles: repositories.saveProfiles,
            maps: repositories.variableMaps, assets: repositories.assets, assetStore: store, images: resolver
        )
        let exported = try exporter.exportROM(buildID: result.build.id, to: exports)
        XCTAssertEqual(exported.pathExtension, "gba")
        XCTAssertEqual(try Data(contentsOf: exported), image)

        let archive = try LibraryBackupService(repository: repositories.backup, assetStore: store)
            .export(to: exports, displayName: "Test", appVersion: "2", appBuild: "1", includeROMs: true)
        let database = try AppDatabase.inMemory()
        try database.migrate()
        let restored = database.makeRepositories()
        let restoredStore = try ManagedFileStore(rootURL: root.appendingPathComponent("Restored", isDirectory: true))
        let service = LibraryBackupService(repository: restored.backup, assetStore: restoredStore)
        let prepared = try service.prepare(from: archive)
        let report = try service.restore(prepared, review: service.review(prepared), choices: [:])
        XCTAssertEqual(report.missingROMs, [])
        XCTAssertEqual(try restored.builds.fetchBuild(id: result.build.id)?.system, .gameBoyAdvance)
        let restoredImage = try ResolveImageForLaunch(
            builds: restored.builds, recipes: restored.patchRecipes, assets: restored.assets, assetStore: restoredStore
        ).readImage(buildID: result.build.id)
        XCTAssertEqual(restoredImage, image)
    }

    /// `gba-clock.gba` counts boots in the first half of its save and A presses in the second.
    func testA128KBSaveWithAClockIsKeptAndExported() throws {
        let launch = try context(of: importGame(TestROMFixtures.rom("gba-clock.gba")))
        for _ in 0..<2 {
            let session = makeSession()
            try session.start(context: launch)
            try step(session, Self.bootFrames)
            _ = try session.stepFrame(input: .init(a: true))
            try step(session, 60)
            try session.stop()
        }
        let exporter = ExportLibraryFiles(
            games: repositories.games, builds: repositories.builds, profiles: repositories.saveProfiles,
            maps: repositories.variableMaps, assets: repositories.assets, assetStore: store, images: resolver
        )
        let save = try Data(contentsOf: exporter.exportSave(profileID: launch.saveProfileID, to: root))
        XCTAssertEqual(save.count, 0x2_0010, "the save and the clock's 16 bytes")
        XCTAssertEqual([save[0], save[0x1_0000]], [2, 2])
    }

    // MARK: - The library

    private var cores: CoreRegistry { CoreRegistry(factories: [SameBoyCoreFactory(), MGBACoreFactory()]) }

    private var analyzer: ROMImportAnalyzer { makeAnalyzer() }

    private func makeAnalyzer(knownDumps: KnownDumpIndex? = nil) -> ROMImportAnalyzer {
        ROMImportAnalyzer(
            builds: repositories.builds, games: repositories.games, assets: repositories.assets,
            fingerprints: repositories.fingerprints, toolchainReports: repositories.toolchainReports, assetStore: store,
            knownDumps: knownDumps
        )
    }

    private var committer: ImportCommitter {
        ImportCommitter(
            games: repositories.games, builds: repositories.builds, assets: repositories.assets,
            toolchainReports: repositories.toolchainReports, fingerprints: repositories.fingerprints,
            assetStore: store, transactions: repositories.transactions
        )
    }

    private var resolver: ResolveImageForLaunch {
        ResolveImageForLaunch(
            builds: repositories.builds, recipes: repositories.patchRecipes, assets: repositories.assets, assetStore: store
        )
    }

    private func rom() throws -> Data { try TestROMFixtures.rom("gba-buttons.gba") }

    private func write(_ data: Data, named name: String) throws -> URL {
        let url = root.appendingPathComponent(name)
        try data.write(to: url)
        return url
    }

    private func plan(_ analysis: ROMImportAnalysis) -> ROMImportPlan {
        ROMImportPlan(analysis: analysis, disposition: .createGame(title: "Buttons"), buildDisplayName: "Original", markAsBase: true)
    }

    private func importGame(_ image: Data? = nil) throws -> ROMImportResult {
        try committer.commit(plan(analyzer.analyzeROM(at: write(image ?? rom(), named: "Buttons.gba"), targetGameID: nil)))
    }

    private func context(of result: ROMImportResult, build: Build? = nil) throws -> LaunchContext {
        let profile = SaveProfile(id: UUID(), gameID: result.game.id, displayName: "Main", createdAt: Date(), modifiedAt: Date())
        try repositories.saveProfiles.insertSaveProfile(profile)
        return LaunchContext(gameID: result.game.id, buildID: build?.id ?? result.build.id, saveProfileID: profile.id)
    }

    private func makeSession(settings: SettingsResolver? = nil) -> EmulationSession {
        EmulationSession(
            builds: repositories.builds, profiles: repositories.saveProfiles, states: repositories.saveStates,
            assets: repositories.assets, assetStore: store, imageResolver: resolver, coreRegistry: cores,
            settings: settings, transactions: repositories.transactions, cheats: repositories.cheats
        )
    }

    private func step(_ session: EmulationSession, _ frames: Int) throws {
        for _ in 0..<frames { _ = try session.stepFrame() }
    }

    /// The game's save holds "PA" and then the number of boots and A presses.
    private func counter(_ profileID: UUID) throws -> Int {
        let profile = try XCTUnwrap(repositories.saveProfiles.fetchSaveProfile(id: profileID))
        let asset = try XCTUnwrap(repositories.assets.fetchAsset(id: XCTUnwrap(profile.persistentSaveAssetID)))
        let save = try store.readData(at: store.managedURL(relativePath: asset.relativePath))
        XCTAssertEqual(Array(save.prefix(2)), Array("PA".utf8))
        return Int(save[2])
    }
}
