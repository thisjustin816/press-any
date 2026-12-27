import EmulatorDomain
import EmulatorKitTestSupport
import Foundation
import Importing
import XCTest

final class BuildNamingTests: XCTestCase {
    private let locale = Locale(identifier: "en_US")
    private let utc = TimeZone(identifier: "UTC")!
    /// 2026-10-06 12:00 UTC.
    private let october6 = Date(timeIntervalSince1970: 1_791_288_000)

    func testAFreeNameIsKept() {
        XCTAssertEqual(name("Rev 1", existing: ["v1.0"]), "Rev 1")
    }

    func testADuplicateNameGainsTheDayItWasAdded() {
        XCTAssertEqual(name("v1.0", existing: ["V1.0"]), "v1.0 · Oct 6")
    }

    func testTheFirstUntaggedBuildOfAGameIsOriginal() {
        XCTAssertEqual(name("Original", existing: []), "Original")
    }

    func testAnUntaggedBuildJoiningOtherBuildsIsNamedForTheDayItWasAdded() {
        // A dev build imported again and again: each revision is told apart by its day.
        XCTAssertEqual(name("Original", existing: ["v0.4.0 · alpha.18"]), "2026-10-06")
        XCTAssertEqual(name("Original", existing: ["Rev 1", "v1.0 · Oct 6"]), "2026-10-06")
    }

    func testASecondUntaggedBuildIsNamedForTheDayItWasAdded() {
        XCTAssertEqual(name("Original", existing: ["Original"]), "2026-10-06")
        XCTAssertEqual(name("Original", existing: [" original "]), "2026-10-06")
        let timed = name("Original", existing: ["Original", "2026-10-06"])
        XCTAssertTrue(timed.hasPrefix("2026-10-06 ") && timed.contains("12:00"), timed)
        XCTAssertEqual(name("Original", existing: ["Original", "2026-10-06", timed]), "\(timed) (2)")
    }

    func testTheTimeAndThenANumberSeparateBuildsAddedTheSameDay() {
        let timed = name("v1.0", existing: ["v1.0", "v1.0 · Oct 6"])
        // The locale words the time; the day and time are both there.
        XCTAssertTrue(timed.hasPrefix("v1.0 · Oct 6, ") && timed.contains("12:00"), timed)
        XCTAssertEqual(name("v1.0", existing: ["v1.0", "v1.0 · Oct 6", timed]), "\(timed) (2)")
    }

    func testSuggestionsCoverEscapedNamesAndAnOriginalThatIsNotTheFirstBuild() throws {
        let games = InMemoryGameRepository()
        let builds = InMemoryBuildRepository()
        let assets = InMemoryAssetRepository()
        let game = Game(id: UUID(), primaryTitle: "Pixel Pond", systemFamily: "gb", createdAt: october6, modifiedAt: october6)
        try games.insertGame(game)

        func add(_ name: String, filename: String?, daysAfter days: Double) throws -> Build {
            let asset = ManagedAsset(
                id: UUID(), kind: .sourceImage, storageClass: .source, contentSHA256: UUID().uuidString,
                byteLength: 1, relativePath: UUID().uuidString, originalFilename: filename, createdAt: october6
            )
            try assets.insertAsset(asset)
            let added = october6.addingTimeInterval(days * 86_400)
            let build = Build(
                id: UUID(), gameID: game.id, system: .gameBoy, displayName: name, imageAssetID: asset.id,
                imageSHA256: asset.contentSHA256, sourceKind: .importedImage, createdAt: added, modifiedAt: added
            )
            try builds.insertBuild(build)
            return build
        }

        let escaped = try add(
            "Pixel%20Pond%20%28World%29%20%28Rev%200.2.0%29",
            filename: "Pixel%20Pond%20%28World%29%20%28Rev%200.2.0%29.gb",
            daysAfter: 0
        )
        let untagged = try add("Original", filename: "pixel-pond.gb", daysAfter: 1)
        let duplicate = try add("Original", filename: "pixel_pond_final.gb", daysAfter: 2)
        _ = try add("My favorite", filename: "pixel-pond-v2.gb", daysAfter: 3)

        let suggestions = try BuildNameSuggester(games: games, builds: builds, assets: assets)
            .suggestions(locale: locale, timeZone: utc)

        // "Original" after another Build is a later revision, so it gains the day it was added.
        XCTAssertEqual(suggestions.map(\.buildID), [escaped.id, untagged.id, duplicate.id])
        // A dotted "Rev" is the homebrew version.
        XCTAssertEqual(suggestions.map(\.suggestedName), ["v0.2.0", "2026-10-07", "2026-10-08"])
        XCTAssertEqual(suggestions.first?.currentName, escaped.displayName)
    }

