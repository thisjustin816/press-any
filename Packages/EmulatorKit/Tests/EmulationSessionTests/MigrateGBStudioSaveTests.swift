import AssetStorage
import EmulatorApplication
import EmulatorDomain
import EmulatorKitTestSupport
import Foundation
import XCTest
@testable import EmulationSession

final class MigrateGBStudioSaveTests: XCTestCase {
    private let oldSignature: UInt32 = 0x1CB3_5DF7
    private let newSignature: UInt32 = 0xFBAF_DB18

    // MARK: Begin

    func testTheMigratedSaveBecomesTheGamesPreferredSaveWhenItsBuildIsThePreferredBuild() throws {
        let h = try Harness.make()
        defer { h.cleanUp() }
        var game = try XCTUnwrap(try h.games.fetchGame(id: h.game.id))
        game.preferredBuildID = h.newBuild.id
        game.preferredSaveProfileID = h.oldProfile.id
        try h.games.updateGame(game)

        let started = try h.migration.begin(h.launch(buildID: h.newBuild.id, profileID: h.oldProfile.id))

        XCTAssertEqual(try h.games.fetchGame(id: h.game.id)?.preferredSaveProfileID, started.context.saveProfileID)
    }

    func testAnotherPreferredBuildKeepsTheGamesPreferredSaveBecauseItCouldNotReadTheMigratedSave() throws {
        let h = try Harness.make()
        defer { h.cleanUp() }
        var game = try XCTUnwrap(try h.games.fetchGame(id: h.game.id))
        game.preferredBuildID = h.oldBuild.id
        game.preferredSaveProfileID = h.oldProfile.id
        try h.games.updateGame(game)

        _ = try h.migration.begin(h.launch(buildID: h.newBuild.id, profileID: h.oldProfile.id))

        XCTAssertEqual(try h.games.fetchGame(id: h.game.id)?.preferredSaveProfileID, h.oldProfile.id)
    }

    func testMigrateACopyMakesAnEmptyPendingProfileAndLeavesTheOriginalAlone() throws {
        let h = try Harness.make()
        defer { h.cleanUp() }

        let context = try h.migration.begin(h.launch(buildID: h.newBuild.id, profileID: h.oldProfile.id)).context

        XCTAssertNotEqual(context.saveProfileID, h.oldProfile.id)
        XCTAssertEqual(context.buildID, h.newBuild.id)
        let pending = try XCTUnwrap(try h.profiles.fetchSaveProfile(id: context.saveProfileID))
        XCTAssertEqual(pending.pendingMigrationFromProfileID, h.oldProfile.id)
        XCTAssertNil(pending.persistentSaveAssetID, "the new Build writes its own save first")
        XCTAssertEqual(pending.displayName, "Main for New")
        XCTAssertEqual(try h.builds.fetchBuild(id: h.newBuild.id)?.preferredSaveProfileID, pending.id)
        XCTAssertEqual(try h.profiles.fetchSaveProfile(id: h.oldProfile.id), h.oldProfile)
        XCTAssertEqual(try h.readSave(of: h.oldProfile.id), h.oldSave)
    }

    func testMigratingACopyNamesTheNewSaveFromTheOriginalSave() throws {
        let h = try Harness.make()
        defer { h.cleanUp() }
        let copy = SaveProfile(
            id: UUID(), gameID: h.game.id, displayName: "Main for Old", copiedFromProfileID: h.oldProfile.id,
            createdAt: Harness.now, modifiedAt: Harness.now
        )
        try h.profiles.insertSaveProfile(copy)

        let context = try h.migration.begin(h.launch(buildID: h.newBuild.id, profileID: copy.id)).context

        XCTAssertEqual(try h.profiles.fetchSaveProfile(id: context.saveProfileID)?.displayName, "Main for New")
    }

    func testMigrationIsOfferedOnlyWhenBothBuildsHaveGlobalsMaps() throws {
        let h = try Harness.make()
        defer { h.cleanUp() }
        let context = h.launch(buildID: h.newBuild.id, profileID: h.oldProfile.id)
        XCTAssertTrue(try h.migration.isAvailable(for: context))

        let withoutOldMap = try Harness.make(attachOldMap: false)
        defer { withoutOldMap.cleanUp() }
        XCTAssertFalse(try withoutOldMap.migration.isAvailable(
            for: withoutOldMap.launch(buildID: withoutOldMap.newBuild.id, profileID: withoutOldMap.oldProfile.id)
        ))

        let withoutNewMap = try Harness.make(attachNewMap: false)
        defer { withoutNewMap.cleanUp() }
        XCTAssertFalse(try withoutNewMap.migration.isAvailable(
            for: withoutNewMap.launch(buildID: withoutNewMap.newBuild.id, profileID: withoutNewMap.oldProfile.id)
        ))
    }

    func testMigrationIsNotOfferedWhenTheSaveWasWrittenByTheBuildAboutToPlay() throws {
        let h = try Harness.make()
        defer { h.cleanUp() }
        XCTAssertFalse(try h.migration.isAvailable(for: h.launch(buildID: h.oldBuild.id, profileID: h.oldProfile.id)))
    }

    func testAGameThatSavesAtBootMigratesTheMomentMigrateACopyIsChosen() throws {
        let h = try Harness.make(bootSave: { _, _ in Harness.donor() })
        defer { h.cleanUp() }

        let start = try h.migration.begin(h.launch(buildID: h.newBuild.id, profileID: h.oldProfile.id))

        guard case .migrated(let report) = start.outcome else { return XCTFail("expected an immediate migration") }
        XCTAssertEqual(report.droppedNames, ["VAR_GONE"])
        let saved = try h.readSave(of: start.context.saveProfileID)
        XCTAssertEqual(h.word(saved, index: 1), 10)
        let profile = try XCTUnwrap(try h.profiles.fetchSaveProfile(id: start.context.saveProfileID))
        XCTAssertNil(profile.pendingMigrationFromProfileID)
        XCTAssertEqual(profile.saveWrittenByBuildID, h.newBuild.id)
        XCTAssertEqual(try h.readSave(of: h.oldProfile.id), h.oldSave, "the original save is never changed")
        XCTAssertFalse(try h.migration.isAvailable(for: start.context), "the copy was written by the build about to play")
    }

