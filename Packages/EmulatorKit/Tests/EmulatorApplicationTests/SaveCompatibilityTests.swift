import AssetStorage
@testable import EmulatorApplication
import EmulatorDomain
import EmulatorKitTestSupport
import Foundation
import XCTest

final class SaveCompatibilityTests: XCTestCase {
    // MARK: Variable maps

    func testRecognizesGBStudioGlobalsAndSymbolFilesOnly() {
        func format(_ text: String) -> BuildVariableMap.Format? { AttachVariableMap.format(of: Data(text.utf8)) }
        XCTAssertEqual(format("; generated\nVAR_HAS_KEY = 0\nVAR_LIVES = 1\nMAX_GLOBAL_VARS = 2\n"), .gbStudioGlobals)
        XCTAssertEqual(format("00:C0A0 wPlayerX\n00:C0A1 wPlayerY\n"), .symbolFile)
        XCTAssertEqual(format("DEF _player_x 0xC0A0\nDEF _player_y 0xC0A1\n"), .symbolFile)
        XCTAssertNil(format("Just some notes about the game.\nNothing to see.\n"))
        XCTAssertNil(format(""))
    }

    func testAttachingAMapKeepsItOnThatBuildOnce() throws {
        let fixture = try Fixture()
        let build = try fixture.addBuild(title: "MAPS")
        let url = try fixture.writeExternal("game_globals.i", "VAR_HAS_KEY = 0\nVAR_LIVES = 1\n")

        let map = try fixture.attach.execute(buildID: build.id, sourceURL: url)
        XCTAssertEqual(map.format, .gbStudioGlobals)
        XCTAssertEqual(map.originalFilename, "game_globals.i")
        XCTAssertEqual(try fixture.attach.execute(buildID: build.id, sourceURL: url), map, "attaching it again changes nothing")
        XCTAssertEqual(try fixture.maps.fetchVariableMaps(buildID: build.id), [map])
        let asset = try XCTUnwrap(fixture.assets.fetchAsset(id: map.assetID))
        XCTAssertEqual(asset.kind, .variableMap)
        XCTAssertEqual(asset.storageClass, .source)

        let notes = try fixture.writeExternal("notes.txt", "remember to beat the boss\n")
        XCTAssertThrowsError(try fixture.attach.execute(buildID: build.id, sourceURL: notes)) {
            XCTAssertEqual($0 as? AttachVariableMapError, .unrecognizedFormat)
        }
    }

    func testRecognizesTheRealGBStudioGlobalsExports() throws {
        for name in ["gbstudio-dmg", "gbstudio-gbc"] {
            let file = TestROMFixtures.directory.appendingPathComponent("globals/\(name).i")
            XCTAssertEqual(AttachVariableMap.format(of: try Data(contentsOf: file)), .gbStudioGlobals, name)
        }
    }

    func testAnOversizedMapIsRefusedBeforeItIsStaged() throws {
        let fixture = try Fixture()
        let build = try fixture.addBuild(title: "MAPS")
        let huge = try ImportTestFiles.sparse(
            at: fixture.root.appendingPathComponent("External/huge.sym"),
            byteCount: 5 * 1_048_576
        )

        XCTAssertThrowsError(try fixture.attach.execute(buildID: build.id, sourceURL: huge)) {
            XCTAssertEqual($0 as? ImportSizeError, .fileTooLarge(limit: ImportSizeLimit.variableMap.bytes))
        }
        XCTAssertEqual(ImportTestFiles.stagedItems(under: fixture.store.rootURL), [])
    }

    // MARK: Assessing a launch's save