    func testALoneOriginalIsAlreadyTheRightName() throws {
        let games = InMemoryGameRepository()
        let builds = InMemoryBuildRepository()
        let assets = InMemoryAssetRepository()
        let game = Game(id: UUID(), primaryTitle: "Pixel Pond", systemFamily: "gb", createdAt: october6, modifiedAt: october6)
        try games.insertGame(game)
        let asset = ManagedAsset(
            id: UUID(), kind: .sourceImage, storageClass: .source, contentSHA256: UUID().uuidString,
            byteLength: 1, relativePath: UUID().uuidString, originalFilename: "pixel-pond.gb", createdAt: october6
        )
        try assets.insertAsset(asset)
        try builds.insertBuild(Build(
            id: UUID(), gameID: game.id, system: .gameBoy, displayName: "Original", imageAssetID: asset.id,
            imageSHA256: asset.contentSHA256, sourceKind: .importedImage, createdAt: october6, modifiedAt: october6
        ))

        XCTAssertTrue(try BuildNameSuggester(games: games, builds: builds, assets: assets)
            .suggestions(locale: locale, timeZone: utc).isEmpty)
    }

    func testGenericNamesAreRenamedFromDateStampedFilenames() throws {
        let games = InMemoryGameRepository()
        let builds = InMemoryBuildRepository()
        let assets = InMemoryAssetRepository()
        let game = Game(id: UUID(), primaryTitle: "Aeon Metal Fighters", systemFamily: "gbc", createdAt: october6, modifiedAt: october6)
        try games.insertGame(game)
        for (name, filename, hours) in [
            ("Original", "AeonMetalFighters_20261004.gbc", 0.0),
            ("Original · Oct 6", "AeonMetalFighters_20261006_classic.gbc", 1.0),
        ] {
            let asset = ManagedAsset(
                id: UUID(), kind: .sourceImage, storageClass: .source, contentSHA256: UUID().uuidString,
                byteLength: 1, relativePath: UUID().uuidString, originalFilename: filename, createdAt: october6
            )
            try assets.insertAsset(asset)
            let added = october6.addingTimeInterval(hours * 3_600)
            try builds.insertBuild(Build(
                id: UUID(), gameID: game.id, system: .gameBoyColor, displayName: name, imageAssetID: asset.id,
                imageSHA256: asset.contentSHA256, sourceKind: .importedImage, createdAt: added, modifiedAt: added
            ))
        }
        let suggestions = try BuildNameSuggester(games: games, builds: builds, assets: assets)
            .suggestions(locale: locale, timeZone: utc)
        XCTAssertEqual(suggestions.map(\.suggestedName), ["2026-10-04", "2026-10-06 · classic"])
    }