    func testAGameThatDoesNotSaveAtBootWaitsForItsFirstSave() throws {
        let h = try Harness.make(bootSave: { _, _ in nil })
        defer { h.cleanUp() }
        let start = try h.migration.begin(h.launch(buildID: h.newBuild.id, profileID: h.oldProfile.id))
        XCTAssertNil(start.outcome)
        XCTAssertEqual(try h.profiles.fetchSaveProfile(id: start.context.saveProfileID)?.pendingMigrationFromProfileID, h.oldProfile.id)
        XCTAssertNil(try h.profiles.fetchSaveProfile(id: start.context.saveProfileID)?.persistentSaveAssetID)
    }

    func testAProbeThatFailsDoesNotStopTheMigrationFromWaiting() throws {
        struct Broken: Error {}
        let h = try Harness.make(bootSave: { _, _ in throw Broken() })
        defer { h.cleanUp() }
        let start = try h.migration.begin(h.launch(buildID: h.newBuild.id, profileID: h.oldProfile.id))
        XCTAssertNil(start.outcome)
        XCTAssertNotNil(try h.profiles.fetchSaveProfile(id: start.context.saveProfileID)?.pendingMigrationFromProfileID)
    }

    // MARK: Offered at import

    func testABuildThatSavesAtBootIsOfferedTheMigrationOnImport() throws {
        let h = try Harness.make(bootSave: { _, _ in Harness.donor() })
        defer { h.cleanUp() }
        let offer = try XCTUnwrap(try h.migration.offerOnImport(buildID: h.newBuild.id))
        XCTAssertEqual(offer.context, h.launch(buildID: h.newBuild.id, profileID: h.oldProfile.id))
        XCTAssertEqual(try h.profiles.fetchSaveProfiles(gameID: h.game.id).count, 1, "an offer changes nothing")
    }

    func testAcceptingTheOfferMigratesWithoutProbingAgain() throws {
        let probes = Counter()
        let h = try Harness.make(bootSave: { _, _ in probes.increment(); return Harness.donor() })
        defer { h.cleanUp() }
        let offer = try XCTUnwrap(try h.migration.offerOnImport(buildID: h.newBuild.id))
        let start = try h.migration.begin(offer)
        XCTAssertEqual(probes.value, 1)
        guard case .migrated = start.outcome else { return XCTFail("expected the donor to be used") }
        XCTAssertEqual(try h.word(h.readSave(of: start.context.saveProfileID), index: 1), 10)
    }

    func testNoOfferWhenTheBuildDoesNotSaveAtBoot() throws {
        let h = try Harness.make(bootSave: { _, _ in nil })
        defer { h.cleanUp() }
        XCTAssertNil(try h.migration.offerOnImport(buildID: h.newBuild.id))
    }

    func testNoOfferWithoutBothMapsOrWhenTheSaveIsReadableAsIs() throws {
        for h in [try Harness.make(attachOldMap: false, bootSave: { _, _ in Harness.donor() }),
                  try Harness.make(attachNewMap: false, bootSave: { _, _ in Harness.donor() }),
                  try Harness.make(newROMHoldsOldSignature: true, bootSave: { _, _ in Harness.donor() })] {
            defer { h.cleanUp() }
            XCTAssertNil(try h.migration.offerOnImport(buildID: h.newBuild.id))
        }
    }

    func testNoOfferForTheBuildThatWroteTheSave() throws {
        let h = try Harness.make(bootSave: { _, _ in Harness.donor() })
        defer { h.cleanUp() }
        XCTAssertNil(try h.migration.offerOnImport(buildID: h.oldBuild.id))
    }

    // MARK: A save imported as a file has no recorded writer

    func testASaveImportedAsAFileIsTiedToTheBuildWhoseROMHoldsItsSignature() throws {
        let h = try Harness.make(oldSaveHasRecordedWriter: false, bootSave: { _, _ in Harness.donor() })
        defer { h.cleanUp() }
        XCTAssertNil(h.oldProfile.saveWrittenByBuildID)
        let offer = try XCTUnwrap(try h.migration.offerOnImport(buildID: h.newBuild.id))
        XCTAssertEqual(offer.context.saveProfileID, h.oldProfile.id)
        XCTAssertTrue(try h.migration.isAvailable(for: offer.context))

        let start = try h.migration.begin(offer)
        guard case .migrated(let report) = start.outcome else { return XCTFail("expected the migration to run") }
        XCTAssertEqual(report.droppedNames, ["VAR_GONE"])
        XCTAssertEqual(try h.word(h.readSave(of: start.context.saveProfileID), index: 1), 10)
    }

    func testASaveNoBuildInTheGameCanReadIsNotOffered() throws {
        let h = try Harness.make(oldSaveHasRecordedWriter: false, bootSave: { _, _ in Harness.donor() })
        defer { h.cleanUp() }
        var foreign = h.oldSave
        for offset in 0..<4 { foreign[offset] = 0xEE }
        _ = try h.saves.replacePersistentSaveData(foreign, profileID: h.oldProfile.id, writtenByBuildID: nil)
        XCTAssertNil(try h.migration.offerOnImport(buildID: h.newBuild.id))
    }

    func testNoOfferForAnUnrecordedSaveTheNewBuildAlreadyReads() throws {
        let h = try Harness.make(newROMHoldsOldSignature: true, oldSaveHasRecordedWriter: false, bootSave: { _, _ in Harness.donor() })
        defer { h.cleanUp() }
        XCTAssertNil(try h.migration.offerOnImport(buildID: h.newBuild.id))
    }

    func testNamesTheBuildsLackingMapsForAnUnrecordedSave() throws {
        let h = try Harness.make(attachOldMap: false, oldSaveHasRecordedWriter: false)
        defer { h.cleanUp() }
        let context = h.launch(buildID: h.newBuild.id, profileID: h.oldProfile.id)
        XCTAssertEqual(try h.migration.buildsMissingMaps(context), [h.oldBuild.id])
    }

    // MARK: Launching on a save with no recorded writer