    func testDeclaredShareClearsAllRisksInBothDirections() throws {
        let fixture = try Fixture()
        let a = try fixture.addBuild(title: "JAPAN", tools: ["GBStudio"], region: "Japan", language: "Ja")
        let b = try fixture.addBuild(title: "USA", ramSize: 0x03, region: "USA", language: "En")
        XCTAssertTrue(try fixture.assess(b, fixture.addProfile(writtenBy: a.id)).isRisky)
        try fixture.builds.setSaveCompatibility(between: a.id, and: b.id, compatibility: .sharesSaves)
        XCTAssertFalse(try fixture.assess(b, fixture.addProfile(writtenBy: a.id)).isRisky)
        XCTAssertFalse(try fixture.assess(a, fixture.addProfile(writtenBy: b.id)).isRisky)
    }

    func testDeclaredNonShareForcesRiskForOtherwiseSafePair() throws {
        let fixture = try Fixture()
        let a = try fixture.addBuild(title: "A")
        let b = try fixture.addBuild(title: "B")
        let profile = try fixture.addProfile(writtenBy: a.id)
        XCTAssertFalse(try fixture.assess(b, profile).isRisky)
        try fixture.builds.setSaveCompatibility(between: b.id, and: a.id, compatibility: .doesNotShareSaves)
        XCTAssertEqual(try fixture.assess(b, profile).risks, [.declaredNonShare])
        XCTAssertEqual(try fixture.assess(a, fixture.addProfile(writtenBy: b.id)).risks, [.declaredNonShare])
        try fixture.builds.removeSaveCompatibility(between: a.id, and: b.id)
        XCTAssertFalse(try fixture.assess(b, profile).isRisky)
    }

    func testDeclarationsAndConfirmedRegionRiskSurviveUnreadableToolchainReports() throws {
        let fixture = try Fixture()
        let a = try fixture.addBuild(title: "JAPAN", region: "Japan")
        let b = try fixture.addBuild(title: "USA", region: "USA")
        let profile = try fixture.addProfile(writtenBy: a.id)
        let assess = AssessSaveCompatibility(builds: fixture.builds, profiles: fixture.profiles,
            reports: UnreadableReports(), images: fixture.images, assetStore: fixture.store)
        let context = LaunchContext(gameID: fixture.gameID, buildID: b.id, saveProfileID: profile.id)
        XCTAssertEqual(try assess.execute(context: context).risks, [
            .differentRegionOrLanguage(writtenRegion: "Japan", playingRegion: "USA", writtenLanguage: nil, playingLanguage: nil),
        ])
        try fixture.builds.setSaveCompatibility(between: a.id, and: b.id, compatibility: .sharesSaves)
        XCTAssertFalse(try assess.execute(context: context).isRisky)
        try fixture.builds.setSaveCompatibility(between: a.id, and: b.id, compatibility: .doesNotShareSaves)
        XCTAssertTrue(try assess.execute(context: context).risks.contains(.declaredNonShare))
    }

    func testCrossRegionAndLanguageRisksRequireWriterAndBothRegions() throws {
        let fixture = try Fixture()
        let japan = try fixture.addBuild(title: "JAPAN", region: "Japan", language: "Ja")
        let usa = try fixture.addBuild(title: "USA", region: "USA", language: "En")
        let englishJapan = try fixture.addBuild(title: "EN JAPAN", region: "Japan", language: "En")
        let unknown = try fixture.addBuild(title: "UNKNOWN", language: "En")
        let profile = try fixture.addProfile(writtenBy: japan.id)
        XCTAssertEqual(try fixture.assess(usa, profile).risks, [
            .differentRegionOrLanguage(writtenRegion: "Japan", playingRegion: "USA", writtenLanguage: "Ja", playingLanguage: "En"),
        ])
        XCTAssertEqual(try fixture.assess(englishJapan, profile).risks, [
            .differentRegionOrLanguage(writtenRegion: "Japan", playingRegion: "Japan", writtenLanguage: "Ja", playingLanguage: "En"),
        ])
        XCTAssertFalse(try fixture.assess(unknown, profile).isRisky)
        XCTAssertFalse(try fixture.assess(japan, fixture.addProfile(writtenBy: unknown.id)).isRisky)
        XCTAssertFalse(try fixture.assess(usa, fixture.addProfile(writtenBy: nil)).isRisky)
        let noLanguage = try fixture.addBuild(title: "NO LANGUAGE", region: "Japan")
        XCTAssertFalse(try fixture.assess(noLanguage, profile).isRisky)
        var blank = unknown
        blank.region = "  "
        try fixture.builds.updateBuildMetadata(blank)
        XCTAssertFalse(try fixture.assess(blank, profile).isRisky)
    }

