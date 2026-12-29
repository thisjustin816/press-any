import Foundation
import XCTest
@testable import Importing

final class FilenameMetadataParserTests: XCTestCase {
    func testDatesNameTheBuildInHyphenatedNamesAndNoIntroGroups() {
        for filename in ["brainrot-port-2026-10-14.gb", "brainrot_port_20261014.gb", "BrainrotPort-2026-10-14.gb",
                         "Brainrot Port - 2026-10-14.gb", "Brainrot Port (2026-10-14).gb"] {
            let parsed = FilenameMetadataParser.parse(filename: filename)
            XCTAssertEqual(parsed.suggestedTitle, "Brainrot Port", filename)
            XCTAssertEqual(parsed.suggestedBuildName, "2026-10-14", filename)
            XCTAssertEqual(parsed.unknownGroups, [], filename)
            XCTAssertEqual(parsed.normalizedFilename, "Brainrot Port (2026-10-14).gb", filename)
        }
        XCTAssertEqual(FilenameMetadataParser.parse(filename: "My Game - Beta 2.gb").suggestedTitle, "My Game")

        let beta = FilenameMetadataParser.parse(filename: "Mario Golf (USA) (Beta) (2000-02-21).gbc")
        XCTAssertEqual(beta.buildMetadata.versionString, "2000.02.21")
        XCTAssertEqual(beta.buildMetadata.status, "Beta")
        XCTAssertEqual(beta.normalizedFilename, "Mario Golf (USA) (Beta) (2000-02-21).gbc", "No-Intro's order, read back the same")
        XCTAssertEqual(FilenameMetadataParser.parse(filename: beta.normalizedFilename).buildMetadata, beta.buildMetadata)
    }

    func testExportedHackNamesReadBackAsTheSameHack() {
        let titleless = FilenameMetadataParser.parse(
            filename: "Pokemon - Crystal Version (USA, Europe) (Rev 1) [Hack by Jane v1.3].gbc"
        )
        XCTAssertEqual(titleless.suggestedTitle, "Pokemon - Crystal Version", "the dump's own \" - \" stays in its name")
        XCTAssertEqual(titleless.buildMetadata.baseTitle, "Pokemon - Crystal Version")
        XCTAssertEqual(titleless.buildMetadata.author, "Jane")
        XCTAssertEqual(titleless.buildMetadata.versionString, "1.3")

        for metadata in [
            BuildImportMetadata(versionString: "1.0", baseTitle: "Base Game", hackTitle: "Nueva"),
            BuildImportMetadata(versionString: "1.3", baseTitle: "Base Game", hackTitle: "Base Game"),
            BuildImportMetadata(versionString: "1.0", baseTitle: "Base Game", author: "Jane", translation: "Vietnamese"),
            BuildImportMetadata(versionString: "1.0-beta.2", baseTitle: "Base Game", author: "Jane", translation: "En"),
        ] {
            let name = FilenameMetadataParser.canonicalFilename(fileExtension: "gb", title: "Base Game", metadata: metadata, unknownGroups: [])
            let parsed = FilenameMetadataParser.parse(filename: name)
            XCTAssertEqual(parsed.releaseKind, .romHack, name)
            XCTAssertEqual(parsed.unknownGroups, [], name)
            XCTAssertEqual(parsed.buildMetadata.hackTitle, metadata.translation == nil ? metadata.hackTitle : "Base Game", name)
            XCTAssertEqual(parsed.buildMetadata.versionString, metadata.versionString, name)
        }
        XCTAssertEqual(
            FilenameMetadataParser.canonicalFilename(fileExtension: "gb", title: "Moon Garden",
                metadata: BuildImportMetadata(hackTitle: "Moon Garden", author: "Jane"), unknownGroups: []),
            "Moon Garden [Hack by Jane].gb", "a hack titled as its base has no title of its own"
        )
    }

    func testCreditsLanguagesAndLookalikesAreNotMistakenForHacks() {
        for filename in ["Deadeus (World) (Music by Izma).gb", "Game [T-Rex Runner].gb"] {
            let parsed = FilenameMetadataParser.parse(filename: filename)
            XCTAssertNotEqual(parsed.releaseKind, .romHack, filename)
            XCTAssertNil(parsed.buildMetadata.translation, filename)
        }
        let reordered = FilenameMetadataParser.parse(filename: "Game [T+Eng v1.0 by Jane].gb")
        XCTAssertEqual(reordered.buildMetadata.translation, "Eng")
        XCTAssertEqual(reordered.buildMetadata.author, "Jane")
        XCTAssertEqual(reordered.buildMetadata.versionString, "1.0")
        let dutch = FilenameMetadataParser.parse(filename: "Moon Garden (Europe) (Nl).gb")
        XCTAssertEqual(dutch.buildMetadata.region, "Europe")
        XCTAssertEqual(dutch.buildMetadata.language, "Nl", "No-Intro's Dutch, not GoodTools' Netherlands")
    }

    func testNoIntroTitlesFoldOnlyLettersThatBecomeASCII() {
        XCTAssertEqual(FilenameMetadataParser.noIntroTitle("Pokémon Café"), "Pokemon Cafe")
        XCTAssertEqual(FilenameMetadataParser.noIntroTitle("ガンバレ ゴエモン"), "ガンバレ ゴエモン", "kana keep their dakuten")
    }