    func testLaunchOnAnUnrecordedSaveTheNewBuildCantReadIsRiskyAndNamesTheBuildThatWroteIt() throws {
        let h = try Harness.make(oldSaveHasRecordedWriter: false)
        defer { h.cleanUp() }
        let assessment = try XCTUnwrap(try h.migration.assessmentForUnrecordedSave(h.launch(buildID: h.newBuild.id, profileID: h.oldProfile.id)))
        XCTAssertEqual(assessment.writtenBy?.id, h.oldBuild.id)
        XCTAssertEqual(assessment.risks, [.gbStudio])
    }

    func testNoUnrecordedSaveAssessmentWhenTheWriterIsRecordedOrIsTheBuildPlaying() throws {
        let recorded = try Harness.make()
        defer { recorded.cleanUp() }
        XCTAssertNil(try recorded.migration.assessmentForUnrecordedSave(recorded.launch(buildID: recorded.newBuild.id, profileID: recorded.oldProfile.id)))

        let h = try Harness.make(oldSaveHasRecordedWriter: false)
        defer { h.cleanUp() }
        XCTAssertNil(try h.migration.assessmentForUnrecordedSave(h.launch(buildID: h.oldBuild.id, profileID: h.oldProfile.id)))
    }

    func testNoUnrecordedSaveAssessmentWhenTheNewBuildReadsItOrNoBuildDoes() throws {
        let readable = try Harness.make(newROMHoldsOldSignature: true, oldSaveHasRecordedWriter: false)
        defer { readable.cleanUp() }
        XCTAssertNil(try readable.migration.assessmentForUnrecordedSave(readable.launch(buildID: readable.newBuild.id, profileID: readable.oldProfile.id)))

        let h = try Harness.make(oldSaveHasRecordedWriter: false)
        defer { h.cleanUp() }
        var foreign = h.oldSave
        for offset in 0..<4 { foreign[offset] = 0xEE }
        _ = try h.saves.replacePersistentSaveData(foreign, profileID: h.oldProfile.id, writtenByBuildID: nil)
        XCTAssertNil(try h.migration.assessmentForUnrecordedSave(h.launch(buildID: h.newBuild.id, profileID: h.oldProfile.id)))
    }

    func testADeclaredShareSilencesTheUnrecordedSaveAssessment() throws {
        let h = try Harness.make(oldSaveHasRecordedWriter: false)
        defer { h.cleanUp() }
        try h.builds.setSaveCompatibility(between: h.oldBuild.id, and: h.newBuild.id, compatibility: .sharesSaves)
        XCTAssertNil(try h.migration.assessmentForUnrecordedSave(h.launch(buildID: h.newBuild.id, profileID: h.oldProfile.id)))
    }

    // MARK: Choosing a Build to migrate a profile into

    func testTheGamesBuildsThatCanTakeAProfilesSaveAreListed() throws {
        let h = try Harness.make()
        defer { h.cleanUp() }
        XCTAssertEqual(try h.migration.targets(for: h.oldProfile).map(\.id), [h.newBuild.id])
    }

    func testAnUnrecordedSaveHasTargetsToo() throws {
        let h = try Harness.make(oldSaveHasRecordedWriter: false)
        defer { h.cleanUp() }
        XCTAssertEqual(try h.migration.targets(for: h.oldProfile).map(\.id), [h.newBuild.id])
    }

    func testNoTargetsWithoutBothMapsOrWhenTheNewBuildReadsTheSave() throws {
        for h in [try Harness.make(attachNewMap: false), try Harness.make(attachOldMap: false), try Harness.make(newROMHoldsOldSignature: true)] {
            defer { h.cleanUp() }
            XCTAssertEqual(try h.migration.targets(for: h.oldProfile), [])
        }
    }

    // MARK: A Build isn't migrated from the same save twice

    func testAMigratedProfileRecordsTheProfileItCameFrom() throws {
        let h = try Harness.make(bootSave: { _, _ in Harness.donor() })
        defer { h.cleanUp() }
        let start = try h.migration.begin(h.launch(buildID: h.newBuild.id, profileID: h.oldProfile.id))
        let profile = try XCTUnwrap(try h.profiles.fetchSaveProfile(id: start.context.saveProfileID))
        XCTAssertEqual(profile.migratedFromProfileID, h.oldProfile.id)
    }

    func testAMigrationThatMovedNothingDoesNotBlockATryAfterTheMapIsAttached() throws {
        let h = try Harness.make(attachOldMap: false, bootSave: { _, _ in Harness.donor() })
        defer { h.cleanUp() }
        let first = try h.migration.begin(h.launch(buildID: h.newBuild.id, profileID: h.oldProfile.id))
        guard case .unavailable = first.outcome else { return XCTFail("without the old map nothing moves") }
        XCTAssertNil(try h.profiles.fetchSaveProfile(id: first.context.saveProfileID)?.migratedFromProfileID)
        let second = try h.migration.begin(h.launch(buildID: h.newBuild.id, profileID: h.oldProfile.id))
        XCTAssertNotEqual(second.context.saveProfileID, first.context.saveProfileID)
    }

    func testMigratingTheSameSaveIntoTheSameBuildAgainKeepsTheFirstCopyAndItsPin() throws {
        let h = try Harness.make(bootSave: { _, _ in Harness.donor() })
        defer { h.cleanUp() }
        let first = try h.migration.begin(h.launch(buildID: h.newBuild.id, profileID: h.oldProfile.id))
        // The player moves the pin elsewhere, then migrates again.
        var build = try XCTUnwrap(try h.builds.fetchBuild(id: h.newBuild.id))
        build.preferredSaveProfileID = h.oldProfile.id
        try h.builds.updateBuildMetadata(build)

        let second = try h.migration.begin(h.launch(buildID: h.newBuild.id, profileID: h.oldProfile.id))

        XCTAssertEqual(second.outcome, .alreadyMigrated)
        XCTAssertEqual(second.context.saveProfileID, first.context.saveProfileID)
        XCTAssertEqual(try h.profiles.fetchSaveProfiles(gameID: h.game.id).count, 2, "no second copy")
        XCTAssertEqual(try h.builds.fetchBuild(id: h.newBuild.id)?.preferredSaveProfileID, first.context.saveProfileID)
    }