    func testAnOlderVersionPlayingASaveANewerOneWroteIsRisky() throws {
        let fixture = try Fixture()
        func versioned(_ title: String, _ version: String?) throws -> Build {
            var build = try fixture.addBuild(title: title)
            build.versionString = version
            build.versionSortKey = Build.versionSortKey(for: version)
            try fixture.builds.updateBuildMetadata(build)
            return build
        }
        let older = try versioned("V1", "1.0")
        let newer = try versioned("V2", "1.2")
        let rebuilt = try versioned("V2 AGAIN", "1.2+2")
        let beta = try versioned("V2 BETA", "1.2-beta.1")
        let unversioned = try versioned("NONE", nil)
        let byNewer = try fixture.addProfile(writtenBy: newer.id)

        XCTAssertEqual(try fixture.assess(older, byNewer).risks, [.olderVersion(writtenVersion: "1.2", playingVersion: "1.0")])
        XCTAssertEqual(try fixture.assess(beta, byNewer).risks, [.olderVersion(writtenVersion: "1.2", playingVersion: "1.2-beta.1")])
        XCTAssertFalse(try fixture.assess(newer, fixture.addProfile(writtenBy: older.id)).isRisky, "upgrading reads an older save")
        XCTAssertFalse(try fixture.assess(newer, fixture.addProfile(writtenBy: rebuilt.id)).isRisky, "build metadata isn't a release")
        XCTAssertFalse(try fixture.assess(rebuilt, byNewer).isRisky)
        XCTAssertFalse(try fixture.assess(unversioned, byNewer).isRisky, "an unknown version has nothing to compare")
        try fixture.builds.setSaveCompatibility(between: older.id, and: newer.id, compatibility: .sharesSaves)
        XCTAssertFalse(try fixture.assess(older, byNewer).isRisky, "a Shares Saves declaration clears it")
    }

    func testOverlappingRegionAndLanguageListsAreTheSameRelease() throws {
        let fixture = try Fixture()
        let usaEurope = try fixture.addBuild(title: "USA EUROPE", region: "USA, Europe", language: "En, Fr")
        let profile = try fixture.addProfile(writtenBy: usaEurope.id)
        let usa = try fixture.addBuild(title: "USA", region: "USA", language: "En")
        let world = try fixture.addBuild(title: "WORLD", region: "World")
        let japan = try fixture.addBuild(title: "JAPAN", region: "Japan")
        XCTAssertFalse(try fixture.assess(usa, profile).isRisky, "a shared region and language is the same release")
        XCTAssertFalse(try fixture.assess(world, profile).isRisky, "World covers every region")
        XCTAssertTrue(try fixture.assess(japan, profile).isRisky)
    }

    func testASaveIsSafeForTheBuildThatWroteItOrWithNoKnownWriter() throws {
        let fixture = try Fixture()
        let a = try fixture.addBuild(title: "SAFE A", tools: ["GBDK"])
        let b = try fixture.addBuild(title: "SAFE B", tools: ["ZGB"])
        let unknown = try fixture.addProfile(writtenBy: nil)
        let byA = try fixture.addProfile(writtenBy: a.id)

        XCTAssertFalse(try fixture.assess(b, unknown).isRisky, "no recorded writer, nothing to compare")
        XCTAssertFalse(try fixture.assess(a, byA).isRisky)
    }

    func testDifferentBuildsWithTheSameToolsAndHardwareAreSafe() throws {
        let fixture = try Fixture()
        let a = try fixture.addBuild(title: "SAME A", tools: [])
        let b = try fixture.addBuild(title: "SAME B", tools: [])
        let assessment = try fixture.assess(b, fixture.addProfile(writtenBy: a.id))
        XCTAssertEqual(assessment.risks, [])
        XCTAssertEqual(assessment.writtenBy?.id, a.id)
    }

