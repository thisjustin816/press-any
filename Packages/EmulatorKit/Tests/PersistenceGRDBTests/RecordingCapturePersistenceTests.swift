import AssetStorage
import EmulationCore
import EmulatorApplication
import EmulatorDomain
import EmulatorKitTestSupport
import Foundation
import GRDB
import Importing
import QuickPlay
import Testing
@testable import PersistenceGRDB

/// Recordings kept in a Game's Captures beside prints, on a real database where Recently Deleted,
/// purges and backups apply to them.
@Suite struct RecordingCapturePersistenceTests {
    @Test func theUpgradeKeepsEveryPrintAndTakesRecordings() throws {
        let database = try AppDatabase.inMemory()
        try AppDatabase.migrator.migrate(database.writer, upTo: "v1-v22-migrated-from-profile")
        let repositories = database.makeRepositories()
        let fixture = try Fixture.create(in: repositories)
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        let asset = ManagedAsset(id: UUID(), kind: .capture, storageClass: .userData, contentSHA256: String(repeating: "b", count: 64),
            byteLength: 10, relativePath: "UserData/Captures/old.print", integrityStatus: .verified, createdAt: date)
        try repositories.assets.insertAsset(asset)
        let print = Capture(id: UUID(), gameID: fixture.game.id, buildID: fixture.build.id, saveProfileID: fixture.profile.id,
            kind: .print, assetID: asset.id, isPinned: true, createdAt: date, modifiedAt: date)
        try repositories.captures.insertCapture(print)
        let recordingAsset = ManagedAsset(id: UUID(), kind: .capture, storageClass: .userData, contentSHA256: String(repeating: "c", count: 64),
            byteLength: 10, relativePath: "UserData/Captures/new.recording", integrityStatus: .verified, createdAt: date)
        try repositories.assets.insertAsset(recordingAsset)
        let recording = Capture(id: UUID(), gameID: fixture.game.id, buildID: nil, saveProfileID: nil,
            kind: .recording, assetID: recordingAsset.id, createdAt: date, modifiedAt: date)
        #expect(throws: (any Error).self, "the old table refuses a recording") { try repositories.captures.insertCapture(recording) }

        try database.migrate()
        #expect(try repositories.captures.fetchCapture(id: print.id) == print)
        try repositories.captures.insertCapture(recording)
        #expect(Set(try repositories.captures.fetchCaptures(gameID: fixture.game.id).map(\.id)) == [print.id, recording.id])
        try database.writer.read { db throws -> Void in
            #expect(try Row.fetchAll(db, sql: "PRAGMA foreign_key_check").isEmpty)
            #expect(try db.indexes(on: "captures").map(\.name).contains("captures_game"))
        }
    }