    func testAPendingMigrationAlsoCountsAsOneForTheBuildItsPinnedTo() throws {
        let h = try Harness.make(bootSave: { _, _ in nil })
        defer { h.cleanUp() }
        let first = try h.migration.begin(h.launch(buildID: h.newBuild.id, profileID: h.oldProfile.id))
        let second = try h.migration.begin(h.launch(buildID: h.newBuild.id, profileID: h.oldProfile.id))
        XCTAssertEqual(second.outcome, .alreadyMigrated)
        XCTAssertEqual(second.context.saveProfileID, first.context.saveProfileID)
    }

    func testNoOfferOrTargetOnceTheBuildHasMigratedFromThatSave() throws {
        let h = try Harness.make(bootSave: { _, _ in Harness.donor() })
        defer { h.cleanUp() }
        _ = try h.migration.begin(h.launch(buildID: h.newBuild.id, profileID: h.oldProfile.id))
        XCTAssertNil(try h.migration.offerOnImport(buildID: h.newBuild.id))
        XCTAssertEqual(try h.migration.targets(for: h.oldProfile), [])
    }

    func testAPlainCopyThatTheNewBuildPlayedIsNotAMigration() throws {
        let h = try Harness.make(bootSave: { _, _ in Harness.donor() })
        defer { h.cleanUp() }
        var copy = SaveProfile(
            id: UUID(), gameID: h.game.id, displayName: "Main for New", copiedFromProfileID: h.oldProfile.id,
            createdAt: Harness.now, modifiedAt: Harness.now
        )
        try h.profiles.insertSaveProfile(copy)
        copy = try h.saves.replacePersistentSaveData(Harness.donor(), profileID: copy.id, writtenByBuildID: h.newBuild.id)
        XCTAssertNotNil(try h.migration.offerOnImport(buildID: h.newBuild.id), "the old save can still be migrated")
    }

    func testTheOfferNamesTheSaveAndTheBuild() throws {
        let h = try Harness.make(bootSave: { _, _ in Harness.donor() })
        defer { h.cleanUp() }
        let offer = try XCTUnwrap(try h.migration.offerOnImport(buildID: h.newBuild.id))
        XCTAssertEqual(offer.saveName, h.oldProfile.displayName)
        XCTAssertEqual(offer.buildName, h.newBuild.displayName)
    }

    func testANewerProfileTheBuildAlreadyReadsDoesNotHideAnOlderOneItCanTake() throws {
        let h = try Harness.make(bootSave: { _, _ in Harness.donor() })
        defer { h.cleanUp() }
        var newer = SaveProfile(
            id: UUID(), gameID: h.game.id, displayName: "Newer", createdAt: Harness.now, modifiedAt: Harness.now
        )
        try h.profiles.insertSaveProfile(newer)
        // Written by the old Build but signed for the new one, so the new Build reads it as it is.
        newer = try h.saves.replacePersistentSaveData(Harness.donor(), profileID: newer.id, writtenByBuildID: h.oldBuild.id)
        newer.modifiedAt = Harness.now.addingTimeInterval(1_000)
        try h.profiles.updateSaveProfile(newer)

        let offer = try XCTUnwrap(try h.migration.offerOnImport(buildID: h.newBuild.id))
        XCTAssertEqual(offer.context.saveProfileID, h.oldProfile.id)
    }

    func testASafetyCopyIsNotTheSourceOfAnOffer() throws {
        let h = try Harness.make(bootSave: { _, _ in Harness.donor() })
        defer { h.cleanUp() }
        for kind in [SafetyCopyKind.beforeLoadingState, .beforeImport, .beforePlaying, .beforePuttingBack] {
            let copy = SaveProfile(
                id: UUID(), gameID: h.game.id, displayName: "Elsewhere", copiedFromProfileID: h.oldProfile.id,
                safetyCopyKind: kind, createdAt: Harness.now, modifiedAt: Harness.now.addingTimeInterval(1_000)
            )
            try h.profiles.insertSaveProfile(copy)
            _ = try h.saves.replacePersistentSaveData(h.oldSave, profileID: copy.id, writtenByBuildID: h.oldBuild.id)
        }
        let offer = try XCTUnwrap(try h.migration.offerOnImport(buildID: h.newBuild.id))
        XCTAssertEqual(offer.context.saveProfileID, h.oldProfile.id)
    }

    // MARK: Quick Play from a ZIP's own files

    func testASavedGameCanBeCarriedIntoAROMThatIsntInTheLibrary() throws {
        let h = try Harness.make()
        defer { h.cleanUp() }
        let before = try h.readSave(of: h.oldProfile.id)

        let carry = try XCTUnwrap(try h.migration.carryIntoQuickPlay(
            gameID: h.game.id, romImage: Harness.newROMImage(), globals: Harness.newGlobals, donor: Harness.donor()
        ))

        XCTAssertEqual(carry.saveName, "Main")
        XCTAssertEqual(carry.buildName, "Old")
        XCTAssertEqual(h.word(carry.battery, index: 1), 10, "coins carried to their index in the new build")
        XCTAssertEqual(h.word(carry.battery, index: 2), 20)
        XCTAssertEqual(Array(carry.battery.prefix(4)), Array(Harness.donor().prefix(4)), "the new build's signature")
        XCTAssertEqual(try h.readSave(of: h.oldProfile.id), before, "the library save is untouched")
        XCTAssertEqual(try h.profiles.fetchSaveProfiles(gameID: h.game.id).count, 1, "nothing is added to the library")
    }