    func testNumberedDevelopmentFlagsPreserveTheirNumbersAndCanonicalStatus() {
        for (flag, status) in [
            ("Alpha 1", "Alpha 1"), ("Beta 2", "Beta 2"), ("Demo 2", "Demo 2"),
            ("Proto 1", "Prototype 1"), ("Prototype 3", "Prototype 3"),
            ("Preview 4", "Preview 4"), ("RC 2", "RC 2"),
            ("Release Candidate 3", "RC 3"), ("Final 1", "Final 1"),
            ("Beta", "Beta"), ("Proto", "Prototype"),
        ] {
            for spelling in [flag, flag.lowercased(), flag.uppercased()] {
                let parsed = FilenameMetadataParser.parse(filename: "Example (\(spelling)).gb")
                XCTAssertEqual(parsed.suggestedTitle, "Example", spelling)
                XCTAssertEqual(parsed.buildMetadata, BuildImportMetadata(status: status), spelling)
                XCTAssertEqual(parsed.suggestedBuildName, status, spelling)
                XCTAssertEqual(
                    parsed.normalizedFilename,
                    "Example (\(status.replacingOccurrences(of: "Prototype", with: "Proto"))).gb",
                    spelling
                )
                XCTAssertEqual(parsed.releaseKind, .development, spelling)
                XCTAssertEqual(parsed.unknownGroups, [], spelling)
            }
        }
    }

    func testOtherNoIntroDevelopmentFlagsBecomeStatuses() {
        for status in ["Sample", "Kiosk", "Debug"] {
            for spelling in [status, status.lowercased(), status.uppercased()] {
                let parsed = FilenameMetadataParser.parse(filename: "Example (\(spelling)).gb")
                XCTAssertEqual(parsed.suggestedTitle, "Example", spelling)
                XCTAssertEqual(parsed.buildMetadata, BuildImportMetadata(status: status), spelling)
                XCTAssertEqual(parsed.suggestedBuildName, status, spelling)
                XCTAssertEqual(parsed.normalizedFilename, "Example (\(status)).gb", spelling)
                XCTAssertEqual(parsed.releaseKind, .development, spelling)
                XCTAssertEqual(parsed.unknownGroups, [], spelling)
            }
        }
    }

    func testAftermarketAndUnlicensedFlagsAreDroppedWithoutChangingReleaseKindOrConfidence() {
        for flags in ["(Aftermarket)", "(Unl)", "(Aftermarket) (Unl)", "(aftermarket) (unl)", "(AFTERMARKET) (UNL)"] {
            let parsed = FilenameMetadataParser.parse(filename: "Example \(flags).gb")
            XCTAssertEqual(parsed.suggestedTitle, "Example", flags)
            XCTAssertEqual(parsed.buildMetadata, BuildImportMetadata(), flags)
            XCTAssertEqual(parsed.suggestedBuildName, "Original", flags)
            XCTAssertEqual(parsed.normalizedFilename, "Example.gb", flags)
            XCTAssertEqual(parsed.releaseKind, .standard, flags)
            XCTAssertEqual(parsed.confidence, .low, flags)
            XCTAssertEqual(parsed.unknownGroups, [], flags)
        }

        let parsed = FilenameMetadataParser.parse(filename: "Moon Garden (World) (v1.1) (Aftermarket) (Unl).gb")
        XCTAssertEqual(parsed.suggestedTitle, "Moon Garden")
        XCTAssertEqual(parsed.buildMetadata, BuildImportMetadata(region: "World", versionString: "1.1"))
        XCTAssertEqual(parsed.suggestedBuildName, "v1.1")
        XCTAssertEqual(parsed.normalizedFilename, "Moon Garden (World) (v1.1).gb")
        XCTAssertEqual(parsed.releaseKind, .development)
        XCTAssertEqual(parsed.confidence, .high)
        XCTAssertEqual(parsed.unknownGroups, [])
    }

    func testFirstNoIntroStatusWinsAndLaterStatusesAreRecognized() {
        let parsed = FilenameMetadataParser.parse(filename: "Pocket Critters (USA) (Beta 2) (Kiosk).gb")
        XCTAssertEqual(parsed.suggestedTitle, "Pocket Critters")
        XCTAssertEqual(parsed.buildMetadata, BuildImportMetadata(region: "USA", status: "Beta 2"))
        XCTAssertEqual(parsed.suggestedBuildName, "Beta 2")
        XCTAssertEqual(parsed.normalizedFilename, "Pocket Critters (USA) (Beta 2).gb")
        XCTAssertEqual(parsed.releaseKind, .development)
        XCTAssertEqual(parsed.unknownGroups, [])
    }

    func testPirateAndVirtualConsoleStayUnknownWithoutChangingReleaseKind() {
        for groups in [["Pirate"], ["Virtual Console"], ["Pirate", "Virtual Console"], ["pirate", "virtual console"]] {
            let flags = groups.map { "(\($0))" }.joined(separator: " ")
            let normalizedFlags = groups.map { "[\($0)]" }.joined(separator: " ")
            let parsed = FilenameMetadataParser.parse(filename: "Example \(flags).gb")
            XCTAssertEqual(parsed.suggestedTitle, "Example", flags)
            XCTAssertEqual(parsed.buildMetadata, BuildImportMetadata(), flags)
            XCTAssertEqual(parsed.suggestedBuildName, "Original", flags)
            XCTAssertEqual(parsed.normalizedFilename, "Example \(normalizedFlags).gb", flags)
            XCTAssertEqual(parsed.releaseKind, .standard, flags)
            XCTAssertEqual(parsed.confidence, .low, flags)
            XCTAssertEqual(parsed.unknownGroups, groups, flags)
        }
    }

    func testRecognizedTagsBecomeSeparateFieldsWithoutLosingOriginalGroups() {
        let parsed = FilenameMetadataParser.parse(filename: "Example (USA, Europe) (En,Fr,De) (Rev A) [v1.10.2] [Unknown].gbc")
        XCTAssertEqual(parsed.suggestedTitle, "Example")
        XCTAssertEqual(parsed.buildMetadata, BuildImportMetadata(region: "USA, Europe", language: "En, Fr, De", revision: "A", versionString: "1.10.2"))
        XCTAssertEqual(parsed.bracketGroups, ["v1.10.2", "Unknown"])
        XCTAssertEqual(parsed.unknownGroups, ["Unknown"])
        XCTAssertEqual(parsed.originalBaseName, "Example (USA, Europe) (En,Fr,De) (Rev A) [v1.10.2] [Unknown]")
        XCTAssertEqual(parsed.suggestedBuildName, "v1.10.2 · Rev A")
        XCTAssertEqual(parsed.normalizedFilename, "Example (USA, Europe) (En,Fr,De) (Rev A) (v1.10.2) [Unknown].gbc")
        XCTAssertEqual(parsed.releaseKind, .development)
        XCTAssertEqual(parsed.confidence, .high)
    }