    func testABuildNamedForTheDayItWasAddedIsOfferedTheVersionInItsFilename() throws {
        let games = InMemoryGameRepository()
        let builds = InMemoryBuildRepository()
        let assets = InMemoryAssetRepository()
        let game = Game(id: UUID(), primaryTitle: "Pixel Pond", systemFamily: "gb", createdAt: october6, modifiedAt: october6)
        try games.insertGame(game)
        for (name, filename) in [
            ("v1.0", "Pixel Pond [v1.0].gb"),
            ("2026-10-06", "Pixel.Pond.v1.1.gb"),
            ("2026-10-06 12:00", "Pixel Pond (World) v1.2.gb"),
            ("2026-10-06 13:00", "pixel-pond.gb"),
            ("2026-10-06 14:00", "pixel-pond-2026-10-06.gb"),
            ("2026-10-05", "Pixel Pond [v1.3].gb"),
        ] {
            let asset = ManagedAsset(
                id: UUID(), kind: .sourceImage, storageClass: .source, contentSHA256: UUID().uuidString,
                byteLength: 1, relativePath: UUID().uuidString, originalFilename: filename, createdAt: october6
            )
            try assets.insertAsset(asset)
            try builds.insertBuild(Build(
                id: UUID(), gameID: game.id, system: .gameBoy, displayName: name, imageAssetID: asset.id,
                imageSHA256: asset.contentSHA256, sourceKind: .importedImage, createdAt: october6, modifiedAt: october6
            ))
        }
        let suggestions = try BuildNameSuggester(games: games, builds: builds, assets: assets)
            .suggestions(locale: locale, timeZone: utc)
        XCTAssertEqual(
            Dictionary(uniqueKeysWithValues: suggestions.map { ($0.currentName, $0.suggestedName) }),
            ["2026-10-06": "v1.1", "2026-10-06 12:00": "v1.2"]
        )
    }

    func testPatchNamesUseThePatchTitleInsteadOfGenericNames() {
        let hack = FilenameMetadataParser.parse(filename: "Super Mario Land 2 - DX (Hack by Foo).ips")
        XCTAssertEqual(hack.suggestedBuildName, "Hack")
        XCTAssertEqual(BuildNaming.patchBuildName(for: hack), "DX")
        XCTAssertEqual(BuildNaming.patchBuildName(for: FilenameMetadataParser.parse(filename: "Translation.ips")), "Translation")
        let revision = FilenameMetadataParser.parse(filename: "Example (Rev 1).bps")
        XCTAssertEqual(BuildNaming.patchBuildName(for: revision, gameTitle: "Example"), "Rev 1")
        XCTAssertEqual(BuildNaming.patchBuildName(for: revision), "Example Rev 1")
    }

    func testAPatchOffersItsTitleForTheGameOnlyWhenItNamesAVariantOfIt() {
        let dx = FilenameMetadataParser.parse(filename: "mole_mania_dx_v1_3.bps")
        XCTAssertEqual(BuildNaming.patchGameTitle(for: dx, gameTitle: "Mole Mania"), "Mole Mania DX")
        XCTAssertNil(BuildNaming.patchGameTitle(for: dx, gameTitle: "Mole Mania DX"))
        let translation = FilenameMetadataParser.parse(filename: "Translation.ips")
        XCTAssertNil(BuildNaming.patchGameTitle(for: translation, gameTitle: "Pocket Critters"))
        let update = FilenameMetadataParser.parse(filename: "gbdk450-rev-v1.0-to-v1.1.bps")
        XCTAssertNil(BuildNaming.patchGameTitle(for: update, gameTitle: "Gbdk450 Rev"))
        let hack = FilenameMetadataParser.parse(filename: "Super Mario Land 2 - DX (Hack by Foo).ips")
        XCTAssertNil(BuildNaming.patchGameTitle(for: hack, gameTitle: "Super Mario Land 2"), "\"DX\" alone names the Build")
        let extending = FilenameMetadataParser.parse(filename: "Super Mario Land 2 DX (Hack by Foo).ips")
        XCTAssertEqual(BuildNaming.patchGameTitle(for: extending, gameTitle: "Super Mario Land 2"), "Super Mario Land 2 DX")
        let described = FilenameMetadataParser.parse(filename: "Moon Garden [Co-op sync patch by Jane v0.1].ips")
        XCTAssertNil(BuildNaming.patchGameTitle(for: described, gameTitle: "Moon Garden"))
        let joined = FilenameMetadataParser.parse(filename: "Moon Garden-coop-sync.ips")
        XCTAssertNil(BuildNaming.patchGameTitle(for: joined, gameTitle: "Moon Garden"), "a hyphen joins a tag, not a title")
        let dashed = FilenameMetadataParser.parse(filename: "Example - Beta.ips")
        XCTAssertNil(BuildNaming.patchGameTitle(for: dashed, gameTitle: "Example"))
    }