    func testNothingIsCarriedWithoutWhatItNeeds() throws {
        let noOldMap = try Harness.make(attachOldMap: false)
        defer { noOldMap.cleanUp() }
        XCTAssertNil(try noOldMap.migration.carryIntoQuickPlay(
            gameID: noOldMap.game.id, romImage: Harness.newROMImage(), globals: Harness.newGlobals, donor: Harness.donor()
        ), "the save's Build has no variable map")

        let h = try Harness.make()
        defer { h.cleanUp() }
        XCTAssertNil(try h.migration.carryIntoQuickPlay(
            gameID: h.game.id, romImage: Harness.newROMImage(), globals: Data("not a map".utf8), donor: Harness.donor()
        ), "the ZIP's variable file has no variables")
        XCTAssertNil(try h.migration.carryIntoQuickPlay(
            gameID: h.game.id, romImage: Harness.newROMImage(), globals: Harness.newGlobals, donor: h.oldSave
        ), "a first-boot save the ROM can't read can't supply its runtime")
        XCTAssertNil(try h.migration.carryIntoQuickPlay(
            gameID: h.game.id, romImage: Harness.newROMImage(signature: 0x1CB3_5DF7), globals: Harness.newGlobals, donor: h.oldSave
        ), "a ROM that reads the save as it is needs no migration")
    }

    func testASaveWrittenByAnotherGamesBuildIsNotCarriedIntoQuickPlay() throws {
        let h = try Harness.make()
        defer { h.cleanUp() }
        var moved = h.oldBuild
        moved.gameID = UUID()
        try h.builds.updateBuildMetadata(moved)
        XCTAssertEqual(try h.builds.fetchBuild(id: h.oldBuild.id)?.gameID, moved.gameID)

        XCTAssertNil(try h.migration.carryIntoQuickPlay(
            gameID: h.game.id, romImage: Harness.newROMImage(), globals: Harness.newGlobals, donor: Harness.donor()
        ))
    }

    func testASafetyCopyIsNotWhatGetsCarriedIntoQuickPlay() throws {
        let h = try Harness.make()
        defer { h.cleanUp() }
        let copy = SaveProfile(
            id: UUID(), gameID: h.game.id, displayName: "Main before import", copiedFromProfileID: h.oldProfile.id,
            safetyCopyKind: .beforeImport, createdAt: Harness.now, modifiedAt: Harness.now.addingTimeInterval(1_000)
        )
        try h.profiles.insertSaveProfile(copy)
        _ = try h.saves.replacePersistentSaveData(h.oldSave, profileID: copy.id, writtenByBuildID: h.oldBuild.id)
        let carry = try XCTUnwrap(try h.migration.carryIntoQuickPlay(
            gameID: h.game.id, romImage: Harness.newROMImage(), globals: Harness.newGlobals, donor: Harness.donor()
        ))
        XCTAssertEqual(carry.saveName, "Main")
    }

    // MARK: Readable as it is

    func testASaveTheNewBuildCanReadNeedsNoMigration() throws {
        let h = try Harness.make(newROMHoldsOldSignature: true)
        defer { h.cleanUp() }
        XCTAssertTrue(try h.migration.newBuildReadsSaveAsIs(h.launch(buildID: h.newBuild.id, profileID: h.oldProfile.id)))

        let different = try Harness.make()
        defer { different.cleanUp() }
        XCTAssertFalse(try different.migration.newBuildReadsSaveAsIs(
            different.launch(buildID: different.newBuild.id, profileID: different.oldProfile.id)
        ))
    }

    // MARK: Missing maps

    func testNamesTheBuildsThatLackAGlobalsMapWhenTheSaveCantBeReadAsItIs() throws {
        let both = try Harness.make()
        defer { both.cleanUp() }
        XCTAssertEqual(try both.migration.buildsMissingMaps(both.launch(buildID: both.newBuild.id, profileID: both.oldProfile.id)), [])

        let noOld = try Harness.make(attachOldMap: false)
        defer { noOld.cleanUp() }
        XCTAssertEqual(
            try noOld.migration.buildsMissingMaps(noOld.launch(buildID: noOld.newBuild.id, profileID: noOld.oldProfile.id)),
            [noOld.oldBuild.id]
        )

        let neither = try Harness.make(attachOldMap: false, attachNewMap: false)
        defer { neither.cleanUp() }
        XCTAssertEqual(
            try neither.migration.buildsMissingMaps(neither.launch(buildID: neither.newBuild.id, profileID: neither.oldProfile.id)),
            [neither.oldBuild.id, neither.newBuild.id]
        )

        let readable = try Harness.make(attachOldMap: false, newROMHoldsOldSignature: true)
        defer { readable.cleanUp() }
        XCTAssertEqual(
            try readable.migration.buildsMissingMaps(readable.launch(buildID: readable.newBuild.id, profileID: readable.oldProfile.id)),
            [], "a save the new Build can read needs no maps"
        )
    }

    // MARK: Ready to finish

    func testAPendingProfileIsReadyOnceTheNewBuildHasSaved() throws {
        let h = try Harness.make()
        defer { h.cleanUp() }
        let context = try h.migration.begin(h.launch(buildID: h.newBuild.id, profileID: h.oldProfile.id)).context
        XCTAssertFalse(try h.migration.isReadyToFinish(profileID: context.saveProfileID))
        try h.saves.replacePersistentSaveData(h.donorSave, profileID: context.saveProfileID, writtenByBuildID: h.newBuild.id)
        XCTAssertTrue(try h.migration.isReadyToFinish(profileID: context.saveProfileID))
        XCTAssertFalse(try h.migration.isReadyToFinish(profileID: h.oldProfile.id), "a profile that isn't pending is never ready")
    }

    // MARK: Finish

    func testFinishWaitsUntilTheNewBuildHasSaved() throws {
        let h = try Harness.make()
        defer { h.cleanUp() }
        let context = try h.migration.begin(h.launch(buildID: h.newBuild.id, profileID: h.oldProfile.id)).context

        XCTAssertEqual(try h.migration.finish(profileID: context.saveProfileID), .waitingForFirstSave)
        XCTAssertEqual(try h.profiles.fetchSaveProfile(id: context.saveProfileID)?.pendingMigrationFromProfileID, h.oldProfile.id)
    }

