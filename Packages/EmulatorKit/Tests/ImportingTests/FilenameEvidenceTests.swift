import EmulatorDomain
@testable import Importing
import XCTest

final class FilenameEvidenceTests: XCTestCase {
    func testConflictingGroupsKeepBothOccurrencesAndIndependentEvidence() {
        let name = "Orbit [v2.0] (USA) (v1.0).gb"
        let result = FilenameMetadataParser.parse(filename: name)
        XCTAssertNil(result.buildMetadata.versionString)
        XCTAssertEqual(result.unknownGroups, ["v2.0", "v1.0"])
        XCTAssertEqual(result.normalizedFilename, name)
        XCTAssertEqual(result.confidence, .low)
        XCTAssertEqual(result.confidence(for: .region), .high)
        XCTAssertNil(FilenameMetadataParser.parse(filename: "Orbit (Japan) (USA).gb").buildMetadata.region)
        XCTAssertEqual(FilenameMetadataParser.parse(filename: "Orbit (USA) (USA).gb").buildMetadata.region, "USA")
    }

    func testBuildVersionIsIndependentOfLayeredCredits() throws {
        let credits = "[Hack by Jane v1.2] [Colors by Jean v1.3]"
        let original = FilenameMetadataParser.parse(filename: "Orbit \(credits).gb")
        var edited = original.buildMetadata
        edited.versionString = "1.3"
        let name = try XCTUnwrap(original.filenamePreservingLayeredCredits(
            fileExtension: "gb", title: "Orbit", metadata: edited))
        XCTAssertEqual(name, "Orbit (v1.3) \(credits).gb")
        for filename in [name, "Orbit \(credits) (v1.3).gb"] {
            let parsed = FilenameMetadataParser.parse(filename: filename)
            XCTAssertEqual(parsed.buildMetadata.versionString, "1.3")
            XCTAssertEqual(parsed.confidence(for: .versionString), .high)
            var changed = parsed.buildMetadata
            changed.region = "Japan"
            XCTAssertEqual(parsed.filenamePreservingLayeredCredits(
                fileExtension: "gb", title: "Orbit", metadata: changed), "Orbit (Japan) (v1.3) \(credits).gb")
        }
        let conflict = FilenameMetadataParser.parse(filename: "Orbit (v2) (v3) \(credits).gb")
        XCTAssertNil(conflict.buildMetadata.versionString)
    }

    func testTitleSuffixIsSeparateFromLayerVersions() {
        let credits = "[Hack by Jane v1.2] [Colors by Jean v1.3]"
        let name = "Orbit v2 \(credits).gb"
        let parsed = FilenameMetadataParser.parse(filename: name)
        XCTAssertEqual(parsed.buildMetadata.versionString, "2")
        XCTAssertEqual(parsed.confidence(for: .versionString), .high)
        var changed = parsed.buildMetadata
        changed.region = "Japan"
        XCTAssertEqual(parsed.filenamePreservingLayeredCredits(
            fileExtension: "gb", title: "Orbit", metadata: changed), "Orbit (Japan) (v2) \(credits).gb")
        XCTAssertNil(FilenameMetadataParser.parse(filename: "Orbit v2 (v3) (v4) \(credits).gb").buildMetadata.versionString)
    }

    func testEditingALayeredHackTitleLeavesTheBuildVersionOutsideItsCredit() throws {
        let credits = "[Hack by Jane v1.2] [Colors by Jean v1.3]"
        let parsed = FilenameMetadataParser.parse(filename: "Orbit (v2) \(credits).gb")
        var edited = parsed.buildMetadata
        edited.hackTitle = "Edited"
        for version in ["2", "4"] {
            edited.versionString = version
            let name = try XCTUnwrap(parsed.filenamePreservingLayeredCredits(
                fileExtension: "gb", title: "Orbit", metadata: edited))
            XCTAssertEqual(name, "Orbit (v\(version)) [Hack - Edited] \(credits).gb")
            let reopened = FilenameMetadataParser.parse(filename: name)
            XCTAssertEqual(reopened.buildMetadata.versionString, version)
            XCTAssertEqual(reopened.buildMetadata, edited)
        }
    }

    func testOpenPatchPreservesBothCreditsAndSeparateVersion() {
        let name = "Orbit (v2) [Hack by Jane v1.2] [Colors by Jean v1.3].ips"
        let parsed = FilenameMetadataParser.parse(filename: name)
        let metadata = BuildNaming.patchMetadata(for: parsed)
        XCTAssertEqual(BuildNaming.patchFilename(
            for: parsed, metadata: metadata, fileExtension: "ips", fallbackTitle: "Orbit"), name)
        var edited = metadata
        edited.versionString = "4"
        XCTAssertEqual(BuildNaming.patchFilename(
            for: parsed, metadata: edited, fileExtension: "ips", fallbackTitle: "Orbit"),
            "Orbit (v4) [Hack by Jane v1.2] [Colors by Jean v1.3].ips")
    }