    func testExplicitHomebrewVersionSuffixDoesNotClutterTheSuggestedTitle() {
        let parsed = FilenameMetadataParser.parse(filename: "Example v1.2.0 (World).gb")
        XCTAssertEqual(parsed.suggestedTitle, "Example")
        XCTAssertEqual(parsed.buildMetadata.versionString, "1.2.0")
        XCTAssertEqual(parsed.buildMetadata.region, "World")
        XCTAssertEqual(parsed.suggestedBuildName, "v1.2.0")
    }

    func testUnknownOrMixedTagsDoNotInventMetadata() {
        let parsed = FilenameMetadataParser.parse(filename: "Example 2 (USA, Unknown) [En,Author] [candidate] [v1.2beta].gb")
        XCTAssertEqual(parsed.suggestedTitle, "Example 2")
        XCTAssertEqual(parsed.buildMetadata, BuildImportMetadata())
        XCTAssertEqual(parsed.unknownGroups, ["USA, Unknown", "En,Author", "candidate", "v1.2beta"])
        XCTAssertEqual(parsed.releaseKind, .standard)
        XCTAssertEqual(parsed.confidence, .low)
    }

    func testExplicitHackConventionProducesLineageAndConciseNames() {
        let parsed = FilenameMetadataParser.parse(
            filename: "Pokemon Red - PureRed [Hack] [by Vortyne] [v4.7.0] [Beta].gb"
        )

        XCTAssertEqual(parsed.suggestedTitle, "PureRed")
        XCTAssertEqual(parsed.suggestedBuildName, "v4.7.0 · Beta")
        XCTAssertEqual(parsed.releaseKind, .romHack)
        XCTAssertEqual(parsed.confidence, .high)
        XCTAssertEqual(parsed.buildMetadata.baseTitle, "Pokemon Red")
        XCTAssertEqual(parsed.buildMetadata.hackTitle, "PureRed")
        XCTAssertEqual(parsed.buildMetadata.author, "Vortyne")
        XCTAssertEqual(parsed.buildMetadata.status, "Beta")
        XCTAssertEqual(parsed.normalizedFilename, "Pokemon Red [PureRed by Vortyne v4.7.0] [Beta].gb")
    }

    func testLabeledHackMetadataAndTranslationNormalizeWithoutInventingUnknownFields() {
        let parsed = FilenameMetadataParser.parse(
            filename: "Crystal Clear [Base: Pokemon Crystal] [Hack: Crystal Clear] [Translation: Spanish] [Author: ShockSlayer] [v2.5.10].GBC"
        )

        XCTAssertEqual(parsed.suggestedTitle, "Crystal Clear")
        XCTAssertEqual(parsed.buildMetadata.baseTitle, "Pokemon Crystal")
        XCTAssertEqual(parsed.buildMetadata.hackTitle, "Crystal Clear")
        XCTAssertEqual(parsed.buildMetadata.translation, "Spanish")
        XCTAssertEqual(parsed.buildMetadata.author, "ShockSlayer")
        // Its Game is titled as the hack, so it's named by that title, without the base's.
        XCTAssertEqual(parsed.normalizedFilename, "Crystal Clear (v2.5.10) [by ShockSlayer] [T+Spa].gbc")
        let again = FilenameMetadataParser.parse(filename: parsed.normalizedFilename)
        XCTAssertEqual(again.suggestedTitle, "Crystal Clear", "the name finds its own Game again")
        XCTAssertEqual(again.buildMetadata.versionString, "2.5.10")
        XCTAssertEqual(again.buildMetadata.author, "ShockSlayer")
        XCTAssertEqual(parsed.unknownGroups, [])
    }

    func testAuthorTagDoesNotTurnAHomebrewVersionIntoAROMHack() {
        let parsed = FilenameMetadataParser.parse(filename: "Tiny Homebrew v1.4 [by Jane].gb")

        XCTAssertEqual(parsed.releaseKind, .development)
        XCTAssertEqual(parsed.buildMetadata.author, "Jane")
        XCTAssertNil(parsed.buildMetadata.baseTitle)
        XCTAssertNil(parsed.buildMetadata.hackTitle)
    }

    func testSquareBracketHackAndTranslationShorthandIsRecognizedConservatively() {
        let parsed = FilenameMetadataParser.parse(
            filename: "Base Game [Hack: Nueva] [h1] [T+Spa] [v1.0].gb"
        )

        XCTAssertEqual(parsed.releaseKind, .romHack)
        XCTAssertEqual(parsed.suggestedTitle, "Nueva")
        XCTAssertEqual(parsed.buildMetadata.baseTitle, "Base Game")
        XCTAssertEqual(parsed.buildMetadata.hackTitle, "Nueva")
        XCTAssertEqual(parsed.buildMetadata.translation, "Spa")
        XCTAssertEqual(parsed.unknownGroups, [])
        XCTAssertEqual(parsed.normalizedFilename, "Base Game [Nueva v1.0] [T+Spa].gb")
    }