    func testFinishMovesVariablesByNameIntoTheNewBuildsOwnSave() throws {
        let h = try Harness.make()
        defer { h.cleanUp() }
        let context = try h.migration.begin(h.launch(buildID: h.newBuild.id, profileID: h.oldProfile.id)).context
        try h.saves.replacePersistentSaveData(h.donorSave, profileID: context.saveProfileID, writtenByBuildID: h.newBuild.id)

        guard case .migrated(let report) = try h.migration.finish(profileID: context.saveProfileID) else {
            return XCTFail("expected a migration")
        }

        let saved = try h.readSave(of: context.saveProfileID)
        XCTAssertEqual(h.word(saved, index: 1), 10, "coins moved to the new Build's index for them")
        XCTAssertEqual(h.word(saved, index: 2), 20)
        XCTAssertEqual(h.word(saved, index: 0), 1, "a variable only the new Build has keeps its own value")
        XCTAssertEqual(saved[0x1000], 0x22, "runtime state, and so where play resumes, is the new Build's")
        XCTAssertEqual(report.sourceSignature, oldSignature)
        XCTAssertEqual(report.destinationSignature, newSignature)
        XCTAssertEqual(report.droppedNames, ["VAR_GONE"])
        let profile = try XCTUnwrap(try h.profiles.fetchSaveProfile(id: context.saveProfileID))
        XCTAssertNil(profile.pendingMigrationFromProfileID)
        XCTAssertEqual(profile.saveWrittenByBuildID, h.newBuild.id)
        XCTAssertEqual(try h.readSave(of: h.oldProfile.id), h.oldSave, "the original save is never changed")
    }

    func testFinishDoesNothingForAProfileThatIsNotPending() throws {
        let h = try Harness.make()
        defer { h.cleanUp() }
        XCTAssertNil(try h.migration.finish(profileID: h.oldProfile.id))
    }

    func testFinishKeepsTheNewBuildsSaveAndClearsThePendingMarkerWhenTheLayoutsDiffer() throws {
        let h = try Harness.make(donorBlobLength: 5325)
        defer { h.cleanUp() }
        let context = try h.migration.begin(h.launch(buildID: h.newBuild.id, profileID: h.oldProfile.id)).context
        try h.saves.replacePersistentSaveData(h.donorSave, profileID: context.saveProfileID, writtenByBuildID: h.newBuild.id)

        XCTAssertEqual(try h.migration.finish(profileID: context.saveProfileID), .unavailable(.layoutMismatch))

        XCTAssertEqual(try h.readSave(of: context.saveProfileID), h.donorSave)
        XCTAssertNil(try h.profiles.fetchSaveProfile(id: context.saveProfileID)?.pendingMigrationFromProfileID)
    }

    func testFinishNeverCarriesVariablesIntoAnotherGamesProfile() throws {
        let h = try Harness.make()
        defer { h.cleanUp() }
        var pending = SaveProfile(
            id: UUID(), gameID: UUID(), displayName: "Elsewhere",
            pendingMigrationFromProfileID: h.oldProfile.id, createdAt: Harness.now, modifiedAt: Harness.now
        )
        try h.profiles.insertSaveProfile(pending)
        pending = try h.saves.replacePersistentSaveData(h.donorSave, profileID: pending.id, writtenByBuildID: h.newBuild.id)
        try h.choose(pending.id, for: h.newBuild)

        XCTAssertEqual(try h.migration.finish(profileID: pending.id), .unavailable(.sourceUnavailable))
        XCTAssertEqual(try h.readSave(of: pending.id), h.donorSave)
    }

    func testASaveFromABuildTheMigrationWasntStartedForIsLeftAsItIs() throws {
        let h = try Harness.make()
        defer { h.cleanUp() }
        var pending = SaveProfile(
            id: UUID(), gameID: h.game.id, displayName: "Pending",
            pendingMigrationFromProfileID: h.oldProfile.id, createdAt: Harness.now, modifiedAt: Harness.now
        )
        try h.profiles.insertSaveProfile(pending)
        try h.choose(pending.id, for: h.newBuild)
        pending = try h.saves.replacePersistentSaveData(h.oldSave, profileID: pending.id, writtenByBuildID: h.oldBuild.id)

        XCTAssertEqual(try h.migration.finish(profileID: pending.id), .unavailable(.savedByAnotherBuild(buildID: h.oldBuild.id)))
        XCTAssertEqual(try h.readSave(of: pending.id), h.oldSave)
        let finished = try XCTUnwrap(try h.profiles.fetchSaveProfile(id: pending.id))
        XCTAssertNil(finished.pendingMigrationFromProfileID)
        XCTAssertNil(finished.migratedFromProfileID)
    }

    func testFinishReportsAMissingMapWithoutChangingTheSave() throws {
        let h = try Harness.make(attachOldMap: false)
        defer { h.cleanUp() }
        var pending = SaveProfile(
            id: UUID(), gameID: h.game.id, displayName: "Pending",
            pendingMigrationFromProfileID: h.oldProfile.id, createdAt: Harness.now, modifiedAt: Harness.now
        )
        try h.profiles.insertSaveProfile(pending)
        pending = try h.saves.replacePersistentSaveData(h.donorSave, profileID: pending.id, writtenByBuildID: h.newBuild.id)
        try h.choose(pending.id, for: h.newBuild)

        XCTAssertEqual(try h.migration.finish(profileID: pending.id), .unavailable(.missingVariableMap(buildID: h.oldBuild.id)))
        XCTAssertEqual(try h.readSave(of: pending.id), h.donorSave)
        XCTAssertNil(try h.profiles.fetchSaveProfile(id: pending.id)?.pendingMigrationFromProfileID)
    }
}

// MARK: - Fixtures

private struct Harness {
    static let now = Date(timeIntervalSince1970: 1_700_000_000)

    let game: Game
    let oldBuild: Build
    let newBuild: Build
    let oldProfile: SaveProfile
    let oldSave: Data
    let donorSave: Data
    let profiles: InMemorySaveProfileRepository
    let builds: InMemoryBuildRepository
    let games: InMemoryGameRepository
    let store: ManagedFileStore
    let saves: PersistentSaveService
    let migration: MigrateGBStudioSave

    /// What starting a migration does: the new Build plays the pending profile by default.
    func choose(_ profileID: UUID, for build: Build) throws {
        var chosen = try XCTUnwrap(try builds.fetchBuild(id: build.id))
        chosen.preferredSaveProfileID = profileID
        try builds.updateBuildMetadata(chosen)
    }

    func launch(buildID: UUID, profileID: UUID) -> LaunchContext {
        LaunchContext(gameID: game.id, buildID: buildID, saveProfileID: profileID)
    }