    func testGBStudioDifferentToolsAndDifferentSaveHardwareAreRisky() throws {
        let fixture = try Fixture()
        let plain = try fixture.addBuild(title: "PLAIN", tools: [])
        let studio = try fixture.addBuild(title: "STUDIO", tools: ["GBStudio"])
        let gbdk = try fixture.addBuild(title: "GBDK", tools: ["GBDK"])
        let bigSave = try fixture.addBuild(title: "BIG SAVE", tools: [], ramSize: 0x03)

        XCTAssertEqual(try fixture.assess(studio, fixture.addProfile(writtenBy: plain.id)).risks, [.gbStudio])
        XCTAssertEqual(
            try fixture.assess(gbdk, fixture.addProfile(writtenBy: plain.id)).risks,
            [.differentTools(writtenWith: [], playingWith: ["GBDK 4.3.0"])]
        )
        XCTAssertEqual(try fixture.assess(bigSave, fixture.addProfile(writtenBy: plain.id)).risks, [.differentSaveHardware])
    }

    func testDetectionNotYetRunOnABuildDoesNotCountAsADifference() throws {
        let fixture = try Fixture()
        let undetected = try fixture.addBuild(title: "OLD", tools: nil)
        let gbdk = try fixture.addBuild(title: "NEW", tools: ["GBDK"])
        XCTAssertFalse(try fixture.assess(gbdk, fixture.addProfile(writtenBy: undetected.id)).isRisky)
    }

    // MARK: The safe choices

    func testAlwaysUsingSavesRecordsThePairAndKeepsTheLaunchAndSave() throws {
        let fixture = try Fixture()
        let a = try fixture.addBuild(title: "A", tools: ["GBStudio"])
        let b = try fixture.addBuild(title: "B")
        let original = try fixture.addProfile(writtenBy: a.id, battery: Data([1, 2, 3]))
        let context = LaunchContext(gameID: fixture.gameID, buildID: b.id, saveProfileID: original.id)
        try fixture.builds.setSaveCompatibility(between: a.id, and: b.id, compatibility: .doesNotShareSaves)
        XCTAssertEqual(try fixture.choose.playSharingSaves(context, writtenByBuildID: a.id), context)
        XCTAssertEqual(try fixture.builds.fetchSaveDeclarations(buildID: b.id), [
            BuildSaveDeclaration(between: a.id, and: b.id, compatibility: .sharesSaves),
        ])
        XCTAssertFalse(try fixture.assess(b, original).isRisky)
        XCTAssertEqual(try fixture.profiles.fetchSaveProfile(id: original.id), original)
        XCTAssertEqual(try fixture.battery(of: original), Data([1, 2, 3]))
        XCTAssertEqual(try fixture.profiles.fetchSaveProfiles(gameID: fixture.gameID).count, 1)
    }

    func testPlayingWithACopyLeavesTheOriginalSaveAndBecomesTheBuildsDefault() throws {
        let fixture = try Fixture()
        let a = try fixture.addBuild(title: "COPY A")
        let b = try fixture.addBuild(title: "COPY B")
        let original = try fixture.addProfile(writtenBy: a.id, battery: Data([1, 2, 3]))

        let context = try fixture.choose.playWithCopy(LaunchContext(gameID: fixture.gameID, buildID: b.id, saveProfileID: original.id))

        XCTAssertNotEqual(context.saveProfileID, original.id)
        let copy = try XCTUnwrap(fixture.profiles.fetchSaveProfile(id: context.saveProfileID))
        XCTAssertEqual(copy.copiedFromProfileID, original.id)
        XCTAssertEqual(copy.displayName, "Main for COPY B")
        XCTAssertEqual(try fixture.battery(of: copy), Data([1, 2, 3]))
        XCTAssertEqual(try fixture.battery(of: original), Data([1, 2, 3]))
        XCTAssertEqual(try fixture.builds.fetchBuild(id: b.id)?.preferredSaveProfileID, copy.id)
        XCTAssertEqual(try fixture.builds.fetchBuild(id: a.id)?.preferredSaveProfileID, nil)
    }