    func testOpenPatchKeepsUnknownGroupsInOrderAfterReview() {
        let groups = "[Hack by Jane v1.2] [Readme] [Colors by Jean v1.3] [Readme]"
        let parsed = FilenameMetadataParser.parse(filename: "Orbit (v2) \(groups).ips")
        var edited = BuildNaming.patchMetadata(for: parsed)
        edited.region = "Japan"
        XCTAssertEqual(BuildNaming.patchFilename(
            for: parsed, metadata: edited, fileExtension: "ips", fallbackTitle: "Orbit"),
            "Orbit (Japan) (v2) \(groups).ips")
    }

    func testLayeredTranslationEditsSurviveReopening() throws {
        let credits = "[T+Eng1.2_Jane] [Colors by Jean v1.3]"
        let parsed = FilenameMetadataParser.parse(filename: "Orbit (v2) \(credits).gb")
        for language in ["Vietnamese", "Fre"] {
            var edited = parsed.buildMetadata
            edited.translation = language
            let filename = try XCTUnwrap(parsed.filenamePreservingLayeredCredits(
                fileExtension: "gb", title: "Orbit", metadata: edited))
            XCTAssertTrue(filename.hasSuffix("\(credits).gb"))
            let reopened = FilenameMetadataParser.parse(filename: filename)
            XCTAssertEqual(reopened.buildMetadata, edited)
            XCTAssertEqual(reopened.buildMetadata.versionString, "2")
            var changed = reopened.buildMetadata
            changed.region = "Japan"
            let second = try XCTUnwrap(reopened.filenamePreservingLayeredCredits(
                fileExtension: "gb", title: "Orbit", metadata: changed))
            XCTAssertEqual(FilenameMetadataParser.parse(filename: second).buildMetadata.translation, language)
        }
    }

    func testReopeningLayeredPatchKeepsBaseTitleAndAllReviewedFields() {
        for first in ["Hack by Jane v1.2", "Space by Jane v1.2", "T+Eng1.2_Jane"] {
            let groups = "[\(first)] [Readme] [Colors by Jean v1.3] [Readme]"
            let original = "Orbit (v2) \(groups).ips"
            var parsed = FilenameMetadataParser.parse(filename: original)
            var fields = BuildNaming.patchMetadata(for: parsed)
            let notes = parsed.unknownGroups
            XCTAssertEqual(BuildNaming.patchFilename(
                for: parsed, metadata: fields, fileExtension: "ips", fallbackTitle: "Orbit"), original)
            fields.author = "Alex"
            fields.hackTitle = "Edited"
            fields.translation = "Vietnamese"
            for region in ["Japan", "USA"] {
                fields.region = region
                let name = BuildNaming.patchFilename(
                    for: parsed, metadata: fields, fileExtension: "ips", fallbackTitle: "Orbit")
                XCTAssertTrue(name.hasSuffix("\(groups).ips"))
                parsed = FilenameMetadataParser.parse(filename: name)
                XCTAssertEqual(parsed.buildMetadata, fields)
                XCTAssertEqual(parsed.unknownGroups, notes)
            }
        }
    }

    func testReviewedAuthorOverridesTheFirstLayerOnlyForStructuredMetadata() {
        let groups = "[Hack by Jane v1.2] [Colors by Jean v1.3]"
        let parsed = FilenameMetadataParser.parse(filename: "Orbit (v2) \(groups).ips")
        var edited = BuildNaming.patchMetadata(for: parsed)
        edited.hackTitle = "Edited"
        edited.author = "Alex"
        let name = BuildNaming.patchFilename(
            for: parsed, metadata: edited, fileExtension: "ips", fallbackTitle: "Orbit")
        XCTAssertTrue(name.hasSuffix("\(groups).ips"))
        let reopened = FilenameMetadataParser.parse(filename: name)
        XCTAssertEqual(reopened.buildMetadata, edited)
        XCTAssertEqual(reopened.confidence(for: .author), .high)
        XCTAssertEqual(parsed.buildMetadata.author, "Jane")
    }