    func testPercentEncodedDescriptiveHackNameIsDecodedAndSplitIntoFields() {
        let parsed = FilenameMetadataParser.parse(
            filename: "Bubble%20Bobble%20Part%202%20(USA,%20Europe)%20[Tearing%20fix%20&%20save%20patch%20by%20thisJUSTin816%20v1.1].gb"
        )

        XCTAssertEqual(parsed.releaseKind, .romHack)
        XCTAssertEqual(parsed.suggestedTitle, "Tearing fix & save patch")
        XCTAssertEqual(parsed.suggestedBuildName, "v1.1")
        XCTAssertEqual(parsed.buildMetadata.baseTitle, "Bubble Bobble Part 2")
        XCTAssertEqual(parsed.buildMetadata.hackTitle, "Tearing fix & save patch")
        XCTAssertEqual(parsed.buildMetadata.author, "thisJUSTin816")
        XCTAssertEqual(parsed.buildMetadata.versionString, "1.1")
        XCTAssertEqual(
            parsed.normalizedFilename,
            "Bubble Bobble Part 2 (USA, Europe) [Tearing fix & save patch by thisJUSTin816 v1.1].gb"
        )
    }

    func testAHackReleasedUnderItsOwnNamingKeepsThatNameAndReadsBackTheSame() {
        let filename = "Moon Garden (USA) [Night patch by Jane v0.3].gbc"
        let parsed = FilenameMetadataParser.parse(filename: filename)

        XCTAssertEqual(parsed.normalizedFilename, filename)
        XCTAssertEqual(FilenameMetadataParser.parse(filename: parsed.normalizedFilename).buildMetadata, parsed.buildMetadata)
    }

    func testTranslationsAsReleasedAreReadAndWrittenTheSameWay() {
        let released = FilenameMetadataParser.parse(filename: "Moon Garden (Japan) [T-En by Jane v1.0].gb")
        XCTAssertEqual(released.releaseKind, .romHack)
        XCTAssertEqual(released.buildMetadata.translation, "En")
        XCTAssertEqual(released.buildMetadata.author, "Jane")
        XCTAssertEqual(released.buildMetadata.versionString, "1.0")
        XCTAssertEqual(released.unknownGroups, [])
        XCTAssertEqual(released.normalizedFilename, "Moon Garden (Japan) [T+Eng1.0_Jane].gb")

        let goodTools = FilenameMetadataParser.parse(filename: "Moon Garden (Japan) [T+Eng1.03_Jane Doe].gb")
        XCTAssertEqual(goodTools.buildMetadata.translation, "Eng")
        XCTAssertEqual(goodTools.buildMetadata.author, "Jane Doe")
        XCTAssertEqual(goodTools.buildMetadata.versionString, "1.03")
        XCTAssertEqual(goodTools.unknownGroups, [])
        XCTAssertEqual(goodTools.normalizedFilename, "Moon Garden (Japan) [T+Eng1.03_Jane Doe].gb")
    }

    func testGoodToolsRegionsVersionsAndDumpFlagsAreReadAsNoIntroFields() {
        let parsed = FilenameMetadataParser.parse(filename: "Moon Garden (UE) (V1.1) (M3) [C][!].gbc")
        XCTAssertEqual(parsed.buildMetadata, BuildImportMetadata(region: "USA, Europe", versionString: "1.1"))
        XCTAssertEqual(parsed.unknownGroups, [])
        XCTAssertEqual(parsed.suggestedTitle, "Moon Garden")
        XCTAssertEqual(parsed.normalizedFilename, "Moon Garden (USA, Europe) (v1.1).gbc")

        for (code, region) in [("U", "USA"), ("J", "Japan"), ("E", "Europe"), ("JU", "Japan, USA"), ("JUE", "World"), ("W", "World"), ("G", "Germany")] {
            XCTAssertEqual(FilenameMetadataParser.parse(filename: "Moon Garden (\(code)).gb").buildMetadata.region, region, code)
        }
        for flags in ["[a1]", "[b1]", "[o2]", "[p1]", "[!p]", "[x]", "[S]"] {
            let copy = FilenameMetadataParser.parse(filename: "Moon Garden (U) \(flags).gb")
            XCTAssertEqual(copy.unknownGroups, [], flags)
            XCTAssertEqual(copy.releaseKind, .standard, flags)
        }
        for flags in ["[h1]", "[h1C]", "[hI]", "[hM04]", "[t1]", "[f2]"] {
            let modified = FilenameMetadataParser.parse(filename: "Moon Garden (U) \(flags).gb")
            XCTAssertEqual(modified.unknownGroups, [], flags)
            XCTAssertEqual(modified.releaseKind, .romHack, flags)
        }
    }

    func testAGoodToolsTranslationWithoutAVersionKeepsItsTranslator() {
        let parsed = FilenameMetadataParser.parse(filename: "Moon Garden (J) [T+Spa_Jane].gb")
        XCTAssertEqual(parsed.buildMetadata.translation, "Spa")
        XCTAssertEqual(parsed.buildMetadata.author, "Jane")
        XCTAssertEqual(parsed.normalizedFilename, "Moon Garden (Japan) [T+Spa_Jane].gb")
    }

    func testAHackTitleNeedsNoKeywordWhenItNamesItsAuthor() {
        let filename = "Moon Garden (USA) [Lunar Remix by Jane v2.1].gb"
        let parsed = FilenameMetadataParser.parse(filename: filename)

        XCTAssertEqual(parsed.releaseKind, .romHack)
        XCTAssertEqual(parsed.buildMetadata.hackTitle, "Lunar Remix")
        XCTAssertEqual(parsed.normalizedFilename, filename)
    }

    func testTitlesFollowNoIntro() {
        XCTAssertEqual(FilenameMetadataParser.noIntroTitle("The Moon Garden: Night Tales"), "Moon Garden, The - Night Tales")
        XCTAssertEqual(FilenameMetadataParser.noIntroTitle("A Moon Garden"), "Moon Garden, A")
        XCTAssertEqual(FilenameMetadataParser.noIntroTitle("Pokémon Moon"), "Pokemon Moon")
        XCTAssertEqual(FilenameMetadataParser.noIntroTitle("Moon Garden, The - A Night"), "Moon Garden, The - A Night")
        XCTAssertEqual(FilenameMetadataParser.noIntroTitle("Theatre"), "Theatre")
    }

