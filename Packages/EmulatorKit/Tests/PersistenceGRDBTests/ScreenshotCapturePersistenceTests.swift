import AssetStorage
import EmulatorApplication
import EmulatorDomain
import EmulatorKitTestSupport
import Foundation
import Importing
import QuickPlay
import Testing
@testable import PersistenceGRDB

/// Screenshots kept in a Game's Captures, on a real database where Recently Deleted, the kept
/// captures limit, Quick Play and backups apply to them.
@Suite struct ScreenshotCapturePersistenceTests {
    @Test func aScreenshotIsKeptAsItsPNGAndSavingItAgainAddsNothing() throws {
        let library = try RestoreLibrary()
        defer { library.remove() }
        let screenshots = library.screenshots()
        let id = UUID()
        let png = Self.png(1)
        let capture = try #require(try screenshots.save(
            png: png, id: id, gameID: library.rom.game.id, buildID: library.rom.build.id, saveProfileID: nil
        ))

        #expect(capture.kind == .screenshot && capture.buildID == library.rom.build.id)
        #expect(try Data(contentsOf: screenshots.imageURL(for: capture)) == png)
        let again = try screenshots.save(png: Self.png(2), id: id, gameID: library.rom.game.id, buildID: nil, saveProfileID: nil)
        #expect(again?.id == capture.id && again?.assetID == capture.assetID)
        #expect(try library.prints().captures(gameID: library.rom.game.id).map(\.id) == [id])
        #expect(throws: ScreenshotCapturesError.notAPNG) {
            try screenshots.save(png: Data("not a picture".utf8), id: UUID(), gameID: library.rom.game.id, buildID: nil, saveProfileID: nil)
        }
    }

    @Test func screenshotsAndPrintsShareTheKeptLimitAndRecordingsDontCount() throws {
        let library = try RestoreLibrary()
        defer { library.remove() }
        let gameID = library.rom.game.id
        let clock = SteppingClock()
        let prints = library.prints(clock: clock, history: PrintHistorySwitch(false))
        let screenshots = library.screenshots(clock: clock, kept: { prints.keptPrints() })
        let recording = try #require(try library.recordings().save(
            recordingAt: RecordingCapturePersistenceTests.recordingFile(in: library.root, frames: 2),
            id: UUID(), gameID: gameID, buildID: nil, saveProfileID: nil
        ))
        let oldestPrint = try #require(try prints.save(CapturePersistenceTests.slip(rows: 8), gameID: gameID, buildID: nil, saveProfileID: nil))
        var taken: [Capture] = []
        for n in 0..<KeepPrints.withoutHistory {
            taken.append(try #require(try screenshots.save(png: Self.png(UInt8(n)), id: UUID(), gameID: gameID, buildID: nil, saveProfileID: nil)))
        }

        let kept = try prints.captures(gameID: gameID)
        #expect(!kept.contains { $0.id == oldestPrint.id }, "the newest screenshot pushed the oldest print out")
        #expect(kept.contains { $0.id == recording.id })
        #expect(kept.filter { $0.kind == .screenshot }.count == KeepPrints.withoutHistory)
        let cleaned = try #require(try library.deletion(prints: true).recentlyDeleted().first)
        #expect(cleaned.title == "Cleaned-up Prints" && cleaned.records == LibraryRecordSet(captureIDs: [oldestPrint.id]))

        // The next print pushes out the oldest screenshot, under that kind's name.
        _ = try prints.save(CapturePersistenceTests.slip(rows: 8), gameID: gameID, buildID: nil, saveProfileID: nil)
        let next = try #require(try library.deletion(prints: true).recentlyDeleted().first)
        #expect(next.title == "Cleaned-up Screenshots" && next.records == LibraryRecordSet(captureIDs: [taken[0].id]))

        // One back from Recently Deleted isn't saved over by the same ID.
        #expect(try screenshots.save(png: Self.png(9), id: taken[0].id, gameID: gameID, buildID: nil, saveProfileID: nil) == nil)
    }

    @Test func screenshotsTravelInABackupAndAGamePackage() throws {
        let library = try RestoreLibrary()
        defer { library.remove() }
        let png = Self.png(7)
        let capture = try #require(try library.screenshots().save(
            png: png, id: UUID(), gameID: library.rom.game.id, buildID: library.rom.build.id, saveProfileID: nil
        ))
        try library.prints().setPinned(true, captureID: capture.id)
        let package = try library.service.export(to: library.root.appendingPathComponent("Package"), displayName: "Moon Garden",
            appVersion: "1", appBuild: "1", includeROMs: true, gameID: library.rom.game.id)

        let destination = try RestoreLibrary(root: library.root, name: "Destination", rom: TestROM.make(title: "ELSEWHERE"))
        let prepared = try destination.service.prepare(from: package)
        #expect(prepared.manifest.files["screenshots.json"] != nil)
        #expect(prepared.manifest.recordCounts["captures"] == 1)
        let review = try destination.service.review(prepared)
        #expect(review.conflicts.isEmpty)
        _ = try destination.service.restore(prepared, review: review, choices: [:])

        let restored = try #require(try destination.prints().captures(gameID: library.rom.game.id).first)
        #expect(restored.id == capture.id && restored.kind == .screenshot && restored.isPinned)
        #expect(try Data(contentsOf: destination.screenshots().imageURL(for: restored)) == png)
    }

    @Test func quickPlayScreenshotsMoveToTheGameWhenItIsAddedToTheLibrary() throws {
        let library = try RestoreLibrary()
        defer { library.remove() }
        let workspace = QuickPlayWorkspace(profiles: library.repos.saveProfiles, assets: library.repos.assets, assetStore: library.store)
        let picked = library.root.appendingPathComponent("Quick.gb")
        try TestROM.make(title: "QUICKIE", payloadByte: 3).write(to: picked)
        let session = try workspace.start(romURL: picked)
        let sessionScreenshots = QuickPlayScreenshots(session: session, files: library.store)
        let kept = UUID()
        let discarded = UUID()
        try sessionScreenshots.save(png: Self.png(1), id: kept)
        try sessionScreenshots.save(png: Self.png(2), id: discarded)
        try sessionScreenshots.discard(id: discarded)
        #expect(try sessionScreenshots.screenshots().map(\.id) == [kept])

        let analyzer = ROMImportAnalyzer(builds: library.repos.builds, games: library.repos.games,
            fingerprints: library.repos.fingerprints, toolchainReports: library.repos.toolchainReports, assetStore: library.store)
        let committer = ImportCommitter(games: library.repos.games, builds: library.repos.builds, assets: library.repos.assets,
            toolchainReports: library.repos.toolchainReports, fingerprints: library.repos.fingerprints,
            assetStore: library.store, transactions: library.repos.transactions)
        let promoter = PromoteQuickPlay(analyzer: analyzer, committer: committer, workspace: workspace,
            builds: library.repos.builds, profiles: library.repos.saveProfiles, states: library.repos.saveStates,
            assets: library.repos.assets, assetStore: library.store, prints: library.prints(),
            recordings: library.recordings(), screenshots: library.screenshots())
        let plan = ROMImportPlan(analysis: try promoter.analyze(session, targetGameID: nil),
            disposition: .createGame(title: "Quickie"), buildDisplayName: "Base", markAsBase: true)
        let result = try promoter.promote(session: session, plan: plan, saveDisposition: .keepExisting)

        #expect(result.shortfalls.isEmpty)
        let captures = try library.prints().captures(gameID: result.importResult.game.id)
        #expect(captures.map(\.id) == [kept])
        #expect(captures.first?.kind == .screenshot && captures.first?.buildID == result.build.id)
        #expect(try Data(contentsOf: library.screenshots().imageURL(for: captures[0])) == Self.png(1))
        #expect(!library.store.fileExists(at: session.rootURL), "the session goes once its screenshots are in")
    }

    /// A PNG signature followed by `marker`, which is all the use case checks.
    static func png(_ marker: UInt8) -> Data {
        Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, marker])
    }
}

extension RestoreLibrary {
    func screenshots(clock: SteppingClock = SteppingClock(), kept: @escaping @Sendable () -> Int? = { nil }) -> ScreenshotCaptures {
        ScreenshotCaptures(captures: repos.captures, assets: repos.assets, assetStore: store,
            transactions: repos.transactions, deletion: deletion(prints: true), keptCaptures: kept, now: clock.next)
    }
}