    func testSeparateCreditsNeverSupplyEachOthersFields() {
        let name = "Orbit [Hack by Jane v1.2] [Colors by Jean v1.3].gb"
        let result = FilenameMetadataParser.parse(filename: name)
        XCTAssertEqual(result.buildMetadata.author, "Jane")
        XCTAssertNil(result.buildMetadata.versionString)
        XCTAssertEqual(result.buildMetadata.hackTitle, "Orbit")
        XCTAssertEqual(result.confidence(for: .author), .low)
        XCTAssertEqual(result.unknownGroups, ["Hack by Jane v1.2", "Colors by Jean v1.3"])
        XCTAssertEqual(result.suggestedBuildName, "Hack")
        XCTAssertEqual(result.confidence(for: .versionString), .low)
        XCTAssertEqual(FilenameMetadataParser.maintenanceVersion(filename: name)?.0, "1.2")
        XCTAssertEqual(result.normalizedFilename, name)
        let plain = FilenameMetadataParser.parse(filename: "Orbit [by Jane v1.2].gb")
        XCTAssertEqual(plain.suggestedTitle, "Orbit")
        XCTAssertEqual(plain.buildMetadata, BuildImportMetadata(versionString: "1.2", author: "Jane"))
    }

    func testLayerVersionsThatAgreeCanStillNameTheBuild() {
        let name = "Orbit [Hack by Jane v1.2] [Colors by Jean v1.2].gb"
        let result = FilenameMetadataParser.parse(filename: name)
        XCTAssertEqual(result.buildMetadata.versionString, "1.2")
        XCTAssertEqual(result.filenamePreservingLayeredCredits(
            fileExtension: "gb", title: "Orbit", metadata: result.buildMetadata), name)
    }

    func testExportKeepsOriginalCreditSpellingAfterReviewEdits() {
        let name = "Orbit [Hack_by_Jane_v1_2] (Color patch by Jean v1.3).gb"
        let result = FilenameMetadataParser.parse(filename: name)
        XCTAssertNil(result.buildMetadata.versionString)
        var edited = result.buildMetadata
        edited.versionString = "1.3"
        XCTAssertEqual(result.filenamePreservingLayeredCredits(
            fileExtension: "gb", title: "Orbit", metadata: edited),
            "Orbit (v1.3) [Hack_by_Jane_v1_2] (Color patch by Jean v1.3).gb")
    }

    func testBalancedGroupsAndMalformedBoundaries() {
        let nested = FilenameMetadataParser.parse(filename: "Orbit [Colors (Rev 2) by Jane v1.2].gb")
        XCTAssertEqual(nested.buildMetadata.hackTitle, "Colors (Rev 2)")
        XCTAssertNil(nested.buildMetadata.revision)
        XCTAssertEqual(nested.unknownGroups, [])
        let partial = FilenameMetadataParser.parse(filename: "Orbit (Japan) [broken.gb")
        XCTAssertEqual(partial.buildMetadata.region, "Japan")
        XCTAssertEqual(partial.unknownGroups, ["[broken"])
        XCTAssertEqual(partial.normalizedFilename, "Orbit (Japan) [broken.gb")
        for name in ["Orbit [Broken.gb", "Orbit (Test].gb", "Orbit (Trial v1.2).gb"] {
            let result = FilenameMetadataParser.parse(filename: name)
            XCTAssertEqual(result.normalizedFilename, name)
            XCTAssertEqual(result.releaseKind, .standard)
            XCTAssertFalse(result.unknownGroups.isEmpty)
        }
    }

    func testDatesAndJoinedSemver() {
        for date in ["2025-02-29", "2024-04-31", "19000229"] {
            let result = FilenameMetadataParser.parse(filename: "Orbit (\(date)).gb")
            XCTAssertNil(result.buildMetadata.versionString)
            XCTAssertEqual(result.unknownGroups, [date])
        }
        XCTAssertEqual(FilenameMetadataParser.parse(filename: "Orbit (2000-02-29).gb").buildMetadata.versionString, "2000.02.29")
        XCTAssertEqual(FilenameMetadataParser.parse(filename: "Orbit_v1.2.3-beta.2+dev42.gb").buildMetadata.versionString, "1.2.3-beta.2+dev42")
    }

    func testVersionNotesSurviveRendering() {
        for name in ["Orbit [v1.2.3 PR 4 test].gb", "Orbit v1.0 - Track Name.gb", "Orbit [nightly 2024-03-01].gb",
                     "Orbit [T-En by Jane v1.2 + corrections].gb", "Orbit [v1.2] [literal] [literal].gb", "Orbit %2520.gb"] {
            let result = FilenameMetadataParser.parse(filename: name)
            let again = FilenameMetadataParser.parse(filename: result.normalizedFilename)
            XCTAssertEqual(result.buildMetadata, again.buildMetadata, name)
            XCTAssertEqual(result.normalizedFilename, again.normalizedFilename, name)
            XCTAssertEqual(result.unknownGroups, again.unknownGroups, name)
        }
    }
}