    func testAHackWithoutItsOwnTitleIsNamedForItsAuthor() {
        let metadata = BuildImportMetadata(versionString: "1.3", baseTitle: "Moon Garden", hackTitle: "Moon Garden", author: "Jane")

        XCTAssertEqual(
            FilenameMetadataParser.canonicalFilename(fileExtension: "gb", title: "Moon Garden", metadata: metadata, unknownGroups: []),
            "Moon Garden [Hack by Jane v1.3].gb"
        )
    }

    func testNumericVersionKeysOrderNumericallyAndNormalizeTrailingZeroes() throws {
        let key = { (version: String) in BuildImportMetadata(versionString: version).versionSortKey }
        XCTAssertLessThan(try XCTUnwrap(key("1.2")), try XCTUnwrap(key("1.10")))
        XCTAssertEqual(key("1.2"), key("1.2.0"))
        XCTAssertEqual(key("01.02"), key("1.2"))
        for invalid in ["beta", "1..2", "1.2.3.4.5", "99999999999", "١.٢"] {
            XCTAssertNil(key(invalid), invalid)
        }
    }

    func testEmptyReviewFieldsBecomeAbsentMetadata() {
        XCTAssertEqual(BuildImportMetadata(region: "  ", language: "\n", revision: "", versionString: " "), BuildImportMetadata())
    }

    func testADottedRevIsTheHomebrewVersionWithItsBuildSuffix() {
        let parsed = FilenameMetadataParser.parse(filename: "Pixel%20Pond%20%28World%29%20%28En%29%20%28Rev%200.2.0%2Bdeferred6%29.gb")
        XCTAssertEqual(parsed.suggestedTitle, "Pixel Pond")
        XCTAssertEqual(parsed.buildMetadata, BuildImportMetadata(region: "World", language: "En", versionString: "0.2.0+deferred6"))
        XCTAssertEqual(parsed.unknownGroups, [])
        XCTAssertEqual(parsed.suggestedBuildName, "v0.2.0+deferred6")
    }

    func testRetailRevisionsStayRevisions() {
        XCTAssertEqual(FilenameMetadataParser.parse(filename: "Example (USA) (Rev 1).gb").buildMetadata,
                       BuildImportMetadata(region: "USA", revision: "1"))
        XCTAssertEqual(FilenameMetadataParser.parse(filename: "Example (Europe) (Rev A).gb").suggestedBuildName, "Rev A")
    }

    func testSemverPrereleaseAndBuildSuffixesStayInTheVersion() {
        XCTAssertEqual(FilenameMetadataParser.parse(filename: "Example (v1.2.0-beta.3).gbc").buildMetadata.versionString, "1.2.0-beta.3")
        let suffixed = FilenameMetadataParser.parse(filename: "Example v0.9+build5.gb")
        XCTAssertEqual(suffixed.suggestedTitle, "Example")
        XCTAssertEqual(suffixed.buildMetadata.versionString, "0.9+build5")
    }

    func testTitlesThatLookLikeVersionsAreLeftAlone() {
        for (filename, title) in [("R-Type (USA, Europe).gb", "R-Type"), ("Mega Man 2 (USA).gb", "Mega Man 2")] {
            let parsed = FilenameMetadataParser.parse(filename: filename)
            XCTAssertEqual(parsed.suggestedTitle, title)
            XCTAssertNil(parsed.buildMetadata.versionString)
        }
    }

    func testSuffixedVersionsSortWithTheirNumericVersion() {
        let plain = BuildImportMetadata(versionString: "0.2.0").versionSortKey
        let suffixed = BuildImportMetadata(versionString: "0.2.0+deferred6").versionSortKey
        XCTAssertEqual(suffixed, plain.map { $0 + "+deferred6" })
        XCTAssertLessThan(suffixed!, BuildImportMetadata(versionString: "0.3").versionSortKey!)
    }

    func testPrereleasesSortBeforeTheirReleaseAndNumericPartsSortNumerically() throws {
        let key = { (version: String) in try XCTUnwrap(BuildImportMetadata(versionString: version).versionSortKey) }
        XCTAssertLessThan(try key("1.0-beta"), try key("1.0"))
        XCTAssertLessThan(try key("1.0-beta.9"), try key("1.0-beta.10"))
        XCTAssertLessThan(try key("1.0-alpha"), try key("1.0-beta"))
        XCTAssertLessThan(try key("1.0"), try key("1.0.1-rc.1"))
    }

    func testADateStampBecomesTheVersionAndTheWordsAfterItTheVariant() {
        let classic = FilenameMetadataParser.parse(filename: "AeonMetalFighters_20261006_classic.gbc")
        XCTAssertEqual(classic.suggestedTitle, "Aeon Metal Fighters")
        XCTAssertEqual(classic.buildMetadata.versionString, "2026.10.06")
        XCTAssertEqual(classic.buildMetadata.status, "classic")
        XCTAssertEqual(classic.suggestedBuildName, "2026-10-06 · classic")

        let plain = FilenameMetadataParser.parse(filename: "AeonMetalFighters_20261004.gbc")
        XCTAssertEqual(plain.suggestedBuildName, "2026-10-04")
        XCTAssertLessThan(plain.buildMetadata.versionSortKey!, classic.buildMetadata.versionSortKey!)

        XCTAssertEqual(FilenameMetadataParser.parse(filename: "Game Jam Entry 2026-10-04.gb").suggestedBuildName, "2026-10-04")
    }