    func testPlayingACopyWithACopyNamesItFromTheOriginalSave() throws {
        let fixture = try Fixture()
        let a = try fixture.addBuild(title: "NAME A")
        let b = try fixture.addBuild(title: "NAME B")
        let c = try fixture.addBuild(title: "NAME C")
        let original = try fixture.addProfile(writtenBy: a.id, battery: Data([4]))

        let first = try fixture.choose.playWithCopy(LaunchContext(gameID: fixture.gameID, buildID: b.id, saveProfileID: original.id))
        let second = try fixture.choose.playWithCopy(LaunchContext(gameID: fixture.gameID, buildID: c.id, saveProfileID: first.saveProfileID))

        XCTAssertEqual(try fixture.profiles.fetchSaveProfile(id: first.saveProfileID)?.displayName, "Main for NAME B")
        XCTAssertEqual(try fixture.profiles.fetchSaveProfile(id: second.saveProfileID)?.displayName, "Main for NAME C")
    }

    func testPlayingWithANewSaveStartsBlank() throws {
        let fixture = try Fixture()
        let a = try fixture.addBuild(title: "NEW A")
        let b = try fixture.addBuild(title: "NEW B")
        let original = try fixture.addProfile(writtenBy: a.id, battery: Data([9]))

        let context = try fixture.choose.playWithNewSave(LaunchContext(gameID: fixture.gameID, buildID: b.id, saveProfileID: original.id))

        let blank = try XCTUnwrap(fixture.profiles.fetchSaveProfile(id: context.saveProfileID))
        XCTAssertNil(blank.persistentSaveAssetID)
        XCTAssertEqual(blank.displayName, "New Save", "named as Play names a new save, not after the Build")
        XCTAssertEqual(try fixture.builds.fetchBuild(id: b.id)?.preferredSaveProfileID, blank.id)
        let second = try fixture.choose.playWithNewSave(LaunchContext(gameID: fixture.gameID, buildID: a.id, saveProfileID: original.id))
        XCTAssertEqual(try fixture.profiles.fetchSaveProfile(id: second.saveProfileID)?.displayName, "New Save 2")
    }

    func testANewSaveForThePreferredBuildBecomesTheGamesPreferredSaveAndOtherBuildsKeepTheOldOne() throws {
        let fixture = try Fixture()
        let old = try fixture.addBuild(title: "OLD")
        let pinned = try fixture.addBuild(title: "PINNED")
        let new = try fixture.addBuild(title: "NEW")
        let original = try fixture.addProfile(writtenBy: old.id, battery: Data([9]))
        let other = try fixture.addEmptyProfile()
        try fixture.prefer(build: new, save: original)
        var withOwnSave = pinned
        withOwnSave.preferredSaveProfileID = other.id
        try fixture.builds.updateBuildMetadata(withOwnSave)

        let context = try fixture.choose.playWithNewSave(LaunchContext(gameID: fixture.gameID, buildID: new.id, saveProfileID: original.id))

        XCTAssertEqual(try fixture.games.fetchGame(id: fixture.gameID)?.preferredSaveProfileID, context.saveProfileID)
        XCTAssertEqual(try fixture.builds.fetchBuild(id: new.id)?.preferredSaveProfileID, context.saveProfileID)
        XCTAssertEqual(try fixture.builds.fetchBuild(id: old.id)?.preferredSaveProfileID, original.id,
                       "a Build that played the Game's preferred save keeps playing it")
        XCTAssertEqual(try fixture.builds.fetchBuild(id: pinned.id)?.preferredSaveProfileID, other.id)
    }