    func testAPatchTagJoinedToTheGameTitleNamesTheBuild() {
        let joined = FilenameMetadataParser.parse(filename: "Moon Garden-coop-sync.ips")
        XCTAssertEqual(BuildNaming.patchBuildName(for: joined), "Moon Garden-coop-sync", "without a Game the whole title stays")
        XCTAssertEqual(BuildNaming.patchBuildName(for: joined, gameTitle: "Moon Garden"), "Coop Sync")
        let words = FilenameMetadataParser.parse(filename: "mole_mania_dx_v1_3.bps")
        XCTAssertEqual(BuildNaming.patchBuildName(for: words, gameTitle: "Mole Mania"), "Mole Mania DX v1.3")
    }

    func testAVersionedPatchKeepsItsTitleInTheBuildName() {
        let naming = FilenameMetadataParser.parse(filename: "mole_mania_dx_v1_3.bps")
        XCTAssertEqual(naming.suggestedTitle, "Mole Mania DX")
        XCTAssertEqual(naming.buildMetadata.versionString, "1.3")
        XCTAssertNil(naming.buildMetadata.status)
        XCTAssertEqual(BuildNaming.patchBuildName(for: naming, gameTitle: "Mole Mania"), "Mole Mania DX v1.3")
    }

    private func name(_ name: String, existing: [String]) -> String {
        BuildNaming.distinctName(name, existing: existing, addedAt: october6, locale: locale, timeZone: utc)
    }
}

final class GameMatcherTests: XCTestCase {
    private func game(_ title: String) -> Game {
        Game(id: UUID(), primaryTitle: title, systemFamily: "gb", createdAt: .now, modifiedAt: .now)
    }

    func testSimilarFilenamesMatchTheExistingGame() {
        let pixelPond = game("Pixel Pond")
        let games = [game("Tetris"), pixelPond]
        for filename in ["pixel-pond.gb", "Pixel_Pond.gbc", "Pixel%20Pond%20%28World%29%20%28Rev%200.2.0%29.gb"] {
            let naming = FilenameMetadataParser.parse(filename: filename)
            XCTAssertEqual(GameMatcher.matchingGameID(for: naming, headerTitle: "", in: games), pixelPond.id, filename)
        }
    }

    func testAnExportedNameMatchesItsOwnGame() {
        XCTAssertEqual(GameMatcher.normalized("Moon Garden, The"), GameMatcher.normalized("The Moon Garden"))
        XCTAssertEqual(GameMatcher.normalized("Legend of Zelda, The - Link's Awakening"),
                       GameMatcher.normalized("The Legend of Zelda: Link's Awakening"))
        XCTAssertEqual(GameMatcher.normalized("Pokémon Moon"), GameMatcher.normalized("Pokemon Moon"))
        let moon = game("The Moon Garden")
        let exported = FilenameMetadataParser.parse(filename: "Moon Garden, The (USA).gb")
        XCTAssertEqual(GameMatcher.matchingGameID(for: exported, headerTitle: "", in: [moon]), moon.id)
    }

    func testTheHeaderTitleAndAHacksBaseTitleAlsoMatch() {
        let tetris = game("Tetris")
        let header = FilenameMetadataParser.parse(filename: "unknown.gb")
        XCTAssertEqual(GameMatcher.matchingGameID(for: header, headerTitle: "TETRIS", in: [tetris]), tetris.id)
        let hack = FilenameMetadataParser.parse(filename: "Tetris - Plus [Hack] [by Jane].gb")
        XCTAssertEqual(GameMatcher.matchingGameID(for: hack, headerTitle: "", in: [tetris]), tetris.id)
    }

    func testNoMatchOrSeveralMatchesSuggestNothing() {
        let naming = FilenameMetadataParser.parse(filename: "Pixel Pond.gb")
        XCTAssertNil(GameMatcher.matchingGameID(for: naming, headerTitle: "", in: [game("Tetris")]))
        XCTAssertNil(GameMatcher.matchingGameID(for: naming, headerTitle: "", in: [game("Pixel Pond"), game("pixel-pond")]))
        // Whole titles only: a sequel isn't the original.
        let sequel = FilenameMetadataParser.parse(filename: "Mega Man 2 (USA).gb")
        XCTAssertNil(GameMatcher.matchingGameID(for: sequel, headerTitle: "", in: [game("Mega Man")]))
    }
}