    func testAVersionWordMidNameBecomesTheVersionAndTheWordsAfterItTheVariant() {
        let hyphenated = FilenameMetadataParser.parse(filename: "Moon-Garden-Coop-v5-Stability.gbc")
        XCTAssertEqual(hyphenated.suggestedTitle, "Moon Garden Coop")
        XCTAssertEqual(hyphenated.buildMetadata.versionString, "5")
        XCTAssertEqual(hyphenated.buildMetadata.status, "Stability")
        XCTAssertEqual(hyphenated.suggestedBuildName, "v5 · Stability")
        XCTAssertEqual(hyphenated.releaseKind, .development)

        let underscored = FilenameMetadataParser.parse(filename: "Pixel_Pond_v1.2_beta.gb")
        XCTAssertEqual(underscored.suggestedTitle, "Pixel Pond")
        XCTAssertEqual(underscored.buildMetadata.versionString, "1.2")
        XCTAssertEqual(underscored.buildMetadata.status, "Beta")

        // With spaces in the name, hyphens belong to the title.
        let spaced = FilenameMetadataParser.parse(filename: "R-Type DX v2 demo.gb")
        XCTAssertEqual(spaced.suggestedTitle, "R-Type DX")
        XCTAssertEqual(spaced.buildMetadata.versionString, "2")
        XCTAssertEqual(spaced.buildMetadata.status, "Demo")

        // The shared-file UI tests' ROM.
        XCTAssertEqual(FilenameMetadataParser.parse(filename: "gbdk450-rev-v1.0.gb").suggestedBuildName, "v1.0")

        // A dotted version needs no "v"; an all-lowercase name is capitalized.
        let bare = FilenameMetadataParser.parse(filename: "pixel-pond-live-0.3.0+live1.gb")
        XCTAssertEqual(bare.suggestedTitle, "Pixel Pond Live")
        XCTAssertEqual(bare.buildMetadata.versionString, "0.3.0+live1")
        XCTAssertNil(bare.buildMetadata.status)
        XCTAssertEqual(bare.suggestedBuildName, "v0.3.0+live1")

        for filename in ["Pac-Man.gb", "Moon-Garden-Coop.gbc", "v2.gb", "Movie-vs-Book.gb", "Mega-Man-2.gb", "1.5.gb"] {
            XCTAssertNil(FilenameMetadataParser.parse(filename: filename).buildMetadata.versionString, filename)
        }
        XCTAssertEqual(FilenameMetadataParser.parse(filename: "Pac-Man.gb").suggestedTitle, "Pac-Man")
    }

    func testAStatusEndingAJoinedNameBecomesTheStatus() {
        for (filename, status) in [
            ("Pixel-Pond-GBC-alpha.21.gbc", "Alpha 21"),
            ("Pixel-Pond-GBC-alpha-21.gbc", "Alpha 21"),
            ("Pixel_Pond_GBC_alpha21.gbc", "Alpha 21"),
            ("pixel-pond-gbc-alpha.21.gbc", "Alpha 21"),
            ("Pixel Pond GBC alpha.21.gbc", "Alpha 21"),
            ("Pixel-Pond-GBC-beta.2.gbc", "Beta 2"),
            ("Pixel-Pond-GBC-rc1.gbc", "RC 1"),
            ("Pixel-Pond-GBC-demo.2.gbc", "Demo 2"),
            ("Pixel-Pond-GBC-proto-3.gbc", "Prototype 3"),
            ("Pixel-Pond-GBC-alpha.gbc", "Alpha"),
            ("Pixel-Pond-GBC-Beta.gbc", "Beta"),
        ] {
            let parsed = FilenameMetadataParser.parse(filename: filename)
            XCTAssertEqual(parsed.suggestedTitle, "Pixel Pond", filename)
            XCTAssertEqual(parsed.buildMetadata, BuildImportMetadata(status: status), filename)
            XCTAssertEqual(parsed.suggestedBuildName, status, filename)
            XCTAssertEqual(parsed.releaseKind, .development, filename)
            XCTAssertEqual(parsed.confidence, .high, filename)
        }
    }

    func testNumberedStatusKeepsItsVariantOutOfTheGameTitle() {
        let parsed = FilenameMetadataParser.parse(filename: "burger_time_deluxe_dx_beta2_easy_mode.gbc")
        XCTAssertEqual(parsed.suggestedTitle.lowercased(), "burger time deluxe dx")
        XCTAssertEqual(parsed.suggestedBuildName, "Beta 2 Easy Mode")
        XCTAssertEqual(parsed.buildMetadata.status, "Beta 2 Easy Mode")
        let reopened = FilenameMetadataParser.parse(filename: parsed.normalizedFilename)
        XCTAssertEqual(reopened.buildMetadata, parsed.buildMetadata)
        XCTAssertNil(FilenameMetadataParser.parse(filename: "Project Beta Force.gb").buildMetadata.status)
    }

    func testAStatusWordThatCouldBelongToATitleNeedsANumber() {
        for filename in ["Pixel-Pond-Demo.gbc", "Pixel-Pond-Preview.gbc", "Pixel-Pond-RC.gbc", "Alpha.gbc", "Alpha-Wave.gbc", "Beta-Test-Land.gbc"] {
            let parsed = FilenameMetadataParser.parse(filename: filename)
            XCTAssertNil(parsed.buildMetadata.status, filename)
            XCTAssertEqual(parsed.suggestedBuildName, "Original", filename)
        }
        // A version already names the Build, and the words after it stay the variant.
        let versioned = FilenameMetadataParser.parse(filename: "Pixel-Pond-GBC-0.4.0-alpha.21.gbc")
        XCTAssertEqual(versioned.buildMetadata.versionString, "0.4.0")
        XCTAssertEqual(versioned.suggestedBuildName, "v0.4.0 · Alpha 21")
    }