    func testACopyForAnotherBuildLeavesTheGamesPreferredSave() throws {
        let fixture = try Fixture()
        let preferred = try fixture.addBuild(title: "PREFERRED")
        let other = try fixture.addBuild(title: "OTHER")
        let original = try fixture.addProfile(writtenBy: preferred.id, battery: Data([1]))
        try fixture.prefer(build: preferred, save: original)

        let context = try fixture.choose.playWithCopy(LaunchContext(gameID: fixture.gameID, buildID: other.id, saveProfileID: original.id))

        XCTAssertEqual(try fixture.games.fetchGame(id: fixture.gameID)?.preferredSaveProfileID, original.id)
        XCTAssertEqual(try fixture.builds.fetchBuild(id: other.id)?.preferredSaveProfileID, context.saveProfileID)
        XCTAssertNil(try fixture.builds.fetchBuild(id: preferred.id)?.preferredSaveProfileID)
    }

    // MARK: Pinning a GB Studio Build to its save

    func testMarkingAnotherSaveAsPreferredFreesAGBStudioBuildsAutomaticPin() throws {
        let fixture = try Fixture()
        let studio = try fixture.addBuild(title: "STUDIO", tools: ["GBStudio"])
        let old = try fixture.addEmptyProfile()
        let new = try fixture.addEmptyProfile()
        XCTAssertTrue(try fixture.pin.execute(LaunchContext(gameID: fixture.gameID, buildID: studio.id, saveProfileID: old.id)))

        let released = try fixture.releasePins.execute(gameID: fixture.gameID, preferring: new.id)

        XCTAssertEqual(released, 1)
        XCTAssertNil(try fixture.builds.fetchBuild(id: studio.id)?.preferredSaveProfileID)
    }

    func testAPinToTheNewPreferredSaveAndAnyOtherBuildKeepTheirPins() throws {
        let fixture = try Fixture()
        let studio = try fixture.addBuild(title: "STUDIO", tools: ["GBStudio"])
        let other = try fixture.addBuild(title: "OTHER", tools: [])
        let preferred = try fixture.addEmptyProfile()
        let elsewhere = try fixture.addEmptyProfile()
        for (build, profile) in [(studio, preferred), (other, elsewhere)] {
            var pinned = build
            pinned.preferredSaveProfileID = profile.id
            try fixture.builds.updateBuildMetadata(pinned)
        }

        let released = try fixture.releasePins.execute(gameID: fixture.gameID, preferring: preferred.id)

        XCTAssertEqual(released, 0)
        XCTAssertEqual(try fixture.builds.fetchBuild(id: studio.id)?.preferredSaveProfileID, preferred.id)
        XCTAssertEqual(try fixture.builds.fetchBuild(id: other.id)?.preferredSaveProfileID, elsewhere.id,
                       "a pin on a Build that isn't GB Studio is the player's own choice")
    }

    func testAGBStudioBuildIsPinnedToAProfileWithNoSaveYet() throws {
        let fixture = try Fixture()
        let studio = try fixture.addBuild(title: "STUDIO", tools: ["GBStudio"])
        let profile = try fixture.addEmptyProfile()
        let context = LaunchContext(gameID: fixture.gameID, buildID: studio.id, saveProfileID: profile.id)
        XCTAssertTrue(try fixture.pin.execute(context))
        XCTAssertEqual(try fixture.builds.fetchBuild(id: studio.id)?.preferredSaveProfileID, profile.id)
        XCTAssertFalse(try fixture.pin.execute(context), "already pinned")
    }

    func testAGBStudioBuildIsPinnedToASaveItWroteItself() throws {
        let fixture = try Fixture()
        let studio = try fixture.addBuild(title: "STUDIO", tools: ["GBStudio"])
        let profile = try fixture.addProfile(writtenBy: studio.id)
        XCTAssertTrue(try fixture.pin.execute(LaunchContext(gameID: fixture.gameID, buildID: studio.id, saveProfileID: profile.id)))
    }