    func readSave(of profileID: UUID) throws -> Data {
        let profile = try XCTUnwrap(try profiles.fetchSaveProfile(id: profileID))
        return try XCTUnwrap(try saves.loadPersistentSave(for: profile))
    }

    func word(_ data: Data, index: Int) -> UInt16 {
        UInt16(data[4 + index * 2]) | UInt16(data[5 + index * 2]) << 8
    }

    func cleanUp() { try? FileManager.default.removeItem(at: store.rootURL) }

    private struct Images: BuildImageResolving {
        let images: [UUID: Data]
        func resolveImageURL(buildID: UUID) throws -> URL { throw CocoaError(.fileNoSuchFile) }
        func readImage(buildID: UUID) throws -> Data {
            guard let image = images[buildID] else { throw CocoaError(.fileNoSuchFile) }
            return image
        }
    }

    /// A ROM that holds the new build's signature, and the new build's variable names, for a game that
    /// isn't in the library as a Build.
    static func newROMImage(signature: UInt32 = 0xFBAF_DB18) -> Data {
        var data = Data(repeating: 0xA5, count: 1024)
        for offset in 0..<4 { data[0x100 + offset] = UInt8((signature >> UInt32(8 * offset)) & 0xFF) }
        return data
    }
    static let newGlobals = Data("VAR_NEW = 0\nVAR_COINS = 1\nVAR_HAS_KEY = 2\nVAR_ADDED = 3\n".utf8)

    static func donor() -> Data {
        var data = Data(repeating: 0x22, count: GBStudioSaveMigration.saveSize)
        for offset in 0..<4 { data[offset] = UInt8((0xFBAF_DB18 >> UInt32(8 * offset)) & 0xFF) }
        for (index, value) in [0: 1, 1: 2, 2: 3, 3: 4] {
            data[4 + index * 2] = UInt8(value)
            data[5 + index * 2] = 0
        }
        return data
    }

    static func make(
        attachOldMap: Bool = true, attachNewMap: Bool = true, donorBlobLength: Int? = nil,
        newROMHoldsOldSignature: Bool = false, oldSaveHasRecordedWriter: Bool = true,
        bootSave: (@Sendable (UUID, GameSystem) throws -> Data?)? = nil
    ) throws -> Harness {
        let oldSignature: UInt32 = 0x1CB3_5DF7
        let newSignature: UInt32 = 0xFBAF_DB18
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("emulatorkit-migration-tests-\(UUID().uuidString)", isDirectory: true)
        let store = try ManagedFileStore(rootURL: root)
        let assets = InMemoryAssetRepository()
        let maps = InMemoryBuildVariableMapRepository()

        let game = Game(id: UUID(), primaryTitle: "Story", systemFamily: "gameboy", createdAt: now, modifiedAt: now)
        func build(_ name: String) -> Build {
            Build(
                id: UUID(), gameID: game.id, system: .gameBoyColor, displayName: name, imageAssetID: UUID(),
                imageSHA256: String(repeating: "0", count: 64), sourceKind: .importedImage, isBase: false,
                createdAt: now, modifiedAt: now
            )
        }
        let oldBuild = build("Old")
        let newBuild = build("New")

        func save(signature: UInt32, values: [Int: UInt16], runtime: UInt8, blobLength: Int? = nil) -> Data {
            var data = Data(repeating: 0xFF, count: GBStudioSaveMigration.saveSize)
            for offset in 0..<4 { data[offset] = UInt8((signature >> UInt32(8 * offset)) & 0xFF) }
            for offset in 4..<GBStudioSaveMigration.bankSize { data[offset] = runtime }
            var base = 4
            if let blobLength {
                data[4] = UInt8(blobLength & 0xFF)
                data[5] = UInt8(blobLength >> 8)
                for offset in 6..<(9 + GBStudioSaveMigration.bankSize / 8) { data[offset] = 0 }
                // The three bytes the 4.3 engine writes before the variables.
                data[6] = 0x00; data[7] = 0x0E; data[8] = 0x00
                base = 9
            }
            for (index, value) in values {
                data[base + index * 2] = UInt8(value & 0xFF)
                data[base + 1 + index * 2] = UInt8(value >> 8)
            }
            return data
        }
        func rom(signature: UInt32) -> Data {
            var data = Data(repeating: 0xA5, count: 1024)
            for offset in 0..<4 { data[0x100 + offset] = UInt8((signature >> UInt32(8 * offset)) & 0xFF) }
            return data
        }
        func attach(_ text: String, to build: Build) throws {
            let data = Data(text.utf8)
            let sha = store.hashData(data)
            let url = try store.variableMapURL(sha256: sha, extension: "i")
            try store.writeDataAtomically(data, to: url)
            let asset = ManagedAsset(
                id: UUID(), kind: .variableMap, storageClass: .source, contentSHA256: sha,
                byteLength: Int64(data.count), relativePath: try store.managedRelativePath(for: url),
                originalFilename: "game_globals.i", integrityStatus: .verified, createdAt: now
            )
            try assets.insertAsset(asset)
            try maps.insertVariableMap(BuildVariableMap(
                id: UUID(), buildID: build.id, assetID: asset.id, format: .gbStudioGlobals, source: .userImport,
                originalFilename: "game_globals.i", attachedAt: now
            ))
        }
        if attachOldMap { try attach("VAR_COINS = 0\nVAR_HAS_KEY = 1\nVAR_GONE = 2\n", to: oldBuild) }
        if attachNewMap { try attach("VAR_NEW = 0\nVAR_COINS = 1\nVAR_HAS_KEY = 2\nVAR_ADDED = 3\n", to: newBuild) }

        let oldSave = save(signature: oldSignature, values: [0: 10, 1: 20, 2: 30], runtime: 0x11)
        let donorSave = save(signature: newSignature, values: [0: 1, 1: 2, 2: 3, 3: 4], runtime: 0x22, blobLength: donorBlobLength)

        let profiles = InMemorySaveProfileRepository()
        let saves = PersistentSaveService(profiles: profiles, assets: assets, assetStore: store)
        var oldProfile = SaveProfile(id: UUID(), gameID: game.id, displayName: "Main", createdAt: now, modifiedAt: now)
        try profiles.insertSaveProfile(oldProfile)
        oldProfile = try saves.replacePersistentSaveData(
            oldSave, profileID: oldProfile.id, writtenByBuildID: oldSaveHasRecordedWriter ? oldBuild.id : nil
        )

        let builds = InMemoryBuildRepository([oldBuild, newBuild])
        let games = InMemoryGameRepository([game])
        let migration = MigrateGBStudioSave(
            builds: builds, games: games, profiles: profiles, maps: maps, assets: assets, assetStore: store,
            images: Images(images: [
                oldBuild.id: rom(signature: oldSignature),
                newBuild.id: rom(signature: newROMHoldsOldSignature ? oldSignature : newSignature),
            ]),
            saves: saves, bootSave: bootSave, now: { now }
        )
        return Harness(
            game: game, oldBuild: oldBuild, newBuild: newBuild, oldProfile: oldProfile, oldSave: oldSave,
            donorSave: donorSave, profiles: profiles, builds: builds, games: games, store: store, saves: saves, migration: migration
        )
    }
}