    func testASystemRegionAndLanguageEndingAJoinedNameAreTagsNotTitle() {
        let name = FilenameMetadataParser.parse(filename: "Pixel_Pond_GBC_World_En_Rev_0.4.0-alpha.19.gbc")
        XCTAssertEqual(name.suggestedTitle, "Pixel Pond")
        XCTAssertEqual(name.buildMetadata.region, "World")
        XCTAssertEqual(name.buildMetadata.language, "En")
        XCTAssertEqual(name.buildMetadata.versionString, "0.4.0")
        XCTAssertEqual(name.buildMetadata.status, "Alpha 19")
        XCTAssertEqual(name.suggestedBuildName, "v0.4.0 · Alpha 19")

        let hyphenated = FilenameMetadataParser.parse(filename: "pixel-pond-gbc-world-en.gbc")
        XCTAssertEqual(hyphenated.suggestedTitle, "Pixel Pond")
        XCTAssertEqual(hyphenated.buildMetadata.region, "World")
        XCTAssertEqual(hyphenated.buildMetadata.language, "En")

        let system = FilenameMetadataParser.parse(filename: "Tetris_DX_GBC.gbc")
        XCTAssertEqual(system.suggestedTitle, "Tetris DX")
        XCTAssertNil(system.buildMetadata.region)
    }

    func testRegionAndLanguageWordsThatCouldBeATitleAreLeftAlone() {
        // Without a system word, a region alone, or a language alone, could be part of a title.
        for filename in ["Super_Mario_World.gb", "Super-Mario-Land-World.gb", "Hit_It.gb", "Game_USA.gb", "Game_Do_No.gb", "World_En.gb"] {
            let parsed = FilenameMetadataParser.parse(filename: filename)
            XCTAssertNil(parsed.buildMetadata.region, filename)
            XCTAssertNil(parsed.buildMetadata.language, filename)
        }
        XCTAssertEqual(FilenameMetadataParser.parse(filename: "Super_Mario_World.gb").suggestedTitle, "Super Mario World")
        // A region with a language is read, as No-Intro writes them, but never as the whole title.
        XCTAssertEqual(FilenameMetadataParser.parse(filename: "Game_World_En.gb").suggestedTitle, "Game")
    }

    func testAStatusNumberJoinedToItsWordReadsLikeOneInParentheses() {
        for spelling in ["alpha.21", "alpha21", "Alpha 21", "ALPHA.21"] {
            let parsed = FilenameMetadataParser.parse(filename: "Example (\(spelling)).gb")
            XCTAssertEqual(parsed.buildMetadata.status, "Alpha 21", spelling)
        }
        XCTAssertEqual(FilenameMetadataParser.parse(filename: "Example (rc1).gb").buildMetadata.status, "RC 1")
        XCTAssertEqual(FilenameMetadataParser.parse(filename: "Example_v1.2_beta.2.gb").suggestedBuildName, "v1.2 · Beta 2")
    }

    func testANameWithoutSpacesIsSpacedOut() {
        let expected = [
            "MoonGarden.gb": "Moon Garden",
            "GBStudioDemo.gbc": "GB Studio Demo",
            "moon_garden_dx.gb": "Moon Garden DX",
            "Moon_Garden.gb": "Moon Garden",
            "garden.gb": "Garden",
            "MoonGarden_v2.gb": "Moon Garden",
            "iPocket.gb": "iPocket",
            "Pac-Man.gb": "Pac-Man",
            "TETRIS.gb": "TETRIS",
            "Moon Garden.gb": "Moon Garden",
            "Kid Icarus.gb": "Kid Icarus",
        ]
        for (filename, title) in expected {
            XCTAssertEqual(FilenameMetadataParser.parse(filename: filename).suggestedTitle, title, filename)
        }
        XCTAssertEqual(FilenameMetadataParser.parse(filename: "MoonGarden.gb").normalizedFilename, "Moon Garden.gb")
    }

    func testNumbersThatAreNotDatesStayInTheTitle() {
        for filename in ["20261006.gb", "Tetris 19891399.gb", "Score_12345678.gb"] {
            XCTAssertNil(FilenameMetadataParser.parse(filename: filename).buildMetadata.versionString, filename)
        }
    }

    func testAVersionSurvivesWhatADownloadDoesToTheName() {
        for filename in [
            "Moon Garden [v1.4.0].gbc", "Moon Garden [v1.4.0] (1).gbc", "Moon Garden [v1.4.0] 2.gbc",
            "Moon Garden [v1.4.0] copy.gbc", "Moon Garden [v1.4.0].gbc.gbc", "Moon Garden v1.4.0 2.gbc",
            "Moon Garden _v1.4.0_.gbc", "Moon Garden -v1.4.0-.gbc", "Moon_Garden__v1.4.0_.gbc",
            "Moon.Garden.v1.4.0.gbc", "Moon.Garden..v1.4.0..gbc", "MoonGarden-v1.4.0+.gbc",
        ] {
            let parsed = FilenameMetadataParser.parse(filename: filename)
            XCTAssertEqual(parsed.suggestedTitle, "Moon Garden", filename)
            XCTAssertEqual(parsed.buildMetadata, BuildImportMetadata(versionString: "1.4.0"), filename)
            XCTAssertEqual(parsed.unknownGroups, [], filename)
        }
        for filename in ["Moon Garden [2026-10-14] (1).gb", "Moon Garden -2026-10-14-.gb", "Moon.Garden.2026-10-14.gb", "Moon.Garden.2026.10.14.gb"] {
            let parsed = FilenameMetadataParser.parse(filename: filename)
            XCTAssertEqual(parsed.suggestedTitle, "Moon Garden", filename)
            XCTAssertEqual(parsed.suggestedBuildName, "2026-10-14", filename)
        }
        XCTAssertEqual(FilenameMetadataParser.parse(filename: "Moon Garden [v0.16.1+trial].gb").buildMetadata.versionString, "0.16.1+trial")
    }