    func testABuildIsNotPinnedToASaveWithNoRecordedWriter() throws {
        let fixture = try Fixture()
        let studio = try fixture.addBuild(title: "STUDIO", tools: ["GBStudio"])
        let profile = try fixture.addProfile(writtenBy: nil)
        XCTAssertFalse(try fixture.pin.execute(LaunchContext(gameID: fixture.gameID, buildID: studio.id, saveProfileID: profile.id)))
        XCTAssertNil(try fixture.builds.fetchBuild(id: studio.id)?.preferredSaveProfileID)
    }

    func testABuildIsNeverPinnedToASaveAnotherBuildWrote() throws {
        let fixture = try Fixture()
        let old = try fixture.addBuild(title: "OLD", tools: ["GBStudio"])
        let new = try fixture.addBuild(title: "NEW", tools: ["GBStudio"])
        let profile = try fixture.addProfile(writtenBy: old.id)
        XCTAssertFalse(try fixture.pin.execute(LaunchContext(gameID: fixture.gameID, buildID: new.id, saveProfileID: profile.id)))
        XCTAssertNil(try fixture.builds.fetchBuild(id: new.id)?.preferredSaveProfileID)
    }

    func testOtherToolchainsAndUndetectedBuildsKeepFollowingTheGamesDefault() throws {
        let fixture = try Fixture()
        let plain = try fixture.addBuild(title: "PLAIN", tools: ["GBDK"])
        let undetected = try fixture.addBuild(title: "UNKNOWN", tools: nil)
        let profile = try fixture.addProfile(writtenBy: nil)
        for build in [plain, undetected] {
            XCTAssertFalse(try fixture.pin.execute(LaunchContext(gameID: fixture.gameID, buildID: build.id, saveProfileID: profile.id)))
            XCTAssertNil(try fixture.builds.fetchBuild(id: build.id)?.preferredSaveProfileID)
        }
    }
}

private final class Fixture: @unchecked Sendable {
    let root: URL
    let store: ManagedFileStore
    let games = InMemoryGameRepository()
    let builds = InMemoryBuildRepository()
    let profiles = InMemorySaveProfileRepository()
    let assets = InMemoryAssetRepository()
    let reports = InMemoryToolchainReportRepository()
    let maps = InMemoryBuildVariableMapRepository()
    let images = MappedImages()
    let gameID = UUID()
    let now = Date(timeIntervalSince1970: 1_700_000_000)