final class GBStudioMigrationSummaryTests: XCTestCase {
    private func report(slots: [Int], dropped: [String] = [], added: [String] = [], checkpoint: Bool = false) -> GBStudioSaveMigrationReport {
        GBStudioSaveMigrationReport(
            sourceSignature: 1, destinationSignature: 2,
            slots: slots.enumerated().map { .init(bank: $0.offset, migratedVariables: $0.element, skippedOutOfRange: 0, conflicting: 0) },
            orphanedSourceBanks: [], droppedNames: dropped, addedNames: added, carriedCheckpoint: checkpoint
        )
    }

    func testACarriedSaveSaysHowMuchMovedAndWherePlayResumes() {
        let summary = GBStudioMigrationOutcome.migrated(report(slots: [691, 100], dropped: ["VAR_A", "VAR_B"])).summary
        XCTAssertEqual(summary.title, "Progress Carried Over")
        XCTAssertTrue(summary.message.contains("691"), "counts the main slot's variables")
        XCTAssertTrue(summary.message.contains("2 variables"), "names how many had no match")
        XCTAssertTrue(summary.message.contains("place you were standing wasn't kept"))
        XCTAssertTrue(summary.message.contains("original save is unchanged"))
    }

    func testAGameThatKeepsACheckpointSaysItShouldPutThePlayerBack() {
        let summary = GBStudioMigrationOutcome.migrated(report(slots: [691], checkpoint: true)).summary
        XCTAssertTrue(summary.message.contains("put you back where you left off"))
        XCTAssertFalse(summary.message.contains("wasn't kept"))
    }

    func testAWaitingMigrationTellsThePlayerHowToFinishIt() {
        let summary = GBStudioMigrationOutcome.waitingForFirstSave.summary
        XCTAssertEqual(summary.title, "Waiting for This Build to Save")
        XCTAssertTrue(summary.message.contains("until the game saves"))
    }

    func testAPendingProfileIsNotAMigrationSource() throws {
        let h = try Harness.make(bootSave: { _, _ in Harness.donor() })
        defer { h.cleanUp() }
        var pending = h.oldProfile
        pending.pendingMigrationFromProfileID = UUID()
        XCTAssertEqual(try h.migration.targets(for: pending), [])
        XCTAssertFalse(try h.migration.isMigrationCandidate(pending))
        XCTAssertTrue(try h.migration.isMigrationCandidate(h.oldProfile))
    }

    func testAGameWithNoGlobalsMapOffersNoMigration() throws {
        let h = try Harness.make(attachOldMap: false, attachNewMap: false)
        defer { h.cleanUp() }
        XCTAssertFalse(try h.migration.isMigrationCandidate(h.oldProfile))
    }

    func testAnUnreadableSourceDoesNotClaimTheOriginalIsUnchanged() {
        let message = GBStudioMigrationOutcome.unavailable(.sourceUnavailable).summary.message
        XCTAssertFalse(message.contains("unchanged"), message)
    }

    func testASlotLeftBehindIsNamedInTheSummary() {
        let report = GBStudioSaveMigrationReport(
            sourceSignature: 1, destinationSignature: 2,
            slots: [.init(bank: 0, migratedVariables: 3, skippedOutOfRange: 0, conflicting: 0)],
            orphanedSourceBanks: [1, 2], droppedNames: [], addedNames: []
        )
        let message = GBStudioMigrationOutcome.migrated(report).summary.message
        XCTAssertTrue(message.contains("Save slot 2, 3"), message)
    }

    func testNoCommonSlotSaysWhichSlotsToSave() {
        let message = GBStudioMigrationOutcome.unavailable(.cannotMigrate(.noCommonSlots)).summary.message
        XCTAssertTrue(message.contains("slot"), message)
    }

    func testAnAlreadyMigratedSaveSaysSoAndWhichCopyPlays() {
        let summary = GBStudioMigrationOutcome.alreadyMigrated.summary
        XCTAssertEqual(summary.title, "Already Carried Over")
        XCTAssertTrue(summary.message.contains("plays"))
    }

    func testEachRefusalSaysWhyNothingMoved() {
        let reasons: [GBStudioMigrationOutcome.Reason] = [
            .layoutMismatch, .sourceUnavailable, .missingVariableMap(buildID: UUID()), .cannotMigrate(.noSourceSlots),
            .cannotMigrate(.noCommonSlots),
        ]
        for reason in reasons {
            let summary = GBStudioMigrationOutcome.unavailable(reason).summary
            XCTAssertEqual(summary.title, "Couldn’t Carry Progress Over")
            // An unreadable source may be what's gone, so that refusal doesn't call it unchanged.
            XCTAssertEqual(summary.message.contains("original save is unchanged"), reason != .sourceUnavailable, "\(reason)")
        }
        XCTAssertTrue(GBStudioMigrationOutcome.unavailable(.layoutMismatch).summary.message.contains("different"))
    }
}

private final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    func increment() { lock.lock(); count += 1; lock.unlock() }
    var value: Int { lock.lock(); defer { lock.unlock() }; return count }
}