    func testAVersionWhoseDotsBecameUnderscoresIsRead() {
        for (filename, version, name) in [
            ("Moon Garden [v1_4_0-rc1].gbc", "1.4.0-rc1", "v1.4.0-rc1"),
            ("Moon Garden [v1_1].gbc", "1.1", "v1.1"),
            ("Moon Garden [v1_13-dx_7].gbc", "1.13-dx.7", "v1.13-dx.7"),
            ("Moon Garden [v1_0_0-rc3+round20].gbc", "1.0.0-rc3+round20", "v1.0.0-rc3+round20"),
            ("Moon Garden [v1_0_0-rc3_round20].gbc", "1.0.0-rc3", "v1.0.0-rc3 · round20"),
            ("Moon Garden [v1_4_0] (1).gbc", "1.4.0", "v1.4.0"),
            ("Moon Garden [1_4_0].gbc", "1.4.0", "v1.4.0"),
            ("Moon Garden (Rev 0_2_0).gbc", "0.2.0", "v0.2.0"),
            ("Moon Garden v1_4_0.gbc", "1.4.0", "v1.4.0"),
            ("moon-garden-0_3_0+live1.gbc", "0.3.0+live1", "v0.3.0+live1"),
            ("Moon_Garden_v1_4_0_beta.gbc", "1.4.0", "v1.4.0 · Beta"),
        ] {
            let parsed = FilenameMetadataParser.parse(filename: filename)
            XCTAssertEqual(parsed.suggestedTitle, "Moon Garden", filename)
            XCTAssertEqual(parsed.buildMetadata.versionString, version, filename)
            XCTAssertEqual(parsed.suggestedBuildName, name, filename)
            XCTAssertEqual(parsed.unknownGroups, [], filename)
        }
        let hack = FilenameMetadataParser.parse(filename: "Moon Garden (USA) [Night patch by Jane v0_3].gb")
        XCTAssertEqual(hack.buildMetadata, BuildImportMetadata(
            region: "USA", versionString: "0.3", baseTitle: "Moon Garden", hackTitle: "Night patch", author: "Jane"
        ))
        for filename in ["Moon_Garden_2.gb", "Moon_Garden_1_2.gb", "Level 1_2.gb", "Moon Garden [b1].gb", "Moon Garden (v1_6b).gb"] {
            XCTAssertNil(FilenameMetadataParser.parse(filename: filename).buildMetadata.versionString, filename)
        }
        XCTAssertEqual(FilenameMetadataParser.parse(filename: "Moon Garden [v1_4_0].gbc").originalBaseName, "Moon Garden [v1_4_0]")
    }

    func testAVersionAfterTheTagsIsRead() {
        let region = FilenameMetadataParser.parse(filename: "Moon Garden (USA) v1.2.gb")
        XCTAssertEqual(region.buildMetadata, BuildImportMetadata(region: "USA", versionString: "1.2"))
        XCTAssertEqual(FilenameMetadataParser.parse(filename: "Moon Garden (World) 1.2.0 beta.gb").suggestedBuildName, "v1.2.0 · Beta")
        for filename in ["Moon Garden (USA) _Night patch by Jane v0.3_.gb", "Moon_Garden_(USA)_[Night_patch_by_Jane_v0.3].gb"] {
            let hack = FilenameMetadataParser.parse(filename: filename)
            XCTAssertEqual(hack.releaseKind, .romHack, filename)
            XCTAssertEqual(hack.buildMetadata, BuildImportMetadata(
                region: "USA", versionString: "0.3", baseTitle: "Moon Garden", hackTitle: "Night patch", author: "Jane"
            ), filename)
        }
        for filename in ["Moon Garden (USA) 2.gb", "Moon Garden (USA) - Night Tales.gb"] {
            XCTAssertEqual(FilenameMetadataParser.parse(filename: filename).buildMetadata, BuildImportMetadata(region: "USA"), filename)
        }
    }

    func testWordsBesideAVersionTellItsBuildsApart() {
        for (filename, name) in [
            ("Moon Garden [v1.0.0-rc3] night fix.gbc", "v1.0.0-rc3 · night fix"),
            ("Moon Garden [v1.2 beta].gbc", "v1.2 · Beta"),
            ("Moon Garden [2026-10-14] morning.gbc", "2026-10-14 · morning"),
            ("Moon Garden [unfinished 2026-10-14].gbc", "2026-10-14 · unfinished"),
            ("Moon.Garden.v2.beta.gbc", "v2 · Beta"),
        ] {
            let parsed = FilenameMetadataParser.parse(filename: filename)
            XCTAssertEqual(parsed.suggestedTitle, "Moon Garden", filename)
            XCTAssertEqual(parsed.suggestedBuildName, name, filename)
            XCTAssertEqual(parsed.unknownGroups, [], filename)
        }
    }

    func testAVersionInBracketsNeedsADotOrAPrefix() {
        for filename in ["Moon Garden [1.4.0].gb", "Moon Garden (1.4.0).gb", "Moon Garden (Ver. 1.4.0).gb"] {
            XCTAssertEqual(FilenameMetadataParser.parse(filename: filename).buildMetadata.versionString, "1.4.0", filename)
        }
        for filename in ["Moon Garden (1998).gb", "Moon Garden (1994.4).gb", "Moon Garden [b1].gb", "Moon Garden (USA) (Rev 1) [!].gb", "Dr.Moon.gb", "Moon.Garden.2.gb"] {
            XCTAssertNil(FilenameMetadataParser.parse(filename: filename).buildMetadata.versionString, filename)
        }
        XCTAssertEqual(FilenameMetadataParser.parse(filename: "Dr.Moon.gb").suggestedTitle, "Dr.Moon")
        XCTAssertEqual(FilenameMetadataParser.parse(filename: "Moon Garden (USA) (Rev 1) [b].gb").suggestedBuildName, "Rev 1")
    }
}