    init() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("SaveCompat-\(UUID().uuidString)")
        store = try ManagedFileStore(rootURL: root.appendingPathComponent("Managed"))
        try FileManager.default.createDirectory(at: root.appendingPathComponent("External"), withIntermediateDirectories: true)
        try games.insertGame(Game(id: gameID, primaryTitle: "Compat", systemFamily: "gameboy", createdAt: now, modifiedAt: now))
    }

    var attach: AttachVariableMap {
        AttachVariableMap(builds: builds, maps: maps, assets: assets, assetStore: store, transactions: PassthroughTransactionRunner())
    }

    var choose: ChooseSaveForBuild {
        ChooseSaveForBuild(games: games, builds: builds, profiles: profiles, assets: assets, assetStore: store)
    }

    var releasePins: ReleaseGBStudioPins {
        ReleaseGBStudioPins(builds: builds, reports: reports)
    }

    var pin: PinGBStudioBuildToSave {
        PinGBStudioBuildToSave(builds: builds, profiles: profiles, reports: reports)
    }

    func assess(_ build: Build, _ profile: SaveProfile) throws -> SaveCompatibilityAssessment {
        try AssessSaveCompatibility(builds: builds, profiles: profiles, reports: reports, images: images, assetStore: store)
            .execute(context: LaunchContext(gameID: gameID, buildID: build.id, saveProfileID: profile.id))
    }

    /// A Build whose image declares `ramSize` at 0x149. `tools` are detected toolchain names, or nil
    /// for a Build detection hasn't run on.
    func addBuild(title: String, tools: [String]? = [], ramSize: UInt8 = 0x02, region: String? = nil, language: String? = nil) throws -> Build {
        var image = TestROM.make(title: title)
        image[0x147] = 0x03
        image[0x149] = ramSize
        let url = root.appendingPathComponent("\(UUID().uuidString).gb")
        try image.write(to: url)
        let build = Build(
            id: UUID(),
            gameID: gameID,
            system: .gameBoy,
            displayName: title,
            imageAssetID: UUID(),
            imageSHA256: UUID().uuidString,
            sourceKind: .importedImage,
            region: region,
            language: language,
            createdAt: now,
            modifiedAt: now
        )
        try builds.insertBuild(build)
        images.urls[build.id] = url
        if let tools {
            try reports.saveReport(
                ToolchainDetectionReport(
                    detector: "gbtoolsid",
                    detectorVersion: "1",
                    corpusRevision: "v1.5.5-14-g5ff49ad",
                    components: tools.map { DetectedToolchainComponent(kind: .toolchain, name: $0, version: "4.3.0", evidence: []) }
                ),
                buildID: build.id,
                detectedAt: now
            )
        }
        return build
    }

    /// Makes `build` the Game's preferred Build and `save` its preferred save.
    func prefer(build: Build, save: SaveProfile) throws {
        var game = try XCTUnwrap(games.fetchGame(id: gameID))
        game.preferredBuildID = build.id
        game.preferredSaveProfileID = save.id
        try games.updateGame(game)
    }

    func addEmptyProfile() throws -> SaveProfile {
        let profile = SaveProfile(id: UUID(), gameID: gameID, displayName: "Empty", createdAt: now, modifiedAt: now)
        try profiles.insertSaveProfile(profile)
        return profile
    }

    func addProfile(writtenBy buildID: UUID?, battery: Data = Data([0])) throws -> SaveProfile {
        let profileID = UUID()
        let url = store.persistentSaveURL(profileID: profileID)
        try store.writeDataAtomically(battery, to: url)
        let asset = ManagedAsset(
            id: UUID(),
            kind: .persistentSave,
            storageClass: .userData,
            contentSHA256: store.hashData(battery),
            byteLength: Int64(battery.count),
            relativePath: try store.managedRelativePath(for: url),
            integrityStatus: .verified,
            createdAt: now
        )
        try assets.insertAsset(asset)
        let profile = SaveProfile(
            id: profileID,
            gameID: gameID,
            displayName: "Main",
            persistentSaveAssetID: asset.id,
            saveWrittenByBuildID: buildID,
            createdAt: now,
            modifiedAt: now
        )
        try profiles.insertSaveProfile(profile)
        return profile
    }

    func battery(of profile: SaveProfile) throws -> Data {
        let asset = try XCTUnwrap(assets.fetchAsset(id: XCTUnwrap(profile.persistentSaveAssetID)))
        return try store.readData(at: store.managedURL(relativePath: asset.relativePath))
    }

    func writeExternal(_ name: String, _ text: String) throws -> URL {
        let url = root.appendingPathComponent("External/\(name)")
        try Data(text.utf8).write(to: url)
        return url
    }
}

private final class MappedImages: BuildImageResolving, @unchecked Sendable {
    var urls: [UUID: URL] = [:]
    func resolveImageURL(buildID: UUID) throws -> URL {
        guard let url = urls[buildID] else { throw CocoaError(.fileNoSuchFile) }
        return url
    }
}

private struct UnreadableReports: ToolchainReportRepository {
    func fetchAllReports() throws -> [UUID: [ToolchainDetectionReport]] { throw CocoaError(.fileReadCorruptFile) }
    func fetchReports(buildID: UUID) throws -> [ToolchainDetectionReport] { throw CocoaError(.fileReadCorruptFile) }
    func saveReport(_ report: ToolchainDetectionReport, buildID: UUID, detectedAt: Date) throws { throw CocoaError(.fileWriteUnknown) }
}