    @Test func aRecordingIsCopiedInAndASecondSaveAddsNothing() throws {
        let library = try RestoreLibrary()
        defer { library.remove() }
        let source = try Self.recordingFile(in: library.root, frames: 30)
        let id = UUID()
        let recordings = library.recordings()
        let capture = try #require(try recordings.save(recordingAt: source, id: id, gameID: library.rom.game.id,
            buildID: library.rom.build.id, saveProfileID: nil))

        #expect(capture.kind == .recording && capture.id == id && capture.buildID == library.rom.build.id)
        let url = try recordings.recordingURL(for: capture)
        #expect(url == library.store.captureURL(captureID: id, kind: .recording))
        #expect(url.pathExtension == "recording")
        #expect(try Data(contentsOf: url) == Data(contentsOf: source))
        #expect(FileManager.default.fileExists(atPath: source.path), "the source is the caller's to remove")
        let asset = try #require(try library.repos.assets.fetchAsset(id: capture.assetID))
        let sourceLength = Int64(try Data(contentsOf: source).count)
        #expect(asset.kind == .capture && asset.byteLength == sourceLength)
        #expect(try asset.contentSHA256 == library.store.hashFile(at: source))
        #expect(try GameplayRecordingReader(data: Data(contentsOf: url)).frameCount == 30)

        let again = try #require(try recordings.save(recordingAt: source, id: id, gameID: library.rom.game.id, buildID: nil, saveProfileID: nil))
        #expect(again.id == capture.id && again.assetID == capture.assetID && again.buildID == capture.buildID)
        #expect(try library.prints().captures(gameID: library.rom.game.id).count == 1)
    }

    @Test func aFileWithNoFramesOrThatIsNoRecordingIsNotKept() throws {
        let library = try RestoreLibrary()
        defer { library.remove() }
        let empty = try Self.recordingFile(in: library.root, frames: 0)
        #expect(throws: RecordingCapturesError.emptyRecording) {
            try library.recordings().save(recordingAt: empty, id: UUID(), gameID: library.rom.game.id, buildID: nil, saveProfileID: nil)
        }
        let other = library.root.appendingPathComponent("other.recording")
        try Data("not a recording".utf8).write(to: other)
        #expect(throws: GameplayRecordingError.notARecording) {
            try library.recordings().save(recordingAt: other, id: UUID(), gameID: library.rom.game.id, buildID: nil, saveProfileID: nil)
        }
        #expect(try library.prints().captures(gameID: library.rom.game.id).isEmpty)
        let captures = library.store.rootURL.appendingPathComponent("UserData/Captures")
        #expect((try? FileManager.default.contentsOfDirectory(atPath: captures.path))?.isEmpty ?? true)
    }

    @Test func aRecordingLeftUnfinishedIsKeptAtTheNextLaunchAndAnEmptyOneIsDropped() throws {
        let library = try RestoreLibrary()
        defer { library.remove() }
        let recordings = library.recordings()
        let startedAt = Date(timeIntervalSince1970: 1_700_000_000)
        let kept = UUID()
        let url = try recordings.beginRecording(id: kept, gameID: library.rom.game.id, buildID: library.rom.build.id,
            saveProfileID: nil, startedAt: startedAt)
        try Data(contentsOf: Self.recordingFile(in: library.root, frames: 12)).write(to: url)
        let empty = UUID()
        _ = try recordings.beginRecording(id: empty, gameID: library.rom.game.id, buildID: nil, saveProfileID: nil, startedAt: startedAt)
        // A note whose recording never got a byte, as when the app ended at once.
        let blank = UUID()
        try Data().write(to: try recordings.beginRecording(id: blank, gameID: library.rom.game.id, buildID: nil,
            saveProfileID: nil, startedAt: startedAt))

        let running = UUID()
        _ = try recordings.beginRecording(id: running, gameID: library.rom.game.id, buildID: nil, saveProfileID: nil,
            startedAt: startedAt.addingTimeInterval(60))
        #expect(recordings.recoverUnfinished(startedBefore: startedAt.addingTimeInterval(30)) == 1)
        let capture = try #require(try library.repos.captures.fetchCapture(id: kept))
        #expect(capture.kind == .recording && capture.buildID == library.rom.build.id && capture.createdAt == startedAt)
        #expect(try GameplayRecordingReader(data: Data(contentsOf: recordings.recordingURL(for: capture))).frameCount == 12)
        #expect(try library.prints().captures(gameID: library.rom.game.id).count == 1)
        let folder = url.deletingLastPathComponent()
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == ["\(running.uuidString.lowercased()).json"],
            "a recording this run started is left alone, and nothing else is left to recover again")
        #expect(recordings.recoverUnfinished(startedBefore: startedAt.addingTimeInterval(30)) == 0)
    }

    @Test func recordingsNeverCountTowardThePrintsAGameKeeps() throws {
        let library = try RestoreLibrary()
        defer { library.remove() }
        let gameID = library.rom.game.id
        let recording = try #require(try library.recordings().save(recordingAt: Self.recordingFile(in: library.root, frames: 2),
            id: UUID(), gameID: gameID, buildID: nil, saveProfileID: nil))
        let prints = library.prints(history: PrintHistorySwitch(false))
        for _ in 0..<(KeepPrints.withoutHistory + 2) {
            try prints.save(CapturePersistenceTests.slip(rows: 8), gameID: gameID, buildID: nil, saveProfileID: nil)
        }
        let kept = try prints.captures(gameID: gameID)
        #expect(kept.filter { $0.kind == .print }.count == KeepPrints.withoutHistory)
        #expect(kept.contains { $0.id == recording.id })
    }

    @Test func deletingRecordingsNamesThemAndPurgingRemovesTheFile() throws {
        let library = try RestoreLibrary()
        defer { library.remove() }
        let gameID = library.rom.game.id
        let deletion = library.deletion(prints: true)
        let source = try Self.recordingFile(in: library.root, frames: 2)
        let first = try #require(try library.recordings().save(recordingAt: source, id: UUID(), gameID: gameID, buildID: nil, saveProfileID: nil))
        let second = try #require(try library.recordings().save(recordingAt: source, id: UUID(), gameID: gameID, buildID: nil, saveProfileID: nil))
        let print = try #require(try library.prints().save(CapturePersistenceTests.slip(rows: 8), gameID: gameID, buildID: nil, saveProfileID: nil))

        #expect(try deletion.planCaptureDeletion(captureIDs: [first.id]).title == "Recording")
        #expect(try deletion.planCaptureDeletion(captureIDs: [first.id, second.id]).title == "2 Recordings")
        #expect(try deletion.planCaptureDeletion(captureIDs: [first.id, print.id]).title == "2 Captures")

        let deleted = try deletion.delete(deletion.planCaptureDeletion(captureIDs: [first.id]))
        #expect(try library.recordings().save(recordingAt: source, id: first.id, gameID: gameID, buildID: nil, saveProfileID: nil) == nil,
            "saving it again doesn't bring it back")
        try deletion.purge(deletionID: deleted.id)
        #expect(!library.store.fileExists(at: library.store.captureURL(captureID: first.id, kind: .recording)))
        #expect(try library.repos.assets.fetchAsset(id: first.assetID) == nil)
    }

    @Test func recordingsTravelInTheirOwnRecordFileOnlyWhenThereAreSome() throws {
        let library = try RestoreLibrary()
        defer { library.remove() }
        let printOnly = try library.service.export(to: library.root.appendingPathComponent("PrintsOnly"), displayName: "Moon Garden",
            appVersion: "1", appBuild: "1", includeROMs: false, gameID: library.rom.game.id)
        #expect(try library.service.prepare(from: printOnly).manifest.files["recordings.json"] == nil,
            "an app that can't read recordings still reads a backup without them")

        let source = try Self.recordingFile(in: library.root, frames: 12)
        let capture = try #require(try library.recordings().save(recordingAt: source, id: UUID(), gameID: library.rom.game.id,
            buildID: library.rom.build.id, saveProfileID: nil))
        try library.prints().setPinned(true, captureID: capture.id)
        let print = try #require(try library.prints().save(CapturePersistenceTests.slip(rows: 8), gameID: library.rom.game.id,
            buildID: nil, saveProfileID: nil))
        let package = try library.service.export(to: library.root.appendingPathComponent("Package"), displayName: "Moon Garden",
            appVersion: "1", appBuild: "1", includeROMs: true, gameID: library.rom.game.id)

        let destination = try RestoreLibrary(root: library.root, name: "Destination", rom: TestROM.make(title: "ELSEWHERE"))
        let prepared = try destination.service.prepare(from: package)
        #expect(prepared.manifest.files["recordings.json"] != nil)
        #expect(prepared.manifest.recordCounts["captures"] == 2)
        let review = try destination.service.review(prepared)
        #expect(review.conflicts.isEmpty)
        _ = try destination.service.restore(prepared, review: review, choices: [:])

        let restored = try destination.prints().captures(gameID: library.rom.game.id)
        #expect(Set(restored.map(\.id)) == [capture.id, print.id])
        let recording = try #require(restored.first { $0.id == capture.id })
        #expect(recording.kind == .recording && recording.isPinned)
        #expect(try Data(contentsOf: destination.recordings().recordingURL(for: recording)) == Data(contentsOf: source))
    }

    @Test func quickPlayRecordingsMoveToTheGameWhenItIsAddedToTheLibrary() throws {
        let library = try RestoreLibrary()
        defer { library.remove() }
        let workspace = QuickPlayWorkspace(profiles: library.repos.saveProfiles, assets: library.repos.assets, assetStore: library.store)
        let picked = library.root.appendingPathComponent("Quick.gb")
        try TestROM.make(title: "QUICKIE", payloadByte: 3).write(to: picked)
        let session = try workspace.start(romURL: picked)
        let sessionRecordings = QuickPlayRecordings(session: session, files: library.store)
        let kept = UUID()
        let empty = UUID()
        let discarded = UUID()
        try FileManager.default.createDirectory(at: session.recordingsURL, withIntermediateDirectories: true)
        try Data(contentsOf: Self.recordingFile(in: library.root, frames: 5)).write(to: sessionRecordings.url(for: kept))
        try Data(contentsOf: Self.recordingFile(in: library.root, frames: 0)).write(to: sessionRecordings.url(for: empty))
        try Data(contentsOf: Self.recordingFile(in: library.root, frames: 5)).write(to: sessionRecordings.url(for: discarded))
        try sessionRecordings.discard(id: discarded)
        #expect(Set(try sessionRecordings.recordings().map(\.id)) == [kept, empty])

        let analyzer = ROMImportAnalyzer(builds: library.repos.builds, games: library.repos.games,
            fingerprints: library.repos.fingerprints, toolchainReports: library.repos.toolchainReports, assetStore: library.store)
        let committer = ImportCommitter(games: library.repos.games, builds: library.repos.builds, assets: library.repos.assets,
            toolchainReports: library.repos.toolchainReports, fingerprints: library.repos.fingerprints,
            assetStore: library.store, transactions: library.repos.transactions)
        let promoter = PromoteQuickPlay(analyzer: analyzer, committer: committer, workspace: workspace,
            builds: library.repos.builds, profiles: library.repos.saveProfiles, states: library.repos.saveStates,
            assets: library.repos.assets, assetStore: library.store, prints: library.prints(), recordings: library.recordings())
        let plan = ROMImportPlan(analysis: try promoter.analyze(session, targetGameID: nil),
            disposition: .createGame(title: "Quickie"), buildDisplayName: "Base", markAsBase: true)
        let result = try promoter.promote(session: session, plan: plan, saveDisposition: .keepExisting)

        #expect(result.shortfalls.isEmpty, "an empty recording is left behind without a shortfall")
        let captures = try library.prints().captures(gameID: result.importResult.game.id)
        #expect(captures.map(\.id) == [kept])
        #expect(captures.first?.kind == .recording && captures.first?.buildID == result.build.id)
        #expect(!library.store.fileExists(at: session.rootURL), "the session goes once its recordings are in")
    }

    /// A recording of `frames` small frames, or only a header when `frames` is zero.
    static func recordingFile(in folder: URL, frames: Int) throws -> URL {
        let recorder = GameplayRecorder(header: GameplayRecordingHeader(sampleRate: 48_000), recentNanoseconds: 0)
        var data = try recorder.start(includingRecent: false)
        for n in 0..<frames {
            let pixels = Data((0..<(16 * 16)).flatMap { _ in [UInt8(n), 0x40, 0x80, 0xFF] })
            data.append(try recorder.append(RecordedFrame(
                video: EmulatorVideoFrame(width: 16, height: 16, bgra8888: pixels, emulatedNanoseconds: 16_742_706),
                input: EmulatorInputState(a: n % 2 == 0), samples: [StereoSample(left: Int16(n), right: 0)],
                state: n == 0 ? Data([1, 2, 3]) : nil
            )))
        }
        data.append(try recorder.stop())
        let url = folder.appendingPathComponent("\(UUID().uuidString).recording")
        try data.write(to: url)
        return url
    }
}

extension RestoreLibrary {
    func recordings() -> RecordingCaptures {
        RecordingCaptures(captures: repos.captures, assets: repos.assets, assetStore: store, transactions: repos.transactions)
    }
}
